# Jiedian Manager 1.5.41 — Safe in-place installer by default

## 修复背景

1.5.40 的一键安装脚本使用 `protocol_policy=replace`。用户在已有 VPS 上重复运行安装器时，未选中的协议会被移除；共享 TLS / Argo 参数也可能被预设更新。虽然项目已有 `update-manager-preserve.sh`，但安装器没有把它作为默认路径，容易误用覆盖安装。

## 1.5.41 修改

- 检测到 `/etc/sing-box/manager.json`、`config.json` 或 `/usr/local/sbin/sb-manager` 时，默认执行 ZIP 本地安全原地升级。
- 已有安装默认只更新管理器与订阅辅助程序，不运行 `install-web-config`，不重写 manager.json / config.json、协议集合、端口、UUID、密码、PSK、Reality 密钥、证书、Cloudflare / Argo 凭据。
- 默认不重启 WARP；可显式传入 `--repair-warp` 请求检查和修复现有完整 WireProxy/WGCF。
- 若发现部分旧安装标志但缺少 manager.json，停止并提示，不把它误判为首次安装。
- `--replace` 成为显式破坏性操作，只在用户明确要求重建协议集合时使用。
- 首次安装仍使用 schema 12 预设；preserve 配置在没有旧状态时正常创建所选协议。
- 更新网页配置器的版本与 SHA-256 pin；保留 1.5.40 的 ACME P-384、WARP AF_NETLINK、NaiveProxy 清理及其他协议功能。

## 关键安全边界

`--replace` 仍然允许协议替换，且可能修改已选协议的共享参数。安全默认不等于自动合并任意不完整的旧状态；状态文件缺失时安装器会停止。升级器不直接修改 sing-box 配置和证书。
