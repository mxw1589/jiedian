#!/usr/bin/env python3
"""Regression checks for Cloudflare diagnostics and WARP backend arbitration."""
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
shell = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")
html = (ROOT / "index.html").read_text(encoding="utf-8")

assert "# CF_DIAGNOSTICS=1" in shell
assert "# WARP_BACKEND_SELECTION=1" in shell

for marker in [
    "warp_proxy_listener_owner()",
    "warp_official_proxy_ready()",
    "warp_wireproxy_ready()",
    "warp_active_backend()",
    "warp_connect_and_verify()",
    "cf_http_probe()",
    "cf_trace_family()",
    "cf_warp_trace()",
    "cf_diagnose()",
    "cf_command()",
]:
    assert marker in shell, marker

assert "wireproxy_official_settings=$(warp-cli settings" in shell
assert "shared port owner is ambiguous" in shell

connect = shell[shell.index("warp_connect_and_verify() {"):shell.index("\nwarp_status() {")]
assert connect.index("warp_active_backend") < connect.index("warp_wireproxy_start_and_verify")
assert "检测到已运行且健康的 Cloudflare 官方 WARP Local Proxy" in connect
assert "warp_wireproxy_start_and_verify && return 0" in connect
assert connect.index('port_listening "$WARP_PROXY_PORT"') < connect.index("warp_wireproxy_start_and_verify")

installer = shell[shell.index("warp_wireproxy_install() {"):shell.index("\nwarp_official_install() {")]
assert installer.index("warp_official_proxy_ready") < installer.index("warp_wireproxy_start_and_verify restart")
assert 'systemctl disable --now "$WARP_WIREPROXY_SERVICE"' in installer

status = shell[shell.index("warp_status() {"):shell.index("\nwarp_wireproxy_configured() {")]
assert "warp_active_backend" in status
assert "Cloudflare 官方 WARP 客户端：未安装" in status

diag = shell[shell.index("cf_diagnose() {"):shell.index("\ncf_command() {")]
for token in [
    'curl "-$cf_family"', "cf_trace_family 4", "cf_trace_family 6",
    "challenges.cloudflare.com/turnstile/v0/api.js", "cf-mitigated:", "cf-ray:",
    "--socks5-hostname", "目标域名命中已启用的 WARP 后缀规则",
    "这不代表 VPS IP 永久失效",
]:
    assert token in shell, token

assert 'if [ "${1:-}" = warp ] || [ "${1:-}" = domain ] || [ "${1:-}" = cf ]; then' in shell
assert "cf) shift; cf_command \"$@\" ;;" in shell
assert "22. Cloudflare IP / Turnstile / WARP 验证诊断" in shell
assert "24)" in shell

assert "Cloudflare IP / Turnstile / WARP 验证诊断（v1.5.4）" in html
assert "sb-manager cf diagnose example.com" in html
assert "require_marker 'CF_DIAGNOSTICS=1'" in html
assert "require_marker 'WARP_BACKEND_SELECTION=1'" in html

subprocess.run(["sh", "-n", str(ROOT / "sb-manager-debian-alpine.sh")], check=True)
print("PASS: Cloudflare direct/WARP diagnostics, challenge header parsing, menu/CLI, and WARP backend conflict arbitration")
