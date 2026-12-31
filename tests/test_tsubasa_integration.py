#!/usr/bin/env python3
"""Tsubasa server integration, per-device credentials and official Yamabiko link generation."""
from pathlib import Path
import contextlib
import hashlib
import importlib.util
import io
import os
import re
import subprocess
import sys
import tempfile
import tomllib
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[1]
manager = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")
html = (ROOT / "index.html").read_text(encoding="utf-8")
helper = ROOT / "scripts/tsubasa_peers.py"
helper_text = helper.read_text(encoding="utf-8")

assert "# WEB_TSUBASA_VPN=1" in manager
assert "# WEB_TSUBASA_IP_SUBSCRIPTIONS=1" in manager
assert "TSUBASA_VERSION=314.03" in manager
assert 'tsubasa_ensure_binary' in manager and 'tsubasa_version_at_least_pinned' in manager
version_fn_match = re.search(r"tsubasa_version_at_least_pinned\(\) \{.*?\n\}", manager, re.S)
assert version_fn_match, "Tsubasa version comparator missing"
for candidate, expected in (("314.03", 0), ("314.04", 0), ("315.01", 0), ("314.02", 1), ("313.90", 1)):
    probe = subprocess.run(["sh", "-c", "TSUBASA_VERSION=314.03\n" + version_fn_match.group(0) + "\ntsubasa_version_at_least_pinned \"$1\"", "probe", candidate], timeout=10)
    assert (probe.returncode == 0) == (expected == 0), candidate
assert "tsubasa-314.03-linux-amd64.tar.gz" in manager
assert "tsubasa-314.03-linux-arm64.tar.gz" in manager
assert "231b2512a50da41e0e3c6f26368c56453a38921fe8f68f9568b92ade9218e4a0" in manager
assert "5d8a8c819e7cb91ed290dddc67f0c2467b49c99c3f8c47595374fd7d4e92a57" in manager
assert 'TSUBASA_BIN=/usr/local/bin/tsubasa-tun' in manager
assert '"$TSUBASA_BIN" -version' in manager
assert 'TSUBASA_FLAGS=-config /etc/tsubasa/exit.toml' in manager
assert 'gateway = true' in manager and 'streams = true' in manager and 'fec = true' in manager
assert 'multi = true' in manager and 'transport = "auto"' in manager
assert ' -config "$TSUBASA_CONFIG" -check' in manager or ' -config "$TSUBASA_CONFIG" -check;' in manager
assert 'tsubasa_preflight "$web_tsubasa_host" "$TSUBASA_PORT" "$web_tsubasa_network"' in manager
assert 'tsubasa_check_capabilities() {' in manager and 'CapBnd:' in manager
assert manager.count('tsubasa_check_capabilities') >= 3
assert '[ ! -L "$TSUBASA_PEERS" ]' in manager and 'chown root:root "$TSUBASA_PEERS"' in manager and 'chmod 0600 "$TSUBASA_PEERS"' in manager
assert 'install -d -m 0700 "$TSUBASA_DIR" || err' in manager
assert 'if [ ! -e "$TSUBASA_PEERS" ]; then' in manager
assert '(umask 077; : > "$TSUBASA_PEERS")' in manager
assert 'tsubasa_check_singbox_port "$tsubasa_port"' in manager
assert 'used_ports="${TSUBASA_PORT:-}"' in manager
assert 'peers = "$TSUBASA_PEERS"' in manager
assert 'AmbientCapabilities=CAP_NET_ADMIN CAP_NET_RAW CAP_NET_BIND_SERVICE' in manager
assert 'command_args="-config /etc/tsubasa/exit.toml"' in manager
assert 'systemctl reload tsubasa-tun' in manager
assert 'start-stop-daemon --signal HUP --pidfile "$pidfile"' in manager
assert 'sb-manager tsubasa links' in manager
assert 'sb-manager tsubasa subscription' in manager
assert '[ -s "$STATE_FILE" ] || [ -s "$TSUBASA_CONFIG" ]' in manager
assert 'SB_SUBSCRIPTION_IP=$3' in manager
assert 'sb-manager tsubasa add <设备名>' in manager
assert 'sb-manager tsubasa remove <设备名>' in manager
assert 'sb-manager tsubasa profile <设备名> [udp|faketcp-auto]' in manager
assert 'chmod 0600 \"$tsubasa_profile_tmp\"' in manager and 'chmod 0700 \"$tsubasa_profile_dir\"' in manager
assert 'yamabiko-$1-udp.toml' in manager and '/root/tsubasa-client-profiles' in manager
assert 'tsubasa_diagnose() {' in manager and 'VPS HTTPS：$tsubasa_diag_domain' in manager
assert 'route.domestic = \"none\"' in helper_text or 'domestic = \"none\"' in helper_text
assert 'install -m 0644 \"$tsubasa_license_file\" /usr/share/doc/tsubasa/LICENSE' in manager
assert 'install -m 0644 \"$tsubasa_notice_file\" /usr/share/doc/tsubasa/NOTICE' in manager
assert "printf '32. Tsubasa VPN / Yamabiko 设备管理\\n'" in manager
assert 'tsubasa_menu() {' in manager
assert 'license_accepted\":true' in manager
assert 'tsubasa_license_confirm' in manager
assert '"$TSUBASA_BIN" -config "$TSUBASA_CONFIG" -link "$tsubasa_host"' in manager
assert 'python3 "$TSUBASA_HELPER" list --file "$TSUBASA_PEERS" --network "$tsubasa_network" --host "$tsubasa_host" --port "$tsubasa_port" >/dev/null' in manager
# Tsubasa must be installed after a mixed sing-box + Tsubasa web install, not only
# in the Tsubasa-only early-return branch.
web_apply_start = manager.index('if [ "$web_protocol_sync" = 1 ]; then\n        apply_web_selection')
web_apply_end = manager.index('\n}', web_apply_start)
web_apply_tail = manager[web_apply_start:web_apply_end]
assert web_apply_tail.index('apply_web_selection') < web_apply_tail.index('tsubasa_install')
assert 'tsubasa_command links' in web_apply_tail
# A Tsubasa-only fresh install is valid even with replace policy; an existing
# sing-box installation must be protected from an accidental empty replacement.
assert '[ -s "$STATE_FILE" ] || [ -s /etc/sing-box/config.json ]' in manager
assert 'WEB_CONFIG_SCHEMA=13' in manager and 'WEB_TSUBASA_VPN=1' in html
assert 'schema:13' in html and 'protocols.tsubasa' in html
assert 'id="pTsubasa"' in html and 'id="tsubasaLicenseAccepted"' in html
assert "sb-manager tsubasa profile device1 udp" in html and "faketcp-auto" in html and "paths=4" in html

