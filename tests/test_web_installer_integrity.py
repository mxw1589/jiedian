#!/usr/bin/env python3
"""The browser installer must pin the exact Shell artifact before replacement."""
from pathlib import Path
import hashlib
import json
import os
import re
import shutil
import signal
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
html = (ROOT / "index.html").read_text(encoding="utf-8")
shell = (ROOT / "sb-manager-debian-alpine.sh").read_bytes()
manager = shell.decode("utf-8")
expected_version = re.search(r'const EXPECTED_VERSION="(\d+\.\d+\.\d+)";', html)
assert expected_version, "expected version pin missing or malformed"
assert (
    'const RAW_URL="https://raw.githubusercontent.com/mxw1589/jiedian/main/sb-manager-debian-alpine.sh'
    f'?v={expected_version.group(1)}-hotfix3";'
) in html, "installer must use the hotfix cache key for the pinned manager artifact"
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
assert 'sh "$SH" install-web-config "$CFG"' in html
assert 'mv -f "$manager_stage" "$manager_target"' in manager
assert 'mv -f "$manager_backup" "$manager_target"' in manager
assert 'WEB_INSTALL_INTEGRITY=1' in html and 'WEB_MANAGER_LOCK=1' in html
assert "require_marker 'WEB_INSTALL_PROGRESS=1'" in html
assert 'CF_DIAGNOSTICS=1' in html and 'WARP_BACKEND_SELECTION=1' in html
assert "require_marker 'WEB_IP_SUBSCRIPTIONS=1'" in html
assert "require_marker 'SUBSCRIPTION_DEFAULT_NODE=1'" in html
assert "require_marker 'SUBSCRIPTION_TOKEN_ROTATION=1'" in html
assert "require_marker 'SUBSCRIPTION_FORMAT_UPDATER=1'" in html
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
assert '严重警告：旧管理器恢复失败；备份已保留' in manager
assert 'require_marker()' in html and 'WEB_INSTALL_DIAGNOSTICS=1' in html
for marker in re.findall(r"^require_marker '([^']+)'$", html, re.M):
    assert marker.encode() in shell, f"installer requires a marker missing from the pinned Shell: {marker}"

