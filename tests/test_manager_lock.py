#!/usr/bin/env python3
"""Manager lock tests: serialization, stale recovery, PID reuse and legacy locks."""
from pathlib import Path
import os
import subprocess, tempfile, shutil

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")
start = SOURCE.index("manager_process_start_time() {")
end = SOURCE.index("\n}\n\ndetect_service_manager()", start) + 2
FUNCTIONS = SOURCE[start:end]

shells = [["sh"]]
if shutil.which("dash"):
    shells.append(["dash"])
if shutil.which("busybox"):
    shells.append(["busybox", "sh"])

for shell in shells:
    with tempfile.TemporaryDirectory(prefix="jiedian-lock-") as td:
        base = Path(td)
        lock = base / "manager.lock"
        harness = base / "test.sh"
        harness.write_text(f'''#!/bin/sh
set -eu
LOCK_DIR={str(lock)!r}
manager_lock_owned=0
err() {{ echo "$*" >&2; exit 1; }}
{FUNCTIONS}
acquire_manager_lock
echo acquired
''', encoding="utf-8")

        result = subprocess.run([*shell, str(harness)], text=True, capture_output=True, check=True)
        assert "acquired" in result.stdout and not lock.exists()

        # A legacy PID-only lock belonging to a manager command blocks writers.
        fake_manager = base / "sb-manager"
        fake_manager.write_text('#!/bin/sh\nread -r value < "$1"\n', encoding="utf-8")
        fake_manager.chmod(0o700)
        wait_pipe = base / "wait"
        os.mkfifo(wait_pipe)
        manager = subprocess.Popen([str(fake_manager), str(wait_pipe)])
        try:
            lock.mkdir()
            (lock / "pid").write_text(str(manager.pid), encoding="utf-8")
            result = subprocess.run([*shell, str(harness)], text=True, capture_output=True)
            assert result.returncode != 0 and "另一个管理器实例" in result.stderr
            assert lock.exists()
        finally:
            manager.terminate(); manager.wait()

        # A live unrelated process that reused a legacy PID is stale.
        sleeper = subprocess.Popen([shutil.which("sleep") or "/bin/sleep", "10"])
        try:
            (lock / "pid").write_text(str(sleeper.pid), encoding="utf-8")
            result = subprocess.run([*shell, str(harness)], text=True, capture_output=True, check=True)
            assert "acquired" in result.stdout and not lock.exists()
        finally:
            sleeper.terminate(); sleeper.wait()

        # A recorded starttime mismatch proves PID reuse even if a PID is live.
        sleeper = subprocess.Popen([shutil.which("sleep") or "/bin/sleep", "10"])
        try:
            lock.mkdir()
            (lock / "pid").write_text(str(sleeper.pid), encoding="utf-8")
            (lock / "starttime").write_text("0\n", encoding="utf-8")
            result = subprocess.run([*shell, str(harness)], text=True, capture_output=True, check=True)
            assert "acquired" in result.stdout and not lock.exists()
        finally:
            sleeper.terminate(); sleeper.wait()

        lock.mkdir()
        (lock / "pid").write_text("99999999\n", encoding="utf-8")
        result = subprocess.run([*shell, str(harness)], text=True, capture_output=True, check=True)
        assert "acquired" in result.stdout and not lock.exists()

print("PASS: manager lock blocks live manager, recovers dead/reused PID locks, and releases owned locks under sh/dash/BusyBox ash where available")
