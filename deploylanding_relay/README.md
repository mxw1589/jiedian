# Xray 双机部署包

适用系统：Debian / Ubuntu 系、Alpine Linux  
支持架构：`x86_64`、`aarch64`  
核心版本：Xray-core `v26.10.31`（固定版本，下载后校验 SHA-256）

## 架构

```text
你的设备
  │ VLESS + WebSocket + TLS
  │ Cloudflare CDN / 优选 IP
  ▼
中转机（relay）
  │ VLESS + REALITY（TCP/RAW，直连公网地址）
  ▼
落地机（landing）
  │ 最终出口
  ▼
Internet
```

本包包含两个独立脚本：

- `landing.sh`：在落地机运行，生成 VLESS UUID、REALITY 密钥和 `landing-info.txt`。
- `relay.sh`：在中转机运行，申请并安装 TLS 证书，建立 WS 入站，并将所有入站流量转发到落地机。

脚本会自动识别 Debian/systemd 或 Alpine/OpenRC，安装依赖、安装 Xray、检查配置并设置开机启动。若已有 `/usr/local/etc/xray/config.json`，脚本会停止，避免覆盖旧配置。

## 部署顺序

### 1. 先部署落地机

将 `landing.sh` 上传到落地机，然后运行：

```sh
chmod +x landing.sh
sh landing.sh
```

按提示设置 REALITY 端口和目标域名。目标域名应支持 TLS 1.3，建议选择与落地机网络 ASN 相近、且不是 Cloudflare CDN 的站点。默认 `www.microsoft.com` 只是示例；如不适合你的机房网络，请换成合适的域名。

部署完成后，脚本会显示以下参数，并保存到 `/root/landing-info.txt`：

- 落地机公网地址（如果安装时填写）
- 落地机端口
- UUID
- REALITY Password（客户端公钥，不是 PrivateKey）
- REALITY Short ID
- REALITY SNI

**不要复制或公开落地机配置文件中的 `privateKey`。** `landing-info.txt` 不包含私钥。

### 2. 设置落地机防火墙

在云厂商安全组和系统防火墙中放行落地机的 REALITY TCP 端口。建议来源限制为中转机公网 IP，而不是向所有来源开放。

### 3. 配置 Cloudflare

在 Cloudflare 中准备一个子域名，例如 `relay.example.com`：

1. 添加 A 记录，指向中转机真实公网 IPv4。
2. 打开代理（橙色云朵）。
3. SSL/TLS 加密模式设置为 **Full (strict)**。
4. Network 中确保 **WebSockets** 已开启。
5. 创建 API Token，权限至少为 `Zone:DNS:Edit` 和 `Zone:Zone:Read`，并尽量只授权这个域名所在的 Zone。

DNS-01 验证不需要开放 80 端口。中转机需要开放所选 Cloudflare HTTPS 代理端口的 TCP 入站，默认是 443。

Cloudflare 默认支持的 HTTPS 代理端口包括：`443`、`2053`、`2083`、`2087`、`2096`、`8443`。如果中转机 443 已被占用，可在脚本中选择 8443 等支持端口。

### 4. 再部署中转机

将 `relay.sh` 上传到中转机，然后运行：

```sh
chmod +x relay.sh
sh relay.sh
```

按提示输入：

- 中转机 Cloudflare 子域名
- 中转机监听端口
- **落地机真实公网 IP** 和 REALITY 端口（不要填写 Cloudflare 优选 IP）
- 落地机 UUID、REALITY Password、Short ID、SNI
- Cloudflare API Token
- ACME 联系邮箱（可留空）

脚本会先检查中转机到落地机的 TCP 连通性，再使用 Cloudflare DNS API 申请 Let's Encrypt 证书，生成 WS 路径并启动 Xray。证书续期由 acme.sh + cron 自动执行，续期后会自动检查配置并重启 Xray。

部署完成后，客户端分享链接保存在：

```text
/root/relay-client.txt
```

### 5. 客户端使用优选 IP

默认分享链接中的服务器地址是中转机域名。如果你已经选出 Cloudflare 优选 IP：

- 将分享链接 `@` 后面的中转机域名替换为优选 IP。
- `sni=` 必须保留中转机域名。
- `host=` 必须保留中转机域名。
- WS Path、UUID、端口都不要改。

也就是：**连接地址可以是优选 IP，但 TLS SNI 和 WebSocket Host 仍然是你的中转机域名。**

## 服务与排查

Debian / Ubuntu：

```sh
systemctl status xray
journalctl -u xray -n 100 --no-pager
/usr/local/bin/xray run -test -config /usr/local/etc/xray/config.json
```

Alpine：

```sh
rc-service xray status
tail -n 100 /var/log/xray/xray-error.log
/usr/local/bin/xray run -test -config /usr/local/etc/xray/config.json
```

常见检查点：

- 中转机域名 A 记录是否开启 Cloudflare 代理。
- Cloudflare 是否为 Full (strict)，WebSockets 是否开启。
- 中转机证书是否存在：`/usr/local/etc/xray/tls/fullchain.pem`。
- 中转机到落地机的 TCP 端口是否可达。
- 落地机的 UUID、Password、Short ID、SNI 是否与中转机输入完全一致。
- 落地机系统时间是否正确。
- 云安全组与系统防火墙是否放行对应 TCP 端口。

## 安全与边界

- 落地机与中转机之间使用 VLESS + REALITY 直连；中转机不会通过 Cloudflare 访问落地机。
- 中转机客户端入口使用 VLESS + WS + TLS。Cloudflare 代理会终止客户端到 Cloudflare 的 TLS，再与源站建立 TLS；因此 Cloudflare 是该入口链路的 TLS 信任方。内层 HTTPS 应用流量仍由其自身 TLS 保护，但不要把此方案当作对 Cloudflare 的端到端加密。
- REALITY 对未通过认证的连接会转发到配置的 `target`。不要把 Cloudflare CDN 域名作为 REALITY target；优先选择合适的同 ASN 目标，并保护好落地机端口。
- Cloudflare API Token 会由 acme.sh 保存在 root 的 `~/.acme.sh/account.conf` 中，以支持自动续期。脚本会限制该文件权限为 `0600`。不要删除或撤销此 Token，否则自动续期会失败。
- 脚本只支持 `x86_64` 和 `aarch64`；其他 CPU 架构会明确退出。
- 本包不会替你修改云厂商安全组，也不会自动获取/筛选 Cloudflare 优选 IP。

## 版本与官方资料

- Xray-core v26.10.31 release：<https://github.com/XTLS/Xray-core/releases/tag/v26.10.31>
- Xray VLESS 配置：<https://xtls.github.io/en/config/inbounds/vless.html>
- Xray REALITY 配置：<https://xtls.github.io/en/config/transports/reality.html>
- Xray WebSocket 配置：<https://xtls.github.io/en/config/transports/websocket.html>
- acme.sh：<https://github.com/acmesh-official/acme.sh>
- Cloudflare WebSockets：<https://developers.cloudflare.com/network/websockets/>
- Cloudflare SSL Full (strict)：<https://developers.cloudflare.com/ssl/origin-configuration/ssl-modes/full-strict/>
- Cloudflare 代理端口：<https://developers.cloudflare.com/fundamentals/reference/network-ports/>
