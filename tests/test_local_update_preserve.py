#!/usr/bin/env python3
"""The ZIP-local updater must preserve existing protocol state."""
import hashlib
import json
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/update-manager-preserve.sh"
source = SCRIPT.read_text(encoding="utf-8")
manager = (ROOT / "sb-manager-debian-alpine.sh").read_bytes()
helper = (ROOT / "scripts/sb-subscription.py").read_bytes()
release = json.loads((ROOT / "release.json").read_text(encoding="utf-8"))

assert release["version"] == "1.5.48"
assert release["sha256"] == hashlib.sha256(manager).hexdigest()
assert re.search(r"SUBSCRIPTION_SHA256='([0-9a-f]{64})'", manager.decode())
assert re.search(r"SUBSCRIPTION_SHA256='([0-9a-f]{64})'", manager.decode()).group(1) == hashlib.sha256(helper).hexdigest()
assert '"$MANAGER_TARGET" install-web-config' not in source
assert "manager.json" in source and "config.json" in source
assert "协议端口、UUID、密码和证书" in source
assert "--repair-warp" in source and '"$MANAGER_TARGET" warp repair' in source
# The preserve updater may repair only a complete existing WGCF/WireProxy
# installation; otherwise warp repair could fall back to first-time registration.
assert '[ -x /usr/local/bin/wgcf ]' in source
assert '[ -s /etc/sing-box/warp-wireproxy/wgcf-account.toml ]' in source
assert '[ -s /etc/sing-box/warp-wireproxy/wgcf-profile.conf ]' in source
assert '[ -x /usr/local/bin/wireproxy ]' in source
assert '[ -f /etc/systemd/system/sing-box-warp-wireproxy.service ]' in source
assert "ACME_EC384_KEY_POLICY=1" in source
assert "acquire_manager_update_lock() {" in source
assert "manager_update_lock_owner_alive() {" in source
assert "未删除锁记录，也未覆盖脚本" in source
assert "release_manager_update_lock" in source
assert "last-ports.json" not in source and ".bash_history" not in source
assert "/var/log/sb-manager-installer" not in source
assert "python3 \"$SUBSCRIPTION_SOURCE\" install --quiet" in source
assert "cp -p \"$MANAGER_TARGET\" \"$MANAGER_BACKUP\"" in source
assert "mv -f \"$MANAGER_STAGE\" \"$MANAGER_TARGET\"" in source
subprocess.run(["sh", "-n", str(SCRIPT)], check=True)
subprocess.run(["dash", "-n", str(SCRIPT)], check=True)
check = subprocess.run(["sh", str(SCRIPT), "--check"], text=True, capture_output=True, check=True)
assert "检查模式未修改系统" in check.stdout
print("PASS: ZIP-local manager update verifies pinned hashes, keeps existing state, updates local subscription helper and makes WARP repair explicit")
