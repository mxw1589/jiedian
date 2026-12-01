#!/usr/bin/env python3
"""Tests batch add/remove parsing and transactional WARP suffix-state updates."""
from pathlib import Path
import json
import re
import shutil
import subprocess
import tempfile
import shlex

ROOT = Path(__file__).resolve().parents[1]
shell = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")
domain = shell[shell.index("domain_suffix_command() {"):shell.index("\nwarp_recover() {")]

parser = re.search(
    r'suffixes_json=\$\(jq -cn --args \'\n(.*?)\n\s*\' -- "\$@"\)',
    domain,
    re.S,
)
assert parser, "production batch parser jq expression not found"
parser_expr = parser.group(1)

def parse_args(*args):
    result = subprocess.run(
        ["jq", "-cn", "--args", parser_expr, "--", *args],
        text=True, capture_output=True
    )
    return result

if shutil.which("jq"):
    parsed = parse_args("example.com", "google.com", "youtube.com")
    assert parsed.returncode == 0, parsed.stderr
    assert json.loads(parsed.stdout) == ["example.com", "google.com", "youtube.com"]

    parsed = parse_args("one.example\ntwo.example", "three.example")
    assert parsed.returncode == 0
    assert json.loads(parsed.stdout) == ["one.example", "three.example", "two.example"]

    parsed = parse_args("Example.COM, google.com;youtube.com", "*.Example.com", ".foo.net", "bar.org.")
    assert parsed.returncode == 0, parsed.stderr
    assert json.loads(parsed.stdout) == ["bar.org", "example.com", "foo.net", "google.com", "youtube.com"]

    # Duplicates collapse, whitespace and case normalize.
    parsed = parse_args("Google.com, google.com", " GOOGLE.COM ")
    assert parsed.returncode == 0
    assert json.loads(parsed.stdout) == ["google.com"]

    # URLs, ports, paths, empty labels, wildcards and invalid labels fail closed.
    for invalid in ("https://example.com/path", "example.com:443", "foo..com", "-bad.com", "bad*.com", "*."):
        parsed = parse_args(invalid)
        assert parsed.returncode != 0, f"invalid suffix accepted: {invalid}"

    add = re.search(
        r'if ! jq --argjson add "\$suffixes_json" \'\n(.*?)\n\s*\' "\$WARP_STATE_FILE" > "\$warp_state_tmp"; then',
        domain,
        re.S,
    )
    remove = re.search(
        r'if ! jq --argjson remove "\$suffixes_json" \'\n(.*?)\n\s*\' "\$WARP_STATE_FILE" > "\$warp_state_tmp"; then',
        domain,
        re.S,
    )
    clear = re.search(
        r'if ! jq \'\n?(.*?)\' "\$WARP_STATE_FILE" > "\$warp_state_tmp"; then',
        domain,
        re.S,
    )
    assert add and remove and clear, "production state update jq expressions not found"

    def run_filter(expr, state, *args):
        with tempfile.TemporaryDirectory() as td:
            src = Path(td) / "state.json"
            src.write_text(json.dumps(state), encoding="utf-8")
            jq_args = ["jq", "-c"]
            if args:
                jq_args += ["--argjson", args[0], args[1]]
            jq_args += [expr, str(src)]
            result = subprocess.run(jq_args, text=True, capture_output=True, check=True)
            return json.loads(result.stdout)

    original = {"enabled": True, "domain_suffixes": ["Example.com", "old.net"]}
    added = run_filter(add.group(1), original, "add", '["google.com","example.com","youtube.com"]')
    assert added["enabled"] is True
    assert added["domain_suffixes"] == ["example.com", "google.com", "old.net", "youtube.com"]

    removed = run_filter(remove.group(1), added, "remove", '["google.com","old.net"]')
    assert removed["enabled"] is True
    assert removed["domain_suffixes"] == ["example.com", "youtube.com"]

    emptied = run_filter(remove.group(1), {"enabled": True, "domain_suffixes": ["example.com"]},
                         "remove", '["example.com"]')
    assert emptied["domain_suffixes"] == []
    assert emptied["enabled"] is False

    cleared = run_filter(clear.group(1), original)
    assert cleared["domain_suffixes"] == []
    assert cleared["enabled"] is False

assert 'cp -p "$WARP_STATE_FILE" "$warp_state_backup"' in domain
assert 'cp -p "$warp_state_backup" "$WARP_STATE_FILE"' in domain
assert '已批量删除' in domain and '已添加/确认' in domain
assert '输入一个或多个域名后缀' in shell

