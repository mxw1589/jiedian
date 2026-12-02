#!/usr/bin/env python3
"""The browser installer must pin the exact Shell artifact before replacement."""
from pathlib import Path
import hashlib
import re
import shutil
import subprocess
import tempfile
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[1]
html = (ROOT / "index.html").read_text(encoding="utf-8")
script_name = "sb-manager-debian-alpine.sh"
shell = (ROOT / script_name).read_bytes()
expected_version = re.search(r'const EXPECTED_VERSION="(\d+\.\d+\.\d+)";', html)
assert expected_version, "expected version pin missing or malformed"
raw = re.search(
    r'const RAW_URL="(https://raw\.githubusercontent\.com/mxw1589/jiedian/'
    r'([0-9a-f]{40})/sb-manager-debian-alpine\.sh)";', html
)
assert raw, "installer download URL must pin a Git commit"
if f'# PROJECT_VERSION={expected_version.group(1)}\n'.encode() not in shell:
    # A CLI release can precede the publication of its pinned browser installer.
    if (ROOT / ".git").exists() and shutil.which("git"):
        shell = subprocess.check_output(["git", "show", f"{raw.group(2)}:{script_name}"], cwd=ROOT)
    else:
        with urlopen(raw.group(1), timeout=15) as published:
            shell = published.read()
expected = re.search(r'const EXPECTED_SHA256="([0-9a-f]{64})";', html)
assert expected, "expected SHA-256 pin missing or malformed"
actual = hashlib.sha256(shell).hexdigest()
assert expected.group(1) == actual, f"HTML SHA-256 pin mismatch: expected {expected.group(1)}, actual {actual}"
version = re.search(rb'^# PROJECT_VERSION=([^\r\n]+)', shell, re.M)
assert version, "Shell project version missing"
assert f'const EXPECTED_VERSION="{version.group(1).decode()}";' in html
assert "ACTUAL_VERSION=$(sed -n" in html
assert 'sh -n "$SH"' in html
assert 'sha256sum "$SH"' in html and 'busybox sha256sum "$SH"' in html
assert 'install -m 0700 "$SH" "$MANAGER_TMP"' in html
assert 'mv -f "$MANAGER_TMP" "$MANAGER_PATH"' in html
assert 'mv -f "$MANAGER_BACKUP" "$MANAGER_PATH"' in html
assert 'WEB_INSTALL_INTEGRITY=1' in html and 'WEB_MANAGER_LOCK=1' in html
assert 'CF_DIAGNOSTICS=1' in html and 'WARP_BACKEND_SELECTION=1' in html
assert 'NAIVE_CLIENT_IP_TARGET=1' in html
assert 'NAIVE_ORIGIN_IP_ONLY=1' in html
assert '版本不匹配' in html and 'SHA-256 不匹配' in html
assert 'EXPECTED_SHA256=\'${EXPECTED_SHA256}\'' in html
assert 'if [ "$ACTUAL_SHA256" != "$EXPECTED_SHA256" ]' in html
assert 'echo "网页期望：$EXPECTED_SHA256"' in html
assert 'echo "实际下载：$ACTUAL_SHA256"' in html
assert 'trap \'\' HUP' in html
assert 'nohup sh "$RUNNER"' in html
assert 'STATUS_FILE="$STATUS"' in html
assert 'RUNNER_FILE="$RUNNER"' in html
assert 'MANAGER_BACKUP' in html and '严重警告：旧管理器恢复失败；备份已保留' in html
assert '为保护现有管理器，本次未替换' in html
assert 'require_marker()' in html and 'WEB_INSTALL_DIAGNOSTICS=1' in html
for marker in re.findall(r"^require_marker '([^']+)'$", html, re.M):
    assert marker.encode() in shell, f"installer requires a marker missing from the pinned Shell: {marker}"

