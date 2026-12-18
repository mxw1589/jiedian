#!/bin/sh
# Xray 多落地机中转管理脚本（增量追加模式，不覆盖已有节点）
# 链路架构：客户端 -> Cloudflare (优选 IP + WS + TLS) -> 中转机 -> 多台落地机 (SS-2022 / VLESS+REALITY)
set -eu
umask 077

XRAY_VERSION='v26.10.31'
CONFIG_DIR='/usr/local/etc/xray'
CONFIG_FILE="$CONFIG_DIR/config.json"
XRAY_BIN='/usr/local/bin/xray'
TLS_BASE_DIR="$CONFIG_DIR/tls"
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
  printf '2096'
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

restart_xray() {
  "$XRAY_BIN" run -test -config "$CONFIG_FILE"
  if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
    systemctl restart xray
  elif command -v rc-service >/dev/null 2>&1; then
    rc-service xray restart || rc-service xray start
  else
    die '未检测到 systemd 或 OpenRC，无法重启 Xray 服务'
  fi
}

show_info() {
  [ -f "$CLIENT_FILE" ] || die "未找到 $CLIENT_FILE，请先添加节点"
  cat "$CLIENT_FILE"
  printf '\n服务状态: %s\n' "$(service_status)"
}

delete_node() {
  [ "$(id -u)" -eq 0 ] || die '请使用 root 运行：bash relay-multi.sh --del'
  [ -f "$CONFIG_FILE" ] || die "未找到配置文件 $CONFIG_FILE"
  command -v python3 >/dev/null 2>&1 || die '缺少 python3，无法解析 JSON 配置'

  python3 - "$CONFIG_FILE" <<'PY'
import json, sys

with open(sys.argv[1], 'r', encoding='utf-8') as f:
    cfg = json.load(f)

inbounds = cfg.get('inbounds', [])
outbounds = {o.get('tag'): o for o in cfg.get('outbounds', [])}
rules = (cfg.get('routing') or {}).get('rules', [])
tag_map = {}
for r in rules:
    for it in r.get('inboundTag', []):
        tag_map[it] = r.get('outboundTag')

print('当前已配置的中转规则：')
for idx, ib in enumerate(inbounds, 1):
    itag = ib.get('tag', '')
    otag = tag_map.get(itag, '')
    ob = outbounds.get(otag, {})
    s = ob.get('settings', {})
    ss = ib.get('streamSettings', {})
    transport = ss.get('method') or ss.get('network', '?')
    dest = f"{s.get('address', '?')}:{s.get('port', '?')} ({ob.get('protocol', '?')})"
    print(f"  {idx}) 端口: {ib.get('port')} ({transport}) | 标签: {itag} -> 落地: {dest}")
PY

  printf '请输入要删除的规则序号（直接回车取消）: '
  IFS= read -r DEL_IDX || DEL_IDX=''
  DEL_IDX="$(trim "$DEL_IDX")"
  [ -n "$DEL_IDX" ] || { info '已取消删除'; exit 0; }

  cp -a "$CONFIG_FILE" "${CONFIG_FILE}.bak"
  python3 - "$CONFIG_FILE" "$DEL_IDX" <<'PY'
import json, sys

cfg_path, idx_str = sys.argv[1], sys.argv[2]
if not idx_str.isdigit():
    sys.exit('序号必须是正整数')
idx = int(idx_str) - 1

with open(cfg_path, 'r', encoding='utf-8') as f:
    cfg = json.load(f)

inbounds = cfg.get('inbounds', [])
if idx < 0 or idx >= len(inbounds):
    sys.exit('序号超出范围')
if len(inbounds) <= 1:
    sys.exit('仅剩最后一个节点，如需彻底清空请使用 --uninstall')

target_ib = inbounds.pop(idx)
itag = target_ib.get('tag')
rules = (cfg.get('routing') or {}).get('rules', [])
new_rules = []
removed_otags = set()

for r in rules:
    itags = r.get('inboundTag', [])
    if itag in itags:
        itags = [t for t in itags if t != itag]
        if not itags:
            removed_otags.add(r.get('outboundTag'))
            continue
        r['inboundTag'] = itags
    new_rules.append(r)

still_used_otags = {r.get('outboundTag') for r in new_rules}
cfg['inbounds'] = inbounds
cfg.setdefault('routing', {})['rules'] = new_rules
cfg['outbounds'] = [
    o for o in cfg.get('outbounds', [])
    if o.get('tag') not in (removed_otags - still_used_otags)
]

with open(cfg_path, 'w', encoding='utf-8') as f:
    json.dump(cfg, f, indent=2, ensure_ascii=False)
print(f"已移除入站规则: {itag} (端口 {target_ib.get('port')})")
PY

  restart_xray
  info 'Xray 已重载配置（备份保存在 /usr/local/etc/xray/config.json.bak）'
}

