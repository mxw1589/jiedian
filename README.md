# Jiedian Manager 1.5.51

## 1.5.51：Tsubasa 独立 VPN 集成

- 新增 Tsubasa `tsubasa-tun` IPv4 全 IP VPN 服务，独立于 sing-box 入站和配置；本版本尚未集成 IPv6 双栈 peer 地址。
- 固定使用经官方发布页校验的 Tsubasa 314.03 Linux amd64 / arm64 发行包；安装时逐个架构核对官方 SHA-256。
- 服务端启用 `gateway`、`streams`、`fec`、`multi` 和 `transport=auto`；systemd / OpenRC 均可管理。
- 每台客户端设备有独立密码与固定隧道 IPv4；最多 64 台，可添加、撤销和重新导出 `tsubasa://` 链接。
- Hotfix 3 新增完整 Yamabiko 客户端 TOML 生成（全隧道路由、DNS、FEC、4 paths、UDP / faketcp-auto 双模式）和 VPS Google / YouTube 出站诊断。
- Tsubasa 与 sing-box 分离：不勾选 Tsubasa 不会删除已有 Tsubasa 服务；sing-box 的保留 / 覆盖策略不修改 Tsubasa。
- 原有 Trojan、AnyTLS、VLESS、NaiveProxy、Shadowsocks 2022、Snell v6、TUIC、WARP、多中转和订阅功能保持原有实现。

## 安装 / 升级

```bash
unzip -o Jiedian_Manager_v1.5.51.zip
cd Jiedian_Manager_v1.5.51
sha256sum -c SHA256SUMS.txt
sh install_jiedian_1.5.51.sh --check
sh install_jiedian_1.5.51.sh
```

默认保留已有节点、证书、密钥和旧 `jiedian0`。已有安装默认只原地更新管理器；只有显式使用 `--replace` 才会应用预设覆盖协议。
管理器更新和订阅维护：

```bash
sb-manager update --check
sb-manager update
sb-manager version
sb-manager subscription update
sb-manager subscription rotate
```

`update --check` 只检查远程版本和完整性，不修改已安装管理器；正式更新使用 `sb-manager update`。

网页安装器也可勾选 Tsubasa VPN。首次安装创建 `device1`；服务端需要 Linux `/dev/net/tun`、NET_ADMIN / NET_RAW 能力、nftables 或 iptables，并使用 TCP + UDP 监听端口。VPS 云安全组 / 服务商防火墙也必须放行该端口的 TCP 和 UDP。

## Tsubasa 管理

```bash
sb-manager tsubasa links
sb-manager tsubasa subscription
sb-manager tsubasa profile laptop udp
sb-manager tsubasa profile laptop faketcp-auto
sb-manager tsubasa diagnose
sb-manager tsubasa add laptop
sb-manager tsubasa remove laptop
sb-manager tsubasa status
sb-manager tsubasa logs
sb-manager tsubasa update
sb-manager tsubasa uninstall
```

客户端可继续导入官方 `tsubasa://` 链接；该链接不是 sing-box / Clash 节点，也不会自动修改 Yamabiko 路由。推荐使用 `sb-manager tsubasa profile device1 udp` 生成完整客户端 TOML；若客户端网络限制 UDP，再试 `sb-manager tsubasa profile device1 faketcp-auto`（Windows 需 WinDivert）。运行 `sb-manager tsubasa diagnose` 检查 VPS 端出站、DNS 和服务状态。当前仅配置 IPv4 隧道；Yamabiko 默认阻止未配置进隧道的全局 IPv6 流量，避免旁路。更多说明见 `docs/TSUBASA_INTEGRATION_CN.md` 和 `docs/TSUBASA_CONNECTIVITY_TROUBLESHOOTING_CN.md`。
Tsubasa IP 订阅可在 Tsubasa-only 或混合安装中启用：`sb-manager subscription setup [公网IP]`。随后 `sb-manager tsubasa links` 会同时显示官方单设备链接和 `https://<IP>:8443/sub/<token>/tsubasa.txt` 订阅 URL；Yamabiko 的 Subscriptions 可导入该 URL，peer 增删后刷新即可同步。订阅 URL 含 bearer token，应按密码保管。订阅 URL 可使用公网 IPv4 或 IPv6；feed 内 Tsubasa 节点地址默认沿用安装时配置的域名 / IPv4，可用 `SB_TSUBASA_LINK_HOST` 覆盖。Tsubasa 隧道 peer 地址仍为 IPv4。详见 `docs/TSUBASA_INTEGRATION_CN.md`。

