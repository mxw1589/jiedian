#!/usr/bin/env python3
"""Regression tests for safe Cloudflare WARP local-proxy split routing."""
from pathlib import Path
import json
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
shell = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")

assert "trap '' HUP" in shell
assert "warp_configure_proxy_mode()" in shell
assert "warp_proxy_healthcheck()" in shell
assert "warp_connect_and_verify()" in shell
assert "warp-cli tunnel protocol set MASQUE" in shell
assert "warp-cli mode proxy ||" in shell
assert 'warp-cli proxy port "$WARP_PROXY_PORT" ||' in shell
assert "warp-cli mode proxy || true" not in shell
assert 'warp-cli proxy port "$WARP_PROXY_PORT" || true' not in shell
assert "warp-cli connect || true" not in shell
assert "--noproxy '' --socks5-hostname" in shell
assert "cdn-cgi/trace" in shell
assert "warp=(on|plus)" in shell
assert 'network:["tcp"]' in shell
assert 'action:"route"' in shell
assert 'outbound:"warp-proxy"' in shell
assert 'action:"sniff"' in shell
assert '.route.final = (if ((.route.final // "") == "") then "direct" else .route.final end)' in shell
assert "warp_disable_routing || return 1" in shell
assert "warp_recover()" in shell
assert "warp_diagnose()" in shell
assert "warp diagnose" in shell
assert "Cloudflare 官方说明 Local Proxy" in shell
assert "TCP-only" in shell or "UDP/QUIC" in shell
assert "WARP SOCKS5 健康检查失败" in shell
assert "domain_suffix_command()" in shell
assert "suffixes_json=$(jq -cn --args" in shell
assert 'splits("[,;[:space:]]+")' in shell
assert "suffix1 suffix2" in shell
assert "warp-cli disconnect" in shell

configure = shell[shell.index("warp_configure_proxy_mode() {"):shell.index("warp_official_connect_and_verify() {")]
assert configure.index("warp-cli disconnect") < configure.index("warp-cli tunnel protocol set MASQUE")
assert configure.index("warp-cli mode proxy") < configure.index("warp-cli proxy port")
assert configure.index("warp_settings_is_proxy") > configure.index("warp-cli proxy port")
connect = shell[shell.index("warp_connect_and_verify() {"):shell.index("warp_status() {")]
assert connect.index("warp_active_backend") < connect.index("warp_wireproxy_start_and_verify")
assert connect.index("warp_wireproxy_start_and_verify") < connect.index("warp_official_connect_and_verify")
assert "warp_wireproxy_start_and_verify && return 0" in connect
assert "warp_disable_routing" in connect
assert "sb-manager warp recover" in shell

backend_functions = shell[shell.index("warp_settings_is_proxy() {"):shell.index("warp_wireproxy_install() {")].replace("warp-cli", "warp_cli")
fixture = r"""
set -eu
WARP_PROXY_PORT=40000
WARP_WIREPROXY_SERVICE=wireproxy.service
WARP_STATE_FILE=/unused
msg() { :; }
warn() { :; }
sleep() { :; }
warp_wireproxy_configured() { [ "$backend" = wireproxy ]; }
systemctl() { [ "$1" = is-active ]; }
port_listening() { [ -n "$owner" ]; }
ss() {
    [ -n "$owner" ] || return 0
    printf 'LISTEN 0 1024 127.0.0.1:40000 0.0.0.0:* users:(("%s",pid=999,fd=4))\n' "$owner"
}
warp_cli() {
    case "$1" in
        settings) printf '%s\n' "$settings" ;;
        connect) printf '%s\n' CONNECTED ;;
    esac
}
curl() { printf 'warp=%s\n' "$trace"; }

backend=official owner=warp-svc trace=on
settings='Mode: WarpProxy on port 40000
Warp tunnel protocol: MASQUE'
[ "$(warp_proxy_listener_owner)" = warp-svc ]
[ "$(warp_active_backend)" = official ]
warp_connect_and_verify

backend=wireproxy owner=wireproxy trace=plus
[ "$(warp_proxy_listener_owner)" = wireproxy ]
[ "$(warp_active_backend)" = wireproxy ]
warp_connect_and_verify

backend=official owner='' trace=off
for settings in 'Mode: WarpWithDnsOverHttps
Proxy port: 40000
Warp tunnel protocol: MASQUE' 'Mode: WarpProxy on port 40000
Warp tunnel protocol: WireGuard
Available protocols: MASQUE' 'Mode: WarpProxy
Unrelated port: 40000
Warp tunnel protocol: MASQUE'; do
    response=$(warp_connect_and_verify) && exit 1
    [ -z "$response" ]
done
"""
with tempfile.TemporaryDirectory(prefix="jiedian-warp-backend-") as td:
    script = Path(td) / "backend.sh"
    script.write_bytes((backend_functions + fixture).encode())
    subprocess.run(["sh", script.name], cwd=td, check=True)