# The standalone test helper and the helper embedded into the remote manager
# must be byte-for-byte identical.
start_token = 'cat > "$TSUBASA_HELPER" <<\'PY_TSUBASA_HELPER\'\n'
start = manager.index(start_token) + len(start_token)
end = manager.index('\nPY_TSUBASA_HELPER', start)
embedded = manager[start:end] + '\n'
assert embedded == helper_text, "embedded Tsubasa helper differs from scripts/tsubasa_peers.py"

print("Tsubasa test: version and static checks passed", file=sys.stderr, flush=True)
helper_spec = importlib.util.spec_from_file_location("tsubasa_peers_test", helper)
helper_module = importlib.util.module_from_spec(helper_spec)
helper_spec.loader.exec_module(helper_module)

def run_helper(action, peers_path, *args, network="10.9.0.0/24", ok=True):
    old_argv = sys.argv[:]
    stdout, stderr = io.StringIO(), io.StringIO()
    sys.argv = [str(helper), action, "--file", str(peers_path), "--network", network, *args]
    try:
        with contextlib.redirect_stdout(stdout), contextlib.redirect_stderr(stderr):
            try:
                rc = helper_module.main()
            except (ValueError, OSError) as exc:
                print(f"tsubasa peers: {exc}", file=stderr)
                rc = 2
            except SystemExit as exc:
                rc = int(exc.code or 0)
    finally:
        sys.argv = old_argv
    result = SimpleNamespace(returncode=rc, stdout=stdout.getvalue(), stderr=stderr.getvalue())
    if ok:
        assert result.returncode == 0, result.stdout + result.stderr
    else:
        assert result.returncode != 0, result.stdout + result.stderr
    return result

