# Jiedian Manager 1.5.19：VLESS WS TLS / Argo 连通性修复

- 构建日期：2026-12-04
- 基础版本：1.5.18

## 修复内容

### 1. VLESS WS TLS 直连监听

- IPv6-only 不再把监听地址绑定到某一个检测出的源 IPv6，而是使用 `::` 通配监听，避免检测地址与实际本机地址、路由源地址不一致时无法绑定。
- 双栈仍优先使用 `::` 通配监听；如果 Linux `net.ipv6.bindv6only=1`，为公网 inbounds 生成同端口的 IPv4 `0.0.0.0` 与 IPv6 `::` 两个监听，Argo 的 `127.0.0.1` 回环 inbound 不复制。
- 直连 WS 节点同时输出 TLS 域名、用户指定的优选地址和可用的源站 IP，去重并遵守 IPv4 / IPv6 节点模式。Cloudflare 橙云域名可作为双栈边缘入口；DNS Only 仍取决于 DNS 记录和客户端网络。

### 2. Cloudflare Argo

- cloudflared wrapper 根据本机原生路由选择 `--edge-ip-version`：仅 IPv6 时指定 `6`，仅 IPv4 时指定 `4`，双栈使用 `auto`。
- Quick / 固定 Tunnel 使用 `--protocol http2`，让 Cloudflare Edge 连接走 TCP 7844，减少仅允许 TCP 出站的 VPS 因 QUIC/UDP 7844 受阻而无法连接的情况。
- 固定 Tunnel 也写入 `/run/cloudflared-sb-tunnel/fixed.log`（systemd 停止服务时保留运行目录，便于排错），并在服务启动时等待 `Registered tunnel connection`。Quick Tunnel 继续等待临时域名和连接注册。
- Tunnel 启动失败时输出日志尾部，便于区分 Token、出站 7844、防火墙和 Cloudflare Connector 问题。

### 3. 服务启动与诊断

- sing-box 重启后检查直连 WS TLS 和 Argo 本机端口是否由 sing-box 监听；检查失败时返回失败状态，让原有配置应用流程执行回滚。
- 新增 `sb-manager ws-check`（等价 `ws-diagnose`）只读诊断命令，检查配置、证书、监听、WebSocket Upgrade、Argo 服务注册、DNS 以及 VPS IPv4 / IPv6 / NAT64 出站。
- 诊断不会修改防火墙、默认路由、证书、节点密码或 UUID。

## 重要网络边界

- IPv6-only VPS 如果没有 NAT64、WARP IPv4 出站或原生 IPv4，仍然无法访问纯 IPv4 目标网站；本版本不会伪造 IPv4 出口。
- Cloudflare Tunnel 需要 VPS 能出站访问 Cloudflare Tunnel Edge 的 TCP 7844（本版本固定使用 HTTP/2）；如果服务商或防火墙同时阻断 TCP 7844，Argo 仍无法注册，必须放通该出站端口。
- 固定 Tunnel 的 Cloudflare Zero Trust Public Hostname 必须指向 `http://127.0.0.1:本机Argo端口`，并启用 WebSockets。
- 直连 WS 通过 Cloudflare 橙云域名接入时，源站端口必须是 Cloudflare 支持的 HTTPS 代理端口，DNS / SSL 模式与证书也必须匹配。

## 自动化验证

新增 `tests/test_ws_tls_argo_connectivity.py`，覆盖：

- IPv6-only、双栈、IPv4-only 的直连 WS 节点地址生成及去重；
- IPv6 wildcard WS listener；
- 双栈 `bindv6only=1` 时的双 listener；
- Argo 始终只监听 `127.0.0.1`；
- Quick / 固定 cloudflared wrapper 的 IPv6 Edge 选择和 HTTP/2 参数；
- 新增诊断命令和功能标记。

本地可运行：

```sh
sh -n sb-manager-debian-alpine.sh
python3 tests/test_ws_tls_argo_connectivity.py
python3 tests/test_argo_tunnel.py
python3 tests/test_node_ip_mode.py
sh tests/run-tests.sh
```

30 个 Python 测试模块已逐项运行并通过；Shell / dash / BusyBox ash 语法、网页 JavaScript 和 Shell 节点导出测试通过。聚合入口 `sh tests/run-tests.sh` 在当前沙箱 300 秒执行窗口内未完整结束，因此不标记聚合入口全绿。真实 VPS 的公网端口、安全组、Cloudflare 账号路由和外部客户端连接仍需实机验收；自动化测试不等同于真实网络连通证明。

详细故障定位步骤见 `docs/WS_TLS_ARGO_CN.md`。