uninstall_all() {
  [ "$(id -u)" -eq 0 ] || die '请使用 root 运行：bash relay-multi.sh --uninstall'
  if [ "${1:-}" != '--yes' ]; then
    printf '确认卸载中转机 Xray 并删除所有配置、证书与客户端链接文件？[y/N]: '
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
    printf '%s\n' '用法：sh xray-relay-multi.sh [--info|--del|--uninstall [--yes]]' '不带参数时交互式增量添加一条 WS+TLS 到落地机规则。'
    exit 0
    ;;
  --info|info) show_info; exit 0 ;;
  --del|del|--remove|remove) delete_node; exit 0 ;;
  --uninstall|uninstall) uninstall_all "${2:-}"; exit 0 ;;
  '') : ;;
  *) die "未知参数：$1（支持：--info、--del、--uninstall）" ;;
esac

[ "$(id -u)" -eq 0 ] || die '请使用 root 运行：bash relay-multi.sh'
HOME="${HOME:-/root}"
export HOME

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
  apt-get install -y ca-certificates curl unzip openssl iproute2 netcat-openbsd cron python3
else
  apk add --no-cache ca-certificates curl unzip openssl iproute2 netcat-openbsd cronie cronie-openrc python3
fi

if [ ! -x "$XRAY_BIN" ]; then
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
fi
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

if [ -f "$CONFIG_FILE" ]; then
  info "检测到已有配置文件 $CONFIG_FILE，本次将以【增量追加模式】添加 WS+TLS 节点（原有节点保持不变）"
fi

while true; do
  ask_default '节点备注名称（仅字母/数字/短横线，用于区分不同落地机）' 'Hinet-SS2022'
  NODE_NAME="$REPLY"
  case "$NODE_NAME" in
    *[!A-Za-z0-9_-]*)
      warn '备注名称只能包含字母、数字、下划线或短横线，请重新输入'
      ;;
    *)
      break
      ;;
  esac
done

while true; do
  ask_required '中转机域名（指向当前中转机 IP 且在 Cloudflare 开启橙色云朵代理的子域名）'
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
  ask_default '中转机 WS+TLS 监听端口（Cloudflare 支持 443、2053、2083、2087、2096、8443）' "$DEFAULT_CF_PORT"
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
  ask_default 'Cloudflare 优选 IP 或优选域名（如 edge.mouwei.dpdns.org，直接回车跳过）' 'edge.mouwei.dpdns.org'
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

printf '\n请选择本次要对接的落地机协议类型：\n'
printf '  1) Shadowsocks-2022（SS-2022 落地机）\n'
printf '  2) VLESS + REALITY（REALITY 落地机）\n'
while true; do
  ask_default '输入序号 1 或 2' '1'
  case "$REPLY" in
    1) LANDING_PROTO='shadowsocks'; break ;;
    2) LANDING_PROTO='vless'; break ;;
    *) warn '请输入 1 或 2' ;;
  esac
done

while true; do
  while true; do
    ask_required '落地机真实公网 IP 或直连域名（不能填 Cloudflare 优选 IP）'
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
    ask_required '落地机监听端口'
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

