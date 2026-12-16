#!/usr/bin/env python3
"""Hysteria2 server config and share/subscription export regression tests."""
import json
from pathlib import Path
import runpy
import tempfile
import subprocess
from urllib.parse import parse_qs, unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")
SUB = runpy.run_path(str(ROOT / "scripts" / "sb-subscription.py"))

assert 'type:"hysteria2",tag:"hy2-in"' in SOURCE
assert 'listen_port:($hy2_port|tonumber)' in SOURCE
assert 'users:[{name:"primary",password:$hy2_password}]' in SOURCE
assert 'check_protocol_listener udp_listener_present \'Hysteria2\'' in SOURCE
assert 'sb-manager nodes hy2-copy' in SOURCE
assert 'WEB_HY2=1' in SOURCE

PASSWORD = "pass@:/#?% &"
STATE = {
    "node_prefix": "Jiedian",
    "node_ip_mode": "dual",
    "origin_addr": "192.0.2.20",
    "origin_ipv6": "2001:db8::20",
    "tls_domain": "tls.example.com",
    "enabled_hy2": True,
    "hy2_port": 24454,
    "hy2_password": PASSWORD,
}

nodes = SUB["installed_nodes"](STATE)
hy2_nodes = [node for node in nodes if node["type"] == "hysteria2"]
assert len(hy2_nodes) == 2
assert {node["server"] for node in hy2_nodes} == {"192.0.2.20", "2001:db8::20"}
for node in hy2_nodes:
    assert node["server_port"] == 24454
    assert node["password"] == PASSWORD
    assert node["tls"]["server_name"] == "tls.example.com"
    assert node["tls"]["alpn"] == ["h3"]

    uri = urlsplit(SUB["v2rayn_uri"](node))
    assert uri.scheme == "hysteria2"
    assert unquote(uri.username) == PASSWORD
    assert uri.hostname == node["server"]
    assert uri.port == 24454
    query = parse_qs(uri.query)
    assert query["sni"] == ["tls.example.com"]
    assert query["alpn"] == ["h3"]
    assert query["insecure"] == ["0"]

sing_box = SUB["sing_box_config"](nodes)
assert len([node for node in sing_box["outbounds"] if node["type"] == "hysteria2"]) == 2
assert {tag for tag in sing_box["outbounds"][0]["outbounds"] if "hy2" in tag} == {node["tag"] for node in hy2_nodes}

plain = SUB["hy2_subscription"](nodes).decode()
assert len([line for line in plain.splitlines() if line.startswith("hysteria2://")]) == 2
assert "tls.example.com" in plain
assert SUB["FORMATS"]["hy2.txt"][2](nodes) == plain.encode()
hy2_only = json.loads(SUB["hy2_json"](nodes))
assert len([node for node in hy2_only["outbounds"] if node["type"] == "hysteria2"]) == 2
assert len([node for node in hy2_only["outbounds"] if node["type"] not in ("selector", "direct", "hysteria2")]) == 0

mihomo = SUB["mihomo_yaml"](nodes).decode()
assert '"type": "hysteria2"' in mihomo
legacy_clash = SUB["clash_yaml"](nodes)
assert legacy_clash is None or b'"type": "hysteria2"' not in legacy_clash

assert not any(node["type"] == "hysteria2" for node in SUB["installed_nodes"](dict(STATE, enabled_hy2=False)))
assert not any(node["type"] == "hysteria2" for node in SUB["installed_nodes"](dict(STATE, hy2_password="")))

# DDNS origin support
ddns_nodes = SUB["installed_nodes"](dict(STATE, node_ip_mode="ipv4", origin_addr="ddns.example.com", origin_ipv6=""))
assert len(ddns_nodes) == 1 and ddns_nodes[0]["server"] == "ddns.example.com"

print("PASS: Hysteria2 inbound schema, UDP listener check, share URI, sing-box JSON, Hy2-only subscription and Mihomo export")

# Exercise the actual manager build_config function and state validator for Hysteria2.
def extract_function(name, next_name):
    start = SOURCE.index(f"{name}() {{")
    end = SOURCE.index(f"\n{next_name}() {{", start)
    return SOURCE[start:end]

