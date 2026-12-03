# Snell v6 使用与导入说明

## 协议支持

本项目使用 sing-box 内置 Snell v6 inbound/outbound，不安装独立 Snell 服务端。根据 sing-box 官方配置文档，Snell inbound/outbound 从 sing-box 1.14.0 开始支持；version 6 需要 PSK（12–255 字节）并使用 `mode`。

官方文档：
- https://sing-box.sagernet.org/configuration/inbound/snell/
- https://sing-box.sagernet.org/configuration/outbound/snell/
- https://github.com/MetaCubeX/mihomo/releases/tag/v1.19.34

## 项目生成的服务端参数

| 参数 | 默认 / 来源 | 说明 |
|---|---|---|
| version | `6` | Snell v6 |
| listen_port | 网页输入或自动分配 | TCP 监听端口 |
| psk | 自动生成 32 字节随机值 | 需要与客户端一致 |
| mode | `default` | 推荐，使用默认流量整形模式 |
| mode 可选 | `unshaped` | 不使用默认整形，但仍保留 AEAD 加密 |

项目不开放 `unsafe-raw`，因为该模式会移除加密层。

## 客户端配置和订阅

- `/etc/sing-box/snell-v6-client-primary.json`
- `/etc/sing-box/snell-v6-client-ipv6.json`（配置了独立 IPv6 地址时）
- `/etc/sing-box/snell-v6-mihomo.yaml`（Mihomo 1.19.34+，包含当前选择的地址族）

配置文件包含 PSK，权限为 `0600`。通过 SSH/SFTP 下载。若已启用 HTTPS IP 订阅，运行 `sb-manager nodes` 可查看 `sing-box.json` 与 `mihomo.yaml` 的完整地址。使用 Clash Verge 时，查看它实际运行的 **Mihomo 内核版本**，达到 1.19.34 后导入 `mihomo.yaml`。旧版客户端使用原来的 `clash.yaml` 链接，该链接只提供旧版支持的协议。

## 导入步骤

1. 在网页上勾选 Snell v6。如只使用 Snell，取消勾选 Argo WS。已有 VPS 可运行 `sb-manager install` 原地部署新版配置，原有端口、PSK 和 mode 会保留。
2. 运行 `sb-manager nodes` 查看地址、端口、mode、订阅链接和本地配置路径。订阅未启用时，使用 SFTP 或 SCP 下载本地配置。
3. 在 sing-box 1.14.0+ 中导入 JSON，或在 Mihomo 1.19.34+ 中导入 YAML，启用后选择 Snell 节点。sing-box 的本地 HTTP/SOCKS 代理为 `127.0.0.1:2080`，Mihomo 为 `127.0.0.1:7890`。
4. 合并到现有 sing-box 配置时，将 Snell outbound 添加到 `outbounds`，再更新所需路由。

## 手动配置时需要的字段

- Server：VPS 公网 IP 或直连域名
- Server Port：管理器显示的 TCP 端口
- Version：6
- PSK：管理器生成的 PSK
- Mode：与服务端一致，默认为 `default`

对应的 sing-box outbound 示例（将占位值替换为实际信息）：

```json
{
  "type": "snell",
  "tag": "snell-v6",
  "server": "2001:db8::1234",
  "server_port": 23456,
  "version": 6,
  "psk": "替换为管理器生成的PSK",
  "mode": "default"
}
```

如果已有 sing-box 客户端配置，请把这个对象合并到现有 `outbounds` 数组，并将 `route.final` 或对应路由规则指向 `snell-v6`；不要用这个片段覆盖完整配置。

本项目不生成非标准或未经验证的 `snell://` 分享链接。

## 网络与防火墙

- 放行 Snell 监听 TCP 端口。标准 Snell v6 的 UDP 通过 TCP 承载，不需要另开同端口 UDP 入站；客户端应启用 UDP 网络支持。
- 如果使用 NAT，确保客户端填的是对外的公网地址和端口，且公网 TCP 端口转发到 VPS 的 Snell 监听端口。若两个端口不同，导入后编辑客户端的端口。
- IPv6-only VPS 只能被具备 IPv6 连通性的客户端直接访问；IPv4-only 客户端需要 IPv4 网关 / NAT 转发。
- 不需要 TLS 证书、SNI、Reality、Cloudflare DNS Token 或独立 Snell 二进制。

## PSK 轮换

在 `sb-manager` 菜单 20 中选择 Snell v6，进入专属参数设置。PSK 留空保持原值，输入 `-` 生成新 PSK。轮换后旧客户端配置会失效，需要重新下载并导入新的 JSON。
