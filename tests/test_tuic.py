#!/usr/bin/env python3
"""TUIC v5 server config and share/subscription export regression tests."""
import json
from pathlib import Path
import runpy
import tempfile
import subprocess
from urllib.parse import parse_qs, unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")
SUB = runpy.run_path(str(ROOT / "scripts" / "sb-subscription.py"))

assert 'type:"tuic",tag:"tuic-in"' in SOURCE
assert 'listen_port:($tuic_port|tonumber)' in SOURCE
assert 'users:[{uuid:$tuic_uuid,password:$tuic_password}]' in SOURCE
assert 'congestion_control:$tuic_congestion_control' in SOURCE
assert 'zero_rtt_handshake:false' in SOURCE
assert 'heartbeat:"10s"' in SOURCE
assert 'alpn:["h3"]' in SOURCE
assert 'check_protocol_listener udp_listener_present \'TUIC v5\'' in SOURCE
assert 'sb-manager nodes tuic-copy' in SOURCE
assert 'UDP/QUIC' in SOURCE

UUID = "e66e4072-a95b-4e60-870f-2f862d5ef941"
PASSWORD = "pass@:/#?% &"
STATE = {
    "node_prefix": "Jiedian",
    "node_ip_mode": "dual",
    "origin_addr": "192.0.2.20",
    "origin_ipv6": "2001:db8::20",
    "tls_domain": "tls.example.com",
    "enabled_tuic": True,
    "tuic_port": 24453,
    "tuic_uuid": UUID,
    "tuic_password": PASSWORD,
    "tuic_congestion_control": "bbr",
}

nodes = SUB["installed_nodes"](STATE)
tuic_nodes = [node for node in nodes if node["type"] == "tuic"]
assert len(tuic_nodes) == 2
assert {node["server"] for node in tuic_nodes} == {"192.0.2.20", "2001:db8::20"}
for node in tuic_nodes:
    assert node["server_port"] == 24453
    assert node["uuid"] == UUID
    assert node["password"] == PASSWORD
    assert node["congestion_control"] == "bbr"
    assert node["udp_relay_mode"] == "native"
    assert node["zero_rtt_handshake"] is False
    assert node["tls"]["server_name"] == "tls.example.com"
    assert node["tls"]["alpn"] == ["h3"]
    assert "udp_over_stream" not in node

    uri = urlsplit(SUB["v2rayn_uri"](node))
    assert uri.scheme == "tuic"
    assert unquote(uri.username) == UUID
    assert unquote(uri.password) == PASSWORD
    assert uri.hostname == node["server"]
    assert uri.port == 24453
    query = parse_qs(uri.query)
    assert query["sni"] == ["tls.example.com"]
    assert query["alpn"] == ["h3"]
    assert query["congestion_control"] == ["bbr"]
    assert query["udp_relay_mode"] == ["native"]
    assert query["allow_insecure"] == ["0"]

sing_box = SUB["sing_box_config"](nodes)
assert len([node for node in sing_box["outbounds"] if node["type"] == "tuic"]) == 2
assert {tag for tag in sing_box["outbounds"][0]["outbounds"] if "tuic" in tag} == {node["tag"] for node in tuic_nodes}

plain = SUB["tuic_subscription"](nodes).decode()
assert len([line for line in plain.splitlines() if line.startswith("tuic://")]) == 2
assert "tls.example.com" in plain
assert SUB["FORMATS"]["tuic.txt"][2](nodes) == plain.encode()
tuic_only = json.loads(SUB["tuic_json"](nodes))
assert len([node for node in tuic_only["outbounds"] if node["type"] == "tuic"]) == 2
assert len([node for node in tuic_only["outbounds"] if node["type"] not in ("selector", "direct", "tuic")]) == 0

mihomo = SUB["mihomo_yaml"](nodes).decode()
assert '"type": "tuic"' in mihomo
assert '"congestion-controller": "bbr"' in mihomo
assert '"udp-relay-mode": "native"' in mihomo
legacy_clash = SUB["clash_yaml"](nodes)
assert legacy_clash is None or b'"type": "tuic"' not in legacy_clash

