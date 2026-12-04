> 历史记录：本报告针对 Jiedian Manager 1.5.7 的 2026-12-02 基线审计，不代表 1.5.18 当前状态。当前版本请查看 `docs/RELEASE_1.5.18.md`。

# Jiedian Manager 1.5.7 项目级审计报告（第一阶段）

- 审计日期：2026-12-02
- 审计基准：用户上传的 `jiedian.zip`
- 项目版本：**1.5.7**
- 当前 Git 提交：`e537f19ee74607bd3d924d224b363c3b2db30d6d`
- 审计阶段：**阶段一——建立功能清单、验证基线、记录问题；不修改运行逻辑**

## 1. 执行摘要

本次审计以 ZIP 内的源代码和 Git 历史为准，没有推倒重写，没有改动管理器、网页、订阅服务或 VPS 配置。

项目已有较完整的功能基础：

- 8 种代理协议；
- 3 种订阅格式；
- 网页 Schema 11 安装器；
- Debian / Ubuntu / Alpine 的系统分支；
- systemd / OpenRC 服务管理；
- HTTP-01、Cloudflare DNS-01、手动证书；
- Cloudflare Argo、WARP 官方后端、WireProxy；
- TCP BBR 与独立 TCP Tune；
- 管理器更新和 sing-box 内核更新、配置检查及回滚。

**基线版本与 SHA-256 一致**，但当前项目还不能判定为“全面验收通过”。主要原因是：

1. `sh tests/run-tests.sh` 会被 Argo 测试脚本自身的 POSIX Shell 函数命名错误中断；
2. BBR 自动启用流程会修改全局拥塞控制和默认 qdisc，且没有备份同名持久化配置文件的原始内容；
3. 三种订阅目前是独立手动部署脚本，不是管理器内完整托管的服务生命周期；
4. OpenRC 服务文件没有配置与 systemd 等价的进程崩溃自动拉起策略；
5. 没有真实 VPS 的网络基线、压力测试、CPU / 内存长时间采样，也没有真实客户端导入与连接验收。

以上问题已记录为后续任务，本阶段没有擅自修复。

## 2. 项目基线与版本链路

| 项目 | 审计结果 |
|---|---|
| ZIP 完整性 | 通过，归档可正常读取 |
| Git 分支 | `main` |
| 远程分支 | `origin/main` |
| 本地与远程 HEAD | 一致，均为 `e537f19` |
| 审计开始前 Git 工作区 | 干净，无未提交修改 |
| Git 跟踪文件 | 43 个 |
| 主 Shell 函数 | 216 个 |
| Python 自动化测试 | 27 个 |
| Shell 测试 | 1 个 |
| 管理器版本 | `1.5.7` |
| 网页版本 | `1.5.7` |
| `release.json` 版本 | `1.5.7` |

管理器脚本 SHA-256：

```text
101384834ef9a9583c9b6014fee028d6ca4e9e883b5fb968e213b4ca7be1594c
```

验证结果：

- `release.json.sha256` 与 `sb-manager-debian-alpine.sh` 实际 SHA-256 一致；
- `index.html` 的 `EXPECTED_VERSION` 为 `1.5.7`；
- `index.html` 的 `EXPECTED_SHA256` 与管理器脚本一致；
- 网页 `RAW_URL` 固定到提交 `bd8d4f0500fb8c2ebd72acc0fc100422476655c0`；经 Git 对象读取，该提交中的管理器脚本与当前脚本 SHA-256 相同；
- `scripts/update-domain-split-hotfix.sh` 的 SHA-256 固定值与当前管理器脚本一致。

**版本发布链路：通过静态核验。** 远端 GitHub Pages / Raw 实际网络下载与部署未在本次环境中进行。

## 3. 功能完整性清单

状态说明：

- **代码存在**：源码中能定位到相应实现；
- **自动化测试通过**：当前测试能验证的代码路径通过；
- **需真实环境验证**：不能仅凭静态检查或模拟测试标记为完成。

### 3.1 八种协议

