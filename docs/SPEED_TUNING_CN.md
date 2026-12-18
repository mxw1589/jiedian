# 独立 IP VPS 与 NAT VPS 垃圾线路提速指南

本项目已同时兼容 **独立公网 IP VPS** 与 **NAT VPS（含动态 IP / DDNS 域名）**，并新增：

1. **Hysteria2（编号 11）**：UDP/QUIC 协议，高丢包、高延迟线路下吞吐与抗抖动能力显著优于普通 TCP 协议。
2. **`lossy` 内核调优档位**：`sb-manager tcp-tune apply <带宽Mbps> lossy`，自动按 `RAM / 32` 安全封顶设置 TCP/UDP 大缓冲与 MTU 探测。
3. **自动线路诊断与提速建议**：`sb-manager tcp-tune advise`（或主菜单 26 -> 4），自动识别本机是独立 IP 还是 NAT VPS，并输出针对性方案。
4. **DDNS 域名支持**：`TUIC v5` 与 `Hysteria2` 内置 URI 回退导出器与订阅脚本均支持填写 DDNS 域名作为动态 NAT 源站地址。
5. **HTTP-01 自动覆盖残留私钥**：`acme.sh` 报 `Domain key exists` 时自动带 `--force` 重试。

## 一、垃圾线路【独立 IP VPS】提速

1. **开启 BBR + 应用 `lossy` 档位**：
   ```sh
   sb-manager tcp-tune advise
   sb-manager tcp-tune apply 500 lossy
   ```
   （把 `500` 替换成你 VPS 的实际带宽 Mbps）
2. **协议优先级**：
   - 首选：**Hysteria2**（菜单 11）或 **TUIC v5 (bbr)**（菜单 10），记得在 VPS 防火墙和云安全组放行对应的 UDP 端口。
   - 次选：**VLESS + Reality** 或 **AnyTLS**（TCP，依赖 BBR + `fq`）。
   - 晚高峰直连极差时：改用 **VLESS WS TLS + Cloudflare 优选 IP**（或 Argo 隧道），或者用项目内置的 `deploy_relay.sh` + `deploy_landing.sh` 做中转。

## 二、垃圾线路【NAT VPS】提速

NAT VPS 先检查 **商家面板是否放行 UDP 映射端口**，再按以下 3 档选择：

1. **放行 UDP（最快）**：
   - 启用 **Hysteria2** 或 **TUIC v5**，端口填 **商家面板分配的内网对应 UDP 端口**。
   - 如果公网 IP 是动态的，在“IPv4 公网入口 / 映射地址”填写 **DDNS 域名**。
   - 执行 `sb-manager tcp-tune apply <带宽Mbps> lossy`。
2. **禁止 UDP / 仅放行 TCP / 丢包严重（最省钱）**：
   - 启用 **VLESS WS TLS + Cloudflare 优选 IP** 或 **Argo 隧道（固定/临时）**。
   - 原理：让你的客户端连接 Cloudflare 优选边缘 IP，避开直连 NAT VPS 的垃圾路由，且不依赖商家放行 UDP。
3. **追求极致稳定与低延迟（最强）**：
   - 使用项目自带的 `deploy_relay.sh`（低价亚太/国内优化中转机）+ `deploy_landing.sh`（当前垃圾线路 NAT VPS 当落地机），通过中转把垃圾直连变成优质专线。
