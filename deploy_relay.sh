#!/bin/sh
# Jiedian two-hop add-on: deploy a Cloudflare-fronted VLESS WS TLS relay.
# The relay forwards every proxied request to a direct VLESS Reality landing outbound.
# Standalone add-on. Uses a separate config and systemd unit; does not replace /etc/sing-box/config.json.
set -eu

APP_DIR=/etc/jiedian-chain
CONFIG_FILE=$APP_DIR/relay.json
SERVICE_NAME=jiedian-chain-relay
SERVICE_FILE=/etc/systemd/system/$SERVICE_NAME.service
SERVICE_USER=jiedian-chain
SB_BIN=

msg() { printf '%s\n' "$*"; }
fail() { printf '[错误] %s\n' "$*" >&2; exit 1; }
warn() { printf '[提示] %s\n' "$*" >&2; }

usage() {
  cat <<'EOF'
Jiedian 中转机部署脚本

用法：
  sh deploy_relay.sh             交互式部署中转机（Debian/Ubuntu + systemd）
  sh deploy_relay.sh --help      显示帮助
  sh deploy_relay.sh --self-test 只测试配置与节点 URI 生成，不安装、不改系统

默认读取 /root/jiedian-chain-landing-info.txt；可先从落地机 scp 复制该文件。

此脚本使用独立 sing-box 配置与服务，不覆盖 Jiedian Manager 原有配置。
EOF
}

ask() {
  prompt=$1; default=${2:-}
  if [ -n "$default" ]; then printf '%s [%s]: ' "$prompt" "$default"; else printf '%s: ' "$prompt"; fi
  IFS= read -r REPLY || REPLY=""
  [ -n "$REPLY" ] || REPLY=$default
}

valid_ip() {
  python3 - "$1" <<'PYIP' >/dev/null 2>&1
import ipaddress, sys
ipaddress.ip_address(sys.argv[1])
PYIP
}

valid_domain() {
  value=$1
  [ ${#value} -le 253 ] || return 1
  case "$value" in ''|.*|*.|*..*|*[!A-Za-z0-9.-]*) return 1 ;; esac
  printf '%s\n' "$value" | awk -F. 'NF >= 2 { for (i=1;i<=NF;i++) if ($i !~ /^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?$/) exit 1; exit 0 } { exit 1 }'
}

valid_port() {
  case "$1" in ''|*[!0-9]*) return 1 ;; esac
  [ "$1" -ge 1 ] && [ "$1" -le 65535 ]
}

valid_uuid() {
  printf '%s\n' "$1" | grep -Eq '^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[1-8][0-9A-Fa-f]{3}-[89AaBb][0-9A-Fa-f]{3}-[0-9A-Fa-f]{12}$'
}

version_ge_113() {
  awk -v v="$1" 'BEGIN { n=split(v,a,"."); if(n<2) exit 1; if((a[1]+0)>1 || ((a[1]+0)==1 && (a[2]+0)>=13)) exit 0; exit 1 }'
}

get_version() {
  "$1" version 2>/dev/null | sed -n '1{s/.*version[[:space:]]*v\{0,1\}\([0-9][0-9.]*\).*/\1/p;}'
}

install_deps() {
  [ -r /etc/os-release ] || fail '无法识别操作系统。仅支持 Debian / Ubuntu。'
  . /etc/os-release
  case "${ID:-} ${ID_LIKE:-}" in *debian*|*ubuntu*) ;; *) fail '当前脚本仅支持 Debian / Ubuntu + systemd。' ;; esac
  command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ] || fail '未检测到正在运行的 systemd。'
  missing=0
  for cmd in curl jq openssl tar python3 ss sha256sum; do command -v "$cmd" >/dev/null 2>&1 || missing=1; done
  if [ "$missing" -eq 1 ]; then
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -qq
    apt-get install -y curl ca-certificates jq openssl tar python3 iproute2 coreutils
  fi
}