# Render the actual command template and parse it with POSIX sh.
if shutil.which("node"):
    with tempfile.TemporaryDirectory(prefix="jiedian-web-command-") as td:
        generated = Path(td) / "generated-install.sh"
        node_script = """
const fs=require("fs");
const html=fs.readFileSync(process.argv[1],"utf8");
const start=html.indexOf("function oneCommandText(c){");
const end=html.indexOf("\\nfunction setEnabled",start);
const snippet=html.slice(start,end);
const RAW_URL=html.match(/const RAW_URL="([^"]+)";/)[1];
const EXPECTED_VERSION=html.match(/const EXPECTED_VERSION="([^"]+)";/)[1];
const EXPECTED_SHA256=html.match(/const EXPECTED_SHA256="([0-9a-f]{64})";/)[1];
const protocolLabels={anytls:"AnyTLS",ws_tls:"直连 WS TLS",ws_argo:"Argo WS TLS",ss2022:"Shadowsocks 2022",vless_reality:"VLESS + Reality",naive:"NaiveProxy",anytls_reality:"AnyTLS + Reality",snell_v6:"Snell v6"};
const selectedNames=p=>Object.entries(protocolLabels).filter(([key])=>p[key]).map(([,label])=>label).join("、");
const b64=s=>Buffer.from(s,"utf8").toString("base64");
eval(snippet+"; process.stdout.write(oneCommandText({protocol_policy:'preserve',node_ip_mode:'dual',protocols:{ws_argo:true}}));");
"""
        result = subprocess.run(
            ["node", "-e", node_script, str(ROOT / "index.html")],
            encoding="utf-8", capture_output=True, check=True
        )
        generated.write_bytes(result.stdout.encode())
        subprocess.run(["sh", "-n", str(generated)], check=True)
        command = result.stdout
        assert "nohup sh \"$RUNNER\"" in command
        assert "trap '' HUP" in command
        assert f"EXPECTED_SHA256='{expected.group(1)}'" in command
        assert 'echo "网页期望：$EXPECTED_SHA256"' in command
        assert 'echo "实际下载：$ACTUAL_SHA256"' in command
        inner = re.search(r'cat > "\$RUNNER" <<\'SB_INSTALL\'\n(.*?)\nSB_INSTALL\n', command, re.S)
        assert inner, "detached installer runner heredoc missing"
        inner_file = Path(td) / "inner-runner.sh"
        inner_file.write_bytes((inner.group(1) + "\n").encode())
        subprocess.run(["sh", "-n", str(inner_file)], check=True)
        assert 'trap \'\' HUP' in inner.group(1)
        assert 'if [ "$ACTUAL_SHA256" != "$EXPECTED_SHA256" ]' in inner.group(1)
        assert '严重警告：旧管理器恢复失败；备份已保留' in inner.group(1)

        # Simulate GitHub serving a stale but syntactically valid script. The
        # runner must report both hashes, fail before replacing the manager,
        # and write the non-zero status without an unset-variable error.
        fakebin = Path(td) / "bin"
        fakebin.mkdir()
        stale_remote = Path(td) / "stale-remote.sh"
        stale_remote.write_bytes(shell + b"\n# simulated stale remote revision\n")
        fake_curl = fakebin / "curl"
        fake_curl.write_bytes(
            b"#!/bin/sh\n"
            b"out=''\n"
            b"while [ \"$#\" -gt 0 ]; do\n"
            b"  if [ \"$1\" = '-o' ]; then shift; out=$1; fi\n"
            b"  shift\n"
            b"done\n"
            b"cp \"$FIXTURE\" \"$out\"\n"
        )
        fake_curl.chmod(0o755)
        status_file = Path(td) / "install.exit"
        runner_cleanup_file = Path(td) / "runner.cleanup"
        runner_cleanup_file.write_text("temporary", encoding="utf-8")
        env = dict(__import__("os").environ)
        env.update({
            "RUNNER_FILE": runner_cleanup_file.name,
            "STATUS_FILE": status_file.name,
            "FIXTURE": stale_remote.name,
        })
        mismatch = subprocess.run(
            ["sh", "-c", 'PATH="$PWD/bin:$PATH"; export PATH; exec sh ./inner-runner.sh'],
            cwd=td, env=env, encoding="utf-8", capture_output=True
        )
        assert mismatch.returncode != 0
        assert "网页期望：" in mismatch.stderr and "实际下载：" in mismatch.stderr
        assert "parameter not set" not in mismatch.stderr
        assert status_file.read_text(encoding="utf-8").strip() != "0"
        assert not runner_cleanup_file.exists()

print("PASS: Web installer pins exact Shell SHA-256/version, reports both hashes, runs detached from SSH, syntax-checks nested scripts, atomically replaces, and preserves failed-restore backup")
