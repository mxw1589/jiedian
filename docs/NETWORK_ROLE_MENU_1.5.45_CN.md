# Jiedian Manager 1.5.45：中转 / 落地部署中心

升级后在管理菜单选择 **31. 中转 / 落地部署中心**，或执行 `sb-manager network`。

## 可用角色

- 公网中转：`sb-manager network relay --init`，WireGuard + nftables，转发 TCP/UDP。
- NAT 落地：`sb-manager network nat-landing --init`，主动连接公网中转机。
- 状态：`sb-manager network status`。
- SS-2022 独立落地：`sb-manager network ss2022-landing --init`。
- 旧式 VLESS Reality 落地：`sb-manager network reality-landing`。
- 旧式 Cloudflare WS TLS 中转：`sb-manager network ws-relay`。

网络角色脚本安装在 `/usr/local/libexec/sb-manager/network/`，与主 sing-box 配置隔离，不覆盖 `/etc/sing-box/config.json`、manager.json 或现有节点。

## 通用 NAT 顺序

1. 在有独立公网 IPv4 的中转机执行 `sb-manager network relay --init`。
2. 在 NAT 落地机执行 `sb-manager network nat-landing --init`，输入中转公网 IP、UDP 51820 和中转公钥。
3. 将落地公钥复制回中转机执行 `sb-manager network relay --add-peer <落地公钥>`。
4. 两端执行 `sb-manager network status` / 对应角色 `--status`，确认 `latest handshake`。
5. NAT 落地机安装正常 Jiedian 节点时，节点对外 IPv4 使用中转机公网 IP，协议监听端口必须在中转机转发范围内。

中转机云安全组需放行 UDP 51820，以及配置的 TCP/UDP 节点端口范围；SSH 端口会从转发集合排除。此功能要求 Debian/Ubuntu + systemd，WireGuard UDP 必须可达。

## 说明

- 独立公网 IP 服务器仍可直接安装 Jiedian，不必配置 NAT 隧道。
- SS-2022 独立落地是单独服务，不会覆盖主管理器配置；端口 TCP/UDP 均需在云安全组开放。
- 旧式 WS TLS / Reality 双机脚本保留兼容；它们不是通用 UDP 转发，TUIC 应优先使用 WireGuard NAT 中转模式。
- 脚本静态自检不代表真实 VPS 互通。上线前需验证 WireGuard 握手、端口连通和客户端端到端连接。
