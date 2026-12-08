#!/usr/bin/env python3
"""Regression tests for preserve-vs-replace existing protocol policy."""
from pathlib import Path
import json
import runpy
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
HTML = (ROOT / "index.html").read_text(encoding="utf-8")
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")
INSTALLED_NODES = runpy.run_path(str(ROOT / "scripts/sb-subscription.py"))["installed_nodes"]

assert 'id="keepOldProtocols"' in HTML
assert 'id="replaceOldProtocols"' in HTML
assert 'let protocolPolicy="preserve"' in HTML
assert 'schema:12,protocol_policy:protocolPolicy' in HTML
assert "WEB_PROTOCOL_POLICY=1" in SOURCE
assert "manual) CERT_MODE=manual" in SOURCE
assert '.protocol_policy == "preserve" or .protocol_policy == "replace"' in SOURCE
assert '保留以前的协议（默认）' in HTML and '覆盖安装' in HTML

start = SOURCE.index("apply_web_protocol_policy() {")
end = SOURCE.index("\n}\n\nrestore_web_file()", start) + 2
FUNCTION = SOURCE[start:end]

def run_policy(policy, requested, tls_domain="", reality_sni=""):
    with tempfile.TemporaryDirectory(prefix="jiedian-protocol-policy-") as td:
        harness = Path(td) / "policy.sh"
        variables = f'''#!/bin/sh
set -eu
err() {{ printf '%s\\n' "$*" >&2; exit 1; }}
web_protocol_sync=1
web_protocol_policy="{policy}"
web_old_enable_anytls=1
web_old_enable_ws=0
web_old_enable_argo=1
web_old_enable_ss2022=1
web_old_enable_reality=1
web_old_enable_naive=0
web_old_enable_anyreality=0
web_old_enable_snell_v6=1
web_old_enable_tuic=1
web_old_tuic_congestion_control="cubic"
PREVIOUS_TUIC_PORT=24453
TUIC_PORT=""
TUIC_CONGESTION_CONTROL=bbr
web_old_origin_addr="198.51.100.10"
web_old_origin_ipv6="2001:db8::10"
web_old_tls_domain="old.example.com"
web_old_cert_mode="standalone"
web_old_cf_zone_name="example.com"
web_old_cf_token="old-cf-token"
web_old_cf_zone_id="0123456789abcdef0123456789abcdef"
web_old_argo_host="argo.example.com"
web_old_argo_server="argo.example.com"
web_old_argo_tunnel_name="old tunnel"
web_old_argo_token="old-argo-token"
web_old_reality_sni="old-reality.example.com"
web_old_snell_v6_mode="unshaped"
web_old_node_prefix="OLD"
ENABLE_ANYTLS={requested.get("anytls",0)}
ENABLE_WS_TLS={requested.get("ws",0)}
ENABLE_WS_ARGO={requested.get("argo",0)}
ENABLE_SS2022={requested.get("ss2022",0)}
ENABLE_VLESS_REALITY={requested.get("reality",0)}
ENABLE_NAIVE={requested.get("naive",0)}
ENABLE_ANYTLS_REALITY={requested.get("anyreality",0)}
ENABLE_SNELL_V6={requested.get("snell",0)}
ENABLE_TUIC={requested.get("tuic",0)}
ORIGIN_ADDR=""
ORIGIN_IPV6=""
TLS_DOMAIN={json.dumps(tls_domain)}
REALITY_SNI={json.dumps(reality_sni)}
cert_mode="none"
CF_ZONE_NAME=""
cf_token=""
zone_id=""
ARGO_HOST=""
ARGO_SERVER=""
ARGO_TUNNEL_NAME=""
ARGO_TOKEN=""
SNELL_V6_MODE="default"
NODE_PREFIX=""
'''
        harness.write_text(variables + FUNCTION + '''
apply_web_protocol_policy
printf '%s\\n' "$ENABLE_ANYTLS|$ENABLE_WS_TLS|$ENABLE_WS_ARGO|$ENABLE_SS2022|$ENABLE_VLESS_REALITY|$ENABLE_NAIVE|$ENABLE_ANYTLS_REALITY|$ENABLE_SNELL_V6|$ENABLE_TUIC"
printf '%s\\n' "$TLS_DOMAIN|$cert_mode|$CF_ZONE_NAME|$cf_token|$zone_id"
printf '%s\\n' "$ARGO_HOST|$ARGO_SERVER|$ARGO_TUNNEL_NAME|$ARGO_TOKEN"
printf '%s\\n' "$REALITY_SNI|$SNELL_V6_MODE|$ORIGIN_ADDR|$ORIGIN_IPV6|$NODE_PREFIX|$TUIC_PORT|$TUIC_CONGESTION_CONTROL"
''', encoding="utf-8")
        return subprocess.run(["sh", str(harness)], text=True, capture_output=True)

