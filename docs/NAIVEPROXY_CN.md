# NaiveProxy 配置与排障指南（Jiedian Manager 1.5.35）

## 1. 服务端条件

- sing-box 服务端版本至少为 1.13.0；建议使用项目安装器已验证的正式版本。
- 必须启用 Naive 入站，并使用 TCP / HTTP/2。
- 必须有公开 CA 签发、未过期且覆盖 `TLS_DOMAIN` 的完整证书与对应私钥。
- Naive 连接目标使用 VPS 实际公网源站 IPv4 / IPv6，不使用 TLS 域名作为 `server`。
- Naive 监听 TCP 端口必须在 VPS 防火墙、云安全组和上游 NAT 规则中放行。

## 2. sing-box 客户端文件

刷新节点信息后，管理器会生成：

- `/etc/sing-box/naive-client.json`：TCP / HTTP/2。
- `/etc/sing-box/naive-client-uot.json`：TCP / HTTP/2 + UDP-over-TCP v2。
- HTTPS 私有订阅 `naive.json` 和总订阅 `sing-box.json` 中的 Naive outbound 同样强制使用数值型源站 IP；`tls.server_name` 独立保留证书域名。

两份配置均按以下规则生成：

```json
{
  "type": "naive",
  "server": "198.51.100.10",
  "server_port": 18443,
  "tls": {
    "enabled": true,
    "server_name": "proxy.example.com"
  }
}
```

- `server`：必须是明确配置的 VPS 源站 IPv4 / IPv6。
- `server_port`：Naive 服务端口；若 NAT 公网映射端口不同，应使用客户端实际可访问的公网映射端口。
- `tls.server_name`：保留证书域名，负责 TLS SNI 与证书主机名验证。
- 不生成 `tls.insecure`，不关闭证书验证。

**不会把 TLS 域名解析成 IP 作为回退。** `naive.json` 导出边界也会再次校验 `server` 必须是字面 IP；如果没有 IP 节点则不输出 Naive JSON，避免任何上游数据异常把域名写回 `server`。 如果域名启用了 Cloudflare 橙云代理，DNS 返回的 `104.21.x.x`、`172.67.x.x`、`2606:4700:...` 等地址属于 Cloudflare 边缘节点，不是 VPS 源站。把它们写入 `server` 仍然可能连接超时。因此，管理器只接受明确配置的数值型源站地址；缺少源站 IP 时会停止生成并提示修正。

## 3. 节点列表与导入方式

`nodes.txt` 同时显示标准 `naive+https://` 分享链接、Naive 服务端口、TLS 域名，以及源站 IP + 独立 SNI 的 sing-box JSON 文件路径。标准分享链接可逐行复制，也可通过 `sb-manager nodes naive-copy` 输出纯文本链接列表；HTTPS 订阅中的 `naive.txt` 也只包含 Naive 分享链接。需要 JSON 导入时，使用 `naive-client.json`，或运行 `sb-manager nodes copy` 复制完整 sing-box 配置。

### 标准分享链接（naive+https://）

管理器同时生成标准 NaiveProxy 分享链接，格式为：

```text
naive+https://用户名:密码@TLS域名:端口#节点名称
```

- `naive+https://` 是 NaiveProxy 的通用分享 URI scheme；用户名、密码和节点名称会进行 URL 百分号编码。
- URI 的主机字段同时承担连接目标与 TLS SNI / 证书身份。为保证可连接，`TLS_DOMAIN` 必须配置为 DNS Only，A / AAAA 记录直接指向 VPS 的公网源站地址。
- 如果 `TLS_DOMAIN` 使用 Cloudflare 橙云代理，标准 URI 会连接到 Cloudflare 边缘地址，而 Naive 入站的独立 TCP 端口不能由普通 Cloudflare 橙云代理转发。此时标准 URI 不可用，应继续使用 `naive-client.json`：它连接数值型源站 IP，并将 `tls.server_name` 单独设为证书域名。
- 若希望标准 URI 和其他 Cloudflare 橙云域名共存，需要为 Naive 单独准备一个 DNS Only 域名，并确保该域名被服务端证书覆盖；当前版本的标准 URI 使用现有 `TLS_DOMAIN`，不附加客户端不一定识别的非标准 `sni=` 参数。

