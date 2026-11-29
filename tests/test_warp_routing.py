#!/usr/bin/env python3
"""Regression tests for WARP user-space WireGuard domain routing and CLI custom suffixes."""
from pathlib import Path
import json
import os
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")


def extract_block(start_marker, end_marker):
    start = SOURCE.index(start_marker)
    end = SOURCE.index(end_marker, start)
    return SOURCE[start:end]


# Verify CLI and menu markers exist
assert 'if [ "${1:-}" = warp ]; then' in SOURCE
assert '21. WARP 域名分流设置' in SOURCE
assert '21) manage_warp_menu ;;' in SOURCE

# Extract helpers + state + build_config + warp functions cleanly
trim_fn = extract_block("trim_value() {", "\nnormalize_tunnel_name()")
valid_domain_fn = extract_block("valid_domain() {", "\nvalid_cert_domain()")
state_fns = extract_block("save_state() {", "\nmigrate_legacy_argo()")
build_cfg_fn = extract_block("build_config() {", "\nnode_tag()")
warp_fns = extract_block("warp_reserved_to_json() {", "\nmenu() {")

with tempfile.TemporaryDirectory(prefix="jiedian-warp-test-") as td:
    base = Path(td)
    sb_stub = base / "sing-box"
    sb_stub.write_text(
        "#!/bin/sh\n"
        "if [ \"${1:-}\" = check ]; then\n"
        "  jq -e '.endpoints[0].type == \"wireguard\" or (.endpoints | not)' \"$3\" >/dev/null\n"
        "  exit $?\n"
        "fi\n"
        "exit 0\n",
        encoding="utf-8",
    )
    sb_stub.chmod(0o755)

    state_file = base / "manager.json"
    config_file = base / "config.json"

    harness = base / "warp-test.sh"
    harness.write_text(
        f"""#!/bin/sh
set -eu
APP_DIR={str(base)!r}
STATE_FILE={str(state_file)!r}
CONFIG_FILE={str(config_file)!r}
ARGO_TOKEN_FILE={str(base / "cloudflared.token")!r}
SB_BIN={str(sb_stub)!r}
SERVICE_KIND=openrc
PORT_HISTORY='{{}}'
ORIGIN_ADDR='203.0.113.10'
ORIGIN_IPV6=''
PREFERRED_IP=''
PREFERRED_IPV6=''
WS_SERVER=''
TLS_DOMAIN='example.test'
WS_HOST='example.test'
REALITY_SNI='www.bing.com'
ENABLE_ANYTLS=0
ENABLE_WS_TLS=0
ENABLE_WS_ARGO=0
ENABLE_VLESS_REALITY=1
ENABLE_NAIVE=0
ENABLE_ANYTLS_REALITY=0
ENABLE_SS2022=0
ENABLE_SNELL_V6=0
ANYTLS_PORT=''
WS_PORT=''
ARGO_PORT=''
ARGO_SERVER=''
ARGO_UUID=''
ARGO_PATH=''
ARGO_HOST=''
ARGO_TUNNEL_NAME=''
REALITY_PORT=24443
NAIVE_PORT=''
ANYREALITY_PORT=''
SS2022_PORT=''
SNELL_V6_PORT=''
ANYTLS_PASSWORD=''
WS_UUID=''
REALITY_UUID='11111111-1111-1111-1111-111111111111'
REALITY_PRIVATE='priv'
REALITY_PUBLIC='pub'
REALITY_SID='abcd'
NAIVE_USERNAME=''
NAIVE_PASSWORD=''
ANYREALITY_PASSWORD=''
ANYREALITY_PRIVATE=''
ANYREALITY_PUBLIC=''
ANYREALITY_SID=''
SS2022_PASSWORD=''
SS2022_METHOD='2022-blake3-aes-128-gcm'
SNELL_V6_PSK=''
SNELL_V6_MODE='default'
WS_PATH=''
CERT_FILE=''
KEY_FILE=''
CERT_MODE='none'
CF_ZONE_NAME=''
NODE_PREFIX=''
NODE_IP_MODE='dual'
WARP_ENABLED=0
WARP_PRIVATE_KEY='test-priv-key=='
WARP_IPV4='172.16.0.2/32'
WARP_IPV6='2606:4700:110:8a00::2/128'
WARP_PEER_PUBLIC_KEY='bmXOC+F1FxEMF9dyiK2H5/1SUtzH0JuVo51h2wPfgyo='
WARP_ENDPOINT='162.159.192.1'
WARP_ENDPOINT_PORT=2408
WARP_RESERVED='12,34,56'
WARP_MTU=1280
WARP_DOMAINS=''
PORT_HISTORY_FILTER='
  def usable_ports: if type == "object" then . else {{}} end;
  def active_ports: {{}};
'
msg() {{ :; }}
chown() {{ return 0; }}
warn() {{ printf '%s\\n' "$*" >&2; }}
err() {{ printf '%s\\n' "$*" >&2; exit 1; }}
ask_value() {{ REPLY=$2; }}
ipv6_kernel_enabled() {{ return 0; }}
service_restart() {{ return 0; }}
derive_runtime_needs() {{ :; }}
detect_service_manager() {{ SERVICE_KIND=openrc; return 0; }}
resolve_sing_box_binary() {{ printf '%s' "$SB_BIN"; }}

{trim_fn}
{valid_domain_fn}
{state_fns}
{build_cfg_fn}
{warp_fns}

# 1. Test domain suffix normalization & deduplication
norm=$(parse_warp_domain_inputs ".OpenAI.com, https://chat.chatgpt.com/foo" "openai.com" "claude.ai")
[ "$norm" = "openai.com,chat.chatgpt.com,claude.ai" ]

# 2. Test IP literal and invalid domain rejection
if parse_warp_domain_inputs "1.2.3.4" >/dev/null 2>&1; then
    echo "FAIL: IPv4 accepted as domain suffix" >&2
    exit 1
fi
if parse_warp_domain_inputs "bad domain!" >/dev/null 2>&1; then
    echo "FAIL: invalid domain accepted" >&2
    exit 1
fi

# 3. Test merge & remove
merged=$(merge_warp_domains "$norm" "netflix.com,openai.com")
[ "$merged" = "openai.com,chat.chatgpt.com,claude.ai,netflix.com" ]
removed=$(remove_warp_domains "$merged" "chat.chatgpt.com" "claude.ai")
[ "$removed" = "openai.com,netflix.com" ]

# 4. Disabled WARP should not emit endpoints or route
WARP_ENABLED=0
WARP_DOMAINS="$removed"
build_config
jq -e 'has("endpoints") | not' "$CONFIG_FILE" >/dev/null
jq -e 'has("route") | not' "$CONFIG_FILE" >/dev/null

# 5. Enabled WARP should emit user-space wireguard endpoint + route rules
WARP_ENABLED=1
build_config
jq -e '.endpoints[0].type == "wireguard" and .endpoints[0].tag == "warp-out" and (.endpoints[0] | has("system") | not)' "$CONFIG_FILE" >/dev/null
jq -e '.endpoints[0].peers[0].reserved == [12, 34, 56]' "$CONFIG_FILE" >/dev/null
jq -e '.route.rules[0].action == "sniff" and .route.rules[1].domain_suffix == ["netflix.com","openai.com"] and .route.rules[1].outbound == "warp-out" and .route.final == "direct"' "$CONFIG_FILE" >/dev/null

# 6. CLI warp subcommands (domains, add, remove, clear, disable, enable)
warp_cli domains "google.com,youtube.com" >/dev/null
load_state
[ "$WARP_DOMAINS" = "google.com,youtube.com" ]
warp_cli add "openai.com" "google.com" >/dev/null
load_state
[ "$WARP_DOMAINS" = "google.com,openai.com,youtube.com" ]
warp_cli remove "youtube.com" >/dev/null
load_state
[ "$WARP_DOMAINS" = "google.com,openai.com" ]
warp_cli disable >/dev/null
load_state
[ "$WARP_ENABLED" = 0 ]
warp_cli enable >/dev/null
load_state
[ "$WARP_ENABLED" = 1 ]
warp_cli clear >/dev/null
load_state
[ -z "$WARP_DOMAINS" ]
""",
        encoding="utf-8",
    )

    shells = ["/bin/sh"]
    for alt in ("dash", "busybox"):
        path = shutil.which(alt)
        if path:
            shells.append(path)

    for sh_bin in shells:
        cmd = [sh_bin, "sh", str(harness)] if Path(sh_bin).name == "busybox" else [sh_bin, str(harness)]
        subprocess.run(cmd, check=True)

    cfg = json.loads(config_file.read_text(encoding="utf-8"))
    assert cfg["endpoints"][0]["tag"] == "warp-out"
    assert cfg["route"]["final"] == "direct"

print("PASS: WARP user-space WireGuard routing, domain suffix normalization, and CLI subcommands under sh/dash/BusyBox ash")
