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
4. 本机 IPv4 和 IPv6 会按节点模式分别测试。可用入口会显示 `HTTP 101`、实际连接 IP 以及 TCP、TLS 和首字节耗时。双栈 VPS 使用单个 `::` 套接字接收两个地址族。
5. 域名 DNS 结果必须包含客户端实际可达的 A 或 AAAA 记录。
6. 公网 WS 握手会从 VPS 测试导出的域名和地址，核对完整的 WebSocket 升级响应。若 VPS 单栈且优选入口使用另一地址族，请从客户端网络测试该入口。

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

Quick Tunnel 会自动把流量转发到 `http://127.0.0.1:<ARGO_PORT>`。通过菜单重启 sing-box 会复用运行中的 cloudflared。cloudflared 本身重启后，临时域名可能变化，可刷新订阅或执行 `sb-manager nodes` 获取新链接。

固定隧道配置优选地址时，诊断会分别测试优选地址和 Public Hostname。若只有 Public Hostname 返回 `HTTP 101`，请导入使用这个主机名的节点，并核对优选地址是否能转发同一个 Tunnel 域名。修复后使用原订阅地址刷新客户端。

### cloudflared 出站要求

IPv6-only VPS 显式连接 Cloudflare IPv6 Edge。Quick Tunnel 使用 HTTP/2，经 TCP 7844 出站。固定 Tunnel 优先使用 QUIC，经 UDP 7844 出站，连通性不足时由 cloudflared 回退至 TCP 7844 上的 HTTP/2。

如果 Connector 未注册，查看：

```sh
tail -n 80 /run/cloudflared-sb-tunnel/quick.log
# 固定 Tunnel：
tail -n 80 /run/cloudflared-sb-tunnel/fixed.log
```

## 4. IPv6-only 的出站边界

选择「仅 IPv6」时，管理器仍会根据 VPS 的系统路由决定出站策略。有 IPv4 路由时（包括经私网网关 NAT 出站），sing-box 优先使用 IPv6，并允许 IPv4 出站。缺少 IPv4 路由时，访问仅提供 IPv4 的网站需要 NAT64 或已配置的 WARP 分流。

如果 `ws-check` 显示 `HTTP 101` 且 VPS 的 IPv4 出站可用，但提示 sing-box 配置限制 IPv4，请更新管理器并重新应用现有配置。完成后在客户端重测。`HTTP 101` 只验证 WebSocket 握手，完整的节点测速还需要通过 VLESS 认证并访问测速网址。

这与 VLESS WS TLS / Argo 的入站握手是两个不同问题：

- 本机 WebSocket Upgrade 失败：优先修复监听、证书、Path、sing-box 服务。
- 本机 Upgrade 成功、Argo Connector 未注册：检查 cloudflared、出站 UDP / TCP 7844 和 Cloudflare Token / Tunnel。
- 入站和 Connector 均正常，但仅部分网站打不开：检查 IPv4 / IPv6 出站能力、NAT64 或 WARP。
