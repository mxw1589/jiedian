# Jiedian Manager 1.5.49

## 1.5.49：多中转 / 多 NAT 落地管理

本版保留 1.5.48 的节点管理与协议能力，新增独立的多中转网络配置管理器：

- 一台机器可维护多个独立 WireGuard profile；每个 profile 使用独立接口、密钥、UDP 监听端口和隧道网段。
- 每个中转 profile 可添加多个 NAT 落地 Peer。
- Peer 支持添加、停用、恢复、永久删除；每次变更前自动备份状态与 WireGuard 配置。
- 删除一个 profile 不会删除其他 profile，也不会触碰旧版 `/etc/wireguard/jiedian0.conf`。
- 每个落地 Peer 在同一中转 profile 内分配不重叠的公网 TCP/UDP 端口段。
- NAT 落地可建立多个到不同中转机的独立 WireGuard profile；每条隧道必须使用不同的 /24 网段。
- 支持检查所有 profile 的 `wg show`、latest handshake 与 systemd 状态。
- 可为 NAT 落地机设置 Jiedian 新节点端口范围，使新建节点端口落在对应中转 Peer 的映射范围内。

## 升级

```bash
cd /root
unzip -o Jiedian_Manager_v1.5.49.zip
cd /root/Jiedian_Manager_v1.5.49
sh install_jiedian_1.5.49.sh --check
sh install_jiedian_1.5.49.sh
```

默认采用保留式升级，不重建现有节点配置。

## 打开多中转管理

```bash
sb-manager network
```

选择 `13. 多中转 / 多落地管理`，或直接运行：

```bash
sb-manager network multi-network menu
```

该工具运行在当前 VPS 上：在中转 VPS 添加 relay profile；在 NAT VPS 添加 landing profile。多台中转/落地机器分别运行相同工具，各自维护本机 profile。

## 重要网络约束

- 这是 WireGuard L3 隧道 + nftables L4 TCP/UDP 转发，不是 Cloudflare WS 代理。TUIC/QUIC 和 SS-2022 UDP 需要端到端 UDP 可达。
- 中转 VPS 必须有公网 IPv4，并在云安全组/主机防火墙开放其自动分配的 WireGuard UDP 端口。
- NAT 落地机必须能主动向中转机 UDP 端口发起连接。
- 每台中转机的每个 NAT Peer 需要使用不重叠的公网 TCP/UDP 端口段；在 NAT 落地机把 Jiedian 新节点端口范围设为同一范围。已存在节点端口不会被自动修改。
- 中转机的转发端口段不得包含 SSH 管理端口或该 WireGuard profile 自身的 UDP 监听端口。
- 多条隧道必须使用不同的隧道 /24 网段；落地端会拒绝本机已占用的网段。
- 安装与状态管理要求 Debian/Ubuntu、systemd、Python 3、WireGuard、nftables。此新多 profile 工具暂不支持 Alpine/OpenRC。
- 多 profile 脚本不会自动更改云厂商安全组；必须按终端输出手动开放端口。


## WARP / Google、Gemini、YouTube 域名分流

### Google / Gemini / YouTube 一键域名分流

```sh
sb-manager warp enable
sb-manager warp wireproxy-install
sb-manager warp repair
sb-manager warp status
```

域名规则覆盖 Google / Gemini / YouTube 相关服务，包括 `googlevideo.com`、`googleapis.com`。WARP 分流与全局 WARP 出站是不同模式；启用前检查当前后端状态，避免多个代理同时占用本地 SOCKS 端口。

## 管理器更新与订阅维护

```bash
sb-manager update --check
sb-manager update
sb-manager subscription update
sb-manager subscription rotate
```

更新默认采用保留式策略；涉及协议集替换时才使用安装器明确的 `--replace`。

## 一键 Push 到 GitHub

ZIP 不包含 `.git` 目录。请先安装 Git for Windows，并确认拥有 `mxw1589/jiedian` 仓库写权限及 GitHub 凭据。将 ZIP 解压后运行根目录的 `一键push到github.bat`；脚本会克隆 `main`、同步当前项目文件、提交并推送，不会 force-push。若 GitHub 登录/权限未配置，需先完成 Git Credential Manager 或 SSH key 设置。

## 测试边界

本包执行 Shell/Dash 语法检查、Python 编译、配置模型自测、安装器 `--check`、内置工具恢复测试及项目回归测试。未连接用户真实的多台 VPS；真实 WireGuard 握手、云防火墙、运营商 UDP 质量、吞吐与端到端代理连接必须部署后验证。不要将静态测试视为真实公网验收。


## 1.5.49：客户端入口全协议 TCP/UDP 直通

- 多中转 Peer 新增 `all / tcp / udp` 转发模式，默认 `all`。
- `all` 同时转发 TCP 与 UDP，覆盖本项目所有公网 sing-box 入站：Trojan、AnyTLS、VLESS WS TLS、Shadowsocks 2022、Snell v6、TUIC v5、VLESS Reality、NaiveProxy、AnyTLS Reality。
- VLESS WS Argo 继续由 Cloudflare Tunnel 接入，因为该入站绑定 `127.0.0.1`，不属于公网 L4 端口转发。
- 多中转菜单新增协议覆盖清单；旧 1.5.48 Peer 未记录传输类型时按 TCP+UDP 兼容处理。
- 这是 IPv4 WireGuard 隧道上的透明 TCP/UDP 四层转发，不终止代理协议 TLS/QUIC；客户端节点连接地址应填写中转机公网 IP/域名，落地机服务监听端口必须落在该 Peer 分配范围内。
