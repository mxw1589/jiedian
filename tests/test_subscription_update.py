#!/usr/bin/env python3
"""Exercise the verified subscription-format updater and rollback path."""
from pathlib import Path
import hashlib
import os
import subprocess
import tempfile
import sys

ROOT = Path(__file__).resolve().parents[1]
manager = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")
helper = ROOT / "scripts/sb-subscription.py"
helper_bytes = helper.read_bytes()
helper_hash = hashlib.sha256(helper_bytes).hexdigest()
assert f"SUBSCRIPTION_SHA256='{helper_hash}'" in manager
assert "25) manager_update install && subscription_update ;;" in manager
assert "26) rotate_subscription_address ;;" in manager
assert "python3 -m py_compile \"$candidate\"" in manager
assert "python3 \"$SUBSCRIPTION_BIN\" check --quiet" in manager

start = manager.index("\nsubscription_update() (") + 1
end = manager.index("\nrotate_subscription_address()", start)
function = manager[start:end]

with tempfile.TemporaryDirectory(prefix="jiedian-subscription-update-") as temporary:
    work = Path(temporary)
    target = work / "sb-subscription"
    target.write_text("#!/bin/sh\necho old\n", encoding="utf-8")
    target.chmod(0o700)
    (work / "subscription.json").write_text("{}\n", encoding="utf-8")
    manager_file = work / "sb-manager"
    manager_file.write_text(f"SUBSCRIPTION_SHA256='{helper_hash}'\n", encoding="utf-8")
    fixture = work / "remote-helper.py"
    fixture.write_bytes(helper_bytes)
    log = work / "service-actions.log"
    harness = work / "update.sh"
    setup = f'''#!/bin/sh
set -eu
APP_DIR='{work.as_posix()}'
SUBSCRIPTION_BIN='{target.as_posix()}'
SUBSCRIPTION_SERVICE=sb-manager-subscription
SERVICE_KIND=systemd
SB_MANAGER_PATH='{manager_file.as_posix()}'
MANAGER_RAW_BASE=https://example.invalid
FIXTURE='{fixture.as_posix()}'
SERVICE_LOG='{log.as_posix()}'
SERVICE_ACTIVE=1
need_root() {{ :; }}
err() {{ printf '%s\\n' "$*" >&2; exit 1; }}
warn() {{ printf '%s\\n' "$*" >&2; }}
msg() {{ printf '%s\\n' "$*"; }}
curl() {{
    while [ "$#" -gt 0 ]; do
        if [ "$1" = -o ]; then shift; cp "$FIXTURE" "$1"; return 0; fi
        shift
    done
    return 1
}}
python3() {{
    if [ "$1" = "$SUBSCRIPTION_BIN" ] && [ "$2" = check ]; then
        [ "${{CHECK_FAIL:-0}}" -eq 0 ]
        return $?
    fi
    "{sys.executable.replace(chr(92), chr(47))}" "$@"
}}
subscription_service_active() {{ [ "$SERVICE_ACTIVE" -eq 1 ]; }}
subscription_service_action() {{ printf '%s\\n' "$1" >> "$SERVICE_LOG"; }}
'''
    harness.write_bytes((setup + function + "\nsubscription_update\n").encode("utf-8"))
    success = subprocess.run(["sh", str(harness)], text=True, capture_output=True)
    assert success.returncode == 0, success.stderr
    assert target.read_bytes() == helper_bytes
    backups = list(work.glob("sb-subscription.backup.*"))
    assert len(backups) == 1 and backups[0].read_text(encoding="utf-8").startswith("#!/bin/sh")
    assert log.read_text(encoding="utf-8").splitlines() == ["restart"]
    assert "sing-box、v2rayN、Clash / Mihomo" in success.stdout

    # The second attempt starts from the installed helper, then simulates a
    # failed HTTPS health check. The previous helper must be restored.
    previous = target.read_bytes()
    log.write_text("", encoding="utf-8")
    failed = subprocess.run(["sh", str(harness)], text=True, capture_output=True,
                            env=dict(os.environ, CHECK_FAIL="1"))
    assert failed.returncode != 0
    assert target.read_bytes() == previous
    assert log.read_text(encoding="utf-8").splitlines() == ["restart", "stop", "start"]
    assert "HTTPS 健康检查" in failed.stderr

print("PASS: subscription updater verifies SHA-256 and syntax, updates all three formats, restarts service, and rolls back on failed health check")
