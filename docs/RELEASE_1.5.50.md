# Jiedian Manager 1.5.50 发布说明

## 多中转健康检测、落地主备与客户端入口导出

- 每个 relay/landing profile 自动安装独立 systemd health timer（每 30 秒运行）；打开多中转菜单时会为 1.5.49 旧 profile 自动补装缺失 timer。
- 健康状态结合 WireGuard 最近握手和 RX/TX 字节计数，能识别 PersistentKeepalive 活动，避免仅因空闲时 handshake 时间较旧而误隔离。
- 新 Peer 首次握手宽限 300 秒；已建立隧道后 150 秒无握手/字节活动会隔离。
- 可选 TCP 健康探测端口；连续两次失败隔离 Peer。UDP 无通用无状态端口探测，TUIC/QUIC 等 UDP 应用仍需客户端实测。
- 同一 relay 的主备落地 Peer 可加入同一 `failover_group`，要求完全相同的端口范围和 TCP/UDP 模式；priority 数字越小越优先。主 Peer 不健康时自动切到备用，恢复后自动回切。
- 隔离仅关闭该 Peer 的 nftables 转发，保留 WireGuard Peer 以便恢复。手动停用仍会从 WireGuard 配置移除。
- `listeners` 使用 `ss -H -lntu` 检测本机实际 TCP/UDP 监听端口。
- `export-links` 从 `/etc/sing-box/nodes.txt` 读取标准分享 URI，确认本机监听及 landing profile 端口范围后，仅替换 URI 入口主机为对应中转地址，保留认证、端口、SNI、Reality 参数和 query；Argo/Cloudflare Tunnel 不重写。
- 自动生成每中转链接、合并链接 `client-links-all.txt` 和 `client-failover.json`。跨不同公网中转 IP 的自动切换仍需客户端支持 fallback/url-test 策略组；本工具不修改第三方客户端。
- 备份覆盖状态、WireGuard 配置/密钥和 Jiedian 自有 nftables/systemd/sysctl 文件。

## 命令

```bash
sb-manager network multi-network health-check
sb-manager network multi-network listeners
sb-manager network multi-network export-links
```

菜单新增：12 健康检查/主备切换；13 本机监听检测；14 生成各中转入口链接。

## 边界

真实公网 WireGuard 握手、云安全组、QUIC/UDP 应用层和吞吐必须在目标 VPS 上验收。NaiveProxy/Snell 等独立 JSON 客户端配置不由标准 URI 链接导出器转换。
