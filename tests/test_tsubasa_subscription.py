#!/usr/bin/env python3
"""Exercise the IP-hosted Yamabiko/Tsubasa subscription feed."""
from contextlib import redirect_stdout
from io import StringIO
from ipaddress import ip_address
from pathlib import Path
import os
import runpy
import ssl
import subprocess
import sys
from tempfile import TemporaryDirectory
from threading import Thread
from urllib.error import HTTPError
from urllib.request import HTTPSHandler, ProxyHandler, build_opener

ROOT = Path(__file__).resolve().parents[1]
SUB = runpy.run_path(str(ROOT / "scripts/sb-subscription.py"))
G = SUB["tsubasa_subscription"].__globals__


def request_status(opener, url, expected):
    try:
        response = opener.open(url, timeout=5)
    except HTTPError as error:
        assert error.code == expected, (url, error.code, error.read())
        return error
    assert response.status == expected, (url, response.status)
    return response


with TemporaryDirectory(prefix="jiedian-tsubasa-feed-") as temp:
    work = Path(temp)
    config = work / "exit.toml"
    peers = work / "peers.toml"
    binary = work / "tsubasa-tun"
    metadata = work / "tsubasa-manager.json"
    missing_state = work / "manager.json"
    config.write_text(
        'mode = "server"\nlisten = ":15300"\npeers = "/etc/tsubasa/peers.toml"\n',
        encoding="utf-8",
    )
    peers.write_text(
        '# test fixture\n[device1]\npassword = "' + "a" * 64 + '"\nips = ["10.9.0.2"]\n\n'
        '[laptop]\npassword = "' + "b" * 64 + '"\nips = ["10.9.0.3"]\n',
        encoding="utf-8",
    )
    peers.chmod(0o600)
    metadata.write_text('{"host":"8.8.8.8","port":15300}', encoding="utf-8")
    binary.write_text(
        '#!/usr/bin/env python3\n'
        'import sys\n'
        'host = sys.argv[-1]\n'
        'print(f"tsubasa://secret-one@{host}:15300?obfs=tls&ip=10.9.0.0/24#device1")\n'
        'print(f"tsubasa://secret-two@{host}:15300?obfs=tls&ip=10.9.0.0/24#laptop")\n',
        encoding="utf-8",
    )
    binary.chmod(0o700)
    G["TSUBASA_CONFIG"] = config
    G["TSUBASA_PEERS"] = peers
    G["TSUBASA_META"] = metadata
    G["TSUBASA_BIN"] = binary

    assert SUB["tsubasa_installed"]()
    assert SUB["read_subscription_sources"](missing_state) == {}
    feed = SUB["tsubasa_subscription"](ip_address("8.8.8.8"))
    lines = feed.decode().splitlines()
    assert len(lines) == 2
    assert all(line.startswith("tsubasa://") and "@8.8.8.8:15300?" in line for line in lines)
    assert "#device1" in lines[0] and "#laptop" in lines[1]
    # The subscription URL may use IPv6 while the Tsubasa node itself remains
    # the configured IPv4 endpoint from manager metadata.
    ipv6_feed = SUB["tsubasa_subscription"](ip_address("2001:4860:4860::8888"))
    assert ipv6_feed == feed and all("@8.8.8.8:15300?" in line for line in ipv6_feed.decode().splitlines())
    domain_feed = SUB["tsubasa_subscription"](ip_address("8.8.8.8"), "vpn.example.com")
    assert all("@vpn.example.com:15300?" in line for line in domain_feed.decode().splitlines())

    with redirect_stdout(StringIO()) as output:
        SUB["print_urls"](ip_address("8.8.8.8"), 8443, "A" * 43)
    assert "/sub/" + "A" * 43 + "/tsubasa.txt" in output.getvalue()
    with redirect_stdout(StringIO()) as tsubasa_only_output:
        SUB["print_urls"](ip_address("8.8.8.8"), 8443, "A" * 43, include_standard=False)
    assert [line for line in tsubasa_only_output.getvalue().splitlines() if line] == [
        "Yamabiko / Tsubasa",
        f"https://8.8.8.8:8443/sub/{'A' * 43}/tsubasa.txt",
    ]
    with redirect_stdout(StringIO()) as ipv6_url_output:
        SUB["print_urls"](ip_address("2001:4860:4860::8888"), 8443, "A" * 43, include_standard=False)
    assert "https://[2001:4860:4860::8888]:8443/sub/" + "A" * 43 + "/tsubasa.txt" in ipv6_url_output.getvalue()
    service_config = work / "subscription.json"
    service_config.write_text(
        '{"ip":"2001:4860:4860::8888","port":8443,"state":"/missing/manager.json",'
        '"token_file":"/missing/token","cert":"/missing/cert","key":"/missing/key",'
        '"tsubasa_host":"vpn.example.com"}', encoding="utf-8",
    )
    G["SERVICE_CONFIG"] = service_config
    assert "--tsubasa-host=vpn.example.com" in SUB["configured_args"](["urls"])

    # A malformed or incomplete upstream -link response must fail closed.
    binary.write_text(
        '#!/usr/bin/env python3\n'
        'import sys\n'
        'print(f"tsubasa://secret-one@{sys.argv[-1]}:15300?obfs=tls&ip=10.9.0.0/24#device1")\n',
        encoding="utf-8",
    )
    binary.chmod(0o700)
    try:
        SUB["tsubasa_subscription"](ip_address("8.8.8.8"))
    except ValueError as error:
        assert "数量" in str(error)
    else:
        raise AssertionError("incomplete Tsubasa feed was accepted")

    # Restore a complete fixture and verify the real HTTPS handler in Tsubasa-only mode.
    binary.write_text(
        '#!/usr/bin/env python3\n'
        'import sys\n'
        'host = sys.argv[-1]\n'
        'print(f"tsubasa://secret-one@{host}:15300?obfs=tls&ip=10.9.0.0/24#device1")\n'
        'print(f"tsubasa://secret-two@{host}:15300?obfs=tls&ip=10.9.0.0/24#laptop")\n',
        encoding="utf-8",
    )
    binary.chmod(0o700)
    cert, key = work / "cert.pem", work / "key.pem"
    subprocess.run([
        "openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "1",
        "-keyout", str(key), "-out", str(cert), "-subj", "/CN=localhost",
        "-addext", "subjectAltName=IP:127.0.0.1",
    ], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    context = SUB["tls_context"](cert, key, ip_address("127.0.0.1"))
    token = "B" * 43
    with SUB["SubscriptionServer"](
        ("127.0.0.1", 0), missing_state, token, context, ip_address("2001:4860:4860::8888")
    ) as server:
        thread = Thread(target=server.serve_forever, daemon=True)
        thread.start()
        opener = build_opener(
            ProxyHandler({}), HTTPSHandler(context=ssl.create_default_context(cafile=str(cert)))
        )
        base = f"https://127.0.0.1:{server.server_port}/sub/{token}"
        try:
            with opener.open(base + "/tsubasa.txt", timeout=5) as response:
                assert response.headers.get_content_type() == "text/plain"
                assert response.headers["Cache-Control"] == "private, no-store"
                assert response.read() == feed
            request_status(opener, base + "/sing-box.json", 503)
            request_status(opener, f"https://127.0.0.1:{server.server_port}/sub/{'C' * 43}/tsubasa.txt", 404)
            head = opener.open(__import__("urllib.request").request.Request(base + "/tsubasa.txt", method="HEAD"), timeout=5)
            assert head.status == 200 and int(head.headers["Content-Length"]) > 0
            assert head.read() == b""
        finally:
            server.shutdown()
            thread.join(timeout=5)

print("PASS: Tsubasa-only IP subscription, official link generation, per-peer count validation, HTTPS and token access control")
