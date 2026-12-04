#!/usr/bin/env python3
"""Exercise the verified subscription updater and both rotation entry points."""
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
assert "25) update_and_apply || true ;;" in manager
assert 'exec sh "$manager_target" install' in manager
assert "26) rotate_subscription_address || true ;;" in manager
assert "python3 -m py_compile \"$candidate\"" in manager
assert 'python3 "$candidate" install --quiet' in manager
assert 'rotate) rotate_subscription_address confirmed; return $? ;;' in manager

start = manager.index("\nsubscription_update() (") + 1
end = manager.index("\nshow_subscription_links()", start)
function = manager[start:end]

with tempfile.TemporaryDirectory(prefix="jiedian-subscription-update-") as temporary:
    work = Path(temporary)
    target = work / "sb-subscription"
    target.write_text("#!/bin/sh\necho old\n", encoding="utf-8")
    target.chmod(0o700)
    config = work / "subscription.json"
    config.write_text('{"ip": "192.0.2.10", "port": "8443"}\n', encoding="utf-8")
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
SUBSCRIPTION_SHA256='{helper_hash}'
SB_MANAGER_PATH='{manager_file.as_posix()}'
MANAGER_RAW_BASE=https://example.invalid
FIXTURE='{fixture.as_posix()}'
SERVICE_LOG='{log.as_posix()}'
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
    if [ "$2" = install ]; then
        printf '%s\\n' "$2 $3" >> "$SERVICE_LOG"
        if [ "${{CHECK_FAIL:-0}}" -eq 1 ]; then return 1; fi
        cp "$1" "$SUBSCRIPTION_BIN"
        chmod 0700 "$SUBSCRIPTION_BIN"
        return
    fi
    "{sys.executable.replace(chr(92), chr(47))}" "$@"
}}
'''
    harness.write_bytes((setup + function + "\nsubscription_update\n").encode("utf-8"))
    success = subprocess.run(["sh", str(harness)], text=True, capture_output=True)
    assert success.returncode == 0, success.stderr
    assert target.read_bytes() == helper_bytes
    backups = list(work.glob("sb-subscription.backup.*"))
    assert len(backups) == 1 and backups[0].read_text(encoding="utf-8").startswith("#!/bin/sh")
    assert log.read_text(encoding="utf-8").splitlines() == ["install --quiet"]
    assert "HTTPS 健康检查" in success.stdout
    assert config.read_text(encoding="utf-8") == '{"ip": "192.0.2.10", "port": "8443"}\n'

    # The second attempt starts from the installed helper, then simulates a
    # failed HTTPS health check. The previous helper must be restored.
    previous = target.read_bytes()
    log.write_text("", encoding="utf-8")
    failed = subprocess.run(["sh", str(harness)], text=True, capture_output=True,
                            env=dict(os.environ, CHECK_FAIL="1"))
    assert failed.returncode != 0
    assert target.read_bytes() == previous
    assert log.read_text(encoding="utf-8").splitlines() == ["install --quiet"]
    assert "订阅程序更新失败" in failed.stderr

    target.unlink()
    repair = subprocess.run(["sh", str(harness)], text=True, capture_output=True)
    assert repair.returncode == 0, repair.stderr
    assert target.read_bytes() == helper_bytes

    fixture.write_bytes(b"tampered helper")
    log.write_text("", encoding="utf-8")
    mismatch = subprocess.run(["sh", str(harness)], text=True, capture_output=True)
    assert mismatch.returncode != 0 and "SHA-256" in mismatch.stderr
    assert not log.read_text(encoding="utf-8") and target.read_bytes() == helper_bytes

    rotation_helper = b'''#!/bin/sh
test "$1" = rotate || exit 2
if [ "${ROTATE_FAIL:-0}" -eq 1 ]; then exit 130; fi
printf '%s\\n' 'https://192.0.2.10:8443/sub/new/sing-box.json'
'''
    target.write_bytes(rotation_helper)
    target.chmod(0o700)
    rotation_hash = hashlib.sha256(rotation_helper).hexdigest()
    rotation_setup = setup.replace(helper_hash, rotation_hash)
    harness.write_bytes((rotation_setup + function + '\nrotate_subscription_address "$@"\n').encode("utf-8"))
    canceled = subprocess.run(["sh", str(harness)], input=b"no\n", capture_output=True)
    assert canceled.returncode == 0 and "已取消" in canceled.stdout.decode() and b"/sub/new/" not in canceled.stdout
    interactive = subprocess.run(["sh", str(harness)], input=b"yes\n", capture_output=True)
    assert interactive.returncode == 0 and b"/sub/new/" in interactive.stdout, interactive.stderr.decode()
    cli = subprocess.run(["sh", str(harness), "confirmed"], text=True, input="", capture_output=True)
    assert cli.returncode == 0 and "/sub/new/" in cli.stdout and "输入 yes" not in cli.stdout
    interrupted = subprocess.run(["sh", str(harness), "confirmed"], text=True, capture_output=True,
                                 env=dict(os.environ, ROTATE_FAIL="1"))
    assert interrupted.returncode == 130 and "已重新生成" not in interrupted.stdout

print("PASS: subscription updater verifies SHA-256 and syntax, delegates service replacement, and handles command-line or menu rotation")
