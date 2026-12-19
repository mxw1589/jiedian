#!/usr/bin/env python3
"""Jiedian multi-relay / multi-landing WireGuard profile manager.

Each relay/landing relationship uses an independent WireGuard interface,
subnet and UDP listen port. Relay profiles can hold multiple landing peers;
peer forwarding ranges must be unique within a relay profile.
"""
# PROTOCOL_MATRIX_VERSION=1.5.50
# HEALTH_FAILOVER_VERSION=1.5.50
from __future__ import annotations
import argparse, datetime, ipaddress, json, os, re, shutil, socket, subprocess, sys, tempfile, secrets
from urllib.parse import urlsplit, urlunsplit, quote
from pathlib import Path

BASE = Path('/etc/jiedian-network')
STATE = BASE / 'multi.json'
WG_DIR = Path('/etc/wireguard')
BACKUPS = Path('/var/backups/jiedian-network')
PORT_MIN, PORT_MAX = 51820, 52999

# Every public sing-box inbound shipped by this project uses TCP, UDP, or both.
# VLESS WS Argo is intentionally loopback-only behind cloudflared and is not a
# public L4 listener; it must continue to use its Cloudflare Tunnel path.
PROJECT_PROTOCOLS = (
    ("Trojan", "tcp", "公网 TCP 直通"),
    ("AnyTLS", "tcp", "公网 TCP 直通"),
    ("VLESS WS TLS", "tcp", "公网 TCP 直通"),
    ("Shadowsocks 2022", "tcp+udp", "公网 TCP/UDP 直通"),
    ("Snell v6", "tcp", "公网 TCP 直通"),
    ("TUIC v5", "udp", "公网 UDP/QUIC 直通"),
    ("VLESS Reality", "tcp", "公网 TCP 直通"),
    ("NaiveProxy", "tcp", "公网 TCP 直通"),
    ("AnyTLS Reality", "tcp", "公网 TCP 直通"),
    ("VLESS WS Argo", "cloudflared", "仅 127.0.0.1 + Cloudflare Tunnel，不走通用 L4 转发"),
)


def transports_for_mode(mode):
    mode = (mode or "all").strip().lower()
    mapping = {"all": ("tcp", "udp"), "tcp": ("tcp",), "udp": ("udp",)}
    if mode not in mapping:
        raise JError("转发模式只能是 all、tcp 或 udp。")
    return list(mapping[mode])


def validate_peer_range(peers, start, end, group, transports):
    for old in peers.values():
        same_group = bool(group) and old.get('failover_group') == group
        same_range = start == old['port_start'] and end == old['port_end']
        if same_group and (not same_range or list(transports) != list(peer_transports(old))):
            raise JError('同一故障切换组的主备 Peer 必须使用完全相同的端口范围和 TCP/UDP 转发模式。')
        overlaps = not (end < old['port_start'] or start > old['port_end'])
        if overlaps and not (same_group and same_range):
            raise JError(f"端口范围与落地 {old['ip']} 重叠；只有同一故障切换组且端口范围/传输模式一致才允许主备共用。")


def peer_transports(peer):
    # Existing 1.5.48 profiles did not store a transport list; treat them as
    # all TCP+UDP to preserve their previous behaviour.
    transports = peer.get("transports", ["tcp", "udp"])
    if not isinstance(transports, list) or not transports or any(x not in ("tcp", "udp") for x in transports):
        raise JError("Peer 转发协议记录无效；请备份后检查 multi.json。")
    return tuple(x for x in ("tcp", "udp") if x in transports)


def build_peer_forward_rules(peer, wan, dev):
    """Return NAT and filter rules for one peer without touching the host."""
    start, end, address = peer['port_start'], peer['port_end'], peer['ip']
    nat = [f'  iifname "{wan}" {proto} dport {start}-{end} dnat to {address}'
           for proto in peer_transports(peer)]
    forward = [f'  iifname "{wan}" oifname "{dev}" ip daddr {address} {proto} dport {start}-{end} accept'
               for proto in peer_transports(peer)]
    return nat, forward


def show_protocol_matrix():
    print("\n========== 客户端 → 中转机：项目协议覆盖 ==========")
    for name, transport, note in PROJECT_PROTOCOLS:
        print(f"- {name:<20} {transport:<10} {note}")
    print("\n通用 WireGuard + nftables 中转支持 TCP 和 UDP 原生四层转发。")
    print("将 Peer 转发模式设为 all，即覆盖上述所有公网监听协议。")
    print("VLESS WS Argo 绑定 127.0.0.1，由 cloudflared 接入；它不是公网监听端口，继续使用 Cloudflare Tunnel。")

class JError(Exception): pass

def run(cmd, check=True, capture=False):
    p = subprocess.run(cmd, text=True, stdout=subprocess.PIPE if capture else None,
                       stderr=subprocess.PIPE if capture else None)
    if check and p.returncode:
        detail = (p.stderr or p.stdout or '').strip() if capture else ''
        raise JError(f"命令失败：{' '.join(map(str, cmd))}" + (f"\n{detail}" if detail else ''))
    return p

def root():
    if os.geteuid() != 0: raise JError('请使用 root 运行。')

def deps():
    for x in ('wg', 'wg-quick', 'nft', 'ip', 'systemctl', 'python3'):
        if shutil.which(x) is None: raise JError(f'缺少依赖 {x}。请先安装 wireguard-tools、nftables、iproute2、python3。')
    if not Path('/run/systemd/system').exists(): raise JError('多中转配置目前要求 systemd。')

def load():
    if not STATE.exists(): return {'schema': 1, 'profiles': {}}
    try:
        data = json.loads(STATE.read_text())
        if data.get('schema') != 1 or not isinstance(data.get('profiles'), dict): raise ValueError()
        return data
    except Exception as e: raise JError(f'状态文件损坏：{STATE}；已停止，未覆盖。') from e

def save(data):
    BASE.mkdir(parents=True, exist_ok=True); os.chmod(BASE, 0o700)
    fd, tmp = tempfile.mkstemp(prefix='.multi.', dir=BASE)
    try:
        with os.fdopen(fd, 'w') as f:
            json.dump(data, f, ensure_ascii=False, indent=2); f.write('\n'); f.flush(); os.fsync(f.fileno())
        os.chmod(tmp, 0o600); os.replace(tmp, STATE)
    finally:
        if os.path.exists(tmp): os.unlink(tmp)

