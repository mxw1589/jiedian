# Jiedian Manager 1.5.37 — Naive server 强制 IP-only

## 用户要求
Naive 节点 `server` 只允许 VPS 明确配置的源站公网 IPv4 / IPv6；证书域名只允许出现在 `tls.server_name`，不能出现在 `server`。

## 修改
- Naive TCP / UoT 本地客户端 JSON、IPv6 配置、HTTPS `naive.json`、总 `sing-box.json`、`sb-manager nodes naive-copy` 均只输出 IP + SNI JSON。
- 移除标准 `naive+https://` URI 导出器。该 URI 格式无法把连接 IP 与 TLS SNI 分开，导入后会把域名作为客户端 server，因此不再提供。
- 旧 `/naive.txt` 订阅返回 HTTP 410，并提示迁移到 `/naive.json`。
- 订阅辅助程序缺失或哈希不匹配时，内置回退导出器同样只生成 JSON，按 IPv4 / IPv6 / 双栈模式过滤源站 IP。
- `tls.server_name` 保留证书域名；TLS 验证保持开启，不设置 `insecure`。
- 更新网页配置器、安装预设、README、Naive 文档、版本及 SHA-256 发布链。

## NAT 说明
NAT VPS 的 `origin_addr` / `origin_ipv6` 应填写服务商分配的公网映射 IP，而不是 10.x / 172.16–31.x / 192.168.x 私网地址；客户端 `server_port` 使用实际公网映射端口。

## 迁移
删除客户端中旧版 `naive+https://` 导入的 Naive 节点，重新导入 `naive.json`、`sing-box.json` 或本地 `naive-client*.json`。
