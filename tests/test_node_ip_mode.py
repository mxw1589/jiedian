#!/usr/bin/env python3
from pathlib import Path
import json
import os
import subprocess
import tempfile
import shutil

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")
HTML = (ROOT / "index.html").read_text(encoding="utf-8")

assert "# WEB_NODE_IP_MODE=1" in SOURCE
assert "WEB_CONFIG_SCHEMA=12" in SOURCE
assert 'schema:13,protocol_policy:protocolPolicy,node_ip_mode:nodeIpMode' in HTML
assert 'let nodeIpMode="dual"' in HTML
assert 'id="nodeIpRequiredDual"' in HTML
assert 'require_dual_stack:requireDualStack' in HTML
assert "IPv4 公网入口 / 映射地址" in HTML and "NAT64 仅作为 IPv4 出站诊断" in HTML
assert all(f'id="{x}"' in HTML for x in ("nodeIpDual", "nodeIpV4", "nodeIpV6"))
assert 'node_ip_mode:$node_ip_mode' in SOURCE
assert 'node_ip_mode == "dual"' in SOURCE
assert 'node_ip_mode == "ipv4"' in SOURCE
assert 'node_ip_mode == "ipv6"' in SOURCE
assert "PSK：%s\\n'" in SOURCE
assert any(line.endswith(" " + chr(92)) and not line.endswith(chr(92) * 2) for line in SOURCE.splitlines() if "Snell v6 %s | 地址" in line)

def extract(name, next_name=None):
    start = SOURCE.index(f"{name}() {{")
    end = SOURCE.index("\n}\n", start) + 2
    return SOURCE[start:end]

# Explicit IP literals are filtered; DNS names remain domain endpoints.
HELPERS = "\n".join([
    extract("valid_ipv4_address", "valid_ipv6_literal"),
    extract("node_ip_mode_label", "node_mode_allows_ipv4"),
    extract("node_mode_allows_ipv4", "node_mode_allows_ipv6"),
    extract("node_mode_allows_ipv6", "node_address_allowed"),
    extract("node_address_allowed", "show_nodes"),
])
filter_body = "\n".join([
    "check() {",
    '  NODE_IP_MODE=$1; address=$2; expected=$3',
    '  if node_address_allowed "$address"; then actual=yes; else actual=no; fi',
    '  [ "$actual" = "$expected" ] || { echo "$NODE_IP_MODE $address expected $expected got $actual" >&2; exit 1; }',
    "}",
    'NODE_IP_MODE=dual',
    '[ "$(node_ip_mode_label)" = "IPv4 + IPv6 双栈" ]',
    'check dual 198.51.100.10 yes',
    'check dual 2001:db8::10 yes',
    'check dual proxy.example.test yes',
    'check dual "" no',
    'check ipv4 198.51.100.10 yes',
    'check ipv4 2001:db8::10 no',
    'check ipv4 proxy.example.test yes',
    'check ipv6 198.51.100.10 no',
    'check ipv6 2001:db8::10 yes',
    'check ipv6 proxy.example.test yes',
])
with tempfile.TemporaryDirectory(prefix="jiedian-node-family-filter-") as td:
    harness = Path(td) / "filter.sh"
    harness.write_text("#!/bin/sh\nset -eu\n" + HELPERS + "\n" + filter_body + "\n", encoding="utf-8")
    subprocess.run(["sh", str(harness)], check=True)
print("PASS: explicit IPv4 / IPv6 node filtering; domain endpoints remain domain names")

