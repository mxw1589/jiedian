# 已有 VPS 安全原地升级（Jiedian Manager 1.5.42）

1.5.42 的一键安装器默认执行安全原地升级。检测到已有安装时，只更新管理器和订阅辅助程序，不运行协议安装 / 替换流程。

## 1. 上传并解压完整 ZIP

```sh
cd /root/Jiedian_Manager_v1.5.42
```

## 2. 只读预检

```sh
sh install_jiedian_1.5.42.sh --check
```

## 3. 默认保留配置升级

```sh
sh install_jiedian_1.5.42.sh
```

检测到已有 `/etc/sing-box/manager.json` 后，会调用 `scripts/update-manager-preserve.sh`。它更新管理器和已存在的订阅 helper，不执行 `install-web-config`，不会重建协议配置、端口、UUID、密码、证书、Cloudflare Token 或 Argo Token。

### 残留任务锁记录处理

ZIP 原地更新器与 `sb-manager` 共用 `/run/lock/sb-manager.lock`：

- PID 已退出，或进程启动时间与锁记录不一致（PID 已被复用）：二次核对锁记录未变化后，自动回收失效锁目录并继续。
- PID 对应的管理器任务仍在运行：立即停止更新，不删除锁，不 kill 进程。
- PID / procfs 信息不完整或无法确认：安全停止，不猜测性清理。

可先运行：

```sh
sb-manager lock-status
```

**不会清除** `/var/log/sb-manager-installer/` 下的安装日志、退出码、进度和结果文件；不会清除 `/var/backups/sb-manager/last-ports.json`、节点凭据或 Shell 历史。

默认不主动重启 WARP。如需修复现有完整 WireProxy/WGCF：

```sh
sh install_jiedian_1.5.42.sh --repair-warp
```

## 4. 部分安装状态

如果检测到旧管理器或 `/etc/sing-box/config.json`，但缺少 `/etc/sing-box/manager.json`，安装器会停止，避免将部分安装误判为首次安装。先备份并检查 `/etc/sing-box`。只有确认要按新预设重建时，才显式使用 `--replace`。

## 5. 显式替换协议（有破坏性）

```sh
sh install_jiedian_1.5.42.sh --replace
```

此命令会运行协议替换预设，移除未勾选协议，并可能更改已勾选协议的共享 TLS / Argo 参数。不是常规升级方式。

## 6. 验证

```sh
sb-manager version
sb-manager lock-status
sb-manager nodes
sb-manager nodes check
sb-manager warp status
```
