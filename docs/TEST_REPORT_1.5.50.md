# Jiedian Manager 1.5.50 测试报告

## 已执行的本地验证

- Python 语法编译；POSIX sh / Dash 语法检查。
- WireGuard profile 自检及旧 profile timer 自动迁移逻辑静态检查。
- failover group 优先级选择、同组端口段/传输模式一致性校验。
- peer active / isolated 状态迁移、首次握手宽限、RX/TX 活动保持和恢复逻辑。
- TCP 探测：本地打开端口和关闭端口测试。
- TCP/UDP `ss` 监听端口解析。
- TUIC UDP、SS TCP+UDP、TCP URI 传输分类。
- URI 入口主机替换保留认证、端口、SNI、query 和 fragment；Argo / trycloudflare URI 排除。
- landing 隧道活动计数检测、端口范围过滤和链接输出逻辑。
- 多中转助手内嵌 tar 恢复、安装器 SHA-256、release.json、网页安装器哈希一致性。
- 安装器 `--check` 通过，确认检查模式未修改系统。
- 多中转、协议覆盖、安装器预设、保留升级、网页安装器完整性、域名热修复脚本等重点回归测试通过。

## 未完成的真实环境验收

完整 `tests/run-tests.sh` 在当前执行环境达到时间限制，未能一次性完成全量套件；已对新增功能和关键安装/完整性测试进行分组执行。没有真实多 VPS、云安全组和第三方客户端环境，因此尚未声称公网 WireGuard 握手、真实 QUIC/UDP 应用层、客户端策略组切换或吞吐测试通过。UDP 监听不能用通用 TCP connect 证明，请在实际客户端进行 TUIC/SS UDP 验收。
