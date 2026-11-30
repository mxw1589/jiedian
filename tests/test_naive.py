#!/usr/bin/env python3
"""Regression tests for NaiveProxy links, client profiles, TLS and diagnostics."""
from pathlib import Path
import json
import os
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")

assert '# PROJECT_VERSION=1.5.5' in SOURCE
assert 'server_name:$tls_domain,alpn:["h2"],certificate_path:$cert_file,key_path:$key_file' in SOURCE
assert "# NAIVE_CLIENT_IP_TARGET=1" in SOURCE
assert 'naive+https://${naive_user_uri}:${naive_password_uri}@${TLS_DOMAIN}:${NAIVE_PORT}/#${tag_uri}' in SOURCE
assert 'naive_user_uri=$(jq -nr --arg value "$NAIVE_USERNAME" \'$value | @uri\')' in SOURCE
assert 'naive_password_uri=$(jq -nr --arg value "$NAIVE_PASSWORD" \'$value | @uri\')' in SOURCE
assert 'naive+https://${NAIVE_USERNAME}:${NAIVE_PASSWORD}@${origin_uri}:${NAIVE_PORT}/?sni=${TLS_DOMAIN}' not in SOURCE
assert 'naive+https://${NAIVE_USERNAME}:${NAIVE_PASSWORD}@${origin6_uri}:${NAIVE_PORT}/?sni=${TLS_DOMAIN}' not in SOURCE
assert 'udp_over_tcp:{enabled:true,version:2}' in SOURCE
assert 'quic:false' in SOURCE
assert 'naive-client-uot.json' in SOURCE
assert 'cert_matches_domain "$CERT_FILE" "$TLS_DOMAIN"' in SOURCE and "does match certificate" in SOURCE
assert 'openssl x509 -in "$CERT_FILE" -noout -checkend 604800' in SOURCE
assert 'openssl pkey -in "$KEY_FILE" -pubout' in SOURCE
assert 'ALPN protocol: h2' in SOURCE
assert 'getent ahostsv6 "$TLS_DOMAIN"' in SOURCE
assert "naive_client_server_address()" in SOURCE
assert '--arg server "$profile_server"' in SOURCE
assert '--arg server_name "$TLS_DOMAIN"' in SOURCE
assert "NAIVE_CLIENT_SERVER=$(naive_client_server_address)" in SOURCE
assert "NaiveProxy 客户端连接地址使用 IP" in SOURCE

def extract(name, next_name):
    start = SOURCE.index(f"{name}() {{")
    end = SOURCE.index(f"\n}}\n\n{next_name}()", start) + 2
    return SOURCE[start:end]

VALID4 = extract("valid_ipv4_address", "valid_ipv6_literal")
VALID6_LITERAL = extract("valid_ipv6_literal", "valid_ipv6_address")
VALID6 = extract("valid_ipv6_address", "valid_port")
RESOLVE_HOST = extract("naive_resolve_host_ip", "naive_client_server_address")
RESOLVE_SERVER = extract("naive_client_server_address", "write_naive_client_profile")
PROFILE = extract("write_naive_client_profile", "write_naive_client_json")

with tempfile.TemporaryDirectory(prefix="jiedian-naive-test-") as td:
    root = Path(td)
    app_dir = root / "app"
    app_dir.mkdir()
    harness = root / "naive-profiles.sh"
    harness.write_text(
        "set -eu\n"
        "chown() { return 0; }\n"
        "ip() { return 0; }\n"
        "getent() {\n"
        '  case "$2" in\n'
        "    origin.example.test) printf '198.51.100.77 STREAM origin.example.test\\n' ;;\n"
        "    proxy.example.test) printf '203.0.113.44 STREAM proxy.example.test\\n' ;;\n"
        "    *) return 2 ;;\n"
        "  esac\n"
        "}\n"
        + VALID4 + "\n" + VALID6_LITERAL + "\n" + VALID6 + "\n"
        + RESOLVE_HOST + "\n" + RESOLVE_SERVER + "\n" + PROFILE
        + f'\nAPP_DIR="{app_dir}"\n'
        + 'TLS_DOMAIN="proxy.example.test"\n'
        + 'NAIVE_PORT="18443"\n'
        + 'NAIVE_USERNAME="naive-user"\n'
        + 'NAIVE_PASSWORD="safe-password-123"\n'
        + 'ORIGIN_ADDR="203.0.113.44"\n'
        + 'ORIGIN_IPV6="2001:db8::44"\n'
        + 'server=$(naive_client_server_address)\n'
        + 'test "$server" = "203.0.113.44"\n'
        + 'write_naive_client_profile "$APP_DIR/naive-client.json" false "$server"\n'
        + 'write_naive_client_profile "$APP_DIR/naive-client-uot.json" true "$server"\n'
        + 'ORIGIN_ADDR="origin.example.test"; ORIGIN_IPV6=""\n'
        + 'test "$(naive_client_server_address)" = "198.51.100.77"\n'
        + 'ORIGIN_ADDR=""; ORIGIN_IPV6="2001:db8::44"\n'
        + 'test "$(naive_client_server_address)" = "2001:db8::44"\n',
        encoding="utf-8",
    )
    subprocess.run(["sh", str(harness)], check=True)

    tcp_path = app_dir / "naive-client.json"
    uot_path = app_dir / "naive-client-uot.json"
    tcp = json.loads(tcp_path.read_text())
    uot = json.loads(uot_path.read_text())

    for config in (tcp, uot):
        outbound = next(x for x in config["outbounds"] if x["type"] == "naive")
        assert outbound["server"] == "203.0.113.44"
        assert outbound["server"] != "proxy.example.test"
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
    assert (tcp_path.stat().st_mode & 0o777) == 0o600
    assert (uot_path.stat().st_mode & 0o777) == 0o600

# Standard naive+https URI remains domain-based; it cannot portably express a
# separate numeric connection target and independent TLS SNI. The generated
# sing-box JSON is the supported IP-server + domain-SNI representation.
assert 'naive+https://${naive_user_uri}:${naive_password_uri}@${TLS_DOMAIN}:${NAIVE_PORT}/#${tag_uri}' in SOURCE

print("PASS: Naive sing-box JSON uses numeric IPv4/IPv6 server, preserves TLS SNI, omits insecure, keeps TCP/UoT profiles private")
