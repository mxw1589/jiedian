"use strict";
const RAW_URL="https://raw.githubusercontent.com/mxw1589/jiedian/main/sb-manager-debian-alpine.sh?v=1.5.0-installer-fix-20261129";
const EXPECTED_VERSION="1.5.0";
const EXPECTED_SHA256="9fd8e7b165d494c017c5e26f26443e122fa3bce127605a6b0edc75dd0c08729b";
const UNINSTALL_COMMAND="/usr/local/sbin/sb-manager uninstall";
const $=id=>document.getElementById(id);
let protocolPolicy="preserve";
let nodeIpMode="dual";
const ids=["pAnytls","pWs","pArgo","pSS2022","pReality","pNaive","pAnyReality","pSnell","argoServer","argoHost","argoTunnelName","argoToken","directWsHost","wsServer","shareWsAddress","nodePrefix","originIPv4","originIPv6","realitySni","tlsDomain","portAnytls","portWs","portArgo","portSS2022","portReality","portNaive","portAnyReality","portSnell","snellMode"];
const v=id=>$(id).value.trim();
const tunnelName=()=>v("argoTunnelName").replace(/ {2,}/g," ");
const protocolLabels={anytls:"AnyTLS",ws_tls:"直连 WS TLS",ws_argo:"Argo WS TLS",ss2022:"Shadowsocks 2022",vless_reality:"VLESS + Reality",naive:"NaiveProxy",anytls_reality:"AnyTLS + Reality",snell_v6:"Snell v6"};
const selectedNames=p=>Object.entries(protocolLabels).filter(([key])=>p[key]).map(([,label])=>label).join("、");
function selected(){return {anytls:$("pAnytls").checked,ws_tls:$("pWs").checked,ws_argo:$("pArgo").checked,ss2022:$("pSS2022").checked,vless_reality:$("pReality").checked,naive:$("pNaive").checked,anytls_reality:$("pAnyReality").checked,snell_v6:$("pSnell").checked};}
function needsCert(p){return p.anytls||p.naive||p.ws_tls;}
function needsOrigin(p){return p.anytls||p.vless_reality||p.naive||p.anytls_reality||p.ss2022||p.snell_v6;}
function sharesWsAddress(p){return p.ws_tls&&p.ws_argo&&$("shareWsAddress").checked;}
function b64(s){return btoa(unescape(encodeURIComponent(s)));}
function cfgFromForm(){
  const p=selected(),certNeeded=needsCert(p);
  const certMode=certNeeded?"http01":"none";
  const tlsDomain=certNeeded?v("tlsDomain"):"";
  const argoHost=p.ws_argo?v("argoHost"):"";
  const wsHost=p.ws_tls?v("directWsHost"):"";
  const wsServer=p.ws_tls?v("wsServer"):"";
  return {
    schema:11,protocol_policy:protocolPolicy,node_ip_mode:nodeIpMode,protocols:p,argo_host:argoHost,argo_server:p.ws_argo?(sharesWsAddress(p)?wsServer:v("argoServer")):"",
    argo_tunnel_name:p.ws_argo?tunnelName():"",
    argo_token:p.ws_argo?v("argoToken"):"",
    origin_ipv4:needsOrigin(p)?v("originIPv4"):"",
    origin_ipv6:needsOrigin(p)?v("originIPv6"):"",
    ws_server:wsServer,tls_domain:tlsDomain,ws_host:wsHost,
    reality_sni:(p.vless_reality||p.anytls_reality)?(v("realitySni")||"www.bing.com"):"",
    node_prefix:v("nodePrefix"),snell_v6_mode:p.snell_v6?v("snellMode"):"default",
    ports:{snell_v6:p.snell_v6?v("portSnell"):"",anytls:p.anytls?v("portAnytls"):"",ws_tls:p.ws_tls?v("portWs"):"",ws_argo:p.ws_argo?v("portArgo"):"",ss2022:p.ss2022?v("portSS2022"):"",vless_reality:p.vless_reality?v("portReality"):"",naive:p.naive?v("portNaive"):"",anytls_reality:p.anytls_reality?v("portAnyReality"):""},
    cert_mode:certMode,cf_zone_name:"",cf_zone_id:"",cf_email:"",cf_token:""
  };
}
const domainRe=/^(?=.{1,253}$)(?:[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?\.)+[A-Za-z]{2,63}$/;
function isIPv4(s){const a=s.split(".");return a.length===4&&a.every(x=>/^\d{1,3}$/.test(x)&&+x<=255);}
function isIPv6(s){try{return s.includes(":")&&/^[0-9a-f:.]+$/i.test(s)&&new URL(`http://[${s}]/`).hostname.startsWith("[");}catch{return false;}}
function isAddress(value){return domainRe.test(value)||isIPv4(value)||isIPv6(value);}
function validOptionalWsAddress(value){return !value||value==="-"||isAddress(value);}
const historyKey="jiedian.address-history.v1";
const historyFields={
  argoHost:"historyTunnelDomain",wsServer:"historyPreferredAddress",argoServer:"historyPreferredAddress",
  directWsHost:"historyWsHost",tlsDomain:"historyTlsDomain",
  originIPv4:"historyOriginIPv4",originIPv6:"historyOriginIPv6",realitySni:"historyRealitySni"
};
const historyValidators={
  historyTunnelDomain:value=>domainRe.test(value),historyPreferredAddress:isAddress,
  historyWsHost:value=>domainRe.test(value),historyTlsDomain:value=>domainRe.test(value),
  historyOriginIPv4:value=>domainRe.test(value)||isIPv4(value),
  historyOriginIPv6:isIPv6,historyRealitySni:value=>domainRe.test(value)
};
let addressHistory=readAddressHistory();
function readAddressHistory(){
  let saved;
  try{saved=JSON.parse(localStorage.getItem(historyKey)||"{}");}catch{saved={};}
  return Object.fromEntries(Object.entries(historyValidators).map(([listId,valid])=>{
    const values=saved?.[listId];
    return [listId,Array.isArray(values)?[...new Set(values.filter(value=>typeof value==="string"&&valid(value)))].slice(0,8):[]];
  }));
}
function refreshHistory(listId){
  $(listId).replaceChildren(...addressHistory[listId].map(value=>{
    const option=document.createElement("option");
    option.value=value;
    return option;
  }));
}
function rememberAddress(id){
  if(!Object.prototype.hasOwnProperty.call(historyFields,id)||$(id).disabled)return;
  const listId=historyFields[id],value=v(id);
  if(!historyValidators[listId](value))return;
  addressHistory[listId]=[value,...addressHistory[listId].filter(previous=>previous!==value)].slice(0,8);
  refreshHistory(listId);
  try{localStorage.setItem(historyKey,JSON.stringify(addressHistory));}
  catch{$("historyStatus").textContent="此浏览器禁止本地存储，本次历史仅在当前页面有效。";}
}
function validate(c){
  const p=c.protocols;
  if(!["preserve","replace"].includes(c.protocol_policy))throw Error("请选择旧协议处理方式。");
  if(!["dual","ipv4","ipv6"].includes(c.node_ip_mode))throw Error("请选择节点 IP 类型。");
  if(!Object.values(p).some(Boolean))throw Error("请至少勾选一种协议。");
  if(p.snell_v6&&!(["default","unshaped"].includes(c.snell_v6_mode)))throw Error("Snell v6 模式只能选择 default 或 unshaped。");
  if(c.node_prefix&&!/^[\p{L}\p{N}._-]{1,20}$/u.test(c.node_prefix))throw Error("节点前缀最多 20 个字符，只允许中文、字母、数字、点、下划线和短横线，不要使用空格。");
  const activePorts=Object.entries(c.ports).filter(([k,x])=>p[k]&&x);
  for(const [k,x] of activePorts)if(!/^\d+$/.test(x)||+x<1024||+x>65535)throw Error("已启用协议的手动端口必须是 1024–65535 的整数。");
  const portNums=activePorts.map(([,x])=>+x);if(new Set(portNums).size!==portNums.length)throw Error("已启用协议的端口不能重复。");
  const endpointMatchesMode=(address,mode)=>!address||domainRe.test(address)||(isIPv4(address)?mode!=="ipv6":isIPv6(address)?mode!=="ipv4":true);
  if(p.ws_argo){
    if(!domainRe.test(c.argo_host))throw Error("请填写 Cloudflare Tunnel 公开应用路由绑定的完整域名，例如 tunnel.example.com。");
    if(c.argo_tunnel_name&&!/^[\p{L}\p{N} ._-]{1,64}$/u.test(c.argo_tunnel_name))throw Error("Tunnel 备注名最多 64 个字符，只允许中文、字母、数字、空格、点、下划线和短横线。");
    if(!c.argo_token||!/^eyJ[A-Za-z0-9+/=_-]{37,8191}$/.test(c.argo_token))throw Error("请填写完整的 Cloudflare Tunnel Token（通常以 eyJ 开头）。");
    if(!validOptionalWsAddress(c.argo_server))throw Error("Argo 优选地址格式无效；请填写域名、IPv4 或 IPv6（不要带端口）。");
    if(!endpointMatchesMode(c.argo_server,c.node_ip_mode))throw Error("Argo 优选 IP 与所选节点 IP 类型不匹配；请更换地址或调整节点 IP 类型。");
  }
  if(p.ws_tls){
    if(c.ws_host&&c.ws_host!=="-"&&!domainRe.test(c.ws_host))throw Error("直连 WS 的 HTTP Host 必须是有效域名，或填 - 恢复默认。");
    if(!validOptionalWsAddress(c.ws_server))throw Error("直连 WS 优选地址格式无效；请填写域名、IPv4 或 IPv6（不要带端口）。");
    if(!endpointMatchesMode(c.ws_server,c.node_ip_mode))throw Error("直连 WS 优选 IP 与所选节点 IP 类型不匹配；请更换地址或调整节点 IP 类型。");
  }
  if(p.vless_reality||p.anytls_reality){if(!domainRe.test(c.reality_sni))throw Error("Reality SNI 必须是有效域名；留空时默认 www.bing.com。");}
  if(needsOrigin(p)){
    if(c.origin_ipv4&&!isIPv4(c.origin_ipv4)&&!domainRe.test(c.origin_ipv4))throw Error("源站 IPv4 / 域名格式不正确。");
    if(c.origin_ipv6&&!isIPv6(c.origin_ipv6))throw Error("源站 IPv6 格式不正确。");
  }
  if(needsCert(p)){
    if(c.cert_mode!=="http01")throw Error("当前网页仅使用 HTTP-01 自动证书方式。");
    if(!domainRe.test(c.tls_domain)||/^(?:www\.)?(?:bing|microsoft)\.com$/i.test(c.tls_domain))throw Error("请填写指向 VPS 的 TLS 证书域名；不要填优选 IP、通配符或 Reality 示例域名。");
  }
  return c;
}
function oneCommandText(c){
  const encoded=b64(JSON.stringify(c));
  return `# 本次勾选：${selectedNames(c.protocols)}
# 旧协议处理：${c.protocol_policy==="preserve"?"保留以前的协议（未勾选旧协议继续保留）":"不保留以前的协议（仅保留本次勾选项）"}
# 节点 IP 类型：${c.node_ip_mode==="dual"?"IPv4 + IPv6 双栈":c.node_ip_mode==="ipv4"?"仅 IPv4":"仅 IPv6"}
# 安装会在 VPS 后台运行；SSH 断开不会中止安装。
if sh -eu <<'SB_LAUNCH'
[ "$(id -u)" -eq 0 ] || { echo '请以 root 用户执行此安装命令。'; exit 1; }
umask 077
command -v nohup >/dev/null 2>&1 || { echo '系统缺少 nohup，无法安全后台运行安装。'; exit 1; }
RUNNER="$(mktemp)"
LOG_DIR=/var/log/sb-manager-installer
install -d -m 0700 "$LOG_DIR"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)-$$"
LOG="$LOG_DIR/install-$STAMP.log"
STATUS="$LOG_DIR/install-$STAMP.exit"
RUNNER_STARTED=0
printf '%s\n' running > "$STATUS"
chmod 600 "$STATUS"
cleanup_launcher() {
  if [ "$RUNNER_STARTED" -eq 0 ]; then
    rm -f "$RUNNER"
    printf '%s\n' launcher-failed > "$STATUS"
  fi
}
trap cleanup_launcher EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

cat > "$RUNNER" <<'SB_INSTALL'
#!/bin/sh
set -eu
umask 077
EXPECTED_VERSION='${EXPECTED_VERSION}'
EXPECTED_SHA256='${EXPECTED_SHA256}'
RAW_URL='${RAW_URL}'
CFG="$(mktemp)"
SH="$(mktemp)"
MANAGER_DIR=/usr/local/sbin
MANAGER_PATH="$MANAGER_DIR/sb-manager"
MANAGER_TMP="$MANAGER_DIR/.sb-manager.new.$$"
MANAGER_BACKUP="$MANAGER_DIR/.sb-manager.backup.$$"
HAD_OLD=0
NEW_INSTALLED=0
INSTALL_OK=0
RUNNER_FILE="$RUNNER_FILE"
STATUS_FILE="$STATUS_FILE"
cleanup() {
  cleanup_rc=$?
  rm -f "$CFG" "$SH" "$MANAGER_TMP"
  if [ "$INSTALL_OK" -eq 1 ]; then
    if [ -n "$MANAGER_BACKUP" ]; then rm -f "$MANAGER_BACKUP"; fi
  elif [ "$NEW_INSTALLED" -eq 1 ]; then
    if [ "$HAD_OLD" -eq 1 ] && [ -f "$MANAGER_BACKUP" ]; then
      if mv -f "$MANAGER_BACKUP" "$MANAGER_PATH"; then
        MANAGER_BACKUP=""
        echo '已恢复旧版管理器。' >&2
      else
        echo "严重警告：旧管理器恢复失败；备份已保留在 $MANAGER_BACKUP" >&2
      fi
    else
      rm -f "$MANAGER_PATH"
    fi
  else
    # The original manager was never replaced; the backup copy is redundant.
    if [ -n "$MANAGER_BACKUP" ]; then rm -f "$MANAGER_BACKUP"; fi
  fi
  if [ -n "$STATUS_FILE" ]; then
    printf '%s\n' "$cleanup_rc" > "$STATUS_FILE"
    chmod 600 "$STATUS_FILE"
  fi
  if [ -n "$RUNNER_FILE" ]; then rm -f "$RUNNER_FILE"; fi
  return 0
}
trap cleanup EXIT
# This process is deliberately detached. Ignore SSH hangup so the install
# continues if the terminal or network connection closes.
trap '' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

printf '%s' '${encoded}' | base64 -d > "$CFG"
chmod 600 "$CFG"
if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
  if [ -f /etc/alpine-release ]; then apk add --no-cache curl
  elif [ -f /etc/debian_version ]; then apt-get update && DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l apt-get install -y curl
  else echo '需要 curl 或 wget 才能下载安装脚本。'; exit 1; fi
fi
fail_preflight() {
  echo "[安装预检失败] $1" >&2
  exit 1
}
require_marker() {
  marker=$1
  if ! grep -Fq -- "$marker" "$SH"; then
    fail_preflight "远端 Shell 缺少必要功能标记：$marker。请将同版本 sb-manager-debian-alpine.sh 上传到 GitHub main。"
  fi
}
if command -v curl >/dev/null 2>&1; then
  curl -fsSL --retry 2 --retry-delay 2 --connect-timeout 10 --max-time 180 "$RAW_URL" -o "$SH" ||
    fail_preflight "无法从 GitHub raw 下载管理脚本：$RAW_URL"
else
  wget -q -T 180 -O "$SH" "$RAW_URL" ||
    fail_preflight "无法从 GitHub raw 下载管理脚本：$RAW_URL"
fi
[ -s "$SH" ] || fail_preflight '下载的管理脚本为空。请检查 GitHub 文件路径和网络连接。'
if ! head -n 1 "$SH" | grep -qx '#!/bin/sh'; then
  fail_preflight '下载内容不是 POSIX Shell 脚本；可能拿到了 GitHub 错误页面或 HTML。'
fi
ACTUAL_VERSION=$(sed -n 's/^# PROJECT_VERSION=//p' "$SH" | head -n 1)
if [ "$ACTUAL_VERSION" != "$EXPECTED_VERSION" ]; then
  if [ -n "$ACTUAL_VERSION" ]; then ACTUAL_VERSION_DISPLAY=$ACTUAL_VERSION; else ACTUAL_VERSION_DISPLAY=未知版本; fi
  fail_preflight "版本不匹配：当前网页要求 $EXPECTED_VERSION，GitHub 返回 $ACTUAL_VERSION_DISPLAY。请先上传对应版本的 sb-manager-debian-alpine.sh，再刷新网页。"
fi
require_marker 'WEB_CONFIG_MODE=1'
require_marker 'WEB_CONFIG_SCHEMA=11'
require_marker 'WEB_PROTOCOL_POLICY=1'
require_marker 'WEB_NODE_IP_MODE=1'
require_marker 'WEB_SNELL_V6=1'
require_marker 'WEB_WS_PREFERENCES=1'
require_marker 'WEB_PORT_REUSE=1'
require_marker 'WEB_CERT_ROLLBACK=1'
require_marker 'WEB_SERVICE_MANAGER_DETECT=1'
require_marker 'WEB_SECURE_TMPFILES=1'
require_marker 'WEB_INSTALL_INTEGRITY=1'
require_marker 'WEB_CRON_OWNERSHIP=1'
require_marker 'WEB_ACME_CREDENTIAL_ROLLBACK=1'
require_marker 'WEB_MANAGER_LOCK=1'
require_marker 'WEB_OPENRC_RUNTIME_CHECK=1'
require_marker 'WEB_ACME_BOOTSTRAP_FALLBACK=1'
require_marker 'WEB_INSTALL_DIAGNOSTICS=1'
require_marker 'WEB_NAT64_DIAGNOSTICS=1'
require_marker 'WEB_HTTP01_521_DIAGNOSTICS=1'
require_marker 'WEB_NAIVE_IP_SNI_PROFILE=1'
require_marker 'WEB_NAIVE_H2_ALPN=1'
require_marker 'WEB_NAIVE_UOT_CLIENT=1'
require_marker 'WEB_NAIVE_DIAGNOSTICS=1'
if ! sh -n "$SH"; then
  fail_preflight 'Shell 语法检查失败；下载文件可能不完整或版本不正确。'
fi
if command -v sha256sum >/dev/null 2>&1; then
  ACTUAL_SHA256=$(sha256sum "$SH" | awk '{print $1}')
elif command -v busybox >/dev/null 2>&1; then
  ACTUAL_SHA256=$(busybox sha256sum "$SH" 2>/dev/null | awk '{print $1}')
else
  fail_preflight '系统缺少 SHA-256 校验工具；为避免安装未经校验的脚本，已停止。'
fi
if [ "$ACTUAL_SHA256" != "$EXPECTED_SHA256" ]; then
  echo "[安装预检失败] SHA-256 不匹配。" >&2
  echo "网页期望：$EXPECTED_SHA256" >&2
  echo "实际下载：$ACTUAL_SHA256" >&2
  echo "请将当前 ZIP 内的 sb-manager-debian-alpine.sh 上传覆盖到 GitHub main，等待同步后刷新网页（Ctrl+F5）。" >&2
  echo "为保护现有管理器，本次未替换 /usr/local/sbin/sb-manager。" >&2
  exit 1
fi
echo "[安装预检通过] 版本 $EXPECTED_VERSION、功能标记、Shell 语法及 SHA-256 全部匹配。"

install -d -m 0755 "$MANAGER_DIR"
if [ -f "$MANAGER_PATH" ]; then
  cp -p "$MANAGER_PATH" "$MANAGER_BACKUP"
  HAD_OLD=1
fi
install -m 0700 "$SH" "$MANAGER_TMP"
sh -n "$MANAGER_TMP"
mv -f "$MANAGER_TMP" "$MANAGER_PATH"
NEW_INSTALLED=1
if "$MANAGER_PATH" install-web-config "$CFG"; then
  INSTALL_OK=1
  echo '管理器安装和网页配置应用成功。'
else
  echo '安装未完成；正在恢复原管理器脚本。' >&2
  exit 1
fi
SB_INSTALL

chmod 700 "$RUNNER"
RUNNER_STARTED=1
RUNNER_FILE="$RUNNER" STATUS_FILE="$STATUS" nohup sh "$RUNNER" > "$LOG" 2>&1 < /dev/null &
PID=$!
sleep 1
if [ -f "$STATUS" ] && [ "$(cat "$STATUS")" != running ]; then
  RESULT="$(cat "$STATUS")"
  if [ "$RESULT" = 0 ]; then
    echo '安装已快速完成。'
  else
    echo "后台安装已结束，退出码：$RESULT"
    tail -n 30 "$LOG" || true
  fi
elif kill -0 "$PID" 2>/dev/null; then
  echo "后台安装任务已启动，PID=$PID"
else
  RUNNER_STARTED=0
  echo '后台安装进程未能保持运行；请查看日志。' >&2
  tail -n 30 "$LOG" || true
  exit 1
fi
echo "日志文件：$LOG"
echo "实时查看：tail -f '$LOG'"
echo "结果状态：cat '$STATUS'（0 表示成功，非 0 表示失败）"
trap - EXIT HUP INT TERM
SB_LAUNCH
then
  :
else
  echo '安装启动器未能启动；请检查 root 权限和 /var/log 写入权限。' >&2
  exit 1
fi`;
}
function setEnabled(id,on){$(id).disabled=!on;}
function syncUI(){
  const p=selected(),ws=p.ws_tls,argo=p.ws_argo,cert=needsCert(p),origin=needsOrigin(p),reality=p.vless_reality||p.anytls_reality,any=Object.values(p).some(Boolean);
  const bothWs=ws&&argo,shared=sharesWsAddress(p);
  $("wsSection").classList.toggle("hidden",!ws&&!argo);
  $("argoFields").classList.toggle("hidden",!argo);$("directWsFields").classList.toggle("hidden",!ws);
  ["argoHost","argoToken","argoTunnelName"].forEach(id=>setEnabled(id,argo));
  $("argoServerField").classList.toggle("hidden",!argo||shared);setEnabled("argoServer",argo&&!shared);
  $("shareWsAddressField").classList.toggle("hidden",!bothWs);setEnabled("shareWsAddress",bothWs);
  $("wsServerLabel").textContent=shared?"两条 WS 共用的优选域名 / IP":"直连 WS 优选域名 / IP";
  setEnabled("wsServer",ws);setEnabled("directWsHost",ws);
  $("originFields").classList.toggle("hidden",!origin);["originIPv4","originIPv6"].forEach(id=>setEnabled(id,origin));
  $("realityFields").classList.toggle("hidden",!reality);setEnabled("realitySni",reality);
  $("certFields").classList.toggle("hidden",!cert);setEnabled("tlsDomain",cert);
  $("tlsDomainMark").textContent="必填";$("tlsDomainMark").className="mark req";
  const portMap=[["portAnytls","portAnytlsWrap",p.anytls],["portWs","portWsWrap",ws],["portArgo","portArgoWrap",argo],["portSS2022","portSS2022Wrap",p.ss2022],["portReality","portRealityWrap",p.vless_reality],["portNaive","portNaiveWrap",p.naive],["portAnyReality","portAnyRealityWrap",p.anytls_reality],["portSnell","portSnellWrap",p.snell_v6]];
  portMap.forEach(([id,wrap,on])=>{setEnabled(id,on);$(wrap).classList.toggle("active",on);});
  $("snellFields").classList.toggle("hidden",!p.snell_v6);setEnabled("snellMode",p.snell_v6);
  const portReuseHint="端口输入框与协议选择同一行；留空优先沿用上次端口，否则自动分配。";
  $("portHint").textContent=portReuseHint+(argo?" Argo 客户端固定用 443；Cloudflare Service URL 使用终端显示的本机端口。":" NAT VPS 请确认服务商映射目标端口与本机监听端口一致。");
  $("selectionHint").textContent=any?`已选择 ${Object.values(p).filter(Boolean).length} 种协议。Snell v6 需要 sing-box 1.14.0+；PSK 在服务端自动生成。`:"请至少选择一种协议。";
  $("keepOldProtocols").classList.toggle("active",protocolPolicy==="preserve");
  $("keepOldProtocols").setAttribute("aria-pressed",protocolPolicy==="preserve"?"true":"false");
  $("replaceOldProtocols").classList.toggle("active",protocolPolicy==="replace");
  $("replaceOldProtocols").setAttribute("aria-pressed",protocolPolicy==="replace"?"true":"false");
  $("protocolPolicyHint").textContent=protocolPolicy==="preserve"
    ?"保留模式：未勾选的旧协议、端口和凭据继续保留；如果共享 TLS 域名或 Reality SNI 会影响未勾选的旧协议，安装器会阻止不安全更改。首次安装时两种方式效果相同。"
    :"替换模式：只保留本次勾选的协议；未勾选的旧协议将从 sing-box 配置和管理状态中移除。";
  [["nodeIpDual","dual"],["nodeIpV4","ipv4"],["nodeIpV6","ipv6"]].forEach(([id,mode])=>{
    $(id).classList.toggle("active",nodeIpMode===mode);
    $(id).setAttribute("aria-pressed",nodeIpMode===mode?"true":"false");
  });
  $("nodeIpModeHint").textContent=nodeIpMode==="dual"
    ?"双栈模式：直连 IP 节点会分别生成 IPv4 和 IPv6 地址；需要两种源站地址。域名节点保留域名，由客户端 DNS 解析 A / AAAA。"
    :nodeIpMode==="ipv4"
      ?"IPv4 模式：只生成 IPv4 字面量节点；域名节点仍使用域名，由客户端 DNS 解析。"
      :"IPv6 模式：只生成 IPv6 字面量节点；域名节点仍使用域名，由客户端 DNS 解析。";

  $("argoHelp").classList.toggle("hidden",!argo);
}
async function copyText(t){try{await navigator.clipboard.writeText(t);alert("已复制到剪贴板。");}catch{const a=document.createElement("textarea");a.value=t;document.body.appendChild(a);a.select();const ok=document.execCommand("copy");a.remove();alert(ok?"已复制。":"复制失败，请手动复制。");}}
function download(name,text,type="text/plain;charset=utf-8"){const blob=new Blob([text],{type}),url=URL.createObjectURL(blob),a=document.createElement("a");a.href=url;a.download=name;a.style.display="none";document.body.appendChild(a);a.click();a.remove();setTimeout(()=>URL.revokeObjectURL(url),1000);}
function render(){
  syncUI();
  const status=$("formStatus"),out=$("commandOutput"),buttons=["copyOutput","downloadOutput","exportConfig","downloadBoth"];
  $("uninstallText").value=UNINSTALL_COMMAND;
  try{const c=validate(cfgFromForm());const policyText=c.protocol_policy==="preserve"?"保留以前的协议":"不保留以前的协议";const ipModeText=c.node_ip_mode==="dual"?"IPv4 + IPv6":c.node_ip_mode==="ipv4"?"仅 IPv4":"仅 IPv6";out.value="# 安装 / 同步命令（以 root 执行）\n# 旧协议处理："+policyText+"\n# 节点 IP 类型："+ipModeText+"\n# 该命令包含敏感 Token，不要公开分享。\n\n"+oneCommandText(c);status.className="status ok";status.textContent="本次勾选："+selectedNames(c.protocols)+"；旧协议处理："+policyText+"；节点 IP 类型："+ipModeText+"。";buttons.forEach(id=>$(id).disabled=false);}
  catch(e){out.value="";status.className="status error";status.textContent=e.message;buttons.forEach(id=>$(id).disabled=true);}
}
ids.forEach(id=>{
  $(id).addEventListener("input",render);
  $(id).addEventListener("change",()=>{
    if(id==="argoTunnelName")$(id).value=tunnelName();
    rememberAddress(id);
    render();
  });
});
Object.entries(historyFields).forEach(([id,listId])=>{$(id).setAttribute("list",listId);$(id).setAttribute("autocomplete","off");});
Object.keys(historyValidators).forEach(refreshHistory);
$("keepOldProtocols").addEventListener("click",()=>{protocolPolicy="preserve";render();});
$("replaceOldProtocols").addEventListener("click",()=>{protocolPolicy="replace";render();});
$("nodeIpDual").addEventListener("click",()=>{nodeIpMode="dual";render();});
$("nodeIpV4").addEventListener("click",()=>{nodeIpMode="ipv4";render();});
$("nodeIpV6").addEventListener("click",()=>{nodeIpMode="ipv6";render();});
$("clearHistory").addEventListener("click",()=>{
  Object.keys(historyValidators).forEach(listId=>{addressHistory[listId]=[];refreshHistory(listId);});
  try{localStorage.removeItem(historyKey);$("historyStatus").textContent="已清除本地历史。";}
  catch{$("historyStatus").textContent="已清除当前页面的历史，浏览器存储不可访问。";}
});
$("copyOutput").addEventListener("click",()=>copyText($("commandOutput").value));
$("downloadOutput").addEventListener("click",()=>download("sing-box-install-command.txt",$("commandOutput").value));
$("exportConfig").addEventListener("click",()=>{try{const c=validate(cfgFromForm());c.cf_token="";c.argo_token="";download("sing-box-config-no-token.json",JSON.stringify(c,null,2),"application/json");}catch(e){alert(e.message);}});
$("copyUninstall").addEventListener("click",()=>copyText(UNINSTALL_COMMAND));
$("downloadBoth").addEventListener("click",()=>download("sing-box-install-and-uninstall-commands.txt","========== INSTALL / 安装命令（单独执行） ==========\n\n"+$("commandOutput").value+"\n\n========== UNINSTALL / 卸载命令（需要卸载时单独执行） ==========\n\n"+UNINSTALL_COMMAND+"\n"));
render();