assert not any(node["type"] == "tuic" for node in SUB["installed_nodes"](dict(STATE, enabled_tuic=False)))
assert not any(node["type"] == "tuic" for node in SUB["installed_nodes"](dict(STATE, tuic_congestion_control="invalid")))
assert len([node for node in SUB["installed_nodes"](dict(STATE, tuic_port="24453")) if node["type"] == "tuic"]) == 2
assert not any(node["type"] == "tuic" for node in SUB["installed_nodes"](dict(STATE, tuic_uuid="not-a-uuid")))
assert not any(node["type"] == "tuic" for node in SUB["installed_nodes"](dict(STATE, tls_domain="bad domain")))

print("PASS: TUIC v5 inbound schema, UDP listener check, share URI, sing-box JSON, TUIC-only subscription and Mihomo export")

# Exercise the actual manager build_config function and state validator for TUIC.
def extract_function(name, next_name):
    start = SOURCE.index(f"{name}() {{")
    end = SOURCE.index(f"\n{next_name}() {{", start)
    return SOURCE[start:end]

BUILD = extract_function("build_config", "node_tag")
with tempfile.TemporaryDirectory(prefix="jiedian-tuic-server-config-") as td:
    root = Path(td)
    app = root / "app"
    app.mkdir(mode=0o750)
    config_path = root / "config.json"
    state_path = root / "manager.json"
    core_stub = root / "sing-box-stub"
    core_stub.write_text("#!/bin/sh\n[ \"$1\" = check ] && jq -e . \"$3\" >/dev/null\n", encoding="utf-8")
    core_stub.chmod(0o755)
    harness = root / "build-tuic.sh"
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
ENABLE_TROJAN=0 ENABLE_ANYTLS=0 ENABLE_WS_TLS=0 ENABLE_WS_ARGO=0 ENABLE_SS2022=0 ENABLE_VLESS_REALITY=0 ENABLE_NAIVE=0 ENABLE_ANYTLS_REALITY=0 ENABLE_SNELL_V6=0 ENABLE_TUIC=1
TROJAN_PORT= TROJAN_PASSWORD= ANYTLS_PASSWORD= ANYTLS_PORT= WS_UUID= WS_PATH= WS_PORT= ARGO_PORT= ARGO_UUID= ARGO_PATH=
REALITY_UUID= REALITY_PRIVATE= REALITY_PUBLIC= REALITY_SID= REALITY_PORT= REALITY_SNI=
NAIVE_PORT= NAIVE_USERNAME= NAIVE_PASSWORD= ANYREALITY_PORT= ANYREALITY_PASSWORD= ANYREALITY_PRIVATE= ANYREALITY_PUBLIC= ANYREALITY_SID=
SS2022_PORT= SS2022_METHOD=2022-blake3-aes-128-gcm SS2022_PASSWORD=
SNELL_V6_PORT= SNELL_V6_PSK= SNELL_V6_MODE=default
TUIC_PORT=24453 TUIC_UUID="{UUID}" TUIC_PASSWORD="{PASSWORD}" TUIC_CONGESTION_CONTROL=bbr
TLS_DOMAIN=tls.example.com CERT_FILE=/etc/sing-box/cert/fullchain.pem KEY_FILE=/etc/sing-box/cert/privkey.pem CERT_MODE=http01
ORIGIN_ADDR=192.0.2.20 ORIGIN_IPV6=2001:db8::20 NODE_PREFIX=Jiedian
WARP_STATE_FILE="{root}/no-warp-routing.json" WARP_OUTBOUND_STATE_FILE="{root}/no-warp-outbound.json" WARP_PROXY_PORT=40000
'''
    harness.write_text(prelude + BUILD + "\nbuild_config\n", encoding="utf-8")
    subprocess.run(["sh", str(harness)], check=True)
    server_config = json.loads(config_path.read_text(encoding="utf-8"))
    inbound = next(item for item in server_config["inbounds"] if item.get("type") == "tuic")
    assert inbound["tag"] == "tuic-in" and inbound["listen_port"] == 24453
    assert inbound["listen"] == "::"
    assert inbound["users"] == [{"uuid": UUID, "password": PASSWORD}]
    assert inbound["congestion_control"] == "bbr"
    assert inbound["zero_rtt_handshake"] is False and inbound["heartbeat"] == "10s"
    assert inbound["tls"]["alpn"] == ["h3"]
    assert inbound["tls"]["certificate_path"].endswith("fullchain.pem")
    assert inbound["tls"]["key_path"].endswith("privkey.pem")

VALIDATOR = extract_function("manager_state_is_valid", "capture_web_state")
with tempfile.TemporaryDirectory(prefix="jiedian-tuic-state-") as td:
    state_path = Path(td) / "manager.json"
    harness = Path(td) / "validate.sh"
    harness.write_text("#!/bin/sh\nSTATE_FILE=\"" + str(state_path) + "\"\n" + VALIDATOR + "\nmanager_state_is_valid\n", encoding="utf-8")
    valid_state = {
        "enabled_trojan": False, "enabled_anytls": False, "enabled_ws_tls": False,
        "enabled_ss2022": False, "enabled_ws_argo": False, "enabled_vless_reality": False,
        "enabled_naive": False, "enabled_anytls_reality": False, "enabled_snell_v6": False,
        "enabled_tuic": True, "tuic_uuid": UUID, "tuic_password": PASSWORD,
        "tuic_port": 24453, "tuic_congestion_control": "bbr",
        "origin_addr": "192.0.2.20", "tls_domain": "tls.example.com",
        "cert_file": "/etc/sing-box/cert/fullchain.pem", "key_file": "/etc/sing-box/cert/privkey.pem",
        "cert_mode": "http01",
    }
    state_path.write_text(json.dumps(valid_state), encoding="utf-8")
    subprocess.run(["sh", str(harness)], check=True)
    for bad in (dict(valid_state, tuic_port=70000), dict(valid_state, tuic_uuid=""),
                dict(valid_state, tuic_congestion_control="unsafe")):
        state_path.write_text(json.dumps(bad), encoding="utf-8")
        assert subprocess.run(["sh", str(harness)]).returncode != 0

print("PASS: actual TUIC server inbound generation and state validation")

# Exercise the built-in URI fallback with a hostname source and numeric-string port.
FALLBACK = extract_function("copy_tuic_nodes_fallback", "copy_naive_nodes")
with tempfile.TemporaryDirectory(prefix="jiedian-tuic-uri-fallback-") as td:
    root = Path(td)
    state_path = root / "manager.json"
    harness = root / "fallback.sh"
    fallback_state = dict(STATE, origin_addr="tuic.example.net", origin_ipv6="2001:db8::20",
                          node_ip_mode="dual", tuic_port="58884")
    state_path.write_text(json.dumps(fallback_state), encoding="utf-8")
    harness.write_text("#!/bin/sh\nset -eu\nwarn() { :; }\nSTATE_FILE=\"" + str(state_path) + "\"\n" + FALLBACK + "\ncopy_tuic_nodes_fallback\n", encoding="utf-8")
    result = subprocess.run(["sh", str(harness)], text=True, capture_output=True, check=True)
    uris = [urlsplit(line) for line in result.stdout.splitlines() if line.startswith("tuic://")]
    assert len(uris) == 2
    assert {uri.hostname for uri in uris} == {"tuic.example.net", "2001:db8::20"}
    assert all(uri.port == 58884 for uri in uris)
    assert all(parse_qs(uri.query)["congestion_control"] == ["bbr"] for uri in uris)
    assert all(parse_qs(uri.query)["sni"] == ["tls.example.com"] for uri in uris)

print("PASS: TUIC fallback accepts hostname/IPv6 origins, numeric-string UDP ports and BBR URI parameters")