BUILD = extract_function("build_config", "node_tag")
with tempfile.TemporaryDirectory(prefix="jiedian-hy2-server-config-") as td:
    root = Path(td)
    app = root / "app"
    app.mkdir(mode=0o750)
    config_path = root / "config.json"
    state_path = root / "manager.json"
    core_stub = root / "sing-box-stub"
    core_stub.write_text("#!/bin/sh\n[ \"$1\" = check ] && jq -e . \"$3\" >/dev/null\n", encoding="utf-8")
    core_stub.chmod(0o755)
    harness = root / "build-hy2.sh"
    prelude = f'''#!/bin/sh
set -eu
chown() {{ return 0; }}
service_restart() {{ return 0; }}
save_state() {{ return 0; }}
msg() {{ :; }}
warn() {{ printf "%s\\n" "$*" >&2; }}
err() {{ printf "%s\\n" "$*" >&2; exit 1; }}
ipv6_kernel_enabled() {{ return 0; }}
node_listen_addr() {{ printf '%s\\n' '::'; }}
native_route_source() {{ return 1; }}
APP_DIR="{app}"
CONFIG_FILE="{config_path}"
STATE_FILE="{state_path}"
SB_BIN="{core_stub}"
NODE_IP_MODE=dual
ENABLE_TROJAN=0 ENABLE_ANYTLS=0 ENABLE_WS_TLS=0 ENABLE_WS_ARGO=0 ENABLE_SS2022=0 ENABLE_VLESS_REALITY=0 ENABLE_NAIVE=0 ENABLE_ANYTLS_REALITY=0 ENABLE_SNELL_V6=0 ENABLE_TUIC=0 ENABLE_HY2=1
TROJAN_PORT= TROJAN_PASSWORD= ANYTLS_PASSWORD= ANYTLS_PORT= WS_UUID= WS_PATH= WS_PORT= ARGO_PORT= ARGO_UUID= ARGO_PATH=
REALITY_UUID= REALITY_PRIVATE= REALITY_PUBLIC= REALITY_SID= REALITY_PORT= REALITY_SNI=
NAIVE_PORT= NAIVE_USERNAME= NAIVE_PASSWORD= ANYREALITY_PORT= ANYREALITY_PASSWORD= ANYREALITY_PRIVATE= ANYREALITY_PUBLIC= ANYREALITY_SID=
SS2022_PORT= SS2022_METHOD=2022-blake3-aes-128-gcm SS2022_PASSWORD=
SNELL_V6_PORT= SNELL_V6_PSK= SNELL_V6_MODE=default
TUIC_PORT= TUIC_UUID= TUIC_PASSWORD= TUIC_CONGESTION_CONTROL=bbr
HY2_PORT=24454 HY2_PASSWORD="{PASSWORD}"
TLS_DOMAIN=tls.example.com CERT_FILE=/etc/sing-box/cert/fullchain.pem KEY_FILE=/etc/sing-box/cert/privkey.pem CERT_MODE=http01
ORIGIN_ADDR=192.0.2.20 ORIGIN_IPV6=2001:db8::20 NODE_PREFIX=Jiedian
WARP_STATE_FILE="{root}/no-warp-routing.json" WARP_OUTBOUND_STATE_FILE="{root}/no-warp-outbound.json" WARP_PROXY_PORT=40000
'''
    harness.write_text(prelude + BUILD + "\nbuild_config\n", encoding="utf-8")
    subprocess.run(["sh", str(harness)], check=True)
    server_config = json.loads(config_path.read_text(encoding="utf-8"))
    inbound = next(item for item in server_config["inbounds"] if item.get("type") == "hysteria2")
    assert inbound["tag"] == "hy2-in" and inbound["listen_port"] == 24454
    assert inbound["listen"] == "::"
    assert inbound["users"] == [{"name": "primary", "password": PASSWORD}]
    assert inbound["tls"]["alpn"] == ["h3"]
    assert inbound["tls"]["certificate_path"].endswith("fullchain.pem")
    assert inbound["tls"]["key_path"].endswith("privkey.pem")

VALIDATOR = extract_function("manager_state_is_valid", "capture_web_state")
with tempfile.TemporaryDirectory(prefix="jiedian-hy2-state-") as td:
    state_path = Path(td) / "manager.json"
    harness = Path(td) / "validate.sh"
    harness.write_text("#!/bin/sh\nSTATE_FILE=\"" + str(state_path) + "\"\n" + VALIDATOR + "\nmanager_state_is_valid\n", encoding="utf-8")
    valid_state = {
        "enabled_trojan": False, "enabled_anytls": False, "enabled_ws_tls": False,
        "enabled_ss2022": False, "enabled_ws_argo": False, "enabled_vless_reality": False,
        "enabled_naive": False, "enabled_anytls_reality": False, "enabled_snell_v6": False,
        "enabled_tuic": False, "enabled_hy2": True, "hy2_password": PASSWORD,
        "hy2_port": 24454,
        "origin_addr": "192.0.2.20", "tls_domain": "tls.example.com",
        "cert_file": "/etc/sing-box/cert/fullchain.pem", "key_file": "/etc/sing-box/cert/privkey.pem",
        "cert_mode": "http01",
    }
    state_path.write_text(json.dumps(valid_state), encoding="utf-8")
    subprocess.run(["sh", str(harness)], check=True)
    for bad in (dict(valid_state, hy2_port=70000), dict(valid_state, hy2_password=""),
                dict(valid_state, origin_addr="", origin_ipv6="")):
        state_path.write_text(json.dumps(bad), encoding="utf-8")
        assert subprocess.run(["sh", str(harness)]).returncode != 0

print("PASS: actual Hysteria2 server inbound generation and state validation")