# Run the real POSIX shell function with isolated state files and stubbed WARP/sing-box services.
def exercise_real_command():
    with tempfile.TemporaryDirectory() as td:
        state_path = Path(td) / "warp-routing.json"
        config_path = Path(td) / "config.json"
        prefix = """#!/bin/sh
set -eu
APP_DIR=__APP_DIR__
WARP_STATE_FILE=__STATE__
CONFIG_FILE=__CONFIG__
need_root() { :; }
warn() { printf 'WARN: %s\\n' "$*" >&2; }
msg() { printf 'MSG: %s\\n' "$*"; }
err() { printf 'ERR: %s\\n' "$*" >&2; exit 1; }
install() { err 'domain commands must preserve sing-box directory permissions'; }
warp_proxy_healthcheck() { return 0; }
build_config() {
  if [ "${FAIL_WARP_REBUILD:-0}" = 1 ] && [ "${1:-}" = require-warp ]; then
    return 1
  fi
  if [ "$(jq -r '.enabled // false' "$WARP_STATE_FILE")" = true ] &&
     [ "$(jq -r '.domain_suffixes | length' "$WARP_STATE_FILE")" -gt 0 ]; then
    printf '%s\\n' '{"outbounds":[{"tag":"direct"},{"tag":"warp-proxy"}],"route":{"rules":[{"network":["tcp"],"action":"sniff"},{"network":["tcp"],"action":"route","outbound":"warp-proxy"}]}}' > "$CONFIG_FILE"
  else
    printf '%s\\n' '{"outbounds":[{"tag":"direct"}],"route":{"final":"direct","rules":[]}}' > "$CONFIG_FILE"
  fi
}
"""
        prefix = (prefix
                  .replace("__APP_DIR__", shlex.quote(str(td)))
                  .replace("__STATE__", shlex.quote(str(state_path)))
                  .replace("__CONFIG__", shlex.quote(str(config_path))))
        commands = r"""
domain_suffix_command add "Example.com, google.com; youtube.com"
jq -e '.domain_suffixes == ["example.com","google.com","youtube.com"] and .enabled == false' "$WARP_STATE_FILE" >/dev/null
domain_suffix_command list > "$APP_DIR/list.txt"
grep -Fx "example.com" "$APP_DIR/list.txt" >/dev/null
grep -Fx "google.com" "$APP_DIR/list.txt" >/dev/null
jq '.enabled=true' "$WARP_STATE_FILE" > "$WARP_STATE_FILE.tmp"
mv "$WARP_STATE_FILE.tmp" "$WARP_STATE_FILE"
domain_suffix_command add github.com another.net
jq -e '.domain_suffixes == ["another.net","example.com","github.com","google.com","youtube.com"] and .enabled == true' "$WARP_STATE_FILE" >/dev/null
cp "$CONFIG_FILE" "$CONFIG_FILE.before"
if FAIL_WARP_REBUILD=1 domain_suffix_command add unavailable.com; then exit 1; fi
cmp "$CONFIG_FILE" "$CONFIG_FILE.before"
jq -e '.domain_suffixes == ["another.net","example.com","github.com","google.com","youtube.com"] and .enabled == true' "$WARP_STATE_FILE" >/dev/null
domain_suffix_command add "*.Example.com"
jq -e '.domain_suffixes == ["another.net","example.com","github.com","google.com","youtube.com"] and .enabled == true' "$WARP_STATE_FILE" >/dev/null
domain_suffix_command remove "google.com youtube.com"
jq -e '.domain_suffixes == ["another.net","example.com","github.com"] and .enabled == true' "$WARP_STATE_FILE" >/dev/null
domain_suffix_command remove "example.com github.com another.net"
jq -e '.domain_suffixes == [] and .enabled == false' "$WARP_STATE_FILE" >/dev/null
domain_suffix_command add "example.com google.com"
domain_suffix_command clear
jq -e '.domain_suffixes == [] and .enabled == false' "$WARP_STATE_FILE" >/dev/null
"""
        harness = Path(td) / "harness.sh"
        harness.write_text(prefix + "\n" + domain + "\n" + commands, encoding="utf-8")
        result = subprocess.run(["sh", str(harness)], text=True, capture_output=True)
        assert result.returncode == 0, result.stdout + result.stderr

    with tempfile.TemporaryDirectory() as td:
        state_path = Path(td) / "warp-routing.json"
        prefix = """#!/bin/sh
set -eu
APP_DIR=__APP_DIR__
WARP_STATE_FILE=__STATE__
need_root() { :; }
warn() { :; }
msg() { :; }
err() { exit 1; }
warp_proxy_healthcheck() { return 0; }
build_config() { :; }
"""
        prefix = prefix.replace("__APP_DIR__", shlex.quote(str(td))).replace("__STATE__", shlex.quote(str(state_path)))
        harness = Path(td) / "invalid.sh"
        harness.write_text(prefix + "\n" + domain + '\ndomain_suffix_command add "good.com https://bad.com/path"\n',
                           encoding="utf-8")
        result = subprocess.run(["sh", str(harness)], text=True, capture_output=True)
        assert result.returncode != 0
        assert not state_path.exists(), "invalid batch must not create or partially modify state"

exercise_real_command()

print("PASS: multi-argument/comma/semicolon/space parsing, normalization, validation, deduplication, batch add/remove/clear and empty-set auto-disable")
