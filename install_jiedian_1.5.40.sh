#!/bin/sh
# Jiedian 1.5.40 preset installer: replace the installed protocol set with this preset.
# Keeps the original detached-install behavior: the install continues after SSH disconnect.
set -eu
umask 077

VERSION='1.5.40'
EXPECTED_SHA256='6f422a5ac75902eb221cf72aeead6fcbbc832cf60d695513239f481210587904'
RAW_URL='https://raw.githubusercontent.com/mxw1589/jiedian/main/sb-manager-debian-alpine.sh?v=1.5.40'
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd)
LOCAL_MANAGER="$SCRIPT_DIR/sb-manager-debian-alpine.sh"
CONFIG_SOURCE="$SCRIPT_DIR/install-config/jiedian-1.5.40-replace.json"
WORK=''
RUNNER_STARTED=0

cleanup_launcher() {
    if [ "$RUNNER_STARTED" -eq 0 ] && [ -n "$WORK" ]; then
        rm -rf "$WORK"
    fi
}
trap cleanup_launcher EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

fail() { printf '[错误] %s\n' "$1" >&2; exit 1; }
info() { printf '[Jiedian %s] %s\n' "$VERSION" "$1"; }

[ "$#" -le 1 ] || fail '只允许一个参数。'
case "${1:-}" in
    ''|--enable-warp|--no-warp|--check) WARP_OPTION=${1:-} ;;
    *) fail '用法：sh install_jiedian_1.5.40.sh [--enable-warp|--no-warp|--check]' ;;
esac

if [ -f /etc/debian_version ]; then
    OS_FAMILY=debian
elif [ -f /etc/alpine-release ]; then
    OS_FAMILY=alpine
else
    [ "$WARP_OPTION" = --check ] || fail '仅支持 Debian / Ubuntu 或 Alpine Linux。'
    OS_FAMILY=unknown
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/jiedian-1.5.40.XXXXXX") || fail '无法创建临时目录。'
MANAGER="$WORK/sb-manager-debian-alpine.sh"
CONFIG="$WORK/config.json"

if [ -s "$LOCAL_MANAGER" ]; then
    info '使用 ZIP 内附带的管理器脚本。'
    cp "$LOCAL_MANAGER" "$MANAGER" || fail '复制管理器脚本失败。'
else
    info '未找到 ZIP 内管理器，尝试从固定 GitHub 地址下载。'
    if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
        [ "$WARP_OPTION" != --check ] || fail '无法下载管理器；请使用完整安装包或安装 curl / wget。'
        case "$OS_FAMILY" in
            alpine) apk add --no-cache curl ca-certificates || fail '无法安装 curl。' ;;
            debian) apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends curl ca-certificates || fail '无法安装 curl。' ;;
        esac
    fi
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --retry 2 --retry-delay 2 --connect-timeout 10 --max-time 180 "$RAW_URL" -o "$MANAGER" || fail '下载 Jiedian 管理器失败。'
    else
        wget -q -T 180 -O "$MANAGER" "$RAW_URL" || fail '下载 Jiedian 管理器失败。'
    fi
fi

[ -s "$MANAGER" ] || fail '管理器文件为空。'
head -n 1 "$MANAGER" | grep -qx '#!/bin/sh' || fail '管理器文件不是有效 POSIX Shell 脚本。'
ACTUAL_VERSION=$(sed -n 's/^# PROJECT_VERSION=//p' "$MANAGER" | head -n 1)
[ "$ACTUAL_VERSION" = "$VERSION" ] || fail "版本不匹配：需要 $VERSION，实际为 ${ACTUAL_VERSION:-未知}。"
if command -v sha256sum >/dev/null 2>&1; then
    ACTUAL_SHA256=$(sha256sum "$MANAGER" | awk '{print $1}')
elif command -v busybox >/dev/null 2>&1; then
    ACTUAL_SHA256=$(busybox sha256sum "$MANAGER" 2>/dev/null | awk '{print $1}')
