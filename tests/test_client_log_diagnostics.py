#!/usr/bin/env python3
from pathlib import Path
import runpy

ROOT = Path(__file__).resolve().parents[1]
module = runpy.run_path(str(ROOT / "scripts" / "diagnose-client-log.py"))
diagnose = module["diagnose"]

log = """
dial udp 8.8.8.8:53: no route to internet
hk-domain-naiveproxy -> insecure is not supported on naive outbound
tuic5-node Head "https://www.gstatic.com/generate_204": EOF
tuic5-node dial udp 203.0.113.5:58884: i/o timeout
"""
codes = {item[0] for item in diagnose(log)}
assert "LOCAL_DNS_NO_ROUTE" in codes
assert "NAIVE_LEGACY_INSECURE" in codes
assert "TUIC_PROBE_EOF" in codes
assert "TUIC_UDP_TIMEOUT" in codes
assert not diagnose("normal successful connection")
print("PASS: client log diagnosis covers DNS route, legacy Naive insecure, TUIC EOF and UDP timeout")
