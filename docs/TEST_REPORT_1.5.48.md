# Jiedian Manager 1.5.48 测试报告

## 已通过
- POSIX sh、dash、BusyBox ash 语法检查。
- 管理器内嵌网络工具包解压、恢复与重复执行测试。
- 多中转 profile 命名、接口隔离、网段模型、UDP 端口自动分配与 Peer 端口范围校验自测。
- Peer 添加/停用/恢复/删除、profile 删除、备份钩子与本机端口范围集成静态检查。
- 安装器 1.5.48 版本、管理器 SHA-256、配置预设、完整性 `--check`。
- HTML/JavaScript 完整性、订阅、TUIC、SS-2022、NaiveProxy、WARP、ACME 等项目回归测试的分组执行。
- 一键 GitHub 发布脚本静态检查；脚本不使用 force-push。

## 尚未验证
- 未连接真实的多台中转 VPS / NAT VPS，未进行跨服务器 WireGuard `latest handshake` 测试。
- 未实测云安全组、UFW/firewalld、跨运营商 UDP 可达性、晚高峰丢包、吞吐与端到端节点连接。
- 完整 `tests/run-tests.sh` 在本次环境的单次执行触及执行时限；其余关键测试已分组单独执行。不得将静态/模拟测试等同于真实公网验收。

## 运行边界
新多 profile 管理器面向 Debian/Ubuntu + systemd；旧版 `/etc/wireguard/jiedian0.conf` 不会被覆盖。每条中转隧道使用独立 `jd-*` 接口、私钥、UDP 端口和 /24 网段。单个 relay profile 的多个落地 Peer 使用不重叠的公网 TCP/UDP 端口段。