SS_METHOD=''
SS_PASSWORD=''
LANDING_UUID=''
LANDING_PASSWORD=''
LANDING_SHORT_ID=''
LANDING_SNI=''

if [ "$LANDING_PROTO" = 'shadowsocks' ]; then
  printf '\n请选择落地机 SS-2022 加密方式：\n'
  printf '  1) 2022-blake3-aes-128-gcm（16字节密钥，最常用）\n'
  printf '  2) 2022-blake3-aes-256-gcm（32字节密钥）\n'
  printf '  3) 2022-blake3-chacha20-poly1305（32字节密钥）\n'
  while true; do
    ask_default '输入序号 1-3 或完整加密名称' '1'
    case "$REPLY" in
      1|2022-blake3-aes-128-gcm) SS_METHOD='2022-blake3-aes-128-gcm'; break ;;
      2|2022-blake3-aes-256-gcm) SS_METHOD='2022-blake3-aes-256-gcm'; break ;;
      3|2022-blake3-chacha20-poly1305) SS_METHOD='2022-blake3-chacha20-poly1305'; break ;;
      aes-128-gcm|aes-256-gcm|chacha20-ietf-poly1305|chacha20-poly1305|xchacha20-ietf-poly1305|xchacha20-poly1305)
        SS_METHOD="$REPLY"; break ;;
      *) warn '不支持的加密方式，请输入 1、2、3 或有效的 Shadowsocks 加密名称' ;;
    esac
  done

  while true; do
    ask_required '落地机 SS-2022 密钥（Base64 密码，多用户模式请填 服务端密钥:用户密钥）'
    SS_PASSWORD="$REPLY"
    case "$SS_PASSWORD" in
      *\"*|*\\*) warn '密钥包含非法引号或反斜杠，请检查后重新输入' ;;
      *) break ;;
    esac
  done
else
  while true; do
    ask_required '落地机 UUID'
    LANDING_UUID="$REPLY"
    valid_uuid "$LANDING_UUID" && break
    warn '落地机 UUID 格式不正确，请重新输入'
  done
  while true; do
    ask_required '落地机 REALITY Password（公钥）'
    LANDING_PASSWORD="$REPLY"
    case "$LANDING_PASSWORD" in
      *[!A-Za-z0-9_+/=-]*) warn 'REALITY Password 格式不正确，请重新输入' ;;
      *) break ;;
    esac
  done
  while true; do
    ask_required '落地机 REALITY Short ID'
    LANDING_SHORT_ID="$REPLY"
    valid_short_id "$LANDING_SHORT_ID" && break
    warn 'Short ID 格式不正确，请重新输入'
  done
  while true; do
    ask_required '落地机 REALITY SNI'
    LANDING_SNI="$REPLY"
    valid_domain "$LANDING_SNI" && break
    warn 'REALITY SNI 格式不正确，请重新输入'
  done
fi

TLS_DOMAIN_DIR="$TLS_BASE_DIR/$RELAY_DOMAIN"
CERT_FILE="$TLS_DOMAIN_DIR/fullchain.pem"
KEY_FILE="$TLS_DOMAIN_DIR/privkey.pem"

# 确保 cron 正在运行以自动续期 acme.sh 证书
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  systemctl enable --now cron >/dev/null 2>&1 || systemctl enable --now crond >/dev/null 2>&1 || die 'cron 服务启动失败'
elif command -v rc-service >/dev/null 2>&1 && command -v rc-update >/dev/null 2>&1; then
  if [ "$PKG" = 'apt' ]; then CRON_SERVICE='cron'; else CRON_SERVICE='crond'; fi
  rc-update add "$CRON_SERVICE" default >/dev/null 2>&1 || true
  rc-service "$CRON_SERVICE" start >/dev/null 2>&1 || die 'cron 服务启动失败'
fi

