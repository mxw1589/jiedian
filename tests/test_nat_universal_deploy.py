from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
relay = ROOT / "deploy_nat_relay.sh"
landing = ROOT / "deploy_nat_landing.sh"
for script in (relay, landing):
    assert script.is_file()
    subprocess.run(["sh", "-n", str(script)], check=True)
    subprocess.run(["dash", "-n", str(script)], check=True)
    subprocess.run(["sh", str(script), "--help"], check=True, stdout=subprocess.DEVNULL)
    subprocess.run(["sh", str(script), "--self-test"], check=True)
r = relay.read_text()
l = landing.read_text()
assert "wg genkey" in r and "wg pubkey" in r
assert "AllowedIPs = $WG_LANDING_IP/32" in r
assert "net.ipv4.ip_forward=1" in r
assert 'tcp dport @ports dnat to $WG_LANDING_IP' in r
assert 'udp dport @ports dnat to $WG_LANDING_IP' in r
assert 'masquerade' in r
assert "WG_PORT=51820" in r and "PersistentKeepalive = 25" in l
assert "AllowedIPs = $WG_RELAY_IP/32" in l
assert "SaveConfig = false" in r
assert "ProtectSystem" not in r  # network setup is not a daemon with a privileged service account
print("PASS: universal NAT relay scripts, shell syntax, role commands, WireGuard peer config, TCP/UDP DNAT and SNAT fixtures")