all_off = {"anytls":0,"ws":0,"argo":0,"ss2022":0,"reality":0,"naive":0,"anyreality":0,"snell":0,"tuic":0}
preserved = run_policy("preserve", all_off)
assert preserved.returncode == 0, preserved.stderr
lines = preserved.stdout.splitlines()
assert lines[0] == "1|0|1|1|1|0|0|1|1", lines[0]
assert lines[1] == "old.example.com|http01|example.com|old-cf-token|0123456789abcdef0123456789abcdef", lines[1]
assert lines[2] == "argo.example.com|argo.example.com|old tunnel|old-argo-token", lines[2]
assert lines[3] == "old-reality.example.com|unshaped|198.51.100.10|2001:db8::10|OLD|24453|cubic", lines[3]

replaced = run_policy("replace", all_off)
assert replaced.returncode == 0, replaced.stderr
assert replaced.stdout.splitlines()[0] == "0|0|0|0|0|0|0|0|0"

bad_tls = run_policy("preserve", all_off, tls_domain="new.example.com")
assert bad_tls.returncode != 0
assert "共用原证书域名" in bad_tls.stderr

bad_reality = run_policy("preserve", all_off, reality_sni="new-reality.example.com")
assert bad_reality.returncode != 0
assert "共享 SNI" in bad_reality.stderr

print("PASS: preserve mode unions old protocols and restores shared credentials/settings")
print("PASS: replace mode leaves the requested protocol set unchanged")
print("PASS: unsafe shared TLS-domain and Reality-SNI changes are rejected")

