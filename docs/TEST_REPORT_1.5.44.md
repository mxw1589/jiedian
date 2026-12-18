# 1.5.44 本地测试报告

- `sh -n`：通过（管理器、安装器、NAT relay / landing 脚本）。
- `dash -n`：通过（NAT relay / landing 脚本）。
- `--help` / `--self-test`：通过（两份 NAT 脚本）。
- WireGuard key/peer 静态结构：通过。
- NAT landing `PersistentKeepalive=25` 与窄 `AllowedIPs`：通过。
- relay TCP/UDP DNAT、SNAT 回程、独立 nftables 表：静态断言通过。
- SSH 与 WireGuard 端口排除逻辑：脚本自测覆盖。
- 项目既有回归测试：运行 `sh tests/run-tests.sh`。

注意：静态测试不能代替真实双机部署测试；没有声称已验证真实云安全组、跨境链路质量或客户端端到端协议握手。
