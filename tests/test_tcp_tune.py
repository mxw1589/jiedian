#!/usr/bin/env python3
# Integration tests for the embedded Jiedian TCP tuning module.
from pathlib import Path
import os
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
source = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")
match = re.search(
    r"# BEGIN SB-MANAGER TCP TUNE\n(.*?)\n# END SB-MANAGER TCP TUNE",
    source,
    re.S,
)
assert match, "embedded TCP tune module markers missing"
functions = match.group(1)

assert "tcp_tune_buffer_for_bandwidth()" in functions
assert "tcp_tune_calculate_memory()" in functions
assert "tcp_tune_calculate_tw_buckets()" in functions
assert "net.ipv4.tcp_max_tw_buckets=${tune_tw_buckets}" in functions
assert "tune_cap_mb=$((tune_mem_mb / 32))" in functions
assert "net.ipv4.tcp_rmem=4096 131072" in functions
assert "net.ipv4.tcp_wmem=4096 65536" in functions
assert "net.ipv4.tcp_mem=${tune_tcp_mem}" in functions
assert "tcp_tune_restore_runtime" in functions
assert "tcp_tune_warn_conflicts" in functions
assert "SB-MANAGER TCP TUNE" in functions
assert "tc qdisc replace" not in functions
assert "iptables" not in functions
assert "sysctl --system" not in functions
assert "TCP_TUNE_CONF" in source
assert 'tcp_tune_command "$@"' in source
assert "tcp_tune_restore || warn" in source
assert "26) tcp_tune_menu" in source
assert "sb-manager tcp-tune apply" in functions

def make_fake_environment(td, alpine=False, ram_mb=512):
    from pathlib import Path
    base = Path(td)
    proc = base / "proc"
    app = base / "app"
    sysctl_dir = base / "sysctl.d"
    etc = base / "etc"
    app.mkdir()
    proc.mkdir()
    sysctl_dir.mkdir()
    etc.mkdir()
    keys = {
        "net.core.rmem_max": "212992",
        "net.core.wmem_max": "212992",
        "net.ipv4.tcp_rmem": "4096 131072 6291456",
        "net.ipv4.tcp_wmem": "4096 16384 4194304",
        "net.ipv4.tcp_mem": "4096 8192 16384",
        "net.ipv4.tcp_tw_reuse": "2",
        "net.ipv4.ip_local_port_range": "32768 60999",
        "net.core.somaxconn": "128",
        "net.ipv4.tcp_max_syn_backlog": "1024",
        "net.core.netdev_max_backlog": "1000",
        "net.ipv4.tcp_slow_start_after_idle": "1",
        "net.ipv4.tcp_mtu_probing": "0",
        "net.ipv4.tcp_notsent_lowat": "4294967295",
        "net.ipv4.tcp_fin_timeout": "60",
        "net.ipv4.tcp_max_tw_buckets": "4096",
        "net.ipv4.tcp_ehash_entries": "16000",
        "net.ipv4.tcp_fastopen": "1",
        "net.ipv4.tcp_keepalive_time": "7200",
        "net.ipv4.tcp_keepalive_intvl": "75",
        "net.ipv4.tcp_keepalive_probes": "9",
        "net.ipv4.udp_rmem_min": "4096",
        "net.ipv4.udp_wmem_min": "4096",
        "net.ipv4.tcp_syncookies": "1",
        "net.ipv4.tcp_congestion_control": "cubic",
        "net.core.default_qdisc": "fq_codel",
        "net.ipv4.tcp_available_congestion_control": "reno cubic bbr",
    }
    for key, value in keys.items():
        p = proc / key.replace(".", "/")
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(value + "\n", encoding="utf-8")
    meminfo = base / "meminfo"
    meminfo.write_text(f"MemTotal:       {ram_mb * 1024} kB\n", encoding="utf-8")
    fakebin = base / "bin"
    fakebin.mkdir()
    sysctl = fakebin / "sysctl"
    sysctl.write_text(r'''#!/bin/sh
set -eu
ROOT=${TCP_TUNE_PROC_ROOT:?}
if [ "$1" = "-n" ]; then
  key=$2
  path="$ROOT/$(printf '%s' "$key" | tr '.' '/')"
  [ -r "$path" ] || exit 1
  cat "$path"
elif [ "$1" = "-w" ]; then
  item=$2
  key=${item%%=*}
  value=${item#*=}
  path="$ROOT/$(printf '%s' "$key" | tr '.' '/')"
  [ -w "$path" ] || exit 1
  if [ "${TCP_TUNE_FAKE_CLAMP_KEY:-}" = "$key" ] && [ ! -e "$ROOT/.clamped-once" ]; then
    value=777
    : > "$ROOT/.clamped-once"
  fi
  printf '%s\n' "$value" > "$path"
  printf '%s = %s\n' "$key" "$value"
else
  exit 2
fi
''', encoding="utf-8")
    sysctl.chmod(0o755)
    alpine_conf = etc / "sysctl.conf"
    if alpine:
        alpine_conf.write_text("# user-owned setting\nvm.swappiness=10\n", encoding="utf-8")
    return {
        "base": base, "proc": proc, "app": app, "sysctl_dir": sysctl_dir,
        "meminfo": meminfo, "fakebin": fakebin, "alpine_conf": alpine_conf,
        "keys": keys,
    }

