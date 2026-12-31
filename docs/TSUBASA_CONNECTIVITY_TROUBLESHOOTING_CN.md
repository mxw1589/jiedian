# Tsubasa / Yamabiko 连通性与延迟排查（1.5.51 Hotfix 3）

## 先分清问题在哪一端

Tsubasa 服务端负责接收隧道流量、转发和 NAT；Yamabiko 客户端负责本机 TUN、DNS 与路由策略。`tsubasa://` 分享链接只包含节点凭据和入口信息，不会自动把客户端的路由策略改成全局全隧道。因此，单纯导入链接并不能保证 Google / YouTube 一定走隧道。

## 1. 在 VPS 上运行诊断

```sh
sb-manager tsubasa diagnose
```

诊断会检查：

- `exit.toml` 的官方配置预检；
- Tsubasa 服务是否运行；
- 配置端口是否有监听 socket；
- IPv4 转发和 VPS 默认出站路由；
- VPS 自身能否解析并建立到 `google.com`、`youtube.com` 的 HTTPS 连接；
- NAT / 防火墙规则摘要及相关服务日志。

如果 VPS 自己都无法访问 Google / YouTube，客户端配置无法单独修复 VPS 出口问题；应先处理 VPS 提供商网络、DNS、出站策略或更换出口节点。

注意：该诊断只验证 VPS 本机网络，不会模拟真实客户端隧道，也不能代替客户端侧测试。

## 2. 生成完整 Yamabiko 客户端配置

旧版 `sb-manager tsubasa links` 只输出 `tsubasa://` 分享链接。分享链接不会携带 Yamabiko 的完整路由、DNS、FEC 和多路径设置。Hotfix 3 新增配置文件生成命令：

```sh
# 便携默认配置：UDP
sb-manager tsubasa profile device1 udp

# 仅当客户端网络限制 / 丢弃 UDP 时再测试 fake-TCP 自动切换
sb-manager tsubasa profile device1 faketcp-auto
```

生成位置：

```text
/root/tsubasa-client-profiles/yamabiko-device1-udp.toml
/root/tsubasa-client-profiles/yamabiko-device1-faketcp-auto.toml
```

文件权限为 `0600`，目录权限为 `0700`。配置包含设备密码，必须当作私钥保管；不要发到公开群组或工单。文件可通过 SSH/SFTP 安全复制到客户端。设备撤销后，旧配置失效：

```sh
sb-manager tsubasa remove device1
```

生成的客户端配置使用：

- `route.domestic = "none"`：不把任何国家/地区的地址默认绕过隧道；
- DNS `1.1.1.1` 和 `8.8.8.8`；
- `fec.enabled = true`：与服务端 FEC 匹配；
- `paths = 4`：同时测量多条路径；
- `tun-mtu = 1380`、包重排；
- TLS-prefix obfuscation；
- 指定设备在 `peers.toml` 中的固定隧道 IPv4。

默认使用 `udp`，因为它通常开销更低且跨平台。若网络对 UDP 限速、丢弃或阻断，再试 `faketcp-auto`。Windows 客户端使用 fake-TCP 需要 Yamabiko 官方说明中的 WinDivert 组件；没有 WinDivert 时请使用 UDP 配置。服务端已启用 `transport = "auto"`，可以接受 UDP 与 fake-TCP。

## 3. 客户端启动与关键日志

- Windows：以管理员身份打开终端，在 Yamabiko 程序目录运行 `yamabiko.exe -config yamabiko-device1-udp.toml`。若使用 GUI，请在其设置中确认同样的路由、DNS、FEC 和 transport 设置。
- Linux：以 root / sudo 运行 `yamabiko -config yamabiko-device1-udp.toml`。
- 暂时关闭其他 VPN / 代理，先做单层隧道测试；上游不建议把 Yamabiko 放在另一个代理客户端后面。
- Yamabiko 日志应出现 `the exit takes streams`。若出现 `PACKET MODE, NOT STREAMS`，或完全没有 streams 协商提示，先更新客户端和 VPS 服务端，再检查服务端 `/etc/tsubasa/exit.toml` 是否仍有 `streams = true`。
- 如果客户端显示 TUN 创建失败，检查是否以管理员身份运行；Windows 需要允许安装网络适配器，Linux 需要 `/dev/net/tun` 与 NET_ADMIN。

## 4. Google / YouTube 仍打不开时

1. 打开 Yamabiko 面板的 **Names** 页面，分别查询 `google.com`、`youtube.com`、`googlevideo.com`、`googleapis.com`，确认决定结果是 tunnel / proxy，而不是 direct 或 block。
2. 打开 **Connections** 页面，确认浏览器连接使用当前 Tsubasa exit；若浏览器启用了自带的安全 DNS / DoH，先临时关闭或改为系统 DNS进行对照测试。
3. 在客户端确认 DNS 使用隧道内的 `1.1.1.1` / `8.8.8.8`；如只有域名失败、直接访问已知 IP 正常，优先排查 DNS。
4. 如果只有网页打开一部分后停住，检查 Yamabiko 日志是否出现 `flows to ... are cut after ... datagrams`。这是路径或网络设备切断长流的迹象；可先试 `faketcp-auto`。若网络仅允许特定目的端口，需按上游文档配置可用的 server ports / look，不能盲目占用 VPS 的 443 或 8443。
5. 如果 VPS 诊断成功、客户端 Names 显示 tunnel、但连接仍失败，请保存客户端日志中相关错误行，并提供客户端系统、Yamabiko 版本、VPS 诊断输出（删除公网 IP、设备密码和 `tsubasa://` 链接后再发）。

## 5. 关于延迟

Tsubasa 主要改善丢包、乱序和多路径质量，不会让物理线路的基础往返时延低于网络本身。`paths = 4` 与 FEC 可能降低丢包造成的卡顿和重传等待，但在干净网络上，多路径和纠错也有额外开销。若只追求最低 ping，应该比较直连 RTT、UDP profile 和 fake-TCP profile，而不是默认认为 fake-TCP 一定更快。

## 上游依据

- Yamabiko 使用说明与完整客户端配置：<https://github.com/AFK-in-RL/yamabiko>
- Tsubasa 服务端配置与 streams / gateway / multi：<https://github.com/AFK-in-RL/tsubasa/blob/main/deploy/exit.toml.example>
- Tsubasa 官方排障：<https://github.com/AFK-in-RL/tsubasa/blob/main/docs/setups.md>
