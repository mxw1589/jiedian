#!/usr/bin/env python3
"""Exercise real HTTPS requests and client subscription formats with synthetic nodes."""

import base64
from contextlib import redirect_stderr, redirect_stdout
import hashlib
from io import StringIO
from ipaddress import ip_address
import json
from pathlib import Path
import os
import runpy
import socket
import ssl
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Thread
from types import SimpleNamespace
from unittest.mock import MagicMock, Mock, patch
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
    "enabled_naive": True, "naive_port": 24448, "naive_username": "naive:user@x", "naive_password": "naive:pass@/ with%chars",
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


trojan_state = dict(STATE, enabled_trojan=True, trojan_password="test-only", trojan_port=30443)
trojans = [n for n in SUB["installed_nodes"](trojan_state) if n["type"] == "trojan"]
assert {n["server"] for n in trojans} == {STATE["origin_addr"], STATE["origin_ipv6"]}
for node in trojans:
    uri = urlsplit(SUB["v2rayn_uri"](node))
    assert (uri.scheme, uri.hostname, uri.port, uri.username) == ("trojan", node["server"], 30443, "test-only")
    assert parse_qs(uri.query)["sni"] == [STATE["tls_domain"]]
    proxy = SUB["mihomo_proxy"](node)
    assert proxy["password"] == node["password"] and proxy["sni"] == node["tls"]["server_name"]
assert not any(n["type"] == "trojan" for n in SUB["installed_nodes"](STATE))

