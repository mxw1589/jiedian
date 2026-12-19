# 多中转 / 多 NAT 落地部署步骤（1.5.49）

## 架构

每台中转 VPS 和每台 NAT VPS 都安装同一版 Jiedian Manager。每个中转 profile 是独立 WireGuard hub，可接多个 NAT Peer；每个 NAT profile 是到一台中转的独立 WireGuard peer。不同中转使用不同 `/24` 隧道网段。

## A. 每台中转 VPS

1. 先升级到 1.5.49。
2. `sb-manager network` → `13` → `1`，创建本机 relay profile。
3. 记下 profile 名、自动分配的隧道网段、relay 隧道 IP、公钥、UDP 监听端口和公网 IP。
4. 在云安全组/主机防火墙开放显示的 WireGuard UDP 端口。
5. 对每一台 NAT 落地机，先在落地机创建 landing profile，取得落地公钥和它选择的隧道 IP。
6. 回到中转机 → `13` → `5`，选择 relay profile，粘贴落地公钥，输入与落地端完全相同的隧道 IP，并分配不重叠的公网 TCP/UDP 端口范围。
7. 添加 Peer 时将“客户端入口协议转发模式”选为 `all`（默认），即可同时转发 TCP 和 UDP；检查 `latest handshake` 和 transfer 是否增长。

## B. 每台 NAT 落地 VPS

1. 升级到 1.5.49。
2. `sb-manager network` → `13` → `2`，输入对应中转机公网地址、UDP 端口、公钥、relay 隧道 IP 和本机隧道 IP。隧道 IP 必须与中转 profile 同属一个 `/24`。
3. 把落地机公钥和本机隧道 IP 复制回中转机执行 Peer 添加；Peer 添加时输入的 IP 必须与此处一致。建议 relay `.1`，第一台 landing `.2`，第二台 `.3`，依次递增。
4. 在 NAT 落地机 `13` → `10` 设置 Jiedian 新节点端口范围，与中转机给该 Peer 分配的端口范围完全一致。
5. 在 NAT 落地机运行常规 Jiedian 节点安装/管理流程；已有节点端口不会自动改动。创建客户端节点时，源站/连接地址应设置为对应中转机公网 IP 或域名；TLS 证书域名、Reality SNI 保持落地服务实际使用的值。

## C. 一个中转连接多台落地

- 每个 Peer 使用同一 `/24` 中不同的地址。
- 每个 Peer 使用不重叠的公网 TCP/UDP 端口段；同一公网 IP 的相同端口不能同时 DNAT 到两台落地。
- 每台落地机上的新节点端口范围应与其 Peer 端口段一致。
- 添加、停用、恢复或删除 Peer 前会备份状态和 WireGuard 配置。

## D. 一台 NAT 连接多台中转

在 NAT VPS 上为每台中转分别创建 landing profile；每条隧道使用不同的 `/24` 网段和独立接口。每台中转 VPS 分别添加该落地机公钥。避免隧道网段重叠。

## E. 检查与故障定位

- `sb-manager network multi-network list`
- `sb-manager network multi-network status`
- 检查中转云安全组是否放行对应 UDP 端口。
- `latest handshake` 不出现时，先检查 Endpoint、公钥、端口和 UDP 出站/入站可达性。
- handshake 正常但代理不通时，检查 Peer 端口范围、nftables、落地服务监听端口及落地机节点端口范围。

## 注意

该工具不接管旧的 `/etc/wireguard/jiedian0.conf`，也不覆盖旧版 NAT 中转脚本。它只管理自己创建的 `jd-*` profile。新多 profile 管理器目前面向 Debian/Ubuntu + systemd。部署后仍需实际验证公网握手和端到端协议连接。

## F. 客户端入口协议覆盖（1.5.49）

多中转管理 → 11 可查看协议清单。添加 Peer 时默认选择 `all`，同时转发 TCP 与 UDP：

- TCP：Trojan、AnyTLS、VLESS WS TLS、Snell v6、VLESS Reality、NaiveProxy、AnyTLS Reality。
- UDP：TUIC v5。
- TCP + UDP：Shadowsocks 2022。
- VLESS WS Argo 仍通过 Cloudflare Tunnel；它绑定本机 `127.0.0.1`，不属于公网 TCP/UDP 端口转发。

这是 IPv4 WireGuard 隧道上的 TCP/UDP 透明转发，不改变协议内容，也不终止 TLS/QUIC。中转 Peer 的端口范围必须覆盖落地机所有相关节点监听端口；同一中转机上不同落地 Peer 的端口范围不得重叠。
