# Jiedian Manager 1.5.45

- 新增集成式「中转 / 落地部署中心」：主菜单选项 31，CLI `sb-manager network`。
- 安装器和原地升级器自动部署网络角色脚本到 `/usr/local/libexec/sb-manager/network/`。
- 新增 SS-2022 独立落地脚本，使用独立配置和 systemd 服务，不覆盖主节点配置。
- 保留 WireGuard + nftables 通用 NAT 中转/落地、VLESS Reality 落地及 Cloudflare WS TLS 中转。
- 原地升级默认保留现有节点端口、UUID、密码、证书及订阅状态。