install_sing_box() {
  for candidate in /usr/local/libexec/sb-manager/sing-box /usr/local/bin/sing-box /usr/bin/sing-box; do
    if [ -x "$candidate" ]; then
      version=$(get_version "$candidate" || true)
      if [ -n "$version" ] && version_ge_113 "$version"; then SB_BIN=$candidate; break; fi
    fi
  done
  if [ -n "$SB_BIN" ]; then
    msg "复用现有 sing-box：$SB_BIN ($(get_version "$SB_BIN"))"
    return 0
  fi

  msg '正在从 sing-box 官方 GitHub Release 下载并校验 sing-box…'
  tmpdir=$(mktemp -d)
  trap 'rm -rf "${tmpdir:-}"' EXIT HUP INT TERM
  release=$(curl -fsSL --retry 2 --proto '=https' --connect-timeout 10 --max-time 45 https://api.github.com/repos/SagerNet/sing-box/releases/latest) || fail '无法读取 sing-box 官方 Release。'
  tag=$(printf '%s' "$release" | jq -er 'select(.draft == false and .prerelease == false) | .tag_name | select(test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))') || fail '官方 Release 标签格式异常。'
  version=${tag#v}
  case "$(uname -m)" in
    x86_64) arch=amd64 ;;
    aarch64) arch=arm64 ;;
    armv7l|armv7) arch=armv7 ;;
    riscv64) arch=riscv64 ;;
    *) fail "暂不支持 CPU 架构：$(uname -m)" ;;
  esac
  asset="sing-box-$version-linux-$arch.tar.gz"
  url="https://github.com/SagerNet/sing-box/releases/download/$tag/$asset"
  digest=$(printf '%s' "$release" | jq -er --arg n "$asset" --arg u "$url" '[.assets[] | select(.name==$n and .browser_download_url==$u)][0].digest | select(test("^sha256:[0-9a-f]{64}$")) | sub("^sha256:";"")') || fail '官方 Release 缺少匹配的 SHA-256。'
  curl -fsSL --retry 2 --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 180 "$url" -o "$tmpdir/$asset" || fail '下载 sing-box 失败。'
  actual=$(sha256sum "$tmpdir/$asset" | awk '{print $1}')
  [ "$actual" = "$digest" ] || fail 'sing-box SHA-256 校验失败。'
  tar -xzf "$tmpdir/$asset" -C "$tmpdir" "sing-box-$version-linux-$arch/sing-box" || fail '解压 sing-box 失败。'
  install -d -m 0755 /usr/local/libexec/jiedian-chain
  install -m 0755 "$tmpdir/sing-box-$version-linux-$arch/sing-box" /usr/local/libexec/jiedian-chain/sing-box
  SB_BIN=/usr/local/libexec/jiedian-chain/sing-box
  version=$(get_version "$SB_BIN" || true)
  [ -n "$version" ] && version_ge_113 "$version" || fail '安装后的 sing-box 版本低于 1.13.0。'
  msg "已安装 sing-box $version"
}

ensure_service_user() {
  getent group "$SERVICE_USER" >/dev/null 2>&1 || groupadd --system "$SERVICE_USER"
  id "$SERVICE_USER" >/dev/null 2>&1 || useradd --system --no-create-home --shell /usr/sbin/nologin --gid "$SERVICE_USER" "$SERVICE_USER"
  install -d -o root -g "$SERVICE_USER" -m 0750 "$APP_DIR"
}

load_landing_info() {
  file=$1
  [ -f "$file" ] || return 1
  while IFS='=' read -r key value; do
    case "$key" in
      LANDING_SERVER) INFO_LANDING_SERVER=$value ;;
      LANDING_PORT) INFO_LANDING_PORT=$value ;;
      LANDING_UUID) INFO_LANDING_UUID=$value ;;
      LANDING_PUBLIC_KEY) INFO_LANDING_PUBLIC_KEY=$value ;;
      LANDING_SHORT_ID) INFO_LANDING_SHORT_ID=$value ;;
      LANDING_SNI) INFO_LANDING_SNI=$value ;;
    esac
  done < "$file"
}