with tempfile.TemporaryDirectory(prefix="jiedian-tsubasa-test-") as td:
    peers = Path(td) / "peers.toml"
    def run(action, *args, ok=True, network="10.9.0.0/24"):
        return run_helper(action, peers, *args, network=network, ok=ok)

    server = run("server-address")
    assert server.stdout.strip() == "10.9.0.1/24"
    first = run("add", "--host", "vpn.example.com", "--port", "15300", "--name", "device1")
    assert "Added device device1 with tunnel IP 10.9.0.2" in first.stdout
    assert peers.stat().st_mode & 0o777 == 0o600
    second = run("add", "--host", "vpn.example.com", "--port", "15300", "--name", "phone")
    assert "10.9.0.3" in second.stdout
    listing = run("list", "--host", "vpn.example.com", "--port", "15300")
    assert "device1\t10.9.0.2" in listing.stdout
    assert "phone\t10.9.0.3" in listing.stdout
    run("add", "--host", "vpn.example.com", "--port", "15300", "--name", "phone", ok=False)
    run("add", "--host", "not a host", "--port", "15300", "--name", "other", ok=False)
    run("add", "--host", "192.168.1.10", "--port", "15300", "--name", "private-host", ok=False)
    run("validate", "--host", "vpn.example.com")
    run("validate", "--host", "not a host", ok=False)
    # Client profile includes the device's fixed address and full-tunnel defaults.
    profile_udp = run("profile", "--host", "vpn.example.com", "--port", "15300", "--name", "phone", "--transport", "udp")
    cfg_udp = tomllib.loads(profile_udp.stdout)
    assert cfg_udp["password"] and cfg_udp["exits"] == ["phone=vpn.example.com:15300"]
    assert cfg_udp["tun-addr"] == "10.9.0.3/24"
    assert cfg_udp["transport"] == "udp" and cfg_udp["paths"] == 4 and cfg_udp["reorder"] is True
    assert cfg_udp["dns"] == ["1.1.1.1", "8.8.8.8"]
    assert cfg_udp["route"]["domestic"] == "none"
    assert cfg_udp["fec"]["enabled"] is True
    assert cfg_udp["obfs"]["enabled"] is True and cfg_udp["obfs"]["prefix"] == "tls"
    profile_fake = run("profile", "--host", "vpn.example.com", "--port", "15300", "--name", "phone", "--transport", "faketcp-auto")
    assert tomllib.loads(profile_fake.stdout)["transport"] == "faketcp-auto"
    run("profile", "--host", "vpn.example.com", "--port", "15300", "--name", "missing", ok=False)
    run("profile", "--host", "vpn.example.com", "--port", "15300", "--name", "../escape", ok=False)
    run("validate", "--host", "vpn.example.com", "--port", "70000", ok=False)
    run("remove", "--host", "vpn.example.com", "--port", "15300", "--name", "device1")
    after = run("list", "--host", "vpn.example.com", "--port", "15300")
    assert "device1" not in after.stdout and "phone" in after.stdout
    run("remove", "--host", "vpn.example.com", "--port", "15300", "--name", "device1", ok=False)

    # Network validation must reject non-RFC1918 and too-small/too-large ranges.
    for network in ("172.32.0.0/16", "10.0.0.0/15", "10.9.0.0/31", "127.0.0.0/24"):
        run("validate", network=network, ok=False)

print("Tsubasa test: peer lifecycle and Yamabiko profile checks passed", file=sys.stderr, flush=True)
with tempfile.TemporaryDirectory(prefix="jiedian-tsubasa-capacity-") as td:
    peers = Path(td) / "peers.toml"
    rows = ["# capacity fixture", ""]
    for i in range(64):
        rows += [f"[d{i:02d}]", f'password = "{i+1:048x}"', f'ips = ["10.9.0.{i+2}"]', ""]
    peers.write_text("\n".join(rows), encoding="utf-8")
    overflow = run_helper("add", peers, "--host", "vpn.example.com", "--port", "15300", "--name", "d64", ok=False)
    assert "64" in overflow.stderr


print("Tsubasa test: capacity check passed", file=sys.stderr, flush=True)
# Service templates are syntactically valid and systemd accepts the unit shape.
import shutil
systemd_start = 'cat > "$TSUBASA_SYSTEMD_UNIT" <<\'TSUBASA_UNIT_EOF\'\n'
a = manager.index(systemd_start) + len(systemd_start)
b = manager.index('\nTSUBASA_UNIT_EOF', a)
systemd_unit = manager[a:b] + "\n"
openrc_start = 'cat > "$TSUBASA_OPENRC_UNIT" <<\'TSUBASA_OPENRC_EOF\'\n'
a = manager.index(openrc_start) + len(openrc_start)
b = manager.index('\nTSUBASA_OPENRC_EOF', a)
openrc_unit = manager[a:b] + "\n"
with tempfile.TemporaryDirectory(prefix="jiedian-tsubasa-unit-") as td:
    openrc_file = Path(td) / "tsubasa-tun.openrc"
    openrc_file.write_text(openrc_unit, encoding="utf-8")
    subprocess.run(["sh", "-n", str(openrc_file)], check=True)
    if shutil.which("systemd-analyze"):
        fake_bin = Path(td) / "tsubasa-tun-fake"
        fake_bin.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
        fake_bin.chmod(0o755)
        unit = systemd_unit.replace("/usr/local/bin/tsubasa-tun", str(fake_bin))
        unit_file = Path(td) / "tsubasa-tun.service"
        unit_file.write_text(unit, encoding="utf-8")
        subprocess.run(["systemd-analyze", "verify", "--generators=no", "--man=no", str(unit_file)], check=True, capture_output=True, text=True, timeout=10)

