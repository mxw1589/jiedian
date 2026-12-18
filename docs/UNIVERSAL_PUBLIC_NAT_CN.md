# Jiedian Manager 1.5.45：独立公网 IP / NAT 通用部署

## 模式说明

- **独立公网 IP**：直接在该 VPS 安装 Jiedian Manager，按正常安装向导选择 IPv4 / IPv6 / 双栈；不需要中转脚本。
- **NAT 落地 + 公网中转**：在公网中转机运行 `deploy_nat_relay.sh`，在 NAT 落地机运行 `deploy_nat_landing.sh`。两端建立 WireGuard 隧道；中转机用 nftables 将 TCP 和 UDP 端口透明 DNAT 到落地机。TUIC、Shadowsocks 2022 等 UDP 协议和 TCP 协议均走同一转发面，不依赖 Cloudflare、VLESS WS 或 Reality 二次封装。

此通用 NAT 模式目前使用 IPv4 WireGuard 隧道地址 `10.77.0.1/24`，面向 Debian / Ubuntu + systemd。公网中转机需要可入站的公网 IPv4，NAT 落地机只需要能够主动向中转机发起 UDP 出站。若 ISP / 云厂商完全阻断 UDP，WireGuard 隧道无法建立；请先更换允许 UDP 的中转网络。

## 部署顺序

### 1. 公网中转机

将完整 ZIP 解压到中转机，然后：

```sh
cd /root/Jiedian_Manager_v1.5.45
sudo sh deploy_nat_relay.sh --init
```

默认转发 TCP/UDP `10000-65535`，并排除 WireGuard UDP `51820` 和你输入的 SSH 管理端口（默认 `22`）。该范围覆盖 Jiedian Manager 默认协议端口分配区间。请在云安全组放行：

- UDP 51820：WireGuard 隧道入口。
- TCP 10000-65535：协议入口。
- UDP 10000-65535：协议入口（包括 TUIC / SS2022）。
- TCP 22 或你实际使用的 SSH 管理端口。

脚本会输出中转机公网 IP、WireGuard 公钥及落地机 peer 添加方式。

### 2. NAT 落地机

把完整 ZIP 上传并解压到 NAT 落地机：

```sh
cd /root/Jiedian_Manager_v1.5.45
sudo sh deploy_nat_landing.sh --init
```

按提示输入中转机公网 IP/域名、UDP 51820 和中转机公钥。脚本会生成落地机 WireGuard 公钥。

### 3. 回到中转机登记落地机

```sh
cd /root/Jiedian_Manager_v1.5.45
sudo sh deploy_nat_relay.sh --add-peer <落地机公钥>
sudo sh deploy_nat_relay.sh --status
```

检查 `latest handshake` 是否出现，并确认 `transfer` 字节数增长。落地机也可运行：

```sh
sudo sh deploy_nat_landing.sh --status
```

### 4. 在 NAT 落地机安装 Jiedian Manager

在 NAT 落地机照常安装 Jiedian Manager 1.5.45。安装向导中的：

- 节点 IP 模式选择 **IPv4**。
- 源站公网 IPv4 填写 **中转机公网 IPv4**（不是 NAT 落地机的内网地址，也不是运营商共享出口地址）。
- 协议端口使用默认随机范围 `10000-65535`；不要手动把协议端口设为中转机 WireGuard UDP 51820。
- NAT 落地机上的协议服务必须监听 `0.0.0.0` / IPv4 通配地址，才能接收隧道转发流量。

节点分享链接将使用中转机公网 IPv4；客户端连接中转机相同端口，转发规则再将 TCP/UDP 数据送到 NAT 落地机。若 VLESS WS TLS 使用单独的连接地址，可在 `sb-manager` 菜单“节点连接 IP / 优选 IP”中将该地址设为中转机公网 IP。

**证书提示：** HTTP-01 需要公网 TCP/80 到落地机；当前默认转发范围从 10000 开始，不包含 80。NAT 部署建议使用 DNS-01 证书验证。若确实需要 HTTP-01，必须另行安排 TCP/80 转发，且确保中转机没有占用该端口。

## 端口范围及防火墙

- 默认端口区间覆盖管理器默认随机协议端口；WireGuard UDP 51820 被明确排除，避免转发规则抢占隧道监听。
- 脚本会询问 SSH 管理端口并从转发集合中排除；自定义 SSH 端口请准确填写。
- 云安全组与本机防火墙都必须允许对应 TCP/UDP 端口。UFW / firewalld 的转发策略可能另行限制 FORWARD；部署后应检查转发策略与 `nft list ruleset`。
- 中转机对转发流量执行 SNAT，确保 NAT 落地机的响应经 WireGuard 回到中转机；因此落地服务日志中看到的客户端源地址可能是隧道地址，而不是原始客户端 IP。

## 运行与卸载检查

```sh
# 中转机
wg show jiedian0
nft list table ip jiedian_nat_relay
nft list table inet jiedian_nat_relay
systemctl status wg-quick@jiedian0 jiedian-nat-relay-firewall

# 落地机
wg show jiedian0
systemctl status wg-quick@jiedian0
```

脚本使用独立接口 `jiedian0`、独立 WireGuard 密钥和独立 nftables 表，不覆盖 Jiedian Manager 的 sing-box 配置。不要删除 `/etc/wireguard/jiedian0.key` 或将私钥复制到另一台服务器。

## 性能与安全边界

- 这是通用 L3/L4 TCP+UDP 转发，不是协议层代理；它不会自动优化跨境路由。实际吞吐取决于中转机到 NAT 落地机的路径、两端带宽、丢包和 CPU。
- 中转机需要承担双向流量和额外一跳，建议按峰值流量购买足够带宽/流量，并在真实客户端运营商网络做晚高峰测试。
- WireGuard 两段链路使用密钥加密；但公网中转机终止 WireGuard 并执行 NAT 转发，属于可信网络节点。应用协议自身的 TLS / 加密仍应保持开启。
- `--self-test` 只检查脚本接口和静态结构，不代表真实 VPS 的 UDP 可达、隧道握手、云安全组或端到端节点可用。必须完成上述 `latest handshake` 和客户端连接验证。

## 原有 Cloudflare 双机脚本

`deploy_relay.sh` / `deploy_landing.sh` 保留原有 Cloudflare WS TLS → VLESS Reality 专用方案；本次新增的 `deploy_nat_relay.sh` / `deploy_nat_landing.sh` 才是通用 TCP+UDP NAT 转发方案。


从 1.5.45 起，以上部署脚本已集成到主菜单「中转 / 落地部署中心」（选项 31），也可执行 `sb-manager network`。
