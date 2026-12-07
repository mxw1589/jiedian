#!/usr/bin/env python3
"""WARP WireGuard Endpoint profile parsing and global-route regression tests."""
import base64
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")

assert 'WARP_OUTBOUND_STATE_FILE="$APP_DIR/warp-outbound.json"' in SOURCE
assert 'type:"wireguard",tag:"warp-out"' in SOURCE
assert '.route.final = "warp-out"' in SOURCE
assert '.route.default_domain_resolver = {server:"warp-dns"}' in SOURCE
assert 'server:"1.1.1.1",server_port:853' in SOURCE
assert 'detour:"warp-out"' in SOURCE
assert 'warp outbound {enable|disable|status}' in SOURCE
assert 'sb-manager warp outbound disable' in SOURCE
assert 'WARP 全局出站与 WARP 域名分流目前互斥' in SOURCE
assert 'systemd' in SOURCE[SOURCE.index('warp_outbound_enable() {'):SOURCE.index('\nwarp_outbound_disable() {')]

# Exercise the real shell WGCF-profile parser with synthetic but correctly sized keys.
start = SOURCE.index("warp_profile_field() {")
end = SOURCE.index("\nwarp_outbound_status() {", start)
functions = SOURCE[start:end]
private_key = base64.b64encode(bytes(range(32))).decode()
public_key = base64.b64encode(bytes(range(32, 64))).decode()

with tempfile.TemporaryDirectory(prefix="jiedian-warp-outbound-") as td:
    root = Path(td)
    profile = root / "wgcf-profile.conf"
    profile.write_text(
        "[Interface]\n"
        f"PrivateKey = {private_key}\n"
        "Address = 172.16.0.2/32, 2606:4700:110:8d5b::2/128\n"
        "DNS = 1.1.1.1\nMTU = 1280\n\n"
        "[Peer]\n"
        f"PublicKey = {public_key}\n"
        "AllowedIPs = 0.0.0.0/0, ::/0\n"
        "Endpoint = 162.159.192.1:2408\n"
        "PersistentKeepalive = 25\n"
        "Reserved = [215, 69, 233]\n",
        encoding="utf-8",
    )
    harness = root / "profile-parser.sh"
    harness.write_text(
        "#!/bin/sh\nset -eu\n"
        "valid_ipv4_address(){ printf '%s\\n' \"$1\" | grep -Eq '^([0-9]{1,3}\\.){3}[0-9]{1,3}$'; }\n"
        "valid_ipv6_address(){ case \"$1\" in *:*) return 0;; *) return 1;; esac; }\n"
        f'WARP_WIREPROXY_DIR="{root}"\n'
        + functions
        + "\nwarp_profile_to_endpoint\nprintf '%s\\n' \"$WARP_ENDPOINT_JSON\"\n",
        encoding="utf-8",
    )
    endpoint = json.loads(subprocess.check_output(["sh", str(harness)], text=True))
    assert endpoint["type"] == "wireguard" and endpoint["tag"] == "warp-out"
    assert endpoint["private_key"] == private_key
    assert endpoint["address"] == ["172.16.0.2/32", "2606:4700:110:8d5b::2/128"]
    peer = endpoint["peers"][0]
    assert peer["address"] == "162.159.192.1" and peer["port"] == 2408
    assert peer["public_key"] == public_key
    assert peer["allowed_ips"] == ["0.0.0.0/0", "::/0"]
    assert peer["reserved"] == [215, 69, 233]
    assert peer["persistent_keepalive_interval"] == 25

    # A profile without Reserved uses the documented ArgosBX-compatible WARP fallback.
    profile.write_text(profile.read_text().replace("Reserved = [215, 69, 233]\n", ""), encoding="utf-8")
    fallback = json.loads(subprocess.check_output(["sh", str(harness)], text=True))
    assert fallback["peers"][0]["reserved"] == [215, 69, 233]

    # Invalid WireGuard key sizes are rejected instead of producing a broken config.
    profile.write_text(profile.read_text().replace(f"PrivateKey = {private_key}", "PrivateKey = invalid"), encoding="utf-8")
    failed = subprocess.run(["sh", str(harness)], text=True, capture_output=True)
    assert failed.returncode != 0, failed.stdout + failed.stderr

    # Verify the exact sing-box global route overlay used by build_config.
    base = root / "base.json"
    state = root / "warp-outbound.json"
    base.write_text(json.dumps({
        "dns": {"servers": [{"type": "local", "tag": "system-dns"}], "final": "system-dns"},
        "outbounds": [{"type": "direct", "tag": "direct"}],
        "route": {"final": "direct", "default_domain_resolver": {"server": "system-dns"}},
    }), encoding="utf-8")
    state.write_text(json.dumps({"enabled": True, "endpoint": endpoint}), encoding="utf-8")
    overlay = r'''
      .endpoints = ((.endpoints // []) | map(select(.tag != "warp-out")) + [$warp[0].endpoint])
      | .route = (.route // {})
      | .route.final = "warp-out"
      | .route.default_domain_resolver = {server:"warp-dns"}
      | .route.auto_detect_interface = true
      | .dns = {servers:[{type:"tls",tag:"warp-dns",server:"1.1.1.1",server_port:853,tls:{enabled:true,server_name:"cloudflare-dns.com"},detour:"warp-out"}],final:"warp-dns"}
    '''
    transformed = json.loads(subprocess.check_output(
        ["jq", "--slurpfile", "warp", str(state), overlay, str(base)], text=True
    ))
    assert transformed["route"]["final"] == "warp-out"
    assert transformed["route"]["default_domain_resolver"] == {"server": "warp-dns"}
    assert transformed["route"]["auto_detect_interface"] is True
    assert transformed["endpoints"][0]["tag"] == "warp-out"
    assert transformed["dns"]["final"] == "warp-dns"
    assert transformed["dns"]["servers"][0]["detour"] == "warp-out"

