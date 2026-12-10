#!/usr/bin/env python3
"""Regression tests for IP-only NaiveProxy client generation and TLS SNI."""
from pathlib import Path
import json
import os
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")

assert 'server_name:$tls_domain,alpn:["h2"],certificate_path:$cert_file,key_path:$key_file' in SOURCE
assert "# NAIVE_CLIENT_IP_TARGET=1" in SOURCE
assert "# NAIVE_ORIGIN_IP_ONLY=1" in SOURCE
assert "# NAIVE_SERVER_CONFIGURED_ORIGIN_ONLY=1" in SOURCE
assert 'udp_over_tcp:{enabled:true,version:2}' in SOURCE
assert 'quic:false' in SOURCE
assert 'naive-client-uot.json' in SOURCE
assert "NAIVE_IP_JSON_ONLY=1" in SOURCE
assert "sb-manager nodes naive-copy" in SOURCE
assert '--format naive.json' in SOURCE
assert 'naive.txt' not in SOURCE
assert "不会回退到域名 server" in SOURCE
assert "naive+https://" not in SOURCE
assert 'cert_matches_domain "$CERT_FILE" "$TLS_DOMAIN"' in SOURCE and "does match certificate" in SOURCE
assert 'openssl x509 -in "$CERT_FILE" -noout -checkend 604800' in SOURCE
assert 'openssl pkey -in "$KEY_FILE" -pubout' in SOURCE
assert 'ALPN protocol: h2' in SOURCE
assert "naive_client_server_address()" in SOURCE
assert '--arg server "$profile_server"' in SOURCE
assert '--arg server_name "$TLS_DOMAIN"' in SOURCE
assert '"insecure"' not in SOURCE[SOURCE.index('write_naive_client_profile() {'):SOURCE.index('\nwrite_naive_client_json() {')]
assert 'NAIVE_CLIENT_SERVER=$(naive_client_server_address)' in SOURCE
assert "NaiveProxy 客户端 server 使用源站 IP" in SOURCE
assert 'node_tag_single "${NAIVE_PORT}-naiveproxy" "$NAIVE_CLIENT_SERVER"' in SOURCE
assert "不会解析 TLS 域名" in SOURCE
assert "naive_resolve_host_ip" not in SOURCE
diagnosis = SOURCE.split("\ndiagnose_naive() {", 1)[1].split("\n}\n", 1)[0]
assert "-alpn h2" in diagnosis and "-brief" not in diagnosis
assert "grep -qx 'ALPN protocol: h2'" in diagnosis
assert "diagnose_naive || true" in SOURCE


def extract(name, next_name):
    start = SOURCE.index(f"{name}() {{")
    end = SOURCE.index("\n}\n", start) + 2
    return SOURCE[start:end]


VALID4 = extract("valid_ipv4_address", "valid_ipv6_literal")
VALID6_LITERAL = extract("valid_ipv6_literal", "valid_ipv6_address")
VALID6 = extract("valid_ipv6_address", "valid_port")
RESOLVE_SERVER = extract("naive_client_server_address", "write_naive_client_profile")
PROFILE = extract("write_naive_client_profile", "write_naive_client_json")
WRITE_JSON = extract("write_naive_client_json", "write_snell_v6_client_profile")

