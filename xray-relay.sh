#!/bin/sh
# Xray relay installer: VLESS + WebSocket + TLS (Cloudflare) -> direct VLESS + REALITY landing.
# Debian/Ubuntu and Alpine; amd64/arm64. Xray-core is pinned and SHA-256 verified.
set -eu
umask 077

XRAY_VERSION='v26.10.31'
CONFIG_DIR='/usr/local/etc/xray'
CONFIG_FILE="$CONFIG_DIR/config.json"
XRAY_BIN='/usr/local/bin/xray'
TLS_DIR="$CONFIG_DIR/tls"
CLIENT_FILE='/root/relay-client.txt'
RELOAD_HOOK='/usr/local/sbin/xray-reload'

info() { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

trim() {
  printf '%s' "$1" | tr -d ' \t\r\n'
}

strip_brackets() {
  printf '%s' "$1" | sed 's/^\[//;s/\]$//'
}

format_uri_host() {
  case "$1" in
    *:*) printf '[%s]' "$1" ;;
    *)   printf '%s' "$1" ;;
  esac
}

port_in_use() {
  ss -lntH 2>/dev/null | awk -v p="$1" '$4 ~ ":" p "$" {found=1} END {exit !found}'
}

port_owner() {
  ss -lntpH 2>/dev/null | awk -v p="$1" '$4 ~ ":" p "$" {print $6; exit}'
}

first_free_cf_port() {
  for p in 443 2053 2083 2087 2096 8443; do
    if ! port_in_use "$p"; then
      printf '%s' "$p"
      return 0
    fi
  done
  printf '443'
}

list_free_cf_ports() {
  FREE_LIST=''
  for p in 443 2053 2083 2087 2096 8443; do
    if ! port_in_use "$p"; then
      if [ -z "$FREE_LIST" ]; then
        FREE_LIST="$p"
      else
        FREE_LIST="$FREE_LIST, $p"
      fi
    fi
  done
  printf '%s' "$FREE_LIST"
}

service_status() {
  if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
    systemctl is-active xray 2>/dev/null || true
  elif command -v rc-service >/dev/null 2>&1; then
    rc-service xray status 2>/dev/null || true
  else
    printf 'unknown'
  fi
}

show_info() {
  [ -f "$CLIENT_FILE" ] || die "未找到 $CLIENT_FILE，请先完成部署"
  cat "$CLIENT_FILE"
  printf '\n服务状态: %s\n' "$(service_status)"
}

uninstall_all() {
  [ "$(id -u)" -eq 0 ] || die '请使用 root 运行：sh relay.sh --uninstall'
  if [ "${1:-}" != '--yes' ]; then
    printf '确认卸载中转机 Xray 并删除配置、证书与客户端链接文件？[y/N]: '
    IFS= read -r CONFIRM || CONFIRM=''
    case "$CONFIRM" in
      y|Y|yes|YES) : ;;
      *) info '已取消卸载'; exit 0 ;;
    esac
  fi
  if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
    systemctl disable --now xray >/dev/null 2>&1 || true
    rm -f /etc/systemd/system/xray.service
    systemctl daemon-reload >/dev/null 2>&1 || true
  elif command -v rc-service >/dev/null 2>&1; then
    rc-service xray stop >/dev/null 2>&1 || true
    rc-update del xray default >/dev/null 2>&1 || true
    rm -f /etc/init.d/xray
  fi
  rm -rf "$CONFIG_DIR" /var/log/xray "$XRAY_BIN" "$CLIENT_FILE" "$RELOAD_HOOK"
  info '中转机 Xray 已卸载并清理完成（~/.acme.sh 保留以便复用或手动清理）'
}

case "${1:-}" in
  --help|-h)
    printf '%s\n' '用法：sh xray-relay.sh [--info|--uninstall [--yes]]' '不带参数时启动交互式单落地中转部署。'
    exit 0
    ;;
  --info|info) show_info; exit 0 ;;
  --uninstall|uninstall) uninstall_all "${2:-}"; exit 0 ;;
  '') : ;;
  *) die "未知参数：$1（支持：--info、--uninstall）" ;;
esac

