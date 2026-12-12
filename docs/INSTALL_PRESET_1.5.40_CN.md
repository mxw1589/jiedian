# Jiedian 1.5.40 一键安装预设

本版本将所有 ACME 新签发证书的密钥曲线改为 ECDSA P-384（`ec-384`），兼容 acme.sh 3.1.8 及更新版本；不会通过 `--force` 绕过 P-256 拒绝策略。

## 适用范围

本预设通过 `install-web-config` 应用 schema 12 配置。已有安装会先备份，再按本预设重建协议配置。

## 本次协议选择

- Trojan：启用
- 直连 WS TLS：启用
- Argo WS TLS：启用，Quick Tunnel 模式
- Shadowsocks 2022：启用
- NaiveProxy：启用。Karing 或 sing-box 优先使用源站 IP 加独立 TLS SNI 的 `naive-client.json` 或 `naive.json` 订阅；1.5.40 导出时会移除旧配置遗留的 Naive `insecure` 字段。升级后需在客户端删除旧 Naive 节点并重新导入。
- TUIC v5：启用，BBR 拥塞控制；需要放行 UDP 端口
- AnyTLS、VLESS Reality、AnyTLS Reality、Snell v6：覆盖安装时移除这些已有入站。
- `protocol_policy=replace`：仅启用本预设选中的协议，重新应用本次参数。
- 节点 IP 模式：双栈优先，缺少一个地址族时按管理器逻辑降级
- 证书方式：HTTP-01
- 原预设保留 `ws_server=edge.mouwei.dpdns.org`、`tls_domain=lamhzero.mouwei.dpdns.org` 和节点前缀 `lamh日本`

## 部署

解压完整 ZIP，在 VPS 上将整个项目目录放好，并以 root 执行。协议安装在后台运行，SSH 断开后仍会继续；如果中断当前等待，可重新 SSH 后查看 `/var/log/sb-manager-installer/` 中的日志和状态：

```sh
chmod +x install_jiedian_1.5.40.sh
./install_jiedian_1.5.40.sh
```

先做不修改系统的完整性检查：

```sh
./install_jiedian_1.5.40.sh --check
```

可选参数：

```sh
./install_jiedian_1.5.40.sh --no-warp
./install_jiedian_1.5.40.sh --enable-warp
```

默认在协议安装完成且当前 SSH 终端仍连接时，询问是否启用 WARP 全局出站。首次 WARP 注册需要在终端阅读并接受 WGCF 显示的服务条款。如果 SSH 断开后后台安装自行完成，脚本无法再向你询问 WARP；重新连接后手动运行 `sb-manager warp outbound enable` 即可。WARP 不是入站协议，不写进网页 schema 12 的 `protocols` 对象；它通过管理器命令单独启用：

```sh
sb-manager warp outbound enable
sb-manager warp outbound status
sb-manager warp outbound disable
```

WARP 全局出站目前由管理器限定为 Debian/Ubuntu + systemd，支持 x86_64 / arm64。Alpine、非 systemd 或其他 CPU 架构仍可安装协议，但脚本会跳过自动 WARP 启用。WARP 全局出站与现有 WARP 域名分流互斥；检测到域名分流已启用时，脚本不会自动关闭它。


## Google / Gemini / YouTube 指定域名走 WARP

本版本新增 `sb-manager warp repair`，会根据 VPS 当前可用的 IPv4 / IPv6 UDP Socket 和路由选择 WGCF Peer Endpoint 地址族，并重新生成 WireProxy 派生配置。原始 WGCF profile 不会被覆盖。修复必须通过 SOCKS5 Cloudflare trace 健康检查后，才能启用域名分流。

```sh
sb-manager warp repair && \
 sb-manager domain add \
  google.com gemini.google.com googleapis.com gstatic.com \
  googleusercontent.com clients6.google.com withgoogle.com \
  youtube.com youtube-nocookie.com youtu.be googlevideo.com \
  ytimg.com ggpht.com gvt1.com gvt2.com gvt3.com && \
 sb-manager warp enable && \
 sb-manager warp diagnose gemini.google.com && \
 sb-manager warp diagnose www.youtube.com
```

未匹配的域名继续走 Direct，不会启用 WARP 全局出站。域名分流仍只处理 TCP；UDP/QUIC、普通 DNS、裸 IP 和 ECH 隐藏 SNI 不保证命中。

## 网络前提

- `lamhzero.mouwei.dpdns.org` 必须是你拥有或获准管理的域名，并解析到 VPS 可达地址。
- HTTP-01 证书签发要求公网 TCP 80 可达；如有防火墙或云安全组，请允许验证流量。
- TUIC v5 使用 QUIC/UDP，需同时放行系统防火墙和云安全组中自动分配的 UDP 端口。
- `edge.mouwei.dpdns.org` 用作 WS 节点入口配置。请确认它的 DNS / 优选 IP 配置符合你的实际入口架构。
- 1.5.40 不再生成 `naive+https://` 标准 URI。请使用 `naive.json` 或本地 `naive-client*.json`；旧版手动导入的域名节点必须从客户端删除，再重新导入 IP + SNI JSON。

## 完成后检查

```sh
sb-manager nodes
sb-manager nodes check
sb-manager nodes tuic-copy
sb-manager warp outbound status
```

注意：脚本执行成功只证明安装、配置生成和服务检查阶段通过；实际 Naive TLS、TUIC UDP/QUIC、WS/Argo 和 WARP 出口仍需从外部客户端实测。


## Naive 节点导入（1.5.40）

Naive `server` 必须是 VPS 源站公网 IP，`tls.server_name` 保留证书域名。请使用 `naive.json` 或本地 `naive-client*.json`。标准 URI 已停用，旧 `/naive.txt` 返回 HTTP 410。


## 已有 VPS：不要用覆盖预设做版本升级

本文件介绍的是协议安装预设，配置文件采用 `protocol_policy=replace`。如果 VPS 已经运行 Jiedian Manager 并且需要保留现有协议、端口、UUID、密码和证书，请不要执行本页的正式安装命令。应从完整 ZIP 解压后运行：

```sh
sh scripts/update-manager-preserve.sh --check
sh scripts/update-manager-preserve.sh --repair-warp
```

该更新器只替换管理器和已安装的订阅 helper，不执行 `install-web-config`，也不重建 `manager.json` / `config.json`。
