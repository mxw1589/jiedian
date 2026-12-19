#!/usr/bin/env python3
"""Ensure the manager can restore missing network helpers from its own payload."""
import base64, io, re, tarfile, subprocess, tempfile, os
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
manager=(ROOT/'sb-manager-debian-alpine.sh').read_text(encoding='utf-8')
assert '# PROJECT_VERSION=1.5.50' in manager
assert 'network_ensure_tools() {' in manager
assert 'HEALTH_FAILOVER_VERSION=1.5.50' in manager
assert '    network_ensure_tools\n    network_script=' in manager
m=re.search(r"network_tool_payload\(\) \{\n    base64 -d <<'JIEDIAN_NETWORK_TOOLS_B64'\n(.*?)\nJIEDIAN_NETWORK_TOOLS_B64", manager, re.S)
assert m, 'embedded network payload missing'
data=base64.b64decode(''.join(m.group(1).split()), validate=True)
with tarfile.open(fileobj=io.BytesIO(data), mode='r:gz') as tf:
    names=set(tf.getnames())
    expected={'deploy_nat_relay.sh','deploy_nat_landing.sh','deploy_ss2022_landing.sh','deploy_landing.sh','deploy_relay.sh','xray-relay.sh','xray-relay-multi.sh','jiedian-multi-network.sh','jiedian-multi-network.py'}
    assert names == expected, (names, expected)
    for name in expected:
        member=tf.extractfile(name)
        assert member and member.read(), name
# Execute the actual recovery functions against a temporary directory.
start=manager.index('network_tool_payload() {')
end=manager.index('network_tools_menu() {', start)
functions=manager[start:end]
with tempfile.TemporaryDirectory(prefix='jiedian-net-tools-test-') as td:
    target=Path(td)/'installed-network-tools'
    harness=Path(td)/'harness.sh'
    harness.write_text('NETWORK_TOOLS_DIR='+repr(str(target))+'\nerr() { echo \"$*\" >&2; exit 1; }\n'+functions+'\nnetwork_ensure_tools\n', encoding='utf-8')
    subprocess.run(['sh', str(harness)], check=True)
    for name in expected:
        f=target/name
        assert f.is_file() and os.access(f, os.X_OK), name
    # A second invocation must be idempotent and leave the installed helpers intact.
    subprocess.run(['sh', str(harness)], check=True)
    # A stale helper from 1.5.48 must trigger refresh even when every file exists.
    stale=target/'jiedian-multi-network.py'
    stale.write_text('# PROTOCOL_MATRIX_VERSION=1.5.48\n', encoding='utf-8')
    subprocess.run(['sh', str(harness)], check=True)
    assert 'PROTOCOL_MATRIX_VERSION=1.5.50' in stale.read_text(encoding='utf-8')
subprocess.run(['sh','-n',str(ROOT/'sb-manager-debian-alpine.sh')],check=True)
print('PASS: manager embeds all network helpers and restores missing scripts at runtime')