[ "$(id -u)" -eq 0 ] || die '请使用 root 运行：sh relay.sh'
HOME="${HOME:-/root}"
export HOME
[ ! -e "$CONFIG_FILE" ] || die "$CONFIG_FILE 已存在。如需查看链接请运行 sh relay.sh --info；如需重装请先执行 sh relay.sh --uninstall"
[ -r /etc/os-release ] || die '无法识别系统：缺少 /etc/os-release'
. /etc/os-release
case "${ID:-}" in
  alpine) PKG='apk' ;;
  debian|ubuntu) PKG='apt' ;;
  *)
    case " ${ID_LIKE:-} " in
      *debian*) PKG='apt' ;;
      *) die "仅支持 Debian/Ubuntu 系与 Alpine；当前系统 ID=${ID:-unknown}" ;;
    esac
    ;;
esac

if [ "$PKG" = 'apt' ]; then
  export DEBIAN_FRONTEND=noninteractive
  apt-get update
  apt-get install -y ca-certificates curl unzip openssl iproute2 netcat-openbsd cron
else
  apk add --no-cache ca-certificates curl unzip openssl iproute2 netcat-openbsd cronie cronie-openrc
fi

ARCH="$(uname -m)"
case "$ARCH" in
  x86_64)
    ASSET='Xray-linux-64.zip'
    SHA256='e4bd9119f50ae7c41658b1abd0679ae06f98bd864a2907ff33f2f2cf7081b214'
    ;;
  aarch64|arm64)
    ASSET='Xray-linux-arm64-v8a.zip'
    SHA256='1811c8f1da0c3b6dc707ebaf1c8390e987ba39859a8f0a7aadd8526157f2ec8d'
    ;;
  *) die "暂不支持 CPU 架构：$ARCH（支持 x86_64、aarch64）" ;;
esac

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
DOWNLOAD_URL="https://github.com/XTLS/Xray-core/releases/download/${XRAY_VERSION}/${ASSET}"
info "下载 Xray-core ${XRAY_VERSION} (${ARCH})"
curl -fL --retry 3 --connect-timeout 15 "$DOWNLOAD_URL" -o "$TMP_DIR/$ASSET"
printf '%s  %s\n' "$SHA256" "$TMP_DIR/$ASSET" | sha256sum -c - >/dev/null || die 'Xray 压缩包 SHA-256 校验失败'
unzip -p "$TMP_DIR/$ASSET" xray > "$TMP_DIR/xray"
chmod 0755 "$TMP_DIR/xray"
mkdir -p /usr/local/bin
cp "$TMP_DIR/xray" "$XRAY_BIN"
chmod 0755 "$XRAY_BIN"
"$XRAY_BIN" version | head -n 1

ask_default() {
  printf '%s [%s]: ' "$1" "$2"
  IFS= read -r REPLY || REPLY=''
  REPLY="$(trim "$REPLY")"
  [ -n "$REPLY" ] || REPLY="$2"
}
ask_required() {
  while true; do
    printf '%s: ' "$1"
    IFS= read -r REPLY || REPLY=''
    REPLY="$(trim "$REPLY")"
    if [ -n "$REPLY" ]; then
      return 0
    fi
    warn "$1 不能为空，请重新输入"
  done
}
ask_optional() {
  printf '%s: ' "$1"
  IFS= read -r REPLY || REPLY=''
  REPLY="$(trim "$REPLY")"
}
ask_hidden() {
  while true; do
    printf '%s: ' "$1"
    if [ -t 0 ] && command -v stty >/dev/null 2>&1; then
      stty -echo
      trap 'stty echo 2>/dev/null || true' 0 HUP INT TERM
      IFS= read -r REPLY || REPLY=''
      stty echo
      trap - 0 HUP INT TERM
      printf '\n'
    else
      IFS= read -r REPLY || REPLY=''
    fi
    REPLY="$(trim "$REPLY")"
    if [ -n "$REPLY" ]; then
      return 0
    fi
    warn "$1 不能为空，请重新输入"
  done
}
valid_domain() {
  printf '%s' "$1" | grep -Eq '^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$'
}
valid_port() {
  case "$1" in ''|*[!0-9]*) return 1 ;; esac
  [ "$1" -ge 1 ] && [ "$1" -le 65535 ]
}
valid_uuid() {
  printf '%s' "$1" | grep -Eq '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
}
valid_short_id() {
  printf '%s' "$1" | grep -Eq '^[0-9a-fA-F]{2,16}$' || return 1
  LEN="$(printf '%s' "$1" | wc -c | tr -d ' ')"
  [ "$((LEN % 2))" -eq 0 ]
}

