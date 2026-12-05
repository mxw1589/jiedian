#!/usr/bin/env python3
"""Check quick and fixed Argo config generation without contacting Cloudflare."""
import gzip
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")


def extract_function(name, next_name):
    start = SOURCE.index(f"{name}() {{")
    return SOURCE[start:SOURCE.index(f"\n{next_name}() {{", start)]


if shutil.which("node"):
    browser = r'''
const fs = require('node:fs');
const html = fs.readFileSync(process.argv[1], 'utf8');
const ui = html.split('<script>\n')[1].split('\nids.forEach(id=>{')[0];
const fields = {pArgo: {checked: true}, argoMode: {value: 'quick'}};
const document = {getElementById: id => fields[id] || {value: '', checked: false, addEventListener() {}}};
eval(ui + `
const quick = validate(cfgFromForm());
fields.argoMode.value = 'fixed';
let missingTokenRejected = false;
fields.argoHost = {value: 'tunnel.example.com'};
try { validate(cfgFromForm()); } catch (error) { missingTokenRejected = error.message.includes('Token'); }
fields.argoToken = {value: 'eyJ' + 'a'.repeat(37)};
nodeIpMode = 'ipv6';
fields.argoServer = {value: '192.0.2.9'};
const fixed = validate(cfgFromForm());
process.stdout.write(JSON.stringify({quick, fixed, missingTokenRejected}));`);
'''
    configs = json.loads(subprocess.check_output(["node", "-e", browser, str(ROOT / "index.html")]))
    assert configs["quick"]["argo_mode"] == "quick"
    assert all(not configs["quick"][key] for key in ("argo_host", "argo_server", "argo_token"))
    assert configs["fixed"]["argo_mode"] == "fixed" and configs["fixed"]["argo_host"] == "tunnel.example.com"
    assert configs["fixed"]["argo_server"] == "192.0.2.9"
    assert configs["missingTokenRejected"]


create_service = extract_function("create_cloudflared_service", "argo_quick_process_matches_port")
create_service = create_service.replace('"/etc/systemd/system/$CLOUDFLARED_SERVICE.service"', '"./cloudflared.service"')
create_service = create_service.replace('"/etc/init.d/$CLOUDFLARED_SERVICE"', '"./cloudflared-openrc"')
quick_hostname = extract_function("argo_quick_hostname", "start_cloudflared_service")
valid_state = extract_function("manager_state_is_valid", "capture_web_state")

with tempfile.TemporaryDirectory(prefix="jiedian-argo-tunnel-") as tmp:
    work = Path(tmp)
    (work / "run").mkdir()
    (work / "run" / "quick.pid").write_bytes(b"123\n")
    (work / "run" / "quick.log").write_bytes(
        b"2026-12-01T00:00:00Z INF | https://new-tunnel.trycloudflare.com |\n"
    )
    state = dict.fromkeys([
        "enabled_anytls", "enabled_ws_tls", "enabled_vless_reality", "enabled_naive", "enabled_anytls_reality"
    ], False)
    state.update(enabled_ws_argo=True, argo_uuid="synthetic-id", argo_path="/ws-abc", argo_port=24800)
    for name, updates in [
        ("quick", {"argo_mode": "quick"}),
        ("old", {"argo_host": "tunnel.example.com"}),
        ("invalid", {"argo_mode": "invalid", "argo_host": "tunnel.example.com"}),
    ]:
        (work / f"{name}.json").write_text(json.dumps(dict(state, **updates)), encoding="utf-8")
    script = create_service + quick_hostname + valid_state + r'''
err() { printf '%s\n' "$*" >&2; exit 1; }
chown() { :; }
systemctl() { :; }
mkdir -p bin
printf '#!/bin/sh\nexit 0\n' > bin/rc-update
chmod 0700 bin/rc-update
PATH="$PWD/bin:$PATH"
export PATH
argo_quick_process_matches_port() { [ "$ARGO_PORT" = 24800 ]; }
CLOUDFLARED_BIN=/usr/bin/cloudflared
CLOUDFLARED_RUN=./connector
CLOUDFLARED_SERVICE=cloudflared-sb-tunnel
CLOUDFLARED_RUNTIME=./run
CONFIG_FILE=./config.json
ARGO_TOKEN_FILE=./token
ARGO_MODE=quick
ARGO_PORT=24800
SERVICE_KIND=systemd
create_cloudflared_service
sh -n connector
grep -q -- 'tunnel --edge-ip-version \"\$edge_ip_version\" --protocol http2 --no-autoupdate --loglevel info --url' connector
! grep -q -- '--token-file' connector
grep -q 'RuntimeDirectory=cloudflared-sb-tunnel' cloudflared.service
grep -q 'RuntimeDirectoryPreserve=yes' cloudflared.service
! argo_quick_hostname
printf '%s\n' 'INF Registered tunnel connection connIndex=0 protocol=quic' >> run/quick.log
[ "$(argo_quick_hostname)" = new-tunnel.trycloudflare.com ]
ARGO_PORT=24801
! argo_quick_hostname
SERVICE_KIND=openrc
create_cloudflared_service
sh -n cloudflared-openrc
grep -q 'checkpath --directory --owner sing-box:sing-box' cloudflared-openrc
ARGO_MODE=fixed
printf '%s\n' synthetic > token
create_cloudflared_service
sh -n connector
grep -q -- 'tunnel --edge-ip-version \"\$edge_ip_version\" --protocol auto --no-autoupdate --loglevel info run --token-file' connector
grep -q 'fixed.log' connector
! grep -q -- '--url' connector
STATE_FILE=quick.json
manager_state_is_valid
STATE_FILE=old.json
manager_state_is_valid
STATE_FILE=invalid.json
! manager_state_is_valid
'''
    (work / "harness.sh").write_bytes(("set -eu\n" + script).encode("utf-8"))
    stub_bin = work / "bin"
    stub_bin.mkdir()
    rc_update = stub_bin / "rc-update"
    rc_update.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
    rc_update.chmod(0o755)
    test_env = dict(os.environ, PATH=f"{stub_bin}:{os.environ.get('PATH', '')}")
    subprocess.run(["sh", "./harness.sh"], cwd=tmp, check=True, env=test_env)