else
    fail '系统缺少 SHA-256 校验工具。'
fi
[ "$ACTUAL_SHA256" = "$EXPECTED_SHA256" ] || fail "管理器 SHA-256 不匹配。期望 $EXPECTED_SHA256，实际 $ACTUAL_SHA256。"
sh -n "$MANAGER" || fail '管理器 Shell 语法检查失败。'

for marker in \
    'WEB_CONFIG_MODE=1' \
    'WEB_CONFIG_SCHEMA=12' \
    'WEB_TUIC_V5=1' \
    'WARP_WIREGUARD_ENDPOINT_OUTBOUND=1' \
    'WARP_BACKEND_SELECTION=1' \
    'WARP_WIREPROXY_ENDPOINT_FAMILY_AUTO=1' \
    'WARP_WIREPROXY_REPAIR=1' \
    'WARP_WIREPROXY_AF_NETLINK=1' \
    'ACME_EC384_KEY_POLICY=1' \
    'NAIVE_IP_JSON_ONLY=1' \
    'NAIVE_LEGACY_INSECURE_SANITIZE=1' \
    'WEB_PROTOCOL_POLICY=1' \
    'WEB_NODE_IP_MODE=1' \
    'WEB_INSTALL_INTEGRITY=1'; do
    grep -Fq -- "$marker" "$MANAGER" || fail "管理器缺少必要功能标记：$marker。"
done

[ -s "$CONFIG_SOURCE" ] || fail '缺少 install-config/jiedian-1.5.40-replace.json；请解压完整 ZIP 后运行。'
cp "$CONFIG_SOURCE" "$CONFIG" || fail '复制预设配置失败。'
chmod 0600 "$CONFIG"
if command -v jq >/dev/null 2>&1; then
    jq -e '
      .schema == 12 and
      .protocol_policy == "replace" and
      .node_ip_mode == "dual" and
      .protocols.trojan == true and
      .protocols.ws_tls == true and
      .protocols.ws_argo == true and
      .protocols.ss2022 == true and
      .protocols.naive == true and
      .protocols.tuic == true and
      .protocols.anytls == false and
      .protocols.vless_reality == false and
      .protocols.anytls_reality == false and
      .protocols.snell_v6 == false and
      .tuic_congestion_control == "bbr" and
      .argo_mode == "quick" and
      .cert_mode == "http01"
    ' "$CONFIG" >/dev/null || fail '预设 JSON 内容不符合预期。'
fi

info '预检通过：版本、SHA-256、功能标记、Shell 语法和安装配置均已核对。'
if [ "$WARP_OPTION" = --check ]; then
    info '完整性检查模式：没有修改系统，也没有执行安装。'
    exit 0
fi
[ "$(id -u)" -eq 0 ] || fail '请以 root 用户执行：sudo sh install_jiedian_1.5.40.sh'
command -v nohup >/dev/null 2>&1 || fail '系统缺少 nohup，无法在 SSH 断开后继续安装。'

info '本次启用：Trojan、直连 WS TLS、Argo WS TLS、Shadowsocks 2022、NaiveProxy、TUIC v5。'
info '覆盖安装会移除未选中的旧协议。'
info '节点地址族：双栈优先；证书方式：HTTP-01；TUIC 拥塞控制：BBR。'
info '开始安装 / 同步。TLS 域名必须解析到本 VPS，且公网 TCP 80 可用于 HTTP-01 验证。'

LOG_DIR=/var/log/sb-manager-installer
install -d -m 0700 "$LOG_DIR" || fail "无法准备日志目录：$LOG_DIR"
STAMP="$(date -u +%Y%m%dT%H%M%SZ)-$$"
LOG="$LOG_DIR/install-$STAMP.log"
STATUS="$LOG_DIR/install-$STAMP.exit"
PROGRESS="$LOG_DIR/install-$STAMP.progress"
RESULTS="$LOG_DIR/install-$STAMP.results"
RUNNER="$WORK/runner.sh"
printf '%s\n' running > "$STATUS"
printf '%s\n' '0% 准备安装' > "$PROGRESS"

