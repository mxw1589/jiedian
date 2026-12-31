# Jiedian Manager 1.5.51 — 测试报告

## 已执行并通过

- `sh -n sb-manager-debian-alpine.sh`：通过。
- BusyBox `ash -n sb-manager-debian-alpine.sh`：通过。
- `dash -n sb-manager-debian-alpine.sh`：通过。
- 网页内联 JavaScript `node --check`：通过。
- `python3 tests/test_tsubasa_integration.py`：通过。验证 314.03 版本基线及不降级比较、官方资产 SHA 固定值、设备凭据生成 / 撤销、RFC1918 网段校验、64 设备上限、systemd 单元静态校验、OpenRC 脚本语法、官方 `-link` 调用和第三方许可证保留逻辑。
- `python3 tests/test_web_installer_integrity.py`：通过。验证 Tsubasa 表单、schema 13、许可确认、主机 / 网段校验、命令生成和 SHA 绑定。
- `sh install_jiedian_1.5.51.sh --check`：通过。核对管理器版本、SHA-256、功能标记、Shell 语法、网页安装器及 preserve / replace 两套安装配置；未修改系统。
- `sha256sum -c SHA256SUMS.txt`：打包前检查通过。

## 完整测试套件状态

`sh tests/run-tests.sh` 已启动，但在当前执行环境的 15 分钟运行时限内未能完成；进程在 NaiveProxy 相关测试之后被环境终止。因此不能将完整测试套件报告为全绿，也不能据此宣称全部 107 项测试通过。已通过的单项测试见上文。建议在 Debian / Ubuntu 和 Alpine 的真实目标 VPS 上继续完成全套测试。

## Tsubasa 集成范围

- 服务端：官方 `tsubasa-tun` 314.03，Linux amd64 / arm64，下载后执行固定 SHA-256 校验。
- 服务生命周期：systemd / OpenRC；启动、停止、重启、状态、日志、官方签名更新和独立卸载。
- 设备管理：每设备独立 256-bit 随机密码和固定 IPv4，最多 64 台；服务端通过 HUP 重新载入，失败时回滚 peer 文件。
- 分享链接：由官方 `tsubasa-tun -config ... -link ...` 生成，不自行拼接生产链接。
- 安全预检：`/dev/net/tun`、NET_ADMIN / NET_RAW 能力、TCP + UDP 端口、sing-box 端口冲突和 RFC1918 隧道网段。
- 官方 `LICENSE`、`NOTICE` 和发行包中可用的第三方许可 / 文档保留到 `/usr/share/doc/tsubasa/`。
- 许可：PolyForm Noncommercial 1.0.0；商业用途需另行取得授权。

## 未能在当前环境执行的项目

当前构建容器没有 `/dev/net/tun`，其 capability bounding set 也不包含 `CAP_NET_ADMIN` / `CAP_NET_RAW`。因此**没有在本容器内启动真实 Tsubasa VPN 守护进程，也没有执行真实外网客户端握手 / 转发测试**。安装器会在真实 VPS 上检测这些条件，不满足时拒绝安装。systemd / OpenRC 单元只完成静态 / 语法验证；真实 VPS 首次部署仍需按安装说明做一次运行时 smoke test。

1.5.51 管理器只配置 IPv4 隧道地址；IPv6 双栈 peer 分配尚未集成。若要让 Yamabiko 走全局 IPv4 隧道，客户端需设置 `[route] domestic = "none"`；分享链接不会替客户端更改路由策略。

## 上游参考

- Tsubasa 314.03 release：<https://github.com/AFK-in-RL/tsubasa/releases/tag/v314.03>
- Yamabiko：<https://github.com/AFK-in-RL/yamabiko>
- 上游许可证和安全模型见 `THIRD_PARTY_NOTICES.md` 与 `docs/TSUBASA_INTEGRATION_CN.md`。


## Hotfix 1 回归测试（2026-12-31）

