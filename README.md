# Jiedian 管理器 1.5.47

## 1.5.47 更新内容

- 修复网络部署菜单已显示但 `/usr/local/libexec/sb-manager/network/` 下脚本未安装的问题。管理器内置七个部署脚本，缺失时自动恢复并进行 Shell 语法检查。
- 完整 ZIP 安装与 ZIP 本地保留式升级仍会安装辅助脚本。


- **中转 / 落地命令行整合**：`sb-manager network` 菜单新增 Xray WS+TLS 单落地与多落地部署入口。
- **多落地节点管理**：可增量添加 SS-2022 或 VLESS + REALITY 落地节点，并从菜单查看节点信息、删除单条转发规则或卸载 Xray 中转服务。
- **安装与更新自动部署工具**：全新安装器和保留式更新器会把 Xray 脚本复制到 `/usr/local/libexec/sb-manager/network/`。
- **兼容原有部署方式**：WireGuard NAT 通用 TCP/UDP 转发、sing-box 独立落地和 Cloudflare WS TLS 脚本继续保留。默认升级仍只更新管理器与辅助工具，不重建原有 sing-box 节点。

### 1.5.47 升级命令

```sh
cd /root/Jiedian_Manager_v1.5.47
sh install_jiedian_1.5.47.sh --check
sh install_jiedian_1.5.47.sh

# 打开中转 / 落地部署菜单
sb-manager network
```

### Xray 命令行入口

```sh
sb-manager network xray-relay       # 单落地 WS+TLS 中转
sb-manager network xray-multi       # 增量添加多落地节点
sb-manager network xray-info        # 查看节点信息
sb-manager network xray-delete      # 删除一条多落地规则
sb-manager network xray-uninstall   # 卸载 Xray 中转服务（会再次确认）
```

## 历史版本 1.5.44

## 1.5.44 更新内容

- **独立公网 IP / NAT 通用部署**：独立公网 VPS 继续使用原生安装流程；NAT 落地模式新增 WireGuard 主动隧道与 nftables TCP/UDP 通用转发脚本，覆盖管理器默认协议端口范围，支持 TUIC v5 / SS2022 等 UDP 协议。
- **中转与落地脚本内置**：新增 `deploy_nat_relay.sh`、`deploy_nat_landing.sh`，含密钥生成、peer 注册、开机启动、端口转发、SNAT 回程和状态检查；不覆盖 sing-box 主配置。
- **安全原地升级**：继续保留 1.5.43 默认升级策略、节点凭据、协议配置、证书、订阅 Token、诊断记录和端口历史。

## 1.5.43 更新内容

- **安全原地覆盖升级**：已有 VPS 默认只替换管理器脚本与已安装的订阅辅助程序，不执行 `install-web-config`，不重建协议集合、端口、UUID、密码、PSK、Reality 密钥、证书、Cloudflare Token 或 Argo Token。
- **清理残留任务锁记录**：ZIP 原地更新器与 `sb-manager` 共用 `/run/lock/sb-manager.lock`。确认锁 PID 已退出或 PID 已被复用后，才会原子回收失效锁记录；检测到真实运行中的管理任务时立即停止，不删除锁、不终止进程。
- **保留诊断与端口历史**：不会清除 `/var/log/sb-manager-installer/` 中的安装日志、退出码、进度和结果文件，也不会清除 `/var/backups/sb-manager/last-ports.json` 或 Shell 历史。
- **并发更新保护**：更新器持有管理器独占锁完成管理器 / 订阅 helper 替换；订阅更新失败时按事务逻辑恢复旧管理器，保留备份。
- 默认原地升级不主动重启 WARP；需要修复现有 WireProxy 时显式使用 `--repair-warp`。该路径只在 WGCF account/profile、WireProxy 二进制和 systemd unit 均存在时调用修复，不触发首次注册。
- 保留 1.5.41 的安全安装默认策略，以及 ACME ECDSA P-384、WireProxy systemd `AF_NETLINK`、NaiveProxy 旧 `insecure` 清理、Google / Gemini / YouTube 域名分流等功能。

## 已有 VPS：默认安全覆盖更新

先解压完整 ZIP，再执行：

```sh
cd /root/Jiedian_Manager_v1.5.44
sh install_jiedian_1.5.44.sh --check
sh install_jiedian_1.5.44.sh
```

默认只更新管理器与已安装的订阅辅助程序，不重建 sing-box 协议配置，不改变节点端口、凭据、证书或订阅 Token。

更新时如果发现 `/run/lock/sb-manager.lock`：
- 锁对应进程已退出或 PID 已被复用：确认记录未变化后，自动清理残留锁并继续更新。
- 管理器任务仍在运行：不会删除锁或强制结束进程；请先运行 `sb-manager lock-status`，等待任务结束后再重试。
- 锁记录状态不明确：安全停止，不会猜测性删除。

如需同时修复现有 WARP：

```sh
sh install_jiedian_1.5.43.sh --repair-warp
```

只有明确需要重建协议集合时，才执行破坏性的替换：

```sh
sh install_jiedian_1.5.43.sh --replace
```

`--replace` 会移除未勾选的旧协议，并可能更新已勾选协议的共享 TLS / Argo 设置；它不是普通版本升级命令。

## 1.5.43 安装完整性检查

```sh
sh install_jiedian_1.5.43.sh --check
```

只读检查管理器版本与 SHA-256、功能标记、preserve / replace 两套 schema 12 预设、原地更新器锁保护、订阅 helper 哈希和 Shell 语法；不会修改 VPS。

本地测试报告：[`docs/TEST_REPORT_1.5.43.md`](docs/TEST_REPORT_1.5.43.md)。

## 1.5.38 历史更新内容

- 修复 WireProxy/WGCF 外层 UDP Endpoint 地址族选择：检测 IPv4/IPv6 UDP Socket 和路由；双栈均可用时优先 IPv4，IPv4 不可用时回退 IPv6。仅在 WireProxy 专用派生 profile 中固定 Endpoint IP，原始 WGCF profile 保持不变。
- 新增 `sb-manager warp repair`（别名 `fix`）：重建派生 WireGuard profile、WireProxy 配置和 systemd 服务，执行配置预检、服务重启及 SOCKS5 Cloudflare trace 健康检查；若后端配置、启动或健康检查失败且旧分流已启用，会自动恢复 Direct 并保留域名列表。
- WireProxy systemd 服务增加启动失败限速，避免地址族故障时无限重启刷日志；诊断会显示可用 Endpoint 地址族候选及最近服务日志。
- README 新增 Google、Gemini、YouTube 指定域名走 WARP、其余流量走 Direct 的一键复制命令。
- 保留 1.5.37 Naive IP-only：Naive `server` 仍只输出 VPS 源站 IP，证书域名只放在 `tls.server_name`。

## 1.5.38 历史安装预设

- 新增 `install_jiedian_1.5.38.sh` 和 `install-config/jiedian-1.5.38-replace.json`。
- 预设继续采用 schema 12、协议替换策略；WARP 全局出站仍为显式可选项。
- 使用：`sh install_jiedian_1.5.38.sh --check` 先做完整性检查；确认后执行 `sh install_jiedian_1.5.38.sh`。
- 详细预设步骤：[`docs/INSTALL_PRESET_1.5.38_CN.md`](docs/INSTALL_PRESET_1.5.38_CN.md)。

详细 Naive 配置与迁移说明：[`docs/NAIVEPROXY_CN.md`](docs/NAIVEPROXY_CN.md)。WARP 使用说明见本 README 的“Cloudflare WARP 与自定义域名后缀分流”章节。

## 1.5.36 更新内容

- NaiveProxy 的 `naive-client*.json`、HTTPS `naive.json` 和总 `sing-box.json` 在导出边界强制校验：`server` 必须是当前节点 IP 模式中明确配置的 VPS 源站公网 IP；拒绝域名、Cloudflare 边缘 IP、IPv6 zone ID 和不属于当前源站配置的地址。
- `tls.server_name` 保持证书域名，继续正常执行 SNI 和证书主机名验证；TCP / UoT、IPv4 / IPv6 / 双栈使用同一规则。NAT VPS 必须在 `origin_addr` / `origin_ipv6` 填写服务商提供的公网映射 IP。
- 1.5.36 曾保留标准 `naive+https://` URI；1.5.37 已停用该导出，统一使用 IP + SNI JSON。

## 1.5.36 一键安装预设

- 新增 `install_jiedian_1.5.36.sh` 和 `install-config/jiedian-1.5.36-replace.json`，与当前管理器版本、SHA-256 同步。
- 安装预设继续采用 schema 12、协议替换策略；WARP 全局出站仍为显式可选项。
- 使用：`sh install_jiedian_1.5.36.sh --check` 先做完整性检查；确认后执行 `sh install_jiedian_1.5.36.sh`。

## 1.5.34 更新内容