with tempfile.TemporaryDirectory(prefix="jiedian-web-replace-") as td:
    root = Path(td)
    app = root / "state"
    app.mkdir()
    state = app / "manager.json"
    active_config = app / "config.json"
    cf_token = app / "cloudflare.token"
    cf_zone = app / "cloudflare-zone-id"
    argo_token = app / "cloudflared.token"
    old_state = {
        "enabled_anytls": False, "enabled_ws_tls": True, "enabled_ws_argo": True,
        "enabled_vless_reality": False, "enabled_naive": True,
        "naive_port": 18443, "naive_username": "existing-user", "naive_password": "existing-pass",
        "enabled_anytls_reality": False, "enabled_ss2022": False, "enabled_snell_v6": True,
        "tls_domain": "old.example.com", "ws_server": "proxy.old.example.com",
        "ws_host": "host.old.example.com", "ws_port": 2083, "ws_uuid": "old-ws-id",
        "ws_path": "/old-ws", "cert_mode": "cloudflare", "cf_zone_name": "example.com",
        "cert_file": "./state/cert/old.pem", "key_file": "./state/cert/old.key",
        "argo_mode": "fixed", "argo_host": "tunnel.old.example.com",
        "argo_server": "edge.old.example.com", "argo_tunnel_name": "old tunnel",
        "argo_port": 15080, "argo_uuid": "old-argo-id", "argo_path": "/old-argo",
        "snell_v6_port": 17080, "snell_v6_mode": "unshaped", "snell_v6_psk": "old-snell-psk",
        "enabled_tuic": True, "tuic_port": 24453, "tuic_uuid": "old-tuic-uuid", "tuic_password": "old-tuic-pass", "tuic_congestion_control": "cubic",
        "node_prefix": "OLD", "node_ip_mode": "dual", "origin_addr": "198.51.100.10",
        "origin_ipv6": "2001:db8::10",
    }
    harness = root / "replace.sh"
    harness.write_bytes((SOURCE.rsplit('\nmain "$@"', 1)[0] + '''
APP_DIR=./state
STATE_FILE="$APP_DIR/manager.json"
CONFIG_FILE="$APP_DIR/config.json"
CERT_DIR="$APP_DIR/cert"
CF_TOKEN_FILE="$APP_DIR/cloudflare.token"
CF_ZONE_ID_FILE="$APP_DIR/cloudflare-zone-id"
ARGO_TOKEN_FILE="$APP_DIR/cloudflared.token"
WARP_STATE_FILE=""
WARP_OUTBOUND_STATE_FILE=""
SB_BIN=check_generated_core
check_generated_core() { test "$1" = check && jq -e '.inbounds | length > 0' "$3" >/dev/null; }
need_root() { :; }
install_dependencies_and_core() { :; }
ensure_service_account() { :; }
enable_bbr() { :; }
create_service() { :; }
setup_reload_hook() { :; }
issue_http_cert() { :; }
ipv6_kernel_enabled() { return 1; }
native_route_source() { if [ "$1" = 4 ]; then printf '%s\\n' 10.0.0.2; fi; }
detect_origin_ip() { :; }
manual_port_available() { :; }
pick_random_ws_port() { printf '%s\\n' 2087; }
chown() { :; }
install_cloudflared() { :; }
create_cloudflared_service() { :; }
argo_connection_info() { :; }
show_install_results() { :; }
write_argo_token_file() { printf '%s\\n' "$1" > "$ARGO_TOKEN_FILE"; }
remove_cloudflared_local_service() { rm -f "$ARGO_TOKEN_FILE"; }
service_restart() { :; }
apply_existing_install() { printf '%s\\n' overlay > install-mode; "$@"; }
install_web_config ./web.json
''').encode("utf-8"))

    def overwrite(protocols, **options):
        state.write_text(json.dumps(old_state), encoding="utf-8")
        cf_token.write_text("old-dns-token", encoding="utf-8")
        cf_zone.write_text("old-zone", encoding="utf-8")
        argo_token.write_text("eyJ" + "a" * 40, encoding="utf-8")
        config = {
            "schema": 12,
            "protocol_policy": "replace",
            "node_ip_mode": "ipv4",
            "protocols": {**dict.fromkeys(
                ["anytls", "ws_tls", "ws_argo", "vless_reality", "naive",
                 "anytls_reality", "ss2022", "snell_v6", "tuic"], False
            ), **protocols},
            "ports": {},
            "tuic_congestion_control": "bbr",
            **options,
        }
        (root / "web.json").write_text(json.dumps(config), encoding="utf-8")
        result = subprocess.run(
            ["sh", harness.name], cwd=root, encoding="utf-8", capture_output=True
        )
        assert result.returncode == 0, result.stdout + result.stderr
        assert (root / "install-mode").read_text(encoding="utf-8").strip() == "overlay"
        return json.loads(state.read_text(encoding="utf-8"))

    updated = overwrite(
        {"ws_tls": True, "ws_argo": True},
        cert_mode="http01", tls_domain="new.example.com", argo_mode="fixed",
        argo_host="tunnel.new.example.com", argo_token="eyJ" + "b" * 40,
        ports={"ws_argo": "15081"}, ws_server="", ws_host="", argo_server="",
    )
    assert updated["tls_domain"] == "new.example.com"
    assert updated["ws_server"] == updated["ws_host"] == "new.example.com"
    assert updated["argo_server"] == "tunnel.new.example.com"
    assert updated["ws_port"] == 2087 and updated["argo_port"] == 15081
    assert updated["ws_uuid"] == "old-ws-id" and updated["argo_uuid"] == "old-argo-id"
    assert updated["node_prefix"] == "" and updated["node_ip_mode"] == "ipv4"
    assert updated["enabled_snell_v6"] is False and updated["snell_v6_psk"] == ""
    assert argo_token.read_text(encoding="utf-8").strip() == "eyJ" + "b" * 40
    assert not cf_token.exists() and not cf_zone.exists()

    updated = overwrite(
        {"tuic": True}, cert_mode="http01", tls_domain="tuic.new.example.com",
        origin_ipv4="198.51.100.12", ports={"tuic": "24454"}, tuic_congestion_control="bbr",
    )
    assert updated["enabled_tuic"] is True and updated["tuic_port"] == 24454
    assert updated["tuic_uuid"] == "old-tuic-uuid" and updated["tuic_password"] == "old-tuic-pass"
    updated = overwrite(
        {"snell_v6": True}, cert_mode="none", origin_ipv4="198.51.100.12",
        ports={"snell_v6": "17080"}, snell_v6_mode="default",
    )
    assert updated["enabled_ws_tls"] is False and updated["enabled_ws_argo"] is False
    assert updated["tls_domain"] == updated["cert_file"] == updated["key_file"] == ""
    assert updated["snell_v6_psk"] == "old-snell-psk" and updated["snell_v6_mode"] == "default"
    assert updated["origin_addr"] == "198.51.100.12" and updated["origin_ipv6"] == ""
    assert not cf_token.exists() and not cf_zone.exists() and not argo_token.exists()

    updated = overwrite(
        {"naive": True}, cert_mode="http01", tls_domain="new.example.com",
        origin_ipv4="198.51.100.12", ports={"naive": "18444"},
    )
    assert [(i["tag"], i["listen_port"]) for i in json.loads(active_config.read_text())["inbounds"]] == [
        ("naive-in", 18444),
    ]
    assert [(n["type"], n["server"], n["server_port"]) for n in INSTALLED_NODES(updated)] == [
        ("naive", "198.51.100.12", 18444),
    ]

print("PASS: web overwrite takes new parameters, applies defaults, reallocates blank ports and clears removed credentials")
