#!/bin/sh
# Xray landing node installer for Debian/Ubuntu and Alpine (amd64/arm64).
# Pinned to Xray-core v26.10.31; verifies the official release archive SHA-256.
set -eu
umask 077

XRAY_VERSION='v26.10.31'
CONFIG_DIR='/usr/local/etc/xray'
CONFIG_FILE="$CONFIG_DIR/config.json"
XRAY_BIN='/usr/local/bin/xray'

info() { printf '[INFO] %s\n' "$*"; }
warn() { printf '[WARN] %s\n' "$*" >&2; }
die() { printf '[ERROR] %s\n' "$*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die '请使用 root 运行：sh landing.sh'
[ ! -e "$CONFIG_FILE" ] || die "$CONFIG_FILE 已存在。为避免覆盖现有配置，脚本停止；请先备份并手动处理。"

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
  apt-get install -y ca-certificates curl unzip openssl iproute2
else
  apk add --no-cache ca-certificates curl unzip openssl iproute2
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
  [ -n "$REPLY" ] || REPLY="$2"
}
ask_optional() {
  printf '%s: ' "$1"
  IFS= read -r REPLY || REPLY=''
}
valid_domain() {
  printf '%s' "$1" | grep -Eq '^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)+$'
}
valid_port() {
  case "$1" in ''|*[!0-9]*) return 1 ;; esac
  [ "$1" -ge 1 ] && [ "$1" -le 65535 ]
}

ask_default '落地机 REALITY 监听端口' '443'
PORT="$REPLY"
valid_port "$PORT" || die '端口必须是 1–65535 的数字'
if ss -lntH 2>/dev/null | awk -v p=":$PORT" 'index($4,p)>0 {found=1} END {exit !found}'; then
  die "TCP 端口 $PORT 已被占用，请停止占用该端口的服务或重新运行脚本选择其他端口"
fi

ask_default 'REALITY 目标域名（建议支持 TLS 1.3，优先选择与落地机同 ASN 的站点）' 'www.microsoft.com'
REALITY_SNI="$REPLY"
valid_domain "$REALITY_SNI" || die 'REALITY 目标必须是纯域名，不要填写 https:// 或端口'

ask_optional '落地机公网 IP（可留空，稍后在中转机脚本中填写）'
LANDING_ADDR="$REPLY"
if [ -n "$LANDING_ADDR" ]; then
  case "$LANDING_ADDR" in *[!A-Za-z0-9:._-]*) die '公网地址只能包含字母、数字、点、冒号、下划线或连字符' ;; esac
fi

UUID="$("$XRAY_BIN" uuid)"
KEY_OUTPUT="$("$XRAY_BIN" x25519 2>&1)"
PRIVATE_KEY="$(printf '%s\n' "$KEY_OUTPUT" | awk -F ': *' '/^(PrivateKey|Private key):/ {print $2; exit}')"
[ -n "$PRIVATE_KEY" ] || PRIVATE_KEY="$(printf '%s\n' "$KEY_OUTPUT" | sed -n '1s/.*: *//p')"
[ -n "$PRIVATE_KEY" ] || die "无法从 xray x25519 输出中读取私钥：$KEY_OUTPUT"
DERIVE_OUTPUT="$("$XRAY_BIN" x25519 -i "$PRIVATE_KEY" 2>&1)"
REALITY_PASSWORD="$(printf '%s\n' "$DERIVE_OUTPUT" | awk -F ': *' '/^(Password|Password \(PublicKey\)|Public key):/ {print $2; exit}')"
[ -n "$REALITY_PASSWORD" ] || REALITY_PASSWORD="$(printf '%s\n' "$DERIVE_OUTPUT" | sed -n '2s/.*: *//p')"
[ -n "$REALITY_PASSWORD" ] || die "无法从 xray x25519 -i 输出中读取公钥/Password：$DERIVE_OUTPUT"
case "$REALITY_PASSWORD" in *[!A-Za-z0-9_+/=-]*) die 'Xray 返回的 REALITY 公钥格式异常' ;; esac
SHORT_ID="$(openssl rand -hex 8)"

mkdir -p "$CONFIG_DIR" /var/log/xray
chmod 0700 "$CONFIG_DIR"
cat > "$CONFIG_FILE" <<JSON
{
  "log": { "loglevel": "warning" },
  "inbounds": [
    {
      "tag": "landing-in",
      "listen": "0.0.0.0",
      "port": $PORT,
      "protocol": "vless",
      "settings": {
        "users": [
          { "id": "$UUID", "flow": "xtls-rprx-vision" }
        ],
        "decryption": "none"
      },
      "streamSettings": {
        "method": "raw",
        "security": "reality",
        "realitySettings": {
          "target": "$REALITY_SNI:443",
          "serverNames": ["$REALITY_SNI"],
          "privateKey": "$PRIVATE_KEY",
          "shortIds": ["$SHORT_ID"]
        }
      }
    }
  ],
  "outbounds": [
    { "tag": "direct", "protocol": "freedom" }
  ]
}
JSON
chmod 0600 "$CONFIG_FILE"

if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  cat > /etc/systemd/system/xray.service <<'UNIT'
[Unit]
Description=Xray Core (Landing)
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
description="Xray Core (Landing)"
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

info '检查 Xray 配置'
"$XRAY_BIN" run -test -config "$CONFIG_FILE"
if [ "$SERVICE_KIND" = 'systemd' ]; then
  systemctl restart xray
else
  rc-service xray start
fi
sleep 1
ss -lntH 2>/dev/null | awk -v p=":$PORT" 'index($4,p)>0 {found=1} END {exit !found}' || die "Xray 未监听 TCP $PORT；请查看服务日志"

INFO_FILE='/root/landing-info.txt'
{
  printf 'LANDING_ADDR=%s\n' "$LANDING_ADDR"
  printf 'LANDING_PORT=%s\n' "$PORT"
  printf 'LANDING_UUID=%s\n' "$UUID"
  printf 'REALITY_PASSWORD=%s\n' "$REALITY_PASSWORD"
  printf 'REALITY_SHORT_ID=%s\n' "$SHORT_ID"
  printf 'REALITY_SNI=%s\n' "$REALITY_SNI"
} > "$INFO_FILE"
chmod 0600 "$INFO_FILE"

printf '\n==============================================\n'
printf '落地机部署完成\n'
printf 'Xray: %s\n' "$XRAY_VERSION"
printf '监听端口: TCP %s\n' "$PORT"
printf 'REALITY SNI: %s\n' "$REALITY_SNI"
printf '参数文件: %s（仅含中转机所需参数，不含私钥）\n' "$INFO_FILE"
printf '\n请将以下参数填入中转机 relay.sh：\n'
printf '落地机公网地址: %s\n' "${LANDING_ADDR:-请填写落地机真实公网 IP}"
printf '落地机端口: %s\n' "$PORT"
printf 'UUID: %s\n' "$UUID"
printf 'REALITY Password（客户端公钥）: %s\n' "$REALITY_PASSWORD"
printf 'REALITY Short ID: %s\n' "$SHORT_ID"
printf 'REALITY SNI: %s\n' "$REALITY_SNI"
printf '\n防火墙：放行 TCP %s；建议仅允许中转机公网 IP 访问此端口。\n' "$PORT"
if [ "$SERVICE_KIND" = 'systemd' ]; then
  STATUS="$(systemctl is-active xray 2>/dev/null || true)"
else
  STATUS="$(rc-service xray status 2>/dev/null || true)"
fi
printf '服务状态: %s\n' "$STATUS"
printf '==============================================\n'
