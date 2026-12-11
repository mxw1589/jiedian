#!/usr/bin/env python3
# Regression tests for WireProxy UDP endpoint family selection and safe profile derivation.
from pathlib import Path
import os, subprocess, tempfile
ROOT=Path(__file__).resolve().parents[1]
shell=(ROOT/'sb-manager-debian-alpine.sh').read_text(encoding='utf-8')
start=shell.index('warp_udp_family_probe() {')
end=shell.index('warp_wireproxy_configured() {', start)
functions=shell[start:end]

harness=r'''#!/bin/sh
set -eu
WARP_WIREPROXY_DIR="$TEST_ROOT/warp"
mkdir -p "$WARP_WIREPROXY_DIR"
msg() { :; }
warn() { printf '%s\n' "$*" >&2; }
valid_ipv4_address() { printf '%s\n' "$1" | grep -Eq '^[0-9]+(\.[0-9]+){3}$'; }
valid_ipv6_literal() { case "$1" in *:*) return 0 ;; *) return 1 ;; esac; }
'''

with tempfile.TemporaryDirectory(prefix='jiedian-wireproxy-family-') as td:
    base=Path(td)
    fake=base/'bin'; fake.mkdir()
    (fake/'getent').write_text('''#!/bin/sh
case "$1 $2" in
  "ahostsv4 engage.cloudflareclient.com") printf '198.41.192.167 STREAM engage.cloudflareclient.com\\n198.41.192.167 DGRAM engage.cloudflareclient.com\\n' ;;
  "ahostsv6 engage.cloudflareclient.com") printf '2606:4700:4700::1111 STREAM engage.cloudflareclient.com\\n' ;;
  *) exit 2 ;;
esac
''')
    (fake/'ip').write_text('''#!/bin/sh
case "$1" in
 -4) [ "${TEST_V4_ROUTE:-1}" = 1 ] ;;
 -6) [ "${TEST_V6_ROUTE:-1}" = 1 ] ;;
 *) exit 2 ;;
esac
''')
    (fake/'python3').write_text('''#!/bin/sh
family="$2"
if [ "$family" = 4 ]; then [ "${TEST_V4_SOCKET:-1}" = 1 ]; else [ "${TEST_V6_SOCKET:-1}" = 1 ]; fi
''')
    for f in fake.iterdir(): f.chmod(0o755)
    profile='''[Interface]\nPrivateKey = TEST_PRIVATE_KEY_NOT_REAL\nAddress = 172.16.0.2/32, 2606:4700:110::2/128\nDNS = 1.1.1.1, 2606:4700:4700::1111\n\n[Peer]\nPublicKey = TEST_PUBLIC_KEY_NOT_REAL\nAllowedIPs = 0.0.0.0/0, ::/0\nEndpoint = engage.cloudflareclient.com:2408\nPersistentKeepalive = 25\n'''
    (base/'warp').mkdir()
    (base/'warp'/'wgcf-profile.conf').write_text(profile)
    script=base/'test.sh'
    script.write_text(harness+functions+r'''
# Prefer IPv4 when both families have a usable route/socket.
selected=$(warp_wireproxy_select_endpoint engage.cloudflareclient.com:2408)
[ "$selected" = '198.41.192.167|2408|4' ]

# Fall back to IPv6 when IPv4 route/socket is unavailable.
selected=$(TEST_V4_ROUTE=0 warp_wireproxy_select_endpoint engage.cloudflareclient.com:2408)
[ "$selected" = '2606:4700:4700::1111|2408|6' ]

# Fail closed when neither family is usable.
if TEST_V4_ROUTE=0 TEST_V6_ROUTE=0 warp_wireproxy_select_endpoint engage.cloudflareclient.com:2408 >/dev/null 2>&1; then exit 41; fi

# Derive a WireProxy-only profile, pinning its peer endpoint but preserving source profile.
warp_wireproxy_prepare_profile >/dev/null
[ "$(grep -c '^Endpoint = 198.41.192.167:2408$' "$WARP_WIREPROXY_DIR/wgcf-profile-wireproxy.conf")" -eq 1 ]
grep -q '^Endpoint = engage.cloudflareclient.com:2408$' "$WARP_WIREPROXY_DIR/wgcf-profile.conf"
grep -q '^AllowedIPs = 0.0.0.0/0, ::/0$' "$WARP_WIREPROXY_DIR/wgcf-profile-wireproxy.conf"
[ "$(stat -c '%a' "$WARP_WIREPROXY_DIR/wgcf-profile-wireproxy.conf")" = 600 ]
''')
    env=dict(os.environ, TEST_ROOT=str(base), PATH=str(fake)+':/usr/bin:/bin', TEST_V4_ROUTE='1', TEST_V6_ROUTE='1', TEST_V4_SOCKET='1', TEST_V6_SOCKET='1')
    subprocess.run(['/bin/sh',str(script)],env=env,check=True,capture_output=True,text=True)

assert 'WARP_WIREPROXY_ENDPOINT_FAMILY_AUTO=1' in shell
assert 'WARP_WIREPROXY_REPAIR=1' in shell
print('PASS: WireProxy IPv4 preference, IPv6 fallback, no-route fail-closed, numeric endpoint pinning, original WGCF profile preservation and file permissions')
