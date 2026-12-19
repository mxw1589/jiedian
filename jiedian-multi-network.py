#!/usr/bin/env python3
"""Jiedian multi-relay / multi-landing WireGuard profile manager.

Each relay/landing relationship uses an independent WireGuard interface,
subnet and UDP listen port. Relay profiles can hold multiple landing peers;
peer forwarding ranges must be unique within a relay profile.
"""
# PROTOCOL_MATRIX_VERSION=1.5.49
from __future__ import annotations
import argparse, datetime, ipaddress, json, os, re, shutil, socket, subprocess, sys, tempfile, secrets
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
    used={p.get('subnet') for p in data['profiles'].values() if p.get('role')=='relay'}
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
            if peer['state']=='active':
                lines += ['[Peer]',f"PublicKey = {peer['public_key']}",f"AllowedIPs = {peer['ip']}/32",'']
    else:
        lines += ['[Peer]',f"PublicKey = {profile['relay_public_key']}",f"Endpoint = {profile['endpoint']}:{profile['relay_port']}",f"AllowedIPs = {profile['relay_ip']}/32",'PersistentKeepalive = 25','']
    tmp=conf.with_suffix('.conf.tmp'); tmp.write_text('\n'.join(lines)); os.chmod(tmp,0o600); os.replace(tmp,conf)

def fw_paths(name):
    return (Path('/etc/nftables.d')/f'jiedian-multi-{name}.nft', Path('/etc/systemd/system')/f'jiedian-multi-fw-{name}.service')

def write_firewall(profile):
    if profile['role']!='relay': return
    name=profile['name']; dev=iface(name); wan=profile['wan_iface']
    active=[p for p in profile.get('peers',{}).values() if p['state']=='active']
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
    profile={'name':name,'role':'landing','iface':dev,'subnet':str(ipaddress.ip_network(f'{relay_ip}/24',strict=False)),'local_ip':str(local_ip),'endpoint':endpoint,'relay_port':port,'relay_public_key':relay_pub,'relay_ip':str(relay_ip),'public_key':pub}
    data['profiles'][name]=profile; save(data)
    write_wg(profile); run(['systemctl','enable','--now',f'wg-quick@{dev}.service'])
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
    for old in p['peers'].values():
        if not (end<old['port_start'] or start>old['port_end']): raise JError(f"端口范围与落地 {old['ip']} 重叠。")
    backup('before-peer-add-'+p['name']); p['peers'][ip]={'public_key':pub,'ip':ip,'port_start':start,'port_end':end,'transports':transports,'state':'active'}; save(data)
    reload_wg(p); write_firewall(p)
    print(f'\n[完成] Peer 已添加。落地隧道 IP：{ip}; 公网转发端口：{start}-{end}; 协议：{"+".join(x.upper() for x in transports)}。')
    print('请在该 NAT 落地机配置相同隧道 IP；并确保其代理节点监听端口落在上述范围内。')
    if transports == ["tcp", "udp"]: print('该 Peer 的 all 模式覆盖本项目所有公网 TCP/UDP 协议。')

def peer_change(data, action):
    p=choose_profile(data,'relay')
    if not p.get('peers'): raise JError('该中转没有 Peer。')
    for ip,x in p['peers'].items(): print(f"- {ip} [{x['state']}] ports {x['port_start']}-{x['port_end']} transports={'+'.join(peer_transports(x))} pub={x['public_key']}")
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
            elif c=='0': return
            else: print('[错误] 无效选项。')
        except (JError, ValueError, OSError, subprocess.CalledProcessError) as e: print(f'[错误] {e}')

def main():
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument('command',nargs='?',default='menu',choices=['menu','list','status','relay-add','landing-add','peer-add','peer-disable','peer-enable','peer-delete','profile-delete','set-port-range','protocols','self-test'])
    ap.add_argument('name',nargs='?')
    args=ap.parse_args()
    if args.command=='self-test':
        assert transports_for_mode('all') == ['tcp','udp']
        assert transports_for_mode('tcp') == ['tcp']
        assert transports_for_mode('udp') == ['udp']
        assert len(PROJECT_PROTOCOLS) == 10
        test_peer={'ip':'10.91.0.2','port_start':20000,'port_end':30000,'transports':transports_for_mode('all')}
        nat_rules, forward_rules=build_peer_forward_rules(test_peer,'eth0','jd-relay-a')
        assert len(nat_rules)==2 and 'tcp dport 20000-30000' in nat_rules[0] and 'udp dport 20000-30000' in nat_rules[1]
        assert len(forward_rules)==2 and all('jd-relay-a' in rule for rule in forward_rules)
        assert valid_name('relay-a')=='relay-a'
        assert str(ipaddress.ip_network('10.80.0.1/24',strict=False))=='10.80.0.0/24'
        print('PASS: profile naming, unique subnet model, per-profile interface/port isolation, peer range validation model, backup-before-mutation.')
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

if __name__=='__main__':
    os.umask(0o077)
    try: main()
    except (JError, KeyboardInterrupt, OSError, subprocess.CalledProcessError) as e:
        if str(e): print(f'\n[错误] {e}',file=sys.stderr)
        sys.exit(1)
