#!/usr/bin/env python3
"""Guard that the release installer preserves an existing VPS by default."""
import hashlib
import json
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
installer_path = ROOT / "install_jiedian_1.5.41.sh"
installer = installer_path.read_text(encoding="utf-8")
manager = (ROOT / "sb-manager-debian-alpine.sh").read_bytes()
release = json.loads((ROOT / "release.json").read_text(encoding="utf-8"))
preserve = json.loads((ROOT / "install-config/jiedian-1.5.41-preserve.json").read_text(encoding="utf-8"))
replace = json.loads((ROOT / "install-config/jiedian-1.5.41-replace.json").read_text(encoding="utf-8"))
updater = (ROOT / "scripts/update-manager-preserve.sh").read_text(encoding="utf-8")

assert release["version"] == "1.5.41"
manager_sha = hashlib.sha256(manager).hexdigest()
assert release["sha256"] == manager_sha
assert f"EXPECTED_SHA256='{manager_sha}'" in installer
assert "VERSION='1.5.41'" in installer
assert "# PROJECT_VERSION=1.5.41" in manager.decode("utf-8")
assert preserve["schema"] == replace["schema"] == 12
assert preserve["protocol_policy"] == "preserve"
assert replace["protocol_policy"] == "replace"
assert 'CONFIG_SOURCE="$CONFIG_PRESERVE"' in installer
assert '[ "$FORCE_REPLACE" -eq 0 ] || CONFIG_SOURCE="$CONFIG_REPLACE"' in installer
assert 'for option in "$@"' in installer and '--replace' in installer

# Existing installation detection happens before the detached protocol installer.
existing_start = installer.index('EXISTING_INSTALL=0')
existing_end = installer.index("command -v nohup", existing_start)
existing_branch = installer[existing_start:existing_end]
assert '/etc/sing-box/manager.json' in existing_branch
assert '/etc/sing-box/config.json' in existing_branch
assert '/usr/local/sbin/sb-manager' in existing_branch
assert 'command -v sb-manager' in existing_branch
assert 'scripts/update-manager-preserve.sh' in existing_branch
assert 'sh "$MANAGER_FILE" install-web-config "$CONFIG_FILE"' not in existing_branch
assert '没有运行 install-web-config' in existing_branch
assert '--repair-warp' in existing_branch
assert 'manager.json 缺失' in existing_branch

# The only protocol replacement path is the explicit --replace option.
assert '已显式指定 --replace' in installer
assert 'sh "$MANAGER_FILE" install-web-config "$CONFIG_FILE"' in installer
assert 'protocol_policy' in installer
assert '"$MANAGER_TARGET" install-web-config' not in updater
assert 'manager.json' in updater and 'config.json' in updater
assert '不重建' in updater or '不会' in updater

subprocess.run(["sh", "-n", str(installer_path)], check=True)
subprocess.run(["dash", "-n", str(installer_path)], check=True)
subprocess.run(["sh", "-n", str(ROOT / "scripts/update-manager-preserve.sh")], check=True)
subprocess.run(["dash", "-n", str(ROOT / "scripts/update-manager-preserve.sh")], check=True)
check = subprocess.run(["sh", str(installer_path), "--check"], text=True, capture_output=True)
assert check.returncode == 0, check.stdout + check.stderr
assert "完整性检查模式" in check.stdout
replace_check = subprocess.run(["sh", str(installer_path), "--replace", "--check"], text=True, capture_output=True)
assert replace_check.returncode == 0, replace_check.stdout + replace_check.stderr
assert "完整性检查模式" in replace_check.stdout
print("PASS: existing VPS defaults to manager-only preserve update; destructive protocol replace requires --replace")
