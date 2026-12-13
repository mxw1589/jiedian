# Jiedian Manager 1.5.42 QA 测试报告

## 1. 发布信息

- 发布版本：1.5.42
- 管理器 SHA-256：`5a5bcf232e69bea90d16209995e5161aa38761058ef74bbf465bae4dbcb978f0`
- 订阅 helper SHA-256：`077deb9a740f981aafbb16b099ef18fa6ea352f5e1413facb1bbdc38fa557524`
- 核心变更：ZIP 原地更新器与 `sb-manager` 共用任务锁；安全回收失效锁记录，禁止删除活动任务锁。

## 2. 覆盖升级与锁记录验证

- `install_jiedian_1.5.42.sh --check` 通过；校验版本、管理器 SHA-256、功能标记、两套 schema 12 预设、更新器锁保护及 Shell 语法；检查模式未修改系统。
- 已有 VPS 默认只更新管理器和已安装的订阅 helper，不运行 `install-web-config`，不重建 `manager.json` / `config.json`、协议集合、端口、凭据或证书。
- 更新器取得与 `sb-manager` 相同的 `/run/lock/sb-manager.lock`，避免和正在运行的管理任务并发替换文件。
- 已验证死 PID、PID 复用、旧版 PID-only 锁会被识别为失效记录并安全回收。
- 已验证真实运行中的管理器进程、匹配的进程启动时间、空 PID 和无效 PID 不会被删除；活动任务不会被 kill。
- 已验证更新锁正常释放；更新器 `--check` 只读，不改动锁目录。
- 安装日志、退出码、进度、结果、端口历史、Shell 历史及节点配置不会被清除。

## 3. 完整性与静态检查

- 管理器、release.json、网页固定 SHA-256、安装脚本 SHA-256 相互一致。
- 订阅 helper 的 SHA-256 与管理器内固定值一致。
- `sb-manager version` 输出 `Jiedian Manager 1.5.42`。
- 16 个 `.sh` 文件通过 POSIX `sh -n` 与 `dash -n`；管理器另通过 BusyBox ash 语法检查。
- 网页 JavaScript 语法、HTML DOM 引用检查通过。
- 全部 JSON 文件解析通过；`scripts/` 与 `tests/` 下 Python 文件编译检查通过。
- `tests/test-node-export.sh` 通过。

## 4. 回归测试结果

- `tests/test_*.py`：43 / 43 项逐项独立执行通过。
- 覆盖安装器、更新回滚、管理器锁、协议策略、端口分配、订阅导出、NaiveProxy、TUIC、Snell v6、Argo、ACME / HTTP-01、Cloudflare、WARP / WireProxy、TCP Tune、节点检查及双跳部署。
- 新增 `tests/test_update_lock.py`，在 `sh`、`dash`、BusyBox ash 下验证活动锁保护与失效锁回收。
- `tests/run-tests.sh` 的顺序总控运行在执行环境 600 秒限制内未能完成，因此不把该总控进程标记为通过；其中 43 个 Python 测试已拆分并逐项通过。

## 5. 未在本地环境验证的项目

- 未连接用户的真实 VPS，因此没有实际执行远程覆盖升级。
- 未进行真实 WGCF / WireGuard UDP 握手、Cloudflare WARP 出口和第三方客户端的公网端到端测试。
- 安装脚本通过只代表本地代码、配置、完整性和模拟回归测试通过；部署后仍应执行 `sb-manager nodes check`、`sb-manager warp status`，并从实际客户端验证连接。

## 6. QA 结论

本地代码和回归检查通过，可作为 1.5.42 ZIP 交付。覆盖升级默认保留已有节点配置；仅在确认 PID 已退出或被复用时回收旧任务锁。若旧任务仍在运行或锁状态不明确，更新器会停止，不会强制删除锁或终止进程。
