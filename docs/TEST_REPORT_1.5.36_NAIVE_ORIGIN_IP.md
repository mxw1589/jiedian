# Jiedian Manager 1.5.36 — 项目回归测试报告

## 1. Naive `server` 规则

本版把 Naive sing-box JSON 的 `server` 限定为管理器状态文件中当前 IP 模式明确配置的 VPS 源站公网 IP：

- IPv4 模式：仅允许 `origin_addr`。
- IPv6 模式：仅允许 `origin_ipv6`。
- 双栈模式：允许 `origin_addr` 和 `origin_ipv6`，分别生成可用地址族节点。
- 拒绝域名、IPv6 zone ID、非当前源站配置的数字 IP（包括混入的 CDN / edge IP）。
- 无合法源站 IP 时，不输出 Naive JSON；不回退到域名或 DNS 解析结果。
- `tls.server_name` 保留证书域名，TLS 验证保持开启，不生成 `insecure`。

该规则覆盖：
- 本地 `naive-client.json` / `naive-client-uot.json`；
- 双栈额外的 `naive-client-ipv6.json` / `naive-client-ipv6-uot.json`；
- HTTPS `naive.json`；
- 总 `sing-box.json`；
- CLI `sb-subscription export --format naive.json`；
- 订阅 HTTP 服务及其 readiness check。

标准 `naive+https://` URI 仍使用 TLS 域名作为 URI Host。该 URI 格式没有可依赖的独立 SNI 字段，强行将 URI Host 换成 IP 会造成证书主机名验证失败。Cloudflare 橙云域名请导入 Naive JSON / sing-box JSON。

## 2. 自动测试结果

执行项目原有完整入口：`sh tests/run-tests.sh`。

- 37 个 Python 回归测试：全部通过。
- 1 个 Shell 节点导出集成测试：通过。
- POSIX `sh` 语法检查：通过。
- `dash` 语法检查：通过。
- HTML 内联 JavaScript `node --check`：通过。
- 项目测试覆盖：安装器、版本 / SHA、协议配置、端口冲突、证书和 ACME 回滚、Naive、TUIC、Snell v6、Argo、WS TLS、IPv4 / IPv6 / 双栈节点、HTTPS 订阅、WARP 分流 / 全局出站、更新回滚、APT 兼容、WireProxy 等。
- 新增 Naive 订阅边界断言：域名、非源站 CDN IP、无源站 IP 的错误状态均不能进入 `server`；IPv4 / IPv6 / 双栈只输出当前模式允许的源站 IP。

测试执行环境在每次 Python 启动时会输出一段外部 Spreadsheet Runtime warmup 的非致命异常日志；项目测试继续执行，完整测试脚本到最后一项 Cloudflare/WARP 诊断测试并输出 PASS，没有因该 warmup 提示中止。

## 3. 发布链完整性

- `release.json` 版本与管理器版本一致：1.5.36。
- 网页 `EXPECTED_VERSION` 与管理器版本一致。
- 网页 `EXPECTED_SHA256`、`release.json`、新安装预设、域名分流更新脚本均固定为同一个管理器 SHA-256。
- 管理器内 `SUBSCRIPTION_SHA256` 与 `scripts/sb-subscription.py` 实际 SHA-256 一致。
- `SHA256SUMS.txt` 对列出的发布文件逐项校验。

## 4. 未在本环境验证

以下需要真实 VPS / 外部网络或实际客户端，不能由本地模拟测试代替：
- 真实公网 IPv4 / IPv6 到 VPS Naive TCP 端口的可达性；
- 云安全组、防火墙和 NAT 映射是否已放行；
- 真实 Karing / sing-box 客户端导入及 TLS 握手；
- Debian、Ubuntu、Alpine 三种真实发行版上的在线安装 / 升级操作。

NAT VPS 请将 `origin_addr` / `origin_ipv6` 配置为服务商分配的公网映射 IP，而非 10.x / 172.16–31.x / 192.168.x 私网地址；若映射端口不同，客户端还需使用公网映射端口。
