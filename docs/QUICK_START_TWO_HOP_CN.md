# Jiedian Manager 1.5.50：最简双机中转 + NAT 落地部署

本指南针对 **Debian + systemd**，使用项目的 **Multi-Network Profile**。适用于：
- 客户端 → 公网中转：所有本项目可公网监听的 TCP/UDP 协议；
- 公网中转 → NAT 落地：WireGuard；
- 落地机运行 sing-box / Jiedian 节点，最终出口为落地机的网络。

> 你当前已建立中转 Profile：`hinet-zz`，接口 `jd-hinet-zz`，网段 `10.176.0.0/24`，中转隧道 IP `10.176.0.1`，WireGuard UDP 端口 `58885`。本指南沿用这些值，不要再运行旧的 `deploy_nat_relay.sh` / `deploy_nat_landing.sh`（它们创建的是独立的 `jiedian0`，不是 `jd-hinet-zz`）。

## 传输协议怎么选

**中转 ↔ 落地：选择 WireGuard（UDP）。** 它是本项目 Multi-Network 使用的隧道，适合承载 TCP 和 UDP 原始流量；避免再套一层 TCP 隧道，以免 TCP-over-TCP 在丢包时产生额外队头阻塞。实际速度主要由两台 VPS 之间的路由、丢包、带宽、CPU 和 MTU 决定，不能仅凭协议名称保证最快。

**客户端 ↔ 中转：Peer 转发模式必须选 `all`（TCP + UDP）。** 这是四层转发，不会把 VLESS、Trojan、SS、TUIC 等协议重新封装成某一种代理协议。凡是服务端在落地机上监听 TCP 或 UDP 公网端口的协议，都可经中转转发。

协议范围：
- TCP：VLESS Reality、VLESS WS/TLS（直连监听）、Trojan、AnyTLS、NaiveProxy、Snell v6 等。
- UDP：TUIC v5 等。
- TCP + UDP：Shadowsocks 2022 等。
- **例外：VLESS WS Argo / Cloudflare Tunnel** 使用本机回环地址和 Cloudflare Tunnel，不属于公网 TCP/UDP 监听端口，不经过本指南的通用 L4 转发。

## 端口规划（针对你当前 58885 端口）

中转 WireGuard 正在监听 UDP `58885`。Peer 的公网转发端口范围不能包含 WireGuard 监听端口，且本项目一个 Peer 使用一个连续端口段。因此，先用：

- TCP/UDP 转发段：`10000-58884`
- 落地机新建节点默认端口段：`10000-58884`

在落地机的 `sb-manager network multi-network menu` 中选 **10**，将新节点端口范围设为 `10000` 到 `58884`。已有节点端口不会自动改变；已有节点如果超出范围，应在节点管理中调整端口，或重新选择不冲突的 WireGuard 端口并重新规划。不要把 SSH 管理端口放入转发段。

## 第 1 步：中转机（你已完成）

当前中转 Profile：
- 名称：`hinet-zz`
- 接口：`jd-hinet-zz`
- 网段：`10.176.0.0/24`
- 中转 IP：`10.176.0.1`
- WireGuard UDP：`58885`

中转机云安全组放行：
- UDP `58885`（WireGuard）
- TCP `10000-58884`（客户端协议入口）
- UDP `10000-58884`（客户端协议入口）
- SSH 管理端口（例如 TCP 22）

先把你已手动修改的 UDP 端口同步到管理器 Profile（避免 `multi.json` 仍保留旧端口、后续管理器重写配置时又改回去）：

```bash
python3 /root/Jiedian_Manager_v1.5.50/scripts/sync_relay_port.py hinet-zz 58885
```

如果 ZIP 解压目录不是上述路径，请改成实际脚本路径。该命令会备份 `multi.json` 和 WireGuard 配置，再同步管理记录、持久配置和运行接口；不更换密钥。

在中转机确认：

```bash
sb-manager network multi-network list
sb-manager network multi-network status
wg show jd-hinet-zz
```

`list` 中 `hinet-zz` 应显示 `port=58885`。记录输出中的 **中转公钥** 和公网 IPv4。

## 第 2 步：NAT 落地机创建 Landing Profile

在 NAT 落地机运行：

```bash
sb-manager network multi-network menu
```

选择 `2. 添加一台 NAT 落地配置`，按提示填写：

| 提示 | 填写 |
|---|---|
| 配置名称 | `landing-zz`（或其他未使用的小写名称） |
| 中转机公网 IPv4/域名 | 中转机真实公网 IP |
| 中转机 WireGuard UDP 端口 | `58885` |
| 中转机公钥 | 第 1 步记录的中转公钥 |
| 优先级 | `100` |
| 公网转发起始端口 | `10000` |
| 公网转发结束端口 | `58884` |
| 公网转发模式 | `all` |
| 中转隧道 IP | `10.176.0.1` |
| 本落地隧道 IP | `10.176.0.2` |

