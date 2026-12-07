#!/usr/bin/env python3
"""CLI node wizard, all-protocol listener audit, and post-reboot Quick Tunnel recovery."""
from pathlib import Path
import json
import os
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")

assert '# PROJECT_VERSION=' + json.loads((ROOT / 'release.json').read_text())['version'] in SOURCE
assert 'add|create|wizard) shift 2; set -- add-nodes "$@"' in SOURCE
assert 'refresh) [ "$#" -eq 2 ] || err' in SOURCE
assert 'check) [ "$#" -eq 2 ] || err' in SOURCE
assert 'sb-manager nodes refresh' in SOURCE
assert 'sb-manager nodes check' in SOURCE
assert 'naive-copy)' in SOURCE
assert 'sb-manager nodes naive-copy' in SOURCE

refresh = SOURCE[SOURCE.index('refresh_argo_nodes() ('):SOURCE.index('\nsave_state() {', SOURCE.index('refresh_argo_nodes() ('))]
checker_start = SOURCE.index('check_protocol_listener() {')
checker_end = SOURCE.index('\nshow_install_results() (', checker_start)
checker = SOURCE[checker_start:checker_end]

with tempfile.TemporaryDirectory(prefix="jiedian-cli-argo-") as td:
    work = Path(td)
    fake_cf = work / "cloudflared"
    fake_cf.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
    fake_cf.chmod(0o755)
    harness = r'''
set -eu
msg() { printf '%s\n' "$*"; }
warn() { printf '%s\n' "$*" >&2; }
err() { printf 'ERROR:%s\n' "$*" >&2; exit 1; }
ENABLE_WS_ARGO=1
ARGO_MODE=quick
ARGO_PORT=25000
CLOUDFLARED_BIN="$PWD/cloudflared"
CLOUDFLARED_RUN=/fake/run
CLOUDFLARED_SERVICE=cloudflared-sb-tunnel
CLOUDFLARED_RUNTIME=/run/cloudflared-sb-tunnel
SERVICE_KIND=systemd
wait_for_singbox_tcp_listener() { [ "${LISTENER_READY:-yes}" = yes ]; }
create_cloudflared_service() { printf '%s\n' enabled >> create-calls; }
cloudflared_service_active() { [ "${TUNNEL_ACTIVE:-yes}" = yes ]; }
argo_quick_hostname() { [ -n "${TUNNEL_HOST:-}" ] || return 1; printf '%s\n' "$TUNNEL_HOST"; }
start_cloudflared_service() {
    printf '%s\n' start >> start-calls
    TUNNEL_ACTIVE=yes
    TUNNEL_HOST=registered-after-boot.trycloudflare.com
}
show_nodes() { printf 'show:%s\n' "$1" >> show-calls; }
'''
    script = work / "refresh.sh"
    script.write_text(harness + "\n" + refresh + r'''
# Healthy tunnel is reused; it is not needlessly restarted or assigned a new URL.
TUNNEL_ACTIVE=yes TUNNEL_HOST=already-registered.trycloudflare.com
refresh_argo_nodes
[ "$(cat create-calls)" = enabled ]
[ ! -e start-calls ]
grep -Fxq 'show:with-subscriptions' show-calls

# After reboot, a running-but-not-yet-registered connector is restarted and awaited.
: > create-calls
TUNNEL_ACTIVE=no TUNNEL_HOST=
refresh_argo_nodes
[ "$(cat start-calls)" = start ]
''', encoding="utf-8")
    # The refresh function runs in a subshell, so its startup writes are the durable test evidence.
    result = subprocess.run(["sh", str(script)], cwd=work, text=True, capture_output=True)
    assert result.returncode == 0, result.stdout + result.stderr
    assert "already-registered.trycloudflare.com" in result.stdout
    assert "registered-after-boot.trycloudflare.com" in result.stdout
    assert (work / "start-calls").read_text() == "start\n"
    assert (work / "show-calls").read_text().count("show:with-subscriptions") == 2

with tempfile.TemporaryDirectory(prefix="jiedian-cli-health-") as td:
    work = Path(td)
    fake_core = work / "sing-box"
    fake_core.write_text("#!/bin/sh\n[ \"$1\" = check ] && exit 0\nexit 1\n", encoding="utf-8")
    fake_core.chmod(0o755)
    harness = r'''
set -eu
msg() { printf '%s\n' "$*"; }
warn() { printf '%s\n' "$*" >&2; }
SB_BIN="$PWD/sing-box"
CONFIG_FILE="$PWD/config.json"
SERVICE_KIND=systemd
systemctl() { [ "$1 $2 $3" = 'is-active --quiet sing-box' ]; }
tcp_listener_present() { [ " ${MISSING_TCP:-} " != " $1 " ]; }
udp_listener_present() { [ "${UDP_READY:-yes}" = yes ] && [ "${MISSING_UDP:-}" != "$1" ] && { [ "$1" = 2022 ] || [ "$1" = 24453 ]; }; }
cloudflared_service_active() { [ "${TUNNEL_READY:-yes}" = yes ]; }
argo_quick_hostname() { [ "${TUNNEL_READY:-yes}" = yes ] && printf 'test.trycloudflare.com'; }
ENABLE_ANYTLS=1 ANYTLS_PORT=1001
ENABLE_WS_TLS=1 WS_PORT=1002
ENABLE_VLESS_REALITY=1 REALITY_PORT=1003
ENABLE_NAIVE=1 NAIVE_PORT=1004
ENABLE_ANYTLS_REALITY=1 ANYREALITY_PORT=1005
ENABLE_WS_ARGO=1 ARGO_MODE=quick ARGO_PORT=1006
ENABLE_SS2022=1 SS2022_PORT=2022
ENABLE_SNELL_V6=1 SNELL_V6_PORT=1008
ENABLE_TUIC=1 TUIC_PORT=24453
'''
    script = work / "check.sh"
    script.write_text(harness + "\n" + checker + r'''
check_installed_nodes
''', encoding="utf-8")
    result = subprocess.run(["sh", str(script)], cwd=work, text=True, capture_output=True)
    assert result.returncode == 0, result.stdout + result.stderr
    for label in ("AnyTLS", "VLESS WS TLS", "VLESS Reality", "NaiveProxy", "AnyTLS + Reality",
                  "Argo loopback WS", "Shadowsocks 2022 TCP", "Shadowsocks 2022 UDP", "Snell v6", "TUIC v5"):
        assert label in result.stdout, (label, result.stdout)

    failed = subprocess.run(["sh", str(script)], cwd=work, text=True, capture_output=True,
                            env=dict(os.environ, MISSING_TCP="1003"))
    assert failed.returncode != 0
    assert "VLESS Reality" in failed.stderr
    udp_failed = subprocess.run(["sh", str(script)], cwd=work, text=True, capture_output=True,
                                env=dict(os.environ, MISSING_UDP="24453"))
    assert udp_failed.returncode != 0 and "TUIC v5" in udp_failed.stderr, udp_failed.stdout + udp_failed.stderr

print("PASS: CLI wizard aliases, Quick Tunnel post-reboot recovery/reuse, and all-protocol TCP/UDP listener audit")