while true; do
  ask_required '中转机域名（Cloudflare 已托管的子域名，例如 relay.example.com）'
  RELAY_DOMAIN="$REPLY"
  if valid_domain "$RELAY_DOMAIN"; then
    break
  fi
  warn '中转机域名格式不正确（不要填写 https:// 或端口），请重新输入'
done

while true; do
  DEFAULT_CF_PORT="$(first_free_cf_port)"
  FREE_CF_PORTS="$(list_free_cf_ports)"
  if [ -n "$FREE_CF_PORTS" ]; then
    info "当前可用的 Cloudflare HTTPS 代理端口：$FREE_CF_PORTS"
  else
    warn '检测到 Cloudflare 默认支持的 6 个 HTTPS 端口（443、2053、2083、2087、2096、8443）均被占用，请先释放其中任一端口后再输入'
  fi
  ask_default '中转机监听端口（Cloudflare 支持 443、2053、2083、2087、2096、8443）' "$DEFAULT_CF_PORT"
  RELAY_PORT="$REPLY"
  if ! valid_port "$RELAY_PORT"; then
    warn '中转机端口必须是 1–65535 的数字，请重新输入'
    continue
  fi
  case "$RELAY_PORT" in
    443|2053|2083|2087|2096|8443) : ;;
    *)
      warn "端口 $RELAY_PORT 不在 Cloudflare 默认支持的 HTTPS 代理端口列表（443、2053、2083、2087、2096、8443）中，请重新输入"
      continue
      ;;
  esac
  if port_in_use "$RELAY_PORT"; then
    OWNER="$(port_owner "$RELAY_PORT")"
    if [ -n "$OWNER" ]; then
      warn "TCP 端口 $RELAY_PORT 已被占用（进程：$OWNER），请重新输入其他可用端口"
    else
      warn "TCP 端口 $RELAY_PORT 已被占用，请重新输入其他可用端口"
    fi
    continue
  fi
  break
done

while true; do
  ask_optional 'Cloudflare 优选 IP 或优选域名（可选，直接回车跳过；填写后将额外生成优选 IP 专用链接）'
  PREF_ADDR="$(strip_brackets "$REPLY")"
  if [ -z "$PREF_ADDR" ]; then
    break
  fi
  case "$PREF_ADDR" in
    *[!A-Za-z0-9:._-]*)
      warn '优选地址只能包含 IPv4、IPv6 或纯域名（不要包含协议头或端口），请重新输入'
      ;;
    *)
      break
      ;;
  esac
done

while true; do
  while true; do
    ask_required '落地机真实公网 IP/直连域名（不能填写 Cloudflare 优选 IP）'
    LANDING_ADDR="$(strip_brackets "$REPLY")"
    case "$LANDING_ADDR" in
      *[!A-Za-z0-9:._-]*)
        warn '落地机地址只能包含字母、数字、点、冒号、下划线或连字符，请重新输入'
        ;;
      *)
        break
        ;;
    esac
  done

  while true; do
    ask_default '落地机 REALITY 端口' '443'
    LANDING_PORT="$REPLY"
    if valid_port "$LANDING_PORT"; then
      break
    fi
    warn '落地机端口必须是 1–65535 的数字，请重新输入'
  done

  if command -v nc >/dev/null 2>&1; then
    info "检查中转机到落地机的 TCP 连通性：${LANDING_ADDR}:${LANDING_PORT}"
    if nc -z -w 5 "$LANDING_ADDR" "$LANDING_PORT"; then
      break
    fi
    warn "无法连接落地机 ${LANDING_ADDR}:${LANDING_PORT}（请检查落地机防火墙或地址端口是否填错）"
    ask_default '输入 r 重新填写落地机地址/端口，或输入 c 忽略并继续' 'r'
    case "$REPLY" in
      c|C) break ;;
      *) continue ;;
    esac
  else
    break
  fi
done

while true; do
  ask_required '落地机 UUID'
  LANDING_UUID="$REPLY"
  if valid_uuid "$LANDING_UUID"; then
    break
  fi
  warn '落地机 UUID 格式不正确，请重新输入'
done

while true; do
  ask_required '落地机 REALITY Password（xray x25519 输出的 Password/公钥，不是 PrivateKey）'
  LANDING_PASSWORD="$REPLY"
  case "$LANDING_PASSWORD" in
    *[!A-Za-z0-9_+/=-]*)
      warn 'REALITY Password 格式不正确，请重新输入'
      ;;
    *)
      break
      ;;
  esac
