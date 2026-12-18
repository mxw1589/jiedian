# Jiedian Manager 1.5.44 发布说明

## 目标

统一支持独立公网 IP 和 NAT 落地部署。独立公网服务器继续使用原生安装路径；NAT 服务器可通过独立公网中转机提供统一的 TCP/UDP 节点入口。

## 新增

- `deploy_nat_relay.sh`：公网中转机 WireGuard hub、IPv4 forwarding、nftables TCP/UDP DNAT、SNAT 回程、systemd 开机恢复、peer 注册与状态查询。
- `deploy_nat_landing.sh`：NAT 落地机主动 WireGuard peer，使用 PersistentKeepalive 维持 NAT 映射；只路由隧道对端管理地址，避免意外接管落地机默认路由。
- 默认转发 10000-65535 TCP/UDP，排除 WireGuard UDP 51820 和用户填写的 SSH 管理端口。
- 复用管理器现有节点端口和订阅逻辑；NAT 模式下把 `origin_ipv4` 配置为中转机公网 IPv4，节点端口由中转机透明转发到落地机。
- 新增静态自测与部署文档；原 Cloudflare WS TLS → Reality 专用脚本继续保留。

## 安全与兼容

- WireGuard 私钥分别留在各自服务器，文件权限 0600。
- 独立 WireGuard 接口 `jiedian0`，不覆盖 sing-box 主配置或已有服务。
- relay 对回程执行 SNAT，因此后端应用看到的来源地址为隧道端点，不是原始客户端 IP。
- 当前通用 NAT 转发实现为 IPv4 数据面；独立公网 IP 模式仍由管理器原有 IPv4/IPv6/dual 模式负责。
- 需要中转机可入站公网 IPv4、UDP 51820 可达，以及云安全组和主机防火墙允许对应 TCP/UDP 端口。

## 验证边界

通过 Shell / dash 语法检查、脚本自测、静态配置断言及项目回归测试。未连接用户真实中转机和 NAT 落地机，因此公网 UDP 可达性、WireGuard 实际握手、云防火墙和端到端协议连接仍需部署后验证。