cat > "$RUNNER" <<'SB_INSTALL'
#!/bin/sh
set -eu
umask 077
cleanup_runner() {
    runner_rc=$?
    if [ -n "${STATUS_FILE:-}" ]; then
        printf '%s\n' "$runner_rc" > "$STATUS_FILE.tmp"
        mv -f "$STATUS_FILE.tmp" "$STATUS_FILE"
    fi
    [ -z "${RUNNER_FILE:-}" ] || rm -f "$RUNNER_FILE"
    [ -z "${WORK_DIR:-}" ] || rm -rf "$WORK_DIR"
}
trap cleanup_runner EXIT
trap '' HUP INT
trap 'exit 143' TERM

[ -n "${SB_INSTALL_PROGRESS_FILE:-}" ] && printf '%s\n' '10% 开始安装配置' > "$SB_INSTALL_PROGRESS_FILE" || true
SB_INSTALL_PROGRESS_FILE="$PROGRESS_FILE" SB_INSTALL_RESULTS_FILE="$RESULTS_FILE" \
    sh "$MANAGER_FILE" install-web-config "$CONFIG_FILE"
[ -n "${SB_INSTALL_PROGRESS_FILE:-}" ] && printf '%s\n' '100% 安装完成' > "$SB_INSTALL_PROGRESS_FILE" || true
printf '%s\n' 'Jiedian 1.5.40 协议安装 / 同步成功。'
SB_INSTALL
chmod 0700 "$RUNNER"

RUNNER_STARTED=1
RUNNER_FILE="$RUNNER" WORK_DIR="$WORK" MANAGER_FILE="$MANAGER" CONFIG_FILE="$CONFIG" \
STATUS_FILE="$STATUS" PROGRESS_FILE="$PROGRESS" RESULTS_FILE="$RESULTS" \
SB_INSTALL_PROGRESS_FILE="$PROGRESS" nohup sh "$RUNNER" > "$LOG" 2>&1 < /dev/null &
PID=$!

echo "后台安装任务已启动，PID=$PID。正在等待安装完成。"
echo "安装日志：tail -f '$LOG'"
echo "结果状态：cat '$STATUS'"
echo "阶段进度：cat '$PROGRESS'"
echo '按 Ctrl+C 或断开 SSH 可离开当前等待；后台安装会继续。'
STARTED_AT=$(date +%s)
LAST_PROGRESS=''
LAST_UPDATE=-5
while [ "$(cat "$STATUS" 2>/dev/null || printf unknown)" = running ] && kill -0 "$PID" 2>/dev/null; do
    CURRENT_PROGRESS=$(cat "$PROGRESS" 2>/dev/null || printf '0%% 准备安装')
    ELAPSED=$(($(date +%s) - STARTED_AT))
    if [ "$CURRENT_PROGRESS" != "$LAST_PROGRESS" ] || [ "$((ELAPSED - LAST_UPDATE))" -ge 5 ]; then
        CURRENT_PERCENT=${CURRENT_PROGRESS%%\%*}
        case "$CURRENT_PERCENT" in ''|*[!0-9]*) CURRENT_PERCENT=0 ;; esac
        PROGRESS_BAR=$(awk -v p="$CURRENT_PERCENT" 'BEGIN {n=int(p/5); if(n<0)n=0; if(n>20)n=20; for(i=0;i<20;i++)printf "%s",(i<n?"#":"-")}')
        printf '[安装进度] %s [%s]（已等待 %s 秒）\n' "$CURRENT_PROGRESS" "$PROGRESS_BAR" "$ELAPSED"
        LAST_PROGRESS=$CURRENT_PROGRESS
        LAST_UPDATE=$ELAPSED
    fi
    sleep 1
done
RESULT=0
wait "$PID" || RESULT=$?
if [ "$(cat "$STATUS" 2>/dev/null || printf running)" = running ]; then
    printf '%s\n' "$RESULT" > "$STATUS"