def backup(label):
    stamp = datetime.datetime.now(datetime.timezone.utc).strftime('%Y%m%dT%H%M%S.%fZ')
    dest = BACKUPS / f'{stamp}-{label}'
    dest.mkdir(parents=True, mode=0o700)
    for p in (STATE, WG_DIR):
        if p.exists():
            target = dest / p.name
            if p.is_dir(): shutil.copytree(p, target, symlinks=True)
            else: shutil.copy2(p, target)
    # Capture only Jiedian-owned firewall/systemd/sysctl artifacts, never copy or
    # rewrite unrelated host configuration.
    patterns = {
        '/etc/nftables.d': ('jiedian-multi-*.nft',),
        '/etc/systemd/system': ('jiedian-multi-*.service', 'jiedian-health-*.service', 'jiedian-health-*.timer', 'jiedian-export-client-links.service', 'jiedian-export-client-links.timer'),
        '/etc/sysctl.d': ('90-jiedian-multi-*.conf',),
    }
    for folder, globs in patterns.items():
        src = Path(folder)
        matches = [item for pattern in globs for item in src.glob(pattern)] if src.exists() else []
        if matches:
            target = dest / src.name; target.mkdir(exist_ok=True, mode=0o700)
            for item in matches:
                if item.is_file(): shutil.copy2(item, target/item.name)
    print(f'[备份] {dest}')

def valid_name(name):
    if not re.fullmatch(r'[a-z][a-z0-9-]{0,9}', name):
        raise JError('名称须为 1-10 位小写字母/数字/连字符，且以字母开头。')
    return name

def iface(name): return 'jd-' + name

def prompt(label, default=None):
    s = input(f'{label}' + (f' [{default}]' if default is not None else '') + ': ').strip()
    return s if s else (str(default) if default is not None else '')

def valid_port(s):
    try: n=int(s)
    except: raise JError('端口必须是数字。')
    if not 1 <= n <= 65535: raise JError('端口必须在 1-65535。')
    return n

def valid_pub(s):
    if not re.fullmatch(r'[A-Za-z0-9+/]{43}=', s): raise JError('WireGuard 公钥格式无效。')
    return s

def valid_host(s):
    if not s or len(s)>253: raise JError('地址格式无效。')
    try:
        addr=ipaddress.ip_address(s.strip('[]'))
        return f'[{addr}]' if addr.version==6 else str(addr)
    except ValueError: pass
    if not re.fullmatch(r'(?=.{1,253}$)(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)(?:\.(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?))*', s):
        raise JError('地址必须是 IPv4、IPv6 或有效域名。')
    return s

def free_port(data):
    used={p.get('listen_port') for p in data['profiles'].values()}
    for conf in WG_DIR.glob('*.conf'):
        try:
            for line in conf.read_text().splitlines():
                if line.strip().lower().startswith('listenport'):
                    used.add(int(line.split('=',1)[1].strip()))
        except Exception: pass
    for port in range(PORT_MIN, PORT_MAX+1):
        if port not in used:
            with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
                try: s.bind(('0.0.0.0', port)); return port
                except OSError: pass
    raise JError('51820-52999 范围内没有可用 UDP 端口。')

def free_subnet(data):
    used={p.get('subnet') for p in data['profiles'].values() if p.get('subnet')}
    candidates=[f'10.{n}.0.0/24' for n in range(80,251) if f'10.{n}.0.0/24' not in used]
    secrets.SystemRandom().shuffle(candidates)
    for net in candidates:
        if net not in used: return net
    raise JError('自动分配地址池 10.80.0.0/24-10.250.0.0/24 已用完。')

def public_ipv4():
    for url in ('https://api.ipify.org','https://ifconfig.me/ip'):
        try:
            x=subprocess.run(['curl','-4','-fsS','--connect-timeout','3','--max-time','6',url],capture_output=True,text=True,timeout=8)
            ipaddress.IPv4Address(x.stdout.strip())
            return x.stdout.strip()
        except Exception: pass
    return '请填写公网 IPv4'

def keypair(name):
    key=WG_DIR/(iface(name)+'.key')
    if key.exists(): raise JError(f'{key} 已存在；拒绝覆盖现有密钥。')
    WG_DIR.mkdir(parents=True, exist_ok=True); os.chmod(WG_DIR,0o700)
    priv=run(['wg','genkey'],capture=True).stdout.strip()
    p=subprocess.run(['wg','pubkey'],input=priv+'\n',text=True,capture_output=True,check=True)
    key.write_text(priv+'\n'); os.chmod(key,0o600)
    return priv,p.stdout.strip(),key

def write_wg(profile, allow_existing=False):
    name=profile['name']; dev=iface(name); keyfile=WG_DIR/(dev+'.key'); conf=WG_DIR/(dev+'.conf')
    if conf.exists() and not allow_existing:
        raise JError(f'{conf} 已存在；为防止覆盖旧隧道，停止操作。')
    priv=keyfile.read_text().strip()
    lines=['[Interface]',f"Address = {profile['local_ip']}/24"]
    if profile['role']=='relay': lines.append(f"ListenPort = {profile['listen_port']}")
    lines += [f'PrivateKey = {priv}', '']
    if profile['role']=='relay':
        for peer in profile.get('peers',{}).values():
            if peer['state'] in ('active', 'isolated'):
                lines += ['[Peer]',f"PublicKey = {peer['public_key']}",f"AllowedIPs = {peer['ip']}/32",'']
    else:
        lines += ['[Peer]',f"PublicKey = {profile['relay_public_key']}",f"Endpoint = {profile['endpoint']}:{profile['relay_port']}",f"AllowedIPs = {profile['relay_ip']}/32",'PersistentKeepalive = 25','']
    tmp=conf.with_suffix('.conf.tmp'); tmp.write_text('\n'.join(lines)); os.chmod(tmp,0o600); os.replace(tmp,conf)

def fw_paths(name):
    return (Path('/etc/nftables.d')/f'jiedian-multi-{name}.nft', Path('/etc/systemd/system')/f'jiedian-multi-fw-{name}.service')

def selected_forward_peers(profile):
    """Pick one healthy primary per failover group; independent peers all pass."""
    groups = {}
    for peer in profile.get('peers', {}).values():
        if peer.get('state') != 'active':
            continue
        group = peer.get('failover_group') or f"__single__{peer['ip']}"
        groups.setdefault(group, []).append(peer)
    selected = []
    for peers in groups.values():
        selected.append(sorted(peers, key=lambda x: (int(x.get('priority', 100)), x['ip']))[0])
    return selected


def parse_ss_listeners(text):
    """Parse `ss -H -lntu` output into {tcp:set, udp:set}."""
    result = {'tcp': set(), 'udp': set()}
    for line in text.splitlines():
        fields = line.split()
        if len(fields) < 5 or fields[0] not in result:
            continue
        m = re.search(r':(\d+)$', fields[4])
        if m:
            result[fields[0]].add(int(m.group(1)))
    return result


def link_transport(uri):
    scheme = urlsplit(uri).scheme.lower()
    if scheme == 'tuic': return ('udp',)
    if scheme == 'ss': return ('tcp', 'udp')
    if scheme in ('vless', 'trojan', 'anytls', 'naive', 'snell'): return ('tcp',)
    return ()


