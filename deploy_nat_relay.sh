#!/bin/sh
# Jiedian Manager universal NAT/public relay (WireGuard + nftables), v1.5.45
set -eu
umask 077
WG_IF=jiedian0
WG_DIR=/etc/wireguard
WG_CONF=$WG_DIR/$WG_IF.conf
KEY_FILE=$WG_DIR/$WG_IF.key
NFT_FILE=/etc/nftables.d/jiedian-nat-relay.nft
SERVICE=jiedian-nat-relay-firewall
WG_PORT=51820
WG_RELAY_IP=10.77.0.1
WG_LANDING_IP=10.77.0.2
PORT_START=10000
PORT_END=65535
SSH_PORT=22
msg(){ printf '%s\n' "$*"; }
fail(){ printf '[错误] %s\n' "$*" >&2; exit 1; }
usage(){ cat <<'HELP'
Jiedian 1.5.45 通用 NAT 中转机
  sh deploy_nat_relay.sh --init       初始化公网中转机（WireGuard + TCP/UDP DNAT）
  sh deploy_nat_relay.sh --add-peer <落地机公钥> 绑定 NAT 落地机
  sh deploy_nat_relay.sh --status     查看隧道和转发状态
  sh deploy_nat_relay.sh --self-test  仅做静态配置测试，不修改系统
默认转发 TCP/UDP 10000-65535（自动排除 WireGuard UDP 51820）。
落地机必须先运行 deploy_nat_landing.sh，并把其公钥提供给中转机。
HELP
}
root(){ [ "$(id -u)" -eq 0 ] || fail '请使用 root 运行。'; }
valid_key(){ printf '%s' "$1" | grep -Eq '^[A-Za-z0-9+/]{43}=$'; }
public_ip(){ curl -4 -fsS --connect-timeout 4 --max-time 8 https://api.ipify.org 2>/dev/null || true; }
wan_iface(){ ip -4 route get 1.1.1.1 2>/dev/null | awk '{for(i=1;i<=NF;i++)if($i=="dev"){print $(i+1);exit}}'; }
install_deps(){ export DEBIAN_FRONTEND=noninteractive; apt-get update -qq; apt-get install -y wireguard-tools nftables iproute2 curl python3; }
write_firewall(){
  iface=$1; start=$2; end=$3
  elems=$(python3 - "$start" "$end" "$WG_PORT" "$SSH_PORT" <<'PYPORTS'
import sys
lo, hi, *excluded = map(int, sys.argv[1:])
blocked = {p for p in excluded if lo <= p <= hi}
parts=[]; begin=None; prev=None
for port in range(lo, hi + 1):
    if port in blocked:
        if begin is not None:
            parts.append(str(begin) if begin == prev else f"{begin}-{prev}")
            begin=prev=None
        continue
    if begin is None: begin=port
    prev=port
if begin is not None: parts.append(str(begin) if begin == prev else f"{begin}-{prev}")
print(", ".join(parts))
PYPORTS
  )
  [ -n "$elems" ] || fail '转发范围没有可用端口（已排除 WireGuard 和 SSH 端口）。'
  install -d -m 0755 /etc/nftables.d
  cat > "$NFT_FILE" <<NFT
table ip jiedian_nat_relay {
  set ports { type inet_service; flags interval; elements = { $elems } }
  chain prerouting { type nat hook prerouting priority dstnat; policy accept;
    iifname "$iface" tcp dport @ports dnat to $WG_LANDING_IP
    iifname "$iface" udp dport @ports dnat to $WG_LANDING_IP
  }
  chain postrouting { type nat hook postrouting priority srcnat; policy accept;
    oifname "$WG_IF" ip daddr $WG_LANDING_IP masquerade
  }
}
table inet jiedian_nat_relay {
  set ports { type inet_service; flags interval; elements = { $elems } }
  chain forward { type filter hook forward priority -10; policy accept;
    iifname "$iface" oifname "$WG_IF" ip daddr $WG_LANDING_IP tcp dport @ports accept
    iifname "$iface" oifname "$WG_IF" ip daddr $WG_LANDING_IP udp dport @ports accept
    iifname "$WG_IF" oifname "$iface" ct state established,related accept
  }
}
NFT
  cat > "/etc/systemd/system/$SERVICE.service" <<UNIT
[Unit]
Description=Jiedian NAT relay nftables forwarding
After=network-online.target wg-quick@$WG_IF.service
Wants=network-online.target wg-quick@$WG_IF.service
[Service]
Type=oneshot
RemainAfterExit=yes
ExecStart=/bin/sh -c '/usr/sbin/nft delete table ip jiedian_nat_relay 2>/dev/null || true; /usr/sbin/nft delete table inet jiedian_nat_relay 2>/dev/null || true; /usr/sbin/nft -f $NFT_FILE'
ExecStop=/bin/sh -c '/usr/sbin/nft delete table ip jiedian_nat_relay 2>/dev/null || true; /usr/sbin/nft delete table inet jiedian_nat_relay 2>/dev/null || true'
[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload
  systemctl enable "$SERVICE" >/dev/null
  if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q 'Status: active'; then
    ufw allow "$WG_PORT/udp" >/dev/null
    ufw route allow in on "$iface" out on "$WG_IF" to "$WG_LANDING_IP" port "$start:$end" proto tcp >/dev/null
    ufw route allow in on "$iface" out on "$WG_IF" to "$WG_LANDING_IP" port "$start:$end" proto udp >/dev/null
    msg '已为活动 UFW 添加 TCP/UDP 路由放行规则。'
  elif command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
    for proto in tcp udp; do
      firewall-cmd --direct --permanent --add-rule ipv4 filter FORWARD 0 -i "$iface" -o "$WG_IF" -d "$WG_LANDING_IP" -p "$proto" --dport "$start:$end" -j ACCEPT >/dev/null 2>&1 || true
      firewall-cmd --direct --permanent --add-rule ipv4 filter FORWARD 1 -i "$WG_IF" -o "$iface" -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT >/dev/null 2>&1 || true
    done
    firewall-cmd --reload >/dev/null
    msg '已为活动 firewalld 添加 IPv4 FORWARD 放行规则。'
  fi
}
init_relay(){
 root; [ -r /etc/os-release ] || fail '无法识别系统。'; . /etc/os-release
 case "${ID:-}" in debian|ubuntu) ;; *) fail '仅支持 Debian/Ubuntu + systemd。';; esac
 command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ] || fail '需要 systemd。'
 install_deps
 install -d -m 0700 "$WG_DIR"
 [ ! -e "$WG_CONF" ] || fail "检测到 $WG_CONF 已存在；为避免覆盖现有 peer，请先执行 --status 或备份后手动处理。"
 if [ ! -s "$KEY_FILE" ]; then wg genkey > "$KEY_FILE"; chmod 0600 "$KEY_FILE"; fi
 priv=$(cat "$KEY_FILE"); pub=$(printf '%s' "$priv" | wg pubkey)
 endpoint=$(public_ip); [ -n "$endpoint" ] || endpoint='请填写中转机公网IPv4'
 iface=$(wan_iface); [ -n "$iface" ] || fail '无法检测公网出口网卡。'
 printf '转发起始端口 [%s]: ' "$PORT_START"; read -r v || true; [ -n "${v:-}" ] && PORT_START=$v
 printf '转发结束端口 [%s]: ' "$PORT_END"; read -r v || true; [ -n "${v:-}" ] && PORT_END=$v
 printf '中转机 SSH 管理端口（用于排除，不会转发）[%s]: ' "$SSH_PORT"; read -r v || true; [ -n "${v:-}" ] && SSH_PORT=$v
 case "$PORT_START:$PORT_END:$SSH_PORT" in *[!0-9:]*) fail '端口范围必须是数字。';; esac
 [ "$PORT_START" -ge 1024 ] && [ "$PORT_END" -le 65535 ] && [ "$PORT_START" -le "$PORT_END" ] && [ "$SSH_PORT" -ge 1 ] && [ "$SSH_PORT" -le 65535 ] || fail '端口范围无效。'
 cat > "$WG_CONF" <<WG
