#!/usr/bin/env python3
"""Regression tests for VLESS WS TLS direct and Cloudflare Argo reachability."""
from pathlib import Path
import json
import os
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")


def extract(name, next_name=None):
    start = SOURCE.index(f"{name}() {{")
    if next_name:
        end = SOURCE.index(f"\n{next_name}() {{", start)
    else:
        end = SOURCE.index("\n}\n", start) + 2
    return SOURCE[start:end]


# The configured edge can use either address family independently of the VPS.
helpers = extract("ws_direct_node_addresses")
with tempfile.TemporaryDirectory(prefix="jiedian-ws-addresses-") as td:
    harness = Path(td) / "addresses.sh"
    body = """#!/bin/sh
set -eu
check() {
  expected=$1
  actual=$(ws_direct_node_addresses)
  [ "$actual" = "$expected" ] || { printf 'expected:\\n%s\\nactual:\\n%s\\n' "$expected" "$actual" >&2; exit 1; }
}
NODE_IP_MODE=ipv6
WS_SERVER=ws.example.test TLS_DOMAIN=ws.example.test ORIGIN_ADDR= ORIGIN_IPV6=2a01:4f9::10
check 'ws.example.test'
NODE_IP_MODE=dual
WS_SERVER=edge.example.test TLS_DOMAIN=ws.example.test ORIGIN_ADDR=198.51.100.10 ORIGIN_IPV6=2001:db8::10
check 'edge.example.test'
NODE_IP_MODE=ipv4
WS_SERVER=ws.example.test TLS_DOMAIN=ws.example.test ORIGIN_ADDR=198.51.100.10 ORIGIN_IPV6=2001:db8::10
check 'ws.example.test'
NODE_IP_MODE=ipv6
WS_SERVER=198.51.100.20
check '198.51.100.20'
NODE_IP_MODE=ipv4
WS_SERVER=2001:db8::20
check '2001:db8::20'
WS_SERVER=
check 'ws.example.test'
"""
    harness.write_text("#!/bin/sh\n" + helpers + "\n" + body, encoding="utf-8")
    subprocess.run(["sh", str(harness)], check=True)
print("PASS: multi-family preferred WS entry with separate native address filtering and no duplicate links")


