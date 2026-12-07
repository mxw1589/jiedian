# 双机串联部署（WS 优选 IP → 中转机 → 直连落地机）

本目录附带两个独立部署脚本：

- `deploy_landing.sh`：在落地机部署 VLESS Reality 入站，出口使用本机 direct。
- `deploy_relay.sh`：在中转机部署 VLESS WS + TLS 入站，并将所有入站流量经 VLESS Reality 出站直连落地机。

## 1. 流量结构

```text
手机 / 电脑客户端
    │ VLESS + WebSocket + TLS
    │ 连接 Cloudflare 优选 IP，SNI / Host 使用中转机域名
    ▼
Cloudflare Edge（橙云代理）
    │ WebSocket / HTTPS
    ▼
中转机：VLESS WS TLS 入站
    │ sing-box VLESS Reality 出站
    │ 目标填写落地机数值型公网 IP，不走 Cloudflare
    ▼
落地机：VLESS Reality 入站
    │ direct 出站
    ▼
目标互联网
```

## 2. 支持范围与前提

- 当前脚本面向 Debian / Ubuntu、systemd、root 权限。
- 支持 x86_64、aarch64、armv7、riscv64（以 sing-box 官方 Release 是否提供对应资产为准）。
- 需要 sing-box 1.13.0 或更新版本。优先复用现有 Jiedian Manager 管理的 sing-box；没有合适版本时，从 sing-box 官方 GitHub Release 下载，并校验 Release API 提供的 SHA-256。
- 两个脚本使用独立目录 `/etc/jiedian-chain/` 和独立 systemd 服务，不覆盖 `/etc/sing-box/config.json` 或 `sing-box.service`。
- 不自动修改默认路由、不安装 WARP、不改系统 DNS、不启用未经请求的 BBR/TCP 参数。

## 3. 部署顺序

### 第一步：部署落地机

把 `deploy_landing.sh` 上传到落地机，执行：

```sh
chmod +x deploy_landing.sh
sudo ./deploy_landing.sh
```

脚本会询问：

1. 落地机公网 IPv4 / IPv6（必须是中转机可以直接访问的源站 IP；NAT 环境请填写服务商提供的公网映射地址）。
2. VLESS Reality TCP 端口（默认 443）。
3. Reality 握手 SNI（默认 `www.bing.com`）。
4. 中转机公网 IP（可选；如果填写，脚本会尝试将 UFW / firewalld 规则限制为该来源）。

部署成功后生成：

```text
/etc/jiedian-chain/landing.json
/etc/systemd/system/jiedian-chain-landing.service
/root/jiedian-chain-landing-info.txt
```

`jiedian-chain-landing-info.txt` 只含中转机建立 Reality 出站所需的公网 IP、端口、UUID、公钥、Short ID 和 SNI，不包含落地机 Reality 私钥。请安全复制到中转机：

```sh
scp root@落地机公网IP:/root/jiedian-chain-landing-info.txt root@中转机公网IP:/root/
```

### 第二步：部署中转机

将 `deploy_relay.sh` 上传到中转机，并确认上一步的 `jiedian-chain-landing-info.txt` 已复制到 `/root/`。执行：

```sh
chmod +x deploy_relay.sh
sudo ./deploy_relay.sh
```

脚本会读取落地机交接文件，并询问：

1. 中转机 Cloudflare 橙云域名。
2. WS TLS 端口：只允许 Cloudflare 默认支持的 HTTPS 代理端口 `443 / 2053 / 2083 / 2087 / 2096 / 8443`。
3. Cloudflare 优选 IP（可留空；留空时节点地址使用域名）。填写时必须是客户端可达的 Cloudflare Edge IP，而不是中转机源站 IP。
4. 中转机证书和私钥路径。可使用 Cloudflare Origin Certificate，也可使用受信任的公开 CA 证书。脚本会验证域名、有效期和证书/私钥是否匹配。

部署成功后生成：

```text
/etc/jiedian-chain/relay.json
/etc/jiedian-chain/relay-fullchain.pem
/etc/jiedian-chain/relay-privkey.pem
/etc/systemd/system/jiedian-chain-relay.service
/root/jiedian-chain-relay-node.txt
```

终端也会打印一条 `vless://` 分享链接，可复制到 Karing 等支持 VLESS WS TLS 的客户端。

## 4. Cloudflare 必须设置

在 Cloudflare DNS 中，中转机域名的 A / AAAA 记录应指向中转机源站，并启用橙云 Proxied。然后：

- SSL/TLS 加密模式设置为 **Full (strict)**。
- 开启 Network → WebSockets。
- 优选 IP 必须是 Cloudflare Edge 地址；客户端链接中的 SNI 和 WS Host 仍是中转机域名。
- WS TLS 端口必须使用 Cloudflare 默认支持的 HTTPS 代理端口：443、2053、2083、2087、2096 或 8443。
- 中转机源站安全组需放行所选 TCP 端口。生产环境建议在源站防火墙中仅允许 Cloudflare IP 段访问该端口。

Cloudflare 官方说明：

- [支持的代理端口](https://developers.cloudflare.com/fundamentals/reference/network-ports/)
- [WebSockets 支持与设置](https://developers.cloudflare.com/network/websockets/)

## 5. 落地机直连要求

- 中转机的 `LANDING_SERVER` 必须填写落地机实际公网 IP（或可直连的公网映射 IP），不是域名解析出来的 Cloudflare Edge IP。
- 落地机安全组 / 防火墙需允许中转机公网 IP 访问 Reality TCP 端口。
- 中转机部署时会先尝试 TCP 连接落地机端口；无法直连时会停止部署，避免生成一个注定无法工作的串联配置。
- 如果落地机启用了 UFW / firewalld，且部署时填写了中转机公网 IP，脚本会尝试限制落地端口来源。仍需检查 VPS 服务商的云防火墙 / 安全组。

## 6. 运维与排错

```sh
# 落地机
systemctl status jiedian-chain-landing
journalctl -u jiedian-chain-landing -n 100 --no-pager
sing-box check -c /etc/jiedian-chain/landing.json

# 中转机
systemctl status jiedian-chain-relay
journalctl -u jiedian-chain-relay -n 100 --no-pager
sing-box check -c /etc/jiedian-chain/relay.json
```

若系统使用 Jiedian Manager 管理的 sing-box，实际可执行文件可能位于 `/usr/local/libexec/sb-manager/sing-box`；应使用部署脚本写入 systemd 单元的二进制路径执行配置检查。

## 7. 重要限制

- `--self-test` 只验证脚本生成的 JSON 结构和 VLESS 分享 URI，不会安装服务或连接真实 VPS。
- 正常部署时脚本会运行本机 `sing-box check`、启动 systemd 服务并检查本机监听；中转机还会在配置前探测到落地机的 TCP 可达性。
- 只有在真实客户端通过 Cloudflare 优选 IP 完成 WebSocket 握手、VLESS 认证，并成功访问目标网站后，才能确认整条链路端到端正常。
- Cloudflare 优选 IP 的可用性和速度取决于客户端运营商、地区和当时路由；脚本不会把某个 IP 标记为永久可用。Cloudflare 可能重启边缘 WebSocket 连接，客户端应启用合适的心跳 / 自动重连。
- Cloudflare 橙云代理是 HTTP(S)/WebSocket 入口，不是任意 TCP 端口转发。落地机到中转机之间的 Reality 链路为普通直连 TCP，不经过 Cloudflare。
