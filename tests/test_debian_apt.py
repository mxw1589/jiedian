#!/usr/bin/env python3
"""Exercise Bullseye's retired APT suites without writing to the host repository state."""
import os
from pathlib import Path
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")
RECOVERY = SOURCE[SOURCE.index("apt_bullseye_missing_suite() {"):SOURCE.index("install_debian_core_package() {")]
RECOVERY = (RECOVERY.replace("/etc/os-release", "./os-release")
                    .replace("/etc/apt/", "./apt/")
                    .replace("/tmp/sb-manager-apt.", "./sb-manager-apt."))

MAIN_SOURCES = """deb http://deb.debian.org/debian bullseye main
deb [arch=amd64] http://deb.debian.org/debian/ bullseye-backports main
deb-src http://deb.debian.org/debian bullseye-backports main
deb http://security.debian.org/debian-security bullseye-security main
deb https://example.invalid/apt bullseye-backports main
"""

EXTRA_SOURCES = """Types: deb deb-src
URIs: https://deb.debian.org/debian/
 https://example.invalid/apt/
Suites: bullseye
 bullseye-backports
Components: main
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg

Types: deb
URIs: https://deb.debian.org/debian-security/
Suites: bullseye-security
Components: main

Types: deb
URIs: https://deb.sagernet.org/
Suites: *
Components: *
"""

HARNESS = r'''
set -eu
test_case=$1
export TEST_CASE="$test_case"
export TEST_CALLS="$PWD/calls"
install() { [ "$1" = -d ] && [ "$2" = -m ] || return 96; shift 3; mkdir -p "$@"; }
warn() { printf '%s\n' "$*" >&2; }
'''
APT_GET_STUB = r'''#!/bin/sh
set -eu
fixtures=normal
main_sources=''
extra_sources=''
while [ "${1:-}" = -o ]; do
    case "$2" in
        Dir::Etc::sourcelist=*) main_sources=${2#*=}; fixtures=isolated ;;
        Dir::Etc::sourceparts=*) extra_sources=${2#*=}/extra.sources ;;
        Dir::State::lists=*) [ -d "${2#*=}" ] || exit 96 ;;
    esac
    shift 2
done
operation=${1:-}
printf '%s %s\n' "$fixtures" "$operation" >> "$TEST_CALLS"
if [ "$fixtures" = isolated ]; then
    cp "$main_sources" "$PWD/last.list"
    cp "$extra_sources" "$PWD/last.sources"
fi
case "$TEST_CASE:$fixtures:$operation" in
    backports:normal:update|both:normal:update|bookworm:normal:update)
        printf 'Err:5 http://deb.debian.org/debian bullseye-backports Release\n  404  Not Found [IP: 2a04::1 80]\n'
        exit 100
        ;;
    stale:normal:install|security:normal:install|security:isolated:install|both:isolated:install)
        if [ "$fixtures" = normal ] || grep -q '^deb .* bullseye-security ' "$main_sources"; then
            printf 'Err:1 http://security.debian.org/debian-security bullseye-security/main amd64 curl amd64 7.74\n  404  Not Found [IP: 2a04::1 80]\n'
            exit 100
        fi
        ;;
    locked:normal:install)
        printf 'E: Could not get lock /var/lib/dpkg/lock-frontend\n'
        exit 100
        ;;
    other:normal:update)
        printf 'Err:5 https://example.invalid/apt bullseye-backports Release\n  404  Not Found\n'
        exit 100
        ;;
esac
exit 0
'''



def run_case(case, expected_status, expected_calls):
    with tempfile.TemporaryDirectory(prefix="jiedian-apt-") as work:
        directory = Path(work)
        apt = directory / "apt"
        sources = apt / "sources.list.d"
        sources.mkdir(parents=True)
        (apt / "sources.list").write_text(MAIN_SOURCES, encoding="utf-8")
        extra = sources / "extra.sources"
        extra.write_text(EXTRA_SOURCES, encoding="utf-8")
        codename = "bookworm" if case == "bookworm" else "bullseye"
        (directory / "os-release").write_bytes(f'ID=debian\nVERSION_CODENAME="{codename}"\n'.encode())
        fakebin = directory / "bin"
        fakebin.mkdir()
        apt_stub = fakebin / "apt-get"
        apt_stub.write_text(APT_GET_STUB, encoding="utf-8")
        apt_stub.chmod(0o755)
        (directory / "test.sh").write_bytes((HARNESS + RECOVERY + '\ndebian_install_packages --refresh curl\n').encode())
        env = dict(os.environ, PATH=f"{fakebin}:{os.environ.get('PATH', '')}")
        result = subprocess.run(["sh", "test.sh", case], cwd=directory, env=env, text=True, encoding="utf-8", capture_output=True)
        assert result.returncode == expected_status, (case, result.stdout, result.stderr)
        assert (directory / "calls").read_text().splitlines() == expected_calls
        assert (apt / "sources.list").read_text() == MAIN_SOURCES and extra.read_text() == EXTRA_SOURCES
        assert not list(directory.glob("sb-manager-apt.*"))

        if case not in ("backports", "stale", "security", "both"):
            return
        main = (directory / "last.list").read_text()
        mixed = (directory / "last.sources").read_text()
        assert "http://deb.debian.org/debian bullseye main" in main
        assert "https://example.invalid/apt bullseye-backports main" in main
        assert "https://deb.sagernet.org/" in mixed
        assert "Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg" in mixed
        if case in ("backports", "both"):
            assert "http://deb.debian.org/debian/ bullseye-backports" not in main
            assert "deb-src" not in main
            assert "URIs: https://deb.debian.org/debian/\nSuites: bullseye\n" in mixed
            assert "URIs: https://example.invalid/apt/\nSuites: bullseye bullseye-backports\n" in mixed
        assert ("bullseye-security" in main and "bullseye-security" in mixed) == (case in ("backports", "stale"))


run_case("normal", 0, ["normal update", "normal install"])
run_case("backports", 0, ["normal update", "isolated update", "isolated install"])
run_case("stale", 0, ["normal update", "normal install", "isolated update", "isolated install"])
run_case("security", 0, ["normal update", "normal install", "isolated update", "isolated install", "isolated update", "isolated install"])
run_case("both", 0, ["normal update", "isolated update", "isolated install", "isolated update", "isolated install"])
run_case("locked", 100, ["normal update", "normal install"])
run_case("other", 100, ["normal update"])
run_case("bookworm", 100, ["normal update"])
print("PASS: Bullseye APT backports and security 404 recovery, isolated indexes, preserved mixed source stanzas")
