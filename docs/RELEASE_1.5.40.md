# Jiedian Manager 1.5.40 — ACME ECDSA P-384 compatibility

## 问题

acme.sh 3.1.8（2026-12-10 发布）开始拒绝新签发的 `ec-256`（ECDSA P-256）证书，除非显式添加 `--force`。v1.5.39 在 HTTP-01、Cloudflare DNS-01 和订阅 IP 证书路径中固定传入 `--keylength ec-256`，因此在 acme.sh 3.1.8 上会在验证开始前退出，导致安装在证书阶段失败。

## 修复

- 所有新签发证书统一使用 `--keylength ec-384`（ECDSA P-384）。
- 覆盖 HTTP-01、Cloudflare DNS-01、订阅 IP 证书三条签发路径。
- 不添加 `--force`，不绕过 acme.sh 的弃用/拒绝策略。
- 保留现有 ECC 证书目录结构、证书安装校验、证书/私钥匹配检查和失败回滚。
- 新增 `ACME_EC384_KEY_POLICY=1` 功能标记和回归测试，防止后续版本重新引入 P-256 参数。

## 升级与重试

- 新安装：使用本版本 ZIP 内的 `install_jiedian_1.5.40.sh`。
- 已有安装：使用 `sh scripts/update-manager-preserve.sh --check`，通过后再按需执行原地更新；该流程不会重建协议端口、UUID、密码或现有证书。
- 若 v1.5.39 安装已在证书阶段失败，可使用 v1.5.40 的完整 ZIP 重新运行同一安装预设。不要删除 `/root/.acme.sh` 下的现有证书目录。

## 测试

新增 `tests/test_acme_ec384_policy.py`，验证三条 ACME 签发路径全部使用 P-384，且源码不再包含 `--keylength ec-256`。另运行 HTTP-01、DNS-01 回滚、ACME bootstrap、证书安装回滚和完整项目回归测试。