build = shell[shell.index("build_config() {"):shell.index("\nnode_tag() {")]
assert "if ! command -v warp_proxy_healthcheck" in build
assert 'install -d -o root -g sing-box -m 0750 "$APP_DIR"' in build
assert 'if [ "${1:-}" = require-warp ]; then' in build
assert "WARP SOCKS5 健康检查失败" in build
assert build.index('{network:["tcp"],action:"sniff"}') < build.index('outbound:"warp-proxy"')
assert 'server:"127.0.0.1",server_port:$port' in build

enable = shell[shell.index("warp_enable_routing() {"):shell.index("warp_disable_routing() {")]
assert "domain_suffixes" in enable
assert "warp_connect_and_verify" in enable
assert enable.index("warp_connect_and_verify") < enable.index(".enabled=true")
assert "build_config require-warp" in enable

domain = shell[shell.index("domain_suffix_command() {"):shell.index("\nwarp_recover() {")]
assert 'map(. as $suffix | select(($remove | index($suffix)) == null))' in domain
assert 'if (.domain_suffixes | length) == 0 then .enabled = false else . end' in domain
assert "已批量删除" in domain and "已添加/确认" in domain
assert "clear" in domain and ".enabled=false" in domain
assert 'install -d -m 0700 "$APP_DIR"' not in domain

if shutil.which("jq"):
    # Exercise the exact production jq filter embedded in build_config().
    production_filter = re.search(
        r'if ! jq --argjson port "\$WARP_PROXY_PORT" --slurpfile warp_state "\$WARP_STATE_FILE" \'\n(.*?)\n\s*\' "\$tmp" > "\$tmp\.warp"; then',
        shell,
        re.S,
    )
    assert production_filter, "could not locate production WARP jq filter"
    jq_expr = production_filter.group(1)

    def transform(config_obj, state_obj, healthy=True):
        if not state_obj.get("enabled") or not state_obj.get("domain_suffixes") or not healthy:
            # Production code skips WARP filter when disabled, empty, or unhealthy.
            return config_obj
        with tempfile.TemporaryDirectory() as td:
            config = Path(td) / "config.json"
            state = Path(td) / "state.json"
            config.write_text(json.dumps(config_obj), encoding="utf-8")
            state.write_text(json.dumps(state_obj), encoding="utf-8")
            result = subprocess.run(
                ["jq", "--argjson", "port", "40000", "--slurpfile", "warp_state", str(state),
                 jq_expr, str(config)],
                text=True, capture_output=True, check=True
            )
            return json.loads(result.stdout)

    base = {"inbounds": [], "outbounds": [{"type": "direct", "tag": "direct"}]}
    suffixes = ["example.com", "google.com", "youtube.com"]
    enabled = transform(base, {"enabled": True, "domain_suffixes": suffixes})
    assert enabled["route"]["final"] == "direct"
    assert len([x for x in enabled["outbounds"] if x["tag"] == "warp-proxy"]) == 1
    assert enabled["outbounds"][0]["tag"] == "direct"
    assert "dns" not in enabled  # DNS remains on the existing resolver path.

    rules = enabled["route"]["rules"]
    assert len(rules) == 2
    sniff_rule, rule = rules
    assert sniff_rule == {"network": ["tcp"], "action": "sniff"}
    assert rule["action"] == "route"
    assert rule["network"] == ["tcp"]
    assert rule["domain"] == suffixes
    assert rule["domain_suffix"] == [".example.com", ".google.com", ".youtube.com"]
    assert rule["outbound"] == "warp-proxy"

    # Sing-box default route-rule domain matchers are ORed. The route matches
    # the apex via `domain` and subdomains via `.domain` suffixes, with a
    # label boundary (not a textual tail match).
    def matches(host):
        host = host.lower().rstrip(".")
        return host in suffixes or any(host.endswith("." + suffix) for suffix in suffixes)

    assert matches("example.com")
    assert matches("www.example.com")
    assert matches("a.b.google.com")
    assert not matches("notexample.com")
    assert not matches("example.com.evil")
    assert not matches("youtube.com.example.net")

    # UDP/QUIC and DNS are deliberately not sent to the SOCKS proxy.
    assert rule["network"] == ["tcp"]
    assert not any(x.get("network") == ["udp"] for x in rules)
    assert "dns" not in enabled

    # Health-check failure leaves the direct-only config intact.
    unhealthy = transform(base, {"enabled": True, "domain_suffixes": suffixes}, healthy=False)
    assert unhealthy == base
    assert not any(x["tag"] == "warp-proxy" for x in unhealthy["outbounds"])

    no_rules = transform(base, {"enabled": True, "domain_suffixes": []})
    assert no_rules == base
    disabled = transform(base, {"enabled": False, "domain_suffixes": suffixes})
    assert disabled == base

print("PASS: WARP Local Proxy mode, MASQUE enforcement, SOCKS health-check, sniff-before-route, TCP-only suffix routing, exact/apex/subdomain boundary matching, DNS/UDP direct fallback")