NEED_CERT=1
if [ -f "$CERT_FILE" ] && [ -f "$KEY_FILE" ] && openssl x509 -in "$CERT_FILE" -noout -checkend 259200 >/dev/null 2>&1; then
  info "检测到 $RELAY_DOMAIN 的本地有效 TLS 证书，直接复用"
  NEED_CERT=0
elif [ -f "$TLS_BASE_DIR/fullchain.pem" ] && [ -f "$TLS_BASE_DIR/privkey.pem" ] && openssl x509 -in "$TLS_BASE_DIR/fullchain.pem" -noout -checkend 259200 >/dev/null 2>&1; then
  if openssl x509 -in "$TLS_BASE_DIR/fullchain.pem" -noout -text 2>/dev/null | grep -Fq "DNS:$RELAY_DOMAIN"; then
    CERT_FILE="$TLS_BASE_DIR/fullchain.pem"
    KEY_FILE="$TLS_BASE_DIR/privkey.pem"
    info "检测到 $RELAY_DOMAIN 的本地有效 TLS 证书，直接复用"
    NEED_CERT=0
  fi
fi

ACME="$HOME/.acme.sh/acme.sh"
if [ "$NEED_CERT" -eq 1 ]; then
  ask_hidden 'Cloudflare API Token（需 Zone:DNS:Edit + Zone:Zone:Read，输入时无回显）'
  CF_TOKEN="$REPLY"
  ask_optional 'ACME 联系邮箱（可直接回车跳过）'
  ACME_EMAIL="$REPLY"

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

  CURRENT_CRON="$(crontab -l 2>/dev/null || true)"
  if ! printf '%s\n' "$CURRENT_CRON" | grep -Fq "$ACME --cron"; then
    {
      [ -z "$CURRENT_CRON" ] || printf '%s\n' "$CURRENT_CRON"
      printf '17 3 * * * %s --cron --home %s/.acme.sh >/dev/null 2>&1\n' "$ACME" "$HOME"
    } | crontab - || die '无法写入 acme.sh 自动续期 cron 任务'
  fi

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

  mkdir -p "$CONFIG_DIR" "$TLS_DOMAIN_DIR" /var/log/xray
  chmod 0700 "$CONFIG_DIR" "$TLS_BASE_DIR" "$TLS_DOMAIN_DIR"
  "$ACME" --install-cert -d "$RELAY_DOMAIN" --ecc \
    --key-file "$KEY_FILE" \
    --fullchain-file "$CERT_FILE"
  chmod 0600 "$KEY_FILE" "$CERT_FILE"
  openssl x509 -in "$CERT_FILE" -noout -checkend 86400 >/dev/null || die 'TLS 证书无效或将在 24 小时内过期'
fi

LISTEN_ADDR='0.0.0.0'
[ -f /proc/net/if_inet6 ] && LISTEN_ADDR='::'

RELAY_UUID="$("$XRAY_BIN" uuid)"
WS_PATH="/$(openssl rand -hex 16)"

mkdir -p "$CONFIG_DIR" /var/log/xray
chmod 0700 "$CONFIG_DIR"
[ ! -f "$CONFIG_FILE" ] || cp -a "$CONFIG_FILE" "${CONFIG_FILE}.bak"

TAG_SUFFIX="${NODE_NAME}-${RELAY_PORT}"
IN_TAG="relay-ws-in-${TAG_SUFFIX}"
OUT_TAG="landing-out-${TAG_SUFFIX}"

python3 - "$CONFIG_FILE" "$LISTEN_ADDR" "$RELAY_PORT" "$RELAY_UUID" "$RELAY_DOMAIN" "$WS_PATH" "$CERT_FILE" "$KEY_FILE" "$IN_TAG" "$OUT_TAG" "$LANDING_PROTO" "$LANDING_ADDR" "$LANDING_PORT" "$SS_METHOD" "$SS_PASSWORD" "$LANDING_UUID" "$LANDING_PASSWORD" "$LANDING_SHORT_ID" "$LANDING_SNI" <<'PY'
import json, os, sys

