# Jiedian Manager 1.5.48 发布说明

## 新增
- 多中转 / 多落地 profile 管理器。
- 独立 WireGuard 接口、密钥、监听 UDP 端口及 /24 隧道网段。
- 单中转 profile 多 NAT Peer，Peer 可添加、停用、恢复、删除。
- Peer 端口段分配与同一中转 profile 内重叠检查。
- NAT 落地多中转 profile；每条隧道使用不同网段。
- 配置变更前自动备份；profile 删除需二次确认。
- 节点端口范围配置，影响后续新节点，不更改既有节点。
- 管理器内置网络工具包和安装器均包含新脚本，可自动恢复。

## 安全与兼容
- 不复用或覆盖 `/etc/wireguard/jiedian0.conf`；新 profile 使用 `jd-<name>` 接口名。
- 只删除明确选择的 profile；不影响其他 profile。
- 端口范围不允许包含 SSH 端口或本 profile WireGuard 监听端口。
- 删除/修改前备份 `/etc/wireguard` 与管理器状态文件。
- 不自动更改云安全组；由管理员按实际 UDP/TCP 端口开放。
- 当前新多 profile 管理工具面向 Debian/Ubuntu + systemd。

## 验证边界
Shell/Dash/Python 静态检查、纯逻辑自测、安装器预检和现有项目回归测试通过后发布。真实多 VPS WireGuard 握手及端到端代理连接仍需部署后验证。
