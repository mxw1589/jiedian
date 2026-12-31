# Jiedian Manager 1.5.51 发布说明

## 新增

- Tsubasa 作为独立 IPv4 全 IP VPN 服务接入，服务端采用官方 `tsubasa-tun`，客户端使用 Yamabiko。
- 安装 Tsubasa 314.03 Linux amd64 / arm64 发行包，校验上游公布的 SHA-256。
- systemd / OpenRC 服务管理，启动、停止、重启、状态、日志、签名更新和卸载。
- 每台客户端独立密码与隧道 IPv4，设备添加 / 撤销 / 链接导出，最多 64 台。
- Tsubasa 与 sing-box 生命周期分离；更新网页配置或覆盖 sing-box 协议时不删除 Tsubasa。

## 兼容性

原有 sing-box 协议、多中转、WARP、订阅和节点导出逻辑保持原有功能。1.5.51 当前仅配置 IPv4；双栈 IPv6 暂未集成。Tsubasa 需要 `/dev/net/tun`、NET_ADMIN / NET_RAW 和 nftables / iptables，不支持未开放 TUN 的受限容器。

## 许可证

Tsubasa / Yamabiko 使用 PolyForm Noncommercial 1.0.0；商业使用需单独授权。请阅读 `docs/TSUBASA_INTEGRATION_CN.md`。


## 1.5.51 Hotfix 1（2026-12-31）

修复网页安装器在 schema 13 配置校验中的 jq 字段作用域错误。此前校验 Tsubasa 端口、连接地址和隧道网段时，`text` 检查作用在整个 JSON 对象上，导致网页生成的配置被误判为格式错误；现在改为分别校验对应字段。未改变协议选择、旧协议保留策略或服务运行逻辑。


## 1.5.51 Hotfix 2（2026-12-31）

修复 Tsubasa 全新安装时的预检顺序错误：预检阶段会在 `/etc/tsubasa` 中安全创建缺失的空 `peers.toml`，再校验普通文件类型并设置 `root:root` / `0600` 权限。已有设备列表不会被清空；符号链接仍会被拒绝。此修复不改变现有协议或旧协议保留策略。
