# Jiedian Manager 1.5.35 — NaiveProxy IP server 强制校验

- 基础版本：1.5.34
- 目标：Naive sing-box 客户端配置与私有订阅中的 `server` 必须使用数值型 VPS 源站 IP。

## 修改内容

1. `scripts/sb-subscription.py` 的 `naive_json()` 在序列化前再次过滤 Naive outbound：
   - 接受字面 IPv4 / IPv6；
   - 拒绝域名，包括 TLS 域名和 Cloudflare 橙云域名；
   - 拒绝带 IPv6 zone ID 的地址；
   - 不存在有效 IP 节点时返回无内容，不降级到域名。
2. `tls.server_name` 不做替换，继续使用 TLS 证书域名，确保 SNI / 证书主机名验证正确。
3. 保留 `naive-client.json`、`naive-client-uot.json`、IPv6 专用 JSON 以及 `naive.json` / `sing-box.json` 的 IP + SNI 行为。
4. 标准 `naive+https://` URI 仍以 TLS 域名作为 URI Host，因为该标准 URI 没有独立 SNI 字段；Cloudflare 橙云域名请导入 `naive.json` 或 sing-box JSON。

## 回归测试

新增订阅导出回归断言：
- IPv4 / IPv6 Naive 节点 `server` 保持数值 IP；
- `tls.server_name` 保持证书域名；
- 混入域名节点时，域名节点会被剔除；
- 仅有域名节点时，不生成 Naive JSON；
- 带 zone ID 的 IPv6 地址不会被接受。

真实 VPS 连通性仍需在部署后通过客户端导入和外网 TCP 端口测试验证。