nodes = SUB["installed_nodes"](dict(STATE, node_ip_mode="ipv6"))
assert all("192.0.2." not in node["server"] for node in nodes if "transport" not in node)
assert [node["server"] for node in nodes if node["tag"].endswith("ws+tls-argo")] == [
    STATE["argo_server"],
]
direct_ws = [node for node in nodes if node["tag"].endswith("ws+tls")]
assert [node["server"] for node in direct_ws] == [STATE["ws_server"]]
assert direct_ws[0]["tls"]["server_name"] == STATE["tls_domain"]
assert direct_ws[0]["transport"]["headers"]["Host"] == STATE["ws_host"]
argo_ws = next(node for node in nodes if node["tag"].endswith("ws+tls-argo"))
assert argo_ws["tls"]["server_name"] == argo_ws["transport"]["headers"]["Host"] == STATE["argo_host"]
assert next(node for node in nodes if node["type"] == "naive")["server"] == "2001:db8::20"
default_ws = dict(STATE, ws_server=STATE["tls_domain"])
assert [node["server"] for node in SUB["installed_nodes"](default_ws) if node["tag"].endswith("ws+tls")] == [
    STATE["tls_domain"],
]
ipv6_ws = dict(default_ws, node_ip_mode="ipv6", origin_addr="ipv4.example.test", ws_server="192.0.2.30")
assert [node["server"] for node in SUB["installed_nodes"](ipv6_ws) if node["tag"].endswith("ws+tls")] == [
    "192.0.2.30",
]
assert [node["server"] for node in SUB["installed_nodes"](dict(ipv6_ws, origin_ipv6="")) if node["tag"].endswith("ws+tls")] == [
    "192.0.2.30",
]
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
    assert output.getvalue().strip().split("\n\n") == [
        f"{client}\nhttps://[2001:db8::20]:18443/sub/{token}/{filename}"
        for filename, (client, *_rest) in SUB["FORMATS"].items()
    ]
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
            check_args = SimpleNamespace(cert=cert, ip=ip_address("127.0.0.1"),
                                         listen=None, port=server.server_port, state=state_file)
            handler = SUB["SubscriptionHandler"]
            do_head = handler.do_HEAD
            checked_formats = []

            def record_head(request):
                checked_formats.append(request.path.rsplit("/", 1)[-1])
                do_head(request)

            real_getaddrinfo = socket.getaddrinfo

            def fixture_getaddrinfo(host, port, *args, **kwargs):
                if host == STATE["tls_domain"]:
                    return [
                        (socket.AF_INET, socket.SOCK_STREAM, socket.IPPROTO_TCP, "",
                         (STATE["origin_addr"], port)),
                        (socket.AF_INET6, socket.SOCK_STREAM, socket.IPPROTO_TCP, "",
                         (STATE["origin_ipv6"], port, 0, 0)),
                    ]
                return real_getaddrinfo(host, port, *args, **kwargs)

            # Make readiness checks deterministic/offline: only the configured
            # VPS origin addresses are returned for the synthetic test domain.
            with patch.object(handler, "do_HEAD", record_head), patch.object(
                socket, "getaddrinfo", fixture_getaddrinfo
            ):
                SUB["wait_for_https"](check_args, token)
            assert checked_formats == list(SUB["FORMATS"])
            assert_status(opener, f"{base}/sub/{'X' * 43}/v2rayn.txt", 404)
            assert_status(opener, f"{origin}/manager.json", 404)
            with opener.open(Request(f"{origin}/sing-box.json", method="HEAD"), timeout=5) as head:
                assert head.read() == b"" and int(head.headers["Content-Length"]) > 0
            with opener.open(f"{origin}/sing-box.json", timeout=5) as response:
                assert response.headers["Cache-Control"] == "private, no-store"
                data = response.read()
                assert b"private-reality-key" not in data and b"private-cloudflare-token" not in data
                copied = subprocess.check_output(
                    [sys.executable, str(ROOT / "scripts" / "sb-subscription.py"), "export", "--state", str(state_file)]
                )
                assert copied == data
                config = json.loads(data)
                selectable = config["outbounds"][0]["outbounds"]
                assert config["outbounds"][0]["default"] == selectable[0]
                assert len(set(selectable)) == len(selectable)
                assert {node["server"] for node in config["outbounds"] if "transport" in node} == {STATE["ws_server"], STATE["argo_server"]}
                assert selectable == [node["tag"] for node in config["outbounds"][1:-1]]
                assert not any(node["type"] == "urltest" for node in config["outbounds"])
                assert "gstatic.com/generate_204" not in json.dumps(config)
                assert {node["server"] for node in config["outbounds"] if node["type"] == "naive"} == {STATE["origin_addr"], STATE["origin_ipv6"]}
                assert all("insecure" not in node and "insecure" not in node.get("tls", {}) for node in config["outbounds"] if node["type"] == "naive")
                assert config["inbounds"] == [{"type": "mixed", "tag": "mixed-in", "listen": "127.0.0.1", "listen_port": 2080, "set_system_proxy": True}]
                assert next(n for n in config["outbounds"] if n["type"] == "naive")["tls"]["server_name"] == "tls.example.com"
                snell = [n for n in config["outbounds"] if n["type"] == "snell"]
                assert len(snell) == 2 and all(n["version"] == 6 and n["mode"] == "unshaped" for n in snell)
            with opener.open(f"{origin}/naive.json", timeout=5) as response:
                naive_config = json.load(response)
            naive_nodes = [node for node in naive_config["outbounds"] if node["type"] == "naive"]
            assert {node["server"] for node in naive_nodes} == {STATE["origin_addr"], STATE["origin_ipv6"]}
            assert all(node["tls"]["server_name"] == "tls.example.com" for node in naive_nodes)

            # The Naive JSON renderer must use only the configured VPS origin
            # addresses, never a domain or an unrelated CDN/edge IP.
            malicious_domain = dict(naive_nodes[0], server="proxy.example.com")
            malicious_edge = dict(naive_nodes[0], server="104.21.64.103")
            legacy_naive = dict(naive_nodes[0], insecure=False, tls={**naive_nodes[0]["tls"], "insecure": False})
            mixed_export = json.loads(SUB["naive_json"](
                naive_nodes + [malicious_domain, malicious_edge, legacy_naive], STATE
            ))
            mixed_export_nodes = [n for n in mixed_export["outbounds"] if n["type"] == "naive"]
            assert {n["server"] for n in mixed_export_nodes} == {STATE["origin_addr"], STATE["origin_ipv6"]}
            assert all(n["tls"]["server_name"] == STATE["tls_domain"] for n in mixed_export_nodes)
            assert all("insecure" not in n and "insecure" not in n["tls"] for n in mixed_export_nodes)
            assert SUB["naive_json"]([malicious_domain], STATE) is None
            assert SUB["naive_json"]([malicious_edge], STATE) is None
            assert SUB["naive_json"](naive_nodes, dict(STATE, origin_addr="proxy.example.com", origin_ipv6="")) is None
            wrong_family_state = dict(STATE, origin_ipv6=STATE["origin_addr"])
            wrong_family_export = json.loads(SUB["naive_json"](naive_nodes, wrong_family_state))
            assert {n["server"] for n in wrong_family_export["outbounds"] if n["type"] == "naive"} == {STATE["origin_addr"]}
            assert SUB["naive_json"](naive_nodes, dict(STATE, node_ip_mode="ipv4")) is not None
            ipv4_only_export = json.loads(SUB["naive_json"](naive_nodes, dict(STATE, node_ip_mode="ipv4")))
            assert {n["server"] for n in ipv4_only_export["outbounds"] if n["type"] == "naive"} == {STATE["origin_addr"]}
            assert SUB["naive_json"](naive_nodes, dict(STATE, node_ip_mode="ipv6")) is not None
            ipv6_only_export = json.loads(SUB["naive_json"](naive_nodes, dict(STATE, node_ip_mode="ipv6")))
            assert {n["server"] for n in ipv6_only_export["outbounds"] if n["type"] == "naive"} == {STATE["origin_ipv6"]}
            assert {node["type"] for node in naive_config["outbounds"]} == {"selector", "naive", "direct"}
            assert naive_config["outbounds"][0]["outbounds"] == [node["tag"] for node in naive_nodes]
            # The legacy URI endpoint is retired: its URI host would become
            # the client's Naive server field and cannot carry an independent SNI.
            assert "naive.txt" not in SUB["FORMATS"]
            try:
                opener.open(f"{origin}/naive.txt", timeout=5)
            except HTTPError as error:
                with error:
                    assert error.code == 410
                    assert "naive.json" in error.read().decode("utf-8")
            else:
                raise AssertionError("legacy naive.txt URI endpoint must return HTTP 410")
            with opener.open(f"{origin}/clash.yaml", timeout=5) as response:
                yaml = response.read().decode("utf-8")
                records = [json.loads(line[4:]) for line in yaml.splitlines() if line.startswith("  - {")]
                assert {proxy["type"] for proxy in records[:-1]} == {"ss", "anytls", "vless"}
                assert records[-1]["proxies"] == [proxy["name"] for proxy in records[:-1]]
                assert STATE["snell_v6_psk"] not in yaml
                assert "naive:pass@/ with%chars" not in yaml and "reality-pass" not in yaml
            with opener.open(f"{origin}/mihomo.yaml", timeout=5) as response:
                assert response.headers["Content-Type"].startswith("application/yaml")
                records = [json.loads(line[4:]) for line in response.read().decode("utf-8").splitlines()
                           if line.startswith("  - {")]
                snell = [proxy for proxy in records[:-1] if proxy["type"] == "snell"]
                assert {proxy["server"] for proxy in snell} == {STATE["origin_addr"], STATE["origin_ipv6"]}
                assert all(proxy["version"] == 6 and proxy["mode"] == "unshaped" and proxy["udp"] is True
                           and proxy["psk"] == STATE["snell_v6_psk"] and proxy["port"] == STATE["snell_v6_port"]
                           for proxy in snell)
                assert records[-1]["proxies"] == [proxy["name"] for proxy in records[:-1]]
            with opener.open(f"{origin}/v2rayn.txt?refresh=1", timeout=5) as response:
                links = [urlsplit(link) for link in base64.b64decode(response.read()).decode("utf-8").splitlines()]
                assert {link.hostname for link in links if parse_qs(link.query).get("type") == ["ws"]} == {STATE["ws_server"], STATE["argo_server"]}
                ipv6_ss = next(link for link in links if link.scheme == "ss" and link.hostname == "2001:db8::20")
                assert unquote(ipv6_ss.password) == "abc+/=="
                argo = next(link for link in links if link.hostname == "192.0.2.30")
                assert argo.port == 443 and parse_qs(argo.query)["host"] == ["argo.example.com"]
                assert parse_qs(argo.query)["alpn"] == ["http/1.1"]
                anytls = next(link for link in links if link.scheme == "anytls" and link.port == 24443)
                assert parse_qs(anytls.query)["security"] == ["tls"]
            updated = work / "updated.json"
            updated.write_text(json.dumps(dict(STATE, ws_port=35555)), encoding="utf-8")
            updated.replace(state_file)
            with opener.open(f"{origin}/sing-box.json", timeout=5) as response:
                profile = json.load(response)
                assert any(node.get("server_port") == 35555 for node in profile["outbounds"])
            disabled = {key: False for key in STATE if key.startswith("enabled_") and key != "enabled_snell_v6"}
            snell_only = dict(STATE, **disabled)
            state_file.write_text(json.dumps(snell_only), encoding="utf-8")
            SUB["wait_for_https"](check_args, token)
            assert_status(opener, f"{origin}/clash.yaml", 503)
            with opener.open(f"{origin}/mihomo.yaml", timeout=5) as response:
                records = [json.loads(line[4:]) for line in response.read().decode("utf-8").splitlines()
                           if line.startswith("  - {")]
                assert len(records) == 3 and all(proxy["type"] == "snell" for proxy in records[:-1])
            with opener.open(f"{origin}/sing-box.json", timeout=5) as response:
                assert {node["type"] for node in json.load(response)["outbounds"]} == {"selector", "snell", "direct"}
        finally:
            server.shutdown()
            thread.join(timeout=5)

    state_file.write_text(json.dumps(STATE), encoding="utf-8")
    scope = SUB["main"].__globals__
    real_run = subprocess.run
    simulated_os = Mock(wraps=os, name="simulated-linux")
    simulated_os.name = "posix"
    simulated_os.geteuid = lambda: 0
    if not hasattr(os, "fchmod"):
        simulated_os.fchmod = Mock()
    fcntl = SimpleNamespace(flock=Mock(), LOCK_EX=2)
    for manager, service_id, enable, service_command in (
        ("systemctl", "sb-manager-subscription.service", ["systemctl", "enable", "sb-manager-subscription"],
         lambda action: ["systemctl", action, "sb-manager-subscription"]),
        ("rc-service", "sb-manager-subscription", ["rc-update", "add", "sb-manager-subscription", "default"],
         lambda action: ["rc-service", "sb-manager-subscription", action]),
    ):
        commands = []
        token_file.write_text(f"{token}\n", encoding="ascii")
        token_file.chmod(0o600)
        unit = work / service_id
        installed_script = work / f"installed {manager}"
        config = work / f"{manager}.json"
        active = False

        def fake_run(command, **kwargs):
            if command[0] == "openssl":
                return real_run(command, **kwargs)
            commands.append(command)
            if command == service_command("is-active" if manager == "systemctl" else "status"):
                return subprocess.CompletedProcess(command, 0 if active else 3)
            return subprocess.CompletedProcess(command, 0)

        backend = (unit, 0o755, "test unit\n", [manager], enable)
        health = Mock()
        with patch.dict(scope, {"APP_DIR": work, "SERVICE_CONFIG": config, "SERVICE_EXEC": installed_script,
                                "os": simulated_os, "service_files": lambda: backend, "wait_for_https": health,
                                "create_token": lambda _: token}), \
             patch.dict(sys.modules, {"fcntl": fcntl}), patch.object(subprocess, "run", side_effect=fake_run):
            args = ["install", "--ip", "127.0.0.1", "--public-port", "18443", "--cert", str(cert),
                    "--key", str(key), "--state", str(state_file), "--token-file", str(token_file)]
            with redirect_stdout(StringIO()) as installed:
                SUB["main"](args)
            with patch.dict(scope, {"os": os}), redirect_stdout(StringIO()) as displayed:
                SUB["main"](["urls"])
            assert installed.getvalue() == displayed.getvalue()
            urls = [urlsplit(line) for line in displayed.getvalue().splitlines() if line.startswith("https://")]
            assert [url.path.rsplit("/", 1)[-1] for url in urls] == list(SUB["FORMATS"])
            assert all(url.netloc == "127.0.0.1:18443" for url in urls)
            source = (ROOT / "scripts/sb-subscription.py").read_bytes()
            assert installed_script.read_bytes() == source.replace(b"\r\n", b"\n")
            assert unit.read_text(encoding="utf-8") == "test unit\n"
            assert service_command("start") in commands and commands[-1] == enable
            health.assert_called_once()
            assert health.call_args[0][1] == token

            with patch.dict(scope, {"SubscriptionServer": MagicMock()}), redirect_stdout(StringIO()) as log:
                SUB["main"](["run-service"])
            assert not log.getvalue()
            with patch.dict(scope, {"tls_context": Mock(), "wait_for_https": Mock(),
                                    "read_token": lambda _path: token}), redirect_stdout(StringIO()) as checked:
                SUB["main"](["check", "--quiet"])
            assert not checked.getvalue()
            with patch.dict(scope, {"rotate_service_token": Mock(return_value=token)}), redirect_stdout(StringIO()) as rotated_output:
                SUB["main"](["rotate", "--quiet"])
            assert not rotated_output.getvalue()
            with patch.dict(scope, {"rotate_service_token": Mock(side_effect=KeyboardInterrupt)}), \
                 redirect_stderr(StringIO()) as diagnostics:
                try:
                    SUB["main"](["rotate"])
                except SystemExit as error:
                    assert error.code == 130
                else:
                    raise AssertionError("An interrupted rotation reported success")
            assert "已中断" in diagnostics.getvalue()

            active = True
            with redirect_stdout(StringIO()) as quiet:
                SUB["main"](["install", "--quiet"])
            assert not quiet.getvalue() and service_command("restart") in commands
            original = config.read_bytes()
            health.side_effect = OSError("simulated bind failure")
            commands.clear()
            with redirect_stdout(StringIO()) as failed, redirect_stderr(StringIO()) as diagnostics:
                try:
                    SUB["main"](args + ["--port", "19443"])
                except SystemExit as error:
                    assert error.code == 1
                else:
                    raise AssertionError("Expected failed managed reconfiguration")
            assert not failed.getvalue() and config.read_bytes() == original
            assert "simulated bind failure" in diagnostics.getvalue()
            assert service_command("restart") in commands and service_command("stop") in commands
            assert commands[-1] == service_command("start") and enable not in commands

    if os.name == "nt":
        class PrivateTokenPath(type(token_file)):
            def stat(self):
                return SimpleNamespace(st_mode=0o100600)
        token_file = PrivateTokenPath(token_file)
    old_token = SUB["read_token"](token_file)
    rotate_args = SimpleNamespace(state=state_file, cert=cert, key=key, ip=ip_address("127.0.0.1"),
                                  token_file=token_file, listen=None, port=18443)
    with patch.dict(scope, {"APP_DIR": work, "os": simulated_os,
                            "subscription_service_manager": lambda: ["systemctl"],
                            "subscription_service_active": lambda _manager: True,
                            "subscription_service_action": Mock(),
                            "wait_for_https": lambda _args, candidate: (_ for _ in ()).throw(
                                AssertionError("health check did not see the new token"))
                            if SUB["read_token"](token_file) != candidate else None}), \
         patch.dict(sys.modules, {"fcntl": fcntl}):
        rotated = SUB["rotate_service_token"](rotate_args)
    assert rotated != old_token and SUB["read_token"](token_file) == rotated
    if os.name == "posix":
        assert token_file.stat().st_mode & 0o777 == 0o600
    with SUB["SubscriptionServer"](("127.0.0.1", 0), state_file, rotated, context) as rotated_server:
        rotated_thread = Thread(target=rotated_server.serve_forever, daemon=True)
        rotated_thread.start()
        rotated_base = f"https://127.0.0.1:{rotated_server.server_port}"
        rotated_opener = build_opener(ProxyHandler({}), HTTPSHandler(context=ssl.create_default_context(cafile=str(cert))))
        try:
            assert_status(rotated_opener, f"{rotated_base}/sub/{old_token}/sing-box.json", 404)
            with rotated_opener.open(f"{rotated_base}/sub/{rotated}/sing-box.json", timeout=5) as response:
                assert response.status == 200
        finally:
            rotated_server.shutdown()
            rotated_thread.join(timeout=5)

    restored_token = rotated
    health_calls = []
    def fail_new_token_then_accept_old(_args, candidate):
        health_calls.append(candidate)
        if candidate != restored_token:
            raise OSError("simulated new endpoint health failure")

    with patch.dict(scope, {"APP_DIR": work, "os": simulated_os,
                            "subscription_service_manager": lambda: ["systemctl"],
                            "subscription_service_active": lambda _manager: True,
                            "subscription_service_action": Mock(),
                            "wait_for_https": fail_new_token_then_accept_old}), \
         patch.dict(sys.modules, {"fcntl": fcntl}):
        try:
            SUB["rotate_service_token"](rotate_args)
        except OSError as error:
            assert "simulated new endpoint health failure" in str(error)
        else:
            raise AssertionError("Expected a failed rotation to roll back")
    assert SUB["read_token"](token_file) == restored_token
    assert len(health_calls) == 2 and health_calls[0] != restored_token and health_calls[1] == restored_token
    print("PASS: subscription token rotation revokes the old token and restores it on health-check failure")

