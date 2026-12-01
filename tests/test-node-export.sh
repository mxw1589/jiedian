#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
SCRIPT="$ROOT/sb-manager-debian-alpine.sh"
TMP="${TMPDIR:-/tmp}/jiedian-node-test-$$"
trap 'rm -f "$TMP"' EXIT HUP INT TERM
{
  sed -n '/^node_tag() {/,/^}/p' "$SCRIPT"
  sed -n '/^uri_host() {/,/^}/p' "$SCRIPT"
  sed -n '/^show_ss2022_node() {/,/^}/p' "$SCRIPT"
  cat <<'EOF'
NODE_PREFIX=HK
SS2022_PORT=8388
SS2022_PASSWORD=+//vAh/+D//+M0gLb9V7qQ==
SS2022_METHOD=2022-blake3-aes-128-gcm
show_ss2022_node IPv4 203.0.113.7
show_ss2022_node IPv6 2001:db8::7
EOF
} > "$TMP"
OUT=$(sh "$TMP")
printf '%s\n' "$OUT" | grep -Fq 'HK-ipv4-203.0.113.7-ss2022'
printf '%s\n' "$OUT" | grep -Fq 'HK-ipv6-2001:db8::7-ss2022'
auth='2022-blake3-aes-128-gcm:%2B%2F%2FvAh%2F%2BD%2F%2F%2BM0gLb9V7qQ%3D%3D'
printf '%s\n' "$OUT" | grep -Fq "ss://$auth@203.0.113.7:8388#HK-ipv4-203.0.113.7-ss2022"
printf '%s\n' "$OUT" | grep -Fq "ss://$auth@[2001:db8::7]:8388#HK-ipv6-2001%3Adb8%3A%3A7-ss2022"
echo 'PASS: IPv4 + IPv6 node output, prefix placement, SS2022 SIP002 percent-encoded credentials'