write_config() {
  output=$1
  jq -n \
    --arg listen "$LISTEN_ADDR" \
    --arg port "$RELAY_PORT" \
    --arg uuid "$RELAY_UUID" \
    --arg domain "$RELAY_DOMAIN" \
    --arg cert "$RELAY_CERT_FILE" \
    --arg key "$RELAY_KEY_FILE" \
    --arg path "$WS_PATH" \
    --arg landing_server "$LANDING_SERVER" \
    --arg landing_port "$LANDING_PORT" \
    --arg landing_uuid "$LANDING_UUID" \
    --arg landing_sni "$LANDING_SNI" \
    --arg landing_public "$LANDING_PUBLIC_KEY" \
    --arg landing_sid "$LANDING_SHORT_ID" \
    '{log:{level:"info",timestamp:true},dns:{servers:[{type:"local",tag:"system-dns"}],final:"system-dns"},inbounds:[{type:"vless",tag:"client-ws-in",listen:$listen,listen_port:($port|tonumber),users:[{uuid:$uuid}],tls:{enabled:true,server_name:$domain,alpn:["http/1.1"],certificate_path:$cert,key_path:$key},transport:{type:"ws",path:$path}}],outbounds:[{type:"vless",tag:"to-landing",server:$landing_server,server_port:($landing_port|tonumber),uuid:$landing_uuid,flow:"xtls-rprx-vision",tls:{enabled:true,server_name:$landing_sni,utls:{enabled:true,fingerprint:"chrome"},reality:{enabled:true,public_key:$landing_public,short_id:$landing_sid}}}],route:{final:"to-landing"}}' > "$output"
}

open_firewall() {
  port=$1
  if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q 'Status: active'; then
    ufw allow "$port/tcp" >/dev/null
    msg "UFW：已放行 TCP/$port。"
  elif command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
    firewall-cmd --permanent --add-port="$port/tcp" >/dev/null
    firewall-cmd --reload >/dev/null
    msg "firewalld：已放行 TCP/$port。"
  else
    warn "未检测到活动的 UFW / firewalld。请在 VPS 服务商安全组放行 TCP/$port，并建议仅允许 Cloudflare IP 段访问源站。"
  fi
}

write_service() {
  cat > "$SERVICE_FILE" <<EOF_UNIT
[Unit]
Description=Jiedian two-hop VLESS WS TLS relay
Wants=network-online.target
After=network-online.target

[Service]
Type=simple
User=$SERVICE_USER
Group=$SERVICE_USER
ExecStart=$SB_BIN run -c $CONFIG_FILE
Restart=on-failure
RestartSec=3
LimitNOFILE=1048576
NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true
ProtectSystem=strict
ProtectKernelTunables=true
ProtectKernelModules=true
ProtectControlGroups=true
LockPersonality=true
RestrictSUIDSGID=true
AmbientCapabilities=CAP_NET_BIND_SERVICE
CapabilityBoundingSet=CAP_NET_BIND_SERVICE

[Install]
WantedBy=multi-user.target
EOF_UNIT
  chmod 0644 "$SERVICE_FILE"
  systemctl daemon-reload
  systemctl enable "$SERVICE_NAME" >/dev/null
}

apply_config() {
  tmp="$CONFIG_FILE.tmp.$$"
  backup=""
  write_config "$tmp"
  chmod 0640 "$tmp"
  chown root:"$SERVICE_USER" "$tmp"
  "$SB_BIN" check -c "$tmp" >/dev/null || { rm -f "$tmp"; fail 'sing-box 配置校验失败；未替换现有配置。'; }
  if [ -f "$CONFIG_FILE" ]; then
    backup="$CONFIG_FILE.bak.$(date +%Y%m%d%H%M%S)"
    cp -a "$CONFIG_FILE" "$backup"
  fi
  mv -f "$tmp" "$CONFIG_FILE"
  write_service
  if ! systemctl restart "$SERVICE_NAME" || ! systemctl is-active --quiet "$SERVICE_NAME"; then
    if [ -n "$backup" ]; then cp -a "$backup" "$CONFIG_FILE"; else rm -f "$CONFIG_FILE"; fi
    systemctl restart "$SERVICE_NAME" >/dev/null 2>&1 || true
    fail '中转机服务启动失败，已尝试回滚配置。查看：journalctl -u jiedian-chain-relay -n 100 --no-pager'
  fi
  sleep 1
  if ! ss -H -lnt "sport = :$RELAY_PORT" 2>/dev/null | grep -q .; then
    if [ -n "$backup" ]; then cp -a "$backup" "$CONFIG_FILE"; else rm -f "$CONFIG_FILE"; systemctl disable "$SERVICE_NAME" >/dev/null 2>&1 || true; fi
    systemctl restart "$SERVICE_NAME" >/dev/null 2>&1 || true
    fail "服务虽然启动，但未检测到 TCP/$RELAY_PORT 监听；已尝试回滚。请查看 journalctl -u $SERVICE_NAME。"
  fi
  [ -z "$backup" ] || msg "旧配置备份：$backup"
}

