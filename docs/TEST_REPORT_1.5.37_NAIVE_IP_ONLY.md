# Jiedian Manager 1.5.37 — Naive IP-only 验收报告

## 1. 最终规则

所有 Naive 节点统一使用 IP + SNI JSON：

- `outbounds[].server` 必须是 manager state 当前 `node_ip_mode` 明确配置的 VPS 源站公网 IPv4 / IPv6。
- `tls.server_name` 单独保留证书域名。
- 不允许域名、Cloudflare 边缘 IP、IPv6 zone ID 或不属于当前源站配置的地址进入 `server`。
- 不再输出标准 `naive+https://`。该 URI 的 Host 同时承担连接目标和 TLS 身份，无法满足 IP / SNI 分离要求。
- 旧 `/naive.txt` 路径在订阅辅助程序升级后返回 HTTP 410，提示迁移到 `/naive.json`。
- `sb-manager nodes naive-copy` 输出 IP + SNI JSON；辅助程序缺失或哈希不匹配时，内置回退导出器仍执行相同规则。

## 2. 覆盖的输出路径

- 本地 `naive-client.json` / `naive-client-uot.json`。
- 双栈附加 `naive-client-ipv6.json` / `naive-client-ipv6-uot.json`。
- HTTPS `naive.json`。
- 总 `sing-box.json`。
- `sb-manager nodes` 节点列表和单节点 JSON。
- `sb-manager nodes naive-copy`（正常 helper 与内置 fallback 两条路径）。
- 旧 `naive.txt` HTTPS 端点的 410 退役响应。

## 3. 自动化测试结果

执行项目完整测试入口：`sh tests/run-tests.sh`。

- 37 个 Python 回归测试：通过。
- 1 个 Shell 节点导出集成测试：通过。
- 测试日志共记录 91 条 `PASS` 检查结果，没有 `FAIL` / `AssertionError` / 项目测试异常退出。
- POSIX `sh`、BusyBox `ash`、`dash` 语法检查：通过。
- 网页内联 JavaScript 语法检查：通过。
- 新增 / 更新的 Naive 回归测试覆盖：
  - IPv4 / IPv6 / 双栈 `server` 地址族；
  - TLS SNI 与 `server` 独立；
  - 拒绝域名源站字段、CDN IP、无源站 IP、IPv6 zone ID；
  - 正常订阅导出和旧 `naive.txt` 410；
  - 订阅辅助程序缺失 / 过期时的 JSON fallback；
  - 版本、网页 SHA-256、安装器和更新脚本的发布链一致性。

测试运行环境每次 Python 启动会输出一段外部 Spreadsheet Runtime warmup 非致命诊断；该诊断未中止测试，完整项目测试继续执行并通过最后一项。

## 4. 发布完整性

- 管理器版本、`release.json`、网页 `EXPECTED_VERSION` 一致：1.5.37。
- 网页 `EXPECTED_SHA256`、`release.json`、1.5.37 安装预设、域名分流更新脚本固定为同一个管理器 SHA-256。
- 管理器内 `SUBSCRIPTION_SHA256` 与 `scripts/sb-subscription.py` 实际 SHA-256 一致。
- `SHA256SUMS.txt` 对列出的发布文件逐项校验。
- ZIP 压缩包完整性及关键发布文件、脚本执行权限已检查。

## 5. 部署后仍需真实环境验证

本地测试不能代替真实 VPS / 客户端测试。升级后请执行：

```sh
sb-manager subscription update
sb-manager nodes
sb-manager nodes naive-copy
```

随后删除客户端旧版 `naive+https://` 域名节点，重新导入 `naive.json` 或 `naive-client*.json`。还需从实际客户端网络验证公网源站 IP、TCP 端口、NAT 映射、TLS SNI 证书校验和 Karing / sing-box 导入。