print("PASS: authenticated HTTPS IP subscriptions, client formats, live state refresh, service install and rollback")

manager = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")
assert "1) show_nodes with-subscriptions with-copy ;;" in manager
assert "28) update_and_apply || true ;;" in manager
assert "5) rotate_subscription_address || true ;;" in manager
assert 'sb-manager subscription {setup|update|rotate}' in manager
assert "SUBSCRIPTION_DEFAULT_NODE=1" in manager
assert "SUBSCRIPTION_TOKEN_ROTATION=1" in manager
assert "SUBSCRIPTION_FORMAT_UPDATER=1" in manager
assert "ensure_subscription_rotation_support" in manager
assert 'load_state; show_nodes with-subscriptions with-copy; return $?' in manager
display = manager[manager.index("show_subscription_links() {"):manager.index("\noverlay_install() {")]
with TemporaryDirectory(prefix="jiedian-node-subscriptions-") as work:
    work = Path(work)
    harness = work / "nodes.sh"
    setup = """
set -eu
APP_DIR=.
SUBSCRIPTION_BIN=./sb-subscription
ORIGIN_ADDR= ORIGIN_IPV6= WS_PATH= WS_SERVER=
ENABLE_SS2022=0 ENABLE_ANYTLS=0 ENABLE_ANYTLS_REALITY=0 ENABLE_VLESS_REALITY=0
ENABLE_WS_TLS=0 ENABLE_WS_ARGO=0 ENABLE_NAIVE=0 ENABLE_SNELL_V6=0 ENABLE_TUIC=0 TUIC_PORT= TUIC_UUID= TUIC_PASSWORD= TUIC_CONGESTION_CONTROL=bbr
msg() { printf '\\n%s\\n' "$*"; }
node_ip_mode_label() { printf 'dual'; }
write_naive_client_json() { :; }
write_snell_v6_client_json() { :; }
"""
    harness.write_bytes((setup + display + '\nshow_nodes "$@"\n').encode())

    def show(*args):
        return subprocess.run(["sh", harness.name, *args], cwd=work, check=True, encoding="utf-8", capture_output=True).stdout

    missing = show("with-subscriptions")
    assert missing.index("订阅服务尚未安装") < missing.index("sing-box 节点信息")
    helper = work / "sb-subscription"
    urls = [f"https://192.0.2.20:8443/sub/{'X' * 43}/{filename}" for filename in SUB["FORMATS"]]
    helper.write_bytes(('#!/bin/sh\ntest "$1" = urls || exit 2\nprintf "%s\\n" ' + " ".join(urls) + "\n").encode())
    helper.chmod(0o700)
    output = show("with-subscriptions")
    for url in urls:
        assert output.index("HTTPS 订阅链接") < output.index(url) < output.index("sing-box 节点信息")
        assert url not in (work / "nodes.txt").read_text(encoding="utf-8")
    assert "HTTPS 订阅链接" not in show()
    clipboard = SUB["sing_box_json"](SUB["installed_nodes"](STATE))
    (work / "clipboard.json").write_bytes(clipboard)
    harness.write_bytes((setup + display + '\ncopy_nodes() { cat clipboard.json; }\nshow_nodes "$@"\n').encode())
    combined = show("with-subscriptions", "with-copy")
    marker = "批量导入 Karing / sing-box"
    assert combined.index(urls[0]) < combined.index("sing-box 节点信息") < combined.index(marker)
    copied = combined[combined.index(marker):].split("\n", 1)[1]
    assert copied.encode("utf-8") == clipboard
    assert any(node["type"] == "naive" for node in json.loads(copied)["outbounds"])
    naive_setup = setup + """
ENABLE_NAIVE=1
TLS_DOMAIN=tls.example.com
NAIVE_PORT=24448
node_tag_single() { printf 'test-naive'; }
write_naive_client_json() { NAIVE_CLIENT_SERVER=192.0.2.20; }
"""
    harness.write_bytes((naive_setup + display + '\ncopy_nodes() { cat clipboard.json; }\nshow_nodes "$@"\n').encode())
    lines = show("with-subscriptions", "with-copy").splitlines()
    singles = [json.loads(line) for line in lines if line.startswith('{"log"')]
    original_nodes = [node for node in json.loads(copied)["outbounds"] if node["type"] == "naive"]
    assert [profile["outbounds"][1] for profile in singles] == original_nodes
    for profile in singles:
        selector, naive, direct = profile["outbounds"]
        assert selector["outbounds"] == [naive["tag"]] and selector["default"] == naive["tag"]
        assert direct["type"] == "direct" and profile["route"]["final"] == selector["tag"]



    harness.write_bytes((setup + display + """
warn() { printf '%s\\n' "$*" >&2; }
setup_ip_subscriptions() { return "${SETUP_FAILURE:-0}"; }
show_install_results
""").encode())
    report = work / "install.results"
    env = dict(os.environ, SB_INSTALL_RESULTS_FILE=report.name)
    assert not subprocess.run(["sh", harness.name], cwd=work, env=env, check=True, capture_output=True).stdout
    completed = report.read_text(encoding="utf-8")
    assert urls[0] in completed and "sing-box 节点信息" in completed
    subprocess.run(["sh", harness.name], cwd=work, env=dict(env, SETUP_FAILURE="1"), check=True)
    failed_report = report.read_text(encoding="utf-8")
    assert "订阅未能启用" in failed_report and "sing-box 节点信息" in failed_report
    assert urls[0] not in failed_report

    harness.write_bytes((setup + display + '\nshow_nodes "$@"\n').encode())
    helper.write_bytes(f"#!/bin/sh\nprintf '%s\\n' {urls[0]}\nexit 1\n".encode())
    failed = show("with-subscriptions")
    assert "无法读取订阅链接" in failed and "sing-box 节点信息" in failed and urls[0] not in failed