make_vless_uri() {
  endpoint=$1; domain=$2; port=$3; uuid=$4; path=$5
  case "$endpoint" in *:*) endpoint="[$endpoint]" ;; esac
  encoded_path=$(printf '%s' "$path" | sed 's|/|%2F|g')
  printf 'vless://%s@%s:%s?encryption=none&security=tls&sni=%s&fp=chrome&type=ws&host=%s&path=%s#Jiedian-Relay-WS\n' \
    "$uuid" "$endpoint" "$port" "$domain" "$domain" "$encoded_path"
}

self_test() {
  command -v jq >/dev/null 2>&1 || fail '--self-test 需要 jq。'
  tmp=$(mktemp)
  LISTEN_ADDR='::'; RELAY_PORT=443; RELAY_UUID='11111111-2222-4333-8444-555555555555'
  RELAY_DOMAIN='relay.example.com'; RELAY_CERT_FILE='/etc/jiedian-chain/relay.crt'; RELAY_KEY_FILE='/etc/jiedian-chain/relay.key'; WS_PATH='/ws-0123456789abcdef'
  LANDING_SERVER='203.0.113.10'; LANDING_PORT=2443; LANDING_UUID='22222222-3333-4444-8555-666666666666'
  LANDING_SNI='www.bing.com'; LANDING_PUBLIC_KEY='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'; LANDING_SHORT_ID='0123456789abcdef'
  write_config "$tmp"
  jq -e '.inbounds[0].transport.type=="ws" and .inbounds[0].tls.alpn==["http/1.1"] and .outbounds[0].type=="vless" and .outbounds[0].server=="203.0.113.10" and .outbounds[0].tls.reality.enabled==true and .route.final=="to-landing"' "$tmp" >/dev/null
  uri=$(make_vless_uri '104.16.0.1' "$RELAY_DOMAIN" "$RELAY_PORT" "$RELAY_UUID" "$WS_PATH")
  printf '%s\n' "$uri" | grep -q 'vless://11111111-2222-4333-8444-555555555555@104.16.0.1:443?'
  printf '%s\n' "$uri" | grep -q 'sni=relay.example.com.*type=ws.*host=relay.example.com.*path=%2Fws-0123456789abcdef'
  uri6=$(make_vless_uri '2001:db8::1' "$RELAY_DOMAIN" "$RELAY_PORT" "$RELAY_UUID" "$WS_PATH")
  printf '%s\n' "$uri6" | grep -q '@\[2001:db8::1\]:443?'
  rm -f "$tmp"
  msg 'PASS: relay WS/TLS inbound -> direct-IP VLESS Reality outbound -> landing; Cloudflare-edge VLESS URI'
}

