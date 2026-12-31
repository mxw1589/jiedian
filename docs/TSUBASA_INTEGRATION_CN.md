# Tsubasa / Yamabiko 集成说明

## 架构与边界

Tsubasa 是独立 IPv4 全 IP VPN 服务，不是 sing-box 入站协议。1.5.51 为每台设备配置一个 IPv4 隧道地址；IPv6 不会自动通过 Tsubasa，客户端 IPv6 行为由 Yamabiko 自身配置决定。官方 Tsubasa 支持在 `tun-addr` 中增加 IPv6 地址，但本版本管理器尚未集成双栈地址分配和分享链接验证。服务端运行官方 `tsubasa-tun -mode server`，客户端使用 Yamabiko。`tsubasa://` 链接只导入 Yamabiko，不可作为 Clash / sing-box 分享 URI。

Jiedian Manager 1.5.51 固定下载官方 Tsubasa 314.03 Linux 发行包：

- Linux amd64：`tsubasa-314.03-linux-amd64.tar.gz`，SHA-256 `231b2512a50da41e0e3c6f26368c56453a38921fe8f68f9568b92ade9218e4a0`
- Linux arm64：`tsubasa-314.03-linux-arm64.tar.gz`，SHA-256 `5d8a8c819e7cb91ed290dddc67f0c2467b49c99c3f8c47595374fd7d4e92a57`

安装脚本在下载后校验归档 SHA-256，再检查归档内 `tsubasa-tun -version`。版本升级可运行 `sb-manager tsubasa update`，该命令调用官方程序自带的签名更新机制，然后重载服务。

## VPS 要求

- Debian / Ubuntu 或 Alpine Linux；systemd 或 OpenRC。
- amd64 或 arm64。
- `/dev/net/tun` 字符设备可用；宿主机 / 容器须授予 TUN 和 NET_ADMIN / NET_RAW 能力。
- 网关模式需要 nftables 或 iptables。
- 公网入口端口同时放行 TCP、UDP；默认 `15300`。还须在云安全组 / 服务商防火墙放行。
- 隧道网段必须是 RFC1918 私有 IPv4 CIDR，范围 `/16` 至 `/30`，默认 `10.9.0.0/24`。不要与 VPS、客户端所在 LAN、Docker 或其他 VPN 网段重叠。

受限容器若未暴露 `/dev/net/tun` 或未授予 NET_ADMIN，不能运行全 IP VPN；安装会在下载前停止并提示。

## 服务端设置

网页安装器中勾选 **Tsubasa VPN**，填写公网 DNS 域名或 IPv4、端口、私有 IPv4 隧道网段，并确认 PolyForm 许可。Tsubasa 可以单独安装，也可以与 sing-box 协议同时安装。

服务端配置位于 `/etc/tsubasa/exit.toml`，每台设备的密码和固定 IP 位于 `/etc/tsubasa/peers.toml`（权限 0600）。服务单元为 `tsubasa-tun.service`（systemd）或 `/etc/init.d/tsubasa-tun`（OpenRC）。服务端使用 `gateway=true`、`streams=true`、`fec=true`、`multi=true`、`transport="auto"`。

安装成功后运行：

```bash
sb-manager tsubasa links
```

每台设备有独立密码和固定 IP，最多 64 台。增加和撤销设备：

```bash
sb-manager tsubasa add laptop
sb-manager tsubasa remove laptop
```

变更会先原子写入设备文件，再通过服务 HUP 重新读取；重载失败时恢复原设备文件。撤销后旧密码不再被服务端接受。

其他命令：

```bash
sb-manager tsubasa status
sb-manager tsubasa logs
sb-manager tsubasa start
sb-manager tsubasa stop
sb-manager tsubasa restart
sb-manager tsubasa update
sb-manager tsubasa uninstall
```

`uninstall` 需要输入 `yes`，只移除 Tsubasa，不卸载 sing-box。停止服务时由 Tsubasa 自身回收 TUN、路由、转发和 NAT 状态。

## 客户端

1. 安装官方 Yamabiko 客户端 / GUI：<https://github.com/AFK-in-RL/yamabiko>。
2. 运行 `sb-manager tsubasa links`，复制目标设备对应的 `tsubasa://` 链接。
3. 在 Yamabiko 面板粘贴链接并启动服务。不要把链接导入 sing-box / Clash。
4. 建议客户端启用 FEC，并设置 `paths = 4`。链接由官方 `tsubasa-tun -link` 生成，包含设备密码、客户端网段和 `obfs=tls`；服务器根据设备密码将客户端映射到 `peers.toml` 中的固定 IP。Yamabiko 客户端建议设置 `transport = "faketcp-auto"`、`paths = 4`，并在 `[fec]` 下设置 `enabled = true`；服务端配置 `transport="auto"`、`fec=true`。fake-TCP 需要 Linux，或 Windows 上安装 Yamabiko 文档要求的 WinDivert；不具备条件时，请在 Yamabiko 中将 `transport` 设为 `udp`。
5. 如果需要真正的全球全隧道（不绕过中国等地区的地址段），在 Yamabiko 的 `[route]` 中设置 `domestic = "none"`。Yamabiko 默认值为 `cn`，会让中国注册的地址直连。
6. 本版本只给 Tsubasa 分配 IPv4 隧道地址，尚未集成 IPv6 双栈地址。Yamabiko 默认会阻止未配置进隧道的全局 IPv6 流量，避免 IPv6 从本地网络旁路；只有明确希望 IPv6 直连时才设置 `route.ipv6 = "direct"`。如需 IPv6 也经过 Tsubasa，需等待管理器增加双栈地址和 peer 映射支持。
7. 查看 Yamabiko 日志，确认出现 `the exit takes streams`，以确认 TCP Streams 正常协商。


## 安全注意

Tsubasa 上游明确说明，其握手协议是项目自行设计，尚未经过独立第三方审查。不要将它当作已经独立审计的公共传输协议；请先阅读上游 threat model，并仅用于你控制或获准使用的私有链路。每条 `tsubasa://` 链接都包含设备密码，应按凭据保管；链接泄露时立即运行 `sb-manager tsubasa remove <设备名>` 撤销该设备。

## 许可

Tsubasa 和 Yamabiko 的许可证为 PolyForm Noncommercial 1.0.0，不是 MIT / GPL / AGPL。非商业用途按许可证条款使用；商业用途须向作者取得单独授权。Jiedian Manager 只集成其官方发行包，不重新授权上游软件。