with tempfile.TemporaryDirectory(prefix="jiedian-naive-test-") as td:
    root = Path(td)
    app_dir = root / "app"
    app_dir.mkdir()
    harness = root / "naive-profiles.sh"
    harness.write_text(
        "set -eu\n"
        "chown() { return 0; }\n"
        "ip() { return 0; }\n"
        "msg() { :; }\n"
        "warn() { :; }\n"
        "getent() { printf '104.21.64.103 STREAM proxy.example.test\\n'; }\n"
        + VALID4 + "\n" + VALID6_LITERAL + "\n" + VALID6 + "\n"
        + RESOLVE_SERVER + "\n" + PROFILE + "\n" + WRITE_JSON
        + f'\nAPP_DIR="{app_dir}"\n'
        + 'TLS_DOMAIN="proxy.example.test"\n'
        + 'NAIVE_PORT="18443"\n'
        + 'NAIVE_USERNAME="naive-user"\n'
        + 'NAIVE_PASSWORD="safe-password-123"\n'
        + 'ORIGIN_ADDR="203.0.113.44"\n'
        + 'ORIGIN_IPV6="2001:db8::44"\n'
        + 'NODE_IP_MODE="dual"\n'
        + 'ENABLE_NAIVE=1\n'
        + 'write_naive_client_json\n'
        + 'test "$NAIVE_CLIENT_SERVER" = "203.0.113.44"\n'
        + 'test -s "$APP_DIR/naive-client-ipv6.json" && test -s "$APP_DIR/naive-client-ipv6-uot.json"\n'
        + 'NODE_IP_MODE="ipv4"; test "$(naive_client_server_address)" = "203.0.113.44"\n'
        + 'NODE_IP_MODE="ipv6"; test "$(naive_client_server_address)" = "2001:db8::44"; write_naive_client_json; cp "$APP_DIR/naive-client.json" "$APP_DIR/naive-client-ipv6-test.json"\n'
        + 'test ! -e "$APP_DIR/naive-client-ipv6.json" && test ! -e "$APP_DIR/naive-client-ipv6-uot.json"\n'
        + 'NODE_IP_MODE="dual"; ORIGIN_ADDR=""; test "$(naive_client_server_address)" = "2001:db8::44"\n'
        + 'ORIGIN_ADDR="origin.example.test"; ORIGIN_IPV6=""; if naive_client_server_address >/dev/null 2>&1; then exit 21; fi\n'
        + 'ORIGIN_ADDR=""; ORIGIN_IPV6=""; if naive_client_server_address >/dev/null 2>&1; then exit 22; fi\n'
        + 'if write_naive_client_json; then exit 23; fi\n'
        + 'test ! -e "$APP_DIR/naive-client.json"; test ! -e "$APP_DIR/naive-client-uot.json"\n'
        + 'ORIGIN_ADDR="203.0.113.44"; ORIGIN_IPV6="2001:db8::44"; NODE_IP_MODE="dual"; write_naive_client_json\n',
        encoding="utf-8",
    )
    subprocess.run(["sh", str(harness)], check=True)

    tcp_path = app_dir / "naive-client.json"
    uot_path = app_dir / "naive-client-uot.json"
    tcp = json.loads(tcp_path.read_text())
    uot = json.loads(uot_path.read_text())
    ipv6_config = json.loads((app_dir / "naive-client-ipv6-test.json").read_text())

    for config in (tcp, uot):
        outbound = next(x for x in config["outbounds"] if x["type"] == "naive")
        assert outbound["server"] == "203.0.113.44"
        assert outbound["server"] != "proxy.example.test"
        assert outbound["server"] != "104.21.64.103"
        assert outbound["server_port"] == 18443
        assert outbound["tls"]["enabled"] is True
        assert outbound["tls"]["server_name"] == "proxy.example.test"
        assert "insecure" not in outbound["tls"]
        assert config["route"]["final"] == "naive-proxy"
        assert config["inbounds"][0]["listen"] == "127.0.0.1"

    tcp_out = next(x for x in tcp["outbounds"] if x["type"] == "naive")
    uot_out = next(x for x in uot["outbounds"] if x["type"] == "naive")
    assert "udp_over_tcp" not in tcp_out
    assert uot_out["udp_over_tcp"] == {"enabled": True, "version": 2}
    assert 'chmod 0600 "$client_json_tmp" ||' in PROFILE
    if os.name == "posix":
        assert (tcp_path.stat().st_mode & 0o777) == 0o600
        assert (uot_path.stat().st_mode & 0o777) == 0o600
    ipv6_out = next(x for x in ipv6_config["outbounds"] if x["type"] == "naive")
    assert ipv6_out["server"] == "2001:db8::44"
    assert ipv6_out["tls"]["server_name"] == "proxy.example.test"
    assert "insecure" not in ipv6_out["tls"]
    dual_ipv6 = json.loads((app_dir / "naive-client-ipv6-uot.json").read_text())
    assert dual_ipv6["outbounds"][0]["server"] == "2001:db8::44"
    assert dual_ipv6["outbounds"][0]["udp_over_tcp"] == {"enabled": True, "version": 2}

print("PASS: Naive JSON dials only configured origin IP, preserves domain SNI, rejects CDN/DNS fallback, omits insecure, and keeps TCP/UoT profiles private")
