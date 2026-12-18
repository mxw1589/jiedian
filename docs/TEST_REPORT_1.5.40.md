# Jiedian Manager 1.5.40 — QA Report

## 1. 根因与修复

- 用户安装日志显示 acme.sh 因 `--keylength ec-256` 提示“no longer recommended”而以退出码 1 结束。
- acme.sh 官方 3.1.8 发布说明明确：新签发的 `ec-256` 密钥默认拒绝，除非添加 `--force`；默认密钥长度改为 `ec-384`。
- 管理器所有三条签发路径（HTTP-01、Cloudflare DNS-01、订阅 IP 证书）统一使用 `--keylength ec-384`，不添加 `--force`。

## 2. 版本与完整性

- 发布版本：1.5.40。
- `release.json`、管理器脚本、网页安装器、预设安装器和远程热修复脚本的版本 / SHA-256 固定值一致。
- `scripts/update-manager-preserve.sh --check` 在包内通过；该模式不修改系统。
- `install_jiedian_1.5.40.sh --check` 在包内通过；该模式不修改系统。
- `SHA256SUMS.txt` 覆盖包内除自身以外的全部文件。

## 3. 回归测试

- 41 个 `tests/test_*.py` 脚本全部单独执行通过。
- HTTP-01 测试额外断言实际传给 acme.sh 的参数为 `--keylength ec-384`，同时保留双栈监听、现有证书复用、证书/私钥匹配检查和失败回滚测试。
- 新增 `test_acme_ec384_policy.py`，覆盖 HTTP-01、Cloudflare DNS-01 和订阅 IP 证书三条路径，并拒绝源码重新引入 `ec-256`。
- `tests/test-node-export.sh` 通过。
- 全部 Shell 脚本语法、Python 编译、JSON 解析和网页 JavaScript 语法检查通过。

## 4. 未覆盖的真实环境测试

- 本地测试不能替代目标 VPS 对域名 A / AAAA 解析、公网 TCP 80 入站、云安全组和 Let's Encrypt 实际验证的测试。
- 本次没有在用户 VPS 上执行安装，也没有修改其证书、协议或服务。
- 如果 v1.5.40 使用 `ec-384` 后仍然签发失败，应查看安装器输出的 `/tmp/sb-manager-http01.*` 日志；届时再判断 DNS、TCP 80、防火墙、AAAA/IPv6 或 CA 限流问题。

## 5. 发布状态

- ZIP 已在本地构建并完成校验。
- 尚未推送 GitHub，也未发布 GitHub Release。
