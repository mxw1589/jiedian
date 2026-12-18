# Jiedian Manager 1.5.46 发布说明

## 本次更新

- 将 Xray WS+TLS 单落地中转脚本与 Xray 多落地增量管理脚本纳入项目发行包。
- `sb-manager network` 菜单可直接部署单落地、多落地中转，并查看、删除或卸载 Xray 中转配置。
- `sb-manager network xray-relay` 启动单落地部署；`sb-manager network xray-multi` 增量添加落地节点。
- `sb-manager network xray-info|xray-delete|xray-uninstall` 提供管理入口。
- 安装器与保留式更新器会将两份脚本安装到 `/usr/local/libexec/sb-manager/network/`。
- 原有 sing-box 管理节点、协议开关、订阅、密钥及配置保留逻辑不变。

## 协议适用范围

- 通用 WireGuard NAT 转发：在转发端口范围内透明承载项目已有的 TCP/UDP 协议；不需要为每种协议单独编写代理出站。
- Xray WS+TLS 中转：前端为 VLESS + WebSocket + TLS；单落地脚本连接 VLESS + REALITY 落地。
- Xray 多落地中转：前端为 VLESS + WebSocket + TLS；按每条规则选择 SS-2022 或 VLESS + REALITY 落地。
- sing-box 专用部署脚本继续保留，未用上传的简化 SS-2022 脚本覆盖现有生产脚本。

## 安全与兼容说明

- Xray 脚本会安装独立的 Xray Core 与 `xray` 服务，并使用 `/usr/local/etc/xray/` 配置目录；不要在同一台机器上同时运行另一套不兼容的 Xray 管理器。
- `xray-relay.sh` 默认拒绝覆盖已存在的 Xray 配置。多落地脚本按增量模式添加规则，修改前会备份配置。
- 卸载 Xray 中转会删除 Xray 配置、二进制、证书和链接文件；菜单操作前会再次确认。
- NAT 通用转发默认仅覆盖 IPv4 数据面；公网入口、防火墙、安全组和端口可达性仍需在实际服务器验证。

## 验证边界

本地执行 Shell/dash 语法检查、脚本自检、菜单路由测试、安装/更新脚本清单检查和项目回归测试。未连接真实 VPS，不能据此声称跨服务器握手、Cloudflare WebSocket 或端到端代理已实测成功。
