# Jiedian Manager 1.5.35 — NaiveProxy IP server 修复测试报告

## 修改范围

- 基于用户上传的 `jiedian(2).zip`，原始版本 1.5.34。
- 发布版本升级为 1.5.35。
- 未重写项目，不移除原有协议、订阅、WARP、Argo 或部署脚本。

## 关键行为

### sing-box JSON

所有 Naive outbound 的连接目标 `server` 必须为数值型 VPS 源站 IPv4 / IPv6：

- `naive-client.json`
- `naive-client-uot.json`
- `naive-client-ipv6.json`（双栈时存在）
- `naive-client-ipv6-uot.json`（双栈时存在）
- HTTPS `naive.json`
- 总订阅 `sing-box.json`

TLS 身份保持独立：

```json
{
  "server": "VPS_ORIGIN_IP",
  "tls": {
    "enabled": true,
    "server_name": "TLS_CERTIFICATE_DOMAIN"
  }
}
```

Naive JSON 订阅导出边界再次检查 `server`：
- 接受 IPv4 / IPv6 字面地址；
- 拒绝域名和 Cloudflare CDN hostname；
- 拒绝带 zone ID 的 IPv6；
- 没有任何合法 IP 节点时不输出 Naive JSON，不回退到域名。

### 标准 naive+https URI

标准 URI 继续使用 TLS 域名作为 URI Host，因为该格式没有独立 SNI 字段。Cloudflare 橙云域名应导入 `naive.json` 或 sing-box JSON，确保 IP 作为 `server`、域名作为 `tls.server_name`。

## 实际运行的测试

通过：
- `tests/test_naive.py`
- `tests/test_ip_subscription.py`
- `tests/test_share_uri_fallback.py`
- `tests/test_subscription_update.py`
- `tests/test_project.py`

静态 / 语法检查通过：
- `sh -n sb-manager-debian-alpine.sh`
- `sh -n scripts/update-domain-split-hotfix.sh`
- `dash -n sb-manager-debian-alpine.sh`
- Python 编译检查：`scripts/sb-subscription.py`
- HTML 内联 JavaScript `node --check`
- `release.json` / 网页 EXPECTED_VERSION / EXPECTED_SHA256 / 更新脚本哈希固定值一致
- `SUBSCRIPTION_SHA256` 与 `scripts/sb-subscription.py` 实际哈希一致
- `SHA256SUMS.txt` 关键文件哈希一致

未完成 / 未验证：
- `tests/test_web_installer_integrity.py` 本轮尝试运行时超过当前执行时限，未能得到最终退出码；
- 其他全量测试未在本次运行；
- 未在真实 VPS 上安装并实际连接 Naive 服务；
- 未使用真实客户端进行 IP + SNI 导入验收。

## 部署后检查

在 VPS 上更新并刷新节点后，检查：

```sh
jq '.outbounds[] | select(.type=="naive") | {server,server_port,tls}' /etc/sing-box/naive-client.json
jq '.outbounds[] | select(.type=="naive") | {server,server_port,tls}' /etc/sing-box/naive-client-uot.json
```

预期：
- `server` 是真实公网源站 IP；
- `tls.server_name` 是证书域名；
- 不出现 `tls.insecure`；
- IP 必须是客户端可路由访问的源站地址，NAT VPS 应填写服务商给出的公网映射 IP / 端口。
