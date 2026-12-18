# Jiedian Manager 1.5.39 — WireProxy AF_NETLINK systemd fix

## 根因

v1.5.38 生成的 `sing-box-warp-wireproxy.service` 使用：

```ini
RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX
```

这份白名单没有包含 `AF_NETLINK`。在用户实际 VPS 上，WireProxy / userspace WireGuard 的启动路径需要 route-netlink 地址族；服务进程因此在受限 systemd 沙箱内失败。用户通过临时 systemd drop-in 增加 `AF_NETLINK` 后，WireProxy 正常运行、收到 WireGuard handshake response、监听 `127.0.0.1:40000`，Cloudflare Trace 返回 `warp=on`。

## 变更

- `warp_wireproxy_write_service()` 生成的 systemd 单元现在使用：
  `RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX AF_NETLINK`。
- 只增加所需的 `AF_NETLINK`，保留 `NoNewPrivileges=true`、`PrivateTmp=true`、`ProtectSystem=strict`、`ProtectHome=true` 和配置文件只读限制。
- `sb-manager warp repair` 会重新生成正确的服务单元；不需要关闭 systemd 沙箱，也不创建 `wg0`、不修改 VPS 默认路由。
- 继续要求 WireProxy 服务 active、SOCKS5 端口可用，并且经 SOCKS5 请求 Cloudflare Trace 返回 `warp=on` / `warp=plus` 才通过健康检查。
- 增加回归断言，防止后续服务单元生成时遗漏 `AF_NETLINK`。

## Google / Gemini / YouTube 域名分流

- 保留 v1.5.38 README 中的完整域名列表，包括 `google.com`、`gemini.google.com`、`googleapis.com`、`youtube.com`、`googlevideo.com`、`ytimg.com`、`ggpht.com` 和 Google 静态资源域名。
- 仍然只匹配 TCP 域名流量。UDP/QUIC、普通 DNS、裸 IP、ECH 隐藏的内层 SNI 及无法嗅探域名的流量不保证命中；未匹配流量按 `direct` 处理。
- 不启用 WARP 全局出站，不改变原有 VLESS、TUIC、NaiveProxy、Argo、订阅及其他协议配置。

## 客户端日志范围

- Karing 的 `dns_proxy_out` / Windows DNS 上游属于客户端配置，不由 VPS 管理器控制。`NXDOMAIN` 是 DNS 否定响应，不等同于网络路由失败。
- 本管理器的 NaiveProxy 导出不输出 `tls.insecure`；1.5.39 还会主动剔除旧节点对象中遗留的 outbound-level / TLS-level `insecure` 字段。Karing 已导入的旧配置不会由服务器端更新自动改写，需删除旧 Naive 节点并重新导入当前 IP + SNI JSON；外部订阅节点仍需由订阅提供方修正。
- `context canceled` / `operation was canceled` 需结合客户端重载时序判断，不能单独认定为服务器故障。

## 验证范围与限制

- 自动化测试检查服务单元生成源代码、AF_NETLINK 诊断、Naive 旧 `insecure` 字段剔除、功能标记、安装器 / 网页 SHA-256 固定值、WARP 域名规则及现有协议回归。
- 本地测试不能替代目标 VPS 的真实 UDP 握手和 Cloudflare Trace。用户 VPS 已在临时 drop-in 加入 AF_NETLINK 后通过实测；升级到 v1.5.39 后，建议运行：

```sh
sb-manager warp repair
systemctl show sing-box-warp-wireproxy.service -p RestrictAddressFamilies
systemctl status sing-box-warp-wireproxy.service --no-pager
ss -lntp | grep ':40000'
curl -fsS --connect-timeout 5 --max-time 20 \
  --socks5-hostname 127.0.0.1:40000 \
  https://www.cloudflare.com/cdn-cgi/trace
sb-manager warp diagnose gemini.google.com
```

预期 `RestrictAddressFamilies` 包含 `AF_NETLINK`，Cloudflare Trace 返回 `warp=on` 或 `warp=plus`。

## ZIP 完整包补充工具

- `scripts/update-manager-preserve.sh`：从 ZIP 本地校验并原子更新现有 VPS 管理器；不会执行协议替换预设，不重建现有节点配置。若检测到订阅服务，可用 ZIP 内 helper 更新并做 HTTPS 健康检查。`--repair-warp` 为显式选项，只有 WireProxy/WGCF 二进制、WGCF account/profile 和 systemd 服务均存在时才调用修复；组件不完整时跳过，避免误触发首次注册或安装流程。
- `scripts/sanitize-naive-config.py`：离线清理 Karing 导出的 sing-box JSON 中 Naive outbound 的旧 `insecure` / `tls.insecure` 字段；不修改其他协议，保持 TLS 证书验证。
- `tests/test_local_update_preserve.py` 与 `tests/test_naive_config_sanitizer.py`：分别验证原地更新保护和客户端 JSON 清理行为。
- Karing 的 `dns_proxy_out` / Windows DNS 上游仍是客户端侧配置；VPS 管理器不能替代客户端配置诊断。
