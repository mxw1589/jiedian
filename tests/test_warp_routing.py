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
assert "--socks5-hostname" in shell
assert "cdn-cgi/trace" in shell
assert "warp=(on|plus)" in shell
assert 'network:["tcp"]' in shell
assert 'action:"route"' in shell
assert 'outbound:"warp-proxy"' in shell
assert '.route.final = (if ((.route.final // "") == "") then "direct" else .route.final end)' in shell
assert "warp_disable_routing || return 1" in shell
assert "warp_recover()" in shell
assert "warp-cli disconnect" in shell
assert "WARP SOCKS5 健康检查失败" in shell
assert "domain_suffix_command()" in shell
build = shell[shell.index("build_config() {"):shell.index("\nnode_tag() {")]
assert "warp_proxy_healthcheck" in build
assert "route.final" in build
assert "WARP SOCKS5 健康检查失败" in build  # fail open to direct when proxy is down
assert "sb-manager domain {list|add|remove|clear}" in shell

configure = shell[shell.index("warp_configure_proxy_mode() {"):shell.index("warp_connect_and_verify() {")]
assert configure.index("warp-cli disconnect") < configure.index("warp-cli tunnel protocol set MASQUE")
assert configure.index("warp-cli mode proxy") < configure.index("warp-cli proxy port")
assert configure.index("warp_settings_is_proxy") > configure.index("warp-cli proxy port")
connect = shell[shell.index("warp_connect_and_verify() {"):shell.index("warp_status() {")]
assert connect.index("warp_configure_proxy_mode") < connect.index("warp-cli connect")
assert connect.index("warp-cli connect") < connect.index("warp_proxy_healthcheck")
assert "warp-cli disconnect" in connect
assert "warp_disable_routing" in connect  # failed WARP health disables old split routes
assert "sb-manager warp recover" in shell

enable = shell[shell.index("warp_enable_routing() {"):shell.index("warp_disable_routing() {")]
assert "domain_suffixes" in enable
assert "warp_connect_and_verify" in enable
assert enable.index("warp_connect_and_verify") < enable.index(".enabled=true")
assert "build_config" in enable

if shutil.which("jq"):
    # Exercise the exact jq filter embedded in build_config(), not a copied approximation.
    production_filter = re.search(
        r'if ! jq --argjson port "\$WARP_PROXY_PORT" --slurpfile warp_state "\$WARP_STATE_FILE" \'\n(.*?)\n\s*\' "\$tmp" > "\$tmp\.warp"; then',
        shell,
        re.S,
    )
    assert production_filter, "could not locate production WARP jq filter"
    jq_expr = production_filter.group(1)

    def transform(config_obj, state_obj):
        if not state_obj.get("enabled") or not state_obj.get("domain_suffixes"):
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
    enabled = transform(base, {"enabled": True, "domain_suffixes": ["example.com", "google.com"]})
    assert enabled["route"]["final"] == "direct"
    assert len([x for x in enabled["outbounds"] if x["tag"] == "warp-proxy"]) == 1
    rule = next(x for x in enabled["route"]["rules"] if x.get("outbound") == "warp-proxy")
    assert rule["action"] == "route"
    assert rule["network"] == ["tcp"]
    assert rule["domain"] == ["example.com", "google.com"]
    assert rule["domain_suffix"] == [".example.com", ".google.com"]
    assert enabled["outbounds"][0]["tag"] == "direct"
    assert "dns" not in enabled

    no_rules = transform(base, {"enabled": True, "domain_suffixes": []})
    assert not any(x["tag"] == "warp-proxy" for x in no_rules["outbounds"])
    assert no_rules["outbounds"][0]["tag"] == "direct"

print("PASS: WARP Local Proxy mode, MASQUE enforcement, SOCKS health-check, TCP-only domain routing, direct fallback and safe disconnect")