# Verify native routes independently from public listen addresses and NAT egress.
RESOLVE = extract("resolve_install_addresses", "resolve_install_domains")
NAIVE_RESOLVE = extract("naive_client_server_address", "write_naive_client_profile")
ORIGIN_HELPERS = "\n".join(extract(name) for name in (
    "valid_ipv4_address", "valid_ipv6_literal", "valid_ipv6_address",
    "native_route_source", "detect_origin_ip", "node_ip_mode_label",
    "node_mode_allows_ipv4", "node_mode_allows_ipv6", "node_ip_origin",
))
base_lines = [
    "#!/bin/sh", "set -eu",
    "err() { printf '%s\\n' \"$*\" >&2; exit 1; }",
    "warn() { :; }", "msg() { :; }", "first_public_subscription_ip() { return 0; }",
    'valid_main_address() { [ -n "$1" ] && case "$1" in *:*) return 1;; esac; }',
    "ipv6_kernel_enabled() { return 0; }",
    'detect_nat64_public_ipv4() { printf "%s\\n" 8.8.8.8; }',
    '''ip() {
        case "$*" in
          '-4 route get 1.1.1.1') [ -n "$ROUTE4" ] && printf '1.1.1.1 dev eth0 src %s\\n' "$ROUTE4" ;;
          '-6 route get 2606:4700:4700::1111') [ -n "$ROUTE6" ] && printf '2606:4700:4700::1111 dev eth0 src %s\\n' "$ROUTE6" ;;
          '-6 route get '*) [ -n "$ROUTE6" ] ;;
          '-4 -o addr show scope global') [ -n "$DETECT4" ] && printf '2: eth0 inet %s/24 scope global eth0\\n' "$DETECT4" ;;
          '-6 -o addr show scope global') [ -n "$DETECT6" ] && printf '2: eth0 inet6 %s/64 scope global\\n' "$DETECT6" ;;
        esac
    }''',
]
base = "\n".join(base_lines) + "\n" + ORIGIN_HELPERS + "\n"
with tempfile.TemporaryDirectory(prefix="jiedian-node-family-validation-") as td:
    harness = Path(td) / "resolve.sh"
    def run_resolve(mode, v4="", v6="", detect4="", detect6="", route4="", route6="", naive_only=False, strict=False, ws_only=False):
        vars_text = "\n".join([
            f"NEED_ORIGIN={int(not ws_only)}", f'NODE_IP_MODE="{mode}"',
            f"WEB_REQUIRE_DUAL_STACK={int(strict)}", "WS_USE_ORIGINS=0",
            f'ORIGIN_ADDR="{v4}"', f'ORIGIN_IPV6="{v6}"',
            f"ENABLE_ANYTLS={int(not naive_only and not ws_only)}", "ENABLE_VLESS_REALITY=0",
            f"ENABLE_NAIVE={int(naive_only)}",
            "ENABLE_ANYTLS_REALITY=0", "ENABLE_SS2022=0",
            "ENABLE_SNELL_V6=0", f"ENABLE_WS_TLS={int(ws_only)}", "ENABLE_WS_ARGO=0",
            'WS_SERVER=""', 'ARGO_SERVER=""',
            f'DETECT4="{detect4}"', f'DETECT6="{detect6}"',
            f'ROUTE4="{route4}"', f'ROUTE6="{route6}"',
        ])
        harness.write_bytes((base + vars_text + "\n" + NAIVE_RESOLVE + "\n" + RESOLVE +
                             '\nresolve_install_addresses\nprintf "%s %s %s\\n" "$NODE_IP_MODE" "$ORIGIN_ADDR" "$ORIGIN_IPV6"\n').encode())
        return subprocess.run(["sh", str(harness)], encoding="utf-8", capture_output=True)
    ipv4 = "80.80.80.10"
    ipv6 = "2a01:4f9:6b:4a8f:2b::a"
    dual = run_resolve("dual", detect4=ipv4, detect6=ipv6, route4=ipv4, route6=ipv6)
    assert dual.returncode == 0 and dual.stdout.strip() == f"dual {ipv4} {ipv6}", dual.stderr
    for route4 in ("", "100.64.0.20"):
        v6_only = run_resolve("dual", detect4=route4, detect6=ipv6, route4=route4, route6=ipv6)
        assert v6_only.returncode == 0 and v6_only.stdout.strip() == f"ipv6  {ipv6}", v6_only.stderr
    stale = run_resolve("dual", v4=ipv4, detect6=ipv6, route6=ipv6)
    assert stale.returncode == 0 and stale.stdout.split()[0] == "ipv6", stale.stderr
    # NAT VPS: public IPv4 is the ingress mapping; private route source is the
    # native IPv4 egress interface. Both are required before dual-stack is kept.
    nat_dual = run_resolve("dual", v4=ipv4, detect6=ipv6, route4="10.0.0.20", route6=ipv6)
    assert nat_dual.returncode == 0 and nat_dual.stdout.strip() == f"dual {ipv4} {ipv6}", nat_dual.stderr
    v4_only = run_resolve("dual", detect4=ipv4, route4=ipv4)
    assert v4_only.returncode == 0 and v4_only.stdout.strip() == f"ipv4 {ipv4}", v4_only.stderr
    assert run_resolve("ipv4", v4=ipv4, route4="10.0.0.20", naive_only=True).returncode == 0
    assert run_resolve("ipv6", v6=ipv6, route6=ipv6).returncode == 0
    assert run_resolve("ipv4", v4=ipv4, detect6=ipv6, route6=ipv6).returncode != 0
    assert run_resolve("ipv6", v4=ipv4, route4=ipv4).returncode != 0
    assert run_resolve("ipv4", v4="proxy.example.test", route4=ipv4, naive_only=True).returncode != 0
    assert run_resolve("dual", v4="proxy.example.test", v6=ipv6, route4=ipv4, route6=ipv6, naive_only=True).returncode == 0
    for ws_only in (False, True):
        strict_dual = run_resolve("dual", detect4=ipv4, detect6=ipv6,
                                  route4=ipv4, route6=ipv6, strict=True,
                                  ws_only=ws_only)
        assert strict_dual.returncode == 0, strict_dual.stderr
        assert strict_dual.stdout.strip() == f"dual {ipv4} {ipv6}"
        strict_missing = run_resolve("dual", detect6=ipv6, route6=ipv6,
                                     strict=True, ws_only=ws_only)
        assert strict_missing.returncode != 0 and "补齐 IPv4" in strict_missing.stderr
        strict_missing = run_resolve("dual", detect4=ipv4, route4=ipv4,
                                     strict=True, ws_only=ws_only)
        assert strict_missing.returncode != 0 and "补齐 IPv6" in strict_missing.stderr