fi

if [ "$RESULT" -ne 0 ]; then
    echo "安装失败，退出码：$RESULT" >&2
    tail -n 40 "$LOG" >&2 || true
    exit "$RESULT"
fi

info '协议安装 / 同步已完成。'
[ ! -s "$RESULTS" ] || cat "$RESULTS"
SB_MANAGER=$(command -v sb-manager 2>/dev/null || true)
[ -n "$SB_MANAGER" ] || [ ! -x /usr/local/sbin/sb-manager ] || SB_MANAGER=/usr/local/sbin/sb-manager
[ -n "$SB_MANAGER" ] || { info '找不到 sb-manager 命令；请检查 /usr/local/sbin/sb-manager。'; exit 1; }
info '当前节点与订阅：'
"$SB_MANAGER" nodes || true
info '执行已安装节点检查（监听 / 服务状态）；请结合外部客户端测试判断实际可用性。'
"$SB_MANAGER" nodes check || info '节点检查有未通过项目，请查看诊断输出。'

warp_supported=0
if [ "$OS_FAMILY" = debian ] && [ -d /run/systemd/system ] && command -v systemctl >/dev/null 2>&1; then
    case "$(uname -m)" in x86_64|amd64|aarch64|arm64) warp_supported=1 ;; esac
fi
if [ "$WARP_OPTION" = --no-warp ]; then
    info '按参数跳过 WARP 全局出站。以后可运行：sb-manager warp outbound enable'
elif [ "$warp_supported" -ne 1 ]; then
    info '当前系统 / 架构不满足自动 WARP 出站要求（仅 Debian/Ubuntu + systemd + x86_64/arm64）。'
    info '协议节点已安装；WARP 功能仍保留在管理器中。'
elif [ ! -r /dev/tty ]; then
    info '当前没有交互终端，跳过需要人工确认 WGCF 条款的 WARP 注册。'
    info '安装后可在交互式 SSH 终端运行：sb-manager warp outbound enable'
else
    warp_choice=$WARP_OPTION
    if [ "$warp_choice" != --enable-warp ]; then
        printf '\n是否启用 WARP 全局 IP 出站？启用后所有 sing-box 代理入站流量默认经 WARP 出口。[Y/n] ' > /dev/tty
        IFS= read -r warp_answer < /dev/tty || warp_answer=n
        case "$warp_answer" in n|N|no|NO) warp_choice=--no-warp ;; *) warp_choice=--enable-warp ;; esac
    fi
    if [ "$warp_choice" = --no-warp ]; then
        info '已按选择跳过 WARP 全局出站。以后可运行：sb-manager warp outbound enable'
    elif [ -s /etc/sing-box/warp-routing.json ] && command -v jq >/dev/null 2>&1 && jq -e '.enabled == true' /etc/sing-box/warp-routing.json >/dev/null 2>&1; then
        info '检测到现有 WARP 域名分流已启用；它与 WARP 全局出站互斥，本次不自动切换。'
        info '如需改用全局 WARP，请先运行 sb-manager warp disable，再运行 sb-manager warp outbound enable。'
    else
        info '即将启用 WARP。首次注册 WGCF 时请阅读并接受终端显示的服务条款。'
        if "$SB_MANAGER" warp outbound enable < /dev/tty; then
            info 'WARP 全局出站已启用。'
            "$SB_MANAGER" warp outbound status || true
        else
            info '协议节点安装成功，但 WARP 启用未通过。请检查日志后重试：sb-manager warp outbound enable'
        fi
    fi
fi

printf '\n'
info 'NaiveProxy 请导入节点列表里的 naive.json 订阅或 /etc/sing-box/naive-client.json。'
info '完成。常用命令：'
printf '%s\n' \
    '  sb-manager nodes' \
    '  sb-manager nodes check' \
    '  sb-manager nodes tuic-copy' \
    '  sb-manager warp outbound status' \
    '  sb-manager warp outbound enable' \
    '  sb-manager warp outbound disable'
