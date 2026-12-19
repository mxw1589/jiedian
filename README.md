# Jiedian Manager 1.5.50

## 新增：多中转健康检测、落地主备切换和客户端入口导出

- relay/landing 每 30 秒运行健康检测；升级后首次打开多中转菜单会为旧 profile 自动补装 timer。
- 使用 WireGuard handshake + RX/TX 字节活动，结合可选 TCP 探测，隔离失联 Peer。
- 同一 relay 上同组、相同端口范围的主备落地自动切换；主节点恢复后自动回切。
- 检测本机真实 TCP/UDP 监听端口。
- 从 `/etc/sing-box/nodes.txt` 生成指向不同中转 IP/域名的标准客户端分享 URI，输出独立链接、合并链接和优先级清单。
- 自动备份状态、WireGuard、Jiedian 自有 nftables/systemd/sysctl 配置。

## 升级

```bash
unzip -o Jiedian_Manager_v1.5.50.zip
cd Jiedian_Manager_v1.5.50
sh install_jiedian_1.5.50.sh --check
sh install_jiedian_1.5.50.sh
```

默认保留已有节点、证书、密钥和旧 `jiedian0`。多中转助手独立管理 `jd-*` 接口。

## 管理命令

```bash
sb-manager network multi-network menu
sb-manager network multi-network health-check
sb-manager network multi-network listeners
sb-manager network multi-network export-links
```

详见 `docs/MULTI_RELAY_LANDING_CN.md`、`docs/RELEASE_1.5.50.md` 和 `docs/TEST_REPORT_1.5.50.md`。

## 自动切换边界

同一公网中转上的多个落地 Peer 可在服务端自动主备切换。不同公网中转 IP 的入口链接按优先级导出；客户端侧自动切换需要客户端本身支持 fallback/url-test 策略组。本工具不会远程配置第三方客户端。UDP 应用层可用性仍需真实客户端连接验证。