| 协议 | 服务端配置 / 节点生成 | 自动化覆盖 | 真实客户端连接 |
|---|---|---|---|
| AnyTLS | 代码存在；TLS、密码、端口及节点输出路径存在 | 项目检查、订阅格式测试覆盖 | 未验证 |
| AnyTLS + Reality | 代码存在；Reality SNI、公钥、Short ID、客户端 JSON 路径存在 | 项目检查、订阅 sing-box JSON 覆盖 | 未验证 |
| VLESS + WebSocket + TLS 直连 | 代码存在；WS Path、Host、TLS、端口路径存在 | 订阅格式测试覆盖 | 未验证 |
| VLESS + WebSocket + TLS Argo | 固定 Tunnel / Quick Tunnel 路径存在；WS 入站绑定回环地址 | Argo 测试原始 harness 有缺陷；临时修正测试 stub 后通过 | 未连接真实 Cloudflare |
| VLESS + Reality | 代码存在；UUID、Vision flow、Reality 密钥及 Short ID 路径存在 | 项目检查、订阅格式测试覆盖 | 未验证 |
| Shadowsocks 2022 | 代码存在；TCP/UDP 端口及 SIP002 分享链接路径存在 | 节点导出和订阅格式测试通过 | 未验证 |
| NaiveProxy | 代码存在；HTTP/2、TLS SNI、源站 IP 客户端 JSON、TCP/UoT 配置路径存在 | `test_naive.py`、订阅格式测试通过 | 未验证 |
| Snell v6 | 代码存在；sing-box 1.14.0+、PSK、mode、客户端 JSON 路径存在 | `test_snell_v6.py`、项目检查、订阅格式测试通过 | 未验证 |

**结论：** 八种协议均能在源码中找到配置或节点生成实现。自动化测试覆盖了配置构造、端口、节点导出和部分订阅序列化；没有任何一项因此获得“真实客户端连接已通过”的结论。

### 3.2 安装、增量添加、删除、端口和配置恢复

| 功能 | 代码证据 / 测试 | 状态 |
|---|---|---|
| 首次安装和覆盖安装 | 安装向导、状态校验、备份及配置应用路径 | 代码存在；未做真实 VPS 安装 |
| 增量添加协议 | 主菜单 18、增量添加函数 | 代码存在；协议策略测试覆盖部分路径 |
| 删除单个协议 | 主菜单 19、协议状态清理路径 | 代码存在；未做真实 VPS 删除 |
| 按协议编辑参数 | 主菜单 20，SNI、地址、端口、凭据修改路径 | 代码存在；未做真实 VPS 操作 |
| 单个 / 批量端口修改 | 端口历史、冲突检查、随机分配 | `test_ports.py` 通过 |
| 保留旧协议 / 替换旧协议 | Schema 11 `protocol_policy` | `test_protocol_policy.py` 通过 |
| 配置应用前验证 | 临时配置执行 sing-box `check` | 代码存在 |
| 配置应用失败回滚 | 备份 config 与 manager state，重启失败时恢复 | 代码存在；自动化覆盖部分回滚路径 |
| 卸载 | 停止服务、移除管理器文件、恢复 TCP Tune / BBR、清理应用目录 | 代码存在；未执行真实 VPS 卸载验收 |

### 3.3 网页安装器

已确认：

- `index.html` 版本为 1.5.7；
- 网页 Schema 为 11；
- JS 对输入框的 `input` / `change` 事件绑定 `render()`，输入变化会重新生成预览；
- 协议切换会同步字段显隐和启用状态；
- 至少一种协议、端口范围、端口重复、IP 模式、域名、Argo Token、Reality SNI 等存在验证逻辑；
- 缺失的 Argo 域名、Argo Token、TLS 域名有对应字段错误标记；
- 命令生成失败时，复制 / 下载 / 导出按钮会禁用；
- 安装命令包含版本、SHA-256、Shell 语法检查、备份、原子替换及失败恢复逻辑；
- JavaScript 语法检查和 HTML DOM ID 静态检查通过。

需要补充的验收：

- 没有 Playwright / Selenium 等真实浏览器交互测试；
- 没有真实 Android / iOS 移动端视口和桌面浏览器布局测试；
- 当前 `readAddressHistory()` 在 localStorage 读取异常时捕获异常并回退为空列表，页面仍继续渲染和生成命令；它没有实现“历史初始化失败即阻止预览 / 提交”的严格 fail-closed 行为。历史数据目前只用于地址自动补全，不是后端配置的权威来源，但这与提出的严格要求仍有差异。

