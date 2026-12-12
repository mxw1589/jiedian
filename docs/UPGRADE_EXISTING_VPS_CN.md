# 已有 VPS 安全原地升级（Jiedian Manager 1.5.39）

此流程用于已经安装 Jiedian Manager 的 VPS，例如从 v1.5.38 升级到 v1.5.39。它不是首次安装器，也不会应用协议替换预设。

## 1. 上传并解压完整 ZIP

将 `Jiedian_Manager_v1.5.39_Final.zip` 上传到 VPS，解压后进入目录：

```sh
cd /root/Jiedian_Manager_v1.5.39
```

## 2. 先做只读预检

```sh
sh scripts/update-manager-preserve.sh --check
```

预检会校验 release.json、管理器 SHA-256、订阅程序 SHA-256、POSIX Shell 语法、Python 语法和 AF_NETLINK / Naive 清理功能标记，不修改 VPS。

## 3. 执行原地更新并修复已安装的 WARP

```sh
sh scripts/update-manager-preserve.sh --repair-warp
```

更新器要求 root，且要求存在 `/etc/sing-box/manager.json`。它会：

- 备份当前 `sb-manager`，然后原子替换管理器脚本；
- 如果存在 `/etc/sing-box/subscription.json`，用 ZIP 内的 `scripts/sb-subscription.py` 更新订阅服务并做 HTTPS 健康检查；
- 不执行 `install-web-config`；
- 不重建 `manager.json` / `config.json`，不重新分配协议端口、UUID、密码、PSK、TLS 证书或订阅 token；
- `--repair-warp` 只有在 WireProxy 与 WGCF 二进制、WGCF account/profile 和 systemd unit 均完整时才执行修复；缺少任一组件时跳过，避免触发首次注册或新安装。

如果订阅 helper 更新失败，更新器会回滚管理器；订阅 helper 的安装过程本身也有文件和服务回滚。备份文件保留在对应可执行文件旁边。

如果 WARP 修复未通过，管理器仍保留新版本，因为该版本包含 AF_NETLINK 修复；若原域名分流已启用，修复流程会尝试 fail-safe 关闭失效 WARP 路由并恢复 Direct，同时保留域名后缀。请查看：

```sh
journalctl -u sing-box-warp-wireproxy.service -n 100 --no-pager
sb-manager warp status
sb-manager warp diagnose gemini.google.com
```

## 4. 验证 WireProxy

```sh
systemctl show sing-box-warp-wireproxy.service -p RestrictAddressFamilies
systemctl status sing-box-warp-wireproxy.service --no-pager
ss -lntp | grep ':40000'
curl -fsS --connect-timeout 5 --max-time 20 \
  --socks5-hostname 127.0.0.1:40000 \
  https://www.cloudflare.com/cdn-cgi/trace
```

预期地址族属性包含 `AF_NETLINK`，WireProxy 服务为 `active (running)`，SOCKS5 监听 `127.0.0.1:40000`，Cloudflare Trace 显示 `warp=on` 或 `warp=plus`。

## 5. 不要使用覆盖安装预设升级现有 VPS

`install_jiedian_1.5.39.sh` 对应的 `install-config/jiedian-1.5.39-replace.json` 使用 `protocol_policy=replace`。它用于按预设重建协议集合，不是保留现有节点的版本更新流程。已有 VPS 应使用 `scripts/update-manager-preserve.sh`。
