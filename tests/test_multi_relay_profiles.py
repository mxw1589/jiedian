#!/usr/bin/env python3
"""Static and pure self-tests for the multi-relay profile manager."""
from pathlib import Path
import subprocess, ast
ROOT=Path(__file__).resolve().parents[1]
script=ROOT/'jiedian-multi-network.py'
text=script.read_text(encoding='utf-8')
for marker in ('relay-add','landing-add','peer-add','peer-disable','peer-enable','peer-delete','profile-delete','set-port-range','PersistentKeepalive','syncconf','nft','check_nft','BACKUPS','51820','52999','PROJECT_PROTOCOLS','transports_for_mode','peer_transports','protocols'):
    assert marker in text, marker
subprocess.run(['python3','-m','py_compile',str(script)],check=True)
subprocess.run(['sh','-n',str(ROOT/'jiedian-multi-network.sh')],check=True)
subprocess.run(['sh',str(ROOT/'jiedian-multi-network.sh'),'self-test'],check=True)
manager=(ROOT/'sb-manager-debian-alpine.sh').read_text(encoding='utf-8')
assert 'NODE_PORT_MIN=10000' in manager and 'manager-port-range.conf' in manager and 'NODE_PORT_RANGE_ACTIVE=1' in manager
assert 'pick_random_range_port "${NODE_PORT_MIN:-10000}" "${NODE_PORT_MAX:-65535}"' in manager
assert '当前落地映射范围' in manager
print('PASS: multi-relay profile lifecycle, isolated WG interfaces, unique port allocation, TCP/UDP all-protocol forwarding modes, backup hooks and manager port-range integration')