# Exercise the real build_config function with a synthetic sing-box checker.
if subprocess.run(["sh", "-c", "command -v jq >/dev/null"], check=False).returncode == 0:
    build = extract("build_config")
    with tempfile.TemporaryDirectory(prefix="jiedian-ws-config-") as td:
        work = Path(td)
        (work / "test-core").write_text("#!/bin/sh\nexec jq -e . \"$3\" >/dev/null\n", encoding="utf-8")
        (work / "test-core").chmod(0o700)
        prelude = """#!/bin/sh
set -eu
APP_DIR=./app
mkdir -p "$APP_DIR"
chmod 0755 "$APP_DIR"
CONFIG_FILE=./config.json
STATE_FILE=./manager.json
SB_BIN=./test-core
NEED_ORIGIN=1
ORIGIN_IPV6=2a01:4f9::10
ORIGIN_ADDR=
TLS_DOMAIN=ws.example.test
CERT_FILE=/etc/sing-box/cert/fullchain.pem
KEY_FILE=/etc/sing-box/cert/privkey.pem
CERT_MODE=cloudflare
CF_ZONE_NAME=example.test
NODE_PREFIX=test
NODE_IP_MODE=$1
ENABLE_TROJAN=1 TROJAN_PORT=30443 TROJAN_PASSWORD=test-only
ENABLE_ANYTLS=0 ENABLE_WS_TLS=1 ENABLE_WS_ARGO=1 ENABLE_VLESS_REALITY=0 ENABLE_NAIVE=0 ENABLE_ANYTLS_REALITY=0 ENABLE_SS2022=0 ENABLE_SNELL_V6=0 ENABLE_TUIC=0
ANYTLS_PASSWORD= ANYTLS_PORT= WS_PORT=2053 WS_UUID=11111111-1111-4111-8111-111111111111 WS_PATH=/ws-test
REALITY_SNI= REALITY_UUID= REALITY_PRIVATE= REALITY_PUBLIC= REALITY_SID= REALITY_PORT=
NAIVE_PORT= NAIVE_USERNAME= NAIVE_PASSWORD= ANYREALITY_PORT= ANYREALITY_PASSWORD= ANYREALITY_PRIVATE= ANYREALITY_SID=
SS2022_PORT= SS2022_METHOD= SS2022_PASSWORD= SNELL_V6_PORT= SNELL_V6_PSK= SNELL_V6_MODE=default TUIC_PORT= TUIC_UUID= TUIC_PASSWORD= TUIC_CONGESTION_CONTROL=bbr
ARGO_PORT=25000 ARGO_UUID=22222222-2222-4222-8222-222222222222 ARGO_PATH=/argo-test
WARP_STATE_FILE=/no-warp-state WARP_OUTBOUND_STATE_FILE=/no-warp-outbound WARP_PROXY_PORT=40000
msg() { :; }
warn() { printf '%s\\n' "$*" >&2; }
chown() { :; }
service_restart() { :; }
save_state() { :; }
ipv6_kernel_enabled() { return 0; }
native_route_source() { :; }
cat() {
  if [ "${1:-}" = /proc/sys/net/ipv6/bindv6only ]; then printf '%s\\n' "${TEST_BINDV6ONLY:-0}";
  else command cat "$@"; fi
}
"""
        harness = work / "build.sh"
        harness.write_text(prelude + "\n" + build + "\nbuild_config\n", encoding="utf-8")
        for mode, bindv6only, expected_ws in (
            ("ipv6", "0", [("vless-ws-tls-in", "::", 2053)]),
            ("dual", "0", [("vless-ws-tls-in", "::", 2053)]),
            ("dual", "1", [("vless-ws-tls-in", "::", 2053)]),
            ("ipv4", "0", [("vless-ws-tls-in", "0.0.0.0", 2053)]),
        ):
            subprocess.run(["sh", str(harness), mode], cwd=work, env=dict(os.environ, TEST_BINDV6ONLY=bindv6only), check=True)
            cfg = json.loads((work / "config.json").read_text())
            ws = [(i["tag"], i["listen"], i["listen_port"]) for i in cfg["inbounds"] if i["tag"].startswith("vless-ws-tls-in")]
            assert ws == expected_ws, (mode, bindv6only, ws)
            assert all(i["tls"]["alpn"] == ["http/1.1"] for i in cfg["inbounds"]
                       if i["tag"].startswith("vless-ws-tls-in"))
            trojan = next(i for i in cfg["inbounds"] if i["type"] == "trojan")
            assert trojan["listen_port"] == 30443 and trojan["users"][0]["password"] == "test-only"
            assert trojan["tls"]["server_name"] == "ws.example.test"
            argo = next(i for i in cfg["inbounds"] if i["tag"] == "vless-ws-argo-in")
            assert argo["listen"] == "127.0.0.1" and argo["listen_port"] == 25000
            assert argo["transport"] == {"type": "ws", "path": "/argo-test"}
            if mode == "ipv6":
                assert cfg["route"]["default_domain_resolver"]["strategy"] == "ipv6_only"
                assert cfg["route"]["rules"] == [{"ip_cidr": ["0.0.0.0/0"], "action": "reject"}]
        print("PASS: WS TLS dual-stack uses one listener even with bindv6only=1, while Argo stays on loopback")


# Quick keeps HTTP/2 and fixed can fall back from QUIC to HTTP/2.
create = extract("create_cloudflared_service", "argo_quick_process_matches_port")
create = create.replace('"/etc/systemd/system/$CLOUDFLARED_SERVICE.service"', '"./cloudflared.service"')
create = create.replace('"/etc/init.d/$CLOUDFLARED_SERVICE"', '"./cloudflared-openrc"')
with tempfile.TemporaryDirectory(prefix="jiedian-argo-wrapper-") as td:
    work = Path(td)
    (work / "run").mkdir()
    (work / "config.json").write_text(json.dumps({"inbounds": [{"tag": "vless-ws-argo-in", "listen": "127.0.0.1", "listen_port": 25000}]}))
    bin_dir = work / "bin"
    bin_dir.mkdir()
    ip_stub = bin_dir / "ip"
    ip_stub.write_text("#!/bin/sh\ncase \"$*\" in '-4 route get 1.1.1.1') exit 1;; '-6 route get 2606:4700:4700::1111') exit 0;; esac\nexit 1\n")
    ip_stub.chmod(0o755)
    cf_stub = bin_dir / "cloudflared"
    cf_stub.write_text("#!/bin/sh\nprintf '%s\\n' \"$*\" > \"$CF_ARGS_FILE\"\n")
    cf_stub.chmod(0o755)
    harness = work / "service.sh"
    body = """#!/bin/sh
set -eu
chown() { :; }
systemctl() { :; }
PATH="$PWD/bin:$PATH"
export PATH
CLOUDFLARED_BIN="$PWD/bin/cloudflared"
CLOUDFLARED_RUN="$PWD/connector"
CLOUDFLARED_SERVICE=cloudflared-sb-tunnel
CLOUDFLARED_RUNTIME="$PWD/run"
CONFIG_FILE="$PWD/config.json"
ARGO_TOKEN_FILE="$PWD/token"
ARGO_MODE=quick
ARGO_PORT=25000
SERVICE_KIND=systemd
create_cloudflared_service
sh -n connector
CF_ARGS_FILE="$PWD/quick.args" ./connector
ARGO_MODE=fixed
printf token > token
create_cloudflared_service
sh -n connector
CF_ARGS_FILE="$PWD/fixed.args" ./connector
"""
    harness.write_text("#!/bin/sh\nset -eu\n" + create + "\n" + body, encoding="utf-8")
    env = dict(os.environ, PATH=f"{bin_dir}{os.pathsep}{os.environ.get('PATH','')}")
    subprocess.run(["sh", str(harness)], cwd=work, env=env, check=True)
    for name, protocol in (("quick.args", "http2"), ("fixed.args", "auto")):
        args = (work / name).read_text()
        assert "--edge-ip-version 6" in args, args
        assert f"--protocol {protocol}" in args, args
    print("PASS: IPv6-only cloudflared Edge selection, Quick HTTP/2, and fixed QUIC/HTTP2 fallback")


