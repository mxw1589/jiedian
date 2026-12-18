# 中转 / 落地部署中心（1.5.46）

运行 `sb-manager network` 打开交互菜单。

| 菜单 | 用途 |
|---|---|
| 1–4 | WireGuard 公网中转、NAT 落地接入及状态检查 |
| 5 | sing-box SS-2022 独立落地 |
| 6 | sing-box VLESS Reality 落地 |
| 7 | sing-box Cloudflare WS TLS 中转 |
| 8 | Xray VLESS WS TLS → VLESS Reality 单落地 |
| 9 | Xray VLESS WS TLS → 多落地（SS-2022 / VLESS Reality） |
| 10–12 | 查看 Xray 节点、删除多落地规则、卸载 Xray 服务 |

## 命令行

```sh
sb-manager network
sb-manager network relay --init
sb-manager network nat-landing --init
sb-manager network xray-relay
sb-manager network xray-multi
sb-manager network xray-info
sb-manager network xray-delete
sb-manager network xray-uninstall
```

`xray-relay` 是首次创建单落地 WS+TLS 中转；`xray-multi` 用于增量添加多落地规则。若已存在 Xray 配置，单落地脚本会停止以避免覆盖；多落地脚本则保留已有配置并追加。

注意：Cloudflare WS TLS 只代理其支持的 HTTP(S) WebSocket 入口端口。WireGuard NAT 中转是独立的三层/四层 TCP/UDP 转发，不依赖 Cloudflare。
