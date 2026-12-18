#!/bin/sh
# Jiedian Manager 1.5.45: standalone SS-2022 landing role.
set -eu
umask 077
APP_DIR=/etc/jiedian-chain
CONFIG_FILE=$APP_DIR/ss2022-landing.json
SERVICE_NAME=jiedian-ss2022-landing
SERVICE_FILE=/etc/systemd/system/$SERVICE_NAME.service
SB_BIN=
msg(){ printf '%s\n' "$*"; }
fail(){ printf '[错误] %s\n' "$*" >&2; exit 1; }
usage(){ cat <<'HELP'
Jiedian SS-2022 独立落地部署
  sh deploy_ss2022_landing.sh --init       安装/配置独立 SS-2022 落地服务
  sh deploy_ss2022_landing.sh --status     查看服务状态
  sh deploy_ss2022_landing.sh --self-test  静态自检，不修改系统
不会覆盖 /etc/sing-box/config.json 或 Jiedian Manager 已有节点。
支持 Debian/Ubuntu + systemd；默认同时监听 IPv4 TCP/UDP。
HELP
}
root(){ [ "$(id -u)" -eq 0 ] || fail '请使用 root 运行。'; }
valid_port(){ case "$1" in ''|*[!0-9]*) return 1;; esac; [ "$1" -ge 1 ] && [ "$1" -le 65535 ]; }
get_version(){ "$1" version 2>/dev/null | sed -n '1{s/.*version[[:space:]]*v\{0,1\}\([0-9][0-9.]*\).*/\1/p;}'; }
version_ge_113(){ awk -v v="$1" 'BEGIN{n=split(v,a,"."); if(n<2)exit 1; if(a[1]+0>1 || (a[1]+0==1 && a[2]+0>=13))exit 0; exit 1}'; }
install_deps(){
 [ -r /etc/os-release ] || fail '无法识别操作系统。'; . /etc/os-release
 case "${ID:-}" in debian|ubuntu) ;; *) fail '该独立 SS-2022 部署脚本支持 Debian/Ubuntu。';; esac
 command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ] || fail '需要 systemd。'
 missing=0; for c in curl jq openssl tar python3 ss sha256sum; do command -v "$c" >/dev/null 2>&1 || missing=1; done
 if [ "$missing" -eq 1 ]; then export DEBIAN_FRONTEND=noninteractive; apt-get update -qq; apt-get install -y curl jq openssl tar python3 iproute2 coreutils ca-certificates; fi
}
resolve_binary(){
 for c in /usr/local/libexec/sb-manager/sing-box /usr/local/bin/sing-box /usr/bin/sing-box; do
  if [ -x "$c" ]; then v=$(get_version "$c" || true); if [ -n "$v" ] && version_ge_113 "$v"; then SB_BIN=$c; return 0; fi; fi
 done
 msg '下载 sing-box 官方稳定版并校验 SHA-256…'
 t=$(mktemp -d); trap 'rm -rf "${t:-}"' EXIT HUP INT TERM
 rel=$(curl -fsSL --retry 2 --proto '=https' --connect-timeout 10 --max-time 45 https://api.github.com/repos/SagerNet/sing-box/releases/latest) || fail '读取 sing-box 官方 Release 失败。'
 tag=$(printf '%s' "$rel" | jq -er 'select(.draft==false and .prerelease==false) | .tag_name | select(test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))') || fail 'Release 标签格式异常。'
 ver=${tag#v}; case "$(uname -m)" in x86_64) arch=amd64;; aarch64|arm64) arch=arm64;; *) fail "不支持的 CPU 架构：$(uname -m)";; esac
 asset="sing-box-$ver-linux-$arch.tar.gz"; url="https://github.com/SagerNet/sing-box/releases/download/$tag/$asset"
 digest=$(printf '%s' "$rel" | jq -er --arg n "$asset" --arg u "$url" '[.assets[]|select(.name==$n and .browser_download_url==$u)][0].digest|select(test("^sha256:[0-9a-f]{64}$"))|sub("^sha256:";"")') || fail '官方 Release 未提供匹配 SHA-256。'
 curl -fsSL --retry 2 --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 180 "$url" -o "$t/$asset" || fail '下载 sing-box 失败。'
 [ "$(sha256sum "$t/$asset" | awk '{print $1}')" = "$digest" ] || fail 'sing-box SHA-256 校验失败。'
 tar -xzf "$t/$asset" -C "$t" "sing-box-$ver-linux-$arch/sing-box" || fail '解压 sing-box 失败。'
 install -d -m 0755 /usr/local/libexec/jiedian-chain; install -m 0755 "$t/sing-box-$ver-linux-$arch/sing-box" /usr/local/libexec/jiedian-chain/sing-box
 SB_BIN=/usr/local/libexec/jiedian-chain/sing-box
}
init(){
 root; install_deps; resolve_binary; install -d -m 0750 "$APP_DIR"
 PORT=$(python3 - <<'PYPORT'
import secrets,socket
for _ in range(100):
 p=secrets.randbelow(30000)+20000
 s=socket.socket();
 try: s.bind(('0.0.0.0',p)); s.close(); print(p); break
 except OSError: s.close()
else: raise SystemExit('找不到可用端口')
PYPORT
 ) || fail '无法分配空闲端口。'
 PASS=$(openssl rand -base64 16 | tr -d '\n')
 LISTEN=0.0.0.0
 python3 - "$CONFIG_FILE" "$PORT" "$PASS" "$LISTEN" <<'PYCFG'
import json,sys
path,port,password,listen=sys.argv[1:]
cfg={"log":{"level":"warn"},"inbounds":[{"type":"shadowsocks","tag":"ss2022-landing-in","listen":listen,"listen_port":int(port),"method":"2022-blake3-aes-128-gcm","password":password}],"outbounds":[{"type":"direct","tag":"direct"}]}
with open(path+'.new','w') as f: json.dump(cfg,f,indent=2); f.write('\n')
PYCFG
 chmod 0600 "$CONFIG_FILE.new"; "$SB_BIN" check -c "$CONFIG_FILE.new" >/dev/null || fail 'sing-box 配置校验失败；原配置未覆盖。'; [ ! -f "$CONFIG_FILE" ] || cp -a "$CONFIG_FILE" "$CONFIG_FILE.bak"; mv -f "$CONFIG_FILE.new" "$CONFIG_FILE"
 cat > "$SERVICE_FILE" <<UNIT
[Unit]
Description=Jiedian SS-2022 standalone landing
After=network-online.target
Wants=network-online.target
[Service]
Type=simple
ExecStart=$SB_BIN run -c $CONFIG_FILE
Restart=on-failure
RestartSec=3
LimitNOFILE=1048576
NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true
ProtectSystem=strict
ReadWritePaths=$APP_DIR
[Install]
WantedBy=multi-user.target
UNIT
 systemctl daemon-reload; systemctl enable --now "$SERVICE_NAME" || fail 'SS-2022 服务启动失败；请检查 journalctl。'
 if command -v ufw >/dev/null 2>&1 && ufw status 2>/dev/null | grep -q 'Status: active'; then ufw allow "$PORT/tcp" >/dev/null; ufw allow "$PORT/udp" >/dev/null; fi
 IP=$(curl -4 -fsS --connect-timeout 4 --max-time 8 https://api.ipify.org 2>/dev/null || printf '填写服务器公网IP')
 URI=$(python3 - "$IP" "$PORT" "$PASS" <<'PYURI'
import base64,sys,urllib.parse
host,port,password=sys.argv[1:]
method='2022-blake3-aes-128-gcm'
user=base64.urlsafe_b64encode((method+':'+password).encode()).decode().rstrip('=')
print(f'ss://{user}@{host}:{port}#Jiedian-SS2022-Landing')
PYURI
 )
 { printf 'LANDING_SERVER=%s\nLANDING_PORT=%s\nLANDING_METHOD=2022-blake3-aes-128-gcm\nLANDING_PASSWORD=%s\n' "$IP" "$PORT" "$PASS"; printf 'SHARE_URI=%s\n' "$URI"; } > /root/jiedian-ss2022-landing-info.txt
 chmod 0600 /root/jiedian-ss2022-landing-info.txt
 msg 'SS-2022 独立落地部署完成。'; msg "地址：$IP"; msg "端口：$PORT TCP/UDP"; msg "密码：$PASS"; msg "配置：$CONFIG_FILE"; msg '分享链接：'; msg "$URI"; msg '安全组需放行该端口 TCP + UDP；密钥文件仅 root 可读。'
}
status(){ root; systemctl --no-pager --full status "$SERVICE_NAME" 2>&1 | sed -n '1,18p' || true; ss -lntup 2>/dev/null | grep -E "sing-box|LISTEN" | head -n 20 || true; }
self_test(){
 sh -n "$0"; grep -q '2022-blake3-aes-128-gcm' "$0"; grep -q 'ProtectSystem=strict' "$0"; grep -q 'SHA-256' "$0"; printf 'PASS: SS-2022 landing script syntax and safety markers.\n'
}
case "${1:-}" in --help|-h) usage;; --init) init;; --status) status;; --self-test) self_test;; *) usage; exit 2;; esac