(
    cfg_path, listen_addr, relay_port, relay_uuid, relay_domain,
    ws_path, cert_file, key_file, in_tag, out_tag, landing_proto,
    landing_addr, landing_port, ss_method, ss_password,
    landing_uuid, landing_password, landing_short_id, landing_sni
) = sys.argv[1:]

if os.path.exists(cfg_path):
    with open(cfg_path, 'r', encoding='utf-8') as f:
        cfg = json.load(f)
else:
    cfg = {
        "log": {"loglevel": "warning"},
        "inbounds": [],
        "outbounds": [],
        "routing": {"rules": []}
    }

if not isinstance(cfg.get("inbounds"), list):
    cfg["inbounds"] = []
if not isinstance(cfg.get("outbounds"), list):
    cfg["outbounds"] = []
if not isinstance(cfg.get("routing"), dict):
    cfg["routing"] = {"rules": []}
if not isinstance(cfg["routing"].get("rules"), list):
    cfg["routing"]["rules"] = []

for ib in cfg["inbounds"]:
    if int(ib.get("port", -1)) == int(relay_port):
        sys.exit(f"配置中已存在端口 {relay_port}")
    if ib.get("tag") == in_tag:
        sys.exit(f"配置中已存在入站标签 {in_tag}")

new_inbound = {
    "tag": in_tag,
    "listen": listen_addr,
    "port": int(relay_port),
    "protocol": "vless",
    "settings": {
        "users": [
            {"id": relay_uuid}
        ],
        "decryption": "none"
    },
    "streamSettings": {
        "method": "websocket",
        "security": "tls",
        "tlsSettings": {
            "alpn": ["http/1.1"],
            "minVersion": "1.2",
            "maxVersion": "1.3",
            "rejectUnknownSni": False,
            "certificates": [
                {
                    "certificateFile": cert_file,
                    "keyFile": key_file
                }
            ]
        },
        "wsSettings": {
            "path": ws_path,
            "host": relay_domain,
            "heartbeatPeriod": 30
        }
    },
    "sniffing": {
        "enabled": True,
        "destOverride": ["http", "tls", "quic"],
        "routeOnly": True
    }
}

if landing_proto == "shadowsocks":
    new_outbound = {
        "tag": out_tag,
        "protocol": "shadowsocks",
        "settings": {
            "address": landing_addr,
            "port": int(landing_port),
            "method": ss_method,
            "password": ss_password
        }
    }
else:
    new_outbound = {
        "tag": out_tag,
        "protocol": "vless",
        "settings": {
            "address": landing_addr,
            "port": int(landing_port),
            "id": landing_uuid,
            "encryption": "none",
            "flow": "xtls-rprx-vision"
        },
        "streamSettings": {
            "method": "raw",
            "security": "reality",
            "realitySettings": {
                "serverName": landing_sni,
                "fingerprint": "chrome",
                "password": landing_password,
                "shortId": landing_short_id,
                "spiderX": "/"
            }
        }
    }

new_rule = {
    "type": "field",
    "inboundTag": [in_tag],
    "outboundTag": out_tag
}

cfg["inbounds"].append(new_inbound)
cfg["outbounds"].append(new_outbound)
cfg["routing"]["rules"].insert(0, new_rule)

with open(cfg_path, 'w', encoding='utf-8') as f:
    json.dump(cfg, f, indent=2, ensure_ascii=False)
PY
chmod 0600 "$CONFIG_FILE"

if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  if [ ! -f /etc/systemd/system/xray.service ]; then
    cat > /etc/systemd/system/xray.service <<'UNIT'
[Unit]
Description=Xray Core (Multi-Landing WS Relay)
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
  fi
elif command -v rc-service >/dev/null 2>&1; then
  if [ ! -f /etc/init.d/xray ]; then
    cat > /etc/init.d/xray <<'UNIT'
#!/sbin/openrc-run
description="Xray Core (Multi-Landing WS Relay)"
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
  fi