只有服务端解析到的地址全部属于配置的 Naive 源站时，节点输出、`sb-manager nodes naive-copy` 和 `naive.txt` 才提供 `naive+https://` 分享链接。使用 Cloudflare 橙云时，请导入 `naive.json` 订阅或 `naive-client.json`，两者都通过源站 IP 建立连接并保留证书域名作为 SNI。

分享链接、`naive.txt` 订阅以及两份客户端 JSON 均包含认证凭据。客户端 JSON 权限设为 `0600`；订阅 URL 使用私有随机令牌并设置 `Cache-Control: private, no-store`。请勿公开分享节点链接或订阅令牌。

导入后，客户端本地提供 `127.0.0.1:2080` mixed 入站（HTTP + SOCKS）。如客户端本机端口冲突，先修改 JSON 中的 `listen_port`。

UDP-over-TCP 是 sing-box 的扩展机制，不是所有 Naive 客户端都支持。原生 NaiveProxy 主要代理 TCP。只有客户端也支持 sing-box UoT v2 时，才使用 `naive-client-uot.json`。

## 4. 客户端核心要求

sing-box Naive 出站并非每个构建都可用：

- Linux：选择包含 `libcronet.so` 的兼容构建；官方 purego 构建需要该库与 sing-box 二进制位于同目录或系统库路径。
- Windows：确保 `libcronet.dll` 与 `sing-box.exe` 同目录或位于 PATH 中。
- Android / Apple：使用支持 Naive 出站的 sing-box 客户端版本。

服务端 Naive 入站正常，不代表客户端所用的 sing-box 构建一定含 Naive 出站。

## 5. IPv6-only VPS 注意事项

如果 VPS 只有 IPv6：

- `server` 使用 VPS 的公网 IPv6。
- TLS 域名的证书仍用于 `tls.server_name`，不要求客户端通过该域名解析连接地址。
- 没有公网 IPv4 入站时，IPv4-only 客户端不能直接连接。NAT64 出站只解决 VPS 主动访问 IPv4 网站，不会给 VPS 增加 IPv4 入站。
- 若要服务 IPv4-only 客户端，需要另配可用的 IPv4 入站网关 / 端口映射，并确认服务商允许隧道转发。

## 6. 内置诊断

在管理菜单中选择 `19. 诊断 NaiveProxy`。诊断会检查：

1. 证书是否覆盖 TLS 域名、是否过期；
2. 证书公钥与私钥是否匹配；
3. TCP 监听端口是否存在；
4. 本机 TLS 证书验证是否成功；
5. TLS ALPN 是否协商为 HTTP/2（h2）；
6. DNS A / AAAA 与已配置源站地址是否一致。

本机诊断通过不等于公网一定可达。仍应从外部网络测试源站 IP、TCP 端口、客户端导入、认证和实际网页访问。

## 7. 常见故障判断

| 表现 | 优先检查 |
|---|---|
| 连接日志出现 Cloudflare 边缘 IP | 客户端仍在使用旧域名 URI / 旧配置；重新导入 IP 版 JSON |
| 连接到源站 IP 超时 | 源站 IP 是否正确、TCP 端口、安全组、防火墙、NAT 映射 |
| 证书主机名错误 | `tls.server_name` 是否仍为证书域名，证书是否覆盖该域名 |
| TLS 握手失败 | 证书链、有效期、私钥匹配、SNI |
| 没有 `h2` ALPN | 服务端 Naive TLS / sing-box 配置和版本 |
| IPv6 客户端可用、IPv4-only 客户端不可用 | VPS 是否没有公网 IPv4 入站 |
| TCP 正常、UDP 应用不通 | 是否导入 UoT v2 配置；客户端是否支持 UoT |
| 客户端提示 Naive 核心不可用 | 客户端 sing-box 构建是否包含 libcronet 运行时 |
