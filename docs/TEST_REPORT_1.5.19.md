# Jiedian Manager 1.5.19 测试报告

- 日期：2026-12-04
- 基础版本：1.5.18
- 本轮目标：VLESS WS TLS 直连与 Cloudflare Argo 连通性修复

## 静态检查

| 检查 | 结果 |
|---|---|
| `sh -n sb-manager-debian-alpine.sh` | PASS |
| `dash -n sb-manager-debian-alpine.sh` | PASS |
| BusyBox ash `sh -n` | PASS |
| 网页内联 JavaScript `node --check` | PASS |
| `sh tests/test-node-export.sh` | PASS |
| `sha256sum -c SHA256SUMS.txt` | PASS |
| release.json / HTML / Shell / updater SHA-256 链 | PASS |

## 30 个 Python 测试模块

以下测试均已逐项执行并通过：

1. `test_acme_bootstrap.py`
2. `test_acme_conf_rollback.py`
3. `test_argo_tunnel.py`
4. `test_cf_credentials.py`
5. `test_cf_diagnostics.py`
6. `test_core_update.py`
7. `test_cron_management.py`
8. `test_debian_apt.py`
9. `test_domain_split_updater.py`
10. `test_domain_suffix_batch.py`
11. `test_http01.py`
12. `test_ip_subscription.py`
13. `test_manager_lock.py`
14. `test_manager_update.py`
15. `test_manual_cert.py`
16. `test_naive.py`
17. `test_nat64_http01_diagnostics.py`
18. `test_node_ip_mode.py`
19. `test_ports.py`
20. `test_project.py`
21. `test_protocol_policy.py`
22. `test_reload_hook.py`
23. `test_service_manager.py`
24. `test_snell_v6.py`
25. `test_subscription_update.py`
26. `test_tcp_tune.py`
27. `test_warp_routing.py`
28. `test_web_installer_integrity.py`
29. `test_wireproxy_backend.py`
30. `test_ws_tls_argo_connectivity.py`

## 本轮新增专项覆盖

- IPv6-only VLESS WS TLS 绑定 `::`，不绑定单一检测源地址；
- dual 模式 `net.ipv6.bindv6only=1` 时，公网 inbounds 分别生成 IPv4 / IPv6 监听；
- Argo inbound 始终保持 `127.0.0.1`，不暴露本机 WS 入口；
- WS 节点同时生成 TLS 域名与可用源站 IP，且去重并遵守地址族过滤；
- Cloudflared Quick / fixed wrapper 在 IPv6-only 环境选用 IPv6 Edge；
- Cloudflared 使用 HTTP/2 / TCP 传输；
- `sb-manager ws-check` 只读诊断命令和安装功能标记。

## 测试限制

`sh tests/run-tests.sh` 在当前执行环境的 300 秒窗口内未完整结束；这不代表某项断言失败。30 个 Python 测试模块已分别执行并通过。

本次没有连接用户真实 VPS、Cloudflare 账号或外部客户端。以下仍需实机验收：

- sing-box 1.14.x 在目标 VPS 上实际加载新配置并监听；
- 服务商安全组 / 云防火墙放行 WS TCP 端口；
- Cloudflare Tunnel Edge 的 TCP 7844 出站可达；
- 固定 Tunnel Public Hostname 路由指向 `http://127.0.0.1:<ARGO_PORT>`；
- 外部客户端导入 VLESS URI 后实际建立连接并访问目标网站。

自动化测试通过不等于真实公网链路已经验收通过。
