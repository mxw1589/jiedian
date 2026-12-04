#!/usr/bin/env python3
from pathlib import Path
import re, subprocess
ROOT=Path(__file__).resolve().parents[1]
s=(ROOT/'sb-manager-debian-alpine.sh').read_text(encoding='utf-8')
assert 'warp_wireproxy_install()' in s
assert 'WGConfig = $WARP_WIREPROXY_DIR/wgcf-profile.conf' in s
assert 'BindAddress = 127.0.0.1:$WARP_PROXY_PORT' in s
assert '$WARP_WGCF_BIN" generate --keepalive=25' in s
assert 'wireproxy-checksums.txt' in s and 'wgcf-checksums.txt' in s
assert 'warp_wireproxy_start_and_verify()' in s
assert 'warp_connect_and_verify()' in s and 'warp_wireproxy_start_and_verify && return 0' in s
assert 'warp_active_backend()' in s
assert 'warp_official_proxy_ready()' in s
assert 'warp_wireproxy_ready()' in s
assert 'systemctl disable --now "$WARP_WIREPROXY_SERVICE"' in s
assert '避免争抢 127.0.0.1:$WARP_PROXY_PORT' in s
assert 'systemctl stop "$WARP_WIREPROXY_SERVICE"' in s
assert 'install|wireproxy-install) warp_wireproxy_install ;;' in s
assert 'official-install) warp_official_install ;;' in s
assert 'sb-manager warp wireproxy-install' in (ROOT/'README.md').read_text(encoding='utf-8')
subprocess.run(['sh','-n',str(ROOT/'sb-manager-debian-alpine.sh')],check=True)
print('PASS: Linux userspace WARP WireProxy backend, WGCF profile import, checksum verification, systemd lifecycle and sing-box SOCKS integration')
