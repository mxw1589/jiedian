# Jiedian Manager 1.5.50：多中转 / 多 NAT 落地部署

## 1. 网络结构

```text
客户端
  ├── 中转 A 公网 IP ── WireGuard ── NAT 落地 A ── Internet
  └── 中转 B 公网 IP ── WireGuard ── NAT 落地 B ── Internet
```

客户端到中转使用项目代理协议（TUIC、VLESS、Trojan、SS-2022、AnyTLS 等）；中转到 NAT 落地使用独立 WireGuard 隧道；中转通过 nftables 做 TCP/UDP 四层 DNAT。客户端不需要安装 WireGuard。

多中转助手仅管理自己创建的 `jd-*` 接口，不覆盖旧的 `/etc/wireguard/jiedian0.conf`。目前多 profile 部署面向 Debian/Ubuntu + systemd，隧道地址使用 IPv4 `/24`。

## 2. 每台公网中转机

1. 安装/升级到 1.5.50。
2. 执行 `sb-manager network multi-network menu`，选择 `1. 添加一台中转机配置`。
3. 输入名称（例如 `relay-a`），网段和 WireGuard UDP 端口建议使用自动分配值；确认出口网卡和 SSH 管理端口。
4. 保存显示的中转公网 IP、公钥、隧道 IP 和 WireGuard UDP 端口。
5. 在云安全组放行该 WireGuard UDP 端口，以及后续 Peer 分配的公网 TCP/UDP 服务端口段；SSH 端口不要放进转发段。

## 3. 每台 NAT 落地机

1. 安装/升级到 1.5.50。
2. 执行 `sb-manager network multi-network menu`，选择 `2. 添加一台 NAT 落地配置`。
3. 输入对应中转公网 IP/域名、WireGuard UDP 端口和中转公钥。
4. 输入中转隧道 IP、本机隧道 IP；两者必须属于同一个 `/24`，例如中转 `10.90.0.1`、落地 `10.90.0.2`。
5. 输入该落地在中转机上将使用的公网端口起止范围及 TCP/UDP 模式。这些值必须与中转机稍后添加 Peer 时填写的值完全一致。
6. 保存落地机公钥，将其复制回中转机。

## 4. 回到中转机添加 Peer

1. 在中转机进入多中转菜单，选择 `5. 给中转配置添加 NAT 落地 Peer`。
2. 选择 relay profile，粘贴落地机公钥，填写与落地端相同的隧道 IP、端口范围和传输模式。
3. 一般选择 `all`，覆盖 TCP + UDP；输入可选 TCP 健康探测端口（只填真实 TCP 监听端口，逗号分隔；UDP 服务不要填在这里）。
4. 等待 `latest handshake` 和 WireGuard 收发字节计数出现。落地端有 `PersistentKeepalive = 25`。

## 5. 单中转主备落地

同一台 relay 可为主落地和备用落地添加两个 Peer：

- 两个 Peer 使用相同的 `failover_group` 名称。
- 两个 Peer 的公网端口范围和 TCP/UDP 转发模式必须完全一致。
- 主落地 priority 数字较小，例如 10；备用落地 priority 例如 20。
- 两台落地都必须运行相同协议、相同监听端口及兼容的认证配置。

健康检查每 30 秒运行。首次握手宽限 300 秒；之后结合 WireGuard handshake 和 RX/TX 字节活动判断隧道是否存活。若超过 150 秒没有握手或字节活动，或配置的 TCP 探测端口连续两次失败，该 Peer 会被隔离。隔离只移除该 Peer 的 nftables 转发规则，WireGuard Peer 保留，以便恢复后自动重新接入；主落地恢复后会按优先级自动回切。

UDP 没有通用的无状态端口探测。TUIC/QUIC 或 SS-2022 UDP 服务即使 WireGuard 隧道在线，也需要用实际客户端连接验证应用层服务。

## 6. 多台中转入口 / 客户端主备

同一 NAT 落地机可以为不同中转分别创建 landing profile；每条隧道使用独立 `/24` 和独立 WireGuard 接口。每个 profile 的 priority 越小，导出时越靠前。确保每个 landing profile 的端口范围/传输模式与对应中转 Peer 相同。

在落地机执行：

```bash
sb-manager nodes
sb-manager network multi-network listeners
sb-manager network multi-network export-links
```

程序从 `/etc/sing-box/nodes.txt` 读取分享 URI，检查本机 `ss -H -lntu` 实际监听端口，再把 URI 的入口主机替换为各 landing profile 对应的中转公网地址；凭据、端口、TLS SNI、Reality 参数和 query 保持不变。Argo/Cloudflare Tunnel URI 不会被改写。

生成文件：

- `/etc/jiedian-network/client-links-<name>.txt`：每个中转入口单独文件。
- `/etc/jiedian-network/client-links-all.txt`：所有健康中转入口合并文件。
- `/etc/jiedian-network/client-failover.json`：中转地址、优先级和链接数量清单。

落地机的健康 timer 会跟踪对应中转隧道；链接导出 timer 每 60 秒刷新。离线入口对应的旧链接文件会清空，避免误用失效链接。跨不同公网中转 IP 的自动切换需要客户端支持 fallback/url-test 策略组；本项目生成有优先级标记的多入口链接，但不会远程修改第三方客户端策略。标准 URI 导出只处理 `nodes.txt` 中存在的分享链接；NaiveProxy/Snell 等独立 JSON 客户端配置仍需使用各自配置导出流程。

## 7. 检查、管理和删除

```bash
sb-manager network multi-network list
sb-manager network multi-network status
sb-manager network multi-network health-check
sb-manager network multi-network listeners
sb-manager network multi-network protocols
sb-manager network multi-network export-links
```

菜单中还可添加、停用、恢复、删除 Peer，或删除本机指定 profile。人工配置变更前会备份 `/etc/jiedian-network/multi.json`、WireGuard 配置/密钥，以及 Jiedian 自有 nftables、systemd、sysctl 文件。删除某个 profile 不会删除其他 profile 或旧 `jiedian0`。

## 8. 防火墙与限制

- 中转云安全组放行 WireGuard UDP 端口。
- 中转云安全组放行 Peer 对应的公网 TCP/UDP 端口范围。
- NAT 落地机允许主动 UDP 出站访问中转 WireGuard 端口。
- 代理服务监听端口必须落在对应 Peer/landing profile 配置的端口范围内。
- 不要让同一 relay 上不同故障切换组的公网端口范围重叠。
- 真实公网握手、UDP 应用连接和吞吐仍需在实际 VPS/云安全组环境验收。
