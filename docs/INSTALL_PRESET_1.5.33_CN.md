# Jiedian 1.5.33 一键安装预设

## 适用范围

本预设将用户提供的旧版网页安装命令（原来固定 1.5.32）更新为 Jiedian 1.5.33。它不修改管理器核心协议实现，而是调用 1.5.33 已有的 `install-web-config` 接口应用 schema 12 配置。

## 本次协议选择

- Trojan：启用
- 直连 WS TLS：启用
- Argo WS TLS：启用，Quick Tunnel 模式
- Shadowsocks 2022：启用
- NaiveProxy：启用，标准分享链接仍为 `naive+https://`
- TUIC v5：启用，BBR 拥塞控制；需要放行 UDP 端口
- AnyTLS、VLESS Reality、AnyTLS Reality、Snell v6：本次不新增
- `protocol_policy=preserve`：未勾选的既有协议保留，不会因为本次配置而删除
- 节点 IP 模式：双栈优先，缺少一个地址族时按管理器逻辑降级
- 证书方式：HTTP-01
- 原预设保留 `ws_server=edge.mouwei.dpdns.org`、`tls_domain=lamhzero.mouwei.dpdns.org` 和节点前缀 `lamh日本`

## 部署

解压完整 ZIP，在 VPS 上将整个项目目录放好，并以 root 执行。协议安装在后台运行，SSH 断开后仍会继续；如果中断当前等待，可重新 SSH 后查看 `/var/log/sb-manager-installer/` 中的日志和状态：

```sh
chmod +x install_jiedian_1.5.33.sh
./install_jiedian_1.5.33.sh
```

先做不修改系统的完整性检查：

```sh
./install_jiedian_1.5.33.sh --check
```

可选参数：

```sh
./install_jiedian_1.5.33.sh --no-warp
./install_jiedian_1.5.33.sh --enable-warp
```

默认在协议安装完成且当前 SSH 终端仍连接时，询问是否启用 WARP 全局出站。首次 WARP 注册需要在终端阅读并接受 WGCF 显示的服务条款。如果 SSH 断开后后台安装自行完成，脚本无法再向你询问 WARP；重新连接后手动运行 `sb-manager warp outbound enable` 即可。WARP 不是入站协议，不写进网页 schema 12 的 `protocols` 对象；它通过管理器命令单独启用：

```sh
sb-manager warp outbound enable
sb-manager warp outbound status
sb-manager warp outbound disable
```

WARP 全局出站目前由管理器限定为 Debian/Ubuntu + systemd，支持 x86_64 / arm64。Alpine、非 systemd 或其他 CPU 架构仍可安装协议，但脚本会跳过自动 WARP 启用。WARP 全局出站与现有 WARP 域名分流互斥；检测到域名分流已启用时，脚本不会自动关闭它。

## 网络前提

- `lamhzero.mouwei.dpdns.org` 必须是你拥有或获准管理的域名，并解析到 VPS 可达地址。
- HTTP-01 证书签发要求公网 TCP 80 可达；如有防火墙或云安全组，请允许验证流量。
- TUIC v5 使用 QUIC/UDP，需同时放行系统防火墙和云安全组中自动分配的 UDP 端口。
- `edge.mouwei.dpdns.org` 用作 WS 节点入口配置。请确认它的 DNS / 优选 IP 配置符合你的实际入口架构。
- `protocol_policy=preserve` 会保留旧协议，但这不意味着旧证书、端口、云安全组规则或 DNS 配置自动正确；安装后仍须检查节点连通性。

## 完成后检查

```sh
sb-manager nodes
sb-manager nodes check
sb-manager nodes naive-copy
sb-manager nodes tuic-copy
sb-manager warp outbound status
```

注意：脚本执行成功只证明安装、配置生成和服务检查阶段通过；实际 Naive TLS、TUIC UDP/QUIC、WS/Argo 和 WARP 出口仍需从外部客户端实测。