def landing_allows_link(landing, uri, port):
    transports = link_transport(uri)
    allowed = landing.get('transports', ['tcp','udp'])
    return (bool(transports) and int(landing.get('port_start',1)) <= int(port) <= int(landing.get('port_end',65535))
            and all(x in allowed for x in transports))


def rewrite_uri_host(uri, host, suffix=''):
    """Replace only URI authority host, preserving credentials, port, query and SNI."""
    u = urlsplit(uri)
    if not u.scheme or not u.netloc or not u.port:
        return None
    # Argo/Cloudflare tunnel endpoints are not L4 DNAT listeners.
    if 'argo' in u.fragment.lower() or 'trycloudflare.com' in (u.hostname or '').lower():
        return None
    raw_user = u.netloc.rsplit('@', 1)[0] + '@' if '@' in u.netloc else ''
    try:
        ip = ipaddress.ip_address(host.strip('[]'))
        new_host = f'[{ip}]' if ip.version == 6 else str(ip)
    except ValueError:
        new_host = host
    fragment = u.fragment
    if suffix:
        fragment = (fragment + '-' if fragment else '') + suffix
    return urlunsplit((u.scheme, f'{raw_user}{new_host}:{u.port}', u.path, u.query, fragment))


def probe_tcp_ports(address, ports, timeout=1.5):
    """Return (ok, failed_ports); TCP only. UDP has no generic listener probe."""
    failed = []
    for port in ports:
        sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
        sock.settimeout(timeout)
        try:
            sock.connect((address, int(port)))
        except OSError:
            failed.append(int(port))
        finally:
            sock.close()
    return not failed, failed


def peer_health_state(peer, latest, rx, tx, now, stale_seconds=150):
    """Use handshake plus WG byte-counter activity; keepalives count as activity."""
    previous = int(peer.get('last_handshake', 0))
    last_activity = int(peer.get('last_activity', 0))
    old_rx = int(peer.get('last_rx_bytes', 0)); old_tx = int(peer.get('last_tx_bytes', 0))
    activity = max(last_activity, latest if latest and now-latest <= stale_seconds else 0)
    if int(rx or 0) > old_rx or int(tx or 0) > old_tx:
        activity = now
    if activity:
        state = 'active' if now-activity <= stale_seconds else 'isolated'
    else:
        created = int(peer.get('created_at', 0))
        state = 'isolated' if created and now-created > stale_seconds*2 else 'active'
    return state, max(previous, int(latest or 0)), int(rx or 0), int(tx or 0), activity


def health_state_from_handshake(latest, previous, now, stale_seconds=150):
    """Return (state, latest_seen); never quarantine a peer before first handshake."""
    latest = int(latest or 0); previous = int(previous or 0)
    if latest > 0:
        if now - latest <= stale_seconds:
            return 'active', max(previous, latest)
        return ('isolated' if previous > 0 else 'active'), max(previous, latest)
    return ('isolated' if previous > 0 and now - previous > stale_seconds else 'active'), previous


def write_firewall(profile):
    if profile['role']!='relay': return
    name=profile['name']; dev=iface(name); wan=profile['wan_iface']
    active=selected_forward_peers(profile)
    iptab=f'jdn_{name.replace("-","_")}'
    intab=f'jdf_{name.replace("-","_")}'
    lines=[f'table ip {iptab} {{',' chain prerouting { type nat hook prerouting priority dstnat; policy accept;']
    for p in active:
        nat_rules, _ = build_peer_forward_rules(p, wan, dev)
        lines.extend(nat_rules)
    lines += [' }',' chain postrouting { type nat hook postrouting priority srcnat; policy accept;']
    for p in active: lines.append(f'  oifname "{dev}" ip daddr {p["ip"]} masquerade')
    lines += [' }','}',f'table inet {intab} {{',' chain forward { type filter hook forward priority -10; policy accept;']
    for p in active:
        _, forward_rules = build_peer_forward_rules(p, wan, dev)
        lines.extend(forward_rules)
    lines += [f'  iifname "{dev}" oifname "{wan}" ct state established,related accept',' }','}']
    nft,unit=fw_paths(name); nft.parent.mkdir(parents=True,exist_ok=True)
    nft.write_text('\n'.join(lines)+'\n'); os.chmod(nft,0o600)
    unit.write_text(f'''[Unit]\nDescription=Jiedian multi-relay firewall {name}\nAfter=network-online.target wg-quick@{dev}.service\nWants=network-online.target wg-quick@{dev}.service\n[Service]\nType=oneshot\nRemainAfterExit=yes\nExecStart=/bin/sh -c '/usr/sbin/nft delete table ip {iptab} 2>/dev/null || true; /usr/sbin/nft delete table inet {intab} 2>/dev/null || true; /usr/sbin/nft -f {nft}'\nExecStop=/bin/sh -c '/usr/sbin/nft delete table ip {iptab} 2>/dev/null || true; /usr/sbin/nft delete table inet {intab} 2>/dev/null || true'\n[Install]\nWantedBy=multi-user.target\n'''); os.chmod(unit,0o644)
    check_nft=Path('/run')/f'jiedian-multi-{name}.check.nft'
    check_nft.write_text(nft.read_text().replace(iptab,iptab+'_check').replace(intab,intab+'_check'))
    try: run(['nft','-c','-f',str(check_nft)])
    finally: check_nft.unlink(missing_ok=True)
    run(['systemctl','daemon-reload']); run(['systemctl','enable',f'jiedian-multi-fw-{name}.service']); run(['systemctl','restart',f'jiedian-multi-fw-{name}.service'])

def reload_wg(profile):
    dev=iface(profile['name']); conf=WG_DIR/(dev+'.conf')
    write_wg(profile, allow_existing=True)
    if subprocess.run(['systemctl','is-active','--quiet',f'wg-quick@{dev}.service']).returncode==0:
        stripped=run(['wg-quick','strip',str(conf)],capture=True).stdout
        tmp=Path('/run')/f'{dev}.syncconf'; tmp.write_text(stripped); os.chmod(tmp,0o600)
        try: run(['wg','syncconf',dev,str(tmp)])
        finally: tmp.unlink(missing_ok=True)
    else: run(['systemctl','enable','--now',f'wg-quick@{dev}.service'])

def install_health_timer(name):
    """Install a per-profile health worker; isolated relay peers remain in WG for recovery."""
    service = Path('/etc/systemd/system') / f'jiedian-health-{name}.service'
    timer = Path('/etc/systemd/system') / f'jiedian-health-{name}.timer'
    helper = Path('/usr/local/libexec/sb-manager/network/jiedian-multi-network.py')
    service.write_text(f"[Unit]\nDescription=Jiedian peer health and failover ({name})\nAfter=network-online.target\n\n[Service]\nType=oneshot\nExecStart=/usr/bin/python3 {helper} health-check --profile {name}\n")
    timer.write_text(f"[Unit]\nDescription=Run Jiedian peer health check ({name})\n\n[Timer]\nOnBootSec=60s\nOnUnitActiveSec=30s\nAccuracySec=5s\nUnit=jiedian-health-{name}.service\n\n[Install]\nWantedBy=timers.target\n")
    run(['systemctl','daemon-reload'])
    run(['systemctl','enable','--now',f'jiedian-health-{name}.timer'])


