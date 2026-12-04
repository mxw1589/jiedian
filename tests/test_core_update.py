#!/usr/bin/env python3
"""Exercise verified sing-box updates with a fake release and service manager."""
import hashlib
import io
import json
from pathlib import Path
import subprocess
import tarfile
import tempfile


ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")
CORE_UPDATE = SOURCE[SOURCE.index("core_official_release() {"):SOURCE.index("install_official_core_release() {")]
CORE_UPDATE = CORE_UPDATE.replace("/etc/systemd/system/sing-box.service", '"$PWD/sing-box.service"')
CORE_UPDATE = CORE_UPDATE.replace("/etc/init.d/sing-box", '"$PWD/sing-box.service"')
CORE_UPDATE = CORE_UPDATE.replace("/etc/alpine-release", '"$PWD/alpine-release"')
VERSION_FN = SOURCE[SOURCE.index("sing_box_version_from() {"):SOURCE.index("version_supports_naive() {")]
ASSET = "sing-box-1.14.6-linux-amd64.tar.gz"
MUSL_ASSET = "sing-box-1.14.6-linux-amd64-musl.tar.gz"
RELEASE_URL = "https://github.com/SagerNet/sing-box/releases/download/v1.14.6"
NEW_CORE = b'''#!/bin/sh
case "$1" in
    version) printf 'sing-box version 1.14.6\n' ;;
    check) [ "$CASE" != incompatible ] ;;
    *) exit 1 ;;
esac
'''
MUSL_CORE = NEW_CORE + b"# musl fixture\n"
OLD_CORE = b"#!/bin/sh\nprintf 'sing-box version 1.14.1\\n'\n"
HARNESS = r'''
set -eu
CASE=$1
export CASE
TMPDIR=$PWD
CONFIG_FILE="$PWD/config.json"
STATE_FILE="$PWD/manager.json"
MANAGED_SB_BIN="$PWD/managed/sing-box"
msg() { printf '%s\n' "$*"; }
warn() { printf '%s\n' "$*" >&2; }
err() { warn "$*"; exit 1; }
manager_state_is_valid() { :; }
load_state() { :; }
version_supports_required_features() { [ "$1" = 1.14.6 ]; }
minimum_sing_box_version() { printf '1.14.0\n'; }
detect_service_manager() {
    case "$CASE" in openrc|alpine*) SERVICE_KIND=openrc ;; *) SERVICE_KIND=systemd ;; esac
}
uname() { printf 'x86_64\n'; }
curl() {
    while [ "$#" -gt 0 ]; do
        case "$1" in
            https://api.github.com/repos/SagerNet/sing-box/releases/latest) cat release.json; return ;;
            https://github.com/SagerNet/sing-box/releases/download/v1.14.6/*) asset=${1##*/} ;;
            -o) cp "$asset" "$2"; return ;;
        esac
        shift
    done
    return 1
}
core_restart_proxy() { printf 'restart\n' >> calls; }
core_verify_running_proxy() { [ "$CASE" != rollback ]; }
mark_managed_core() { printf '%s\n' "$1" > marker; }
'''


def run_case(case, expected_rc):
    with tempfile.TemporaryDirectory(prefix="jiedian-core-update-") as temp:
        directory = Path(temp)
        distro = directory / "sing-box-old"
        managed = directory / "managed" / "sing-box"
        unit = directory / "sing-box.service"
        config = directory / "config.json"
        managed.parent.mkdir()
        for executable in (distro, managed):
            executable.write_bytes(OLD_CORE)
            executable.chmod(0o755)
        config.write_text("{}\n")
        (directory / "manager.json").write_text("{}\n")
        unix_path = subprocess.check_output(["sh", "-c", "pwd"], cwd=directory).decode().strip()
        if case.startswith("alpine"):
            (directory / "alpine-release").touch()
        if case == "openrc" or case.startswith("alpine"):
            original_unit = f'#!/sbin/openrc-run\ncommand="{unix_path}/{distro.name}"\ncommand_args="run -c {unix_path}/{config.name}"\n'
        else:
            original_unit = f"[Service]\nExecStart={unix_path}/{distro.name} run -c {unix_path}/{config.name}\nUser=sing-box\n"
        unit.write_bytes(original_unit.encode())
        assets = []
        for asset, binary in ((ASSET, NEW_CORE), (MUSL_ASSET, MUSL_CORE)):
            if case == "alpine-legacy" and asset == MUSL_ASSET:
                continue
            archive = directory / asset
            with tarfile.open(archive, "w:gz") as bundle:
                item = tarfile.TarInfo(asset[:-len(".tar.gz")] + "/sing-box")
                item.size = len(binary)
                item.mode = 0o755
                bundle.addfile(item, io.BytesIO(binary))
            digest = hashlib.sha256(archive.read_bytes()).hexdigest()
            asset_url = f"{RELEASE_URL}/{asset}"
            if case == "bad-hash" or (case == "alpine-bad-hash" and asset == MUSL_ASSET):
                digest = "0" * 64
            if case == "alpine-bad-url" and asset == MUSL_ASSET:
                asset_url = f"https://example.invalid/{asset}"
            assets.append({"name": asset, "browser_download_url": asset_url, "digest": f"sha256:{digest}"})
        (directory / "release.json").write_text(json.dumps({
            "draft": False, "prerelease": False, "tag_name": "v1.14.6",
            "assets": assets,
        }))
        runner = directory / "test.sh"
        runner.write_bytes((VERSION_FN + CORE_UPDATE + HARNESS + '\ncore_update "${2:-}"\n').encode())
        args = ["sh", "./test.sh", case]
        if case == "check":
            args.append("--check")
        result = subprocess.run(args, cwd=directory, capture_output=True, encoding="utf-8")
        assert result.returncode == expected_rc, (case, result.stdout, result.stderr)
        assert distro.read_bytes() == OLD_CORE
        assert config.read_text() == "{}\n"
        assert (directory / "manager.json").read_text() == "{}\n"
        calls = directory / "calls"
        if case in ("success", "openrc", "alpine", "alpine-legacy"):
            assert managed.read_bytes() == (MUSL_CORE if case == "alpine" else NEW_CORE)
            assert unit.read_text() == original_unit.replace(f"/{distro.name}", "/managed/sing-box")
            assert (directory / "marker").read_text() == "release-core\n"
            assert calls.read_text() == "restart\n"
        else:
            assert managed.read_bytes() == OLD_CORE
            assert unit.read_text() == original_unit
            assert not (directory / "marker").exists()
            if case == "rollback":
                assert calls.read_text() == "restart\nrestart\n"
            else:
                assert not calls.exists()
        assert not list(directory.glob("sb-manager-core-update.*"))
        assert not list(directory.rglob("*.backup.*"))


for name, returncode in (
    ("check", 0), ("bad-hash", 1), ("incompatible", 1), ("success", 0), ("openrc", 0),
    ("rollback", 1), ("alpine", 0), ("alpine-legacy", 0), ("alpine-bad-hash", 1), ("alpine-bad-url", 1),
):
    run_case(name, returncode)

print("PASS: core CLI check, digest rejection, config compatibility, migration from package binary, restart rollback")
print("PASS: Alpine prefers verified musl releases, with fallback for releases that only provide generic assets")