def run_harness(env, commands, alpine=False):
    base = env["base"]
    conf = env["sysctl_dir"] / "zz-sb-manager-tcp-tune.conf"
    backup = env["app"] / "tcp-tune-previous.conf"
    prelude = f'''#!/bin/sh
set -eu
PATH={env["fakebin"]}:/usr/bin:/bin
export PATH
TCP_TUNE_PROC_ROOT={env["proc"]}
TCP_TUNE_MEMINFO_FILE={env["meminfo"]}
TCP_TUNE_PAGE_SIZE=4096
TCP_TUNE_SYSCTL_DIR={env["sysctl_dir"]}
TCP_TUNE_CONF={conf}
TCP_TUNE_BACKUP_FILE={backup}
TCP_TUNE_ALPINE_SYSCTL_CONF={env["alpine_conf"]}
export TCP_TUNE_PROC_ROOT TCP_TUNE_MEMINFO_FILE TCP_TUNE_PAGE_SIZE TCP_TUNE_SYSCTL_DIR TCP_TUNE_CONF TCP_TUNE_BACKUP_FILE TCP_TUNE_ALPINE_SYSCTL_CONF
APP_DIR={env["app"]}
OS_FAMILY={"alpine" if alpine else "debian"}
need_root() {{ :; }}
msg() {{ printf '%s\n' "$*"; }}
warn() {{ printf 'WARN: %s\n' "$*" >&2; }}
err() {{ printf 'ERR: %s\n' "$*" >&2; exit 1; }}
bbr_available() {{ return 1; }}
enable_bbr() {{ :; }}
'''
    script = base / "harness.sh"
    script.write_text(prelude + "\n" + functions + "\n" + commands, encoding="utf-8")
    result = subprocess.run(["sh", str(script)], text=True, capture_output=True, timeout=20)
    assert result.returncode == 0, f"rc={result.returncode}\\nstdout={result.stdout}\\nstderr={result.stderr}\\ncommands={commands}"
    return result.stdout, result.stderr

with tempfile.TemporaryDirectory() as td:
    env = make_fake_environment(td, ram_mb=512)
    commands = r'''
tcp_tune_buffer_for_bandwidth 1000 asia | grep -qx 16
tcp_tune_buffer_for_bandwidth 1000 overseas | grep -qx 64
tcp_tune_buffer_for_bandwidth 500 asia | grep -qx 12
tcp_tune_buffer_for_bandwidth 500 overseas | grep -qx 32
tcp_tune_buffer_for_bandwidth 500 lossy | grep -qx 64
tcp_tune_buffer_for_bandwidth 100 lossy | grep -qx 24
tcp_tune_advise | grep -q "垃圾线路提速方案"
tcp_tune_calculate_memory 512 | grep -qx '8192 16384 32768'
tcp_tune_calculate_tw_buckets | grep -qx 8000
rm -f "$TCP_TUNE_PROC_ROOT/net/ipv4/tcp_ehash_entries"
printf '12000\n' > "$TCP_TUNE_PROC_ROOT/net/ipv4/tcp_max_tw_buckets"
tcp_tune_calculate_tw_buckets | grep -qx 12000
printf '4096\n' > "$TCP_TUNE_PROC_ROOT/net/ipv4/tcp_max_tw_buckets"
tcp_tune_calculate_tw_buckets | grep -qx 5000
printf '16000\n' > "$TCP_TUNE_PROC_ROOT/net/ipv4/tcp_ehash_entries"
rm -f "$TCP_TUNE_PROC_ROOT/net/ipv4/tcp_notsent_lowat"
tcp_tune_apply 1000 overseas
! grep -q '^net.ipv4.tcp_notsent_lowat=' "$TCP_TUNE_CONF"
grep -q '^net.core.rmem_max=16777216$' "$TCP_TUNE_CONF"
grep -q '^net.ipv4.tcp_rmem=4096 131072 16777216$' "$TCP_TUNE_CONF"
grep -q '^net.ipv4.tcp_mem=8192 16384 32768$' "$TCP_TUNE_CONF"
grep -q '^net.ipv4.tcp_max_tw_buckets=8000$' "$TCP_TUNE_CONF"
[ "$(cat "$TCP_TUNE_PROC_ROOT/net/core/rmem_max")" = 16777216 ]
[ "$(cat "$TCP_TUNE_PROC_ROOT/net/ipv4/tcp_max_tw_buckets")" = 8000 ]
cp "$TCP_TUNE_BACKUP_FILE" "$APP_DIR/backup.first"
tcp_tune_apply 500 asia
cmp -s "$APP_DIR/backup.first" "$TCP_TUNE_BACKUP_FILE"
tcp_tune_restore
[ "$(cat "$TCP_TUNE_PROC_ROOT/net/core/rmem_max")" = 212992 ]
[ "$(cat "$TCP_TUNE_PROC_ROOT/net/ipv4/tcp_rmem")" = "4096 131072 6291456" ]
[ "$(cat "$TCP_TUNE_PROC_ROOT/net/ipv4/tcp_max_tw_buckets")" = 4096 ]
[ ! -e "$TCP_TUNE_CONF" ]
[ ! -e "$TCP_TUNE_BACKUP_FILE" ]
'''

    run_harness(env, commands)