done

while true; do
  ask_required '落地机 REALITY Short ID（十六进制，2–16 位且长度为偶数）'
  LANDING_SHORT_ID="$REPLY"
  if valid_short_id "$LANDING_SHORT_ID"; then
    break
  fi
  warn 'Short ID 必须是 2–16 位偶数长度的十六进制字符串，请重新输入'
done

while true; do
  ask_required '落地机 REALITY SNI（例如 www.microsoft.com）'
  LANDING_SNI="$REPLY"
  if valid_domain "$LANDING_SNI"; then
    break
  fi
  warn 'REALITY SNI 格式不正确（请填写纯域名），请重新输入'
done

ask_hidden 'Cloudflare API Token（需 Zone:DNS:Edit + Zone:Zone:Read，建议仅授权对应域名）'
CF_TOKEN="$REPLY"
printf 'ACME 联系邮箱（可留空）: '
IFS= read -r ACME_EMAIL || ACME_EMAIL=''
ACME_EMAIL="$(trim "$ACME_EMAIL")"

# Ensure automatic certificate renewal has a running cron daemon.
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  systemctl enable --now cron >/dev/null 2>&1 || systemctl enable --now crond >/dev/null 2>&1 || die 'cron 服务启动失败，无法保证 TLS 证书自动续期'
elif command -v rc-service >/dev/null 2>&1 && command -v rc-update >/dev/null 2>&1; then
  if [ "$PKG" = 'apt' ]; then CRON_SERVICE='cron'; else CRON_SERVICE='crond'; fi
  rc-update add "$CRON_SERVICE" default >/dev/null 2>&1 || die '无法将 cron 服务加入开机启动'
  rc-service "$CRON_SERVICE" start >/dev/null 2>&1 || die 'cron 服务启动失败，无法保证 TLS 证书自动续期'
else
  die '未检测到可用的 cron 服务，无法保证 TLS 证书自动续期'
fi
command -v crontab >/dev/null 2>&1 || die '未检测到 crontab，无法安装 acme.sh 自动续期任务'

ACME="$HOME/.acme.sh/acme.sh"
if [ ! -x "$ACME" ]; then
  info '安装 acme.sh（用于 Cloudflare DNS-01 自动签发和续期证书）'
  if [ -n "$ACME_EMAIL" ]; then
    curl -fsSL https://get.acme.sh | sh -s email="$ACME_EMAIL"
  else
    curl -fsSL https://get.acme.sh | sh
  fi
fi
[ -x "$ACME" ] || die 'acme.sh 安装失败'
"$ACME" --set-default-ca --server letsencrypt >/dev/null

# Ensure a daily renewal task exists even if the installer did not add one.
CURRENT_CRON="$(crontab -l 2>/dev/null || true)"
if ! printf '%s\n' "$CURRENT_CRON" | grep -Fq "$ACME --cron"; then
  {
    [ -z "$CURRENT_CRON" ] || printf '%s\n' "$CURRENT_CRON"
    printf '17 3 * * * %s --cron --home %s/.acme.sh >/dev/null 2>&1\n' "$ACME" "$HOME"
  } | crontab - || die '无法写入 acme.sh 自动续期 cron 任务'
fi
crontab -l 2>/dev/null | grep -Fq "$ACME --cron" || die 'acme.sh 自动续期 cron 任务未生效'

export CF_Token="$CF_TOKEN"
info "通过 Cloudflare DNS API 为 $RELAY_DOMAIN 申请 TLS 证书"
ISSUE_RC=0
"$ACME" --issue --dns dns_cf -d "$RELAY_DOMAIN" --keylength ec-256 --server letsencrypt || ISSUE_RC=$?
unset CF_Token
unset CF_TOKEN
if [ "$ISSUE_RC" -ne 0 ] && [ "$ISSUE_RC" -ne 2 ]; then
  die "TLS 证书申请失败（acme.sh 退出码：$ISSUE_RC），请检查域名托管状态与 Cloudflare API Token 权限"
fi
[ ! -f "$HOME/.acme.sh/account.conf" ] || chmod 0600 "$HOME/.acme.sh/account.conf"