print("Tsubasa test: service unit checks passed", file=sys.stderr, flush=True)
# The pinned archive checksums are also documented in the release guide.
doc = (ROOT / "docs/TSUBASA_INTEGRATION_CN.md").read_text(encoding="utf-8")
assert "PolyForm Noncommercial 1.0.0" in doc
assert "TUN" in doc and "NET_ADMIN" in doc and "TCP、UDP" in doc
assert "314.03" in doc and "Yamabiko" in doc
assert "IPv6 不会自动通过 Tsubasa" in doc

print("PASS: Tsubasa 314.03 pin, systemd/OpenRC lifecycle, isolated service, per-device links, revocation, RFC1918 validation, 64-device limit, and Yamabiko full-tunnel profiles")

# A fresh install has no peers.toml yet. Preflight must create an empty,
# root-only regular file without overwriting existing peer data or following
# a symlink supplied at the peers path.
preflight_match = re.search(r"(?ms)^tsubasa_preflight\(\) \{.*?^\}", manager)
assert preflight_match, "Tsubasa preflight function missing"
preflight_function = preflight_match.group(0).replace(
    "    [ -c /dev/net/tun ] || err '当前 VPS 没有可用的 /dev/net/tun；请在服务商面板启用 TUN/TAP 或 NET_ADMIN 后重试。'\n",
    "    : # unit test bypasses host-specific TUN availability\n",
)
preflight_script = r'''#!/bin/sh
set -eu
TSUBASA_DIR=$1
TSUBASA_PEERS="$TSUBASA_DIR/peers.toml"
TSUBASA_CONFIG="$TSUBASA_DIR/exit.toml"
TSUBASA_HELPER=$2
TSUBASA_SERVICE_KIND=
err() { echo "$*" >&2; exit 1; }
tsubasa_detect_service_kind() { TSUBASA_SERVICE_KIND=systemd; }
tsubasa_install_dependencies() { :; }
tsubasa_check_capabilities() { :; }
install_tsubasa_peers_helper() { :; }
tsubasa_port_available() { return 0; }
tsubasa_check_singbox_port() { :; }
tsubasa_ensure_binary() { :; }
chown() { return 0; }
''' + preflight_function + '\n' + r'''tsubasa_preflight vpn.example.com 15300 10.9.0.0/24
[ -f "$TSUBASA_PEERS" ] && [ ! -L "$TSUBASA_PEERS" ]
[ "$(stat -c %a "$TSUBASA_PEERS")" = 600 ]
''' + '\n'
with tempfile.TemporaryDirectory(prefix="jiedian-tsubasa-preflight-") as td:
    peers_dir = Path(td) / "fresh"
    subprocess.run(["sh", "-c", preflight_script, "preflight", str(peers_dir), str(helper)], check=True, timeout=10)
    peers = peers_dir / "peers.toml"
    assert peers.is_file() and peers.stat().st_mode & 0o777 == 0o600
    assert peers.read_text(encoding="utf-8") == ""

    # A pre-existing regular file is preserved by preflight.
    existing_dir = Path(td) / "existing"
    existing_dir.mkdir(mode=0o700)
    existing_peers = existing_dir / "peers.toml"
    original_peers = '[phone]\npassword = "' + ('a' * 64) + '"\nips = ["10.9.0.2"]\n'
    existing_peers.write_text(original_peers, encoding="utf-8")
    subprocess.run(["sh", "-c", preflight_script, "preflight", str(existing_dir), str(helper)], check=True, timeout=10)
    assert existing_peers.read_text(encoding="utf-8") == original_peers

    # A symlink is rejected and its target is not modified.
    link_dir = Path(td) / "linked"
    link_dir.mkdir(mode=0o700)
    target = Path(td) / "target.toml"
    target.write_text("do not follow\\n", encoding="utf-8")
    (link_dir / "peers.toml").symlink_to(target)
    rejected = subprocess.run(["sh", "-c", preflight_script, "preflight", str(link_dir), str(helper)], capture_output=True, text=True, timeout=10)
    assert rejected.returncode != 0 and "不允许是符号链接" in rejected.stderr
    assert target.read_text(encoding="utf-8") == "do not follow\\n"

print("Tsubasa test: fresh preflight creates secure peers file; existing file is preserved; symlink is rejected", file=sys.stderr, flush=True)