main() {
  [ "$(id -u)" -eq 0 ] || fail '请使用 root 运行。'
  install_deps
  install_sing_box
  ensure_service_user

  INFO_LANDING_SERVER= INFO_LANDING_PORT= INFO_LANDING_UUID= INFO_LANDING_PUBLIC_KEY= INFO_LANDING_SHORT_ID= INFO_LANDING_SNI=
  info_file=/root/jiedian-chain-landing-info.txt
  ask '落地机交接文件路径' "$info_file"
  info_file=$REPLY
  load_landing_info "$info_file" || warn '未找到落地机交接文件，接下来需要手动输入落地机参数。'

  ask '落地机公网 IP（中转机直连，不要填 Cloudflare 优选 IP）' "${INFO_LANDING_SERVER:-}"
  LANDING_SERVER=$REPLY
  valid_ip "$LANDING_SERVER" || fail '落地机地址必须是 IPv4 / IPv6 数值 IP，确保中转机能直接连接。'
  ask '落地机 VLESS Reality TCP 端口' "${INFO_LANDING_PORT:-443}"
  LANDING_PORT=$REPLY
  valid_port "$LANDING_PORT" || fail '落地机端口必须是 1–65535 的数字。'
  ask '落地机 VLESS UUID' "${INFO_LANDING_UUID:-}"
  LANDING_UUID=$REPLY
  valid_uuid "$LANDING_UUID" || fail '落地机 UUID 格式不正确。'
  ask '落地机 Reality 公钥' "${INFO_LANDING_PUBLIC_KEY:-}"
  LANDING_PUBLIC_KEY=$REPLY
  case "$LANDING_PUBLIC_KEY" in ''|*[!A-Za-z0-9_-]*) fail 'Reality 公钥格式不正确。' ;; esac
  ask '落地机 Reality Short ID' "${INFO_LANDING_SHORT_ID:-}"
  LANDING_SHORT_ID=$REPLY
  case "$LANDING_SHORT_ID" in ''|*[!A-Fa-f0-9]*) fail 'Reality Short ID 必须是十六进制。' ;; esac
  [ ${#LANDING_SHORT_ID} -le 16 ] || fail 'Reality Short ID 最多 16 位十六进制字符。'
  ask '落地机 Reality SNI' "${INFO_LANDING_SNI:-www.bing.com}"
  LANDING_SNI=$REPLY
  valid_domain "$LANDING_SNI" || fail '落地机 Reality SNI 格式不正确。'

  ask '中转机 Cloudflare 橙云代理域名（客户端 TLS SNI / WS Host）' ''
  RELAY_DOMAIN=$REPLY
  valid_domain "$RELAY_DOMAIN" || fail '请填写有效的中转机域名。'
  ask '中转机 WS TLS 端口（Cloudflare 支持的 HTTPS 代理端口）' '443'
  RELAY_PORT=$REPLY
  valid_port "$RELAY_PORT" || fail '端口必须是 1–65535 的数字。'
  case "$RELAY_PORT" in 443|2053|2083|2087|2096|8443) ;; *) fail 'Cloudflare 默认 HTTPS 代理端口仅支持 443、2053、2083、2087、2096、8443；请选择其中一个。' ;; esac
  if ss -H -lnt "sport = :$RELAY_PORT" 2>/dev/null | grep -q .; then fail "TCP/$RELAY_PORT 已被占用，请换一个 Cloudflare 支持的 HTTPS 端口。"; fi

  ask 'Cloudflare 优选 IP（可留空，留空则客户端连接域名）' ''
  PREFERRED_IP=$REPLY
  if [ -n "$PREFERRED_IP" ]; then valid_ip "$PREFERRED_IP" || fail '优选 IP 必须填写 IPv4 / IPv6 数值地址。'; fi

  default_cert=
  default_key=
  if [ -s /etc/sing-box/cert/fullchain.pem ] && [ -s /etc/sing-box/cert/privkey.pem ]; then
    default_cert=/etc/sing-box/cert/fullchain.pem; default_key=/etc/sing-box/cert/privkey.pem
  fi
  ask '中转机 TLS 证书文件路径（可使用 Cloudflare Origin Certificate）' "$default_cert"
  CERT_SOURCE=$REPLY
  ask '中转机 TLS 私钥文件路径' "$default_key"
  KEY_SOURCE=$REPLY
  [ -s "$CERT_SOURCE" ] && [ -s "$KEY_SOURCE" ] || fail '证书或私钥文件不存在 / 为空。'
  openssl x509 -in "$CERT_SOURCE" -noout -checkhost "$RELAY_DOMAIN" >/dev/null 2>&1 || fail '证书 SAN/CN 不包含中转机域名。'
  openssl x509 -in "$CERT_SOURCE" -noout -checkend 0 >/dev/null 2>&1 || fail '中转机 TLS 证书已过期。'
  cert_pub=$(openssl x509 -in "$CERT_SOURCE" -pubkey -noout | openssl pkey -pubin -outform DER 2>/dev/null | sha256sum | awk '{print $1}') || fail '读取证书公钥失败。'
  key_pub=$(openssl pkey -in "$KEY_SOURCE" -pubout -outform DER 2>/dev/null | sha256sum | awk '{print $1}') || fail '读取 TLS 私钥失败。'
  [ -n "$cert_pub" ] && [ "$cert_pub" = "$key_pub" ] || fail 'TLS 证书与私钥不匹配。'

  if ss -H -lnt "sport = :$RELAY_PORT" 2>/dev/null | grep -q .; then fail "TCP/$RELAY_PORT 已被占用。"; fi
  python3 - "$LANDING_SERVER" "$LANDING_PORT" <<'PYTCP' || fail '中转机无法直接连接落地机 TCP 端口。请检查落地机服务、安全组、防火墙和公网 IP。'