## Cloudflare WARP / WireProxy

Linux VPS 可使用 WireProxy 用户态 WireGuard 后端接入 WARP：

```sh
sb-manager warp wireproxy-install
sb-manager warp status
sb-manager warp repair
```

启用或停用 sing-box 的 WARP 出站：

```sh
sb-manager warp enable
sb-manager warp disable
```

### Google / Gemini / YouTube 一键域名分流

该分流规则覆盖 Google 搜索、Gemini、YouTube 视频与 API 常见域名（包括 `googlevideo.com`、`googleapis.com`），由 WARP 出站承载；规则与 Tsubasa 独立。

```sh
sb-manager warp enable
sb-manager warp disable
```

## 许可证提示

Tsubasa 与 Yamabiko 使用 PolyForm Noncommercial 1.0.0。个人非商业用途可按该许可证使用；商业用途须先取得作者单独授权；请结合实际用途阅读 PolyForm Noncommercial 1.0.0 完整条款，不要仅凭组织形式判断许可范围。Jiedian Manager 不授予 Tsubasa / Yamabiko 的商业使用权。上游说明其握手设计尚未经过独立安全审计，应将其视为私有链路保护，而不是已独立审计的公共传输协议。

## 相关文档

- `docs/TSUBASA_INTEGRATION_CN.md`
- `docs/TSUBASA_CONNECTIVITY_TROUBLESHOOTING_CN.md`
- `THIRD_PARTY_NOTICES.md`
- `docs/RELEASE_1.5.51.md`
- `docs/TEST_REPORT_1.5.51.md`
- `docs/MULTI_RELAY_LANDING_CN.md`

### 快捷切换节点 IP 类型

在 VPS 上运行 `sb-manager`，选择 **33**，或者直接运行以下命令。

```sh
sb-manager nodes ip
sb-manager nodes ip ipv4
sb-manager nodes ip ipv6
sb-manager nodes ip dual
sb-manager nodes ip dual 你的公网IPv4 你的公网IPv6
```

运行 `sb-manager nodes ip dual auto` 可重新检测 IPv4。命令行会优先使用指定的公网映射地址、已保存的公网 IPv4 或网卡上的公网 IPv4。缺少本地公网 IPv4、但存在原生 IPv4 路由时，会通过 IPv4 HTTPS 查询当前公网出口。NAT 的公网出口可能与入站映射地址不同，此时请使用服务商提供的入站地址。只指定 IPv6 时，IPv4 参数位置填写 `-` 以沿用现有地址或自动检测。选择双栈时，两族都需要原生路由和公网入口。NAT VPS 需填写服务商提供的入站映射地址并配置端口转发。切换会重新应用监听配置并重启 sing-box，沿用现有协议、端口和凭据。直连 WS 会同时导出所选地址族的公网入口和匹配的优选入口。成功后刷新客户端订阅。

### 使用 ZIP 内的网页选择双栈

打开 ZIP 内的 `index.html`，选择 **IPv4 + IPv6**。在 VPS 上解压完整 ZIP，进入解压目录后粘贴网页生成的命令。命令会校验并使用同目录的管理器。若使用 NAT IPv4，请在网页填写服务商提供的公网映射地址。只安装 Argo 时请选择自动检测，Argo 的客户端入口由其隧道域名提供。