### 3.4 三种 VPS IP 订阅

实现文件：`scripts/sb-subscription.py`。

| 项目 | 当前实现 / 状态 |
|---|---|
| Clash / Mihomo | YAML 序列化实现存在 |
| sing-box | JSON 配置序列化实现存在 |
| v2rayN | Base64 订阅及 URI 序列化实现存在 |
| 同一 VPS IP、不同路径 | URL 生成函数按同一传入 IP 输出三种不同文件路径 |
| 随机 Token | `secrets.token_urlsafe(32)`，43 字符 |
| Token 文件权限 | 创建为 `0600`；读取时拒绝 group/world 权限 |
| 鉴权 | 比较 Token；错误 Token 返回 404 |
| TLS | TLS 服务端上下文，最低 TLS 1.2；检查证书有效期和 IP SAN |
| 缓存 | 返回 `Cache-Control: private, no-store` |
| 访问日志 | HTTP `log_message()` 被覆盖，不记录包含 Token 的请求路径 |
| 实时状态 | 每次请求重新读取 `/etc/sing-box/manager.json` 并重新生成格式 |
| NAT 公网端口 | 有 `--public-port` 参数 |
| IPv6 URL | 输出方括号形式的 IPv6 Host |
| 并发 | 线程服务器，最多 16 个并发 worker，连接 socket 设 5 秒超时 |

已通过的自动化测试包括：HTTPS 本地请求、错误 Token 拒绝、HEAD、no-store、IP SAN、三种格式序列化、敏感字段过滤，以及 manager.json 更新后订阅内容刷新。

**重要边界与缺口：**

1. 订阅目前是独立手动部署脚本。主管理器 Shell 和网页没有订阅安装、启动、停止、状态、卸载或服务配置集成；README 要求用户手动复制脚本并运行 `sb-subscription serve`。
2. 仓库没有订阅服务专用的 systemd / OpenRC unit 模板或自动安装器。
3. README 明确要求证书续期后手动重启订阅服务；没有接入现有证书续期 reload hook 的自动重载流程。
4. `tls_context()` 检查证书过期时间和 IP SAN，并加载证书 / 私钥，但没有验证证书链是否受客户端信任。自签名证书也能通过当前服务端加载步骤；客户端是否信任必须另行验证。
5. `--listen` 与 `--ip` 的地址族没有显式一致性检查；错误组合可能造成服务绑定地址与输出订阅 URL 不一致。
6. 服务默认会把包含 Bearer Token 的三条 URL 输出到 stdout；README 已提醒由服务管理器托管时必须使用 `--quiet`。后续应把安全默认值和部署模板统一。
7. 服务读取的是 `manager.json` 管理状态，不是直接解析运行中的 `config.json`。这符合当前 README 的设计，但如果用户手动改动运行配置而不更新管理状态，两者可能产生差异。

### 3.5 网络性能与 TCP

已有功能：

- BBR 检测、启用、持久化和恢复；
- TCP Tune 根据用户输入带宽档位、地区和 RAM 计算参数；
- 读取内存并限制缓冲区；
- 检查内核参数是否存在；
- 写入后回读校验；
- 记录原始运行时参数并提供恢复；
- Debian/Ubuntu 与 Alpine 使用不同持久化方式。

自动化测试：

- `test_tcp_tune.py` 通过，覆盖计算、内存封顶、缺失参数跳过、写入校验、备份与恢复、Alpine managed block。
- 但测试 harness 把 `enable_bbr()` 替换成空函数，因此没有覆盖真正的 BBR 启用 / 恢复流程。

**发现的高优先级风险：**

- `enable_bbr()` 会在进入交互菜单时自动运行；安装、覆盖安装、增量添加协议等路径也会调用它。
- BBR 可用时会尝试将 `net.core.default_qdisc` 设置为 `fq`，并将 `net.ipv4.tcp_congestion_control` 设置为 `bbr`，随后写入持久化配置。
- Debian 系统下，代码没有先备份 `/etc/sysctl.d/99-sb-manager-bbr.conf` 和 `/etc/modules-load.d/sb-manager-bbr.conf` 的原始文件内容；恢复 / 卸载路径会直接删除这些路径。
- 运行时 sysctl 值的备份不能替代对原有持久化文件内容的备份。若同名文件原本由用户管理，存在覆盖和删除用户配置的风险。
- 设置全局默认 qdisc 前没有根据当前 qdisc / CAKE / HTB 使用情况进行保护性决策。它不会直接执行 `tc qdisc replace`，但会更改全局默认 qdisc 参数。

