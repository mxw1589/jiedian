# Jiedian Manager 1.5.38 — WARP WireProxy Endpoint Family Repair

## 变更

- 诊断日志中的 `address family not supported by protocol` 表明 WireProxy/WireGuard 在 UDP bind / peer endpoint 发送阶段遇到本机不支持的地址族。单凭这条错误不能判断究竟是 IPv4 还是 IPv6 不可用，因此不硬编码某一种网络环境。
- 安装和修复时检查 WGCF peer Endpoint 的 DNS A/AAAA、系统对应地址族 UDP socket 和路由。双栈均可用时优先 IPv4；IPv4 不可用时再尝试 IPv6；两者都不可用则拒绝改写和启动。
- 将解析后的数值 Endpoint 写入独立的 `wgcf-profile-wireproxy.conf`。原始 `wgcf-profile.conf` 不被覆盖，仍可供 sing-box 全局 WireGuard 出站功能使用。
- WireProxy 配置先执行 `wireproxy -n` 预检，再原子替换；systemd 服务增加 StartLimit，避免故障重启风暴。
- 新增 `sb-manager warp repair` / `sb-manager warp fix`，以及菜单中的修复入口。修复后必须通过 SOCKS5 Cloudflare trace (`warp=on` / `warp=plus`) 才算后端健康；若后端配置、启动或健康检查失败且旧分流曾启用，会自动关闭分流、恢复 Direct，并保留已保存域名后缀。

## Google / Gemini / YouTube

README 中新增一段可一次复制执行的命令：先 `sb-manager warp repair`，再添加 Google、Gemini、YouTube 相关域名后缀，最后启用和诊断。未匹配流量继续 `direct`。域名分流仍为 TCP-only，UDP/QUIC、普通 DNS、裸 IP 和 ECH 隐藏 SNI 不保证命中。

## 保留的行为

- 不创建 `wg0`，不替换 VPS 默认路由。
- 不启用全局 WARP 出站。
- 不更改原始 WGCF 私钥/公钥/AllowedIPs/接口地址；只对 WireProxy 派生副本的 Peer Endpoint 做 IP 固定。
- 继续保留 v1.5.37 Naive IP-only：Naive `server` 使用配置的 VPS 源站 IP，TLS 域名只在 `tls.server_name`。

## 环境验证边界

本次自动化测试覆盖地址族选择、派生 profile、Shell 语法、README 命令和项目回归测试。没有在用户的 RackNerd VPS 上执行真实 WireGuard UDP 握手，因此不能声称远端 WARP 已恢复。部署后应执行：

```sh
sb-manager warp repair
sb-manager warp diagnose
sb-manager domain list
```

只有诊断显示 WireProxy active、SOCKS5 Cloudflare trace 为 `warp=on/plus`、sing-box 配置校验通过，才应启用分流。