import socket, sys
host, port = sys.argv[1], int(sys.argv[2])
with socket.create_connection((host, port), timeout=5):
    pass
PYTCP

  install -d -o root -g "$SERVICE_USER" -m 0750 "$APP_DIR"
  RELAY_CERT_FILE=$APP_DIR/relay-fullchain.pem
  RELAY_KEY_FILE=$APP_DIR/relay-privkey.pem
  install -o root -g "$SERVICE_USER" -m 0640 "$CERT_SOURCE" "$RELAY_CERT_FILE"
  install -o root -g "$SERVICE_USER" -m 0640 "$KEY_SOURCE" "$RELAY_KEY_FILE"

  RELAY_UUID=$("$SB_BIN" generate uuid) || fail '生成中转机 VLESS UUID 失败。'
  WS_PATH="/ws-$(openssl rand -hex 8)" || fail '生成 WS Path 失败。'
  if [ -r /proc/sys/net/ipv6/conf/all/disable_ipv6 ] && [ "$(cat /proc/sys/net/ipv6/conf/all/disable_ipv6)" = 0 ]; then LISTEN_ADDR='::'; else LISTEN_ADDR='0.0.0.0'; fi
  apply_config
  open_firewall "$RELAY_PORT"

  endpoint=${PREFERRED_IP:-$RELAY_DOMAIN}
  node_uri=$(make_vless_uri "$endpoint" "$RELAY_DOMAIN" "$RELAY_PORT" "$RELAY_UUID" "$WS_PATH")
  node_file=/root/jiedian-chain-relay-node.txt
  printf '%s' "$node_uri" > "$node_file"
  chmod 0600 "$node_file"

  msg ''
  msg '========== 中转机部署完成 =========='
  msg "服务：systemctl status $SERVICE_NAME"
  msg "日志：journalctl -u $SERVICE_NAME -n 80 --no-pager"
  msg "配置：$CONFIG_FILE"
  msg "中转机入口：$RELAY_DOMAIN:$RELAY_PORT"
  msg "落地机直连出口：$LANDING_SERVER:$LANDING_PORT"
  msg "节点分享链接已保存：$node_file"
  msg ''
  msg '========== VLESS WS TLS 节点（复制到 Karing 等客户端） =========='
  printf '%s\n' "$node_uri"
  msg ''
  msg 'Cloudflare 必须设置：'
  msg '1. 中转机域名 A/AAAA 记录指向中转机源站，代理状态为橙云 Proxied。'
  msg '2. SSL/TLS 模式选择 Full (strict)，源站证书必须覆盖中转机域名。'
  msg '3. Cloudflare Network → WebSockets 开启。'
  msg '4. 客户端节点地址使用上面分享链接里的优选 IP；SNI 和 WS Host 保持中转机域名。'
  msg '5. 落地机端口只需允许中转机公网 IP 直连；不经过 Cloudflare。'
}

case "${1:-}" in
  --help|-h) usage ;;
  --self-test) self_test ;;
  '') main ;;
  *) usage; exit 2 ;;
esac