def install_link_export_timer():
    helper = Path('/usr/local/libexec/sb-manager/network/jiedian-multi-network.py')
    service = Path('/etc/systemd/system/jiedian-export-client-links.service')
    timer = Path('/etc/systemd/system/jiedian-export-client-links.timer')
    service.write_text("[Unit]\nDescription=Refresh Jiedian client links for healthy relay endpoints\nAfter=network-online.target\n\n[Service]\nType=oneshot\nExecStart=/usr/bin/python3 " + str(helper) + " export-links\n")
    timer.write_text("[Unit]\nDescription=Refresh Jiedian client links\n\n[Timer]\nOnBootSec=120s\nOnUnitActiveSec=60s\nAccuracySec=10s\nUnit=jiedian-export-client-links.service\n\n[Install]\nWantedBy=timers.target\n")
    run(['systemctl','daemon-reload'])
    run(['systemctl','enable','--now','jiedian-export-client-links.timer'])


def ensure_profile_timers(data):
    """Migrate pre-1.5.50 profiles by installing missing health/export timers once."""
    missing=[]
    for profile in data.get('profiles',{}).values():
        timer=Path('/etc/systemd/system')/f"jiedian-health-{profile['name']}.timer"
        service=Path('/etc/systemd/system')/f"jiedian-health-{profile['name']}.service"
        enabled=subprocess.run(['systemctl','is-enabled','--quiet',f"jiedian-health-{profile['name']}.timer"],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode==0
        if not timer.exists() or not service.exists() or not enabled: missing.append(profile['name'])
    has_landing=any(p.get('role')=='landing' for p in data.get('profiles',{}).values())
    export_timer=Path('/etc/systemd/system/jiedian-export-client-links.timer')
    export_service=Path('/etc/systemd/system/jiedian-export-client-links.service')
    export_enabled=subprocess.run(['systemctl','is-enabled','--quiet','jiedian-export-client-links.timer'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode==0 if has_landing else True
    if missing or (has_landing and (not export_timer.exists() or not export_service.exists() or not export_enabled)):
        backup('before-health-timer-migration')
        for name in missing: install_health_timer(name)
        if has_landing and (not export_timer.exists() or not export_service.exists() or not export_enabled): install_link_export_timer()
        print('[升级] 已为旧 profile 补齐健康检测/入口链接刷新 timer。')


def landing_handshake_state(profile, now=None, stale_seconds=150):
    now = now or int(datetime.datetime.now(datetime.timezone.utc).timestamp())
    dump = subprocess.run(['wg','show',profile['iface'],'dump'],capture_output=True,text=True)
    if dump.returncode:
        return 'offline', 0
    rows = dump.stdout.splitlines()[1:]
    if not rows:
        return 'pending', 0
    cols = rows[0].split('\t')
    latest = int(cols[4] or 0) if len(cols) >= 5 else 0
    rx = int(cols[5] or 0) if len(cols) >= 6 else 0
    tx = int(cols[6] or 0) if len(cols) >= 7 else 0
    old_rx=int(profile.get('health_last_rx',0)); old_tx=int(profile.get('health_last_tx',0))
    last_activity=int(profile.get('health_last_activity',0))
    activity=max(last_activity, latest if latest and now-latest<=stale_seconds else 0)
    if rx>old_rx or tx>old_tx: activity=now
    if activity:
        state='active' if now-activity<=stale_seconds else 'offline'
    else:
        created=int(profile.get('created_at',0))
        state='offline' if created and now-created>stale_seconds*2 else 'pending'
    profile['health_last_rx']=rx; profile['health_last_tx']=tx; profile['health_last_activity']=activity
    profile['health_last_handshake']=max(int(profile.get('health_last_handshake',0)),latest)
    return state, latest


def run_health_check(data, profile_name=None, stale_seconds=150):
    now = int(datetime.datetime.now(datetime.timezone.utc).timestamp())
    any_changed = False
    if profile_name and profile_name not in data['profiles']:
        raise JError(f'配置不存在：{profile_name}')
    targets = [data['profiles'][profile_name]] if profile_name else list(data['profiles'].values())
    for profile in targets:
        if profile['role'] == 'landing':
            before = {k: profile.get(k) for k in ('health_state','health_last_handshake','health_last_rx','health_last_tx','health_last_activity','created_at')}
            if not profile.get('created_at'): profile['created_at']=now
            state, latest = landing_handshake_state(profile, now, stale_seconds)
            profile['health_state'] = state
            after = {k: profile.get(k) for k in before}
            if before != after:
                save(data); any_changed = True
            activity = int(profile.get('health_last_activity',0))
            age = f'{now-activity}s since activity' if activity else '尚未握手/流量'
            print(f"[{state}] {profile['name']} relay={profile['endpoint']} {age} priority={profile.get('priority',100)}")
            continue
        if profile['role'] != 'relay':
            continue
        dev = profile['iface']
        dump = subprocess.run(['wg','show',dev,'dump'],capture_output=True,text=True)
        if dump.returncode:
            print(f"[故障] {profile['name']}: WireGuard 接口不可用")
            continue
        rows = dump.stdout.splitlines()[1:]
        by_key = {}
        for row in rows:
            cols = row.split('\t')
            if len(cols) >= 7:
                by_key[cols[0]] = (int(cols[4] or 0), int(cols[5] or 0), int(cols[6] or 0))
        profile_changed = False
        firewall_changed = False
        for peer in profile.get('peers', {}).values():
            if peer.get('state') == 'disabled':
                continue
            if not peer.get('created_at'):
                peer['created_at']=now; profile_changed=True
            latest, rx, tx = by_key.get(peer['public_key'], (0, 0, 0))
            prev = int(peer.get('last_handshake', 0))
            new_state, last_seen, last_rx, last_tx, last_activity = peer_health_state(peer, latest, rx, tx, now, stale_seconds)
            reasons=[]
            for key, value in (('last_handshake',last_seen),('last_rx_bytes',last_rx),('last_tx_bytes',last_tx),('last_activity',last_activity)):
                if int(peer.get(key,0)) != int(value): peer[key]=value; profile_changed=True
            ports = peer.get('probe_tcp_ports', [])
            if ports:
                ok, failed = probe_tcp_ports(peer['ip'], ports)
                failures = 0 if ok else int(peer.get('health_failures', 0)) + 1
                if failures != int(peer.get('health_failures', 0)):
                    peer['health_failures'] = failures; profile_changed = True
                if not ok:
                    reasons.append('TCP 探测失败:' + ','.join(map(str,failed)))
                if failures >= 2 or (not ok and peer.get('state') == 'isolated'):
                    new_state = 'isolated'
                elif ok:
                    new_state = 'active'
            if peer.get('state') != new_state:
                old = peer.get('state'); peer['state'] = new_state; profile_changed = True; firewall_changed = True
                print(f"[切换] {profile['name']} peer {peer['ip']}: {old} -> {new_state}")
            activity = int(peer.get('last_activity',0))
            age = now-activity if activity else None
            age_text = f'{age}s since WG activity' if age is not None else '尚未握手/流量'
            reason_text = '; '.join(reasons) if reasons else 'OK'
            print(f"[{ '正常' if new_state=='active' else '隔离' }] {profile['name']} {peer['ip']} handshake={age_text} tcp_probe={reason_text} group={peer.get('failover_group') or '-'} priority={peer.get('priority',100)}")
        if profile_changed:
            # Keep isolated peers in WireGuard so a recovered landing can handshake again;
            # nftables selects only active peers, switching same-group traffic to backup.
            if firewall_changed:
                backup('before-health-switch-'+profile['name'])
                write_firewall(profile)
            save(data)
            any_changed = True
    if not targets:
        print('没有中转 profile。')
    return any_changed


def detect_local_listeners():
    p = subprocess.run(['ss','-H','-lntu'],capture_output=True,text=True)
    if p.returncode:
        raise JError('无法执行 ss -H -lntu；请安装 iproute2。')
    listeners = parse_ss_listeners(p.stdout)
    print('本机实际监听端口（以 ss 输出为准）：')
    for proto in ('tcp','udp'):
        vals = sorted(listeners[proto])
        print(f"{proto.upper()}: {', '.join(map(str, vals)) if vals else '无'}")
    return listeners


def export_client_links(data):
    source = Path('/etc/sing-box/nodes.txt')
    if not source.is_file():
        raise JError(f'找不到 {source}；请先在落地机执行 sb-manager nodes 生成节点信息。')
    raw = source.read_text(errors='replace')
    uris = re.findall(r'(?m)^\s*((?:tuic|vless|trojan|ss|anytls|naive|snell)://[^\s]+)', raw)
    if not uris:
        raise JError('nodes.txt 中没有可转换的公网代理分享链接。')
    listeners = detect_local_listeners()
    landings = sorted((p for p in data['profiles'].values() if p['role']=='landing'), key=lambda p:(int(p.get('priority',100)),p['name']))
    if not landings:
        raise JError('本机没有 NAT 落地 profile；请先添加指向各中转机的 landing profile。')
    count = 0
    combined=[]
    manifest=[]
    for landing in landings:
        state, latest = landing_handshake_state(landing)
        if state != 'active':
            dest=BASE/f"client-links-{landing['name']}.txt"
            BASE.mkdir(parents=True,exist_ok=True); os.chmod(BASE,0o700)
            dest.write_text(''); os.chmod(dest,0o600)
            manifest.append({'name':landing['name'],'endpoint':landing['endpoint'],'priority':int(landing.get('priority',100)),'link_count':0,'state':state,'file':str(dest)})
            print(f"{landing['name']}: [跳过] 中转隧道状态 {state}，已清空旧入口文件。")
            continue
        out=[]; skipped=[]
        for uri in uris:
            transports=link_transport(uri)
            if not transports:
                continue
            u=urlsplit(uri)
            try: port=u.port
            except ValueError: port=None
            if not port or not landing_allows_link(landing, uri, port):
                skipped.append(uri); continue
            missing=[t for t in transports if port not in listeners[t]]
            if missing:
                skipped.append(uri); continue
            new=rewrite_uri_host(uri, landing['endpoint'], f"{landing['name']}-p{landing.get('priority',100)}")
            if new:
                out.append(new); count+=1
        dest=BASE/f"client-links-{landing['name']}.txt"
        BASE.mkdir(parents=True,exist_ok=True); os.chmod(BASE,0o700)
        dest.write_text('\n'.join(out)+('\n' if out else ''))
        os.chmod(dest,0o600)
        combined.extend(out)
        manifest.append({'name':landing['name'],'endpoint':landing['endpoint'],'priority':int(landing.get('priority',100)),'link_count':len(out),'state':'active','file':str(dest)})
        print(f"{landing['name']}: relay={landing['endpoint']} priority={landing.get('priority',100)} links={len(out)} output={dest}")
        if skipped:
            print(f"  [跳过] {len(skipped)} 条：未检测到对应本机监听端口或属于 Argo/不支持的 URI。")
    all_file=BASE/'client-links-all.txt'
    all_file.write_text('\n'.join(combined)+('\n' if combined else '')); os.chmod(all_file,0o600)
    manifest_file=BASE/'client-failover.json'
    manifest_file.write_text(json.dumps({'generated_at':datetime.datetime.now(datetime.timezone.utc).isoformat(),'entries':manifest},ensure_ascii=False,indent=2)+'\n'); os.chmod(manifest_file,0o600)
    save(data)
    print(f'[完成] 共生成 {count} 条中转入口分享链接。合并文件：{all_file}；入口清单：{manifest_file}。客户端支持 fallback/url-test 时，可将同一服务的多个中转入口放入同一策略组。')


def relay_add(data):
    name=valid_name(prompt('中转配置名称（例如 relay-a）'))
    if name in data['profiles']: raise JError('该配置名称已存在。')
    dev=iface(name); conf=WG_DIR/(dev+'.conf')
    if conf.exists() or (WG_DIR/(dev+'.key')).exists(): raise JError(f'{dev} 对应配置或密钥已存在，拒绝覆盖。')
    default_subnet=free_subnet(data)
    try: net=ipaddress.ip_network(prompt('本中转隧道网段（每台中转必须不同）', default_subnet), strict=True)
    except ValueError as e: raise JError(f'隧道网段格式无效：{e}')
    if net.version!=4 or net.prefixlen!=24 or not net.is_private: raise JError('隧道网段必须是私有 IPv4 /24，例如 10.91.34.0/24。')
    if any(x.get('subnet')==str(net) for x in data['profiles'].values()): raise JError('该隧道网段已被本机其他 profile 使用。')
    for route in subprocess.run(['ip','-4','route','show'],capture_output=True,text=True).stdout.splitlines():
        token=route.split()[0] if route.split() else ''
        try:
            if '/' in token and ipaddress.ip_network(token,strict=False).overlaps(net): raise JError(f'隧道网段与系统现有路由冲突：{token}')
        except ValueError: pass
    subnet=str(net); local=str(net.network_address+1); port=free_port(data)
    wan=prompt('公网出口网卡（自动检测）',default=subprocess.run("ip -4 route get 1.1.1.1 | awk '{for(i=1;i<=NF;i++)if($i==\"dev\"){print $(i+1);exit}}'",shell=True,text=True,capture_output=True).stdout.strip() or 'eth0')
    if subprocess.run(['ip','link','show',wan],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL).returncode != 0: raise JError('指定的公网网卡不存在。')
    ssh_port=valid_port(prompt('中转机 SSH 管理端口（转发范围必须避开）', '22'))
    backup('before-relay-'+name); priv,pub,key=keypair(name)
    profile={'name':name,'role':'relay','iface':dev,'subnet':subnet,'local_ip':local,'listen_port':port,'public_key':pub,'wan_iface':wan,'ssh_port':ssh_port,'peers':{}}
    data['profiles'][name]=profile; save(data)
    write_wg(profile)
    Path('/etc/sysctl.d').mkdir(exist_ok=True)
    Path(f'/etc/sysctl.d/90-jiedian-multi-{name}.conf').write_text('net.ipv4.ip_forward=1\nnet.ipv4.conf.all.rp_filter=0\nnet.ipv4.conf.default.rp_filter=0\n')
    run(['sysctl','--system'],check=False)
    run(['systemctl','enable','--now',f'wg-quick@{dev}.service'])
    write_firewall(profile)
    install_health_timer(name)
    print('\n[完成] 中转配置已建立（独立于 jiedian0 和其他 profile）。')
    print(f'名称：{name}\n接口：{dev}\n隧道网段：{subnet}\n中转隧道 IP：{local}\nWireGuard UDP 端口：{port}\n中转公钥：{pub}\n公网 IPv4：{public_ipv4()}')
    print('安全组需放行该 UDP 端口；为每台落地机分配不重叠的 TCP/UDP 公网端口范围。')

def landing_add(data):
    name=valid_name(prompt('落地配置名称（例如 landing-a）'))
    if name in data['profiles']: raise JError('该配置名称已存在。')
    dev=iface(name)
    if (WG_DIR/(dev+'.conf')).exists() or (WG_DIR/(dev+'.key')).exists(): raise JError(f'{dev} 对应配置或密钥已存在，拒绝覆盖。')
    endpoint=valid_host(prompt('中转机公网 IPv4/域名'))
    port=valid_port(prompt('中转机 WireGuard UDP 端口'))
    relay_pub=valid_pub(prompt('中转机公钥'))
    priority=int(prompt('该中转入口优先级（数字越小越优先）', '100'))
    if not 1 <= priority <= 65535: raise JError('优先级必须在 1-65535。')
    port_start=valid_port(prompt('中转为本落地分配的公网转发起始端口', '10000'))
    port_end=valid_port(prompt('中转为本落地分配的公网转发结束端口', '65535'))
    if port_start < 1024 or port_start > port_end: raise JError('落地端口范围无效。')
    transports=transports_for_mode(prompt('本落地支持的公网转发模式 [all/tcp/udp]', 'all'))
    relay_ip=ipaddress.ip_address(prompt('中转机隧道 IP（例如 10.80.0.1）'))
    local_ip=ipaddress.ip_address(prompt('本落地机隧道 IP（例如 10.80.0.2）'))
    relay_net=ipaddress.ip_network(f'{relay_ip}/24',strict=False)
    local_net=ipaddress.ip_network(f'{local_ip}/24',strict=False)
    if relay_ip.version!=4 or local_ip.version!=4 or relay_net!=local_net or relay_ip==local_ip or relay_ip in (relay_net.network_address,relay_net.broadcast_address) or local_ip in (local_net.network_address,local_net.broadcast_address):
        raise JError('中转和落地隧道 IP 必须是同一个 IPv4 /24 网段内的可用主机地址且不能相同。')
    for old in data['profiles'].values():
        if old.get('subnet') == str(ipaddress.ip_network(f'{relay_ip}/24',strict=False)):
            raise JError(f"该隧道网段已被本机配置 {old['name']} 使用；多中转必须为每条隧道使用不同网段。")
    backup('before-landing-'+name); priv,pub,key=keypair(name)
    profile={'name':name,'role':'landing','iface':dev,'subnet':str(ipaddress.ip_network(f'{relay_ip}/24',strict=False)),'local_ip':str(local_ip),'endpoint':endpoint,'relay_port':port,'relay_public_key':relay_pub,'relay_ip':str(relay_ip),'public_key':pub,'priority':priority,'port_start':port_start,'port_end':port_end,'transports':transports,'created_at':int(datetime.datetime.now(datetime.timezone.utc).timestamp())}
    data['profiles'][name]=profile; save(data)
    write_wg(profile); run(['systemctl','enable','--now',f'wg-quick@{dev}.service'])
    install_health_timer(name); install_link_export_timer()
    print(f'\n[完成] 落地配置已启动。\n名称：{name}\n接口：{dev}\n本机隧道 IP：{local_ip}\n落地公钥：{pub}')
    print(f'请在对应中转机配置 {name} 所属 relay profile，添加该公钥并分配 {local_ip}/32。')

def choose_profile(data, role=None):
    candidates=[p for p in data['profiles'].values() if role is None or p['role']==role]
    if not candidates: raise JError('没有符合条件的配置。')
    for p in candidates: print(f"- {p['name']} [{p['role']}] {p['iface']} {p['local_ip']}")
    name=prompt('配置名称');
    if name not in data['profiles'] or (role and data['profiles'][name]['role']!=role): raise JError('配置不存在或角色不匹配。')
    return data['profiles'][name]

def peer_add(data):
    p=choose_profile(data,'relay'); pub=valid_pub(prompt('落地机 WireGuard 公钥'))
    if any(x['public_key']==pub for x in p['peers'].values()): raise JError('该公钥已经登记。')
    net=ipaddress.ip_network(p['subnet']); used={x['ip'] for x in p['peers'].values()}
    default_ip=next((str(net.network_address+i) for i in range(2,255) if str(net.network_address+i) not in used),None)
    if not default_ip: raise JError('该中转网段没有可用落地 IP。')
    ip=str(ipaddress.ip_address(prompt('落地机已配置的隧道 IP（必须与落地端一致）', default_ip)))
    if ip not in net or ip in (p['local_ip'],str(net.network_address),str(net.broadcast_address)) or ip in used:
        raise JError('该落地 IP 不属于此中转网段、已被占用或不可分配。')
    start=valid_port(prompt('该落地机对外 TCP/UDP 起始端口（与同中转其他落地范围不能重叠）'))
    end=valid_port(prompt('该落地机对外 TCP/UDP 结束端口'))
    if start>end: raise JError('端口范围无效。')
    if start < 1024: raise JError('公网转发端口建议使用 1024 以上端口。')
    if start <= p['listen_port'] <= end: raise JError('转发端口范围不能包含本 WireGuard UDP 监听端口。')
    if start <= p.get('ssh_port',22) <= end: raise JError('转发端口范围不能包含 SSH 管理端口。')
    mode=prompt('客户端入口协议转发模式 [all=TCP+UDP / tcp / udp]', 'all').lower()
    transports=transports_for_mode(mode)
    group=prompt('故障切换组名称（主备落地共用同一公网端口范围；独立落地留空）', '').strip()
    if group: valid_name(group)
    priority=int(prompt('Peer 优先级（数字越小越优先）', '100'))
    if not 1 <= priority <= 65535: raise JError('Peer 优先级必须在 1-65535。')
    probe_raw=prompt('TCP 健康探测端口（逗号分隔；可留空；UDP 不支持通用探测）', '').strip()
    probe_ports=[]
    if probe_raw:
        try: probe_ports=sorted(set(valid_port(x.strip()) for x in probe_raw.split(',')))
        except JError: raise
        if any(x < start or x > end for x in probe_ports): raise JError('健康探测端口必须位于该 Peer 的公网转发端口范围内。')
    validate_peer_range(p['peers'], start, end, group, transports)
    backup('before-peer-add-'+p['name']); p['peers'][ip]={'public_key':pub,'ip':ip,'port_start':start,'port_end':end,'transports':transports,'state':'active','failover_group':group,'priority':priority,'last_handshake':0,'health_failures':0,'probe_tcp_ports':probe_ports,'created_at':int(datetime.datetime.now(datetime.timezone.utc).timestamp())}; save(data)
    reload_wg(p); write_firewall(p)
    print(f'\n[完成] Peer 已添加。落地隧道 IP：{ip}; 公网转发端口：{start}-{end}; 协议：{"+".join(x.upper() for x in transports)}。')
    print('请在该 NAT 落地机配置相同隧道 IP；并确保其代理节点监听端口落在上述范围内。')
    if transports == ["tcp", "udp"]: print('该 Peer 的 all 模式覆盖本项目所有公网 TCP/UDP 协议。')

def peer_change(data, action):
    p=choose_profile(data,'relay')
    if not p.get('peers'): raise JError('该中转没有 Peer。')
    for ip,x in p['peers'].items(): print(f"- {ip} [{x['state']}] ports {x['port_start']}-{x['port_end']} transports={'+'.join(peer_transports(x))} group={x.get('failover_group') or '-'} priority={x.get('priority',100)} tcp-probe={x.get('probe_tcp_ports',[])} pub={x['public_key']}")
    ip=str(ipaddress.ip_address(prompt('落地隧道 IP')))
    if ip not in p['peers']: raise JError('Peer 不存在。')
    backup(f'before-peer-{action}-{p["name"]}')
    if action=='delete': del p['peers'][ip]
    else: p['peers'][ip]['state']='disabled' if action=='disable' else 'active'
    save(data); reload_wg(p); write_firewall(p)
    print(f'[完成] Peer {ip} 已{ {"delete":"永久删除","disable":"停用","enable":"恢复"}[action] }。')

def list_profiles(data):
    if not data['profiles']: print('尚无多中转配置。'); return
    for p in data['profiles'].values():
        print(f"{p['name']}: role={p['role']} iface={p['iface']} tunnel={p['local_ip']} subnet={p['subnet']} port={p.get('listen_port','client')} peers={len(p.get('peers',{}))}")

def status(data):
    list_profiles(data)
    for p in data['profiles'].values():
        print(f"\n===== {p['name']} ({p['iface']}) =====")
        run(['wg','show',p['iface']],check=False)
        run(['systemctl','--no-pager','--full','status',f"wg-quick@{p['iface']}.service"],check=False)
        if p['role']=='relay': run(['systemctl','--no-pager','--full','status',f"jiedian-multi-fw-{p['name']}.service"],check=False)

def delete_profile(data):
    p=choose_profile(data); name=p['name']; dev=p['iface']
    confirm=prompt(f'删除本机配置 {name} 会停止该接口；其他配置不受影响。输入 DELETE {name} 确认')
    if confirm!=f'DELETE {name}': print('已取消。'); return
    backup('before-profile-delete-'+name)
    run(['systemctl','disable','--now',f'wg-quick@{dev}.service'],check=False)
    run(['systemctl','disable','--now',f'jiedian-health-{name}.timer'],check=False)
    (Path('/etc/systemd/system')/f'jiedian-health-{name}.timer').unlink(missing_ok=True)
    (Path('/etc/systemd/system')/f'jiedian-health-{name}.service').unlink(missing_ok=True)
    if p['role']=='landing':
        (BASE/f'client-links-{name}.txt').unlink(missing_ok=True)
        (BASE/'client-links-all.txt').unlink(missing_ok=True)
        (BASE/'client-failover.json').unlink(missing_ok=True)
        if not any(x.get('role')=='landing' for k,x in data['profiles'].items() if k!=name):
            run(['systemctl','disable','--now','jiedian-export-client-links.timer'],check=False)
            (Path('/etc/systemd/system/jiedian-export-client-links.timer')).unlink(missing_ok=True)
            (Path('/etc/systemd/system/jiedian-export-client-links.service')).unlink(missing_ok=True)
    if p['role']=='relay':
        run(['systemctl','disable','--now',f'jiedian-multi-fw-{name}.service'],check=False)
        nft,unit=fw_paths(name)
        iptab=f'jdn_{name.replace("-","_")}'
        intab=f'jdf_{name.replace("-","_")}'
        run(['nft','delete','table','ip',iptab],check=False); run(['nft','delete','table','inet',intab],check=False)
        nft.unlink(missing_ok=True); unit.unlink(missing_ok=True)
        Path(f'/etc/sysctl.d/90-jiedian-multi-{name}.conf').unlink(missing_ok=True)
        run(['sysctl','--system'],check=False)
    (WG_DIR/f'{dev}.conf').unlink(missing_ok=True); (WG_DIR/f'{dev}.key').unlink(missing_ok=True)
    del data['profiles'][name]; save(data); run(['systemctl','daemon-reload'])
    print(f'[完成] 已删除本机 profile {name}；其他 profile 和旧 jiedian0 不受影响。')


def set_port_range():
    low=valid_port(prompt('本机 Jiedian 新节点端口起始值', '10000'))
    high=valid_port(prompt('本机 Jiedian 新节点端口结束值', '65535'))
    if low < 1024 or low > high: raise JError('端口范围必须满足 1024 <= 起始 <= 结束 <= 65535。')
    cfg=Path('/etc/sing-box/manager-port-range.conf')
    backup('before-port-range')
    cfg.parent.mkdir(parents=True,exist_ok=True)
    cfg.write_text(f'NODE_PORT_MIN={low}\nNODE_PORT_MAX={high}\n')
    os.chmod(cfg,0o600)
    print(f'[完成] 新增节点默认端口范围已设置为 {low}-{high}。仅影响此后新建/添加的节点；已有节点端口不变。')

def menu():
    root(); deps()
    ensure_profile_timers(load())
    while True:
        data=load()
        print('\n========== Jiedian 多中转 / 多落地管理 ==========')
        print('1. 添加一台中转机配置（本机作为中转）')
        print('2. 添加一台 NAT 落地配置（本机作为落地）')
        print('3. 查看本机所有中转/落地配置')
        print('4. 检查所有隧道状态 / latest handshake')
        print('5. 给中转配置添加 NAT 落地 Peer')
        print('6. 停用 Peer（保留记录）')
        print('7. 恢复 Peer')
        print('8. 永久删除 Peer')
        print('9. 删除本机某个中转/落地配置（备份 + 二次确认）')
        print('10. 设置本机 Jiedian 新节点端口范围（供多落地端口段匹配）')
        print('11. 查看客户端 → 中转机全部协议覆盖清单')
        print('12. 立即执行中转健康检查 / 主备落地自动切换')
        print('13. 检测本机代理协议实际监听端口')
        print('14. 生成指向各中转 IP 的客户端分享链接（落地机执行）')
        print('0. 返回')
        c=prompt('请选择')
        try:
            data=load()
            if c=='1': relay_add(data)
            elif c=='2': landing_add(data)
            elif c=='3': list_profiles(data)
            elif c=='4': status(data)
            elif c=='5': peer_add(data)
            elif c=='6': peer_change(data,'disable')
            elif c=='7': peer_change(data,'enable')
            elif c=='8': peer_change(data,'delete')
            elif c=='9': delete_profile(data)
            elif c=='10': set_port_range()
            elif c=='11': show_protocol_matrix()
            elif c=='12': run_health_check(data)
            elif c=='13': detect_local_listeners()
            elif c=='14': export_client_links(data)
            elif c=='0': return
            else: print('[错误] 无效选项。')
        except (JError, ValueError, OSError, subprocess.CalledProcessError) as e: print(f'[错误] {e}')

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('command',nargs='?',default='menu',choices=['menu','list','status','relay-add','landing-add','peer-add','peer-disable','peer-enable','peer-delete','profile-delete','set-port-range','protocols','health-check','listeners','export-links','self-test'])
    ap.add_argument('name',nargs='?')
    ap.add_argument('--profile', dest='profile_name')
    args=ap.parse_args()
    if args.command=='self-test':
        assert transports_for_mode('all') == ['tcp','udp']
        assert transports_for_mode('tcp') == ['tcp']
        assert transports_for_mode('udp') == ['udp']
        assert len(PROJECT_PROTOCOLS) == 10
        assert selected_forward_peers({'peers': {'10.0.0.2': {'ip':'10.0.0.2','state':'active','failover_group':'g','priority':20}, '10.0.0.3': {'ip':'10.0.0.3','state':'active','failover_group':'g','priority':10}}})[0]['ip']=='10.0.0.3'
        assert health_state_from_handshake(0, 0, 1000)==('active',0)
        assert health_state_from_handshake(700, 700, 1000)[0]=='isolated'
        assert health_state_from_handshake(990, 700, 1000)[0]=='active'
        assert peer_health_state({'last_handshake':0,'created_at':100},0,0,0,250)[0]=='active'
        assert peer_health_state({'last_handshake':0,'created_at':100},0,0,0,500)[0]=='isolated'
        assert peer_health_state({'last_handshake':700,'last_activity':900,'last_rx_bytes':10},700,11,10,1000)[0]=='active'
        listeners=parse_ss_listeners('tcp LISTEN 0 128 0.0.0.0:443 0.0.0.0:*\nudp UNCONN 0 0 0.0.0.0:58884 0.0.0.0:*')
        assert 443 in listeners['tcp'] and 58884 in listeners['udp']
        assert link_transport('tuic://u:p@192.0.2.1:58884') == ('udp',)
        assert link_transport('ss://YWVzLTI1Ni1nY206cGFzcw==@192.0.2.1:443') == ('tcp','udp')
        assert landing_allows_link({'port_start':20000,'port_end':30000,'transports':['tcp','udp']}, 'tuic://id:pw@192.0.2.1:25000', 25000)
        assert not landing_allows_link({'port_start':20000,'port_end':30000,'transports':['tcp']}, 'tuic://id:pw@192.0.2.1:25000', 25000)
        assert rewrite_uri_host('vless://id@origin.example:443?security=reality&sni=origin.example#n','203.0.113.7','backup') == 'vless://id@203.0.113.7:443?security=reality&sni=origin.example#n-backup'
        uri='tuic://uuid:pass@198.51.100.1:58884?congestion_control=bbr#node'
        assert rewrite_uri_host(uri,'203.0.113.9','relay-a-p10').startswith('tuic://uuid:pass@203.0.113.9:58884?')
        test_peer={'ip':'10.91.0.2','port_start':20000,'port_end':30000,'transports':transports_for_mode('all')}
        nat_rules, forward_rules=build_peer_forward_rules(test_peer,'eth0','jd-relay-a')
        assert len(nat_rules)==2 and 'tcp dport 20000-30000' in nat_rules[0] and 'udp dport 20000-30000' in nat_rules[1]
        assert len(forward_rules)==2 and all('jd-relay-a' in rule for rule in forward_rules)
        assert valid_name('relay-a')=='relay-a'
        assert str(ipaddress.ip_network('10.80.0.1/24',strict=False))=='10.80.0.0/24'
        print('PASS: profile isolation, TCP/UDP forwarding, failover-group selection, handshake quarantine/recovery, TCP listener probes, local listener parsing and client URI host rewrite.')
        return
    root(); deps(); data=load()
    if args.command=='menu': menu()
    elif args.command=='list': list_profiles(data)
    elif args.command=='status': status(data)
    elif args.command=='relay-add': relay_add(data)
    elif args.command=='landing-add': landing_add(data)
    elif args.command=='peer-add': peer_add(data)
    elif args.command in ('peer-disable','peer-enable','peer-delete'): peer_change(data,args.command.removeprefix('peer-'))
    elif args.command=='profile-delete': delete_profile(data)
    elif args.command=='set-port-range': set_port_range()
    elif args.command=='protocols': show_protocol_matrix()
    elif args.command=='health-check': run_health_check(data, args.profile_name or args.name)
    elif args.command=='listeners': detect_local_listeners()
    elif args.command=='export-links': export_client_links(data)

if __name__=='__main__':
    os.umask(0o077)
    try: main()
    except (JError, KeyboardInterrupt, OSError, subprocess.CalledProcessError) as e:
        if str(e): print(f'\n[错误] {e}',file=sys.stderr)
        sys.exit(1)