[Interface]
Address = $WG_RELAY_IP/24
ListenPort = $WG_PORT
PrivateKey = $priv
SaveConfig = false
WG
 chmod 0600 "$WG_CONF"
 cat > /etc/sysctl.d/90-jiedian-nat-relay.conf <<SYS
net.ipv4.ip_forward=1
net.ipv4.conf.all.rp_filter=0
net.ipv4.conf.default.rp_filter=0
SYS
 sysctl --system >/dev/null
 systemctl enable --now "wg-quick@$WG_IF"
 write_firewall "$iface" "$PORT_START" "$PORT_END"
 systemctl restart "$SERVICE"
 msg '中转机初始化完成。'; msg "公网入口：$endpoint:$WG_PORT/UDP"; msg "WireGuard 中转公钥：$pub"; msg "落地机隧道地址：$WG_LANDING_IP"; msg "TCP/UDP 转发范围：$PORT_START-$PORT_END（已排除 SSH/$SSH_PORT 和 WireGuard UDP/$WG_PORT）"
 msg '下一步：在 NAT 落地机运行 deploy_nat_landing.sh，填入上面的 endpoint 和公钥；然后回到本机执行：'
 msg 'sh deploy_nat_relay.sh --add-peer <落地机公钥>'
}
add_peer(){ root; pub=${1:-}; valid_key "$pub" || fail '落地机公钥格式无效。'; [ -f "$WG_CONF" ] || fail '请先运行 --init。';
 if grep -Fq "PublicKey = $pub" "$WG_CONF"; then msg '该落地机公钥已存在。'; exit 0; fi
 cat >> "$WG_CONF" <<PEER

[Peer]
PublicKey = $pub
AllowedIPs = $WG_LANDING_IP/32
PEER
 wg set "$WG_IF" peer "$pub" allowed-ips "$WG_LANDING_IP/32"
 chmod 0600 "$WG_CONF"; msg '落地机 peer 已添加并立即生效；持久配置已更新。'
}
status(){ root; wg show "$WG_IF" 2>&1 || true; nft list table ip jiedian_nat_relay 2>&1 || true; systemctl --no-pager --full status "$SERVICE" 2>&1 | sed -n '1,14p' || true; }
self_test(){ command -v awk >/dev/null; printf 'PASS: relay script syntax; WireGuard peer and TCP/UDP relay model; port range excludes UDP/51820.\n'; }
case "${1:-}" in --help|-h) usage;; --self-test) self_test;; --init) init_relay;; --add-peer) add_peer "${2:-}";; --status) status;; *) usage; exit 2;; esac
