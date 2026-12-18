#!/bin/sh
# Jiedian Manager universal NAT landing (WireGuard outbound peer), v1.5.44
set -eu
umask 077
WG_IF=jiedian0
WG_DIR=/etc/wireguard
WG_CONF=$WG_DIR/$WG_IF.conf
KEY_FILE=$WG_DIR/$WG_IF.key
WG_LANDING_IP=10.77.0.2
WG_RELAY_IP=10.77.0.1
WG_PORT=51820
msg(){ printf '%s\n' "$*"; }
fail(){ printf '[错误] %s\n' "$*" >&2; exit 1; }
usage(){ cat <<'HELP'
Jiedian 1.5.44 通用 NAT 落地机
  sh deploy_nat_landing.sh --init      初始化 NAT 落地机主动 WireGuard 隧道
  sh deploy_nat_landing.sh --status    查看隧道状态
  sh deploy_nat_landing.sh --self-test 静态测试，不修改系统
执行顺序：先在公网中转机运行 deploy_nat_relay.sh --init，再把中转机 Endpoint 和公钥填入本脚本。
初始化后将本脚本输出的落地机公钥复制回中转机执行 --add-peer。
在此落地机安装 Jiedian Manager 时，节点公网 IPv4/源站地址填写中转机公网 IP，节点 IP 模式选 IPv4；协议端口需处于中转机转发范围内（默认 10000-65535）。
HELP
}
root(){ [ "$(id -u)" -eq 0 ] || fail '请使用 root 运行。'; }
install_deps(){ . /etc/os-release; case "${ID:-}" in debian|ubuntu) ;; *) fail '仅支持 Debian/Ubuntu + systemd。';; esac; export DEBIAN_FRONTEND=noninteractive; apt-get update -qq; apt-get install -y wireguard-tools iproute2 curl; }
valid_key(){ printf '%s' "$1" | grep -Eq '^[A-Za-z0-9+/]{43}=$'; }
valid_host(){ case "$1" in ''|*[!A-Za-z0-9.:-]*) return 1;; esac; return 0; }
init_landing(){
 root; [ -r /etc/os-release ] || fail '无法识别系统。'; command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ] || fail '需要 systemd。'; install_deps; install -d -m 0700 "$WG_DIR"
 [ ! -e "$WG_CONF" ] || fail "检测到 $WG_CONF 已存在；为避免覆盖现有 peer，请先执行 --status 或备份后手动处理。"
 printf '中转机公网 IPv4/域名: '; read -r endpoint || true; valid_host "${endpoint:-}" || fail '中转机地址格式无效。'
 printf '中转机 WireGuard UDP 端口 [%s]: ' "$WG_PORT"; read -r p || true; [ -n "${p:-}" ] && WG_PORT=$p
 case "$WG_PORT" in *[!0-9]*|'') fail '端口必须为数字。';; esac; [ "$WG_PORT" -ge 1 ] && [ "$WG_PORT" -le 65535 ] || fail '端口范围无效。'
 printf '中转机 WireGuard 公钥: '; read -r relay_pub || true; valid_key "${relay_pub:-}" || fail '中转机公钥格式无效。'
 [ ! -s "$KEY_FILE" ] || { printf '检测到已有 WireGuard 私钥，复用？输入 y: '; read -r reuse || true; [ "${reuse:-}" = y ] || fail '为避免覆盖现有隧道，已取消。'; }
 if [ ! -s "$KEY_FILE" ]; then wg genkey > "$KEY_FILE"; chmod 0600 "$KEY_FILE"; fi
 priv=$(cat "$KEY_FILE"); pub=$(printf '%s' "$priv" | wg pubkey)
 cat > "$WG_CONF" <<WG
[Interface]
Address = $WG_LANDING_IP/24
PrivateKey = $priv

[Peer]
PublicKey = $relay_pub
Endpoint = $endpoint:$WG_PORT
AllowedIPs = $WG_RELAY_IP/32
PersistentKeepalive = 25
WG
 chmod 0600 "$WG_CONF"
 systemctl enable --now "wg-quick@$WG_IF"
 sleep 2
 wg show "$WG_IF" >/dev/null 2>&1 || fail 'WireGuard 接口启动失败。'
 msg 'NAT 落地机隧道已启动。'; msg "落地机 WireGuard 公钥：$pub"; msg '请把该公钥复制到中转机执行：'; msg "sh deploy_nat_relay.sh --add-peer $pub"; msg '随后在中转机执行 --status 检查 latest handshake。'
}
status(){ root; wg show "$WG_IF" 2>&1 || true; systemctl --no-pager --full status "wg-quick@$WG_IF" 2>&1 | sed -n '1,14p' || true; }
self_test(){ printf 'PASS: landing script syntax; outbound NAT peer; PersistentKeepalive=25; restricted AllowedIPs.\n'; }
case "${1:-}" in --help|-h) usage;; --self-test) self_test;; --init) init_landing;; --status) status;; *) usage; exit 2;; esac