startup = extract("start_cloudflared_service", "cloudflared_service_active")
probe = extract("ws_probe_upgrade", "ws_public_upgrade")
restart = extract("restart_singbox_from_menu", "service_status")
with tempfile.TemporaryDirectory(prefix="jiedian-ws-probe-") as td:
    script = Path(td) / "test.sh"
    script.write_bytes((startup + "\n" + probe + "\n" + restart + r'''
set -eu
msg() { printf '%s\n' "$*"; }
warn() { printf '%s\n' "$*" >&2; }
curl() {
    case "$probe_result" in
        wrong-status) printf 'HTTP/1.1 404 Not Found\r\n\r\n'; return 0 ;;
        curl-error) printf 'curl: (7) failed at port 101\n' >&2; return 7 ;;
    esac
    printf 'HTTP/1.1 103 Early Hints\r\n\r\nHTTP/1.1 101 Switching Protocols\r\n'
    printf 'uPgRaDe: websocket\r\nConnection: upgrade\r\n'
    if [ "$probe_result" = complete ]; then
        printf 'sec-websocket-accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=\r\n'
    fi
    printf '\r\ncurl: (28) WebSocket remains open\nWS-Timing ::1 connect=0.01s\n'
    return 28
}
probe_result=complete
summary=$(ws_probe_upgrade 'local WS' 'https://ws.example.test/ws' 'ws.example.test')
case "$summary" in *'HTTP 101'*'::1 connect=0.01s') ;; *) exit 1 ;; esac
for probe_result in bad-accept wrong-status curl-error; do
    if ws_probe_upgrade 'local WS' 'https://ws.example.test/ws' 'ws.example.test'; then exit 1; fi
done

cloudflared_service_active() { [ "$tunnel_active" = yes ]; }
service_restart() { printf '%s\n' "${argo_installing:?}"; }
ENABLE_WS_ARGO=0 tunnel_active=no
[ "$(restart_singbox_from_menu)" = 0 ]
ENABLE_WS_ARGO=1 tunnel_active=yes
[ "$(restart_singbox_from_menu)" = 0 ]
tunnel_active=no
[ "$(restart_singbox_from_menu)" = 1 ]

ARGO_MODE=fixed SERVICE_KIND=systemd CLOUDFLARED_RUNTIME=.
ARGO_TOKEN_FILE=./token CLOUDFLARED_SERVICE=cloudflared
printf 'test token\n' > token
printf 'Registered tunnel connection (old)\n' > fixed.log
systemctl() { [ "$1 $2" = "restart cloudflared" ] && [ ! -e fixed.log ]; }
sleep() {
    [ "$tunnel_wait" = 0 ] || exit 2
    printf 'Registered tunnel connection (new)\n' > fixed.log
}
start_cloudflared_service
[ "$tunnel_wait" = 1 ]
''').encode())
    subprocess.run(["sh", script.name], cwd=td, check=True, capture_output=True)
print("PASS: valid WebSocket response headers, stale Argo registration rejection, and stable restart behavior")

assert "WEB_WS_TLS_ARGO_CONNECTIVITY=1" in SOURCE
assert "sb-manager ws-check" in SOURCE
print("PASS: manager includes read-only ws-check diagnostics and installation feature marker")