else
  die '未检测到 systemd 或 OpenRC，无法安装开机服务'
fi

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

info '检查 Xray 配置并重启服务'
restart_xray

if [ -x "$ACME" ] && [ -d "$HOME/.acme.sh/${RELAY_DOMAIN}_ecc" ]; then
  "$ACME" --install-cert -d "$RELAY_DOMAIN" --ecc \
    --key-file "$KEY_FILE" \
    --fullchain-file "$CERT_FILE" \
    --reloadcmd "$RELOAD_HOOK" >/dev/null 2>&1 || true
  chmod 0600 "$KEY_FILE" "$CERT_FILE"
fi

sleep 1
port_in_use "$RELAY_PORT" || die "Xray 未监听 TCP $RELAY_PORT；可从 ${CONFIG_FILE}.bak 恢复"

ENCODED_PATH="$(printf '%s' "$WS_PATH" | sed 's#/#%2F#g')"
VLESS_URI="vless://${RELAY_UUID}@${RELAY_DOMAIN}:${RELAY_PORT}?encryption=none&security=tls&sni=${RELAY_DOMAIN}&type=ws&host=${RELAY_DOMAIN}&path=${ENCODED_PATH}&alpn=http%2F1.1&fp=chrome#Relay-WS-${NODE_NAME}"
PREF_URI=''
if [ -n "$PREF_ADDR" ]; then
  PREF_URI_HOST="$(format_uri_host "$PREF_ADDR")"
  PREF_URI="vless://${RELAY_UUID}@${PREF_URI_HOST}:${RELAY_PORT}?encryption=none&security=tls&sni=${RELAY_DOMAIN}&type=ws&host=${RELAY_DOMAIN}&path=${ENCODED_PATH}&alpn=http%2F1.1&fp=chrome#Relay-WS-OPT-${NODE_NAME}"
fi

{
  printf '=== 节点: %s (WS+TLS 端口 %s -> %s:%s) ===\n' "$NODE_NAME" "$RELAY_PORT" "$LANDING_ADDR" "$LANDING_PORT"
  printf '默认域名链接:\n%s\n' "$VLESS_URI"
  if [ -n "$PREF_URI" ]; then
    printf '优选 IP 链接:\n%s\n' "$PREF_URI"
  fi
  printf '\n'
} >> "$CLIENT_FILE"
chmod 0600 "$CLIENT_FILE"

printf '\n==============================================\n'
printf 'WS+TLS 优选 IP 中转节点添加完成：%s\n' "$NODE_NAME"
printf '中转入站: %s TCP %s (VLESS + WS + TLS)\n' "$LISTEN_ADDR" "$RELAY_PORT"
printf '绑定域名: %s | WS Path: %s\n' "$RELAY_DOMAIN" "$WS_PATH"
printf '落地出站: %s:%s (%s)\n' "$LANDING_ADDR" "$LANDING_PORT" "$LANDING_PROTO"
printf '\n默认分享链接：\n%s\n' "$VLESS_URI"
if [ -n "$PREF_URI" ]; then
  printf '\n优选 IP 专用分享链接（直接导入客户端）：\n%s\n' "$PREF_URI"
fi
printf '\nCloudflare 必查设置：\n'
printf '  1. %s 的 A 记录必须指向本中转机 IP 并开启【橙色云朵代理】\n' "$RELAY_DOMAIN"
printf '  2. 优选域名（如 %s）必须保持【灰色云朵仅 DNS】\n' "${PREF_ADDR:-edge.mouwei.dpdns.org}"
printf '  3. SSL/TLS 设为 Full (strict)，网络中开启 WebSockets\n'
printf '\n所有历史与新增链接已保存至: %s\n' "$CLIENT_FILE"
printf '管理命令：查看所有链接 bash relay-multi.sh --info | 删除规则 bash relay-multi.sh --del\n'
printf '服务状态: %s\n' "$(service_status)"
printf '==============================================\n'

