#!/usr/bin/env python3
from pathlib import Path
import re, subprocess
ROOT=Path(__file__).resolve().parents[1]
s=(ROOT/'sb-manager-debian-alpine.sh').read_text(encoding='utf-8')
assert 'warp_wireproxy_install()' in s
assert 'WGConfig = $WARP_WIREPROXY_DIR/wgcf-profile-wireproxy.conf' in s
assert 'warp_wireproxy_select_endpoint()' in s
assert 'warp_wireproxy_prepare_profile()' in s
assert 'warp_wireproxy_prepare_config()' in s
assert 'warp_wireproxy_write_service()' in s
service_writer = s[s.index('warp_wireproxy_write_service() {'):s.index('\nwarp_wireproxy_configured() {')]
assert 'RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX AF_NETLINK' in service_writer
assert 'StartLimitBurst=3' in s and 'RestartSec=10' in s
# Linux userspace WireGuard needs AF_NETLINK for route-netlink sockets.
assert 'RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX AF_NETLINK' in s
assert '# WARP_WIREPROXY_AF_NETLINK=1' in s
assert 'systemctl show "$WARP_WIREPROXY_SERVICE" -p RestrictAddressFamilies' in s
assert 'systemd 地址族白名单包含 AF_NETLINK' in s
assert 'chmod 0600 "$warp_profile_source"' in s
assert 'port_listening "$WARP_PROXY_PORT"' in s
assert 'warp_wireproxy_repair()' in s
assert 'warp_wireproxy_repair_fail_safe()' in s
assert 'warp_wireproxy_repair_fail_safe' in s[s.index('warp_wireproxy_repair() {'):s.index('warp_official_install() {')]
assert 'repair|fix) warp_wireproxy_repair ;;' in s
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
readme=(ROOT/'README.md').read_text(encoding='utf-8')
assert 'sb-manager warp wireproxy-install' in readme
assert 'Google / Gemini / YouTube 一键域名分流' in readme
assert 'sb-manager warp repair' in readme
assert 'googlevideo.com' in readme and 'googleapis.com' in readme
warp_readme_section=readme.split('### Google / Gemini / YouTube 一键域名分流',1)[1].split('```sh',1)[1].split('```',1)[0].strip()
subprocess.run(['sh','-n'],input=warp_readme_section,text=True,check=True)
assert 'sb-manager warp enable' in warp_readme_section
assert 'sb-manager warp outbound enable' not in warp_readme_section
subprocess.run(['sh','-n',str(ROOT/'sb-manager-debian-alpine.sh')],check=True)
print('PASS: Linux userspace WARP WireProxy backend, WGCF profile import, checksum verification, systemd lifecycle and sing-box SOCKS integration')