mkdir -p "$CONFIG_DIR" "$TLS_DIR" /var/log/xray
chmod 0700 "$CONFIG_DIR" "$TLS_DIR"
"$ACME" --install-cert -d "$RELAY_DOMAIN" --ecc \
  --key-file "$TLS_DIR/privkey.pem" \
  --fullchain-file "$TLS_DIR/fullchain.pem"
chmod 0600 "$TLS_DIR/privkey.pem" "$TLS_DIR/fullchain.pem"
openssl x509 -in "$TLS_DIR/fullchain.pem" -noout -checkend 86400 >/dev/null || die 'TLS 证书无效或将在 24 小时内过期'

LISTEN_ADDR='0.0.0.0'
[ -f /proc/net/if_inet6 ] && LISTEN_ADDR='::'

RELAY_UUID="$("$XRAY_BIN" uuid)"
WS_PATH="/$(openssl rand -hex 16)"

cat > "$CONFIG_FILE" <<JSON
{
  "log": { "loglevel": "warning" },
  "inbounds": [
    {
      "tag": "relay-in",
      "listen": "$LISTEN_ADDR",
      "port": $RELAY_PORT,
      "protocol": "vless",
      "settings": {
        "users": [ { "id": "$RELAY_UUID" } ],
        "decryption": "none"
      },
      "streamSettings": {
        "method": "websocket",
        "security": "tls",
        "tlsSettings": {
          "alpn": ["http/1.1"],
          "minVersion": "1.2",
          "maxVersion": "1.3",
          "rejectUnknownSni": false,
          "certificates": [
            {
              "certificateFile": "$TLS_DIR/fullchain.pem",
              "keyFile": "$TLS_DIR/privkey.pem"
            }
          ]
        },
        "wsSettings": {
          "path": "$WS_PATH",
          "host": "$RELAY_DOMAIN",
          "heartbeatPeriod": 30
        }
      },
      "sniffing": {
        "enabled": true,
        "destOverride": ["http", "tls", "quic"],
        "routeOnly": true
      }
    }
  ],
  "outbounds": [
    {
      "tag": "to-landing",
      "protocol": "vless",
      "settings": {
        "address": "$LANDING_ADDR",
        "port": $LANDING_PORT,
        "id": "$LANDING_UUID",
        "encryption": "none",
        "flow": "xtls-rprx-vision"
      },
      "streamSettings": {
        "method": "raw",
        "security": "reality",
        "realitySettings": {
          "serverName": "$LANDING_SNI",
          "fingerprint": "chrome",
          "password": "$LANDING_PASSWORD",
          "shortId": "$LANDING_SHORT_ID",
          "spiderX": "/"
        }
      }
    }
  ],
  "routing": {
    "rules": [
      { "type": "field", "inboundTag": ["relay-in"], "outboundTag": "to-landing" }
    ]
  }
}
JSON
chmod 0600 "$CONFIG_FILE"

if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  cat > /etc/systemd/system/xray.service <<'UNIT'
[Unit]
Description=Xray Core (Relay)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/local/bin/xray run -config /usr/local/etc/xray/config.json
Restart=on-failure
RestartSec=3s
LimitNOFILE=1048576
NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true
ProtectSystem=full
ReadWritePaths=/var/log/xray

[Install]
WantedBy=multi-user.target
UNIT
  systemctl daemon-reload
  systemctl enable xray
  SERVICE_KIND='systemd'
elif command -v rc-service >/dev/null 2>&1; then
  cat > /etc/init.d/xray <<'UNIT'
#!/sbin/openrc-run
description="Xray Core (Relay)"
command="/usr/local/bin/xray"
command_args="run -config /usr/local/etc/xray/config.json"
command_background="yes"
pidfile="/run/xray.pid"
output_log="/var/log/xray/xray.log"
error_log="/var/log/xray/xray-error.log"
depend() { need net; }
UNIT
  chmod 0755 /etc/init.d/xray
  rc-update add xray default
  SERVICE_KIND='openrc'
else
  die '未检测到 systemd 或 OpenRC，无法安装开机服务'
fi

# acme.sh calls this after every successful certificate renewal.
cat > "$RELOAD_HOOK" <<'HOOK'
#!/bin/sh
set -eu
/usr/local/bin/xray run -test -config /usr/local/etc/xray/config.json
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  systemctl restart xray
elif command -v rc-service >/dev/null 2>&1; then
  rc-service xray restart || rc-service xray start
else
  exit 1
