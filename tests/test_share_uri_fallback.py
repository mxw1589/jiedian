#!/usr/bin/env python3
"""Regression tests: Naive exports must be IP-only JSON with separate TLS SNI."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")


def extract_function(name, next_name):
    start = SOURCE.index(f"{name}() {{")
    end = SOURCE.index(f"\n{next_name}() {{", start)
    return SOURCE[start:end]


NAIVE_FALLBACK = extract_function("copy_naive_nodes_fallback", "copy_tuic_nodes_fallback")
COPY_NAIVE = extract_function("copy_naive_nodes", "copy_tuic_nodes")

with tempfile.TemporaryDirectory(prefix="jiedian-naive-json-fallback-") as td:
    root = Path(td)
    state = root / "manager.json"
    stale_helper = root / "stale-sb-subscription"
    stale_helper.write_text("# stale helper\n", encoding="utf-8")
    stale_helper.chmod(0o700)
    base_state = {
        "enabled_naive": True,
        "naive_username": "naive-user",
        "naive_password": "naive-password",
        "naive_port": 16632,
        "tls_domain": "rn.mouwei.dpdns.org",
        "origin_addr": "104.168.15.75",
        "origin_ipv6": "2607:5dc0:0:3::e3d2:8d15",
        "node_ip_mode": "dual",
        "node_prefix": "RN",
    }
    state.write_text(json.dumps(base_state), encoding="utf-8")
    harness = root / "run-export.sh"
    harness.write_text(
        "#!/bin/sh\nset -eu\n"
        "warn() { printf '%s\n' \"$*\" >&2; }\n"
        f"STATE_FILE={str(state)!r}\n"
        f"SUBSCRIPTION_BIN={str(stale_helper)!r}\n"
        "subscription_helper_matches() { return 1; }\n"
        + NAIVE_FALLBACK + "\n" + COPY_NAIVE + "\n"
        + "copy_naive_nodes\n",
        encoding="utf-8",
    )
    harness.chmod(0o700)
    proc = subprocess.run(["sh", str(harness)], text=True, capture_output=True, check=True,
                          env=dict(os.environ))
    profile = json.loads(proc.stdout)
    nodes = [node for node in profile["outbounds"] if node["type"] == "naive"]
    assert {node["server"] for node in nodes} == {
        base_state["origin_addr"], base_state["origin_ipv6"]
    }
    assert all(node["tls"]["server_name"] == base_state["tls_domain"] for node in nodes)
    assert all(node["server"] != base_state["tls_domain"] for node in nodes)
    assert "naive+https://" not in proc.stdout
    assert "IP-only JSON 导出器" in proc.stderr

    invalid_state = dict(base_state, origin_addr="proxy.example.test", origin_ipv6="")
    state.write_text(json.dumps(invalid_state), encoding="utf-8")
    failed = subprocess.run(["sh", str(harness)], text=True, capture_output=True,
                            env=dict(os.environ))
    assert failed.returncode != 0 and failed.stdout == ""
    assert "拒绝把域名写入 Naive server" in failed.stderr

    scoped_ipv6_state = dict(base_state, origin_addr="", origin_ipv6="2607:5dc0:0:3::e3d2:8d15%eth0", node_ip_mode="ipv6")
    state.write_text(json.dumps(scoped_ipv6_state), encoding="utf-8")
    scoped = subprocess.run(["sh", str(harness)], text=True, capture_output=True,
                            env=dict(os.environ))
    assert scoped.returncode != 0 and scoped.stdout == ""
    assert "拒绝把域名写入 Naive server" in scoped.stderr

    for mode, expected in (
        ("ipv4", {base_state["origin_addr"]}),
        ("ipv6", {base_state["origin_ipv6"]}),
    ):
        state.write_text(json.dumps(dict(base_state, node_ip_mode=mode)), encoding="utf-8")
        result = subprocess.run(["sh", str(harness)], text=True, capture_output=True, check=True,
                                env=dict(os.environ))
        config = json.loads(result.stdout)
        assert {node["server"] for node in config["outbounds"] if node["type"] == "naive"} == expected

print("PASS: stale/missing helper fallback exports only Naive JSON with configured origin IP server and separate TLS SNI")
