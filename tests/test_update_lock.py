#!/usr/bin/env python3
"""ZIP updater lock guard: preserve live manager tasks and reclaim only stale locks."""
from pathlib import Path
import os
import signal
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "scripts/update-manager-preserve.sh").read_text(encoding="utf-8")
start = SOURCE.index("# Serialize the ZIP-local updater")
end = SOURCE.index('\n[ -s "$MANAGER_SOURCE" ]', start)
LOCK_FUNCTIONS = SOURCE[start:end]

shells = [["sh"]]
if shutil.which("dash"):
    shells.append(["dash"])
if shutil.which("busybox"):
    shells.append(["busybox", "sh"])


def run_harness(shell, lock, body=None):
    script = lock.parent / f"harness-{shell[0].replace('/', '_')}.sh"
    lock_functions = LOCK_FUNCTIONS.replace(
        "LOCK_DIR=/run/lock/sb-manager.lock", f"LOCK_DIR={str(lock)!r}"
    )
    if body is None:
        body = "acquire_manager_update_lock\nprintf 'ACQUIRED\\n'\nrelease_manager_update_lock\n"
    script.write_text(
        "#!/bin/sh\nset -eu\n"
        'fail() { echo "[更新失败] $1" >&2; exit 1; }\n'
        + lock_functions + "\n" + body,
        encoding="utf-8",
    )
    script.chmod(0o700)
    return subprocess.run([*shell, str(script)], text=True, capture_output=True, timeout=15)

for shell in shells:
    with tempfile.TemporaryDirectory(prefix="jiedian-update-lock-") as td:
        base = Path(td)
        lock = base / "manager.lock"

        # A missing lock is acquired and released normally.
        result = run_harness(shell, lock)
        assert result.returncode == 0 and "ACQUIRED" in result.stdout, result.stderr
        assert not lock.exists()

        # A dead PID is stale and is removed before the update lock is acquired.
        lock.mkdir()
        (lock / "pid").write_text("99999999\n", encoding="utf-8")
        (lock / "starttime").write_text("123\n", encoding="utf-8")
        result = run_harness(shell, lock)
        assert result.returncode == 0 and "清理残留任务锁记录" in result.stdout, result.stderr
        assert "ACQUIRED" in result.stdout and not lock.exists()

        # A PID reused by an unrelated process is stale when starttime differs.
        sleeper = subprocess.Popen([shutil.which("sleep") or "/bin/sleep", "20"])
        try:
            lock.mkdir()
            (lock / "pid").write_text(f"{sleeper.pid}\n", encoding="utf-8")
            (lock / "starttime").write_text("0\n", encoding="utf-8")
            result = run_harness(shell, lock)
            assert result.returncode == 0 and "清理残留任务锁记录" in result.stdout, result.stderr
            assert "ACQUIRED" in result.stdout and not lock.exists()
        finally:
            sleeper.terminate()
            sleeper.wait(timeout=5)

        # Legacy PID-only lock for an unrelated live process is also stale.
        sleeper = subprocess.Popen([shutil.which("sleep") or "/bin/sleep", "20"])
        try:
            lock.mkdir()
            (lock / "pid").write_text(f"{sleeper.pid}\n", encoding="utf-8")
            result = run_harness(shell, lock)
            assert result.returncode == 0 and "清理残留任务锁记录" in result.stdout, result.stderr
            assert "ACQUIRED" in result.stdout and not lock.exists()
        finally:
            sleeper.terminate()
            sleeper.wait(timeout=5)

        # A live manager command must block the updater; its lock is not deleted.
        fake_manager = base / "sb-manager"
        fake_manager.write_text("#!/bin/sh\nsleep 20\n", encoding="utf-8")
        fake_manager.chmod(0o700)
        manager = subprocess.Popen([str(fake_manager)], start_new_session=True)
        try:
            lock.mkdir()
            (lock / "pid").write_text(f"{manager.pid}\n", encoding="utf-8")
            result = run_harness(shell, lock)
            assert result.returncode != 0 and "仍在运行" in result.stderr, result.stderr
            assert lock.exists() and (lock / "pid").read_text().strip() == str(manager.pid)
            shutil.rmtree(lock)
        finally:
            try:
                os.killpg(manager.pid, signal.SIGTERM)
            except ProcessLookupError:
                pass
            manager.wait(timeout=5)

        # A live process with a matching starttime is active even if its name is not sb-manager.
        sleeper = subprocess.Popen([shutil.which("sleep") or "/bin/sleep", "20"])
        try:
            stat = Path(f"/proc/{sleeper.pid}/stat").read_text()
            fields = stat[stat.rfind(")") + 2:].split()
            starttime = fields[19]
            lock.mkdir()
            (lock / "pid").write_text(f"{sleeper.pid}\n", encoding="utf-8")
            (lock / "starttime").write_text(f"{starttime}\n", encoding="utf-8")
            result = run_harness(shell, lock)
            assert result.returncode != 0 and "仍在运行" in result.stderr, result.stderr
            assert lock.exists()
            shutil.rmtree(lock)
        finally:
            sleeper.terminate()
            sleeper.wait(timeout=5)

        # An incomplete PID record is ambiguous; fail closed instead of deleting it.
        lock.mkdir()
        (lock / "pid").write_text("", encoding="utf-8")
        result = run_harness(shell, lock)
        assert result.returncode != 0 and "无法安全取得" in result.stderr, result.stderr
        assert lock.exists()
        shutil.rmtree(lock)

print("PASS: ZIP updater serializes with sb-manager, reclaims stale PID locks, and never removes a live/ambiguous lock under sh/dash/BusyBox ash")