- 修复 schema 13 中 Tsubasa 相关字段的 jq 校验作用域。
- 新增回归测试：网页生成的普通协议配置，以及勾选 Tsubasa 的配置，均须通过与 VPS 安装阶段相同的 jq 校验。
- `tests/test_web_installer_integrity.py`、`tests/test_install_preset.py`、`tests/test_domain_split_updater.py`、`tests/test_tsubasa_integration.py`、`tests/test_project.py`：通过。
- `sh -n`、`dash -n` 和 `sh install_jiedian_1.5.51.sh --check`：通过。
- 未在真实 VPS 上执行安装或外网 VPN 握手；仍需在目标 VPS 上完成运行时验证。


## Hotfix 2 回归测试（2026-12-31）

- 修复 Tsubasa 首次安装时 `peers.toml` 尚未创建、却被预检要求必须存在的问题。
- 新增回归测试：缺失文件会创建为普通文件并设置 `0600`；已有设备列表内容保持不变；符号链接会被拒绝且不会跟随写入。
- 测试结果见随包提供的 `tests/test_tsubasa_integration.py` 和 `tests/run-tests.sh`。
- 未在真实 VPS 上执行外网 VPN 握手；仍需在目标 VPS 上完成运行时验证。

- Hotfix 2：`sh -n`、`dash -n`、`tests/test_tsubasa_integration.py`、`tests/test_web_installer_integrity.py`、`tests/test_install_preset.py`、`tests/test_domain_split_updater.py`、`tests/test_project.py` 和 `sh install_jiedian_1.5.51.sh --check` 均通过。
- Hotfix 2 完整测试套件再次运行时，前面的 Shell、部署脚本、ACME、NaiveProxy 相关测试通过；运行停在 `tests/test_share_uri_fallback.py`，当前容器执行达到时限后终止。故完整测试套件仍未全部通过/完成，不作全绿声明。


## Hotfix 3 新增功能验证（2026-12-31）

- 新增客户端 profile 生成测试：TOML 语法、设备密码、固定隧道 IPv4、UDP / faketcp-auto、`domestic = "none"`、DNS、FEC、paths 和 obfs 参数。
- 新增 VPS 诊断命令静态检查；真实 VPS 出站和客户端隧道连通性仍须在目标机器验证。
- 客户端配置文件含设备密钥，生成后写入 root-only 目录与文件（0700 / 0600）。

## Hotfix 3 验证结果（2026-12-31）

### 已执行并通过

- `sh -n sb-manager-debian-alpine.sh`：通过。
- `busybox ash -n sb-manager-debian-alpine.sh`：通过。
- `dash -n sb-manager-debian-alpine.sh`：通过。
- `sh -n install_jiedian_1.5.51.sh` 与 `sh -n scripts/update-domain-split-hotfix.sh`：通过。
- `node --check`：网页内联 JavaScript 语法通过。
- `python3 tests/test_tsubasa_integration.py`：通过。新增验证两种 Yamabiko profile 的 TOML 解析、peer 固定地址、全隧道路由、DNS、FEC、4 paths、reorder、TLS-prefix obfuscation，以及未知设备 / 非法设备名拒绝。
- `python3 tests/test_web_installer_integrity.py`：通过。
- `python3 tests/test_install_preset.py`：通过。
- `python3 tests/test_install_preserve_default.py`：通过。
- `python3 tests/test_domain_split_updater.py`：通过。
- `python3 tests/test_network_tools_embedded.py`：通过。
- `python3 tests/test_acme_ec384_policy.py`：通过。
- `python3 tests/test_project.py`：通过。
- `sh install_jiedian_1.5.51.sh --check`：通过；只做静态完整性检查，未修改系统。
- 管理器 SHA-256、网页 SHA-256、release.json、安装器 SHA-256 与 hotfix3 缓存 URL 已同步。

### 仍未完成的真实环境验证

- 当前构建环境没有可用的 `/dev/net/tun` 和所需网络 capability，未能在这里启动真实 Tsubasa 服务端。
- 未执行用户 VPS 到 Google / YouTube 的真实出站探测，也未执行用户终端上的 Yamabiko 握手、DNS 和浏览器访问测试。
- 完整项目 `tests/run-tests.sh` 本轮未执行完毕，因此不能宣称全项目测试全部通过。

Hotfix 3 已完成静态与针对性自动化测试；是否解决用户当前 VPS / 客户端上的 Google、YouTube 访问问题，必须再运行 `sb-manager tsubasa diagnose` 并检查 Yamabiko 客户端日志确认。