完成后保存屏幕显示的 **落地机公钥**。落地机需要允许主动 UDP 出站访问中转机 `58885`；一般不需要给 NAT 落地机开放入站 WireGuard 端口。

如果落地机上已经使用 `10.176.0.0/24`，不要重复使用该网段；先停止并重新规划一个未冲突的网段，且两端必须一致。

## 第 3 步：回中转机添加 Peer

在中转机运行：

```bash
sb-manager network multi-network menu
```

选择 `5. 给中转配置添加 NAT 落地 Peer`，填写：

| 提示 | 填写 |
|---|---|
| 中转 Profile | `hinet-zz` |
| 落地机 WireGuard 公钥 | 第 2 步保存的落地公钥 |
| 落地隧道 IP | `10.176.0.2` |
| TCP/UDP 起始端口 | `10000` |
| TCP/UDP 结束端口 | `58884` |
| 转发模式 | `all` |
| 故障切换组 | 留空（单落地不需要主备） |
| 优先级 | `100` |
| TCP 健康探测端口 | 留空即可 |

注意：落地端和中转 Peer 的隧道 IP、端口范围、转发模式必须完全一致。

## 第 4 步：确认隧道和转发

中转机：

```bash
wg show jd-hinet-zz
sb-manager network multi-network status
nft list ruleset | grep -A8 -B3 '10.176.0.2'
```

落地机：

```bash
wg show jd-landing-zz
sb-manager network multi-network status
```

验收标准：
1. `latest handshake` 出现最近握手时间；
2. `transfer` 收发字节数在实际连接时增长；
3. 中转机有指向 `10.176.0.2` 的 TCP 和 UDP DNAT 规则；
4. 两端没有 `wg-quick` 启动错误。

如果没有握手，先检查中转云安全组 UDP 58885、落地机主动 UDP 出站、中转公网 IP/端口和两端公钥。若握手正常但节点连不上，再检查节点监听地址、端口范围、安全组和本机防火墙。

## 第 5 步：在落地机安装 / 创建节点

在 NAT 落地机使用你提供的 Jiedian 网页生成器或 `sb-manager` 创建节点：
- 节点服务必须运行在 NAT 落地机；
- 节点 IP 模式选择 IPv4；
- 对客户端公布的入口地址使用 **中转机公网 IPv4**；
- 节点监听端口必须在 `10000-58884`；
- 节点服务应监听 `0.0.0.0`（或对应 IPv4 地址），不能只监听 `127.0.0.1`；
- 按节点协议放行对应 TCP / UDP 端口。中转机云安全组应放行整个规划端口段。

如果节点已创建在落地机，检查实际监听：

```bash
sb-manager network multi-network listeners
ss -lntup
```

然后在落地机生成中转入口分享链接：

```bash
sb-manager network multi-network export-links
```

导出的入口地址应为中转机公网 IP。若导出前后地址不符，先不要分发链接，检查落地 Profile 与节点 URI。

## 第 6 步：端到端验收

从客户端连接中转机 IP + 节点端口，访问 IP 检测站点。显示的出口 IP 应是 NAT 落地机的实际公网出口（不是中转机 IP）。

分别测试：
- 一个 TCP 协议节点；
- 一个 UDP 协议节点（例如 TUIC）；
- Shadowsocks 2022 等同时使用 TCP/UDP 的节点（如你实际使用）。

WireGuard `handshake` 只证明隧道建立，不代表代理应用层已通；UDP 必须用真实客户端应用连接测试。

## 性能建议

1. 中转到落地只使用 WireGuard，不叠加 TCP 隧道或第二层代理。
2. 先用默认 MTU；若出现大包丢失、网页部分加载或吞吐异常，再对两端 WireGuard 接口做一致的 MTU 测试（常见从 1420 开始，跨云/PPPoE 路径可能需要更低），不要盲目调大。
3. 在两台 VPS 同区域/跨区域实际测速，选择丢包低、往返时延稳定的线路；WireGuard 不会修复差的上游路由。
4. 中转机承担双向流量转发，带宽和流量额度至少按峰值吞吐预留。
5. 保持代理协议自身 TLS / 加密开启；WireGuard 私钥不得复制到另一台服务器或公开。

## 常用管理命令

```bash
sb-manager network multi-network list
sb-manager network multi-network status
sb-manager network multi-network health-check
sb-manager network multi-network protocols
sb-manager network multi-network listeners
sb-manager network multi-network export-links
```

## 重要边界

- 本方案提供 TCP/UDP 四层透明转发，不会自动将不监听公网 TCP/UDP 端口的服务（如 Argo Tunnel）变成可转发服务。
- 端口范围必须避开中转 WireGuard UDP 监听端口和 SSH 管理端口。
- 本地静态测试不能替代真实 VPS 的云安全组、路由、握手和客户端验收。