fi
HOOK
chmod 0755 "$RELOAD_HOOK"

info '检查 Xray 配置'
"$XRAY_BIN" run -test -config "$CONFIG_FILE"
if [ "$SERVICE_KIND" = 'systemd' ]; then
  systemctl restart xray
else
  rc-service xray restart || rc-service xray start
fi

# Persist the renewal hook so every future certificate renewal reloads Xray.
"$ACME" --install-cert -d "$RELAY_DOMAIN" --ecc \
  --key-file "$TLS_DIR/privkey.pem" \
  --fullchain-file "$TLS_DIR/fullchain.pem" \
  --reloadcmd "$RELOAD_HOOK"
chmod 0600 "$TLS_DIR/privkey.pem" "$TLS_DIR/fullchain.pem"

sleep 1
port_in_use "$RELAY_PORT" || die "Xray 未监听 TCP $RELAY_PORT；请查看服务日志"

ENCODED_PATH="$(printf '%s' "$WS_PATH" | sed 's#/#%2F#g')"
VLESS_URI="vless://${RELAY_UUID}@${RELAY_DOMAIN}:${RELAY_PORT}?encryption=none&security=tls&sni=${RELAY_DOMAIN}&type=ws&host=${RELAY_DOMAIN}&path=${ENCODED_PATH}&fp=chrome#Relay-WS"
PREF_URI=''
if [ -n "$PREF_ADDR" ]; then
  PREF_URI_HOST="$(format_uri_host "$PREF_ADDR")"
  PREF_URI="vless://${RELAY_UUID}@${PREF_URI_HOST}:${RELAY_PORT}?encryption=none&security=tls&sni=${RELAY_DOMAIN}&type=ws&host=${RELAY_DOMAIN}&path=${ENCODED_PATH}&fp=chrome#Relay-WS-CF-OPT"
fi

{
  printf 'VLESS WS TLS 分享链接（默认域名）：\n%s\n\n' "$VLESS_URI"
  if [ -n "$PREF_URI" ]; then
    printf 'VLESS WS TLS 分享链接（Cloudflare 优选 IP）：\n%s\n\n' "$PREF_URI"
  fi
  printf '优选 IP 用法：将链接中 @ 后面的 %s 替换为你选中的 Cloudflare 优选 IP；保留 sni=%s 和 host=%s 不变。\n\n' "$RELAY_DOMAIN" "$RELAY_DOMAIN" "$RELAY_DOMAIN"
  printf 'Relay UUID: %s\n' "$RELAY_UUID"
  printf 'Relay domain: %s\n' "$RELAY_DOMAIN"
  printf 'Relay port: %s\n' "$RELAY_PORT"
  printf 'WS path: %s\n' "$WS_PATH"
  printf 'WS Host: %s\n' "$RELAY_DOMAIN"
  printf 'TLS SNI: %s\n' "$RELAY_DOMAIN"
  printf 'Landing direct address: %s:%s\n' "$LANDING_ADDR" "$LANDING_PORT"
} > "$CLIENT_FILE"
chmod 0600 "$CLIENT_FILE"

printf '\n==============================================\n'
printf '中转机部署完成\n'
printf 'Xray: %s\n' "$XRAY_VERSION"
printf '监听: %s TCP %s\n' "$LISTEN_ADDR" "$RELAY_PORT"
printf '域名: %s\n' "$RELAY_DOMAIN"
printf 'WS Path: %s\n' "$WS_PATH"
printf '\n默认分享链接：\n%s\n' "$VLESS_URI"
if [ -n "$PREF_URI" ]; then
  printf '\n优选 IP 专用分享链接：\n%s\n' "$PREF_URI"
fi
printf '\n下一步：Cloudflare DNS A 记录必须开启代理（橙色云朵），SSL/TLS 设为 Full (strict)，并启用 WebSockets。\n'
printf '客户端链接已保存: %s\n' "$CLIENT_FILE"
printf '优选 IP：只替换分享链接 @ 后面的域名；SNI 和 WS Host 必须继续使用原域名。\n'
printf '防火墙：放行 TCP %s；落地机仅需允许中转机 IP 访问 TCP %s。\n' "$RELAY_PORT" "$LANDING_PORT"
printf '管理命令：查看链接 sh relay.sh --info | 卸载 sh relay.sh --uninstall\n'
printf '服务状态: %s\n' "$(service_status)"
printf '==============================================\n'
