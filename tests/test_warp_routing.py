#!/usr/bin/env python3
"""Regression checks for WARP proxy routing and CLI domain suffix management."""
from pathlib import Path
import hashlib
import json
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
shell = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")
assert "trap '' HUP" in shell, "manager must survive SSH HUP"
assert 'warp_install()' in shell
assert 'warp_enable_routing()' in shell
assert 'domain_suffix_command()' in shell
assert 'warp|status' not in shell  # no accidental placeholder implementation
assert 'sb-manager warp {install|enable|disable|connect|disconnect|status}' in shell
assert 'sb-manager domain {list|add|remove|clear}' in shell
assert 'tag:"warp-proxy"' in shell
assert 'domain_suffix:' in shell and 'outbound:"warp-proxy"' in shell

if shutil.which("jq"):
    with tempfile.TemporaryDirectory() as td:
        config = Path(td) / "config.json"
        state = Path(td) / "warp-routing.json"
        config.write_text(json.dumps({"outbounds":[{"type":"direct","tag":"direct"}]}), encoding="utf-8")
        state.write_text(json.dumps({"enabled":True,"domain_suffixes":["example.com","sub.example.net"]}), encoding="utf-8")
        expr = '.outbounds += [{type:"socks",tag:"warp-proxy",server:"127.0.0.1",server_port:$port}] | .route = (.route // {}) | .route.rules = ([.route.rules[]?] + [{domain_suffix:(input.domain_suffixes // []),outbound:"warp-proxy"}] | map(select((.domain_suffix // [])|length>0)))'
        result = subprocess.run(["jq","--argjson","port","40000",expr,str(config),str(state)], text=True, capture_output=True, check=True)
        rendered = json.loads(result.stdout)
        assert any(o.get("tag") == "warp-proxy" for o in rendered["outbounds"])
        rule = rendered["route"]["rules"][0]
        assert rule["outbound"] == "warp-proxy"
        assert rule["domain_suffix"] == ["example.com","sub.example.net"]

print("PASS: WARP proxy routing, domain suffix route generation, and SSH HUP handling")