print("PASS: fixed and quick Argo input, service command, hostname registration, and state compatibility")

with tempfile.TemporaryDirectory(prefix="jiedian-cloudflared-package-") as tmp:
    work = Path(tmp)
    binary = b"synthetic cloudflared payload\n"
    digest = hashlib.sha256(binary).hexdigest()
    package = "pool/main/c/cloudflared/cloudflared_2026.12.0_amd64.deb"
    index = gzip.compress((f"Package: cloudflared\nArchitecture: amd64\n"
                           f"Filename: {package}\nSHA256: {digest}\n").encode())
    (work / "Packages.gz").write_bytes(index)
    (work / "Release").write_bytes((f"SHA256:\n {hashlib.sha256(index).hexdigest()} "
                                    f"{len(index)} main/binary-amd64/Packages.gz\n").encode())
    (work / "package.deb").write_bytes(binary)
    dpkg = work / "dpkg-deb"
    dpkg.write_bytes(b'#!/bin/sh\n[ "$1" = -x ] || exit 1\nmkdir -p "$3/usr/bin"\ncp "$2" "$3/usr/bin/cloudflared"\n')
    dpkg.chmod(0o755)
    function = SOURCE.split("download_cloudflared_package() (", 1)[1].split("\n)\n", 1)[0]
    harness = r'''
OS_FAMILY=debian
PATH="$PWD:$PATH"
curl() {
    while [ "$1" != -o ]; do url=$1; shift; done
    case "$url" in
        *cloudflare-main.gpg|*InRelease) touch "$2" ;;
        *Packages.gz) cp "$PWD/Packages.gz" "$2" ;;
        */pool/main/c/cloudflared/cloudflared_2026.12.0_amd64.deb) cp "$PWD/package.deb" "$2" ;;
        *) return 7 ;;
    esac
}
gpgv() {
    [ "$1" = --keyring ] && [ "$3" = --output ] && [ "${BAD_SIGNATURE:-0}" = 0 ] || return 1
    cp "$PWD/Release" "$4"
}
'''
    (work / "harness.sh").write_bytes(("set -eu\n" + harness + "\ndownload_cloudflared_package() (" + function + "\n)\n"
        + "download_cloudflared_package amd64 ./cloudflared\n").encode())
    command = ["sh", "./harness.sh"]
    subprocess.run(command, cwd=tmp, check=True)
    assert (work / "cloudflared").read_bytes() == binary
    (work / "cloudflared").unlink()
    assert subprocess.run(command, cwd=tmp, env=dict(os.environ, BAD_SIGNATURE="1")).returncode != 0
    assert not (work / "cloudflared").exists()
    (work / "package.deb").write_bytes(b"wrong payload")
    assert subprocess.run(command, cwd=tmp, stderr=subprocess.DEVNULL).returncode != 0
    assert not (work / "cloudflared").exists()

print("PASS: Cloudflare package fallback verifies the signed index and rejects a bad signature or package hash")
