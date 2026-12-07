#!/bin/sh
# Jiedian two-hop add-on: deploy a VLESS Reality landing server.
# Standalone add-on. Uses a separate config and systemd unit; does not replace /etc/sing-box/config.json.
set -eu

APP_DIR=/etc/jiedian-chain
CONFIG_FILE=$APP_DIR/landing.json
SERVICE_NAME=jiedian-chain-landing
SERVICE_FILE=/etc/systemd/system/$SERVICE_NAME.service
SERVICE_USER=jiedian-chain
SB_BIN=

msg() { printf '%s\n' "$*"; }
fail() { printf '[错误] %s\n' "$*" >&2; exit 1; }
warn() { printf '[提示] %s\n' "$*" >&2; }

usage() {
  cat <<'EOF'
Jiedian 落地机部署脚本

用法：
  sh deploy_landing.sh          交互式部署落地机（Debian/Ubuntu + systemd）
  sh deploy_landing.sh --help   显示帮助
  sh deploy_landing.sh --self-test 只测试配置生成，不安装、不改系统

部署结果：
  /etc/jiedian-chain/landing.json
  /etc/systemd/system/jiedian-chain-landing.service
  /root/jiedian-chain-landing-info.txt  （复制到中转机使用）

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
  case "$value" in
    ''|.*|*.|*..*|*[!A-Za-z0-9.-]*) return 1 ;;
  esac
  printf '%s\n' "$value" | awk -F. 'NF >= 2 { for (i=1;i<=NF;i++) if ($i !~ /^[A-Za-z0-9]([A-Za-z0-9-]*[A-Za-z0-9])?$/) exit 1; exit 0 } { exit 1 }'
}

valid_port() {
  case "$1" in ''|*[!0-9]*) return 1 ;; esac
  [ "$1" -ge 1 ] && [ "$1" -le 65535 ]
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

write_config() {
  output=$1
  jq -n \
    --arg listen "$LISTEN_ADDR" \
    --arg port "$LANDING_PORT" \
    --arg uuid "$LANDING_UUID" \
    --arg sni "$LANDING_SNI" \
    --arg private "$REALITY_PRIVATE" \
    --arg sid "$LANDING_SHORT_ID" \
    '{log:{level:"info",timestamp:true},dns:{servers:[{type:"local",tag:"system-dns"}],final:"system-dns"},inbounds:[{type:"vless",tag:"from-relay",listen:$listen,listen_port:($port|tonumber),users:[{uuid:$uuid,flow:"xtls-rprx-vision"}],tls:{enabled:true,server_name:$sni,reality:{enabled:true,handshake:{server:$sni,server_port:443},private_key:$private,short_id:[$sid]}}}],outbounds:[{type:"direct",tag:"direct"}],route:{final:"direct"}}' > "$output"
}

open_firewall() {
  port=$1; source_ip=${2:-}
  if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q 'Status: active'; then
    if [ -n "$source_ip" ]; then
      ufw --force insert 1 allow from "$source_ip" to any port "$port" proto tcp >/dev/null
      ufw --force insert 2 deny "$port/tcp" >/dev/null
      msg "UFW：仅允许中转机 $source_ip 访问 TCP/$port。"
    else
      ufw allow "$port/tcp" >/dev/null
      warn "UFW 已放行 TCP/$port；建议重装时提供中转机公网 IP，以限制来源。"
    fi
  elif command -v firewall-cmd >/dev/null 2>&1 && firewall-cmd --state >/dev/null 2>&1; then
    if [ -n "$source_ip" ]; then
      family=ipv4; case "$source_ip" in *:*) family=ipv6 ;; esac
      firewall-cmd --permanent --add-rich-rule="rule family=\"$family\" priority=\"-10\" source address=\"$source_ip\" port port=\"$port\" protocol=\"tcp\" accept" >/dev/null
      for block_family in ipv4 ipv6; do
        firewall-cmd --permanent --add-rich-rule="rule family=\"$block_family\" priority=\"0\" port port=\"$port\" protocol=\"tcp\" drop" >/dev/null
      done
    else
      firewall-cmd --permanent --add-port="$port/tcp" >/dev/null
    fi
    firewall-cmd --reload >/dev/null
    msg "firewalld：已配置 TCP/$port。"
  else
    warn "未检测到活动的 UFW / firewalld。请在 VPS 服务商安全组放行 TCP/$port；建议仅允许中转机公网 IP。"
  fi
}

write_service() {
  cat > "$SERVICE_FILE" <<EOF_UNIT
[Unit]
Description=Jiedian two-hop VLESS Reality landing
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
    fail '落地机服务启动失败，已尝试回滚配置。查看：journalctl -u jiedian-chain-landing -n 100 --no-pager'
  fi
  sleep 1
  if ! ss -H -lnt "sport = :$LANDING_PORT" 2>/dev/null | grep -q .; then
    if [ -n "$backup" ]; then cp -a "$backup" "$CONFIG_FILE"; else rm -f "$CONFIG_FILE"; systemctl disable "$SERVICE_NAME" >/dev/null 2>&1 || true; fi
    systemctl restart "$SERVICE_NAME" >/dev/null 2>&1 || true
    fail "服务虽然启动，但未检测到 TCP/$LANDING_PORT 监听；已尝试回滚。请查看 journalctl -u $SERVICE_NAME。"
  fi
  [ -z "$backup" ] || msg "旧配置备份：$backup"
}

