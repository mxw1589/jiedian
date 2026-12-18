# Jiedian Manager 1.5.18 修复与发布说明

- 构建日期：2026-12-04

## 目标

以用户上传的 Jiedian 项目为基础，保留现有协议、订阅、WARP、Argo、管理菜单和更新机制，重点修复跨 VPS 网络地址族判断、HTTP-01 双栈监听和网页安装等待显示。

## 变更

### 1. IPv4 / IPv6 入口与出站分开判断

- `dual` 在网页中表示自动检测，不再表示“强制双栈”。
- 双栈必须同时具备 IPv4 和 IPv6 的原生出站路由，以及可用的客户端公网入口。
- 只有 IPv6 可用时自动降级为 IPv6-only；只有 IPv4 可用时自动降级为 IPv4-only。
- 明确区分 NAT VPS 的公网 IPv4 入站映射地址与 VPS 本机的 IPv4 出站路由源地址。
- NAT64 可用于 IPv4 目标出站访问诊断，但不能当作公网 IPv4 入站地址或原生 IPv4 路由。
- 显式选择 IPv4-only / IPv6-only 时，缺少所选地址族必要条件会明确停止，不虚构地址。
- 双栈 sing-box 监听继续使用双栈通配监听，直连出站不强制锁定单一地址族；单栈按地址族设置出站策略并拒绝另一地址族。

### 2. HTTP-01 证书监听

- 按本机可用地址族显式传递 `--listen-v4` / `--listen-v6`。
- 双栈机器同时启用两族监听，避免 A / AAAA 验证只命中其中一个地址族。
- 对旧版 acme.sh 检查双监听实现；需要时通过 acme.sh 官方升级命令更新，更新后仍不支持则停止并建议 DNS-01。
- IPv6-only 仍然使用 IPv6 TCP 80。
- Cloudflare HTTP 521 诊断保留：检查 DNS AAAA、源站 TCP 80、防火墙和服务商安全组；可切 DNS only 或使用 Cloudflare DNS-01。

### 3. 安装进度与后台运行

- 等待终端显示真实安装阶段百分比、ASCII 进度条和已等待时间。
- 进度只在阶段完成时前进，不按等待秒数伪造百分比。
- SSH 断开后后台 runner 继续执行；日志、阶段文件和最终退出码分开保存。
- 修复测试 runner 的 `/tmp` 可执行性探测：原探测文件为空，必然无法执行，导致测试错误地把 `TMPDIR` 改到项目目录。

### 4. Debian 11 APT 恢复

- 保留隔离临时 APT 源与临时索引重试逻辑。
- 修复 `test_debian_apt.py`：不能把 `apt-get`（含连字符）声明为 POSIX Shell 函数，改为 PATH 中的可执行 stub。
- 只对已识别的 Bullseye Backports / Security 相关 404 做临时重试；不覆盖用户的 APT 源文件。
- 不自动升级 Debian 大版本，不删除原有仓库配置。

### 5. 发布链路

- 版本统一为 1.5.18。
- `release.json`、网页 `EXPECTED_VERSION` / `EXPECTED_SHA256`、Shell `PROJECT_VERSION` 保持一致。
- WARP 域名分流 hotfix 更新器的 SHA-256 与下载地址同步更新，避免旧 hotfix 把管理器回退到旧版本。

## 自动化验证

本次已实际运行并通过的关键测试：

- `sh -n sb-manager-debian-alpine.sh`
- `dash -n sb-manager-debian-alpine.sh`
- `busybox sh -n sb-manager-debian-alpine.sh`
- `node --check` 网页内联 JavaScript
- `tests/test_node_ip_mode.py`
- `tests/test_http01.py`
- `tests/test_debian_apt.py`
- `tests/test_web_installer_integrity.py`
- `tests/test_domain_split_updater.py`
- `tests/test_project.py`
- `tests/test_ports.py`
- `tests/test_naive.py`
- `tests/test_snell_v6.py`
- `tests/test_protocol_policy.py`
- `tests/test_argo_tunnel.py`
- `tests/test_ip_subscription.py`
- `tests/test_subscription_update.py`
- `tests/test_warp_routing.py`
- `tests/test_domain_suffix_batch.py`
- `tests/test_tcp_tune.py`
- `tests/test_manager_update.py`
- `tests/test_core_update.py`
- `tests/test_wireproxy_backend.py`
- `tests/test_cf_diagnostics.py`
- 以及证书、Cron、锁、服务管理等现有测试。共 29 个 Python 测试模块已分三批逐项运行并通过，另有 POSIX / dash / BusyBox ash 语法与 Shell 节点导出测试通过。

**测试执行限制：** 聚合入口 `sh tests/run-tests.sh` 在本次沙箱执行窗口内未能完整跑到结尾；不是已观察到的断言失败。所有 29 个 Python 测试模块已分别在分批命令中完成并通过。

**限制：** 当前工作环境不能代表真实 VPS。尚未对用户的 VPS 或其他发行版实机执行安装；不能据此宣称 Cloudflare 源站 80 端口、服务商安全组、真实客户端导入或实际网络性能已实测通过。上传后应先在一台测试 VPS 上验证，再推广到其他机器。

## 发布步骤

1. 解压 ZIP 覆盖本地 Jiedian Git 仓库根目录，保留原有 `.git`。
2. 检查 `git status`、`git diff`。
3. 执行 `sh tests/run-tests.sh`。
4. 检查 `sha256sum sb-manager-debian-alpine.sh` 与 `release.json` / `index.html` 一致。
5. 运行 `一键push到github.bat` 发布。
6. 刷新 `https://mxw1589.github.io/jiedian/`，生成新安装命令。

现有 VPS 继续安装时，网页旧协议策略请选择“保留以前的协议”，不要用覆盖模式清除未勾选的旧节点。
