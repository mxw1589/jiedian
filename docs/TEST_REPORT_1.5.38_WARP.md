# Jiedian Manager 1.5.38 — WARP / Google-Gemini-YouTube Regression Report

## 本地测试结果

- 完整入口 `sh tests/run-tests.sh`：38 个 Python 测试脚本及 2 个 Shell 测试/语法入口执行完成。
- 日志共记录 92 条 `PASS` 检查；没有项目测试 `FAIL`、`AssertionError` 或 `PermissionError`。
- 测试期间 Python 启动时反复出现外部 Spreadsheet Runtime warmup 的 `artifact_tool.rpc.client.RemoteError` 诊断；这是运行环境的启动补丁告警，测试进程继续执行，项目测试均打印 PASS。
- 项目全部 `.sh` 文件通过 `sh -n` 和 `dash -n`；当前环境也提供 BusyBox，全部 `.sh` 通过 `busybox ash -n`。
- `release.json` 和 1.5.38 安装预设 JSON 均通过 `jq` 解析。

## 本地测试覆盖范围

- POSIX `sh`、`dash`、BusyBox `ash` 语法检查。
- WireProxy Endpoint family selection：双栈优先 IPv4、IPv4 不可用回退 IPv6、无可用路由时 fail-closed。
- 派生 WireGuard profile：只改写 WireProxy 副本中的唯一 Peer Endpoint，保留原 WGCF profile、AllowedIPs 和接口地址；私钥文件权限 0600。
- WireProxy 配置预检、systemd StartLimit、`warp repair` CLI 接线，以及修复失败时的 Direct 回退逻辑。
- README 一键域名分流命令通过 `sh -n` 语法检查；并检查命令不会启用全局 WARP 出站。
- 网页安装器版本、功能标记、SHA-256 与 1.5.38 安装器 / 更新脚本哈希一致。
- 原有 Naive IP-only、订阅、协议、安装器和项目回归测试。

## 不能由本地测试替代的项目

- 用户 VPS 的实际 IPv4/IPv6 UDP 出站与 Cloudflare WireGuard 握手。
- `127.0.0.1:40000` SOCKS5 实际 `warp=on/plus` trace。
- 用户 sing-box 进程加载后，Gemini / Google / YouTube 客户端真实请求是否命中 TCP 域名规则。

这些项目必须在目标 VPS 上运行 `sb-manager warp repair` 和 `sb-manager warp diagnose` 验收；未通过健康检查时脚本不应启用分流。
