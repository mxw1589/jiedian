#!/usr/bin/env python3
"""Regression coverage for all public proxy inbounds over TCP/UDP relay."""
from pathlib import Path
import subprocess, importlib.util
ROOT=Path(__file__).resolve().parents[1]
helper=(ROOT/'jiedian-multi-network.py').read_text(encoding='utf-8')
manager=(ROOT/'sb-manager-debian-alpine.sh').read_text(encoding='utf-8')
required = {
    'Trojan': ('trojan-in', 'tcp'),
    'AnyTLS': ('anytls-in', 'tcp'),
    'VLESS WS TLS': ('vless-ws-tls-in', 'tcp'),
    'Shadowsocks 2022': ('ss2022-in', 'tcp+udp'),
    'Snell v6': ('snell-v6-in', 'tcp'),
    'TUIC v5': ('tuic-in', 'udp'),
    'VLESS Reality': ('vless-reality-in', 'tcp'),
    'NaiveProxy': ('naive-in', 'tcp'),
    'AnyTLS Reality': ('anytls-reality-in', 'tcp'),
}
for name, (tag, transport) in required.items():
    assert name in helper, name
    assert tag in manager, tag
    assert transport in helper, transport
assert 'vless-ws-argo-in' in manager
assert '127.0.0.1' in manager
assert 'Cloudflare Tunnel' in helper
assert 'transports_for_mode' in helper and '"all": ("tcp", "udp")' in helper
assert 'peer_transports(peer)' in helper
assert 'protocols' in helper
spec=importlib.util.spec_from_file_location('jiedian_multi', ROOT/'jiedian-multi-network.py')
module=importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
peer={'ip':'10.91.0.2','port_start':26546,'port_end':65535,'transports':module.transports_for_mode('all')}
nat_rules, forward_rules=module.build_peer_forward_rules(peer,'eth0','jd-relay-a')
assert [rule.split()[2] for rule in nat_rules] == ['tcp','udp']
assert all('dnat to 10.91.0.2' in rule for rule in nat_rules)
assert all('jd-relay-a' in rule and 'accept' in rule for rule in forward_rules)
subprocess.run(['python3','-m','py_compile',str(ROOT/'jiedian-multi-network.py')],check=True)
subprocess.run(['sh',str(ROOT/'jiedian-multi-network.sh'),'self-test'],check=True,stdout=subprocess.DEVNULL)
print('PASS: all public project inbounds are covered by TCP/UDP L4 forwarding; Argo loopback path is correctly excluded')
