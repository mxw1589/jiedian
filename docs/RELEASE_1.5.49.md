# Jiedian Manager 1.5.50 发布说明

## 客户端 → 中转机：全协议入口转发

多中转管理器为每个 NAT Peer 增加转发模式：
- `all`（默认）：TCP + UDP；
- `tcp`：仅 TCP；
- `udp`：仅 UDP。

项目公开入站覆盖矩阵：

| 协议 | 传输 | 通用中转 |
|---|---|---|
| Trojan | TCP | 支持 |
| AnyTLS | TCP | 支持 |
| VLESS WS TLS | TCP | 支持 |
| Shadowsocks 2022 | TCP + UDP | 支持 |
| Snell v6 | TCP | 支持 |
| TUIC v5 | UDP / QUIC | 支持 |
| VLESS Reality | TCP | 支持 |
| NaiveProxy | TCP | 支持 |
| AnyTLS Reality | TCP | 支持 |
| VLESS WS Argo | Cloudflare Tunnel | 不走通用 L4；保持 Cloudflare Tunnel 路径 |

## 重要配置条件

1. 中转机对外监听的 TCP/UDP 端口范围必须覆盖落地机上所有节点监听端口。
2. 同一中转机上不同落地 Peer 的公网端口范围不能重叠。
3. 落地机上 Jiedian Manager 的新节点端口范围应设置在对应 Peer 范围内。
4. 客户端分享链接中的 server/address 应指向中转机公网 IP 或域名；TLS SNI、证书域名、Reality 参数仍使用落地服务配置。
5. 云安全组与主机防火墙必须放行对应 TCP/UDP 端口，以及 WireGuard UDP 监听端口。
6. 通用中转只转发 TCP/UDP，不支持任意 IP 协议；本项目公开代理入站均在该范围内。

## 向后兼容

1.5.48 及更早的 Peer 记录未包含 `transports` 字段时，自动按 `all`（TCP+UDP）解释，不要求删除或重建隧道。