print("PASS: WGCF profile parser, WireGuard Endpoint fields, reserved-byte fallback, validation and global WARP route overlay")

# Exercise the real build_config function with global WARP enabled and disabled.
def extract_function(name, next_name):
    start = SOURCE.index(f"{name}() {{")
    end = SOURCE.index(f"\n{next_name}() {{", start)
    return SOURCE[start:end]

BUILD = extract_function("build_config", "node_tag")
with tempfile.TemporaryDirectory(prefix="jiedian-warp-build-config-") as td:
    root = Path(td)
    app = root / "app"
    app.mkdir(mode=0o750)
    config_path = root / "config.json"
    state_path = root / "manager.json"
    warp_state = root / "warp-outbound.json"
    warp_routing_state = root / "warp-routing.json"
    endpoint = {
        "type": "wireguard", "tag": "warp-out", "address": ["172.16.0.2/32"],
        "private_key": base64.b64encode(bytes(range(32))).decode(), "mtu": 1280,
        "peers": [{
            "address": "162.159.192.1", "port": 2408,
            "public_key": base64.b64encode(bytes(range(32, 64))).decode(),
            "allowed_ips": ["0.0.0.0/0", "::/0"], "reserved": [215, 69, 233],
            "persistent_keepalive_interval": 25,
        }],
    }
    warp_state.write_text(json.dumps({"enabled": True, "endpoint": endpoint}), encoding="utf-8")
    core_stub = root / "sing-box-stub"
    core_stub.write_text("#!/bin/sh\n[ \"$1\" = check ] && jq -e . \"$3\" >/dev/null\n", encoding="utf-8")
    core_stub.chmod(0o755)
    harness = root / "build-warp.sh"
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
ENABLE_TROJAN=0 ENABLE_ANYTLS=0 ENABLE_WS_TLS=0 ENABLE_WS_ARGO=0 ENABLE_SS2022=0 ENABLE_VLESS_REALITY=0 ENABLE_NAIVE=0 ENABLE_ANYTLS_REALITY=0 ENABLE_SNELL_V6=0 ENABLE_TUIC=0
TROJAN_PORT= TROJAN_PASSWORD= ANYTLS_PASSWORD= ANYTLS_PORT= WS_UUID= WS_PATH= WS_PORT= ARGO_PORT= ARGO_UUID= ARGO_PATH=
REALITY_UUID= REALITY_PRIVATE= REALITY_PUBLIC= REALITY_SID= REALITY_PORT= REALITY_SNI=
NAIVE_PORT= NAIVE_USERNAME= NAIVE_PASSWORD= ANYREALITY_PORT= ANYREALITY_PASSWORD= ANYREALITY_PRIVATE= ANYREALITY_PUBLIC= ANYREALITY_SID=
SS2022_PORT= SS2022_METHOD=2022-blake3-aes-128-gcm SS2022_PASSWORD=
SNELL_V6_PORT= SNELL_V6_PSK= SNELL_V6_MODE=default
TUIC_PORT= TUIC_UUID= TUIC_PASSWORD= TUIC_CONGESTION_CONTROL=bbr
TLS_DOMAIN= CERT_FILE= KEY_FILE= CERT_MODE=
ORIGIN_ADDR= ORIGIN_IPV6= NODE_PREFIX=Jiedian
WARP_STATE_FILE="{warp_routing_state}" WARP_OUTBOUND_STATE_FILE="{warp_state}" WARP_PROXY_PORT=40000
'''
    harness.write_text(prelude + BUILD + "\nbuild_config require-warp-outbound\n", encoding="utf-8")
    subprocess.run(["sh", str(harness)], check=True)
    config = json.loads(config_path.read_text(encoding="utf-8"))
    assert config["route"]["final"] == "warp-out"
    assert config["route"]["default_domain_resolver"] == {"server": "warp-dns"}
    assert config["route"]["auto_detect_interface"] is True
    assert config["endpoints"] == [endpoint]
    assert config["dns"]["final"] == "warp-dns"
    assert config["dns"]["servers"][0]["detour"] == "warp-out"

    # The production builder must fail closed if both global WARP and domain-suffix WARP are enabled.
    warp_routing_state.write_text(json.dumps({"enabled": True, "domain_suffixes": ["example.com"]}), encoding="utf-8")
    failed = subprocess.run(["sh", str(harness)], text=True, capture_output=True)
    assert failed.returncode != 0, failed.stdout + failed.stderr
    assert "互斥" in failed.stderr

print("PASS: actual build_config applies global WARP endpoint, WARP DNS detour, and mutual-exclusion guard")
