#!/usr/bin/env python3
"""Exercise real HTTPS requests and all three wire formats with synthetic nodes."""

import base64
from contextlib import redirect_stdout
from io import StringIO
from ipaddress import ip_address
import json
from pathlib import Path
import os
import runpy
import ssl
import subprocess
from tempfile import TemporaryDirectory
from threading import Thread
from urllib.error import HTTPError
from urllib.parse import parse_qs, unquote, urlsplit
from urllib.request import HTTPSHandler, ProxyHandler, Request, build_opener


ROOT = Path(__file__).resolve().parents[1]
SUB = runpy.run_path(str(ROOT / "scripts/sb-subscription.py"))
UUID = "e66e4072-a95b-4e60-870f-2f862d5ef941"
STATE = {
    "node_prefix": "测试",
    "node_ip_mode": "dual",
    "origin_addr": "192.0.2.20",
    "origin_ipv6": "2001:db8::20",
    "tls_domain": "tls.example.com",
    "enabled_anytls": True, "anytls_port": 24443, "anytls_password": "anytls-pass",
    "enabled_ws_tls": True, "ws_port": 24444, "ws_uuid": UUID, "ws_path": "/direct",
    "ws_server": "edge.example.com", "ws_host": "ws.example.com",
    "enabled_ws_argo": True, "argo_port": 24445, "argo_uuid": UUID, "argo_path": "/tunnel",
    "argo_server": "192.0.2.30", "argo_host": "argo.example.com",
    "enabled_ss2022": True, "ss2022_port": 24446, "ss2022_password": "abc+/==",
    "enabled_vless_reality": True, "reality_port": 24447, "reality_uuid": UUID,
    "reality_sni": "reality.example.com", "reality_public": "public-only", "reality_sid": "1234",
    "reality_private": "private-reality-key",
    "enabled_naive": True, "naive_port": 24448, "naive_username": "naive", "naive_password": "naive-pass",
    "enabled_anytls_reality": True, "anyreality_port": 24449, "anyreality_password": "reality-pass",
    "anyreality_public": "other-public-only", "anyreality_sid": "abcd",
    "enabled_snell_v6": True, "snell_v6_port": 24450, "snell_v6_psk": "a" * 64, "snell_v6_mode": "unshaped",
    "argo_token": "private-cloudflare-token",
}


def assert_status(opener, url, status):
    try:
        opener.open(url, timeout=5)
    except HTTPError as error:
        with error:
            assert error.code == status
    else:
        raise AssertionError(f"Expected HTTP {status}")


nodes = SUB["installed_nodes"](dict(STATE, node_ip_mode="ipv6"))
assert all("192.0.2." not in node["server"] for node in nodes)
assert any(node["server"] == "edge.example.com" for node in nodes)
assert next(node for node in nodes if node["type"] == "naive")["server"] == "2001:db8::20"
legacy = dict(STATE, ws_mode="argo")
legacy.pop("enabled_ws_argo")
legacy_nodes = SUB["installed_nodes"](legacy)
assert [node["server"] for node in legacy_nodes if "transport" in node] == ["edge.example.com"]
assert not any("-argo" in node["tag"] for node in SUB["installed_nodes"](dict(STATE, argo_mode="quick", argo_port=None)))

with TemporaryDirectory(prefix="jiedian-subscription-") as work:
    work = Path(work)
    state_file = work / "manager.json"
    state_file.write_text(json.dumps(STATE), encoding="utf-8")
    token_file = work / "subscription.token"
    token = SUB["create_token"](token_file)
    assert SUB["create_token"](token_file) == token and len(token) == 43
    with redirect_stdout(StringIO()) as output:
        SUB["print_urls"](ip_address("2001:db8::20"), 18443, token)
    assert {urlsplit(line.split()[-1]).netloc for line in output.getvalue().splitlines()} == {"[2001:db8::20]:18443"}
    if os.name == "posix":
        assert token_file.stat().st_mode & 0o777 == 0o600
    cert, key = work / "cert.pem", work / "key.pem"
    subprocess.run([
        "openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
        "-keyout", str(key), "-out", str(cert), "-subj", "/CN=localhost",
        "-addext", "subjectAltName=IP:127.0.0.1,IP:::1",
    ], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    try:
        SUB["tls_context"](cert, key, ip_address("192.0.2.20"))
    except ValueError:
        pass
    else:
        raise AssertionError("A certificate without the advertised IP was accepted")
    SUB["tls_context"](cert, key, ip_address("::1"))

    context = SUB["tls_context"](cert, key, ip_address("127.0.0.1"))
    with SUB["SubscriptionServer"](("127.0.0.1", 0), state_file, token, context) as server:
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()
        base = f"https://127.0.0.1:{server.server_port}"
        origin = f"{base}/sub/{token}"
        opener = build_opener(ProxyHandler({}), HTTPSHandler(context=ssl.create_default_context(cafile=str(cert))))
        try:
            assert_status(opener, f"{base}/sub/{'X' * 43}/v2rayn.txt", 404)
            assert_status(opener, f"{origin}/manager.json", 404)
            with opener.open(Request(f"{origin}/sing-box.json", method="HEAD"), timeout=5) as head:
                assert head.read() == b"" and int(head.headers["Content-Length"]) > 0
            with opener.open(f"{origin}/sing-box.json", timeout=5) as response:
                assert response.headers["Cache-Control"] == "private, no-store"
                data = response.read()
                assert b"private-reality-key" not in data and b"private-cloudflare-token" not in data
                config = json.loads(data)
                assert len(config["outbounds"][0]["outbounds"]) == 13
                assert next(n for n in config["outbounds"] if n["type"] == "naive")["tls"]["server_name"] == "tls.example.com"
            with opener.open(f"{origin}/clash.yaml", timeout=5) as response:
                yaml = response.read().decode("utf-8")
                assert '"type": "snell"' in yaml and '"mode": "unshaped"' in yaml
                assert "naive-pass" not in yaml and "reality-pass" not in yaml
            with opener.open(f"{origin}/v2rayn.txt?refresh=1", timeout=5) as response:
                links = [urlsplit(link) for link in base64.b64decode(response.read()).decode("utf-8").splitlines()]
                assert len(links) == 10
                ipv6_ss = next(link for link in links if link.scheme == "ss" and link.hostname == "2001:db8::20")
                assert unquote(ipv6_ss.password) == "abc+/=="
                argo = next(link for link in links if link.hostname == "192.0.2.30")
                assert argo.port == 443 and parse_qs(argo.query)["host"] == ["argo.example.com"]
                anytls = next(link for link in links if link.scheme == "anytls" and link.port == 24443)
                assert parse_qs(anytls.query)["security"] == ["tls"]
            updated = work / "updated.json"
            updated.write_text(json.dumps(dict(STATE, ws_port=35555)), encoding="utf-8")
            updated.replace(state_file)
            with opener.open(f"{origin}/sing-box.json", timeout=5) as response:
                profile = json.load(response)
                assert any(node.get("server_port") == 35555 for node in profile["outbounds"])
            state_file.write_text("{}", encoding="utf-8")
            assert_status(opener, f"{origin}/clash.yaml", 503)
        finally:
            server.shutdown()
            thread.join(timeout=5)

print("PASS: authenticated HTTPS IP subscriptions, client formats, TLS IP SAN, and live state refresh")