print("PASS: menu and CLI subscriptions precede node output, including when setup is missing or broken")

def shell_function(name, next_name):
    start = manager.index(f"\n{name}()")
    return manager[start:manager.index(f"\n{next_name}()", start)]


assert manager.count("\n    show_install_results\n") == 3
assert 'if [ "${1:-}" = subscription ]; then' in manager
payload = (ROOT / "scripts/sb-subscription.py").read_bytes()
helper_hash = hashlib.sha256(payload).hexdigest()
assert f"SUBSCRIPTION_SHA256='{helper_hash}'" in manager
with TemporaryDirectory(prefix="jiedian-auto-subscriptions-") as work:
    work = Path(work)
    (work / "helper.py").write_bytes(payload)
    harness = work / "setup.sh"
    test_setup = f"""
set -eu
APP_DIR=.
SUBSCRIPTION_BIN=./helper.py
SUBSCRIPTION_SHA256='{helper_hash}'
MANAGER_RAW_BASE=https://example.invalid
warn() {{ printf '%s\\n' "$*" >&2; }}
node_mode_allows_ipv4() {{ [ "${{NODE_IP_MODE:-dual}}" != ipv6 ]; }}
node_mode_allows_ipv6() {{ [ "${{NODE_IP_MODE:-dual}}" != ipv4 ]; }}
native_route_source() {{ :; }}
detect_origin_ip() {{ if [ "$1" = 6 ]; then printf '2606:4700:4700::1111'; else printf '1.1.1.1'; fi; }}
valid_port() {{ [ "$1" -ge 1024 ] && [ "$1" -le 65535 ]; }}
port_is_available() {{ [ "$1" != 8443 ]; }}
pick_random_range_port() {{ printf '24443'; }}
curl() {{ while [ "$1" != -o ]; do shift; done; printf 'bad helper' > "$2"; }}
python3() {{
    if [ "$1" = -c ]; then "$JIEDIAN_TEST_PYTHON" "$@"; return; fi
    shift
    printf '%s\\n' "$@"
}}
"""
    imports = shell_function("first_public_subscription_ip", "issue_subscription_certificate")
    imports += shell_function("setup_ip_subscriptions", "show_subscription_links")
    body = """
issue_subscription_certificate() { printf 'cert %s\\n' "$1"; return "${SIMULATE_ACME_FAILURE:-0}"; }
setup_ip_subscriptions
"""
    harness.write_bytes((test_setup + imports + body).encode())

    def auto_setup(**settings):
        env = dict(os.environ, JIEDIAN_TEST_PYTHON=sys.executable.replace("\\", "/"), **settings)
        return subprocess.run(["sh", harness.name], cwd=work, encoding="utf-8", capture_output=True, env=env)

    auto = auto_setup(ORIGIN_ADDR="172.26.8.101", NODE_IP_MODE="ipv6", SB_SUBSCRIPTION_PUBLIC_PORT="34443")
    assert auto.returncode == 0, auto.stderr
    assert auto.stdout.splitlines() == [
        "cert 2606:4700:4700::1111", "install", "--quiet", "--ip", "2606:4700:4700::1111", "--port", "24443",
        "--cert", "./subscription-cert/2606:4700:4700::1111/fullchain.pem", "--key",
        "./subscription-cert/2606:4700:4700::1111/privkey.pem", "--public-port", "34443",
    ]
    private = auto_setup(SB_SUBSCRIPTION_IP="172.26.8.101")
    assert private.returncode == 1 and not private.stdout
    failure = auto_setup(SIMULATE_ACME_FAILURE="1")
    assert failure.returncode == 1 and failure.stdout.splitlines() == ["cert 1.1.1.1"]
    (work / "subscription.json").write_text("{}", encoding="utf-8")
    reuse = auto_setup()
    assert reuse.returncode == 0 and reuse.stdout.splitlines() == ["install", "--quiet"]
    (work / "helper.py").write_bytes(b"bad helper")
    tampered = auto_setup()
    assert tampered.returncode == 1 and "SHA-256" in tampered.stderr and not tampered.stdout
    # Tsubasa-only mode defaults to IPv4, but the HTTPS subscription endpoint
    # can still use IPv6 on a mixed/IPv6-only host; the feed resolves its node
    # address separately from /etc/tsubasa/manager.json.
    (work / "helper.py").write_bytes(payload)
    (work / "subscription.json").unlink(missing_ok=True)
    tsubasa_config = work / "tsubasa-exit.toml"
    tsubasa_config.write_text('mode = "server"\n', encoding="utf-8")
    tsubasa = auto_setup(TSUBASA_CONFIG=str(tsubasa_config), NODE_IP_MODE="ipv4")
    assert tsubasa.returncode == 0, tsubasa.stderr
    assert tsubasa.stdout.splitlines()[0] == "cert 1.1.1.1" and tsubasa.stdout.splitlines()[1:5] == ["install", "--quiet", "--ip", "1.1.1.1"], tsubasa.stdout
    (work / "subscription.json").unlink(missing_ok=True)
    tsubasa_override = auto_setup(TSUBASA_CONFIG=str(tsubasa_config), NODE_IP_MODE="ipv4", SB_TSUBASA_LINK_HOST="vpn.example.com")
    assert tsubasa_override.returncode == 0 and "--tsubasa-host\nvpn.example.com" in tsubasa_override.stdout, tsubasa_override.stdout
    (work / "subscription.json").unlink(missing_ok=True)
    tsubasa_ipv6 = auto_setup(TSUBASA_CONFIG=str(tsubasa_config), NODE_IP_MODE="ipv6")
    assert tsubasa_ipv6.returncode == 0, tsubasa_ipv6.stderr
    assert tsubasa_ipv6.stdout.splitlines()[0] == "cert 2606:4700:4700::1111"

