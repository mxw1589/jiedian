# VLESS WS TLS / Argo 故障诊断

## 1. 运行诊断

在已安装 Jiedian Manager 的 VPS 上以 root 执行：

```sh
sb-manager ws-check
```

该命令只读检查，不修改 sing-box 配置、证书、防火墙、默认路由、UUID 或密码。

## 2. VLESS WS TLS 直连

诊断结果按以下顺序判断：

1. `sing-box 配置校验` 必须通过。
2. TLS 证书、域名和私钥必须匹配且未过期。
3. `sing-box TCP/<WS_PORT> 监听` 必须通过。
4. `本机 TLS + WebSocket Upgrade` 应返回 `HTTP/1.1 101`。
5. 域名 DNS 结果必须包含客户端实际可达的 A 或 AAAA 记录。
6. 公网 WS 握手会分别测试导出的域名和地址。通过的入口会显示 `HTTP 101`。

如果本机握手通过、外部客户端仍无法连接，检查服务商安全组 / 云防火墙是否放行该 TCP 端口。

如果使用 Cloudflare 橙云域名，客户端可通过 Cloudflare IPv4 / IPv6 Edge 访问源站；源站端口必须是 Cloudflare 支持的 HTTPS 代理端口，Cloudflare SSL/TLS 模式应与源站 TLS 证书匹配。DNS Only 域名不会自动提供另一种地址族的入口。

## 3. Argo

诊断结果按以下顺序判断：

1. sing-box 必须监听 `127.0.0.1:<ARGO_PORT>`。
2. `Argo 本机 WebSocket Upgrade` 应返回 `HTTP/1.1 101`。
3. cloudflared 服务必须为 active。
4. 日志必须出现 `Registered tunnel connection`。
5. 固定 Tunnel 的 Cloudflare Zero Trust Public Hostname Service 必须设置为：

```text
http://127.0.0.1:<ARGO_PORT>
```

并启用 WebSockets。

Quick Tunnel 会自动把流量转发到 `http://127.0.0.1:<ARGO_PORT>`，cloudflared 重启后临时域名可能变化，需要重新执行 `sb-manager nodes` 获取新链接。

固定隧道配置优选地址时，诊断会分别测试优选地址和 Public Hostname。若只有 Public Hostname 返回 `HTTP 101`，请导入使用这个主机名的节点，并核对优选地址是否能转发同一个 Tunnel 域名。修复后使用原订阅地址刷新客户端。

### cloudflared 出站要求

1.5.19 对 IPv6-only VPS 显式使用 Cloudflare IPv6 Edge，并使用 HTTP/2。Cloudflare Tunnel HTTP/2 需要允许 VPS 出站访问 Cloudflare Tunnel Edge 的 TCP 7844。若服务商或防火墙同时阻断 TCP 7844，Argo 仍无法注册。

如果 Connector 未注册，查看：

```sh
tail -n 80 /run/cloudflared-sb-tunnel/quick.log
# 固定 Tunnel：
tail -n 80 /run/cloudflared-sb-tunnel/fixed.log
```

## 4. IPv6-only 的出站边界

IPv6-only VPS 没有原生 IPv4 出站时，IPv4-only 目标网站无法直接访问。若没有 NAT64，也没有已启用且健康的 WARP IPv4 出站，就需要为 VPS 增加原生 IPv4，或配置合适的 IPv4 出站方案。

这与 VLESS WS TLS / Argo 的入站握手是两个不同问题：

- 本机 WebSocket Upgrade 失败：优先修复监听、证书、Path、sing-box 服务。
- 本机 Upgrade 成功、Argo Connector 未注册：检查 cloudflared、出站 TCP 7844 和 Cloudflare Token / Tunnel。
- 入站和 Connector 均正常，但仅部分网站打不开：检查 IPv4 / IPv6 出站能力、NAT64 或 WARP。
