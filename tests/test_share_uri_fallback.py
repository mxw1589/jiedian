#!/usr/bin/env python3
"""Regression tests for Naive/TUIC URI export when the installed helper is stale or absent."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from urllib.parse import parse_qs, unquote, urlsplit

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")

def extract_function(name, next_name):
    start = SOURCE.index(f"{name}() {{")
    end = SOURCE.index(f"\n{next_name}() {{", start)
    return SOURCE[start:end]

NAIVE = extract_function("copy_naive_nodes_fallback", "copy_tuic_nodes_fallback")
TUIC = extract_function("copy_tuic_nodes_fallback", "copy_naive_nodes")
COPY_NAIVE = extract_function("copy_naive_nodes", "copy_tuic_nodes")
COPY_TUIC = extract_function("copy_tuic_nodes", "show_nodes")

with tempfile.TemporaryDirectory(prefix="jiedian-share-fallback-") as td:
    root = Path(td)
    # Use a tiny python3 wrapper so only the synthetic TLS host is resolved
    # to the test origin. Do not globally replace DNS for unrelated lookups.
    fakebin = root / "bin"
    fakebin.mkdir()
    python_wrapper = fakebin / "python3"
    python_wrapper.write_text(
        f"#!{sys.executable}\n"
        "import os, runpy, socket, sys\n"
        "_real_getaddrinfo = socket.getaddrinfo\n"
        "def _fixture_getaddrinfo(host, port, *args, **kwargs):\n"
        "    if host == os.environ.get('TEST_NAIVE_HOST'):\n"
        "        return [(socket.AF_INET, socket.SOCK_STREAM, socket.IPPROTO_TCP, '', (os.environ['TEST_NAIVE_DNS'], port))]\n"
        "    return _real_getaddrinfo(host, port, *args, **kwargs)\n"
        "socket.getaddrinfo = _fixture_getaddrinfo\n"
        "_args = sys.argv[1:]\n"
        "if _args and _args[0] == '-':\n"
        "    sys.argv = ['-'] + _args[1:]\n"
        "    exec(compile(sys.stdin.read(), '<stdin>', 'exec'), {'__name__': '__main__'})\n"
        "else:\n"
        "    sys.argv = _args\n"
        "    runpy.run_path(_args[0], run_name='__main__')\n",
        encoding="utf-8")
    python_wrapper.chmod(0o700)
    direct_dns = dict(
        os.environ,
        PATH=f"{fakebin}:{os.environ.get('PATH', '')}",
        TEST_NAIVE_HOST="rn.mouwei.dpdns.org",
        TEST_NAIVE_DNS="104.168.15.75",
    )
    state = root / "manager.json"
    stale_helper = root / "stale-sb-subscription"
    stale_helper.write_text("# stale helper\n", encoding="utf-8")
    stale_helper.chmod(0o700)
    state.write_text(json.dumps({
        "enabled_naive": True,
        "naive_username": "naive-8c7a5baf6fef",
        "naive_password": "c82118dcff510e8c25dda756f6affbca54e63ea732e9638c",
        "naive_port": 16632,
        "tls_domain": "rn.mouwei.dpdns.org",
        "origin_addr": "104.168.15.75",
        "origin_ipv6": "2607:5dc0:0:3::e3d2:8d15",
        "node_ip_mode": "dual",
        "node_prefix": "RN",
        "enabled_tuic": True,
        "tuic_port": 29999,
        "tuic_uuid": "e66e4072-a95b-4e60-870f-2f862d5ef941",
        "tuic_password": "p@ss:/?#% &",
        "tuic_congestion_control": "bbr",
    }), encoding="utf-8")
    harness = root / "run-export.sh"
    harness.write_text(
        "#!/bin/sh\nset -eu\n"
        "warn() { printf '%s\n' \"$*\" >&2; }\n"
        f"STATE_FILE={state.as_posix()!r}\n"
        f"SUBSCRIPTION_BIN={stale_helper.as_posix()!r}\n"
        "SUBSCRIPTION_SHA256=0000000000000000000000000000000000000000000000000000000000000000\n"
        "sha256sum() { command sha256sum \"$@\"; }\n"
        + "subscription_helper_matches() { helper_hash=$(sha256sum \"$1\" 2>/dev/null || true); [ \"${helper_hash%% *}\" = \"$SUBSCRIPTION_SHA256\" ]; }\n"
        + NAIVE + "\n" + TUIC + "\n" + COPY_NAIVE + "\n" + COPY_TUIC + "\n"
        + "copy_naive_nodes\ncopy_tuic_nodes\n",
        encoding="utf-8")
    harness.chmod(0o700)
    proc = subprocess.run(["sh", str(harness)], text=True, capture_output=True, check=True, env=direct_dns)
    lines = [line for line in proc.stdout.splitlines() if line]
    assert len(lines) == 3, proc.stdout
    naive = urlsplit(lines[0])
    assert naive.scheme == "naive+https"
    assert unquote(naive.username) == "naive-8c7a5baf6fef"
    assert unquote(naive.password) == "c82118dcff510e8c25dda756f6affbca54e63ea732e9638c"
    assert naive.hostname == "rn.mouwei.dpdns.org" and naive.port == 16632
    assert unquote(naive.fragment) == "RN-domain-rn.mouwei.dpdns.org-16632-naiveproxy"
    tuic = [urlsplit(line) for line in lines[1:]]
    assert len(tuic) == 2
    assert {item.hostname for item in tuic} == {"104.168.15.75", "2607:5dc0:0:3::e3d2:8d15"}
    for item in tuic:
        assert item.scheme == "tuic" and item.port == 29999
        assert unquote(item.username) == "e66e4072-a95b-4e60-870f-2f862d5ef941"
        assert unquote(item.password) == "p@ss:/?#% &"
        query = parse_qs(item.query)
        assert query["sni"] == ["rn.mouwei.dpdns.org"]
        assert query["alpn"] == ["h3"]
        assert query["udp_relay_mode"] == ["native"]
        assert query["allow_insecure"] == ["0"]
    assert "内置 Naive URI 导出器" in proc.stderr
    assert "内置 TUIC URI 导出器" in proc.stderr
    cdn_dns = subprocess.run(["sh", str(harness)], text=True, capture_output=True,
                             env=dict(direct_dns, TEST_NAIVE_DNS="104.21.64.103"))
    assert cdn_dns.returncode != 0 and cdn_dns.stdout == ""
    assert "请导入 naive-client.json" in cdn_dns.stderr

    # A hash-matching helper that unexpectedly emits no URI must also fall back.
    empty_helper = root / "empty-helper.py"
    empty_helper.write_text("#!/usr/bin/env python3\npass\n", encoding="utf-8")
    import hashlib
    helper_hash = hashlib.sha256(empty_helper.read_bytes()).hexdigest()
    empty_harness = root / "run-empty-helper.sh"
    empty_harness.write_text(
        "#!/bin/sh\nset -eu\n"
        "warn() { printf '%s\n' \"$*\" >&2; }\n"
        f"STATE_FILE={state.as_posix()!r}\n"
        f"SUBSCRIPTION_BIN={empty_helper.as_posix()!r}\n"
        f"SUBSCRIPTION_SHA256={helper_hash}\n"
        "sha256sum() { command sha256sum \"$@\"; }\n"
        + "subscription_helper_matches() { helper_hash=$(sha256sum \"$1\" 2>/dev/null || true); [ \"${helper_hash%% *}\" = \"$SUBSCRIPTION_SHA256\" ]; }\n"
        + NAIVE + "\n" + TUIC + "\n" + COPY_NAIVE + "\n" + COPY_TUIC + "\n"
        + "copy_naive_nodes\ncopy_tuic_nodes\n",
        encoding="utf-8")
    empty_harness.chmod(0o700)
    empty_proc = subprocess.run(["sh", str(empty_harness)], text=True, capture_output=True, check=True, env=direct_dns)
    assert empty_proc.stdout.count("naive+https://") == 1
    assert empty_proc.stdout.count("tuic://") == 2
    assert "未返回 Naive 节点" in empty_proc.stderr
    assert "未返回 TUIC 节点" in empty_proc.stderr

print("PASS: stale/missing or empty helper fallback generates Naive URI and dual-stack TUIC URIs from protected manager state")
