> 历史记录：本报告针对 Jiedian Manager 1.5.7 的 2026-12-02 基线审计，不代表 1.5.18 当前状态。当前版本请查看 `docs/RELEASE_1.5.18.md`。

# Jiedian Manager 1.5.7 自动化测试报告（第一阶段）

## 测试环境说明

- 测试对象：上传 ZIP 解压后的项目源码
- 测试日期：2026-12-02
- 当前项目版本：1.5.7
- 本报告只记录本次实际运行的测试；没有执行的真实 VPS / 外部客户端测试不标记通过。

## 1. 项目测试入口

执行：

```sh
sh tests/run-tests.sh
```

**结果：失败（退出码 1）。**

失败位置：

```text
./harness.sh: 113: Syntax error: Bad function name
tests/test_argo_tunnel.py
```

根因定位：

`tests/test_argo_tunnel.py` 第 69 行将外部命令 `rc-update` 声明成 Shell 函数：

```sh
rc-update() { :; }
```

POSIX Shell 函数名必须是合法标识符，不能包含连字符。`rc-update` 应通过临时 PATH 中的可执行 stub 模拟，而不是声明为函数。

## 2. Python 测试逐项执行

27 个 Python 测试逐项运行结果：

| 测试 | 结果 |
|---|---|
| `test_project.py` | PASS |
| `test_ports.py` | PASS |
| `test_http01.py` | PASS |
| `test_reload_hook.py` | PASS |
| `test_manual_cert.py` | PASS |
| `test_cf_credentials.py` | PASS |
| `test_acme_conf_rollback.py` | PASS |
| `test_acme_bootstrap.py` | PASS |
| `test_nat64_http01_diagnostics.py` | PASS |
| `test_naive.py` | PASS |
| `test_snell_v6.py` | PASS |
| `test_protocol_policy.py` | PASS |
| `test_node_ip_mode.py` | PASS |
| `test_cron_management.py` | PASS |
| `test_manager_lock.py` | PASS |
| `test_service_manager.py` | PASS |
| `test_web_installer_integrity.py` | PASS |
| `test_argo_tunnel.py` | FAIL（测试 harness 函数名错误） |
| `test_ip_subscription.py` | PASS |
| `test_warp_routing.py` | PASS |
| `test_domain_suffix_batch.py` | PASS |
| `test_domain_split_updater.py` | PASS |
| `test_tcp_tune.py` | PASS |
| `test_manager_update.py` | PASS |
| `test_core_update.py` | PASS |
| `test_wireproxy_backend.py` | PASS |
| `test_cf_diagnostics.py` | PASS |

汇总：**26 PASS / 1 FAIL / 0 TIMEOUT**。

另将 Argo 测试复制到临时测试文件，只把无效的 `rc-update()` 函数替换成临时 PATH 可执行 stub；修正后的临时 harness 运行通过：

```text
PASS: fixed and quick Argo input, service command, hostname registration, and state compatibility
```

这证明当前发现的是测试 harness 的 Shell 模拟方式问题；不能据此判定真实 Argo Tunnel 已连接 Cloudflare。

原始 `tests/test_argo_tunnel.py` 未修改。

## 3. Shell / JavaScript / 导出检查

| 检查 | 结果 |
|---|---|
| `sh -n sb-manager-debian-alpine.sh` | PASS |
| `sh -n scripts/install-manager-lock-hotfix.sh` | PASS |
| `dash -n sb-manager-debian-alpine.sh` | PASS |
| `busybox sh -n sb-manager-debian-alpine.sh` | PASS |
| `index.html` 内联 JavaScript `node --check` | PASS |
| `tests/test-node-export.sh` | PASS |

## 4. 版本和哈希检查

管理器 SHA-256：

```text
101384834ef9a9583c9b6014fee028d6ca4e9e883b5fb968e213b4ca7be1594c
```

- `release.json`：1.5.7，哈希一致；
- Shell 版本标记：1.5.7；
- `index.html`：1.5.7，`EXPECTED_VERSION` 一致；
- `index.html`：`EXPECTED_SHA256` 一致；
- `scripts/update-domain-split-hotfix.sh`：固定哈希一致；
- 网页固定 Raw 提交中的 Shell 文件与当前 Shell 哈希一致。

**结果：PASS（静态版本 / 哈希链路）。**

## 5. 真实环境测试状态

以下项目本次没有真实 VPS、云服务凭据或客户端设备环境，不能标记为通过：

- Debian / Ubuntu / Alpine 实机安装与升级；
- systemd / OpenRC 实机服务重启和崩溃恢复；
- 真实 Cloudflare 固定 / Quick Tunnel；
- 官方 WARP / WireProxy 真实出口；
- Clash / Mihomo、sing-box、v2rayN 实际导入；
- 八种协议真实客户端连接；
- TCP / UDP 实际转发、并发和长连接；
- RTT、丢包、抖动、下载 / 上传吞吐；
- sing-box CPU、内存、FD 和长期稳定性；
- 订阅证书续期后的自动重新加载。

## 6. 测试结论

项目的自动化测试基础较丰富，但总入口目前被一个测试 harness 语法问题阻断。修复该测试 stub 后，Argo 对应的模拟检查通过；其余 26 个 Python 测试逐项通过。

**不能将本报告解释为“所有功能已经真实环境验收通过”。** 下一阶段需要修复测试入口、补齐 BBR 与订阅服务生命周期测试，并安排真实 VPS / 客户端 / 网络基线验证。
