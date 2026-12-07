#!/usr/bin/env python3
"""Static and fixture tests for the two-hop deploy add-on scripts."""
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
SCRIPTS = [ROOT / "deploy_landing.sh", ROOT / "deploy_relay.sh"]

for script in SCRIPTS:
    assert script.is_file(), script
    subprocess.run(["sh", "-n", str(script)], check=True)
    subprocess.run(["dash", "-n", str(script)], check=True)
    if subprocess.run(["sh", "-c", "command -v busybox >/dev/null 2>&1"]).returncode == 0:
        subprocess.run(["busybox", "sh", "-n", str(script)], check=True)
    subprocess.run([str(script), "--help"], check=True, stdout=subprocess.DEVNULL)
    subprocess.run(["dash", str(script), "--self-test"], check=True)

landing = SCRIPTS[0].read_text(encoding="utf-8")
relay = SCRIPTS[1].read_text(encoding="utf-8")

# Isolated services/configs: do not replace the existing Jiedian Manager config.
for source in (landing, relay):
    assert "APP_DIR=/etc/jiedian-chain" in source
    assert "NoNewPrivileges=true" in source
    assert "ProtectSystem=strict" in source
    assert "check -c \"$tmp\"" in source
    assert "systemctl restart" in source
    assert "SHA-256" in source

# Landing is a Reality inbound with a direct Internet exit.
assert 'tag:"from-relay"' in landing
assert 'flow:"xtls-rprx-vision"' in landing
assert 'reality:{enabled:true,handshake:{server:$sni,server_port:443}' in landing
assert 'route:{final:"direct"}' in landing
assert 'jiedian-chain-landing-info.txt' in landing

# Relay is a WS+TLS inbound, dials a numeric landing IP directly via Reality,
# and routes all proxied traffic to that outbound.
assert 'transport:{type:"ws",path:$path}' in relay
assert 'alpn:["http/1.1"]' in relay
assert 'server:$landing_server' in relay
assert 'reality:{enabled:true,public_key:$landing_public,short_id:$landing_sid}' in relay
assert 'route:{final:"to-landing"}' in relay
assert 'Cloudflare 优选 IP' in relay
assert 'Cloudflare Origin Certificate' in relay
assert 'Cloudflare 支持的 HTTPS 代理端口' in relay
assert 'openssl x509' in relay and 'openssl pkey' in relay
assert 'python3 - "$LANDING_SERVER" "$LANDING_PORT"' in relay

print("PASS: two-hop deploy scripts, config fixtures, route chain, URI output and deployment guards")