# Render the actual command template and parse it with POSIX sh.
if shutil.which("node"):
    browser_script = """
const fs = require("fs");
const html = fs.readFileSync(process.argv[1], "utf8");
const ui = html.split("<script>\\n")[1].split("\\nids.forEach(id=>{")[0];
const fields = {};
const document = {
  getElementById(id) {
    return fields[id] ||= {value: "", checked: false, addEventListener() {}};
  }
};
eval(ui + `
for(const id of ["pTrojan","pAnytls","pWs","pArgo","pSS2022","pReality","pNaive","pAnyReality","pSnell","pTuic"]) fields[id].checked=true;
fields.argoMode.value="quick";
fields.tlsDomain.value="edge.example.com";
fields.snellMode.value="default";
fields.tuicCongestion.value="bbr";
fields.certMode.value="http01";
const http=validate(cfgFromForm());
fields.certMode.value="cloudflare";
fields.cfZone.value="example.com";
fields.cfToken.value="fixture-token";
const dns=validate(cfgFromForm());
fields.certMode.value="manual";
fields.manualCertPath.value="/etc/ssl/fullchain.pem";
fields.manualKeyPath.value="/etc/ssl/privkey.pem";
const manual=validate(cfgFromForm());
fields.manualKeyPath.value="relative.pem";
let relativePathRejected=false;
try { validate(cfgFromForm()); } catch { relativePathRejected=true; }
for(const id of ["pTrojan","pAnytls","pWs","pArgo","pSS2022","pReality","pNaive","pAnyReality","pSnell","pTuic"]) fields[id].checked=false;
fields.pTsubasa.checked=true;
fields.tsubasaHost.value="vpn.example.com";
fields.tsubasaNetwork.value="10.9.0.0/24";
fields.tsubasaLicenseAccepted.checked=true;
fields.portTsubasa.value="15300";
nodeIpMode="dual";
protocolPolicy="preserve";
fields.certMode.value="none";
const tsubasa=cfgFromForm();
const tsubasaValidation=validate(tsubasa);
let privateHostRejected=false;
try { validate({...tsubasa,tsubasa_host:"192.168.1.10"}); } catch { privateHostRejected=true; }
let reservedHostRejected=false;
try { validate({...tsubasa,tsubasa_host:"192.0.0.3"}); } catch { reservedHostRejected=true; }
process.stdout.write(JSON.stringify({http,dns,manual,relativePathRejected,tsubasa,tsubasaValidation,privateHostRejected,reservedHostRejected}));`);
"""
    configs = json.loads(subprocess.check_output(
        ["node", "-e", browser_script, str(ROOT / "index.html")], encoding="utf-8"
    ))
    if shutil.which("jq"):
        web_install = manager[manager.index("install_web_config()"):]
        validator = re.search(r"jq -e '\n(.*?)\n    ' \"\$web_cfg\"", web_install, re.S)
        assert validator, "manager web-config jq validator missing"
        with tempfile.TemporaryDirectory(prefix="jiedian-jq-schema13-") as td:
            for label in ("http", "tsubasa"):
                config_file = Path(td) / f"{label}.json"
                config_file.write_text(json.dumps(configs[label]), encoding="utf-8")
                subprocess.run(
                    ["jq", "-e", validator.group(1), str(config_file)],
                    check=True, stdout=subprocess.DEVNULL
                )
    assert configs["http"]["cert_mode"] == "http01"
    assert configs["http"]["protocol_policy"] == "preserve" and configs["http"]["node_ip_mode"] == "dual"
    assert len(configs["http"]["protocols"]) == 11 and all(configs["http"]["protocols"][key] for key in configs["http"]["protocols"] if key != "tsubasa") and configs["http"]["protocols"]["tsubasa"] is False
    assert configs["dns"]["cf_zone_name"] == "example.com" and configs["dns"]["cf_token"] == "fixture-token"
    assert configs["manual"]["manual_cert_path"] == "/etc/ssl/fullchain.pem"
    assert configs["manual"]["manual_key_path"] == "/etc/ssl/privkey.pem"
    assert not configs["manual"]["cf_token"] and configs["relativePathRejected"]
    assert configs["tsubasa"]["schema"] == 13
    assert configs["tsubasa"]["protocols"]["tsubasa"] is True
    assert configs["tsubasa"]["tsubasa_host"] == "vpn.example.com"
    assert configs["tsubasa"]["tsubasa_network"] == "10.9.0.0/24"
    assert configs["tsubasa"]["tsubasa_license_accepted"] is True
    assert configs["tsubasa"]["ports"]["tsubasa"] == "15300"
    assert configs["tsubasaValidation"]["protocols"]["tsubasa"] is True
    assert configs["privateHostRejected"] is True
    assert configs["reservedHostRejected"] is True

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
const protocolLabels={anytls:"AnyTLS",ws_tls:"直连 WS TLS",ws_argo:"Argo WS TLS",ss2022:"Shadowsocks 2022",vless_reality:"VLESS + Reality",naive:"NaiveProxy",anytls_reality:"AnyTLS + Reality",snell_v6:"Snell v6",tuic:"TUIC v5",tsubasa:"Tsubasa VPN"};
const selectedNames=p=>Object.entries(protocolLabels).filter(([key])=>p[key]).map(([,label])=>label).join("、");
const b64=s=>Buffer.from(s,"utf8").toString("base64");
eval(snippet+"; process.stdout.write(oneCommandText({schema:13,protocol_policy:'preserve',node_ip_mode:'dual',protocols:{ws_argo:true,tsubasa:true},tsubasa_host:'vpn.example.com',tsubasa_network:'10.9.0.0/24',tsubasa_license_accepted:true,ports:{ws_argo:'12345',tsubasa:'15300'}}));");
"""
        result = subprocess.run(
            ["node", "-e", node_script, str(ROOT / "index.html")],
            encoding="utf-8", capture_output=True, check=True
        )
        generated.write_bytes(result.stdout.encode())
        subprocess.run(["sh", "-n", str(generated)], check=True)
        command = result.stdout
        assert "nohup sh \"$RUNNER\"" in command
        assert "WEB_CONFIG_SCHEMA=13" in command and "WEB_TSUBASA_VPN=1" in command
        encoded_cfg = re.search(r"printf '%s' '([A-Za-z0-9+/=]+)' \| base64 -d > \"\$CFG\"", command)
        assert encoded_cfg, "Tsubasa JSON config payload missing from generated command"
        payload = json.loads(__import__('base64').b64decode(encoded_cfg.group(1)))
        assert payload["schema"] == 13 and payload["protocols"]["tsubasa"] is True
        assert payload["tsubasa_host"] == "vpn.example.com" and payload["tsubasa_license_accepted"] is True
        assert "trap '' HUP" in command
        assert "printf '%s\\n' running" in command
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
        assert inner.group(1).index('if [ "$ACTUAL_SHA256" != "$EXPECTED_SHA256" ]') < inner.group(1).index('sh "$SH" install-web-config "$CFG"')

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
        env = dict(os.environ)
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

        # Execute the generated launcher itself. Gate the fixture installation
        # to observe the foreground wait and the detached worker independently.
        fixture = Path(td) / "install-fixture.sh"
        markers = re.findall(r"^require_marker '([^']+)'$", html, re.M)
        subscription_link = "https://192.0.2.1:8443/sub/fixture/sing-box.json"
        node_link = "vless://fixture"
        fixture.write_bytes((
            "#!/bin/sh\n"
            f"# PROJECT_VERSION={version.group(1).decode()}\n"
            + "".join(f"# {marker}\n" for marker in markers)
            + 'test "$1" = install-web-config && test -s "$2" || exit 99\n'
            + 'printf "65%% 准备 TLS 证书\\n" > "$SB_INSTALL_PROGRESS_FILE.tmp"\n'
            + 'mv "$SB_INSTALL_PROGRESS_FILE.tmp" "$SB_INSTALL_PROGRESS_FILE"\n'
            + ': > "$READY"\n'
            + 'while [ ! -f "$GATE" ]; do sleep 0.05; done\n'
            + 'if [ "$FIXTURE_RESULT" -eq 0 ]; then\n'
            + f'  printf "%s\\n" {subscription_link} {node_link} > "$SB_INSTALL_RESULTS_FILE"\n'
            + 'fi\n'
            + 'exit "$FIXTURE_RESULT"\n'
        ).encode())
        fake_id = fakebin / "id"
        fake_id.write_bytes(b"#!/bin/sh\nprintf '0\\n'\n")
        fake_id.chmod(0o755)
        if os.name == "nt":
            fake_install = fakebin / "install"
            fake_install.write_bytes(b'#!/bin/sh\n[ "$1" = -d ] && [ "$2" = -m ] || exit 1\nmkdir -p "$4"\n')
            fake_install.chmod(0o755)
        env["FIXTURE"] = fixture.name
        fixture_digest = hashlib.sha256(fixture.read_bytes()).hexdigest()

        def wait_until(condition, description):
            deadline = time.monotonic() + 10
            while not condition():
                assert time.monotonic() < deadline, f"timed out waiting for {description}"
                time.sleep(0.05)

        def run_launcher(name, result, interrupt=None):
            case = Path(td) / name
            case.mkdir()
            ready, gate = case / "ready", case / "gate"
            rendered = command.replace(expected.group(1), fixture_digest).replace(
                "LOG_DIR=/var/log/sb-manager-installer", f'LOG_DIR="$PWD/{name}/logs"'
            )
            rendered += '\nresult=$?\nprintf "login shell available\\n"\nexit "$result"\n'
            generated.write_bytes(rendered.encode())
            stdout_path, stderr_path = case / "stdout", case / "stderr"
            with stdout_path.open("wb") as out, stderr_path.open("wb") as err, subprocess.Popen(
                ["sh", "-c", 'PATH="$PWD/bin:$PATH"; export PATH; exec sh ./generated-install.sh'],
                cwd=td, env=dict(env, READY=f"{name}/ready", GATE=f"{name}/gate", FIXTURE_RESULT=str(result)),
                stdout=out, stderr=err,
                start_new_session=interrupt is not None
            ) as launcher:
                try:
                    wait_until(lambda: ready.exists() or launcher.poll() is not None, "installer start")
                    assert ready.exists(), stderr_path.read_text(encoding="utf-8")
                    status, = (case / "logs").glob("*.exit")
                    progress, = (case / "logs").glob("*.progress")
                    assert status.read_text(encoding="utf-8").strip() == "running"
                    assert launcher.poll() is None, "launcher returned before install completed"
                    wait_until(
                        lambda: "65% 准备 TLS 证书" in stdout_path.read_text(encoding="utf-8"),
                        "live progress in the waiting terminal"
                    )
                    assert "100%" not in stdout_path.read_text(encoding="utf-8")
                    if interrupt is not None:
                        os.killpg(launcher.pid, interrupt)
                        launcher.wait(timeout=10)
                        assert launcher.returncode != 0
                        assert status.read_text(encoding="utf-8").strip() == "running"
                    gate.touch()
                    wait_until(
                        lambda: status.read_text(encoding="utf-8").strip() == str(result),
                        "installer exit status"
                    )
                    assert progress.read_text(encoding="utf-8").strip().startswith("100%" if result == 0 else "65%")
                    if result == 0:
                        report, = (case / "logs").glob("*.results")
                        assert report.read_text(encoding="utf-8").splitlines() == [subscription_link, node_link]
                    if interrupt is None:
                        launcher.wait(timeout=10)
                        stdout, stderr = (path.read_text(encoding="utf-8") for path in (stdout_path, stderr_path))
                        assert launcher.returncode == result, (stdout, stderr)
                        assert "login shell available" in stdout
                        assert ("100% 安装完成。" in stdout if result == 0 else f"退出码：{result}" in stderr)
                        assert (subscription_link in stdout) == (result == 0)
                        assert (node_link in stdout) == (result == 0)
                finally:
                    gate.touch()

        run_launcher("success", 0)
        run_launcher("failure", 17)
        if os.name == "posix":
            run_launcher("disconnect", 0, signal.SIGHUP)
            run_launcher("interrupt", 0, signal.SIGINT)


print("PASS: web installer forms, artifact integrity, staged progress, exact exit status, and SSH disconnect")
