# Jiedian Manager 1.5.41 — QA Report

## 1. 发布信息

- 发布版本：1.5.41。
- 主要变更：已有 VPS 默认安全原地升级；协议替换必须显式传入 `--replace`。
- 管理器 SHA-256：`8aac1cb6475a010c41916bbef00daf273c40671a66a7d65d2ed50098dd9a2732`。

## 2. 安装器行为验证

- `sh install_jiedian_1.5.41.sh --check` 通过；没有修改系统。
- 校验 release.json、管理器 SHA-256、版本标记、WARP / ACME / Naive 功能标记、preserve / replace 两套 schema 12 JSON 预设及原地更新器。
- 已有安装标志（manager.json、config.json 或 sb-manager）会进入 manager-only 原地升级；不会调用 `install-web-config`。
- 检测到旧安装标志但缺少 manager.json 时拒绝继续，避免将部分安装误判为首次安装。
- `--replace` 明确选择 replace 预设；只有该模式会继续执行协议重建流程。
- `--repair-warp` 是单独可选动作；默认原地升级不重启 WARP。
- preserve updater 的现有回归测试确认不会重建 manager.json / config.json、端口、UUID、密码和证书。

## 3. 静态与格式检查

- POSIX `sh -n`：通过。
- BusyBox `ash -n`：通过。
- `dash -n`：通过。
- Web UI JavaScript `node --check`：通过。
- Python 文件编译：通过。
- JSON 文件解析：通过。
- release.json、管理器 SHA-256、订阅 helper SHA-256 与网页 / 安装器 pin：一致。
- SHA256SUMS 清单逐文件校验：通过。
- ZIP `unzip -t`：通过。

## 4. 回归测试

- `tests/test_*.py` 共 42 项，逐项独立执行：42 / 42 通过。
- `tests/test-node-export.sh`：通过。
- 测试覆盖 ACME HTTP-01 / DNS-01 与证书回滚、ECDSA P-384、Naive IP + SNI、TUIC、Snell v6、WARP WireProxy / AF_NETLINK / Endpoint 地址族、域名分流、协议 preserve / replace、订阅、Argo、节点导出、升级回滚等模块。
- 全部 Python 测试文件均通过独立执行；`tests/run-tests.sh` 的单次顺序总控运行在执行环境 600 秒限制内未能完成，因此不把该总控进程标记为通过。未完成部分已将各测试文件拆分执行并逐项确认通过。

## 5. 本轮交付前复核

- 主管理器 POSIX `sh -n`、BusyBox `ash -n`、`dash -n`：通过。
- 全部 Shell 脚本语法检查：通过。
- 全部 Python 文件编译检查：通过。
- 全部 JSON 配置解析：通过。
- 网页 JavaScript `node --check`：通过。
- `sh install_jiedian_1.5.41.sh --check`：通过；检查未修改系统。
- `sha256sum -c SHA256SUMS.txt`：清单内文件全部通过。
- ZIP 完整性及压缩包与源目录逐文件内容比对：通过。


## 6. 未覆盖的真实环境测试

本地自动化测试不能替代真实 VPS 验证。以下仍需在目标 VPS 执行：

- 已有 VPS 的 manager-only 原地升级和升级后节点连接测试。
- `--repair-warp` 的真实 systemd / WireGuard 握手 / Cloudflare Trace 测试。
- 公网 DNS A / AAAA、TCP 80 和 Let's Encrypt HTTP-01 真实签发测试。
- 外部客户端对 NaiveProxy、TUIC UDP/QUIC、WS / Argo 的实际连接测试。

## 7. 安全结论

默认升级路径不会执行协议替换。若目标 VPS 已有 `/etc/sing-box/manager.json`，使用默认安装命令只更新管理器和订阅 helper；不会清除旧协议、端口、凭据或证书。`--replace` 仍是显式破坏性操作，使用前必须备份 `/etc/sing-box`。