网络性能方面没有 `iperf3`、MTR、丢包 / 抖动 / RTT 基线、上传 / 下载吞吐和长连接压测脚本。因此目前只能确认调优代码和计算测试存在，**不能声称网络已变快或已稳定**。

### 3.6 sing-box 内核运行与服务稳定性

已实现：

- 生成临时 sing-box 配置并执行 `sing-box check`；
- 配置替换前备份原 config / manager state；
- 服务重启失败后恢复旧配置；
- `sb-manager core update` 校验官方发布资产 SHA-256；
- 新内核先检查现有配置，再替换二进制和服务启动路径；
- 新内核启动验证失败时恢复原二进制和服务文件；
- systemd 服务配置包含 `Restart=on-failure`、`RestartSec=3`；
- 服务管理器检测要求 systemd / OpenRC 运行环境真实存在。

测试：`test_core_update.py`、`test_service_manager.py` 通过，覆盖模拟下载校验、配置兼容、systemd / OpenRC 服务路径切换和失败回滚。

**OpenRC 差异：** sing-box 的 OpenRC 服务使用 `command_background="yes"` 和 pidfile，但未配置 `supervisor=supervise-daemon` 或明确 respawn 策略；Cloudflared OpenRC 服务也有相似结构。与 systemd 的 `Restart=on-failure` 相比，崩溃后的自动拉起策略没有得到等价配置或测试。

尚未验证：

- 真实 VPS 上连续运行、异常退出、自动重启次数；
- CPU、RSS、内存增长、FD 数量和高并发资源占用；
- UDP / TCP 实际转发和 DNS 阻塞情况；
- 不同 sing-box 版本的真实升级 / 回滚；
- 长时间运行的内存泄漏或卡死。

### 3.7 Cloudflare / Argo / WARP

源码包含：

- 固定 Argo Tunnel 和 Quick Tunnel；
- Cloudflare Token / Zone ID 安全存储；
- 官方 WARP 后端健康检查；
- WireProxy / WGCF 用户态后端；
- 活动后端选择和 SOCKS 端口冲突检测；
- 域名后缀批量添加、删除和清空；
- WARP 不健康时的 Direct 回退；
- `require-warp` 严格模式；
- Cloudflare trace、Turnstile 和目标站 challenge 诊断。

测试：WARP routing、WireProxy backend、domain suffix batch、domain split updater、Cloudflare diagnostics 相关测试通过。

项目明确保持 TCP-only 域名分流；UDP / QUIC、DNS、裸 IP、ECH 隐藏的内层 SNI 不保证按域名后缀命中。这一边界在代码 / 文档中有说明。

未进行真实 Cloudflare Tunnel 注册、真实 WARP 网络出口、不同地区路由质量或公网故障切换测试。

### 3.8 证书和安全

已有实现与自动化覆盖：

- HTTP-01；
- Cloudflare DNS-01；
- 手动证书；
- 证书 / 私钥匹配和域名检查；
- 暂存安装、失败回滚；
- ACME cron 所有权管理；
- 证书续期后的 sing-box reload hook；
- Cloudflare Token / Zone ID 安全写入；
- 管理器更新 SHA-256 校验和原子替换；
- manager lock；
- 节点文件和客户端凭据文件的权限控制。

HTTP-01、DNS-01、手动证书、ACME bootstrap、回滚、cron、manager lock 等模拟测试通过。真实 CA 续期和真实证书到期切换未在 VPS 上验证。订阅服务证书仍需要单独重启订阅进程。

### 3.9 系统兼容性

