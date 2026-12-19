#!/usr/bin/env python3
"""Health monitoring, peer failover, listener detection and URI export helpers."""
from pathlib import Path
import importlib.util, subprocess
ROOT=Path(__file__).resolve().parents[1]
source=ROOT/'jiedian-multi-network.py'
spec=importlib.util.spec_from_file_location('jd_multi_1550', source)
m=importlib.util.module_from_spec(spec); spec.loader.exec_module(m)
# Same failover group selects lowest numeric priority; isolated primary is bypassed.
peers={
 '10.90.0.2': {'ip':'10.90.0.2','state':'active','failover_group':'svc','priority':10},
 '10.90.0.3': {'ip':'10.90.0.3','state':'active','failover_group':'svc','priority':20},
 '10.90.0.4': {'ip':'10.90.0.4','state':'isolated','failover_group':'svc','priority':1},
 '10.90.0.5': {'ip':'10.90.0.5','state':'active','priority':100},
}
selected=m.selected_forward_peers({'peers':peers})
assert {p['ip'] for p in selected}=={'10.90.0.2','10.90.0.5'}
peers['10.90.0.2']['state']='isolated'
selected=m.selected_forward_peers({'peers':peers})
assert {p['ip'] for p in selected}=={'10.90.0.3','10.90.0.5'}
# Handshake grace, stale isolation and recovery.
assert m.health_state_from_handshake(0,0,1000)==('active',0)
assert m.health_state_from_handshake(700,700,1000,150)==('isolated',700)
assert m.health_state_from_handshake(990,700,1000,150)==('active',990)
assert m.peer_health_state({'last_handshake':0,'created_at':100},0,0,0,250)[0]=='active'
assert m.peer_health_state({'last_handshake':0,'created_at':100},0,0,0,500)[0]=='isolated'
assert m.peer_health_state({'last_handshake':700,'last_activity':900,'last_rx_bytes':10},700,11,10,1000)[0]=='active'
# Actual listener parser and transport classification.
listeners=m.parse_ss_listeners('tcp LISTEN 0 128 0.0.0.0:443 0.0.0.0:*\nudp UNCONN 0 0 [::]:58884 [::]:*')
assert 443 in listeners['tcp'] and 58884 in listeners['udp']
assert m.link_transport('tuic://id:pw@192.0.2.1:58884')==('udp',)
assert m.link_transport('ss://YWVzLTI1Ni1nY206cGFzcw==@192.0.2.1:443')==('tcp','udp')
assert m.landing_allows_link({'port_start':20000,'port_end':30000,'transports':['tcp','udp']}, 'tuic://id:pw@192.0.2.1:25000', 25000)
assert not m.landing_allows_link({'port_start':20000,'port_end':30000,'transports':['tcp']}, 'tuic://id:pw@192.0.2.1:25000', 25000)
m.validate_peer_range({'10.0.0.2':{'ip':'10.0.0.2','port_start':20000,'port_end':30000,'failover_group':'g','transports':['tcp','udp']}},20000,30000,'g',['tcp','udp'])
try: m.validate_peer_range({'10.0.0.2':{'ip':'10.0.0.2','port_start':20000,'port_end':30000,'failover_group':'g','transports':['tcp','udp']}},30001,40000,'g',['tcp','udp'])
except m.JError: pass
else: raise AssertionError('same group must use identical port ranges')
# Rewrite public endpoint while preserving SNI/query/auth/port.
uri='vless://id@origin.example:443?security=reality&sni=origin.example#node'
assert m.rewrite_uri_host(uri,'203.0.113.7','relay-b-p20')=='vless://id@203.0.113.7:443?security=reality&sni=origin.example#node-relay-b-p20'
assert m.rewrite_uri_host('vless://id@abc.trycloudflare.com:443?type=ws#argo','203.0.113.7') is None
assert 'jiedian-export-client-links.timer' in source.read_text()
assert 'OnUnitActiveSec=30s' in source.read_text()
assert 'jiedian-health-' in source.read_text()
assert 'ensure_profile_timers' in source.read_text()
assert 'before-health-timer-migration' in source.read_text()
# Landing health uses WG byte counters so persistent keepalive prevents idle false positives.
original_run=m.subprocess.run
class FakeRun:
    returncode=0
    stdout='private\tpublic\t51820\t0\npeerkey\t(none)\t198.51.100.1:51820\t10.80.0.1/32\t500\t501\t900\t25\n'
try:
    m.subprocess.run=lambda *a,**k: FakeRun()
    profile={'iface':'jd-landing-a','created_at':1,'health_last_rx':500,'health_last_tx':899,'health_last_activity':0}
    state,latest=m.landing_handshake_state(profile,now=1100,stale_seconds=150)
    assert state=='active' and latest==500 and profile['health_last_activity']==1100
    state,latest=m.landing_handshake_state(profile,now=1300,stale_seconds=150)
    assert state=='offline'
finally:
    m.subprocess.run=original_run
# Probe a live loopback TCP listener and a closed local port.
import socket
server=socket.socket(); server.bind(('127.0.0.1',0)); server.listen(1); port=server.getsockname()[1]
assert m.probe_tcp_ports('127.0.0.1',[port])[0]
server.close()
assert not m.probe_tcp_ports('127.0.0.1',[port])[0]
subprocess.run(['python3','-m','py_compile',str(source)],check=True)
subprocess.run(['sh','-n',str(ROOT/'jiedian-multi-network.sh')],check=True)
subprocess.run(['sh',str(ROOT/'jiedian-multi-network.sh'),'self-test'],check=True,stdout=subprocess.DEVNULL)
print('PASS: health state transitions, failover selection, listener parsing, protocol transport detection and URI host rewriting')
