#!/usr/bin/env python3
"""Check batch choices and credential rotation without altering a live service."""
import os
from pathlib import Path
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")


def section(start, end):
    return SOURCE[SOURCE.index(f"\n{start}()") : SOURCE.index(f"\n{end}()")]


with tempfile.TemporaryDirectory(prefix="jiedian-batch-") as directory:
    harness = Path(directory) / "harness.sh"
    harness.write_bytes((
        r"""#!/bin/sh
set -eu
msg() { :; }
warn() { printf '%s\n' "$*" >&2; }
err() { warn "$*"; exit 1; }
need_root() { :; }
derive_runtime_needs() { :; }
trim_value() { printf '%s' "$1"; }
valid_domain() { test "$1" = www.bing.com; }
capture_web_state() { :; }
manager_state_is_valid() { :; }
ask_argo_install_fields() { :; }
ask_value() {
    IFS= read -r REPLY || REPLY=''
    REPLY=${REPLY:-${2:-}}
    CONFIRM=$REPLY
}
show_nodes() { test "$1" = with-subscriptions; }
remove_cloudflared_local_service() { printf '%s\n' argo-removed; }

load_state() {
    ENABLE_ANYTLS=1 ENABLE_WS_TLS=1 ENABLE_VLESS_REALITY=0 ENABLE_NAIVE=0
    ENABLE_ANYTLS_REALITY=0 ENABLE_WS_ARGO=1 ENABLE_SS2022=0 ENABLE_SNELL_V6=0 ENABLE_TUIC=0
    WS_PORT=2053 ANYTLS_PORT=22345 ARGO_PORT=23456
    REALITY_PORT= NAIVE_PORT= ANYREALITY_PORT= SNELL_V6_PORT= TUIC_PORT= TUIC_UUID= TUIC_PASSWORD= TUIC_CONGESTION_CONTROL=bbr
    NEED_CERT=1 NEED_ORIGIN=0
    WS_UUID=old-ws ARGO_UUID=old-argo WS_PATH=/old-direct ARGO_PATH=/old-argo
    ANYTLS_PASSWORD=old-anytls ARGO_TOKEN=old-token
    TLS_DOMAIN=example.com ARGO_HOST=tunnel.example.com ARGO_MODE=fixed
    REALITY_SNI=www.bing.com
    if [ "${ALL_PROTOCOLS:-0}" -eq 1 ]; then
        ENABLE_VLESS_REALITY=1 ENABLE_NAIVE=1 ENABLE_ANYTLS_REALITY=1 ENABLE_SS2022=1 ENABLE_SNELL_V6=1
        SNELL_V6_MODE=unshaped
    fi
    STATE_FILE=$0
    PREVIOUS_ANYTLS_PORT=$ANYTLS_PORT PREVIOUS_WS_PORT=$WS_PORT PREVIOUS_ARGO_PORT=$ARGO_PORT
}

core() {
    if [ "${FAIL_RANDOM:-0}" -eq 1 ]; then return 1; fi
    case "$*" in
        'generate uuid') printf '%s\n' new-uuid ;;
        'generate reality-keypair') printf '%s\n' 'PrivateKey: new-private' 'PublicKey: new-public' ;;
        'generate rand --hex 8') printf '%s\n' aabbccddeeff1122 ;;
        *) return 1 ;;
    esac
}

openssl() {
    if [ "$*" = 'rand -hex 32' ]; then
        printf '%064d\n' 1
    else
        printf '%s\n' new-random
    fi
}
SB_BIN=core

apply_existing_install() {
    printf '%s\n' "add:$add_reality,$add_ss2022:$ENABLE_ANYTLS,$ENABLE_WS_TLS,$ENABLE_WS_ARGO"
}

build_config() {
    printf '%s\n' "build:$ENABLE_ANYTLS,$ENABLE_WS_TLS,$ENABLE_WS_ARGO"
    if [ "${CONFIRM:-}" = y ]; then
        printf '%s\n' "$ANYTLS_PORT,$WS_PORT,$ARGO_PORT:$ANYTLS_PASSWORD,$WS_UUID,$ARGO_UUID:$WS_PATH,$ARGO_PATH:$ARGO_TOKEN,$ARGO_HOST"
        if [ "${ALL_PROTOCOLS:-0}" -eq 1 ]; then
            printf '%s\n' "$REALITY_UUID,$REALITY_PRIVATE,$REALITY_PUBLIC,$REALITY_SID" \
                "$ANYREALITY_PASSWORD,$ANYREALITY_PRIVATE,$ANYREALITY_PUBLIC,$ANYREALITY_SID" \
                "$NAIVE_USERNAME,$NAIVE_PASSWORD,$SS2022_PASSWORD,$SNELL_V6_MODE,${#SNELL_V6_PSK}"
        fi
    fi
    test "${FAIL_BUILD:-0}" -eq 0
}
"""
        + section("select_protocols", "apply_added_protocols")
        + section("generate_install_credentials", "reuse_web_certificate")
        + section("remove_protocol", "edit_selected_protocol")
        + r"""
load_state
case "$1" in
    select) shift; select_protocols "$@" ;;
    add) shift; add_missing_protocols "$@" ;;
    remove) shift; remove_protocol "$@" ;;
    regenerate) regenerate_installed_nodes ;;
esac
"""
    ).encode("utf-8"))

    def run(*args, data=None, **flags):
        result = subprocess.run(["sh", str(harness), *args], input=(data or "").encode(), capture_output=True,
                                env=dict(os.environ, **flags))
        return subprocess.CompletedProcess(result.args, result.returncode, result.stdout.decode(), result.stderr.decode())

    assert run("select", "1", "6,2;6 1").stdout.split() == ["6", "2", "1"]
    assert run("select", "0", "10").stdout.split() == ["10"]
    assert run("select", "0", data="3;7,3\n").stdout.split() == ["3", "7"]
    assert run("select", "0", "9").stdout.strip() == "9"
    invalid = run("select", "1", "6 7")
    assert invalid.returncode != 0 and not invalid.stdout
    assert run("select", "0", data="0\n").stdout == ""
    added = run("add", "3,7", data="\n\n\n")
    assert added.returncode == 0 and added.stdout.splitlines()[-1] == "add:1,1:1,1,1", added
    assert run("remove", "1,2,6").returncode != 0
    assert "build:" not in run("remove", "2,6", data="no\n").stdout
    removed = run("remove", "2,6,2", data="DELETE\n")
    assert removed.returncode == 0 and removed.stdout.splitlines() == ["build:1,0,0", "argo-removed"], removed
    failed_remove = run("remove", "2,6", data="DELETE\n", FAIL_BUILD="1")
    assert failed_remove.returncode != 0 and "argo-removed" not in failed_remove.stdout
    assert "build:" not in run("regenerate", data="no\n").stdout
    assert "build:" not in run("regenerate", data="REGENERATE\n").stdout
    rotated = run("regenerate", data="y\n")
    assert rotated.returncode == 0 and rotated.stdout.splitlines() == [
        "build:1,1,1",
        "22345,2053,23456:new-random,new-uuid,new-uuid:/ws-new-random,/ws-new-random:old-token,tunnel.example.com",
    ], rotated
    all_nodes = run("regenerate", data="y\n", ALL_PROTOCOLS="1")
    assert all_nodes.returncode == 0 and all_nodes.stdout.splitlines()[-3:] == [
        "new-uuid,new-private,new-public,aabbccddeeff1122",
        "new-random,new-private,new-public,aabbccddeeff1122",
        "naive-new-random,new-random,new-random,unshaped,64",
    ], all_nodes
    failed_rotation = run("regenerate", data="y\n", FAIL_RANDOM="1")
    assert failed_rotation.returncode != 0 and "build:" not in failed_rotation.stdout

print("PASS: batch selection, last-protocol protection, and one-apply credential rotation")