| 目标 | 源码 / 测试证据 | 当前判断 |
|---|---|---|
| Debian | `/etc/debian_version` 分支、apt、systemd | 代码路径存在，未在真实 Debian 安装 |
| Ubuntu | 复用 Debian 系统识别 | 代码路径存在，未在真实 Ubuntu 安装 |
| Alpine | `/etc/alpine-release`、apk、OpenRC、Alpine sysctl block | 代码路径存在，未在真实 Alpine 安装 |
| POSIX Shell | `sh -n` | 通过 |
| dash | `dash -n` | 通过 |
| BusyBox ash | `busybox sh -n` | 通过 |
| systemd | 服务文件及服务管理检测 | 模拟测试通过，未做真实服务运行 |
| OpenRC | init 脚本及服务管理检测 | 模拟测试通过；respawn 策略仍需完善 |

语法兼容不等于完整发行版兼容；还需要在 Debian、Ubuntu、Alpine 实例中进行安装、启动、重启、升级、卸载的真实矩阵测试。

## 4. 问题与风险登记

| ID | 优先级 | 问题 | 影响 / 建议 |
|---|---|---|---|
| AUD-001 | P1 | BBR 自动修改全局 sysctl，未备份同名持久化文件原内容 | 可能覆盖 / 删除用户原有 BBR 配置；先增加文件级备份、冲突检测和显式启用策略，并为 BBR 单独加回归测试 |
| AUD-002 | P1 | `sh tests/run-tests.sh` 被 Argo 测试 harness 中的 `rc-update()` 语法错误中断 | 当前 CI / 总测试入口无法全绿；应将 `rc-update` 改为 PATH 中的可执行 stub |
| AUD-003 | P1 | 订阅服务未纳入管理器服务生命周期 | 缺少自动安装、服务状态、重启、卸载及证书续期联动；需要单独设计 systemd / OpenRC 管理和迁移策略 |
| AUD-004 | P2 | OpenRC sing-box / cloudflared 服务没有明确的 supervise-daemon respawn 配置 | 与 systemd 自动重启行为不一致；需增加崩溃恢复策略及测试 |
| AUD-005 | P2 | 订阅 TLS 只检查过期和 IP SAN，未检查受信任证书链；`--listen` 与 `--ip` 未校验地址族 | 可能启动一个客户端不信任或无法按输出地址访问的订阅服务 |
| AUD-006 | P2 | 地址历史 localStorage 读取异常时静默回退为空列表 | 与严格 fail-closed 要求不一致；应明确“历史仅为辅助数据”或按要求阻止预览，并增加浏览器测试 |
| AUD-007 | P2 | 没有真实网络基线和性能对比测试 | 无法给出优化前后延迟、丢包、抖动、吞吐量和资源占用结论 |
| AUD-008 | P2 | 没有真实客户端导入 / 连接矩阵 | URI / JSON / YAML 通过序列化测试不等于目标客户端核心真实兼容 |
| AUD-009 | P3 | README 的历史 1.5.4 段落仍写“当前 v1.5.6”；NaiveProxy 文档标题仍为 1.5.6 | 文档版本信息落后于 1.5.7，应在文档整理阶段统一 |

## 5. 第一阶段结论

### 已由当前自动化测试支持的部分

- Shell / dash / BusyBox ash 语法；
- 网页 JS 语法和 DOM ID 静态检查；
- Schema 11 和网页安装完整性检查；
- 端口冲突与协议保留 / 替换策略；
- HTTP-01、DNS-01、手动证书及回滚；
- NaiveProxy / Snell v6 配置生成；
- IPv4 / IPv6 节点模式；
- manager lock、Cron 和 systemd / OpenRC 检测；
- WARP 路由、域名后缀、WireProxy 和诊断逻辑；
- TCP Tune 计算 / 备份 / 恢复；
- 管理器更新与 sing-box 核心更新模拟；
- 三种订阅格式及本地 HTTPS 请求、Token、no-store、状态刷新。

### 不能标记为完成的部分

- 真实 VPS 安装、重启、卸载；
- 真实客户端导入和连通；
- 真实 Cloudflare Argo / WARP；
- 网络性能优化前后对比；
- sing-box 长时间 CPU / 内存 / FD / 稳定性；
- Debian / Ubuntu / Alpine 的真实系统矩阵；
- 订阅服务自动恢复及证书续期自动加载。

**本阶段没有修改任何运行逻辑，没有升级版本，没有连接或修改用户 VPS。** 仅新增本审计文档和测试报告。后续应先处理 P1，再进入阶段二网络和内核运行优化。
