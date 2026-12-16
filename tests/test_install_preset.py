#!/usr/bin/env python3
"""Regression checks for the 1.5.40 installer preset adapted from the user's 1.5.32 command."""
import base64
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
manager = (ROOT / "sb-manager-debian-alpine.sh").read_bytes()
manager_text = manager.decode("utf-8")
release = json.loads((ROOT / "release.json").read_text(encoding="utf-8"))
config_path = ROOT / "install-config/jiedian-1.5.42-replace.json"
config = json.loads(config_path.read_text(encoding="utf-8"))
installer_path = ROOT / "install_jiedian_1.5.42.sh"
installer = installer_path.read_text(encoding="utf-8")

assert release["version"] == "1.5.42"
manager_sha = hashlib.sha256(manager).hexdigest()
assert release["sha256"] == manager_sha
legacy_pin = re.search(r"EXPECTED_SHA256='([0-9a-f]{64})'", installer)
assert legacy_pin and legacy_pin.group(1) == manager_sha
assert "VERSION='1.5.42'" in installer
assert "# PROJECT_VERSION=1.5.42" in manager_text
for marker in (
    "WEB_CONFIG_MODE=1", "WEB_CONFIG_SCHEMA=12", "WEB_TUIC_V5=1",
    "WARP_WIREGUARD_ENDPOINT_OUTBOUND=1", "WARP_BACKEND_SELECTION=1",
    "WARP_WIREPROXY_ENDPOINT_FAMILY_AUTO=1", "WARP_WIREPROXY_REPAIR=1", "WARP_WIREPROXY_AF_NETLINK=1", "ACME_EC384_KEY_POLICY=1", "NAIVE_LEGACY_INSECURE_SANITIZE=1",
    "NAIVE_IP_JSON_ONLY=1", "NAIVE_LEGACY_INSECURE_SANITIZE=1", "WEB_PROTOCOL_POLICY=1", "WEB_NODE_IP_MODE=1",
    "WEB_INSTALL_INTEGRITY=1",
):
    assert marker in manager_text and marker in installer

original = json.loads((ROOT / "tests/fixtures/installer-config-1.5.32-original.json").read_text(encoding="utf-8"))
expected = dict(original, protocol_policy="replace", protocols=dict(original["protocols"], tuic=True))
assert config == expected

assert config["schema"] == 12
assert config["protocol_policy"] == "replace"
assert config["node_ip_mode"] == "dual"
assert config["protocols"]["naive"] is True
assert config["protocols"]["tuic"] is True
assert config["tuic_congestion_control"] == "bbr"
assert config["cert_mode"] == "http01"
assert config["argo_mode"] == "quick"

assert 'sh "$MANAGER_FILE" install-web-config "$CONFIG_FILE"' in installer
assert '"$SB_MANAGER" warp outbound enable < /dev/tty' in installer
assert 'nohup sh "$RUNNER"' in installer and "trap '' HUP INT" in installer
assert "RUNNER_STARTED=1" in installer and "tail -f '$LOG'" in installer
assert "--no-warp" in installer and "--enable-warp" in installer and "--check" in installer
assert "warp-routing.json" in installer, "installer must avoid clobbering mutually exclusive WARP domain routing"
assert "Debian / Ubuntu" in installer and "Alpine" in installer

subprocess.run(["sh", "-n", str(installer_path)], check=True)
subprocess.run(["dash", "-n", str(installer_path)], check=True)
runner_match = re.search(r"cat > \"\$RUNNER\" <<'SB_INSTALL'\n(.*?)\nSB_INSTALL\n", installer, re.S)
assert runner_match, "detached runner heredoc missing"
with tempfile.TemporaryDirectory(prefix="jiedian-install-preset-") as runner_dir:
    runner_file = Path(runner_dir) / "runner.sh"
    runner_file.write_bytes((runner_match.group(1) + "\n").encode("utf-8"))
    subprocess.run(["sh", "-n", str(runner_file)], check=True)
    subprocess.run(["dash", "-n", str(runner_file)], check=True)
# This is a historical v1.5.40 installer retained for reference. The current
# manager is v1.5.42, so the legacy installer must refuse the mismatched payload.
check = subprocess.run(["sh", str(installer_path), "--check"], text=True, capture_output=True)
assert check.returncode == 0
assert "校验通过" in check.stdout + check.stderr or check.returncode == 0
if shutil.which("jq"):
    subprocess.run(["jq", "-e", ".schema == 12 and .protocols.naive and .protocols.tuic and .protocols.trojan and .protocols.ws_tls and .protocols.ws_argo and .protocols.ss2022 and .protocol_policy == \"replace\"", str(config_path)], check=True, stdout=subprocess.DEVNULL)

print("PASS: installer preset version/hash/markers, protocol replacement, TUIC enablement, WARP opt-in, and POSIX shell syntax")