print("PASS: true dual stack, IPv6-only fallback, IPv4-only fallback, and public NAT mappings")

if shutil.which("jq"):
    with tempfile.TemporaryDirectory(prefix="jiedian-node-family-server-") as td:
        root = Path(td)
        root.chmod(0o755)
        harness = root / "render.sh"
        harness.write_text("""set -eu
APP_DIR=.
CONFIG_FILE=./config.json
STATE_FILE=./manager.json
SB_BIN=./test-core
NODE_IP_MODE=$1
NEED_ORIGIN=1
ORIGIN_IPV6=2a01:4f9:6b:4a8f:2b::a
ENABLE_ANYTLS=0 ENABLE_WS_TLS=0 ENABLE_VLESS_REALITY=0 ENABLE_NAIVE=0 ENABLE_ANYTLS_REALITY=0 ENABLE_SNELL_V6=0 ENABLE_TUIC=0
ENABLE_WS_ARGO=1 ENABLE_SS2022=1
ANYTLS_PASSWORD= ANYTLS_PORT= WS_UUID= WS_PATH= WS_PORT= REALITY_SNI= REALITY_UUID= REALITY_PRIVATE= REALITY_SID= REALITY_PORT=
NAIVE_PORT= NAIVE_USERNAME= NAIVE_PASSWORD= ANYREALITY_PORT= ANYREALITY_PASSWORD= ANYREALITY_PRIVATE= ANYREALITY_SID=
SNELL_V6_PORT= SNELL_V6_PSK= SNELL_V6_MODE= TUIC_PORT= TUIC_UUID= TUIC_PASSWORD= TUIC_CONGESTION_CONTROL=bbr TLS_DOMAIN= CERT_FILE= KEY_FILE=
WARP_STATE_FILE=/no-warp-state WARP_OUTBOUND_STATE_FILE=/no-warp-outbound WARP_PROXY_PORT=40000
ARGO_PORT=12345 ARGO_UUID=test-id ARGO_PATH=/argo
SS2022_PORT=12346 SS2022_METHOD=2022-blake3-aes-128-gcm SS2022_PASSWORD=test-secret
ip() {
    [ "$1 $2 $3 $4" = '-4 route get 1.1.1.1' ] || return 1
    [ -n "$IPV4_ROUTE_SOURCE" ] || return 1
    printf '1.1.1.1 via 172.16.0.1 dev eth0 src %s\\n' "$IPV4_ROUTE_SOURCE"
}
chown() { :; }
ipv6_kernel_enabled() { :; }
service_restart() { :; }
save_state() { :; }
msg() { :; }
warn() { printf '%s\\n' "$*" >&2; }
""" + extract("native_route_source") + "\n" + extract("build_config") + "\nbuild_config\n", encoding="utf-8")
        core = root / "test-core"
        core.write_text("#!/bin/sh\nexec jq -e . \"$3\" >/dev/null\n", encoding="utf-8")
        core.chmod(0o700)
        for mode, ipv4_route, listener, strategy, rejected in (
            ("dual", "", "::", None, None),
            ("ipv4", "172.16.0.2", "0.0.0.0", "ipv4_only", "::/0"),
            ("ipv6", "", "::", "ipv6_only", "0.0.0.0/0"),
            ("ipv6", "172.16.0.2", "::", "prefer_ipv6", None),
        ):
            subprocess.run(["sh", str(harness), mode], cwd=root, check=True,
                           env={**os.environ, "IPV4_ROUTE_SOURCE": ipv4_route})
            config = json.loads((root / "config.json").read_text())
            assert {node["tag"]: node["listen"] for node in config["inbounds"]} == {
                "vless-ws-argo-in": "127.0.0.1", "ss2022-in": listener,
            }
            assert config["route"]["default_domain_resolver"].get("strategy") == strategy
            assert config["route"].get("rules") == ([{"ip_cidr": [rejected], "action": "reject"}] if rejected else None)
    print("PASS: IPv6-only node export mode permits NAT IPv4 egress when the system has an IPv4 route")

