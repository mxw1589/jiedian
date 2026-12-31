#!/usr/bin/env python3
"""Manager lock tests: serialization, stale recovery, PID reuse and legacy locks."""
from pathlib import Path
import os
import subprocess, tempfile, shutil
import time

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")
start = SOURCE.index("manager_process_start_time() {")
end = SOURCE.index("\n}\n\ndetect_service_manager()", start) + 2
FUNCTIONS = SOURCE[start:end]
MAIN = SOURCE[SOURCE.index("\nmain() {"):SOURCE.rindex('\nmain "$@"')]

shells = [["sh"]]
if shutil.which("dash"):
    shells.append(["dash"])
if shutil.which("busybox"):
    shells.append(["busybox", "sh"])


def wait_for_output(path, text, process):
    deadline = time.monotonic() + 8
    while time.monotonic() < deadline:
        output = path.read_text(encoding="utf-8")
        if text in output:
            return
        assert process.poll() is None, output
        time.sleep(0.05)
    raise AssertionError(f"Missing {text!r} in {path.read_text(encoding='utf-8')!r}")


for shell in shells:
    with tempfile.TemporaryDirectory(prefix="jiedian-lock-") as td:
        base = Path(td)
        lock = base / "manager.lock"
        harness = base / "test.sh"
        setup = f'''#!/bin/sh
set -eu
LOCK_DIR={str(lock)!r}
manager_lock_owned=0
err() {{ echo "$*" >&2; exit 1; }}
{FUNCTIONS}
'''
        harness.write_text(setup + "acquire_manager_lock\necho acquired\n", encoding="utf-8")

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

        # The real bare CLI waits for a web install and reads its committed state.
        # A second writer still fails immediately, and interrupting a waiter
        # never cancels the running install or releases its lock.
        cli = base / "sb-manager-test"
        state = base / "manager.json"
        ready = base / "can-finish"
        state.write_text("previous\n", encoding="utf-8")
        cli.write_text(setup + MAIN + f'''
STATE_FILE={str(state)!r}
TSUBASA_CONFIG={str(base / 'no-tsubasa-config')!r}
need_root() {{ :; }}
guard_existing_manager_install() {{ :; }}
manager_state_is_valid() {{ [ -s "$STATE_FILE" ]; }}
load_state() {{ current_config=$(cat "$STATE_FILE"); }}
derive_runtime_needs() {{ :; }}
detect_service_manager() {{ :; }}
resolve_sing_box_binary() {{ printf '%s\\n' /bin/true; }}
is_downloaded_manager() {{ return 1; }}
menu() {{ printf 'menu read %s\\n' "$current_config"; }}
run_manager_install() {{
    printf 'installation started\\n'
    while [ ! -e {str(ready)!r} ]; do sleep 1; done
    printf 'updated\\n' > "$STATE_FILE"
}}
main "$@"
''', encoding="utf-8")
        cli_path = [*shell, str(cli)]
        install_log, menu_log, cancel_log = (base / name for name in ("install.log", "menu.log", "cancel.log"))
        children = []
        try:
            with install_log.open("w") as out:
                installing = subprocess.Popen([*cli_path, "install-web-config", "config.json"], stdout=out,
                                              stderr=subprocess.STDOUT)
                children.append(installing)
            wait_for_output(install_log, "installation started", installing)
            with menu_log.open("w") as out:
                opening_menu = subprocess.Popen(cli_path, stdout=out, stderr=subprocess.STDOUT)
                children.append(opening_menu)
            wait_for_output(menu_log, "结束后自动继续", opening_menu)
            assert "menu read" not in menu_log.read_text(encoding="utf-8")
            competing = subprocess.run([*cli_path, "install-web-config", "config.json"], text=True,
                                       capture_output=True, timeout=5)
            assert competing.returncode != 0 and "另一个管理器实例" in competing.stderr
            with cancel_log.open("w") as out:
                cancelled = subprocess.Popen(cli_path, stdout=out, stderr=subprocess.STDOUT)
                children.append(cancelled)
            wait_for_output(cancel_log, "结束后自动继续", cancelled)
            cancelled.terminate()
            assert cancelled.wait(timeout=5) != 0
            assert (lock / "pid").read_text(encoding="utf-8").strip() == str(installing.pid)
            assert state.read_text(encoding="utf-8") == "previous\n"
            ready.touch()
            assert installing.wait(timeout=5) == 0
            assert opening_menu.wait(timeout=5) == 0
            menu_output = menu_log.read_text(encoding="utf-8")
            assert menu_output.count("结束后自动继续") == 1 and "menu read updated" in menu_output, menu_output
            assert not lock.exists()
        finally:
            for child in children:
                if child.poll() is None:
                    child.kill()
                    child.wait(timeout=5)

print("PASS: manager lock serializes installs, opens the menu after an active install, handles cancellation, and recovers stale locks under sh/dash/BusyBox ash")