- 增加 TUIC v5 服务端入站：TLS + QUIC/UDP，自动生成 UUID / 密码，默认 BBR 拥塞控制并关闭 0-RTT。节点列表、`tuic://` 分享链接、`tuic.txt` / `tuic.json` 专用订阅、sing-box 和 Mihomo 订阅均可导出；TUIC 需要在 VPS 防火墙和云安全组放行 UDP 端口。
- 增加 WARP 全局 IP 出站：复用 WGCF profile，转换为 sing-box WireGuard Endpoint；`sb-manager warp outbound enable|disable|status` 可开关。启用后，进入 sing-box 的代理流量默认经 Cloudflare WARP 出口，DNS 使用经 WARP 的 Cloudflare DoT；VPS 主机自身网络不改路由。
- WARP 全局出站与旧 WARP 域名分流互斥，避免两个 WARP 后端同时争用；Debian / Ubuntu + systemd 支持自动配置。停用后恢复原 direct 出站，并按启用前状态恢复 WireProxy 服务。
- 1.5.36 保留标准 Naive URI；该行为已由 1.5.37 的 IP-only JSON 导出取代。

## ArgosBX 功能参考说明

本版按你指定的 [ArgosBX 脚本](https://raw.githubusercontent.com/yonggekkk/argosbx/main/argosbx.sh) 对照 NaiveProxy、TUIC 和 WARP 出站功能。上游仓库采用 GPL-3.0；本版没有打包或运行上游 `argosbx.sh`，也没有复制其安装器实现，而是在 Jiedian 现有管理器、状态模型和 sing-box 配置构建流程中重新实现。详细功能映射、限制和部署验证方式见 [`docs/ARGOSBX_FEATURES.md`](docs/ARGOSBX_FEATURES.md)。

### 新增命令

```sh
# 只输出 TUIC v5 tuic:// 分享链接（纯文本，可复制粘贴导入）
sb-manager nodes tuic-copy

# 启用 / 查看 / 关闭 sing-box 全局 WARP IP 出站（Debian / Ubuntu）
sb-manager warp outbound enable
sb-manager warp outbound status
sb-manager warp outbound disable
```

协议编号：1 AnyTLS、2 VLESS WS TLS 直连、3 VLESS + Reality、4 NaiveProxy、5 AnyTLS + Reality、6 VLESS WS Argo、7 Shadowsocks 2022、8 Snell v6、9 Trojan、10 TUIC v5。

网页配置器的安装命令从项目 GitHub `main` 下载管理器，并校验 1.5.41 SHA-256。请先把本 ZIP 中的更新文件推送到 `mxw1589/jiedian` 仓库，再使用网页配置器；在仓库尚未更新前，请直接通过 VPS 上的管理脚本执行 CLI 命令，网页端会因版本 / 哈希不匹配而安全拒绝旧脚本。


TUIC 使用 UDP/QUIC，必须放行系统防火墙和服务商云安全组中的 UDP 端口。普通 Cloudflare 橙云 HTTP 代理不转发任意 TUIC UDP/QUIC 流量；TUIC 应使用可直达 VPS 的公网地址 / 域名。

## 1.5.34 安装预设（NaiveProxy + TUIC + 可选 WARP 全局出站）

- `install_jiedian_1.5.34.sh` 使用 schema 12，启用 TUIC v5，并在覆盖安装时移除预设未选中的旧协议。
- 预设选中 Trojan、直连 WS TLS、Argo WS TLS、Shadowsocks 2022、NaiveProxy 和 TUIC v5，沿用双栈优先和 HTTP-01 证书设置。
- 安装完成后可交互选择启用 WARP 全局 IP 出站。WARP 是 sing-box 的出站路由功能，不是入站协议，因此通过 `sb-manager warp outbound enable` 单独启用；首次 WGCF 注册需在终端接受服务条款。
- WARP 全局出站当前仅支持 Debian/Ubuntu + systemd + x86_64/arm64；与既有 WARP 域名分流互斥。脚本检测到不支持环境或互斥状态时会跳过自动启用，不会擅自关闭已有分流。
- 完整说明：[`docs/INSTALL_PRESET_1.5.34_CN.md`](docs/INSTALL_PRESET_1.5.34_CN.md)。

## 1.5.34 Naive / TUIC 分享链接修复

- 修复管理器通过 `/usr/local/sbin/sb-subscription` 导出 Naive/TUIC 分享链接时，因辅助程序版本不匹配而只显示通用失败提示的问题。
- 当前管理器和辅助程序哈希匹配时仍使用原导出程序；辅助程序缺失或过期时，回退到管理器内置的本地 URI 导出器。
- Naive 的域名链接仅在 TLS 域名的解析结果全部指向配置的源站时生成。Cloudflare 橙云场景使用 `naive-client.json` 或 `naive.json` 订阅，以源站 IP 连接并保留 TLS SNI。
- TUIC 回退导出器保留 IPv4/IPv6 独立 `tuic://` 节点、SNI、h3、UDP native 和拥塞控制参数。
- `sb-manager nodes` 不再隐藏分享链接导出器的错误信息。

## 1.5.32 更新内容

- 恢复并完善 NaiveProxy 标准 `naive+https://` 分享 URI；节点列表直接显示链接，`sb-manager nodes naive-copy` 仅输出 Naive URI，HTTPS 订阅新增 `naive.txt`。凭据和节点标签按 URI 规则进行百分号编码。
- 标准 URI 使用 TLS 域名作为连接目标和 SNI；该域名必须 DNS Only 直达 VPS。保留 sing-box JSON 的“源站 IP + 独立 SNI”模式，供 Cloudflare 橙云域名使用。

## 1.5.31 更新内容

- 网页或安装向导可选择 Trojan TLS，已安装的 VPS 可运行 `sb-manager nodes add 9` 增加 Trojan。节点支持 TCP 分享链接、Karing / sing-box、v2rayN 和 Clash / Mihomo 订阅。
- 节点页面为每个 Naive 地址输出一行可独立复制的 JSON，使用订阅中的源站 IP、端口、密码和 TLS SNI。节点名称包含端口，便于辨认重新分配端口后的旧配置。

## 1.5.30 更新内容

- 「查看订阅链接和已安装节点」及 `sb-manager nodes` 同屏显示订阅、已安装节点和可一次复制的完整 JSON。Naive 沿用订阅中的源站 IP、端口和 TLS SNI。

## 1.5.29 更新内容

- 新增 `sb-manager nodes copy`，输出与 `sing-box.json` 订阅相同的完整配置，可一次粘贴导入 Karing。Naive 保留源站 IP、当前端口及 TLS SNI。

## 1.5.28 更新内容

- 修复 NaiveProxy 诊断误报。OpenSSL 输出保留 ALPN 协商结果，已启用的 Naive 探测失败时保留实际报错。

## 1.5.27 更新内容

- 恢复终端节点列表中的 NaiveProxy 分享链接。证书域名 DNS 直达 VPS 时，可以和其他节点一起复制到 Karing。

## 1.5.26 更新内容

- 直连 WS 和固定 Argo 的节点链接与订阅统一使用已配置的优选入口。

## 1.5.25 更新内容

- 为 Karing 增加仅包含 NaiveProxy 的 `naive.json` 私有订阅。安装或升级后执行 `sb-manager nodes` 获取链接，也可以导入 VPS 上的 `naive-client.json`。Naive 节点继续使用数值型源站 IP 和独立的证书 SNI。

新版优先覆盖 PATH 中已有的 sb-manager，Argo 默认使用临时隧道。卸载会清理本管理器的端口记录、安装日志和更新备份。

## 1.5.24 更新内容

- 修复仅 IPv6 节点在拥有 IPv4 出站路由（含 NAT）的 VPS 上无法访问 IPv4 目标的情况。直连 WS 与 Argo 共用该出站策略。
- `sb-manager ws-check` 会提示系统 IPv4 可用但旧 sing-box 配置限制 IPv4 的情况。

## 1.5.23 更新内容

- 新增 `sb-manager nodes wizard` / `sb-manager nodes add` 交互式节点向导别名，仍只添加未安装协议并保留现有凭据。
- 新增 `sb-manager nodes refresh`：检查 Argo 本机 WS 监听，确保临时 Tunnel 服务已启用；已有域名有效时复用，否则启动并等待 Cloudflare 注册，再重新输出节点与订阅地址。
- 新增 `sb-manager nodes check`：只读检查 sing-box 配置、服务状态、每个已安装协议的 TCP 监听，以及 Shadowsocks 2022 的 TCP/UDP 监听和 Argo 注册状态。
- 修复双栈 WS TLS 的端口冲突。sing-box 使用单个 `::` 通配套接字接收 IPv4 和 IPv6，在 `bindv6only=1` 的 VPS 上也无需再绑定同端口的 IPv4 套接字。
- 直连 WS 与固定 Argo 的优选地址可跨地址族使用，例如给 IPv6-only VPS 配置 Cloudflare IPv4 边缘入口。节点链接和订阅都保留该入口。
- 菜单重启 sing-box 时复用运行中的 cloudflared，减少临时 Tunnel 域名变更。固定 Tunnel 自动选择 QUIC 或 HTTP/2，并等待本次启动成功注册。
- `sb-manager ws-check` 分别验证本机 IPv4、IPv6 和公网入口的 WebSocket 响应，显示连接 IP 与握手各阶段耗时。

已有 VPS 执行 `sb-manager update && sb-manager update --apply` 应用新版，再刷新原订阅或重新导入分享链接。

## 1.5.21 更新内容

- 命令行主菜单按屏幕顺序从 1 到 30 编号。批量添加和删除在 2、3，节点凭据轮换在 4，订阅地址轮换在 5，WARP 和域名规则在 23、24，检查和应用更新在 27、28。
- 首次从网页或命令行安装时自动配置 HTTPS IP 订阅，并在完成时一并显示订阅链接和节点。证书验证失败时仍显示已安装节点。
- Debian / Ubuntu 的默认 WARP 安装使用用户态 WGCF + WireProxy。SOCKS5 通过检查后才能启用域名分流，SSH 继续使用 VPS 自身的路由。

## 1.5.20 更新内容

- 主菜单 18 和 19 支持按编号批量添加或删除协议。输入多个编号时可用空格、逗号或分号分隔。命令行也可运行 `sb-manager nodes add 2 6` 或 `sb-manager nodes remove 2 6`。
- 主菜单 27 或 `sb-manager nodes regenerate` 为全部已部署协议轮换凭据及 WS 路径。操作完成后刷新原订阅，或重新导入分享链接。
- 主菜单 28 检查更新，25 安装并应用更新。旧版 VPS 可执行 `sb-manager update && sb-manager update --apply`。更新沿用当前协议、端口、凭据及订阅地址。
- 每条 HTTPS 订阅地址单独占一行。直连 WS 和固定 Argo 订阅使用配置的优选入口。两类 WS 使用 HTTP/1.1 完成 WebSocket 握手。
- 网页把直连 WS 与固定 Argo 的优选地址分开填写。只有主动勾选共用并填入一个地址才会共用。菜单 29 或 `sb-manager ws-check` 可检查本机和公网 WS 握手。

## 1.5.19 更新内容

- 修复 VLESS WS TLS 在 IPv6-only VPS 上绑定单一源地址的问题：改为 IPv6 通配监听，避免地址变更或源地址选择不一致导致监听失败。
- 双栈 VPS 检测 `net.ipv6.bindv6only`。若为 1，为公网协议生成 IPv4 / IPv6 独立监听，避免 IPv4 客户端无法连接 IPv6-only socket。
- 直连 WS 未填优选地址时使用 TLS 域名。TLS 域名开启 Cloudflare 橙云代理时，可作为 IPv4 / IPv6 边缘入口；DNS Only 仍受 A / AAAA 记录和客户端网络限制。
- Cloudflare Quick / 固定 Tunnel 根据 VPS 原生出站路由选择 Edge IP 版本；IPv6-only 强制使用 IPv6 Edge，并默认使用 TCP/HTTP2，减少 UDP/QUIC 7844 被拦截导致 Argo 无法注册的问题。
- 固定 Argo Tunnel 单独写入运行日志；启动时等待 Cloudflare Connector 注册确认，失败时输出日志尾部而不是只报告服务启动。
- 新增 `sb-manager ws-check` 只读诊断：检查 sing-box 配置、WS TLS 证书、TCP 监听、本机 WebSocket Upgrade、Argo 本机入口、cloudflared 注册、IPv4 / IPv6 / NAT64 出站。
- sing-box 重启后检查 VLESS WS TLS 和 Argo 本机端口是否由 sing-box 实际监听；未监听时停止后续流程并触发原有配置回滚。

## 1.5.18 更新内容


- 自动检测分别验证 IPv4 / IPv6 原生出站路由和客户端公网入口。双栈必须同时具备两种地址族的入口与原生出站；只有一族可用时自动降级为单栈。NAT VPS 可填写公网 IPv4 映射入口；NAT64 只报告 IPv4 出站能力，不冒充 IPv4 入站或原生 IPv4 路由。
- 双栈直连服务继续使用双栈监听和双族节点配置；IPv6-only VPS 只生成 IPv6 入口 / 出站节点。NaiveProxy 客户端连接目标仍使用数值型源站 IP，并保留证书域名作为 TLS SNI。
- HTTP-01 按本机实际地址族显式监听 IPv4、IPv6 或两者；双栈时检查并更新过旧的 acme.sh，避免 A / AAAA 验证只监听一个地址族。Cloudflare 521 会提示检查源站 TCP 80、AAAA 和安全组，或改用 DNS-01。
- 等待界面显示阶段百分比、进度条和等待时间。百分比只随真实安装阶段推进，不按时间虚增；日志、阶段和退出码分别保存在 `/var/log/sb-manager-installer/`，SSH 断开后后台任务继续运行。
- Debian 11 的过期 Backports / Security 仓库 404 使用临时隔离的软件源与索引重试，不修改用户的 APT 源文件。其他仓库错误、锁冲突或非预期 404 仍会明确失败，不盲目跳过。

## 1.5.16 更新内容

- 网页默认选择覆盖安装。已有 VPS 会按本次勾选和填写的参数应用配置，未勾选的旧协议会移除。
- 网页命令会等待安装结果。SSH 断开后，后台安装可继续运行。新版 `sb-manager` 菜单会等正在运行的管理任务结束，再读取最新配置。
- Alpine 需要从官方发布页下载 sing-box 时，优先选用与系统兼容的 musl 构建。

## 1.5.15 更新内容

- 已有 VPS 可运行 `sb-manager update && sb-manager install`，备份管理器并按已保存的节点状态覆盖应用新版。
- `sb-manager subscription update` 保留订阅地址并验证各格式。菜单 `26` 和 `sb-manager subscription rotate` 在新地址通过 HTTPS 检查后显示链接。
- Snell v6 提供新版 Mihomo 订阅和本地 YAML 配置，适用于 Mihomo 1.19.34+。sing-box 1.14.0+ 可继续使用 JSON。

## 1.5.13 更新内容

- 修复 sing-box 订阅默认出口：选择器默认直接使用第一个实际节点，不再把依赖外部测速 URL 的 `urltest` 设为默认；所有节点仍可在客户端手动切换。
- 主菜单 `25` 更新管理器和三种订阅格式生成程序（sing-box、v2rayN、Clash / Mihomo），下载后校验 SHA-256、Python 语法和三种格式，并在更新后重启订阅服务、执行 HTTPS 健康检查；失败时恢复旧程序。
- 主菜单 `26` 重新生成订阅地址。新令牌写入后重启服务并验证新地址，旧令牌立即失效；验证失败则恢复旧令牌和原服务。
- 新增 `sb-manager subscription update` 与 `sb-manager subscription rotate` 命令。
- 修复 Windows 一键推送脚本的 GitHub 同步冲突：先尝试普通三方合并；若只有内容重叠冲突，则保留本地冲突代码块、合入远程非冲突改动后再推送；仍失败时不强制推送。
- 节点列表之前逐条显示三种订阅的公网 IP、端口、安全路径和完整 HTTPS 地址；IPv6 地址自动加方括号。

## 1.5.12 更新内容

- sing-box 启动时请求将系统代理指向 `127.0.0.1:2080`。遵循系统代理的应用可直接使用，其他应用可手动填写该 HTTP/SOCKS 代理。使用前请停止占用该端口或同时管理系统代理的其他客户端。
- 多节点订阅曾增加自动测速组；1.5.13 已将默认出口调整为真实节点，避免首次连接依赖外部测速站点。

## 1.5.11 更新内容

- sing-box 订阅使用本地 HTTP/SOCKS 代理 `127.0.0.1:2080`，避免创建 TUN 时与 Windows 已有 IPv6 地址冲突。需要全局 TUN 时，请在客户端单独配置。
- sing-box 选择器列出所选地址族下全部可用节点，双栈 NaiveProxy 分别列出 IPv4 和 IPv6。v2rayN 和 Clash 的协议兼容范围见下方订阅表。

## 1.5.10 更新内容

- Clash / Mihomo 订阅筛除 Snell v6，避免 Clash Verge 因 `snell version error: 6` 拒绝加载整份配置。Snell v6 可通过 sing-box 订阅导入。
- 现有 VPS 更新管理器后，执行 `sb-manager subscription setup` 更新订阅服务，再在客户端刷新原订阅。

## 1.5.9 更新内容

- 首次安装、覆盖安装和增量添加节点完成后自动部署或复用 IP 订阅，先显示 v2rayN、sing-box、Clash / Mihomo 的订阅链接，再显示各协议节点。

## 1.5.8 更新内容

- 主菜单 `1` 和 `sb-manager nodes` 先显示 HTTPS 订阅链接，再显示各协议节点。已有 VPS 可在新版发布到 GitHub 后运行 `sb-manager update` 升级。


## 独立公网 IP / NAT 通用部署（1.5.44）

- 独立公网 IP：照常安装管理器，不需要中转。
- NAT 落地：公网中转机运行 `sh deploy_nat_relay.sh --init`；NAT 落地机运行 `sh deploy_nat_landing.sh --init`；把落地机公钥复制回中转机运行 `sh deploy_nat_relay.sh --add-peer <公钥>`。
- 在 NAT 落地机安装管理器时，节点公网 IPv4 填写中转机公网 IPv4，节点 IP 模式选 IPv4，协议端口使用默认 10000-65535。TUIC / SS2022 UDP 和其他 TCP 协议由同一 WireGuard + nftables 转发面承载。
- 详细步骤、安全组端口、DNS-01 证书建议、状态检查和限制：[`docs/UNIVERSAL_PUBLIC_NAT_CN.md`](docs/UNIVERSAL_PUBLIC_NAT_CN.md)。
- 原有 `deploy_relay.sh` / `deploy_landing.sh` Cloudflare WS TLS 专用串联方案保留不变。

## 双机串联部署工具（WS 优选 IP → 中转机 → 直连落地机）

项目包额外提供两个独立部署脚本：

- `deploy_landing.sh`：部署 VLESS Reality 落地机，出口为 direct。
- `deploy_relay.sh`：部署 VLESS WS + TLS 中转机，客户端通过 Cloudflare 优选 IP 进入中转机；中转机再以数值型公网 IP 通过 VLESS Reality 直连落地机。

两个脚本使用独立的 `/etc/jiedian-chain/` 配置和独立 systemd 服务，不覆盖本管理器的 `/etc/sing-box/config.json`。仅支持 Debian / Ubuntu + systemd；详细步骤、Cloudflare 设置、交接文件和排错命令见 [`docs/TWO_HOP_DEPLOY_CN.md`](docs/TWO_HOP_DEPLOY_CN.md)。

部署顺序：先在落地机运行 `sh deploy_landing.sh`，将 `/root/jiedian-chain-landing-info.txt` 安全复制到中转机，再在中转机运行 `sh deploy_relay.sh`。中转机部署完成会输出可导入 Karing 等客户端的 `vless://` 节点链接。

## 命令行节点生成与恢复

已有 VPS 完成首次安装后，可直接在 root SSH 终端使用：

```sh
# 交互式节点向导：选择尚未安装的协议，并按提示填写必要参数
sb-manager nodes wizard
# 等价命令
sb-manager nodes add

# 也可指定要添加的协议编号（仍会询问必要参数）
sb-manager nodes add 2 6

# 检查所有已安装协议的本机配置、服务和监听
sb-manager nodes check

# 只输出 NaiveProxy IP + TLS SNI JSON（server 为源站 IP）
sb-manager nodes naive-copy

# VPS 重启后，等待/恢复临时 Argo Tunnel 并重新输出节点和订阅地址
sb-manager nodes refresh
```

协议编号：1 AnyTLS、2 VLESS WS TLS 直连、3 VLESS Reality、4 NaiveProxy、5 AnyTLS + Reality、6 VLESS WS Argo、7 Shadowsocks 2022、8 Snell v6、9 Trojan。已安装协议不会出现在“可添加”列表中；新增流程会保留旧节点的端口、UUID、密码、PSK、证书和 WS 路径。

`nodes refresh` 只适用于临时 Quick Tunnel。它会检查 sing-box 的本机 Argo 端口、重新确保 cloudflared 服务已启用开机启动；若当前隧道已注册则复用现有域名，若未注册则启动并等待新域名。Cloudflare 临时域名可能在 VPS / cloudflared 重启后变化，完成刷新后请在客户端更新订阅或重新导入节点。固定 Tunnel 不需要此命令。

## 网络优化与诊断

```sh
# 尝试启用并持久化 TCP BBR + fq（内核不支持时会明确提示并跳过）
sb-manager bbr

# 按 VPS 实际带宽和线路类型调整 TCP 缓冲区、队列和 UDP socket 缓冲区
sb-manager tcp-tune apply 1000 overseas

# 查看当前参数
sb-manager tcp-tune status

# 诊断 VLESS WS TLS / Argo 的本机及公网 WebSocket 握手
sb-manager ws-check
```

`1000` 必须替换为 VPS 服务商标称或实测的 Mbps 带宽；`asia` 适用于亚太线路，`overseas` 适用于美国 / 欧洲线路。BBR 主要影响 TCP；UDP 协议的实际表现仍取决于内核 UDP 缓冲、丢包、MTU、线路拥塞和客户端网络。任何 sysctl 参数都不能保证所有地区、运营商和客户端获得相同吞吐量。应用前应先保存 VPS 快照或确认可以通过 SSH / 控制台恢复。

## Argo 隧道

- 固定隧道适合长期使用.填写 Cloudflare Zero Trust 的 Public Hostname 和 Tunnel Token。将公开应用路由的 Service URL 设为安装时显示的 `http://127.0.0.1:本机端口`，然后确认 Connector 为 Healthy。
- 临时隧道适合短期测试。网页和命令行向导均可选择这一模式。Cloudflare 注册成功后，执行 `sb-manager nodes` 获取 `*.trycloudflare.com` 节点。cloudflared 进程重启或本机端口变更后，请重新获取并导入节点。
- 两种模式均由 cloudflared 出站连接，客户端通过 TLS 443 访问。VPS 的 VLESS WebSocket 入站只监听 `127.0.0.1`。

## 1.5.7 更新内容

- Shadowsocks 2022 分享链接使用 SIP002 规定的百分号编码。已有节点可运行 `sb-manager nodes` 生成新的分享链接。
- WARP 保留已保存的域名后缀、配置目录权限和 TCP 分流回退行为，诊断会核对实际路由和 SOCKS5 端点。
- 通过 `sb-manager core update` 升级 sing-box 内核。升级会校验官方发布文件和当前配置，并在启动验证失败时恢复原服务。

## 1.5.6 更新内容

### NaiveProxy 源站 IP 直连修复
- sing-box Naive TCP / UoT 客户端 JSON 的 `outbounds[].server` 只使用明确配置的 VPS 源站 IPv4 / IPv6，并遵守 IPv4 / IPv6 节点模式。
- 禁止解析 TLS 域名或主机名回退来填充 `server`，避免把 Cloudflare 的 `104.21.x.x`、`172.67.x.x`、`2606:4700:...` 边缘 IP 当作 VPS 源站。
- `tls.server_name` 继续使用证书域名，TLS 验证保持开启，不生成 `tls.insecure`。
- `nodes.txt` 只显示 Naive 源站 IP + 独立 TLS SNI JSON；标准 URI 已停用，避免把域名导入客户端 `server`。
- 如果没有明确配置的数值型源站 IP，管理器停止生成并清理旧 Naive 客户端 JSON，提示填写 VPS 实际公网地址；NAT VPS 应填写服务商提供的公网映射 IP。

## 1.5.4 更新内容

### Cloudflare IP / Turnstile / WARP 诊断
- 新增 `sb-manager cf diagnose [domain]` 和主菜单 24。
- 对比 VPS 原始 IPv4 / IPv6 出口、Cloudflare trace、Turnstile JS 静态资源和目标站 HTTPS 响应。
- 若 WARP SOCKS5 后端健康，同时测试目标站的 WARP 出口响应。
- 读取 `cf-mitigated: challenge` 与 `cf-ray` 响应头，并检查目标域名是否命中已启用的 WARP 后缀规则。
- 输出结果只作为诊断线索，不把单个 403 / challenge 直接判定为 VPS IP 永久失效。

### WARP 后端冲突修复
- 同时安装 Cloudflare 官方 `warp-cli` 与 WireProxy 时，按 SOCKS5 监听进程、服务状态和 Cloudflare trace 识别真正活动的后端。
- 优先复用健康的官方 WARP Local Proxy；WireProxy 已安装但 inactive 时，不再误报为活动后端或强制启动。
- WireProxy 安装时若官方 WARP 已健康工作，则保持 WireProxy disabled，避免争抢 `127.0.0.1:40000`。
- 不杀死未知进程；端口被未知进程占用时停止自动切换并提示诊断命令。

### 网页同步修复
- 网页顶部版本号升级为 v1.5.4（当前 v1.5.6 继续保留该功能）。
- 新增 Cloudflare IP / Turnstile / WARP 诊断说明与命令。
- 网页预检要求远端 Shell 同时包含 `CF_DIAGNOSTICS=1`、`WARP_BACKEND_SELECTION=1`、`NAIVE_CLIENT_IP_TARGET=1` 和 `NAIVE_ORIGIN_IP_ONLY=1`，并继续校验版本、Shell 语法和 SHA-256。
- 更新网页缓存版本、Shell SHA-256 固定值和 GitHub release manifest。

### 命令行
- `sb-manager cf diagnose example.com`
- `sb-manager warp status`
- `sb-manager warp diagnose example.com`
- `sb-manager version`
- `sb-manager update --check`
- `sb-manager update`


本版本基于 Jiedian Manager 1.4.9 继续开发，保留现有协议、Snell v6、NaiveProxy、Argo Tunnel、证书管理、端口历史、状态备份和安装回滚逻辑，并新增 **节点 IPv4 / IPv6 类型选择**。

项目主页：<https://mxw1589.github.io/jiedian/>  
GitHub：<https://github.com/mxw1589/jiedian/>

## 网页安装器修复（1.5.0 installer hotfix）

本次修复了网页生成命令中的两个问题：

- SHA-256 校验失败时，旧命令在 `set -u` 模式下读取未初始化的 Shell 变量 `EXPECTED_SHA256`，导致真实的“网页期望值 / 实际下载值”没有显示。本版会先将网页固定值写入 Shell 变量，再显示两边的完整哈希；仍然严格校验，不会绕过校验。
- 安装任务改为 `nohup` 后台运行，日志保存在 `/var/log/sb-manager-installer/`。SSH 窗口关闭或网络短暂中断，不会仅因 SIGHUP 终止安装任务。可通过生成命令输出的日志路径查看进度；状态文件内容 `0` 表示成功，非 `0` 表示失败。
- 旧管理器只有在新管理器已替换后才会进入回滚流程。若恢复旧管理器失败，会保留备份文件，不再出现“提示备份已保留、随后又删除备份”的问题。
- 网页安装器从固定仓库的 `main` 下载管理脚本，按 `index.html` 中固定的版本、功能标记和 SHA-256 校验下载结果。

### 发布与部署顺序

1. 将相互匹配的管理脚本、订阅脚本、`release.json` 和网页提交到 `mxw1589/jiedian` 的 `main` 分支。
2. 等 GitHub 同步后，刷新 <https://mxw1589.github.io/jiedian/>（建议 Ctrl+F5）。
3. 重新生成安装命令并在 VPS 执行。命令显示后台任务 PID 和日志路径，并等待安装结果。SSH 断开后可重新连接，继续查看同一个任务。
4. 随时可用 `tail -f /var/log/sb-manager-installer/install-时间戳.log` 查看日志。同名 `.exit` 文件显示 `running` 表示任务仍在执行，`0` 表示成功，其他退出码表示失败。

如果日志再次报告 SHA-256 不匹配，请刷新网页、重新生成命令，并核对 `RAW_URL` 返回的脚本与网页中的固定 SHA-256。校验失败时，安装器会在替换旧管理器之前退出。

可以在仓库目录检查 `sb-manager-debian-alpine.sh` 的 SHA-256。发布时以 `index.html` 和 `release.json` 中对应的值为准。

```bash
sha256sum sb-manager-debian-alpine.sh
```

## 1.5.3 更新内容

### TCP BBR 智能调优

- 新增菜单 23 和 `sb-manager tcp-tune` 命令，按带宽/地区计算 TCP 缓冲区，并按物理内存封顶；按 ehash/current-value 安全计算 `tcp_max_tw_buckets`。
- 按系统页大小计算 `tcp_mem`；内核不支持的参数跳过，写入后逐项回读验证。
- Debian/Ubuntu 与 Alpine 分别使用独立持久化配置；首次应用备份原值，支持恢复。网页顶部显示版本号 v1.5.3。
- 不自动安装 XanMod、不改现有 CAKE/HTB/网卡 qdisc、不修改用户已有 sysctl 文件。

### 节点 IP 类型选择

网页提供三个选项。

- **自动检测（默认）**。只有 IPv4 和 IPv6 两种公网入口及对应原生出站路由都可用时才启用双栈；否则按唯一可用地址族自动降级为单栈。
- **仅 IPv4 节点**。直连服务监听 IPv4，直连出站使用 IPv4。
- **仅 IPv6 节点**。直连服务监听本机 IPv6，直连出站使用 IPv6。

自动模式下，入口地址和出站路由分别检测；手动填写的 NAT 公网 IPv4 入口不能替代本机原生 IPv4 出站路由。NAT64 检测只报告 IPv4 出站能力，不会被当作公网 IPv4 入站地址。显式选择单栈但缺少该族入口或出站路由时，安装器会停止并说明缺项。

NaiveProxy 用源站数值型 IP 作为 `server`，证书域名保留在 `tls.server_name`。直连 WS 每个节点使用手动指定的优选入口，留空时使用证书域名。优选地址可使用客户端可达的 Cloudflare IPv4 或 IPv6 边缘。Argo 客户端使用 Public Hostname 或手动指定的优选入口，服务端的 WS 仅监听本机回环地址。

节点 IP 类型会写入 `/etc/sing-box/manager.json`，后续管理器重新生成节点信息时继续沿用。旧版 manager.json 未记录该字段时默认双栈。

网页使用 Schema 11。后端继续兼容 Schema 5–10。

### VPS IP 订阅

订阅服务从 VPS 的 `/etc/sing-box/manager.json` 读取已安装节点。各客户端格式使用同一个 HTTPS 订阅服务和随机令牌，但有独立的订阅路径。每次拉取都会读取当前状态，包括端口、凭据和协议开关。节点的连接地址、证书 SNI 和 WebSocket Host 沿用管理器设置。

安装完成时先显示订阅链接，再显示节点。主菜单 `1` 或 `sb-manager nodes` 可再次查看。每个客户端名称下方会单独显示完整链接，格式为 `https://公网IP:端口/sub/随机令牌/客户端配置`，IPv6 地址自动加方括号。

自动安装优先使用节点配置中的公网 IP，必要时检测 VPS 公网地址。默认使用 TCP 8443，若已占用则选一个其他空闲端口。请按安装输出放行或映射实际订阅端口。Let's Encrypt IP 证书默认通过公网 TCP 443 验证；本机 443 被占用而 80 空闲时使用公网 TCP 80 验证。请放行或映射对应端口，并为后续自动续期保留验证入口。[Let's Encrypt IP 证书说明](https://letsencrypt.org/2026/01/15/6day-and-ip-general-availability)

如果公网 IP 或证书验证失败，安装仍会保留并显示节点。修复后执行 `sb-manager subscription setup` 重新启用订阅。NAT VPS 可在首次启用前设置 `SB_SUBSCRIPTION_IP`、`SB_SUBSCRIPTION_PORT` 和 `SB_SUBSCRIPTION_PUBLIC_PORT`，依次指定对外 IP、本机订阅监听端口和公网映射端口。Naive 使用 `naive.json` JSON 订阅，其中 `server` 为源站 IP，`tls.server_name` 为证书域名；旧 `naive.txt` 路径返回 HTTP 410。

已有可信 IP 证书时，也可手动安装。把 [sb-subscription.py](scripts/sb-subscription.py) 放到 VPS，用 root 执行以下命令，并换成实际 IP 和 PEM 路径。

```sh
python3 scripts/sb-subscription.py install --ip 203.0.113.10 --port 8443 \
  --cert /etc/letsencrypt/live/203.0.113.10/fullchain.pem \
  --key /etc/letsencrypt/live/203.0.113.10/privkey.pem
```

手动安装通过 systemd 或 OpenRC 启动订阅服务并设为开机启动。NAT VPS 可加 `--public-port` 指定公网映射端口。后续节点安装会复用已有订阅配置和访问令牌。

| 客户端 | 订阅内容 |
| --- | --- |
| Clash / Mihomo 兼容订阅 | 导入 `clash.yaml`。包含 Trojan、VLESS、AnyTLS TLS 和 Shadowsocks 2022。 |
| Mihomo 1.19.34+ | 导入 `mihomo.yaml`。包含兼容订阅的协议及 Snell v6。Clash Verge 使用此订阅前需更新其 Mihomo 内核。 |
| sing-box | 添加远程 JSON 配置。按已安装状态导出九种协议，NaiveProxy 和 Snell v6 需要支持相应协议的客户端内核。 |
| v2rayN | 添加订阅并更新。包含 Trojan、VLESS、AnyTLS 和 Shadowsocks 2022 分享链接。AnyTLS 需使用支持它的客户端和内核。 |
| NaiveProxy / sing-box 客户端 | 导入 `naive.json` 或本地 `naive-client*.json`。`server` 是源站 IP，`tls.server_name` 是证书域名；不再提供域名 Host 的标准 URI。 |

当 VPS 没有安装某个客户端兼容的协议时，对应订阅会返回错误。

订阅链接含随机访问令牌，响应含节点凭据。仅在自己的客户端使用链接。令牌保存于权限为 `0600` 的 `/etc/sing-box/subscription.token`，重复安装会沿用已有令牌。主菜单 `5` 或 `sb-manager subscription rotate` 会生成新令牌并撤销旧地址；轮换后必须在所有客户端重新导入新链接。

主菜单 `28` 在应用管理器更新时同步更新订阅生成程序。只更新订阅生成程序时可执行 `sb-manager subscription update`。更新会验证 SHA-256，并检查各订阅地址的 HTTPS 响应。

如需废弃所有旧订阅链接并重新生成，在 VPS 上执行：

```sh
sb-manager subscription rotate
```

该命令会先更新订阅服务脚本，再生成新令牌并重启服务；只有新令牌通过 HTTPS 健康检查后才显示新链接。成功后，旧的 v2rayN、sing-box 和 Clash / Mihomo 地址全部返回 404。若重启或健康检查失败，会尝试恢复旧令牌和原服务状态。

手动管理的证书续期后执行 `systemctl restart sb-manager-subscription`（systemd）或 `rc-service sb-manager-subscription restart`（OpenRC）。

手动部署仍可用 `python3 scripts/sb-subscription.py serve` 加同样的 IP、端口与证书参数启动，或用 `urls --ip` 加相同的 IP 和端口参数查看链接。服务管理器调用手动模式时，在 `serve` 后加 `--quiet`，避免写入带令牌的链接。

### WARP 域名分流与 CLI 更新

- `sb-manager warp wireproxy-install` 使用 WGCF + WireProxy 为 Linux VPS 建立用户态 WARP WireGuard/SOCKS5 后端，不创建 wg0、不替换系统默认路由。
- `sb-manager warp diagnose [domain]` 检查后端健康、SOCKS5 出站、sing-box route/sniff、域名后缀匹配和服务状态。
- `sb-manager version` 显示管理器版本；`sb-manager update --check` 检查更新；`sb-manager update` 校验 `release.json` 的 SHA-256 后备份并原子更新管理器。
- `sb-manager install` 读取已有 `manager.json`，沿用当前协议、节点端口、凭据与证书，并覆盖应用服务配置。
- `sb-manager subscription update` 更新订阅生成程序。`sb-manager subscription rotate` 撤销旧订阅地址并生成新地址。
- WARP 域名分流仍为 TCP-only；UDP/QUIC、DNS、裸 IP、ECH 隐藏 SNI 不保证按域名后缀匹配。

## 1.4.9 更新内容

### 旧协议处理按钮

网页新增两个互斥选项：

- **保留以前的协议（默认）**：本次勾选的协议新增或更新；旧安装中已存在但本次未勾选的协议继续保留。
- **不保留以前的协议**：只保留本次勾选的协议；未勾选的旧协议会从 sing-box 配置和 manager.json 状态中移除。

保留模式会继续使用旧协议已有端口和凭据。若旧协议共享 TLS 证书域名或 Reality SNI，且本次只更新其中一部分，安装器会拒绝不兼容的共享参数更改，避免悄悄破坏未勾选的旧节点。首次安装时没有旧节点，两种方式效果相同。

网页配置升级到 Schema 10。Shell 后端仍兼容旧 Schema 5–9；旧版本配置按原来的替换同步语义处理。

## 1.4.8 更新内容

### Snell v6

- 新增 Snell v6 服务端入站配置，使用 sing-box 内置协议实现，不需要另外下载独立 Snell 服务端。
- Snell v6 从 **sing-box 1.14.0** 开始支持。安装器会在选择 Snell v6 时检查最低内核版本；低于 1.14.0 时会尝试安装满足要求的官方内核，不会把旧内核误报为兼容。
- 服务端自动生成 32 字节随机 PSK（64 个十六进制字符）；PSK 不写入网页静态文件，也不会放入公开链接。
- 提供 `default`（推荐）和 `unshaped` 两种模式。`default` 使用流量整形；`unshaped` 关闭整形但仍保留 AEAD 加密。不在网页中提供会移除加密层的 `unsafe-raw`。
- 管理器生成权限为 `0600` 的 sing-box 客户端 JSON：`/etc/sing-box/snell-v6-client-primary.json`，若设置了独立 IPv6 地址，还会生成 `snell-v6-client-ipv6.json`。
- 管理菜单支持增量添加、删除、修改端口、修改 mode、轮换 PSK 和重新生成客户端配置。
- 端口与其他协议共同参与冲突检测和端口历史管理。Snell v6 使用一个 TCP 监听端口。
- 不生成虚构的 `snell://` 分享 URI。通过 sing-box 客户端 JSON 导入，或在兼容客户端中手动填写服务器地址、端口、版本、PSK 和 mode。

官方配置依据：
- [sing-box Snell inbound](https://sing-box.sagernet.org/configuration/inbound/snell/) — Snell v6 结构及最低版本。
- [sing-box Snell outbound](https://sing-box.sagernet.org/configuration/outbound/snell/) — 客户端出站结构。

### 网页界面

- 所有协议的勾选框、协议名称和端口输入框现在放在同一行。
- 采用浅色背景、紧凑卡片、双列响应式布局；窄屏自动改为单列，但每个协议的端口仍与名称同行。
- 新增 Snell v6 勾选项和 mode 选择。
- 网页配置升级为 Schema 9；管理器仍兼容旧 Schema 5–8 配置。Schema 9 对启用协议的端口重复和占用继续严格失败关闭。
- 网页安装器固定校验 Shell 版本、功能标记、POSIX Shell 语法和 SHA-256；不匹配时不会替换现有管理器。

### 保留的协议与功能

- AnyTLS
- AnyTLS + Reality
- VLESS + WebSocket + TLS（直连 / Cloudflare Argo）
- VLESS + Reality
- Shadowsocks 2022
- NaiveProxy（源站 IP、TLS SNI、HTTP/2 ALPN、TCP / sing-box UDP-over-TCP 客户端配置）
- **Snell v6**
- Debian / Ubuntu / Alpine；POSIX `sh`、dash、BusyBox ash
- HTTP-01 / Cloudflare DNS-01 / 手动证书、证书校验和回滚
- systemd / OpenRC、Cloudflare Tunnel、BBR、节点导出、端口历史

## Snell v6 使用方法

### 需要准备的信息

1. **服务器地址**：可以是 VPS 公网 IPv4、IPv6 或直连 DNS 域名。域名应解析到 VPS 源站，不要把 Cloudflare 橙云代理地址当作任意 TCP 代理入口。
2. **TCP 端口**：网页中可以手动填写 1024–65535 的端口；留空则优先复用历史端口，否则自动分配。
3. **PSK**：由管理器自动生成，无需提前准备。安装后可在菜单 6 的 Snell v6 专属参数中查看 / 轮换。
4. **版本**：Snell `version=6`，服务端和客户端 sing-box 均需 1.14.0 或更新版本。
5. **mode**：默认 `default`；可选 `unshaped`。建议先用 `default`。

Snell v6 不需要 TLS 证书、TLS SNI、Reality SNI、Cloudflare Token 或单独的 Snell 二进制。标准 Snell v6 的 UDP 流量由 TCP 连接承载，服务器防火墙通常只需放行所选 TCP 端口；客户端需启用 UDP 网络支持。

### 网页安装步骤

1. 打开 <https://mxw1589.github.io/jiedian/>。
2. 勾选 **Snell v6**。端口留空时自动分配。如果只需要 Snell，请取消默认预选的 Argo WS。
3. 在“Snell v6 参数”中选择 `default`（推荐）或 `unshaped`。
4. 在“节点 IP 类型”中保留默认的自动检测，或选定需要的单栈。源站地址留空时由 VPS 检测。连接纯 IPv6 节点需要客户端具备 IPv6 连通性。
5. 复制网页自动生成的安装 / 同步命令，在 VPS root SSH 终端执行。
6. 安装完成后执行 `/usr/local/sbin/sb-manager`，查看节点信息；管理器会输出 TCP 端口、PSK 和客户端 JSON 文件位置。
7. 在 VPS 防火墙及服务商安全组放行该 TCP 端口。如果使用 NAT VPS，还需要把公网映射端口映射到该 VPS 的本机 TCP 监听端口。

### 导入客户端

安装完成后，客户端配置文件位于：

```text
/etc/sing-box/snell-v6-client-primary.json
/etc/sing-box/snell-v6-client-ipv6.json   # 仅在存在独立 IPv6 地址时生成
/etc/sing-box/snell-v6-mihomo.yaml       # Mihomo 1.19.34+
```

通过 SSH/SFTP 安全下载，例如：

```bash
scp root@YOUR_SERVER:/etc/sing-box/snell-v6-client-primary.json ./snell-v6-client.json
```

然后在支持 sing-box 1.14.0+ 的客户端中选择“导入配置文件 / 从文件导入”，选择 `snell-v6-client.json`，再启用该配置。该完整配置默认创建本机 `127.0.0.1:2080` mixed（HTTP/SOCKS）入站，并将出站路由到 Snell v6。若客户端已有自己的完整配置，不要直接覆盖；请将 JSON 中的 Snell outbound 合并到现有 `outbounds`，并按自己的路由需求设置 `route.final`。

使用 Mihomo 1.19.34+ 时，可以导入本地 `snell-v6-mihomo.yaml` 或 `sb-manager nodes` 输出的远程 `mihomo.yaml` 链接。Clash Verge 在仍使用旧内核时可继续刷新兼容订阅 `clash.yaml`。更多配置步骤见 [Snell v6 使用与导入说明](docs/SNELL_V6_CN.md)。

手动合并时的 Snell outbound 结构示例：

```json
{
  "type": "snell",
  "tag": "snell-v6",
  "server": "2001:db8::1234",
  "server_port": 23456,
  "version": 6,
  "psk": "替换为管理器生成的PSK",
  "mode": "default"
}
```

本项目不生成非标准或未经验证的 `snell://` 分享链接。

客户端 JSON 包含 PSK，服务器端文件权限为 `0600`。请勿把 JSON、PSK 或网页生成的安装命令提交到公开 GitHub、截图或群聊。若怀疑泄露，请在管理菜单 6 轮换 PSK，并重新导入新配置。

### IPv6-only VPS 的重要限制

如果 VPS 只有公网 IPv6（没有公网 IPv4），Snell v6 仍可正常提供 IPv6 入站，但连接它的客户端也必须能访问 IPv6。**IPv4-only 客户端不能直接连接 IPv6-only VPS。** NAT64 只可能解决 VPS 主动访问 IPv4 网站的出站问题，不会凭空提供 IPv4 入站地址。若需要 IPv4-only 客户端连接，必须另行提供 IPv4 网关 / NAT 端口转发或独立公网 IPv4。

## ZIP 下载、解压与测试

### 从 GitHub Pages 对应仓库下载 main 分支 ZIP（发布到 GitHub 后使用）

```bash
apt-get update
apt-get install -y curl unzip python3 jq
curl -fL --retry 3 --connect-timeout 10 \
  https://github.com/mxw1589/jiedian/archive/refs/heads/main.zip \
  -o /tmp/jiedian-main.zip
mkdir -p /opt/jiedian
unzip -o /tmp/jiedian-main.zip -d /opt/jiedian
cd /opt/jiedian/jiedian-main
sh tests/run-tests.sh
```

`release.json`、网页安装器、远程热修复脚本和 ZIP 本地原地更新器均校验当前同一版本的管理脚本 SHA-256。

## 发布到 GitHub Pages

在 GitHub 仓库确认 Pages 的发布源为 `main` 分支根目录。发布新版时，将管理脚本、订阅脚本、网页和发布清单放在同一次提交中。更新网页的 `RAW_URL` 版本参数、`EXPECTED_VERSION` 和 `EXPECTED_SHA256`，以及 `release.json` 的校验值。

## 回归测试

在 Linux、macOS 或 WSL 中运行：

```sh
./tests/run-tests.sh
```

测试覆盖 POSIX Shell / dash / BusyBox ash、网页 HTML ID 与 JavaScript 引用、网页安装器完整性、协议端口与配置、NaiveProxy / Snell v6 客户端配置、Argo 开机恢复与节点刷新、全部协议本机监听诊断、证书 / ACME 回滚、Cloudflare 凭据、NAT64 / HTTP-01 诊断、Cron 所有权、管理器锁和 systemd / OpenRC 检测。

## 验证边界

自动化测试验证本地生成逻辑、JSON 结构、版本门槛、端口冲突和文件权限；并不等于已在所有 Debian / Ubuntu / Alpine 发行版、所有客户端 App 或用户实际 VPS 上完成真实外网连接和吞吐量测试。发布前请在测试 VPS 上运行 sing-box `check`，并从独立 IPv6 网络实际导入客户端测试 TCP 连接和 DNS。

## 旧协议保留 / 替换模式使用说明

在网页协议列表下方选择旧协议处理方式：

1. **保留以前的协议（默认）**。未勾选的旧节点仍保持启用。勾选的协议可以新增或更新。
2. **覆盖安装**。以本次勾选的协议、端口、节点地址和 SNI 重建配置，未勾选的节点会移除。需保留 VPS 公网端口映射时，请填写对应的现有监听端口。

保留模式会尽量复用旧端口、密码、UUID、PSK、证书和 Argo 凭据。由于 AnyTLS、NaiveProxy、直连 WS 共用 TLS 域名 / 证书，两个 Reality 入站共用 Reality SNI，如果保留的旧协议依赖这些共享参数，安装器会阻止对其进行不兼容的更改。此时可恢复原参数，或选择替换模式后再修改。

管理器按网页生成的 Schema 11 JSON 执行。覆盖时，继续启用的节点沿用服务端已生成的 UUID、密码和 PSK。现有订阅客户端刷新原地址即可取得更新后的节点列表。

## Cloudflare WARP 与自定义域名后缀分流（安全模式）

Debian / Ubuntu systemd VPS 使用 `sb-manager warp install`，或在主菜单 23 选择 1，安装第三方 WGCF + WireProxy。WireProxy 在用户态通过 `127.0.0.1:40000` 提供 SOCKS5，VPS 默认路由继续直连。`sb-manager warp wireproxy-install` 是同一个安装入口。官方客户端兼容入口为 `sb-manager warp official-install`，需要该客户端确实支持 MASQUE Local Proxy。只有 SOCKS5 访问 Cloudflare trace 返回 `warp=on` 或 `warp=plus` 后，才允许启用 sing-box 分流。

分流只匹配 TCP：
- 在 WARP 域名规则前先执行 sing-box `action: sniff`，识别 TLS SNI / HTTP Host；解决客户端先把域名解析为 IP、服务端仅看到 IP 而无法命中后缀规则的问题。
- 输入 `example.com` 会同时匹配精确域名 `example.com` 和子域名 `.example.com`，并按域名标签边界匹配，不会误匹配 `notexample.com`。
- 一次可输入多个后缀。支持空格、逗号、分号、制表符或换行分隔；支持 `*.example.com` / `.example.com` 写法并自动规范化为 `example.com`。输入会转小写、去重；批次中只要有一个后缀格式无效，整批都会拒绝，不会部分写入。
- UDP / QUIC、常规 DNS（53 端口）以及未匹配域名继续走原有 direct 路径。WARP Local Proxy 的 SOCKS5 转发在本项目中只承载 TCP，不会把 UDP 强行塞入不支持的代理链路。
- sing-box 显式设置 `route.final: direct`，作为未匹配流量的兜底。
- 本地 SOCKS5 健康检查通过后才启用分流。如果重连失败，已启用的分流会尝试恢复直连并保留后缀列表。
- WARP 模式、MASQUE 或代理端口无法确认时，脚本绝不继续执行 `warp-cli connect`，避免意外启用全局 WARP 隧道并接管 VPS 默认路由。

### Google / Gemini / YouTube 一键域名分流（其他流量保持 Direct）

Debian / Ubuntu + systemd VPS 可直接复制执行下面整段命令。`warp repair` 会先检查现有后端；如果尚未安装，会进入安装流程（首次 WGCF 注册需要在终端接受服务条款）。修复通过后才添加域名并启用 TCP 域名分流。未匹配域名仍走 `direct`，不启用全局 WARP。

```sh
sb-manager warp repair && \
 sb-manager domain add \
  google.com \
  gemini.google.com \
  googleapis.com \
  gstatic.com \
  googleusercontent.com \
  clients6.google.com \
  withgoogle.com \
  youtube.com \
  youtube-nocookie.com \
  youtu.be \
  googlevideo.com \
  ytimg.com \
  ggpht.com \
  gvt1.com \
  gvt2.com \
  gvt3.com && \
 sb-manager warp enable && \
 sb-manager warp diagnose gemini.google.com && \
 sb-manager warp diagnose www.youtube.com
```

`google.com` 已覆盖 `gemini.google.com`，单独列出 Gemini 是为了让规则清单更直观；`googleapis.com` 覆盖 Gemini API 主机（例如 `generativelanguage.googleapis.com`）。YouTube 视频流常用的 `googlevideo.com`、图片 `ytimg.com` / `ggpht.com` 也已加入。此功能仍是 TCP-only：UDP/QUIC、普通 DNS、裸 IP 和 ECH 隐藏 SNI 不保证命中规则，按 direct 兜底。查看或删除规则：`sb-manager domain list` / `sb-manager domain remove google.com youtube.com`。

```sh
# 安装 Linux 用户态 WARP 后端（Debian/Ubuntu systemd）
sb-manager warp install

# 官方 Local Proxy 兼容入口
sb-manager warp official-install

# 一次添加多个后缀（空格分隔）
sb-manager domain add example.com google.com youtube.com

# 也可以在一个参数中用逗号或分号分隔
sb-manager domain add "openai.com, github.com; chatgpt.com"

# 查看/批量删除规则
sb-manager domain list
sb-manager domain remove google.com youtube.com

# 启用 WARP 代理分流、连接 WARP 并重建 sing-box 配置
sb-manager warp enable

# 查看状态或单独连接/断开 WARP
sb-manager warp status
sb-manager warp diagnose              # 诊断 WARP 后端、SOCKS5、sing-box 路由和服务状态
sb-manager warp diagnose example.com # 额外模拟检查域名是否命中后缀列表
sb-manager warp disable   # 关闭 sing-box 的 WARP 分流，WARP 本地代理保持连接
sb-manager warp connect   # 重新连接并通过 SOCKS5 健康检查
sb-manager warp disconnect  # 先关闭分流，再断开 WARP

# 紧急网络恢复：断开可能存在的全局 WARP 隧道，再关闭 sing-box 分流
sb-manager warp recover

# 清空域名后缀规则
sb-manager domain clear
```

### 更新已有 VPS 的域名分流管理器

在 VPS 的 root 终端运行 `sb-manager update`。新版会校验 GitHub 发布清单和脚本，并备份当前管理器。需要按保存的节点状态重建服务配置时，接着运行 `sb-manager install`。遇到旧版 WARP 导致 GitHub 无法连接时，先执行 `sb-manager warp recover` 恢复直连，更新后可用 `sb-manager warp enable` 重新启用已保存的规则。

`scripts/update-domain-split-hotfix.sh` 固定校验 v1.5.44 管理器，适用于管理器已发布到 GitHub main 后的远程热修复；已有 VPS 更推荐使用 `scripts/update-manager-preserve.sh`，从 ZIP 本地安全更新且不重建协议配置。

注意：
- WireProxy 自动安装仅支持 Debian/Ubuntu systemd；Alpine 可继续使用已验证可用的本地 SOCKS5 代理后端，但本版不自动部署 WireProxy OpenRC 服务。
- 使用 WireProxy 后端时，WGCF 注册和 WireGuard 配置生成必须成功，WireProxy SOCKS5 端口为 `127.0.0.1:40000`；使用旧版 warp-cli 后端时，Local Proxy / WarpProxy 与 MASQUE 设置必须通过检查。
- 域名规则使用 sing-box `route.rules` 的 `network: [tcp]`、`domain`、`domain_suffix` 和 `action: route`。WireProxy 用户态后端不接管 VPS 系统默认路由；旧 Local Proxy 兼容路径也不应切换为全局 WARP。
- `sb-manager warp recover` 是紧急恢复入口：先断开 WARP 客户端，再关闭 sing-box WARP 分流。
- 如果旧版开启分流后出现无法上网，先执行 `sb-manager warp recover` 恢复直连，再更新管理器；更新后重新添加多个后缀并启用分流。
- 域名规则通过 TLS SNI / HTTP Host 嗅探；未携带可识别域名信息的裸 IP 连接、ECH 隐藏的内层 SNI 或非 HTTP/TLS TCP 流量不能保证按域名后缀分流，会按 direct 兜底处理。
- SSH 断开时管理器会忽略 `SIGHUP`，已启动的安装/更新步骤可继续执行；如果任务正在等待交互输入，建议先完成输入再断开。可重新 SSH 后查看 `journalctl -u sing-box` 和管理器日志。

参考文档：
- Cloudflare WARP modes / Local proxy：<https://developers.cloudflare.com/warp-client/warp-modes/>
- Cloudflare One Local proxy 的 MASQUE 要求与限制：<https://developers.cloudflare.com/cloudflare-one/team-and-resources/devices/cloudflare-one-client/configure/modes/>
- sing-box Route Rule / Rule Action：<https://sing-box.sagernet.org/configuration/route/rule/> 和 <https://sing-box.sagernet.org/configuration/route/rule_action/>

### 客户端日志边界：DNS、NaiveProxy 与连接取消

- 日志若出现 `dns_proxy_out`、`dial udp <地址>:<端口>: no route to internet`，这是 Karing / Windows 客户端的 DNS 出站路径问题。VPS 上的 `sb-manager warp repair` 只能修复 VPS 的 WireProxy 服务，不能替客户端更改 DNS 上游、DNS 出站代理或 Windows 本地路由。
- `NXDOMAIN` 是 DNS 对某次查询返回的“名称不存在”结果；它与 `no route to internet`、DNS 超时不是同一种错误。应结合具体查询域名和所用 DNS 上游判断，不要仅凭 NXDOMAIN 修改 WARP。
- `insecure is not supported on naive outbound` 表示客户端加载的 NaiveProxy 出站包含当前 sing-box 不支持的 `insecure` 字段。1.5.40 的订阅导出会剔除 Naive outbound / TLS 对象中的该字段，并保留 `tls.server_name` 做正常证书主机名验证；服务器端更新不会自动改写 Karing 已导入的旧节点，需删除旧导入项，再从当前 `/etc/sing-box/naive-client.json` 或 `naive.json` 重新导入。外部订阅节点应由其提供方修正。
- `context canceled`、`operation was canceled`、本机回环连接 `connection aborted` 常出现在客户端重载、关闭或 URLTest 取消期间；需要在 Karing 稳定运行后重新测试，不能单独作为远端 VPS 节点失效的证据。
- Jiedian 的 WARP 域名分流发生在 VPS sing-box 入站流量上；它不会接管 Karing 的 DNS 查询，也不会改变客户端本地 `dns_proxy_out`。当前域名规则只匹配 TCP，UDP/QUIC 和普通 DNS 按现有路径处理。

## TCP BBR 智能网络调优（v1.5.3）

本功能参考 `Eric86777/vps-tcp-tune` 的 BBR 直连/落地优化思路，将核心 TCP 缓冲区调优合并进 Jiedian。它复用 Jiedian 已有的 BBR 检测与启用功能，不下载或安装第三方内核。

### 命令

```sh
# 查看当前 TCP / BBR 参数
sb-manager tcp-tune status

# 应用 1 Gbps、亚太线路配置
sb-manager tcp-tune apply 1000 asia

# 应用 500 Mbps、美国/欧洲远距离线路配置
sb-manager tcp-tune apply 500 overseas

# 交互式应用：输入带宽和地区
sb-manager tcp-tune apply

# 恢复应用前记录的 TCP 参数
sb-manager tcp-tune restore
```

主菜单 `26. TCP BBR 智能网络调优`，可交互查看、应用和恢复。

### 带宽档位与内存保护

缓冲区档位参考上游脚本的功能 3。1 Gbps 时，亚太档为 16 MB，美国/欧洲远距离档为 64 MB。实际值还会按物理内存封顶：单连接缓冲区不超过物理内存的 1/32，最低 4 MB。例如 512 MB RAM 的 VPS，即使选 1 Gbps 远距离档，也会封顶为 16 MB。

`net.ipv4.tcp_mem` 根据物理内存和系统实际页大小计算，三个阈值分别按总页数的 1/16、1/8、1/4 计算，并设最低保护值。`tcp_max_tw_buckets` 参考上游规则：优先使用 `tcp_ehash_entries / 2`，旧内核则保留当前值，并确保不低于 5000，避免把较大内存 VPS 的 TIME_WAIT 上限调低。TCP 缓冲区、连接队列、端口范围、Keepalive、UDP 最小缓冲区等参数逐项尝试；内核没有对应 `/proc/sys` 项或拒绝写入时会跳过，并报告跳过数量。

### 安全与兼容边界

- 仅在用户明确执行 `apply` 后修改参数；不会自动运行 Speedtest，也不会猜测带宽。请按 VPS 套餐的实际上行带宽填写 Mbps。
- 若内核提供 BBR，应用完成后会调用 Jiedian 现有 BBR 启用逻辑；若没有 BBR，则只应用可用的 TCP 参数并保留原拥塞控制算法。
- 不会自动安装 XanMod 或升级 Linux 内核。BBR v3 是否可用取决于当前 VPS 内核；脚本不会把普通 BBR 冒充成 BBR v3。
- Debian/Ubuntu 使用独立的 `/etc/sysctl.d/zz-sb-manager-tcp-tune.conf`；Alpine 只在 `/etc/sysctl.conf` 末尾维护 `SB-MANAGER TCP TUNE` 专属区块。不会批量注释或重命名用户现有 sysctl 文件；检测到外部同名参数时只提示，不擅自修改。
- 使用 Jiedian 专属原值快照 `/etc/sing-box/tcp-tune-previous.conf`。重复应用不会覆盖第一次备份；恢复时只还原本功能管理的参数并移除专属持久化配置，快照会改名保留为 `.restored.*`。
- `tcp-tune restore` 只恢复 TCP 调优参数，不会关闭单独管理的 BBR。卸载 Jiedian 时会先尝试恢复 TCP 调优，再恢复 BBR。
- 不会替换网卡当前的 `tc` qdisc，不会添加 iptables MSS 规则，也不会修改 Swap、VM、文件描述符或 RPS/RFS。已有 CAKE、HTB、端口限速及其他队列配置因此不会被本功能覆盖。

上游功能 3 还包含内核安装、Swap、VM、RPS/RFS、MSS clamp、网卡 qdisc 和其他系统工具；这些并非纯 TCP sysctl 调优，未直接搬入 Jiedian，以免影响现有 VPS 网络和其他服务。上游 MIT 许可与适配范围见 `THIRD_PARTY_NOTICES.md`。



## 命令行版本检查与更新

```sh
# 显示当前管理器版本
sb-manager version

# 只检查 GitHub release.json，不修改文件
sb-manager update --check

# 下载、SHA-256 校验、Shell 语法检查、备份并原子更新管理器
sb-manager update

# 使用新版管理器覆盖应用现有节点配置（包括已启用的 Snell v6）
sb-manager install

# 检查或升级当前 VPS 的 sing-box 内核
sb-manager core update --check
sb-manager core update
```

管理器从原项目 GitHub 地址读取 `release.json`，旧版脚本备份保存在实际安装路径旁的 `sb-manager.backup.*`。既有 VPS 可以执行 `sb-manager update && sb-manager update --apply`，按 VPS 保存的节点状态应用新版。要用网页上的最新参数覆盖旧配置，刷新网页，主动选择覆盖安装，再运行新生成的命令。如果 VPS 已有 `sb-manager` 但丢失了 `manager.json`，请先从备份恢复管理状态。

内核升级从 SagerNet 官方稳定发布下载，沿用当前节点端口、凭据、证书和分流配置。

## 管理器锁诊断

新版 `sb-manager` 菜单会等待正在运行的任务。也可以随时用以下命令查看锁状态：

```bash
sb-manager lock-status
```

它会显示锁 PID、进程启动时间标识和命令行。若显示管理器仍在运行，请等待原安装任务退出；不要直接删除 `/run/lock/sb-manager.lock` 或 kill 未确认的 PID。若进程已退出或 PID 被复用，下一次正常启动或 1.5.43 ZIP 原地更新器会安全回收旧锁。更新器会保留安装日志、任务状态文件和端口历史。

## 1.5.43 客户端日志诊断补丁

对 Karing / sing-box 客户端日志进行离线分类（不会修改系统或节点配置）：

```bash
python3 scripts/diagnose-client-log.py karing.log
```

- `no route to internet` 且指向 `8.8.8.8:53` / `223.6.6.6:53`：客户端本机没有到 DNS 服务器的可用路由。先恢复默认网关、TUN/系统代理和本机防火墙；这不是 VPS 上 TUIC 分享链接生成器能够修复的问题。
- `insecure is not supported on naive outbound`：客户端仍在使用含旧 `insecure` 字段的 Naive 配置。重新导入最新 `naive.json` / `naive-client.json`；也可先运行 `python3 scripts/sanitize-naive-config.py <客户端JSON文件>`，再导入生成的 `.sanitized.json`。不要关闭 TLS 验证。
- TUIC `i/o timeout`：在 VPS 运行 `sb-manager nodes check` 确认 UDP 监听，并在 VPS 防火墙、云安全组和 NAT 同时放行 manager.json 中的 TUIC UDP 端口。
- TUIC 探测 `EOF`：不等于 URI 一定错误；先确认客户端 DNS/路由正常，再检查 UDP/QUIC 路径与探测目标可达性。

日志诊断只能指出故障层次，无法从客户端日志单独证明 VPS 公网 UDP 已放行。`sb-manager nodes check` 是 VPS 本机监听检查，不代替外网 UDP 握手测试。