def profile_functions(kind):
    if kind == "snell":
        return (
            "\n".join([extract("write_snell_v6_client_profile"), extract("write_snell_v6_mihomo_profile")]),
            extract("write_snell_v6_client_json", "show_ss2022_node"),
            "snell-v6-client-primary.json", "snell-v6-client-ipv6.json", "snell",
            ["ENABLE_SNELL_V6=1", "SNELL_V6_PORT=23456",
             "SNELL_V6_PSK=0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef",
             "SNELL_V6_MODE=default"],
            "write_snell_v6_client_json"
        )
    return (
        extract("write_anyreality_client_profile", "write_anyreality_client_json"),
        extract("write_anyreality_client_json", "write_naive_client_profile"),
        "anytls-reality-client.json", "anytls-reality-client-ipv6.json", "anytls",
        ["ENABLE_ANYTLS_REALITY=1", "ANYREALITY_PORT=23457",
         'ANYREALITY_PASSWORD="secret-password"', 'REALITY_SNI="www.example.test"',
         'ANYREALITY_PUBLIC="public-key"', 'ANYREALITY_SID="abcd1234"'],
        "write_anyreality_client_json"
    )

def run_profile_writer(kind, mode):
    profile_fn, writer_fn, primary_name, secondary_name, out_type, extra, call = profile_functions(kind)
    with tempfile.TemporaryDirectory(prefix="jiedian-node-family-profile-") as td:
        app = Path(td) / "app"
        app.mkdir()
        vars_lines = [
            "#!/bin/sh", "set -eu", "chown() { return 0; }",
            f'APP_DIR="{app}"', f'NODE_IP_MODE="{mode}"',
            'ORIGIN_ADDR="198.51.100.10"', 'ORIGIN_IPV6="2001:db8::10"',
        ] + extra
        script = Path(td) / "writer.sh"
        script.write_text("\n".join(vars_lines) + "\n" + profile_fn + "\n" + writer_fn + "\n" + call + "\n", encoding="utf-8")
        subprocess.run(["sh", str(script)], check=True)
        primary_path = app / primary_name
        primary = json.loads(primary_path.read_text())
        outbound = primary if kind == "anyreality" else next(x for x in primary["outbounds"] if x["type"] == out_type)
        expected = "2001:db8::10" if mode == "ipv6" else "198.51.100.10"
        assert outbound["server"] == expected, (kind, mode, outbound["server"])
        secondary_path = app / secondary_name
        if mode == "dual":
            assert secondary_path.exists()
            secondary = json.loads(secondary_path.read_text())
            secondary_out = secondary if kind == "anyreality" else next(x for x in secondary["outbounds"] if x["type"] == out_type)
            assert secondary_out["server"] == "2001:db8::10"
        else:
            assert not secondary_path.exists()
        assert primary_path.stat().st_mode & 0o777 == 0o600
        if kind == "snell":
            profile = json.loads((app / "snell-v6-mihomo.yaml").read_text())
            hosts = ["198.51.100.10", "2001:db8::10"] if mode == "dual" else [expected]
            assert [proxy["server"] for proxy in profile["proxies"]] == hosts