self_test() {
  command -v jq >/dev/null 2>&1 || fail '--self-test 需要 jq。'
  tmp=$(mktemp)
  LISTEN_ADDR='::'; LANDING_PORT=2443; LANDING_UUID='11111111-2222-4333-8444-555555555555'
  LANDING_SNI='www.bing.com'; REALITY_PRIVATE='aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'
  LANDING_SHORT_ID='0123456789abcdef'
  write_config "$tmp"
  jq -e '.inbounds[0].type=="vless" and .inbounds[0].tls.reality.enabled==true and .inbounds[0].users[0].flow=="xtls-rprx-vision" and .outbounds[0].type=="direct" and .route.final=="direct"' "$tmp" >/dev/null
  rm -f "$tmp"
  msg 'PASS: landing config JSON and VLESS Reality -> direct route'
}

main() {
  [ "$(id -u)" -eq 0 ] || fail '请使用 root 运行。'
  install_deps
  install_sing_box
  ensure_service_user

  detected_ip=$(curl -4 -fsS --connect-timeout 3 --max-time 6 https://api.ipify.org 2>/dev/null || curl -6 -fsS --connect-timeout 3 --max-time 6 https://api64.ipify.org 2>/dev/null || true)
  ask '落地机公网 IP（请确认是中转机可直连的真实源站 IP）' "$detected_ip"
  LANDING_SERVER=$REPLY
  valid_ip "$LANDING_SERVER" || fail '落地机地址必须填写 IPv4 或 IPv6 数值地址。'

  ask '落地机 VLESS Reality TCP 端口' '443'
  LANDING_PORT=$REPLY
  valid_port "$LANDING_PORT" || fail '端口必须是 1–65535 的数字。'
  if ss -H -lnt "sport = :$LANDING_PORT" 2>/dev/null | grep -q .; then fail "TCP/$LANDING_PORT 已被占用，请换一个端口。"; fi

  ask 'Reality 握手 SNI 域名' 'www.bing.com'
  LANDING_SNI=$REPLY
  valid_domain "$LANDING_SNI" || fail 'Reality SNI 格式不正确。'

  ask '中转机公网 IP（可选；填写后自动尝试限制落地端口来源）' ''
  RELAY_SOURCE_IP=$REPLY
  if [ -n "$RELAY_SOURCE_IP" ]; then valid_ip "$RELAY_SOURCE_IP" || fail '中转机来源地址必须是 IPv4 / IPv6。'; fi

  LANDING_UUID=$("$SB_BIN" generate uuid) || fail '生成 VLESS UUID 失败。'
  keypair=$("$SB_BIN" generate reality-keypair) || fail '生成 Reality 密钥失败。'
  REALITY_PRIVATE=$(printf '%s\n' "$keypair" | awk '/PrivateKey/ {print $2}')
  LANDING_PUBLIC_KEY=$(printf '%s\n' "$keypair" | awk '/PublicKey/ {print $2}')
  LANDING_SHORT_ID=$("$SB_BIN" generate rand --hex 8) || fail '生成 Reality Short ID 失败。'
  [ -n "$LANDING_UUID" ] && [ -n "$REALITY_PRIVATE" ] && [ -n "$LANDING_PUBLIC_KEY" ] && [ -n "$LANDING_SHORT_ID" ] || fail 'Reality 凭据生成不完整。'

  if [ -r /proc/sys/net/ipv6/conf/all/disable_ipv6 ] && [ "$(cat /proc/sys/net/ipv6/conf/all/disable_ipv6)" = 0 ]; then LISTEN_ADDR='::'; else LISTEN_ADDR='0.0.0.0'; fi
  apply_config
  open_firewall "$LANDING_PORT" "$RELAY_SOURCE_IP"

  info_file=/root/jiedian-chain-landing-info.txt
  umask 077
  cat > "$info_file" <<EOF_INFO
LANDING_SERVER=$LANDING_SERVER
LANDING_PORT=$LANDING_PORT
LANDING_UUID=$LANDING_UUID
LANDING_PUBLIC_KEY=$LANDING_PUBLIC_KEY
LANDING_SHORT_ID=$LANDING_SHORT_ID
LANDING_SNI=$LANDING_SNI
EOF_INFO
  chmod 0600 "$info_file"

  msg ''
  msg '========== 落地机部署完成 =========='
  msg "服务：systemctl status $SERVICE_NAME"
  msg "日志：journalctl -u $SERVICE_NAME -n 80 --no-pager"
  msg "配置：$CONFIG_FILE"
  msg "中转机需要的参数已保存：$info_file"
  msg '请把该文件安全复制到中转机，例如：'
  msg "scp root@$LANDING_SERVER:$info_file root@中转机IP:/root/"
  msg '注意：只把 info 文件复制到中转机；其中不含落地机 Reality 私钥。'
  msg '请在服务商安全组放行落地端口 TCP；若已限制来源，只允许中转机公网 IP。'
}

case "${1:-}" in
  --help|-h) usage ;;
  --self-test) self_test ;;
  '') main ;;
  *) usage; exit 2 ;;
esac