print("PASS: automatic subscription installation, IPv4/IPv6 IP feeds, Tsubasa-only setup, saved configuration, and failure handling")

with TemporaryDirectory(prefix="jiedian-subscription-renewal-") as work:
    work = Path(work)
    harness = work / "renew.sh"
    test_setup = """
set -eu
APP_DIR=.
OS_FAMILY=debian
SERVICE_KIND=systemd
SUBSCRIPTION_SERVICE=sb-manager-subscription
SUBSCRIPTION_RENEWAL=./subscription-cron
if [ "$1" = nt ]; then
    install() { shift 3; mkdir -p "$@"; }
    chmod() { :; }
fi
grep() { :; }
mkdir -p bin
printf '#!/bin/sh\nexit 0\n' > bin/apt-get
chmod 0700 bin/apt-get
PATH="$PWD/bin:$PATH"
export PATH
debian_install_packages() { apt-get install -y "$@"; }
install_acme() { :; }
msg() { :; }
port_listening() { [ "$1" = "${BUSY_TCP_PORT:-}" ]; }
run_with_timeout() {
    printf '%s\\n' "$@" >> acme-args
    if [ "$3" = --issue ]; then return 2; fi
    while [ "$1" != --key-file ]; do shift; done
    printf 'key' > "$2"
    printf 'cert' > "$4"
}
"""
    issue = shell_function("issue_subscription_certificate", "setup_ip_subscriptions")
    harness.write_bytes((test_setup + issue + '\nissue_subscription_certificate 1.1.1.1\n').encode())
    stub_bin = work / "bin"
    stub_bin.mkdir()
    apt_stub = stub_bin / "apt-get"
    apt_stub.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
    apt_stub.chmod(0o755)
    test_env = dict(os.environ, PATH=f"{stub_bin}{os.pathsep}{os.environ.get('PATH', '')}")
    subprocess.run(["sh", harness.name, os.name], cwd=work, check=True, env=test_env)
    args = (work / "acme-args").read_text(encoding="utf-8").splitlines()
    assert args[args.index("--certificate-profile") + 1] == "shortlived"
    assert "--alpn" in args and "--standalone" not in args
    assert args[args.index("--days") + 1] == "3" and "--listen-v4" in args
    assert args[args.index("--config-home") + 1] == "./subscription-acme"
    assert "systemctl restart sb-manager-subscription" in args[args.index("--reloadcmd") + 1]
    assert "23 4,16 * * * root" in (work / "subscription-cron").read_text(encoding="utf-8")
    assert not list(work.glob("subscription-cron.*"))
    (work / "acme-args").unlink()
    subprocess.run(["sh", harness.name, os.name], cwd=work, check=True, env=dict(test_env, BUSY_TCP_PORT="443"))
    http_args = (work / "acme-args").read_text(encoding="utf-8").splitlines()
    assert "--standalone" in http_args and "--alpn" not in http_args

print("PASS: short-lived IP certificate reuse and dedicated automatic renewal")
