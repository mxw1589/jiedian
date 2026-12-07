# QA 结果

已完成的本地静态检查：

- `sh -n landing.sh`：通过。
- `sh -n relay.sh`：通过。
- `busybox sh -n landing.sh`：通过（覆盖 Alpine 常用 ash 语法环境）。
- `busybox sh -n relay.sh`：通过。
- 抽取两个脚本生成的 JSON 配置模板并用 Python JSON parser 解析：通过。
- 检查架构：落地机 VLESS + RAW + REALITY；中转机 VLESS + WebSocket + TLS；中转机唯一出站为 VLESS + RAW + REALITY，并通过路由规则转发到落地机：通过。
- Xray 安装版本固定为 `v26.10.31`，脚本按 CPU 架构校验官方 release archive SHA-256。

部署时的在线检查也已写入脚本：

- `xray run -test -config ...` 配置语义检查。
- 中转机到落地机 TCP 连通性检查。
- TLS 证书有效期检查。
- Xray 服务启动后检查监听端口。
- acme.sh 证书续期 hook 会再次测试配置后重启服务。

未在本地完成的测试：没有真实 Debian/Alpine VPS、Cloudflare Zone/API Token 或两台服务器之间的网络环境，因此没有执行真实证书签发、服务启动和端到端握手测试。不能把本地静态检查等同于真实线路验收；实际部署时脚本会在启动前执行 Xray 自身的配置测试。
- Relay 脚本会确保 cron 服务开机启动，并在 acme.sh 未创建任务时补写每日续期检查任务。
