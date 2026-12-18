# Jiedian Manager 1.5.43 安全安装 / 覆盖策略

本版修正了安装器对已有 VPS 的处理方式：**检测到现有 Jiedian / sing-box 配置时，默认只做原地管理器升级，不会重建协议配置。** 只有显式传入 `--replace` 才会运行协议替换预设。

## 1. 先做完整性检查

解压完整 ZIP 后进入目录：

```sh
cd /root/Jiedian_Manager_v1.5.43
sh install_jiedian_1.5.43.sh --check
```

`--check` 只检查 ZIP 内管理器版本、SHA-256、功能标记、两套 JSON 预设、原地升级器及 Shell 语法，不修改 VPS。

## 2. 已有 VPS：默认保留以前的配置

检测到以下任一现有安装标志时，默认走安全原地升级：

- `/etc/sing-box/manager.json`
- `/etc/sing-box/config.json`
- `/usr/local/sbin/sb-manager`

执行：

```sh
sh install_jiedian_1.5.43.sh
```

该流程调用 ZIP 内的 `scripts/update-manager-preserve.sh`，只更新管理器和已安装的订阅辅助程序，不运行 `install-web-config`。因此不会重新分配或重建：

- 已有协议集合 / 入站配置
- TCP / UDP 端口
- UUID、密码、PSK、Reality 密钥和 WS 路径
- TLS 证书、私钥、Cloudflare 凭据和 Argo Token
- `/etc/sing-box/manager.json` 与 `/etc/sing-box/config.json`
- 已有 WARP 域名列表及其启用状态（默认不重启 WARP）

更新器会先取得与 `sb-manager` 共用的管理器锁，再备份旧管理器并原子替换；若发现已退出进程留下的失效锁，会核对 PID / 启动时间并安全回收。若发现真实运行中的管理任务，则停止更新，不删除锁、不结束进程。若订阅辅助程序更新失败，会按更新器的事务逻辑回滚管理器。可选执行 WARP 修复：

```sh
sh install_jiedian_1.5.43.sh --repair-warp
```

该选项仅在检测到完整的 WireProxy/WGCF 安装时执行修复；不会在缺少 profile/account 时触发首次注册。

如果检测到 `config.json` 或旧管理器，但 `manager.json` 缺失，安装器会停止而不是当作新装，以免覆盖不完整或旧版数据。请先备份并修复状态文件，或在确认后显式使用 `--replace`。

## 3. 首次安装

没有检测到现有管理器或 sing-box 配置时，执行：

```sh
sh install_jiedian_1.5.43.sh
```

将应用 schema 12 的首次安装预设：

- Trojan、直连 WS TLS、Argo WS TLS、Shadowsocks 2022、NaiveProxy、TUIC v5
- IPv4 / IPv6 双栈优先
- HTTP-01 证书（ECDSA P-384 / `ec-384`）
- TUIC BBR 拥塞控制
- `protocol_policy=preserve`；首次安装没有旧协议时，按预设创建所选协议

公网 TCP 80 必须可用于 HTTP-01 验证。域名 A / AAAA 解析、防火墙和云安全组需要指向并允许访问 VPS。

## 4. 显式协议替换（有破坏性）

只有确认要按本预设重建协议集合时，才执行：

```sh
sh install_jiedian_1.5.43.sh --replace
```

`--replace` 会移除本预设未勾选的旧协议，并可能更新已勾选协议的共享域名、Argo 模式等参数。运行前应确保已备份 `/etc/sing-box`。不要把它作为普通版本升级命令。

## 5. 保留旧协议的增量配置

如果已有 VPS 想新增协议而不是只更新管理器，可使用网页配置器，保持“保留以前的协议”选项。该模式会把未勾选的旧协议继续纳入配置；共享 TLS 域名或 Reality SNI 必须与仍保留的协议兼容。不要在保留旧 TLS / Reality 节点时擅自更改共享域名 / SNI。

## 6. 安装后检查

```sh
sb-manager nodes
sb-manager nodes check
sb-manager warp status
```

若执行 `--repair-warp`：

```sh
systemctl show sing-box-warp-wireproxy.service -p RestrictAddressFamilies
systemctl status sing-box-warp-wireproxy.service --no-pager
ss -lntp | grep ':40000'
curl -fsS --connect-timeout 5 --max-time 20 \
  --socks5-hostname 127.0.0.1:40000 \
  https://www.cloudflare.com/cdn-cgi/trace
```

预期地址族包含 `AF_NETLINK`，SOCKS5 监听 `127.0.0.1:40000`，Cloudflare Trace 返回 `warp=on` 或 `warp=plus`。

脚本通过只代表本地配置 / 服务检查通过；TLS、WS / Argo、TUIC UDP/QUIC、NaiveProxy 和外部客户端连通性仍需从实际客户端测试。

## 7. 残留管理器任务锁

已有 VPS 原地更新时，ZIP 更新器会与 `sb-manager` 共用 `/run/lock/sb-manager.lock`。只有在确认 PID 已退出或 PID 已被复用后才回收旧锁；如果管理任务仍在运行，更新会停止且不会删除锁或结束进程。安装日志、任务状态文件、端口历史和节点配置均保留。
