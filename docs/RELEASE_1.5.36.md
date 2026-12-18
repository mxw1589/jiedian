# Jiedian Manager 1.5.36 — Naive server 强制使用 VPS 本机源站 IP

## 目标
所有 sing-box Naive 客户端 JSON 中的 `outbounds[].server` 必须来自管理器明确保存的 VPS 公网源站 IP；绝不允许填入域名。

## 修改
- 管理器本地 `naive-client.json`、`naive-client-uot.json` 继续只使用 `origin_addr` / `origin_ipv6`，拒绝无效 IP 和域名。
- 订阅导出器新增 `naive_origin_ips(state)`，按 `node_ip_mode` 得到允许的源站 IP 集合。
- `naive.json` 和总 `sing-box.json` 的 Naive outbound 在输出前再次与该集合比对；不属于源站 IP 的域名、Cloudflare 边缘 IP、zone-scoped IPv6 均剔除。
- `tls.server_name` 不变，保留证书域名用于 SNI / 证书验证。
- HTTP 订阅服务、启动就绪检查和 CLI 导出都传入当前 manager state，使用同一校验。
- 标准 `naive+https://` URI 保留 TLS 域名 Host，因为其标准 URI 格式不能将 dial IP 与 SNI 分开；橙云场景使用 JSON 配置。

## NAT 说明
NAT VPS 的 `origin_addr` / `origin_ipv6` 应填写服务商分配的公网映射 IP，而不是 VPS 内网网卡地址；客户端 `server_port` 还必须填写外部映射端口（如与本机端口不同）。

## 验收
自动测试和实际 VPS 连接验证结果见 `docs/TEST_REPORT_1.5.36_NAIVE_ORIGIN_IP.md`。


## Superseded by 1.5.37

The standard domain-host `naive+https://` URI described above is disabled in 1.5.37. Use IP + SNI JSON only.