with tempfile.TemporaryDirectory() as td:
    env = make_fake_environment(td, ram_mb=512)
    commands = r'''
export TCP_TUNE_FAKE_CLAMP_KEY=net.ipv4.tcp_notsent_lowat
tcp_tune_apply 1000 asia
! grep -q '^net.ipv4.tcp_notsent_lowat=' "$TCP_TUNE_CONF"
[ "$(cat "$TCP_TUNE_PROC_ROOT/net/ipv4/tcp_notsent_lowat")" = 4294967295 ]
'''
    run_harness(env, commands)

with tempfile.TemporaryDirectory() as td:
    env = make_fake_environment(td, alpine=True, ram_mb=1024)
    commands = r'''
tcp_tune_apply 1000 asia
grep -q '^# user-owned setting$' "$TCP_TUNE_ALPINE_SYSCTL_CONF"
grep -q '^# BEGIN SB-MANAGER TCP TUNE$' "$TCP_TUNE_ALPINE_SYSCTL_CONF"
grep -q '^net.core.rmem_max=16777216$' "$TCP_TUNE_ALPINE_SYSCTL_CONF"
tcp_tune_restore
grep -q '^# user-owned setting$' "$TCP_TUNE_ALPINE_SYSCTL_CONF"
! grep -q 'SB-MANAGER TCP TUNE' "$TCP_TUNE_ALPINE_SYSCTL_CONF"
[ "$(cat "$TCP_TUNE_PROC_ROOT/net/core/rmem_max")" = 212992 ]
'''
    run_harness(env, commands, alpine=True)

with tempfile.TemporaryDirectory() as td:
    env = make_fake_environment(td, alpine=True, ram_mb=512)
    env["alpine_conf"].unlink()
    commands = r'''
set -x
tcp_tune_apply 1000 asia
[ -f "$TCP_TUNE_ALPINE_SYSCTL_CONF" ]
tcp_tune_restore
[ ! -e "$TCP_TUNE_ALPINE_SYSCTL_CONF" ]
'''
    run_harness(env, commands, alpine=True)

with tempfile.TemporaryDirectory() as td:
    env = make_fake_environment(td, alpine=True, ram_mb=512)
    env["alpine_conf"].write_text(
        "# user config\n# BEGIN SB-MANAGER TCP TUNE\nnet.core.rmem_max=123456\n# END SB-MANAGER TCP TUNE\n",
        encoding="utf-8",
    )
    commands = r"""
if tcp_tune_apply 1000 asia; then
  echo "unexpected apply success without original backup" >&2
  exit 1
fi
if tcp_tune_restore; then
  echo "unexpected restore success without original backup" >&2
  exit 1
fi
grep -q '^net.core.rmem_max=123456$' "$TCP_TUNE_ALPINE_SYSCTL_CONF"
"""
    run_harness(env, commands, alpine=True)

with tempfile.TemporaryDirectory() as td:
    env = make_fake_environment(td, ram_mb=512)
    conf = env["sysctl_dir"] / "zz-sb-manager-tcp-tune.conf"
    conf.write_text("# pre-existing unknown file\n", encoding="utf-8")
    commands = r'''
if tcp_tune_apply 1000 asia; then
  echo "unexpected apply success" >&2
  exit 1
fi
grep -q 'pre-existing unknown file' "$TCP_TUNE_CONF"
'''
    run_harness(env, commands)

print("PASS: bandwidth/region profiles, RAM cap, page-size-aware tcp_mem, supported-key filtering, backup idempotence, Debian persistence/restore, Alpine managed-block preservation/restore, and refusal to overwrite unknown config")
