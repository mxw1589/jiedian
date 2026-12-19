# Jiedian Manager 1.5.49 测试报告

## 本版新增验证

- 多中转 Peer 的 `all / tcp / udp` 转发模式。
- `all` 生成 TCP 与 UDP 两套 DNAT / FORWARD 规则。
- 本项目全部公网 sing-box 入站协议映射：Trojan、AnyTLS、VLESS WS TLS、Shadowsocks 2022、Snell v6、TUIC v5、VLESS Reality、NaiveProxy、AnyTLS Reality。
- VLESS WS Argo 绑定 loopback，确认继续使用 Cloudflare Tunnel，不错误加入公网 L4 转发。
- 1.5.48 旧 Peer 缺少 `transports` 字段时兼容按 TCP+UDP 处理。
- 管理器发现已安装的旧版多中转助手时自动恢复 1.5.49 助手。
- 内置网络工具包内容、恢复幂等性及安装器版本/哈希检查。

## 测试结果

- 49 个项目测试脚本已分组或单独执行；各测试均通过。
- 重点测试：`test_relay_protocol_coverage.py`、`test_multi_relay_profiles.py`、`test_network_tools_embedded.py`、`test_network_role_menu.py`、`test_project.py`、`test_install_preset.py`、`test_install_preserve_default.py`、`test_local_update_preserve.py`、`test_domain_split_updater.py`、`test_manager_update.py`。
- POSIX sh、Dash、BusyBox ash 语法检查通过。
- Python 编译检查通过。
- 安装器 `--check` 通过；检查模式未修改系统。
- `release.json`、安装器、网页安装器的管理器 SHA-256 一致。

完整 `tests/run-tests.sh` 单次运行达到执行环境时间限制；剩余测试随后分组/单独执行。未在真实的两台或多台 VPS 上完成公网 WireGuard 握手、云安全组验证、真实 UDP/QUIC 和吞吐验收。

## 功能边界

- 通用多中转链路为 IPv4 WireGuard + nftables TCP/UDP L4 透明转发。
- 本项目公开代理入站均使用 TCP、UDP 或两者，因此 `all` 覆盖上述公开入站协议。
- VLESS WS Argo 是 loopback + Cloudflare Tunnel 模式，不属于通用公网端口转发。
- 客户端节点地址必须配置为中转机公网 IP/域名；落地机服务监听端口必须落在对应 Peer 的端口范围内。
