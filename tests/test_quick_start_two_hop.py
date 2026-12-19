#!/usr/bin/env python3
from pathlib import Path
import ast
import subprocess

ROOT = Path(__file__).resolve().parents[1]
doc = (ROOT / "docs" / "QUICK_START_TWO_HOP_CN.md").read_text(encoding="utf-8")
helper = ROOT / "scripts" / "sync_relay_port.py"
source = helper.read_text(encoding="utf-8")

assert "hinet-zz" in doc and "jd-hinet-zz" in doc
assert "10.176.0.1" in doc and "10.176.0.2" in doc and "58885" in doc
assert "10000-58884" in doc and "all" in doc and "WireGuard" in doc
assert "VLESS WS Argo" in doc and "Cloudflare Tunnel" in doc
assert "sync_relay_port.py hinet-zz 58885" in doc
ast.parse(source)
subprocess.run(["python3", "-m", "py_compile", str(helper)], check=True)
assert "multi.json" in source and '"wg", "set"' in source and "backup_dir" in source
assert "os.replace(tmp_name, STATE)" in source
print("PASS: two-hop quick start matches hinet-zz profile, TCP+UDP all mode, WireGuard tunnel, port sync helper and Argo boundary")