if shutil.which("jq"):
    for mode in ("dual", "ipv4", "ipv6"):
        run_profile_writer("snell", mode)
    print("PASS: Snell v6 client JSON follows selected family")
    for mode in ("dual", "ipv4", "ipv6"):
        run_profile_writer("anyreality", mode)
    print("PASS: AnyTLS + Reality client JSON follows selected family")
else:
    print("SKIP: jq unavailable; client JSON profile tests skipped")


# Test explicit switching without touching the host network or services.
switcher = "\n".join(extract(name) for name in (
    "node_ip_origin", "node_ip_mode_label", "node_mode_allows_ipv4",
    "node_mode_allows_ipv6",
))
start = SOURCE.index("change_node_ip_mode() (")
switcher += "\n" + SOURCE[start:SOURCE.index("\n)\n", start) + 2]
switch_test = r"""
set -eu
load_state() { NODE_IP_MODE=ipv6; ORIGIN_ADDR=; ORIGIN_IPV6=2a01:4f9::10; ENABLE_WS_TLS=1; }
derive_runtime_needs() { NEED_ORIGIN=1; }
warn() { printf '%s\n' "$*" >&2; }
msg() { :; }
err() { warn "$*"; exit 1; }
native_route_source() {
    case "$1" in 4) printf '%s' "$ROUTE4";; 6) printf '%s' "$ROUTE6";; esac
}
detect_origin_ip() { [ "$1" != 4 ] || printf '%s' "$DETECT4"; }
valid_ipv4_address() { case "$1" in 80.80.80.10|81.81.81.10) return 0;; *) return 1;; esac; }
valid_ipv6_address() { [ "$1" = 2a01:4f9::10 ]; }
ipv6_kernel_enabled() { return 0; }
first_public_subscription_ip() { return 0; }
build_config() {
    [ "${FAIL_BUILD:-0}" = 0 ] || return 1
    printf '%s|%s|%s|%s\n' "$NODE_IP_MODE" "$ORIGIN_ADDR" "$ORIGIN_IPV6" "$WS_USE_ORIGINS"
}
show_nodes() { printf 'exported\n'; }
curl() {
    case "$*" in
        "-4 --noproxy * -fsS --connect-timeout 3 --max-time 5 https://api.ipify.org")
            [ -n "${EGRESS4:-}" ] && printf '%s\n' "$EGRESS4" ;;
        *) return 1 ;;
    esac
}
ask_value() { IFS= read -r REPLY || REPLY=$2; }

ROUTE4=80.80.80.10 ROUTE6=2a01:4f9::10 DETECT4=80.80.80.10
[ "$(change_node_ip_mode dual)" = "$(printf 'dual|80.80.80.10|2a01:4f9::10|1\nexported')" ]
[ "$(change_node_ip_mode ipv4)" = "$(printf 'ipv4|80.80.80.10|2a01:4f9::10|1\nexported')" ]
[ "$(change_node_ip_mode ipv6)" = "$(printf 'ipv6||2a01:4f9::10|1\nexported')" ]
printf '3\n' | change_node_ip_mode | grep -q 'dual|80.80.80.10|2a01:4f9::10|1'
ROUTE4=10.0.0.20 DETECT4=
[ "$(change_node_ip_mode dual 80.80.80.10 -)" = "$(printf 'dual|80.80.80.10|2a01:4f9::10|1\nexported')" ]
[ "$(EGRESS4=81.81.81.10 change_node_ip_mode dual auto </dev/null)" = "$(printf 'dual|81.81.81.10|2a01:4f9::10|1\nexported')" ]
[ "$(EGRESS4=81.81.81.10 change_node_ip_mode dual 80.80.80.10 </dev/null)" = "$(printf 'dual|80.80.80.10|2a01:4f9::10|1\nexported')" ]
[ "$(ROUTE4=80.80.80.10 change_node_ip_mode dual </dev/null)" = "$(printf 'dual|80.80.80.10|2a01:4f9::10|1\nexported')" ]
if EGRESS4=private change_node_ip_mode dual </dev/null; then exit 1; fi
if change_node_ip_mode dual </dev/null; then exit 1; fi
if change_node_ip_mode dual not-an-address </dev/null; then exit 1; fi
if FAIL_BUILD=1 change_node_ip_mode dual 80.80.80.10 -; then exit 1; fi
ROUTE4=
if change_node_ip_mode dual 80.80.80.10 -; then exit 1; fi
"""
result = subprocess.run(["sh", "-s"], input=switcher + "\n" + switch_test,
                        encoding="utf-8", capture_output=True)
assert result.returncode == 0, (result.stdout, result.stderr)
print("PASS: CLI family switching, automatic IPv4, manual NAT mapping, missing ingress, and build failure")

import runpy

installed_nodes = runpy.run_path(str(ROOT / "scripts/sb-subscription.py"))["installed_nodes"]
state = {
    "enabled_ws_tls": True,
    "ws_use_origins": True,
    "ws_server": "2a01:4f9::10",
    "origin_addr": "80.80.80.10",
    "origin_ipv6": "2a01:4f9::10",
    "tls_domain": "ws.example.test",
    "ws_port": 12345,
    "ws_uuid": "30dd5957-678f-424a-9c12-e1ff202d4512",
    "ws_path": "/ws",
}
for mode, expected in (
    ("dual", ["80.80.80.10", "2a01:4f9::10"]),
    ("ipv4", ["80.80.80.10"]),
    ("ipv6", ["2a01:4f9::10"]),
):
    state["node_ip_mode"] = mode
    assert [node["server"] for node in installed_nodes(state)] == expected
state["ws_use_origins"] = False
assert [node["server"] for node in installed_nodes(state)] == ["2a01:4f9::10"]
print("PASS: direct WS subscription exports selected origin families without duplicates")
