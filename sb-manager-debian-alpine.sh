#!/bin/sh
# sing-box single-VPS multi-protocol manager for Debian + Alpine
# PROJECT_VERSION=1.5.51
# AnyTLS + AnyTLS/Reality + VLESS/WS/TLS + VLESS/Reality + NaiveProxy + TUIC v5 + Snell v6
# IPv4 + IPv6 dual-stack listeners and separate address-family node links
# CLI port conflicts may fall back; web Schema 7/8/9/10/11/12/13 conflicts fail closed; Cloudflare DNS-01 or HTTP-01
# WEB_CONFIG_MODE=1; web single-server configuration; overlay install preserves existing settings
# WEB_NAIVE_IP_SNI_PROFILE=1; WEB_NAIVE_H2_ALPN=1; WEB_NAIVE_UOT_CLIENT=1; WEB_NAIVE_DIAGNOSTICS=1
# WEB_CONFIG_SCHEMA=13; WEB_CONFIG_SCHEMA=12; WEB_CONFIG_SCHEMA=11; WEB_CONFIG_SCHEMA=10; WEB_CONFIG_SCHEMA=9; WEB_CONFIG_SCHEMA=8; WEB_CONFIG_SCHEMA=7; WEB_CONFIG_SCHEMA=6; WEB_CONFIG_SCHEMA=5
# WEB_PROTOCOL_POLICY=1; preserve unselected existing protocols or replace with selected set
# WEB_NODE_IP_MODE=1; generate dual-stack, IPv4-only, or IPv6-only node endpoints
# WEB_UNIVERSAL_NAT_RELAY=1; integrated network-role menu: public relay, NAT landing, SS-2022 landing, legacy WS/Reality chain
# WEB_MULTI_RELAY_PROFILES=1; independent WireGuard profiles, per-relay multi-peer, per-peer port ranges, backups and lifecycle management
# WEB_RELAY_PROTOCOL_MATRIX=1; generic TCP/UDP L4 forwarding covers all public sing-box inbounds; Argo remains Cloudflare Tunnel
# WEB_SNELL_V6=1; requires sing-box >= 1.14.0; emits protected sing-box client JSON
# WEB_TUIC_V5=1; TLS/QUIC/UDP inbound, tuic:// links and sing-box/Mihomo subscriptions
# WEB_TSUBASA_VPN=1; independent tsubasa-tun full-IP VPN with per-device Yamabiko links
# WEB_TSUBASA_YAMABIKO_PROFILE=1; complete per-device client profiles and VPS egress diagnostics
# WEB_TSUBASA_IP_SUBSCRIPTIONS=1; HTTPS IP feed for official Yamabiko tsubasa:// links, including Tsubasa-only hosts
# WARP_WIREGUARD_ENDPOINT_OUTBOUND=1; global sing-box egress via WGCF profile and Cloudflare WARP
# WEB_WS_PREFERENCES=1
# CF_DIAGNOSTICS=1; direct IPv4/IPv6, Cloudflare challenge and WARP comparison
# WARP_BACKEND_SELECTION=1; prefer healthy active backend and avoid SOCKS port conflicts
# WARP_WIREPROXY_ENDPOINT_FAMILY_AUTO=1; pin WGCF UDP endpoint to a locally usable address family
# WARP_WIREPROXY_REPAIR=1; rebuild the WireProxy runtime profile and safely recover its service
# WARP_WIREPROXY_AF_NETLINK=1; allow Linux route-netlink sockets required by userspace WireGuard
# ACME_EC384_KEY_POLICY=1; use ECDSA P-384 because acme.sh 3.1.8 refuses new P-256 keys without --force
# NAIVE_CLIENT_IP_TARGET=1; Naive sing-box client JSON connects to numeric IP and retains TLS SNI
# NAIVE_ORIGIN_IP_ONLY=1; never resolve TLS / CDN domains as Naive server endpoints
# NAIVE_SERVER_CONFIGURED_ORIGIN_ONLY=1; all Naive JSON server fields must match configured VPS origin IPs
# NAIVE_IP_JSON_ONLY=1; no Naive URI exporter may turn the TLS domain into a server endpoint; all Naive server fields use configured VPS origin IPs
# NAIVE_LEGACY_INSECURE_SANITIZE=1; strip unsupported legacy insecure keys from Naive JSON exports
# WEB_ARGO_QUICK_TUNNEL=1; fixed token or temporary Quick Tunnel
# WEB_IP_SUBSCRIPTIONS=1; install and display private IP subscriptions
# SUBSCRIPTION_DEFAULT_NODE=1; sing-box starts with a real node, not an external urltest probe
# SUBSCRIPTION_TOKEN_ROTATION=1; atomically rotate the private subscription path and revoke the old token
# SUBSCRIPTION_FORMAT_UPDATER=1; verified updater for sing-box, v2rayN and Clash/Mihomo feeds
# WEB_PORT_REUSE=1
# WEB_CERT_ROLLBACK=1; WEB_SERVICE_MANAGER_DETECT=1; WEB_SECURE_TMPFILES=1
# WEB_INSTALL_INTEGRITY=1; WEB_CRON_OWNERSHIP=1; WEB_ACME_CREDENTIAL_ROLLBACK=1; WEB_MANAGER_LOCK=1; WEB_OPENRC_RUNTIME_CHECK=1; WEB_ACME_BOOTSTRAP_FALLBACK=1; WEB_INSTALL_DIAGNOSTICS=1; WEB_NAT64_DIAGNOSTICS=1; WEB_HTTP01_521_DIAGNOSTICS=1
# WEB_INSTALL_PROGRESS=1; report completed installation phases to the waiting launcher
# WEB_ADDRESS_FAMILY_AUTO=1; distinguish IPv4/IPv6 ingress from native egress and NAT64 diagnostics
# WEB_HTTP01_DUAL_LISTEN=1; bind ACME standalone validation on each locally reachable IP family
# WEB_DEBIAN_APT_RECOVERY=1; retry retired Bullseye suites with isolated temporary APT indexes
# WEB_WS_TLS_ARGO_CONNECTIVITY=1; family-safe WS listeners, Cloudflare HTTP/2 edge, handshake checks and diagnostics
# Manager menu 18 / sb-manager add: additive installation of missing protocol nodes
# Manager menu 19: batch protocol removal; menu 27: rotate all installed node credentials
# Node labels accept Unicode (including Chinese); URI fragments are percent-encoded
set -eu

NODE_PORT_MIN=10000
NODE_PORT_MAX=65535
NODE_PORT_RANGE_ACTIVE=0
NODE_PORT_RANGE_CONFIG=/etc/sing-box/manager-port-range.conf
if [ -r "$NODE_PORT_RANGE_CONFIG" ]; then
    # Root-owned configuration written by the Jiedian multi-network helper.
    . "$NODE_PORT_RANGE_CONFIG"
    case "$NODE_PORT_MIN:$NODE_PORT_MAX" in *[!0-9:]*) NODE_PORT_MIN=10000; NODE_PORT_MAX=65535 ;; esac
    if [ "${NODE_PORT_MIN:-10000}" -lt 1024 ] || [ "${NODE_PORT_MAX:-65535}" -gt 65535 ] || [ "${NODE_PORT_MIN:-10000}" -gt "${NODE_PORT_MAX:-65535}" ]; then
        NODE_PORT_MIN=10000; NODE_PORT_MAX=65535
    else
        NODE_PORT_RANGE_ACTIVE=1
    fi
fi

APP_DIR=/etc/sing-box
PORT_HISTORY_FILE=/var/backups/sb-manager/last-ports.json
PORT_HISTORY='{}'
PORT_HISTORY_FILTER='
    def usable_ports:
        if type == "object" then
            with_entries(select(.key as $key |
                (["trojan","anytls","ws_tls","ws_argo","vless_reality","naive","anytls_reality","ss2022","snell_v6","tuic"] | index($key)) != null and
                (.value | type == "number" and . >= 1024 and . <= 65535 and floor == .)))
        else {} end;
    def active_ports:
        (.ws_mode == "argo" and (has("enabled_ws_argo") | not)) as $legacy_argo |
        {trojan:.trojan_port,anytls:.anytls_port,
         ws_tls:(if $legacy_argo then null else .ws_port end),
         ws_argo:(if $legacy_argo then .ws_port else .argo_port end),
         vless_reality:.reality_port,naive:.naive_port,anytls_reality:.anyreality_port,ss2022:.ss2022_port,snell_v6:.snell_v6_port,tuic:.tuic_port} |
        usable_ports;
'
STATE_FILE="$APP_DIR/manager.json"
SUBSCRIPTION_BIN=/usr/local/sbin/sb-subscription
SUBSCRIPTION_SERVICE=sb-manager-subscription
SUBSCRIPTION_RENEWAL=/etc/cron.d/sb-manager-subscription
SUBSCRIPTION_SHA256='ce5bf4df46199a29f66a367e78f41da788edd77b033a89fb2b7f5824d1f74fad'
WARP_STATE_FILE="$APP_DIR/warp-routing.json"
WARP_OUTBOUND_STATE_FILE="$APP_DIR/warp-outbound.json"
WARP_PROXY_PORT=40000
MANAGER_RELEASE_URL='https://raw.githubusercontent.com/mxw1589/jiedian/main/release.json'
MANAGER_RAW_BASE='https://raw.githubusercontent.com/mxw1589/jiedian/main'
WARP_WIREPROXY_DIR=/etc/sing-box/warp-wireproxy
WARP_WIREPROXY_CONFIG=/etc/sing-box/warp-wireproxy.conf
WARP_WIREPROXY_SERVICE=sing-box-warp-wireproxy.service
WARP_WIREPROXY_BIN=/usr/local/bin/wireproxy
WARP_WGCF_BIN=/usr/local/bin/wgcf
CONFIG_FILE="$APP_DIR/config.json"
CERT_DIR="$APP_DIR/cert"
CERT_FILE="$CERT_DIR/fullchain.pem"
KEY_FILE="$CERT_DIR/privkey.pem"
CF_TOKEN_FILE="$APP_DIR/cloudflare.token"
CF_ZONE_ID_FILE="$APP_DIR/cloudflare-zone-id"
CF_ZONE_NAME=""
NODE_PREFIX=""
NODE_IP_MODE=dual
WS_USE_ORIGINS=0
ENABLE_TROJAN=0
TROJAN_PORT=""
TROJAN_PASSWORD=""
NAIVE_PORT=""
NAIVE_USERNAME=""
NAIVE_PASSWORD=""
WS_SERVER=""
SS2022_PORT=""
SS2022_PASSWORD=""
SS2022_METHOD=2022-blake3-aes-128-gcm
ENABLE_SS2022=0
SNELL_V6_PORT=""
SNELL_V6_PSK=""
SNELL_V6_MODE=default
ENABLE_SNELL_V6=0
TUIC_PORT=""
TUIC_UUID=""
TUIC_PASSWORD=""
TUIC_CONGESTION_CONTROL=bbr
ENABLE_TUIC=0
# Selective protocol installation. Missing flags in old manager.json are treated as enabled.
ENABLE_ANYTLS=1
ENABLE_WS_TLS=1
ENABLE_VLESS_REALITY=1
ENABLE_NAIVE=1
ENABLE_ANYTLS_REALITY=1
ENABLE_WS_ARGO=0
ARGO_MODE=quick
ARGO_PORT=""
ARGO_SERVER=""
ARGO_UUID=""
ARGO_PATH=""
ARGO_HOST=""
ARGO_TUNNEL_NAME=""
ARGO_TOKEN=""
ARGO_TOKEN_FILE="$APP_DIR/cloudflared.token"
CLOUDFLARED_BIN=/usr/local/libexec/sb-manager/cloudflared
CLOUDFLARED_RUN=/usr/local/sbin/sb-cloudflared-run
CLOUDFLARED_SERVICE=cloudflared-sb-tunnel
CLOUDFLARED_RUNTIME=/run/cloudflared-sb-tunnel
MANAGED_SB_BIN=/usr/local/libexec/sb-manager/sing-box
NEED_CERT=0
NEED_ORIGIN=1
BBR_SYSCTL_FILE=/etc/sysctl.d/99-sb-manager-bbr.conf
BBR_MODULES_FILE=/etc/modules-load.d/sb-manager-bbr.conf
BBR_BACKUP_FILE="$APP_DIR/bbr-previous.conf"
TCP_TUNE_CONF=/etc/sysctl.d/zz-sb-manager-tcp-tune.conf
TCP_TUNE_BACKUP_FILE="$APP_DIR/tcp-tune-previous.conf"
RELOAD_HOOK=/usr/local/sbin/sing-box-cert-reload
SB_BIN="$(command -v sing-box 2>/dev/null || printf /usr/bin/sing-box)"
OS_FAMILY=""
SERVICE_KIND=""
LOCK_DIR=/run/lock/sb-manager.lock
manager_lock_owned=0
ACME_CRON_BEGIN='# BEGIN SB-MANAGER ACME RENEWAL'
ACME_CRON_END='# END SB-MANAGER ACME RENEWAL'
ACME_CRON_COMMAND='17 3 * * * /root/.acme.sh/acme.sh --cron --home /root/.acme.sh >/dev/null 2>&1'
ACME_CRON_MATCH='/root/.acme.sh/acme.sh --cron --home /root/.acme.sh'

msg() { printf '\n%s\n' "$*"; }
err() { printf '\n[错误] %s\n' "$*" >&2; exit 1; }
warn() { printf '[警告] %s\n' "$*" >&2; }
install_progress() {
    [ -n "${SB_INSTALL_PROGRESS_FILE:-}" ] || return 0
    if printf '%s%% %s\n' "$1" "$2" > "$SB_INSTALL_PROGRESS_FILE.tmp"; then
        mv -f "$SB_INSTALL_PROGRESS_FILE.tmp" "$SB_INSTALL_PROGRESS_FILE" || true
    fi
}

run_with_timeout() {
    timeout_seconds=$1
    shift
    if command -v timeout >/dev/null 2>&1; then
        timeout "$timeout_seconds" "$@"
        return $?
    fi
    if command -v busybox >/dev/null 2>&1; then
        busybox timeout "$timeout_seconds" "$@"
        return $?
    fi
    warn '系统缺少 timeout 命令，无法为 ACME 网络请求设置超时。'
    return 127
}
need_root() { [ "$(id -u)" -eq 0 ] || err '请使用 root 运行。'; }

manager_process_start_time() {
    manager_pid=$1
    [ -r "/proc/$manager_pid/stat" ] || return 1
    manager_stat=$(cat "/proc/$manager_pid/stat" 2>/dev/null) || return 1
    # Strip PID and parenthesized comm; remaining first field is stat field 3.
    manager_stat=${manager_stat##*) }
    set -f
    set -- $manager_stat
    set +f
    # starttime is field 22, i.e. field 20 after the comm field.
    [ "$#" -ge 20 ] || return 1
    printf '%s\n' "${20}"
}

manager_lock_owner_alive() {
    owner_pid=$1
    [ "$owner_pid" -gt 1 ] 2>/dev/null || return 1
    kill -0 "$owner_pid" 2>/dev/null || return 1

    if [ -r "$LOCK_DIR/starttime" ]; then
        saved_start=$(cat "$LOCK_DIR/starttime" 2>/dev/null || true)
        current_start=$(manager_process_start_time "$owner_pid" 2>/dev/null || true)
        # If procfs is temporarily unavailable, fail closed and retain the lock.
        [ -n "$current_start" ] || return 0
        [ -n "$saved_start" ] && [ "$saved_start" = "$current_start" ]
        return $?
    fi

    # Compatibility with PID-only locks from earlier 1.5.x builds.
    # A live but unrelated process may have reused the old PID.
    if [ -r "/proc/$owner_pid/cmdline" ]; then
        owner_cmdline=$(tr '\000' ' ' < "/proc/$owner_pid/cmdline" 2>/dev/null || true)
        case "$owner_cmdline" in
            *sb-manager*|*sb-manager-debian-alpine.sh*) return 0 ;;
            *) return 1 ;;
        esac
    fi

    # Without procfs, conservatively preserve a live legacy lock.
    return 0
}

show_manager_lock_status() {
    if [ ! -d "$LOCK_DIR" ]; then
        printf '管理器锁：不存在（当前没有锁目录）。\n'
        return 0
    fi
    status_pid=$(cat "$LOCK_DIR/pid" 2>/dev/null || true)
    status_start=$(cat "$LOCK_DIR/starttime" 2>/dev/null || true)
    printf '锁目录：%s\n' "$LOCK_DIR"
    printf '锁 PID：%s\n' "${status_pid:-未知}"
    printf '启动时间标识：%s\n' "${status_start:-旧版 PID-only / 尚未写入}"
    case "$status_pid" in
        ''|*[!0-9]*) printf '状态：PID 无效或锁正在初始化；请稍后重试。\n' ;;
        *)
            if manager_lock_owner_alive "$status_pid"; then
                printf '状态：管理器进程仍然存在；不要删除锁或终止进程。\n'
                if [ -r "/proc/$status_pid/cmdline" ]; then
                    printf '命令：\n'
                    tr '\000' ' ' < "/proc/$status_pid/cmdline" 2>/dev/null || true
                    printf '\n'
                fi
            else
                printf '状态：锁对应进程已退出或 PID 已被其他进程复用；下次正常启动会安全回收。\n'
            fi
            ;;
    esac
}

release_manager_lock() {
    [ "$manager_lock_owned" = 1 ] || return 0
    lock_pid=$(cat "$LOCK_DIR/pid" 2>/dev/null || true)
    [ "$lock_pid" = "$$" ] || return 0
    saved_start=$(cat "$LOCK_DIR/starttime" 2>/dev/null || true)
    if [ -n "$saved_start" ]; then
        current_start=$(manager_process_start_time "$$" 2>/dev/null || true)
        [ -n "$current_start" ] && [ "$saved_start" = "$current_start" ] || return 0
    fi
    rm -f "$LOCK_DIR/pid" "$LOCK_DIR/starttime"
    rmdir "$LOCK_DIR" 2>/dev/null || true
    manager_lock_owned=0
    return 0
}

acquire_manager_lock() {
    lock_mode=${1:-}
    lock_wait_announced=0
    lock_parent=${LOCK_DIR%/*}
    [ -n "$lock_parent" ] || lock_parent=/run/lock
    install -d -m 0755 "$lock_parent" || err '无法创建管理器锁目录。'
    lock_attempt=0
    while [ "$lock_attempt" -lt 5 ]; do
        if mkdir "$LOCK_DIR" 2>/dev/null; then
            if ! printf '%s\n' "$$" > "$LOCK_DIR/pid"; then
                rmdir "$LOCK_DIR" 2>/dev/null || true
                err '无法写入管理器锁 PID。'
            fi
            own_start=$(manager_process_start_time "$$" 2>/dev/null || true)
            if [ -n "$own_start" ]; then
                if ! printf '%s\n' "$own_start" > "$LOCK_DIR/starttime"; then
                    rm -f "$LOCK_DIR/pid"
                    rmdir "$LOCK_DIR" 2>/dev/null || true
                    err '无法写入管理器锁进程标识。'
                fi
            fi
            manager_lock_owned=1
            trap 'release_manager_lock' 0
            # Keep long-running install/update jobs alive if the SSH transport drops.
            trap '' HUP
            trap 'exit 130' INT
            trap 'exit 143' TERM
            return 0
        fi

        lock_pid=$(cat "$LOCK_DIR/pid" 2>/dev/null || true)
        case "$lock_pid" in
            ''|*[!0-9]*)
                # The owner may still be writing its PID.
                ;;
            *)
                if manager_lock_owner_alive "$lock_pid"; then
                    [ "$lock_mode" = wait ] ||
                        err "检测到另一个管理器实例正在运行（PID $lock_pid）；为避免配置并发写入，本次操作已停止。"
                    if [ "$lock_wait_announced" = 0 ]; then
                        printf '管理任务正在运行（PID %s），结束后自动继续。按 Ctrl+C 可取消等待。\n' "$lock_pid" >&2
                        lock_wait_announced=1
                    fi
                    lock_attempt=0
                    sleep 1
                    continue
                fi
                stale_lock="${LOCK_DIR}.stale.$$"
                # The previous owner may have released and another process
                # taken the lock since we last read its PID.
                if [ "$(cat "$LOCK_DIR/pid" 2>/dev/null || true)" = "$lock_pid" ] &&
                   mv "$LOCK_DIR" "$stale_lock" 2>/dev/null; then
                    rm -rf "$stale_lock"
                    continue
                fi
                ;;
        esac
        sleep 1
        lock_attempt=$((lock_attempt + 1))
    done
    err '无法取得管理器锁；请检查是否有其他实例运行，或手动检查残留锁目录。'
}

detect_service_manager() {
    systemd_run_dir=/run/systemd/system
    openrc_run_dir=/run/openrc
    if command -v systemctl >/dev/null 2>&1 && [ -d "$systemd_run_dir" ]; then
        SERVICE_KIND=systemd
    elif command -v rc-service >/dev/null 2>&1 && command -v rc-update >/dev/null 2>&1 &&
         { [ -d "$openrc_run_dir" ] || [ -f "$openrc_run_dir/softlevel" ]; }; then
        SERVICE_KIND=openrc
    else
        SERVICE_KIND=
        return 1
    fi
    return 0
}

read_sysctl_value() {
    key=$1
    if command -v sysctl >/dev/null 2>&1; then
        sysctl -n "$key" 2>/dev/null && return 0
    fi
    proc_path="/proc/sys/$(printf '%s' "$key" | tr '.' '/')"
    [ -r "$proc_path" ] && cat "$proc_path" 2>/dev/null
}

bbr_available() {
    available=$(read_sysctl_value net.ipv4.tcp_available_congestion_control 2>/dev/null || true)
    case " $available " in
        *" bbr "*) return 0 ;;
    esac
    return 1
}

write_alpine_sysctl_block() {
    sysctl_conf=/etc/sysctl.conf
    tmp_sysctl="${sysctl_conf}.sb-manager.$$"
    [ -f "$sysctl_conf" ] || : > "$sysctl_conf"
    awk '
        $0 == "# BEGIN SB-MANAGER BBR" { skip=1; next }
        $0 == "# END SB-MANAGER BBR" { skip=0; next }
        !skip { print }
    ' "$sysctl_conf" > "$tmp_sysctl"
    {
        cat "$tmp_sysctl"
        printf '%s\n' '# BEGIN SB-MANAGER BBR'
        if [ "$BBR_FQ_ENABLED" = 1 ]; then
            printf '%s\n' 'net.core.default_qdisc=fq'
        fi
        printf '%s\n' 'net.ipv4.tcp_congestion_control=bbr' '# END SB-MANAGER BBR'
    } > "${tmp_sysctl}.new"
    cat "${tmp_sysctl}.new" > "$sysctl_conf"
    rm -f "$tmp_sysctl" "${tmp_sysctl}.new"
}

write_alpine_modules_block() {
    modules_conf=/etc/modules
    tmp_modules="${modules_conf}.sb-manager.$$"
    [ -f "$modules_conf" ] || : > "$modules_conf"
    awk '
        $0 == "# BEGIN SB-MANAGER BBR" { skip=1; next }
        $0 == "# END SB-MANAGER BBR" { skip=0; next }
        !skip { print }
    ' "$modules_conf" > "$tmp_modules"
    {
        cat "$tmp_modules"
        printf '%s\n' '# BEGIN SB-MANAGER BBR'
        for module in $BBR_MODULES; do
            printf '%s\n' "$module"
        done
        printf '%s\n' '# END SB-MANAGER BBR'
    } > "${tmp_modules}.new"
    cat "${tmp_modules}.new" > "$modules_conf"
    rm -f "$tmp_modules" "${tmp_modules}.new"
}

persist_bbr_modules() {
    [ -n "$BBR_MODULES" ] || return 0
    if [ "$OS_FAMILY" = alpine ] || [ -f /etc/alpine-release ]; then
        write_alpine_modules_block
    else
        install -d -m 0755 /etc/modules-load.d
        modules_tmp="${BBR_MODULES_FILE}.tmp.$$"
        : > "$modules_tmp"
        for module in $BBR_MODULES; do
            printf '%s\n' "$module" >> "$modules_tmp"
        done
        chmod 0644 "$modules_tmp"
        mv "$modules_tmp" "$BBR_MODULES_FILE"
    fi
}

remove_bbr_modules_config() {
    rm -f "$BBR_MODULES_FILE"
    if [ -f /etc/alpine-release ] && [ -f /etc/modules ]; then
        tmp_modules="/etc/modules.sb-manager.$$"
        awk '
            $0 == "# BEGIN SB-MANAGER BBR" { skip=1; next }
            $0 == "# END SB-MANAGER BBR" { skip=0; next }
            !skip { print }
        ' /etc/modules > "$tmp_modules"
        cat "$tmp_modules" > /etc/modules
        rm -f "$tmp_modules"
    fi
}

enable_bbr() {
    msg '正在检查并尝试启用 TCP BBR 加速……'
    command -v sysctl >/dev/null 2>&1 || {
        warn '系统没有可用的 sysctl 命令，无法自动配置 BBR；sing-box 安装将继续。'
        return 0
    }

    BBR_MODULES=""
    if command -v modprobe >/dev/null 2>&1; then
        if modprobe tcp_bbr >/dev/null 2>&1; then
            BBR_MODULES="tcp_bbr"
        fi
        if modprobe sch_fq >/dev/null 2>&1; then
            BBR_MODULES="$BBR_MODULES sch_fq"
        fi
    fi
    if ! bbr_available; then
        warn '当前 VPS 内核没有提供 BBR 拥塞控制算法（tcp_available_congestion_control 中找不到 bbr）。'
        warn '不会强行修改网络参数；请向 VPS 商家确认内核是否启用 CONFIG_TCP_CONG_BBR，或升级到支持 BBR 的内核。'
        return 0
    fi

    if [ ! -s "$BBR_BACKUP_FILE" ]; then
        previous_cc=$(read_sysctl_value net.ipv4.tcp_congestion_control 2>/dev/null || true)
        previous_qdisc=$(read_sysctl_value net.core.default_qdisc 2>/dev/null || true)
        if [ -n "$previous_cc" ] && [ -n "$previous_qdisc" ]; then
            umask 077
            {
                printf 'previous_cc=%s\n' "$previous_cc"
                printf 'previous_qdisc=%s\n' "$previous_qdisc"
            } > "$BBR_BACKUP_FILE"
            chmod 0600 "$BBR_BACKUP_FILE"
        else
            warn '无法读取原有 TCP 拥塞控制参数；为避免卸载时无法恢复，跳过 BBR 自动修改。'
            return 0
        fi
    fi

    if command -v modprobe >/dev/null 2>&1; then
        modprobe sch_fq >/dev/null 2>&1 || true
    fi

    BBR_FQ_ENABLED=0
    if sysctl -w net.core.default_qdisc=fq >/dev/null 2>&1; then
        current_qdisc=$(read_sysctl_value net.core.default_qdisc 2>/dev/null || true)
        [ "$current_qdisc" = fq ] && BBR_FQ_ENABLED=1
    else
        warn '内核不支持 fq 默认队列规则，继续尝试启用 BBR；可能无法获得完整 pacing 效果。'
    fi

    if ! sysctl -w net.ipv4.tcp_congestion_control=bbr >/dev/null 2>&1; then
        previous_qdisc=$(sed -n 's/^previous_qdisc=//p' "$BBR_BACKUP_FILE" | tail -n 1)
        [ -n "$previous_qdisc" ] && sysctl -w "net.core.default_qdisc=$previous_qdisc" >/dev/null 2>&1 || true
        warn '内核拒绝启用 TCP BBR；已恢复原默认 qdisc，未写入 BBR 持久化配置。'
        return 0
    fi
    current_cc=$(read_sysctl_value net.ipv4.tcp_congestion_control 2>/dev/null || true)
    if [ "$current_cc" != bbr ]; then
        warn 'BBR 设置后校验未通过；不会写入持久化配置。'
        return 0
    fi

    install -d -m 0755 /etc/sysctl.d
    sysctl_tmp="${BBR_SYSCTL_FILE}.tmp.$$"
    {
        printf '%s\n' '# Managed by sb-manager; remove this file to disable these settings.'
        if [ "$BBR_FQ_ENABLED" = 1 ]; then
            printf '%s\n' 'net.core.default_qdisc=fq'
        fi
        printf '%s\n' 'net.ipv4.tcp_congestion_control=bbr'
    } > "$sysctl_tmp"
    chmod 0644 "$sysctl_tmp"
    mv "$sysctl_tmp" "$BBR_SYSCTL_FILE"

    if [ "$OS_FAMILY" = alpine ] || [ -f /etc/alpine-release ]; then
        write_alpine_sysctl_block
    fi
    persist_bbr_modules

    msg 'TCP BBR 已启用，并已配置开机加载所需内核模块及持久化 sysctl 参数。'
    printf '当前 TCP congestion control：%s\n' "$current_cc"
    printf '当前默认 qdisc：%s\n' "$(read_sysctl_value net.core.default_qdisc 2>/dev/null || printf unknown)"
}

show_bbr_status() {
    current_cc=$(read_sysctl_value net.ipv4.tcp_congestion_control 2>/dev/null || printf unknown)
    current_qdisc=$(read_sysctl_value net.core.default_qdisc 2>/dev/null || printf unknown)
    available=$(read_sysctl_value net.ipv4.tcp_available_congestion_control 2>/dev/null || printf unknown)
    printf '\n========== TCP BBR 状态 ==========\n'
    printf '当前拥塞控制算法：%s\n' "$current_cc"
    printf '当前默认队列规则：%s\n' "$current_qdisc"
    printf '内核可用算法：%s\n' "$available"
    if [ "$current_cc" = bbr ]; then
        printf '%s\n' '状态：BBR 已启用'
    else
        printf '%s\n' '状态：BBR 未启用'
    fi
    if [ -f "$BBR_SYSCTL_FILE" ]; then
        printf '持久化配置：%s\n' "$BBR_SYSCTL_FILE"
    else
        printf '%s\n' '持久化配置：未找到本脚本配置文件'
    fi
}

restore_bbr() {
    msg '正在恢复安装前的 TCP 拥塞控制设置……'
    if [ -s "$BBR_BACKUP_FILE" ] && command -v sysctl >/dev/null 2>&1; then
        previous_cc=$(sed -n 's/^previous_cc=//p' "$BBR_BACKUP_FILE" | tail -n 1)
        previous_qdisc=$(sed -n 's/^previous_qdisc=//p' "$BBR_BACKUP_FILE" | tail -n 1)
        if [ -n "$previous_qdisc" ]; then
            sysctl -w "net.core.default_qdisc=$previous_qdisc" >/dev/null 2>&1 || warn "无法恢复原默认 qdisc：$previous_qdisc"
        fi
        if [ -n "$previous_cc" ]; then
            sysctl -w "net.ipv4.tcp_congestion_control=$previous_cc" >/dev/null 2>&1 || warn "无法恢复原 TCP 拥塞控制算法：$previous_cc"
        fi
    fi
    rm -f "$BBR_SYSCTL_FILE"
    remove_bbr_modules_config
    if [ -f /etc/alpine-release ] && [ -f /etc/sysctl.conf ]; then
        tmp_sysctl="/etc/sysctl.conf.sb-manager.$$"
        awk '
            $0 == "# BEGIN SB-MANAGER BBR" { skip=1; next }
            $0 == "# END SB-MANAGER BBR" { skip=0; next }
            !skip { print }
        ' /etc/sysctl.conf > "$tmp_sysctl"
        cat "$tmp_sysctl" > /etc/sysctl.conf
        rm -f "$tmp_sysctl"
    fi
    msg 'BBR 持久化配置已移除；已尝试恢复原有运行时参数。'
}


# BEGIN SB-MANAGER TCP TUNE
tcp_tune_proc_path() {
    printf '%s/%s\n' "${TCP_TUNE_PROC_ROOT:-/proc/sys}" "$(printf '%s' "$1" | tr '.' '/')"
}

tcp_tune_read_value() {
    tune_key=$1
    if command -v sysctl >/dev/null 2>&1; then
        sysctl -n "$tune_key" 2>/dev/null && return 0
    fi
    tune_proc=$(tcp_tune_proc_path "$tune_key")
    [ -r "$tune_proc" ] && cat "$tune_proc" 2>/dev/null
}

tcp_tune_write_value() {
    tune_key=$1
    tune_value=$2
    if command -v sysctl >/dev/null 2>&1; then
        sysctl -w "$tune_key=$tune_value" >/dev/null 2>&1
        return $?
    fi
    tune_proc=$(tcp_tune_proc_path "$tune_key")
    [ -w "$tune_proc" ] || return 1
    printf '%s\n' "$tune_value" > "$tune_proc"
}

tcp_tune_normalize_value() {
    printf '%s' "$1" | tr -s '[:space:]' ' ' | sed 's/^ //; s/ $//'
}

tcp_tune_buffer_for_bandwidth() {
    tune_bw=$1
    tune_region=$2
    case "$tune_region" in asia|overseas) ;; *) return 1 ;; esac
    case "$tune_bw" in ''|*[!0-9]*) return 1 ;; esac
    [ "$tune_bw" -ge 1 ] 2>/dev/null && [ "$tune_bw" -le 100000 ] 2>/dev/null || return 1

    if [ "$tune_region" = overseas ]; then
        case "$tune_bw" in
            100) tune_buffer=8 ;;
            200) tune_buffer=16 ;;
            300) tune_buffer=20 ;;
            500) tune_buffer=32 ;;
            700) tune_buffer=48 ;;
            *) 
                if [ "$tune_bw" -lt 270 ]; then tune_buffer=16
                elif [ "$tune_bw" -lt 450 ]; then tune_buffer=20
                elif [ "$tune_bw" -lt 500 ]; then tune_buffer=32
                elif [ "$tune_bw" -lt 900 ]; then tune_buffer=48
                else tune_buffer=64
                fi
                ;;
        esac
    else
        case "$tune_bw" in
            100) tune_buffer=6 ;;
            200) tune_buffer=8 ;;
            300) tune_buffer=10 ;;
            500) tune_buffer=12 ;;
            700) tune_buffer=14 ;;
            1000) tune_buffer=16 ;;
            1500) tune_buffer=20 ;;
            2000) tune_buffer=24 ;;
            2500) tune_buffer=28 ;;
            *)
                if [ "$tune_bw" -lt 270 ]; then tune_buffer=8
                elif [ "$tune_bw" -lt 450 ]; then tune_buffer=10
                elif [ "$tune_bw" -lt 630 ]; then tune_buffer=12
                elif [ "$tune_bw" -lt 900 ]; then tune_buffer=14
                elif [ "$tune_bw" -lt 1350 ]; then tune_buffer=16
                elif [ "$tune_bw" -lt 1800 ]; then tune_buffer=20
                elif [ "$tune_bw" -lt 2250 ]; then tune_buffer=24
                elif [ "$tune_bw" -lt 10000 ]; then tune_buffer=28
                else tune_buffer=32
                fi
                ;;
        esac
    fi
    printf '%s\n' "$tune_buffer"
}

tcp_tune_calculate_tw_buckets() {
    tune_floor=5000
    tune_candidate=0
    tune_ehash=$(tcp_tune_read_value net.ipv4.tcp_ehash_entries 2>/dev/null || true)
    case "$tune_ehash" in ''|*[!0-9]*) tune_ehash= ;; esac
    if [ -n "$tune_ehash" ] && [ "$tune_ehash" -gt 0 ]; then
        tune_candidate=$((tune_ehash / 2))
    else
        tune_current=$(tcp_tune_read_value net.ipv4.tcp_max_tw_buckets 2>/dev/null || true)
        case "$tune_current" in ''|*[!0-9]*) tune_current= ;; esac
        [ -n "$tune_current" ] && tune_candidate=$tune_current
    fi
    if [ "$tune_candidate" -gt "$tune_floor" ]; then
        printf '%s\n' "$tune_candidate"
    else
        printf '%s\n' "$tune_floor"
    fi
}

tcp_tune_calculate_memory() {
    tune_mem_mb=$1
    tune_page_size=${TCP_TUNE_PAGE_SIZE:-}
    case "$tune_page_size" in ''|*[!0-9]*) tune_page_size=$(getconf PAGESIZE 2>/dev/null || printf 4096) ;; esac
    case "$tune_page_size" in ''|*[!0-9]*) tune_page_size=4096 ;; esac
    [ "$tune_page_size" -gt 0 ] || tune_page_size=4096
    tune_pages=$((tune_mem_mb * 1048576 / tune_page_size))
    tune_low=$((tune_pages / 16))
    tune_pressure=$((tune_pages / 8))
    tune_max=$((tune_pages / 4))
    [ "$tune_low" -lt 4096 ] && tune_low=4096
    [ "$tune_pressure" -lt 8192 ] && tune_pressure=8192
    [ "$tune_max" -lt 16384 ] && tune_max=16384
    printf '%s %s %s\n' "$tune_low" "$tune_pressure" "$tune_max"
}

tcp_tune_build_desired() {
    tune_output=$1
    tune_bandwidth=$2
    tune_region=${3:-asia}
    tune_buffer_mb=$(tcp_tune_buffer_for_bandwidth "$tune_bandwidth" "$tune_region") ||
        err '带宽或地区参数无效。用法：
sb-manager tcp-tune apply <Mbps> <asia|overseas>'
    tune_meminfo=${TCP_TUNE_MEMINFO_FILE:-/proc/meminfo}
    tune_mem_kb=$(awk '/^MemTotal:/ {print $2; exit}' "$tune_meminfo" 2>/dev/null || true)
    case "$tune_mem_kb" in ''|*[!0-9]*) err '无法读取物理内存；未修改任何 TCP 参数。' ;; esac
    tune_mem_mb=$((tune_mem_kb / 1024))
    [ "$tune_mem_mb" -gt 0 ] || err '检测到的物理内存为 0；未修改任何 TCP 参数。'
    tune_cap_mb=$((tune_mem_mb / 32))
    [ "$tune_cap_mb" -lt 4 ] && tune_cap_mb=4
    if [ "$tune_buffer_mb" -gt "$tune_cap_mb" ]; then
        warn "物理内存 ${tune_mem_mb}MB，单连接缓冲区按内存 1/32 封顶：${tune_buffer_mb}MB → ${tune_cap_mb}MB。"
        tune_buffer_mb=$tune_cap_mb
    fi
    tune_buffer_bytes=$((tune_buffer_mb * 1048576))
    tune_tcp_mem=$(tcp_tune_calculate_memory "$tune_mem_mb")
    tune_tw_buckets=$(tcp_tune_calculate_tw_buckets)

    cat > "$tune_output" <<EOF
# Managed by sb-manager TCP Tune; do not edit this block manually.
# Bandwidth: ${tune_bandwidth} Mbps | Region: ${tune_region} | RAM: ${tune_mem_mb} MB
# Buffer cap: ${tune_buffer_mb} MB (RAM / 32, minimum 4 MB)
net.core.rmem_max=${tune_buffer_bytes}
net.core.wmem_max=${tune_buffer_bytes}
net.ipv4.tcp_rmem=4096 131072 ${tune_buffer_bytes}
net.ipv4.tcp_wmem=4096 65536 ${tune_buffer_bytes}
net.ipv4.tcp_mem=${tune_tcp_mem}
net.ipv4.tcp_tw_reuse=1
net.ipv4.ip_local_port_range=1024 65535
net.core.somaxconn=4096
net.ipv4.tcp_max_syn_backlog=8192
net.core.netdev_max_backlog=5000
net.ipv4.tcp_slow_start_after_idle=0
net.ipv4.tcp_mtu_probing=1
net.ipv4.tcp_notsent_lowat=4294967295
net.ipv4.tcp_fin_timeout=15
net.ipv4.tcp_max_tw_buckets=${tune_tw_buckets}
net.ipv4.tcp_fastopen=3
net.ipv4.tcp_keepalive_time=300
net.ipv4.tcp_keepalive_intvl=30
net.ipv4.tcp_keepalive_probes=5
net.ipv4.udp_rmem_min=8192
net.ipv4.udp_wmem_min=8192
net.ipv4.tcp_syncookies=1
EOF
    msg "带宽档位：${tune_bandwidth} Mbps；线路：${tune_region}；RAM：${tune_mem_mb} MB；TCP 缓冲区：${tune_buffer_mb} MB。"
}

tcp_tune_restore_one_from_backup() {
    tune_restore_key=$1
    tune_restore_backup=$2
    tune_restore_value=$(awk -F'|' -v key="$tune_restore_key" '$1 == key { print substr($0, index($0, "|") + 1); exit }' "$tune_restore_backup" 2>/dev/null || true)
    [ -n "$tune_restore_value" ] || return 0
    tcp_tune_write_value "$tune_restore_key" "$tune_restore_value" || warn "无法恢复跳过参数的原值：$tune_restore_key"
    return 0
}

tcp_tune_restore_runtime() {
    tune_backup=$1
    [ -s "$tune_backup" ] || return 0
    while IFS='|' read -r tune_key tune_value; do
        case "$tune_key" in ''|'#'*) continue ;; esac
        if ! tcp_tune_write_value "$tune_key" "$tune_value"; then
            warn "无法恢复原参数：$tune_key=$tune_value"
        fi
    done < "$tune_backup"
}

tcp_tune_write_alpine_block() {
    tune_values_file=$1
    tune_target=${TCP_TUNE_ALPINE_SYSCTL_CONF:-/etc/sysctl.conf}
    tune_tmp="${tune_target}.sb-manager-tcp-tune.$$"
    tune_new="${tune_tmp}.new"
    install -d -m 0755 "${tune_target%/*}" || return 1
    [ -f "$tune_target" ] || : > "$tune_target"
    awk '
        $0 == "# BEGIN SB-MANAGER TCP TUNE" { skip=1; next }
        $0 == "# END SB-MANAGER TCP TUNE" { skip=0; next }
        !skip { print }
    ' "$tune_target" > "$tune_tmp" || { rm -f "$tune_tmp"; return 1; }
    {
        cat "$tune_tmp"
        printf '\n%s\n' '# BEGIN SB-MANAGER TCP TUNE'
        cat "$tune_values_file"
        printf '%s\n' '# END SB-MANAGER TCP TUNE'
    } > "$tune_new" || { rm -f "$tune_tmp" "$tune_new"; return 1; }
    chmod --reference="$tune_target" "$tune_new" 2>/dev/null || chmod 0644 "$tune_new"
    mv -f "$tune_new" "$tune_target" || { rm -f "$tune_tmp" "$tune_new"; return 1; }
    rm -f "$tune_tmp"
}

tcp_tune_remove_alpine_block() {
    tune_target=${TCP_TUNE_ALPINE_SYSCTL_CONF:-/etc/sysctl.conf}
    [ -f "$tune_target" ] || return 0
    tune_tmp="${tune_target}.sb-manager-restore.$$"
    awk '
        $0 == "# BEGIN SB-MANAGER TCP TUNE" { skip=1; next }
        $0 == "# END SB-MANAGER TCP TUNE" { skip=0; next }
        !skip { print }
    ' "$tune_target" > "$tune_tmp" || { rm -f "$tune_tmp"; return 1; }
    chmod --reference="$tune_target" "$tune_tmp" 2>/dev/null || chmod 0644 "$tune_tmp"
    mv -f "$tune_tmp" "$tune_target"
}

tcp_tune_apply() {
    need_root
    tune_bandwidth=$1
    tune_region=${2:-asia}
    command -v sysctl >/dev/null 2>&1 || {
        warn '没有检测到 sysctl 命令；请先安装 procps（Debian/Ubuntu）或 busybox-sysctl（Alpine）。'
        return 1
    }
    install -d -m 0750 "$APP_DIR" || return 1
    TCP_TUNE_CONF=${TCP_TUNE_CONF:-${TCP_TUNE_SYSCTL_DIR:-/etc/sysctl.d}/zz-sb-manager-tcp-tune.conf}
    TCP_TUNE_BACKUP_FILE=${TCP_TUNE_BACKUP_FILE:-$APP_DIR/tcp-tune-previous.conf}
    tune_desired="${APP_DIR}/tcp-tune-desired.$$"
    tune_backup_tmp="${TCP_TUNE_BACKUP_FILE}.tmp.$$"
    tune_config_tmp="${APP_DIR}/tcp-tune-config.$$"
    tcp_tune_build_desired "$tune_desired" "$tune_bandwidth" "$tune_region"

    if [ ! -s "$TCP_TUNE_BACKUP_FILE" ]; then
        if [ "$OS_FAMILY" = alpine ] &&
           grep -q '^# BEGIN SB-MANAGER TCP TUNE$' "${TCP_TUNE_ALPINE_SYSCTL_CONF:-/etc/sysctl.conf}" 2>/dev/null; then
            rm -f "$tune_desired"
            warn '发现 Alpine TCP Tune 配置块，但原值备份缺失；为避免覆盖未知原值，已停止。'
            return 1
        elif [ -e "$TCP_TUNE_CONF" ]; then
            rm -f "$tune_desired"
            warn "发现已有 TCP 调优配置 $TCP_TUNE_CONF，但缺少原值备份；为避免覆盖未知设置，已停止。"
            return 1
        fi
    fi

    if [ ! -s "$TCP_TUNE_BACKUP_FILE" ]; then
        tune_alpine_created=0
        if [ "$OS_FAMILY" = alpine ] && [ ! -e "${TCP_TUNE_ALPINE_SYSCTL_CONF:-/etc/sysctl.conf}" ]; then
            tune_alpine_created=1
        fi
        printf '# alpine_sysctl_created=%s\n' "$tune_alpine_created" > "$tune_backup_tmp"
        while IFS='=' read -r tune_key tune_value; do
            case "$tune_key" in ''|'#'*) continue ;; esac
            tune_proc=$(tcp_tune_proc_path "$tune_key")
            [ -e "$tune_proc" ] || continue
            tune_old=$(tcp_tune_read_value "$tune_key" 2>/dev/null || true)
            [ -n "$tune_old" ] || continue
            printf '%s|%s\n' "$tune_key" "$tune_old" >> "$tune_backup_tmp"
        done < "$tune_desired"
        if ! grep -q '|' "$tune_backup_tmp"; then
            rm -f "$tune_desired" "$tune_backup_tmp"
            warn '当前内核没有可读取的 TCP 调优参数；没有修改系统。'
            return 1
        fi
        chmod 0600 "$tune_backup_tmp" || { rm -f "$tune_desired" "$tune_backup_tmp"; return 1; }
        mv -f "$tune_backup_tmp" "$TCP_TUNE_BACKUP_FILE" || { rm -f "$tune_desired" "$tune_backup_tmp"; return 1; }
    fi

    printf '%s\n' '# Managed by sb-manager TCP Tune.' > "$tune_config_tmp"
    tune_applied=0
    tune_skipped=0
    while IFS='=' read -r tune_key tune_value; do
        case "$tune_key" in ''|'#'*) continue ;; esac
        tune_proc=$(tcp_tune_proc_path "$tune_key")
        if [ ! -e "$tune_proc" ]; then
            warn "当前内核不支持 $tune_key，已跳过。"
            tune_skipped=$((tune_skipped + 1))
            continue
        fi
        if tcp_tune_write_value "$tune_key" "$tune_value"; then
            tune_actual=$(tcp_tune_read_value "$tune_key" 2>/dev/null || true)
            if [ "$(tcp_tune_normalize_value "$tune_actual")" = "$(tcp_tune_normalize_value "$tune_value")" ]; then
                printf '%s=%s\n' "$tune_key" "$tune_value" >> "$tune_config_tmp"
                tune_applied=$((tune_applied + 1))
            else
                tcp_tune_restore_one_from_backup "$tune_key" "$TCP_TUNE_BACKUP_FILE" || true
                warn "$tune_key 写入后校验不一致，已恢复该项原值并跳过。"
                tune_skipped=$((tune_skipped + 1))
            fi
        else
            tcp_tune_restore_one_from_backup "$tune_key" "$TCP_TUNE_BACKUP_FILE" || true
            warn "内核拒绝 $tune_key=$tune_value，已恢复该项原值并跳过。"
            tune_skipped=$((tune_skipped + 1))
        fi
    done < "$tune_desired"

    if [ "$tune_applied" -eq 0 ]; then
        tcp_tune_restore_runtime "$TCP_TUNE_BACKUP_FILE"
        rm -f "$tune_desired" "$tune_config_tmp" "$TCP_TUNE_BACKUP_FILE"
        warn '没有任何 TCP 参数成功应用；已恢复原值。'
        return 1
    fi

    if [ "$OS_FAMILY" = alpine ]; then
        if ! tcp_tune_write_alpine_block "$tune_config_tmp"; then
            tcp_tune_restore_runtime "$TCP_TUNE_BACKUP_FILE"
            rm -f "$tune_desired" "$tune_config_tmp" "$TCP_TUNE_BACKUP_FILE"
            warn 'Alpine 持久化配置写入失败，已恢复运行时原值。'
            return 1
        fi
    else
        install -d -m 0755 "${TCP_TUNE_SYSCTL_DIR:-/etc/sysctl.d}" || {
            tcp_tune_restore_runtime "$TCP_TUNE_BACKUP_FILE"
            rm -f "$tune_desired" "$tune_config_tmp" "$TCP_TUNE_BACKUP_FILE"
            return 1
        }
        chmod 0644 "$tune_config_tmp" || {
            tcp_tune_restore_runtime "$TCP_TUNE_BACKUP_FILE"
            rm -f "$tune_desired" "$tune_config_tmp" "$TCP_TUNE_BACKUP_FILE"
            return 1
        }
        mv -f "$tune_config_tmp" "$TCP_TUNE_CONF" || {
            tcp_tune_restore_runtime "$TCP_TUNE_BACKUP_FILE"
            rm -f "$tune_desired" "$tune_config_tmp" "$TCP_TUNE_BACKUP_FILE"
            return 1
        }
    fi
    rm -f "$tune_desired" "$tune_config_tmp"

    if bbr_available; then
        enable_bbr
    else
        warn '当前内核没有 BBR；TCP 缓冲区及队列参数已应用，但拥塞控制算法保持原样。'
    fi
    msg "TCP 调优完成：成功应用 ${tune_applied} 项，跳过 ${tune_skipped} 项。未修改现有 /etc/sysctl.conf（Debian/Ubuntu）及其他 sysctl 文件。"
    tcp_tune_warn_conflicts
}

tcp_tune_warn_conflicts() {
    [ "$OS_FAMILY" = alpine ] && return 0
    tune_own=${TCP_TUNE_CONF:-/etc/sysctl.d/zz-sb-manager-tcp-tune.conf}
    [ -f "$tune_own" ] || return 0
    tune_found=0
    for tune_file in /etc/sysctl.conf /etc/sysctl.d/*.conf /run/sysctl.d/*.conf /usr/lib/sysctl.d/*.conf; do
        [ -f "$tune_file" ] || continue
        [ "$tune_file" = "$tune_own" ] && continue
        if grep -Eq '^[[:space:]]*net\.(core\.(rmem_max|wmem_max|somaxconn|netdev_max_backlog)|ipv4\.(tcp_(rmem|wmem|mem|tw_reuse|max_syn_backlog|slow_start_after_idle|mtu_probing|notsent_lowat|fin_timeout|max_tw_buckets|fastopen|keepalive_time|keepalive_intvl|keepalive_probes|syncookies)|ip_local_port_range|udp_(rmem_min|wmem_min)))[[:space:]]*=' "$tune_file" 2>/dev/null; then
            warn "发现可能覆盖 TCP 调优参数的外部配置：$tune_file（未自动修改该文件）。"
            tune_found=1
        fi
    done
    [ "$tune_found" -eq 0 ] || warn '如重启后参数与当前值不同，请检查上面列出的外部 sysctl 配置优先级。'
    return 0
}

tcp_tune_restore() {
    need_root
    TCP_TUNE_CONF=${TCP_TUNE_CONF:-/etc/sysctl.d/zz-sb-manager-tcp-tune.conf}
    TCP_TUNE_BACKUP_FILE=${TCP_TUNE_BACKUP_FILE:-$APP_DIR/tcp-tune-previous.conf}
    if [ ! -s "$TCP_TUNE_BACKUP_FILE" ]; then
        if [ "$OS_FAMILY" = alpine ] &&
           grep -q '^# BEGIN SB-MANAGER TCP TUNE$' "${TCP_TUNE_ALPINE_SYSCTL_CONF:-/etc/sysctl.conf}" 2>/dev/null; then
            warn '发现 Alpine TCP Tune 配置块，但原值备份缺失；为避免猜测用户原配置，不会删除或覆盖。'
            return 1
        elif [ -e "$TCP_TUNE_CONF" ]; then
            warn "存在 $TCP_TUNE_CONF，但没有原值备份；为避免猜测用户原配置，不会删除或覆盖。"
            return 1
        fi
        msg '没有发现由 Jiedian TCP Tune 创建的配置。'
        return 0
    fi
    tcp_tune_restore_runtime "$TCP_TUNE_BACKUP_FILE"
    if [ "$OS_FAMILY" = alpine ]; then
        tune_created=$(sed -n 's/^# alpine_sysctl_created=//p' "$TCP_TUNE_BACKUP_FILE" | tail -n 1)
        tcp_tune_remove_alpine_block || { warn '无法移除 Alpine TCP Tune 配置块。'; return 1; }
        tune_target=${TCP_TUNE_ALPINE_SYSCTL_CONF:-/etc/sysctl.conf}
        if [ "$tune_created" = 1 ] && [ -f "$tune_target" ] &&
           ! grep -q '[^[:space:]]' "$tune_target"; then
            rm -f "$tune_target"
        fi
    else
        rm -f "$TCP_TUNE_CONF"
    fi
    tune_restored="${TCP_TUNE_BACKUP_FILE}.restored.$(date -u +%Y%m%dT%H%M%SZ)"
    mv -f "$TCP_TUNE_BACKUP_FILE" "$tune_restored" || warn "无法移动备份文件；仍保留在 $TCP_TUNE_BACKUP_FILE"
    msg "TCP 调优已恢复原始运行时参数，并移除 Jiedian 持久化配置。原值快照保留：$tune_restored"
    msg '注意：现有 BBR 启用状态由独立的 sb-manager BBR 功能管理，本命令不会卸载内核或关闭 BBR。'
}

tcp_tune_status() {
    TCP_TUNE_CONF=${TCP_TUNE_CONF:-/etc/sysctl.d/zz-sb-manager-tcp-tune.conf}
    TCP_TUNE_BACKUP_FILE=${TCP_TUNE_BACKUP_FILE:-$APP_DIR/tcp-tune-previous.conf}
    printf '\n========== TCP 网络调优状态 ==========\n'
    printf '内核：%s\n' "$(uname -r 2>/dev/null || printf unknown)"
    printf '拥塞控制：%s\n' "$(tcp_tune_read_value net.ipv4.tcp_congestion_control 2>/dev/null || printf unknown)"
    printf '默认 qdisc：%s\n' "$(tcp_tune_read_value net.core.default_qdisc 2>/dev/null || printf unknown)"
    for tune_key in net.core.rmem_max net.core.wmem_max net.ipv4.tcp_rmem net.ipv4.tcp_wmem net.ipv4.tcp_mem net.core.somaxconn net.ipv4.tcp_max_syn_backlog net.core.netdev_max_backlog net.ipv4.tcp_mtu_probing net.ipv4.tcp_max_tw_buckets net.ipv4.tcp_fastopen; do
        printf '%-38s %s\n' "$tune_key" "$(tcp_tune_read_value "$tune_key" 2>/dev/null || printf unsupported)"
    done
    if [ "$OS_FAMILY" = alpine ]; then
        if grep -q '^# BEGIN SB-MANAGER TCP TUNE$' "${TCP_TUNE_ALPINE_SYSCTL_CONF:-/etc/sysctl.conf}" 2>/dev/null; then
            printf '持久化配置：Alpine /etc/sysctl.conf managed block\n'
        else
            printf '持久化配置：未启用\n'
        fi
    elif [ -f "$TCP_TUNE_CONF" ]; then
        printf '持久化配置：%s\n' "$TCP_TUNE_CONF"
    else
        printf '持久化配置：未启用\n'
    fi
    [ -s "$TCP_TUNE_BACKUP_FILE" ] && printf '原值备份：%s\n' "$TCP_TUNE_BACKUP_FILE" || printf '原值备份：无\n'
}

tcp_tune_command() {
    tune_action=${1:-status}
    [ "$#" -gt 0 ] && shift || true
    case "$tune_action" in
        status)
            tcp_tune_status
            ;;
        apply)
            tune_bandwidth=${1:-}
            tune_region=${2:-}
            if [ -z "$tune_bandwidth" ]; then
                printf '输入 VPS 带宽（Mbps，例如 500、1000、2000）：'
                IFS= read -r tune_bandwidth || tune_bandwidth=
            fi
            if [ -z "$tune_region" ]; then
                printf '线路地区：1 亚太（默认）  2 美国/欧洲：'
                IFS= read -r tune_region_choice || tune_region_choice=1
                case "$tune_region_choice" in 2) tune_region=overseas ;; *) tune_region=asia ;; esac
            fi
            tcp_tune_apply "$tune_bandwidth" "$tune_region"
            ;;
        restore)
            printf '确认恢复 TCP 调优前的原始参数？(y/N)：'
            IFS= read -r tune_confirm || tune_confirm=n
            case "$tune_confirm" in
                y|Y|yes|YES) tcp_tune_restore ;;
                *) msg '已取消恢复。' ;;
            esac
            ;;
        help|-h|--help)
            cat <<'EOF'
用法：
  sb-manager tcp-tune status
  sb-manager tcp-tune apply <带宽Mbps> [asia|overseas]
  sb-manager tcp-tune restore

示例：
  sb-manager tcp-tune apply 1000 asia
  sb-manager tcp-tune apply 500 overseas
EOF
            ;;
        *)
            err '未知 TCP 调优命令。执行
sb-manager tcp-tune help'
            ;;
    esac
}

tcp_tune_menu() {
    tcp_tune_status
    printf '\nTCP 调优：1应用/更新 2查看状态 3恢复原参数 0返回：'
    IFS= read -r tune_choice || tune_choice=0
    case "$tune_choice" in
        1) tcp_tune_command apply ;;
        2) tcp_tune_status ;;
        3) tcp_tune_command restore ;;
        0) return 0 ;;
        *) warn '无效选项。' ;;
    esac
}
# END SB-MANAGER TCP TUNE


valid_argo_token() {
    token_value=$1
    [ "${#token_value}" -ge 40 ] && [ "${#token_value}" -le 8192 ] || return 1
    case "$token_value" in eyJ*) ;; *) return 1 ;; esac
    case "$token_value" in *[!A-Za-z0-9+/=_-]*) return 1 ;; esac
    return 0
}

manager_show_version() {
    current_version=$(sed -n 's/^# PROJECT_VERSION=//p' "$0" | head -n 1)
    [ -n "$current_version" ] || current_version=unknown
    printf 'Jiedian Manager %s\n' "$current_version"
}

manager_file_sha256() {
    if command -v sha256sum >/dev/null 2>&1; then
        manager_checksum=$(sha256sum "$1") || return 1
    else
        manager_checksum=$(busybox sha256sum "$1") || return 1
    fi
    printf '%s\n' "${manager_checksum%% *}"
}

manager_update() (
    need_root
    update_mode=${1:-install}
    update_usage='用法：
sb-manager update [--check]'
    [ "$#" -le 1 ] || err "$update_usage"
    case "$update_mode" in install|--check) ;; *) err "$update_usage" ;; esac
    command -v jq >/dev/null 2>&1 || err '缺少 jq；Debian/Ubuntu 使用 apt-get install -y jq，Alpine 使用 apk add jq。'
    if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
        err '缺少 curl 或 wget；请先安装其中一个。'
    fi
    if ! command -v sha256sum >/dev/null 2>&1 && ! command -v busybox >/dev/null 2>&1; then
        err '缺少 SHA-256 校验工具；拒绝更新。'
    fi

    manager_path=$(manager_command_path) || err '无法解析现有 sb-manager 命令路径。'
    [ -f "$manager_path" ] || err "当前安装路径不存在：$manager_path"
    update_dir=$(mktemp -d "${TMPDIR:-/tmp}/sb-manager-update.XXXXXX") || err '无法创建更新临时目录。'
    manager_tmp=''
    update_cleanup() {
        [ -z "$manager_tmp" ] || rm -f "$manager_tmp"
        rm -rf "$update_dir"
    }
    trap update_cleanup 0
    trap '' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM

    manifest="$update_dir/release.json"
    candidate="$update_dir/sb-manager-debian-alpine.sh"
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 10 --max-time 60 "$MANAGER_RELEASE_URL" -o "$manifest" || err '无法下载 release.json；请确认已将本版发布到 GitHub main。'
    else
        wget -q -T 60 -O "$manifest" "$MANAGER_RELEASE_URL" || err '无法下载 release.json；请确认已将本版发布到 GitHub main。'
    fi
    jq -e 'type == "object" and (.version|type=="string") and (.sha256|type=="string" and test("^[0-9a-f]{64}$")) and (.manager_url|type=="string")' "$manifest" >/dev/null 2>&1 || err 'release.json 格式无效。'

    remote_version=$(jq -r '.version' "$manifest")
    expected_hash=$(jq -r '.sha256' "$manifest")
    manager_url=$(jq -r '.manager_url' "$manifest")
    case "$remote_version" in *[!0-9.]*|'') err 'release.json 中的版本号无效。' ;; esac
    expected_manager_url="$MANAGER_RAW_BASE/sb-manager-debian-alpine.sh"
    manager_url_base=${manager_url%%\?*}
    if [ "$manager_url" != "$manager_url_base" ]; then
        manager_url_query=${manager_url#*\?}
        case "$manager_url_query" in
            v=*) manager_url_cache_buster=${manager_url_query#v=} ;;
            *) err 'release.json 中的管理器 URL 查询参数无效。' ;;
        esac
        case "$manager_url_cache_buster" in
            ''|*[!A-Za-z0-9._-]*) err 'release.json 中的管理器 URL 缓存参数无效。' ;;
        esac
    fi
    [ "$manager_url_base" = "$expected_manager_url" ] || err 'release.json 中的管理器 URL 不在可信仓库固定路径。'
    # Ignore only the validated cache-buster. The downloader appends its own
    # version query so a manifest cannot redirect or smuggle another URL.
    manager_url=$expected_manager_url
    current_version=$(sed -n 's/^# PROJECT_VERSION=//p' "$manager_path" | head -n 1)

    printf '当前版本：%s\n远端版本：%s\n' "${current_version:-unknown}" "$remote_version"
    if printf '%s\n' "$current_version" "$remote_version" | grep -Eqv '^[0-9]+\.[0-9]+\.[0-9]+$'; then
        err '当前或远端版本不是标准 x.y.z 格式，拒绝自动更新。'
    fi
    if [ "$remote_version" = "$current_version" ]; then
        installed_hash=$(manager_file_sha256 "$manager_path") || err '无法校验本机管理器。'
        if [ "$installed_hash" = "$expected_hash" ]; then
            msg '当前已经是最新版本。'
            return 0
        fi
        msg '版本相同，但本机管理器 SHA-256 与发布清单不同。'
    elif ! awk -v current="$current_version" -v candidate="$remote_version" 'BEGIN { split(current,a,"."); split(candidate,b,"."); for (i=1;i<=3;i++) { if ((b[i]+0)>(a[i]+0)) exit 0; if ((b[i]+0)<(a[i]+0)) exit 1 } exit 1 }'; then
        if [ "$update_mode" = --check ]; then
            msg '本机版本不低于远端版本；不会执行降级。'
            return 0
        fi
        err '远端版本不高于本机版本，拒绝降级。'
    fi
    if [ "$update_mode" = --check ]; then
        msg '发现可用更新；未修改任何文件。'
        return 0
    fi

    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 10 --max-time 180 "${manager_url}?v=${remote_version}" -o "$candidate" || err '下载新版管理器失败。'
    else
        wget -q -T 180 -O "$candidate" "${manager_url}?v=${remote_version}" || err '下载新版管理器失败。'
    fi
    [ -s "$candidate" ] || err '下载的新管理器文件为空。'
    [ "$(head -n 1 "$candidate")" = '#!/bin/sh' ] || err '下载内容不是预期的 Shell 脚本。'
    actual_hash=$(manager_file_sha256 "$candidate") || err '无法计算新版管理器 SHA-256。'
    [ "$actual_hash" = "$expected_hash" ] || err "SHA-256 校验失败。期望：$expected_hash；实际：$actual_hash"
    sh -n "$candidate" || err '新版管理器 Shell 语法检查失败。'
    candidate_version=$(sed -n 's/^# PROJECT_VERSION=//p' "$candidate" | head -n 1)
    [ "$candidate_version" = "$remote_version" ] || err 'release.json 版本与下载脚本版本不一致。'

    [ "$(sh "$candidate" version)" = "Jiedian Manager $remote_version" ] || err '新版管理器无法报告预期版本。'
    manager_tmp=$(mktemp "${manager_path}.new.XXXXXX") || err '无法创建管理器更新文件。'
    install -m 0700 "$candidate" "$manager_tmp" || err '无法准备新版管理器。'
    backup=$(mktemp "${manager_path}.backup.$(date -u +%Y%m%dT%H%M%SZ).XXXXXX") || err '无法创建管理器备份文件。'
    if ! cp -p "$manager_path" "$backup"; then
        rm -f "$backup"
        err '无法备份当前管理器。'
    fi
    mv -f "$manager_tmp" "$manager_path" || err "无法替换管理器，旧版备份位于 $backup。"
    msg "更新成功：$current_version -> $remote_version"
    printf '旧版备份：%s\n' "$backup"
    printf '%s\n' '使用新版管理器覆盖应用现有节点配置：sb-manager install'
    printf '%s\n' '检查 WARP 分流状态：sb-manager warp diagnose'
)

update_and_apply() {
    manager_state_is_valid || { warn '需要有效的 manager.json 才能应用更新。'; return 1; }
    manager_target=$(manager_command_path) || return 1
    manager_update install || return 1
    release_manager_lock
    exec sh "$manager_target" install
}

valid_domain() {
    v=$1
    [ -n "$v" ] || return 1
    [ "${#v}" -le 253 ] || return 1
    case "$v" in *[!A-Za-z0-9.-]*|.*|*..*|*.) return 1 ;; esac
    case "$v" in *-.*|*.-* ) return 1 ;; esac
    printf '%s\n' "$v" | awk -F. 'NF >= 2 { for (i=1;i<=NF;i++) if (length($i)<1 || length($i)>63 || $i ~ /^-/ || $i ~ /-$/) exit 1; exit 0 } { exit 1 }'
}

valid_cert_domain() {
    valid_domain "$1" || return 1
    # Do not let the known Reality default / third-party examples be mistaken
    # for a certificate hostname. Reality SNI is validated separately.
    cert_domain_lc=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
    case "$cert_domain_lc" in
        bing.com|www.bing.com|microsoft.com|www.microsoft.com) return 1 ;;
    esac
    # A dotted numeric address is not a DNS hostname suitable for a public TLS certificate.
    case "$1" in *[!0-9.]*) return 0 ;; *) return 1 ;; esac
}

# Ensure a certificate hostname is a subdomain of the Cloudflare zone the
# operator actually controls. This catches common mistakes such as entering
# www.bing.com as the TLS certificate domain while managing example.com.
domain_belongs_to_zone() {
    cert_domain=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
    zone_domain=$(printf '%s' "$2" | tr '[:upper:]' '[:lower:]')
    [ -n "$cert_domain" ] && [ -n "$zone_domain" ] || return 1
    case "$cert_domain" in
        "$zone_domain"|*."$zone_domain") return 0 ;;
        *) return 1 ;;
    esac
}

cert_matches_domain() {
    [ -n "${1:-}" ] && [ -r "$1" ] && [ -n "${2:-}" ] || return 1
    cert_host_out=$(openssl x509 -in "$1" -noout -checkhost "$2" 2>/dev/null) || return 1
    case "$cert_host_out" in
        *'does match certificate'*) return 0 ;;
        *) return 1 ;;
    esac
}

valid_host() {
    v=$1
    [ -n "$v" ] || return 1
    [ "${#v}" -le 253 ] || return 1
    case "$v" in *[!A-Za-z0-9.:-]*|.*|*..*|*.) return 1 ;; esac
    return 0
}

valid_main_address() {
    case "$1" in *:*) return 1 ;; esac
    valid_host "$1"
}

valid_ipv4_address() {
    printf '%s\n' "$1" | awk -F. 'NF == 4 {
        for (i = 1; i <= NF; i++) if ($i !~ /^[0-9]+$/ || length($i) > 3 || $i > 255) next
        valid = 1
    } END { exit !(NR == 1 && valid) }'
}

valid_ipv6_literal() {
    printf '%s\n' "$1" | awk '
      function group_ok(g) { return length(g) >= 1 && length(g) <= 4 && g ~ /^[0-9A-Fa-f]+$/ }
      {
        s=$0
        if (s ~ /\./) {
          ipv4_start=match(s, /[^:]+$/)
          if (ipv4_start <= 1 || split(substr(s,ipv4_start),octets,/[.]/) != 4) exit 1
          for (octet_index=1;octet_index<=4;octet_index++) {
            octet=octets[octet_index]
            if (octet !~ /^(0|[1-9][0-9]*)$/ || length(octet) > 3 || octet+0 > 255) exit 1
          }
          s=substr(s,1,ipv4_start-1) sprintf("%x:%x",256*octets[1]+octets[2],256*octets[3]+octets[4])
        }
        if (s !~ /^[0-9A-Fa-f:]+$/ || s ~ /:::/) exit 1
        d=index(s,"::")
        n=0
        if (d > 0) {
          left=substr(s,1,d-1); right=substr(s,d+2)
          if (index(right,"::") > 0) exit 1
          if (left != "") { nl=split(left,a,":"); n+=nl; for(i=1;i<=nl;i++) if(!group_ok(a[i])) exit 1 }
          if (right != "") { nr=split(right,b,":"); n+=nr; for(i=1;i<=nr;i++) if(!group_ok(b[i])) exit 1 }
          if (n >= 8) exit 1
        } else {
          n=split(s,a,":")
          if (n != 8) exit 1
          for(i=1;i<=n;i++) if(!group_ok(a[i])) exit 1
        }
        exit 0
      }
    '
}

valid_ipv6_address() {
    valid_ipv6_literal "$1" || return 1
    command -v ip >/dev/null 2>&1 || return 1
    ip -6 route get "$1" >/dev/null 2>&1
}

valid_port() {
    p=$1
    case "$p" in ''|*[!0-9]*) return 1 ;; esac
    [ "$p" -ge 1024 ] 2>/dev/null && [ "$p" -le 65535 ] 2>/dev/null
}

port_listening() {
    p=$1
    if ss -H -lnt 2>/dev/null | awk -v suffix=":$p" '$4 ~ (suffix "$") {found=1} END {exit !found}'; then return 0; fi
    [ "${check_udp_port:-0}" = 1 ] &&
        ss -H -lnu 2>/dev/null | awk -v suffix=":$p" '$4 ~ (suffix "$") {found=1} END {exit !found}'
}

random_between() {
    min=$1
    max=$2
    span=$((max - min + 1))
    random_value=$(od -An -N2 -tu2 /dev/urandom 2>/dev/null | tr -d '[:space:]')
    case "$random_value" in ''|*[!0-9]*) return 1 ;; esac
    printf '%s\n' "$((min + (random_value % span)))"
}

port_is_available() {
    candidate=$1
    shift
    for blocked in "$@"; do
        [ -n "$blocked" ] || continue
        [ "$candidate" = "$blocked" ] && return 1
    done
    port_listening "$candidate" && return 1
    return 0
}

pick_random_range_port() {
    min=$1
    max=$2
    shift 2
    tries=0
    while [ "$tries" -lt 1000 ]; do
        candidate=$(random_between "$min" "$max") || return 1
        if port_is_available "$candidate" "$@"; then
            printf '%s\n' "$candidate"
            return 0
        fi
        tries=$((tries + 1))
    done
    return 1
}

pick_random_ws_port() {
    if [ "${NODE_PORT_RANGE_ACTIVE:-0}" -eq 1 ]; then
        pick_random_range_port "${NODE_PORT_MIN:-10000}" "${NODE_PORT_MAX:-65535}" "$@"
        return $?
    fi
    available_ws_ports=""
    for ws_candidate in 2053 2083 2087 2096 8443; do
        if port_is_available "$ws_candidate" "$@"; then
            available_ws_ports="$available_ws_ports $ws_candidate"
        fi
    done
    set -- $available_ws_ports
    [ "$#" -gt 0 ] || return 1
    index=$(random_between 0 "$(($# - 1))") || return 1
    shift "$index"
    printf '%s\n' "$1"
}

manual_port_available() {
    candidate=$1
    shift
    if port_listening "$candidate"; then
        for old_port in "$@"; do
            [ -n "$old_port" ] || continue
            [ "$candidate" = "$old_port" ] && return 0
        done
        return 1
    fi
    return 0
}

normalize_optional_port() {
    port_input=$(trim_value "$1")
    [ -n "$port_input" ] || return 0
    valid_port "$port_input" || err "$2 端口必须是 1024–65535 的整数。"
    printf '%s\n' "$port_input" | sed 's/^0*//'
}

requested_or_random_port() {
    requested_port=$1
    protocol_name=$2
    shift 2
    if [ -n "$requested_port" ]; then
        case "$requested_port" in *[!0-9]*|'') err "$protocol_name 端口必须是数字。" ;; esac
        if [ "${NODE_PORT_RANGE_ACTIVE:-0}" -eq 1 ] && { [ "$requested_port" -lt "${NODE_PORT_MIN:-10000}" ] || [ "$requested_port" -gt "${NODE_PORT_MAX:-65535}" ]; }; then
            err "$protocol_name 端口必须位于当前落地映射范围 ${NODE_PORT_MIN:-10000}-${NODE_PORT_MAX:-65535}。"
        fi
        printf '%s\n' "$requested_port"
    elif [ "$protocol_name" = 'VLESS WS TLS' ]; then
        pick_random_ws_port "$@" || err 'WS TLS 无可用的 Cloudflare HTTPS 代理端口（2053、2083、2087、2096、8443）。DNS Only 直连时可手动指定 1024–65535 中的空闲端口。'
    else
        pick_random_range_port "${NODE_PORT_MIN:-10000}" "${NODE_PORT_MAX:-65535}" "$@" || err "无法为 $protocol_name 分配可用的随机端口。"
    fi
}

remembered_port() {
    history_key=$1
    history_udp=$2
    shift 2
    remembered=$(jq -nr --argjson history "$PORT_HISTORY" --arg key "$history_key" '$history[$key] // empty') || return 1
    [ -n "$remembered" ] && check_udp_port="$history_udp" port_is_available "$remembered" "$@" || return 1
    printf '%s\n' "$remembered"
}

reserve_history_port() {
    history_choice=""
    if [ "$1" = 1 ] && [ -z "$2" ]; then
        history_choice=$(remembered_port "$3" "$4" $reserved_ports) || return 0
        reserved_ports="$reserved_ports $history_choice"
    fi
}

assign_ports() {
    TROJAN_PORT=$(normalize_optional_port "${TROJAN_PORT:-}" 'Trojan') || exit 1
    [ "${ENABLE_TROJAN:-0}" = 1 ] || TROJAN_PORT=""
    ANYTLS_PORT=$(normalize_optional_port "$ANYTLS_PORT" 'AnyTLS') || exit 1
    SS2022_PORT=$(normalize_optional_port "$SS2022_PORT" 'Shadowsocks 2022') || exit 1
    ARGO_PORT=$(normalize_optional_port "$ARGO_PORT" 'VLESS WS Argo') || exit 1
    WS_PORT=$(normalize_optional_port "$WS_PORT" 'VLESS WS TLS') || exit 1
    REALITY_PORT=$(normalize_optional_port "$REALITY_PORT" 'VLESS Reality') || exit 1
    NAIVE_PORT=$(normalize_optional_port "$NAIVE_PORT" 'NaiveProxy') || exit 1
    ANYREALITY_PORT=$(normalize_optional_port "$ANYREALITY_PORT" 'AnyTLS + Reality') || exit 1
    SNELL_V6_PORT=$(normalize_optional_port "$SNELL_V6_PORT" 'Snell v6') || exit 1
    TUIC_PORT=$(normalize_optional_port "$TUIC_PORT" 'TUIC v5') || exit 1

    [ "$ENABLE_ANYTLS" = 1 ] || ANYTLS_PORT=""
    [ "$ENABLE_WS_TLS" = 1 ] || WS_PORT=""
    [ "$ENABLE_WS_ARGO" = 1 ] || ARGO_PORT=""
    [ "$ENABLE_SS2022" = 1 ] || SS2022_PORT=""
    [ "$ENABLE_VLESS_REALITY" = 1 ] || REALITY_PORT=""
    [ "$ENABLE_NAIVE" = 1 ] || NAIVE_PORT=""
    [ "$ENABLE_ANYTLS_REALITY" = 1 ] || ANYREALITY_PORT=""
    [ "$ENABLE_SNELL_V6" = 1 ] || SNELL_V6_PORT=""
    [ "$ENABLE_TUIC" = 1 ] || TUIC_PORT=""

    used_ports="${TSUBASA_PORT:-}"
    reserved_ports="${TSUBASA_PORT:-}"
    if [ "${web_schema:-}" = 7 ] || [ "${web_schema:-}" = 8 ] || [ "${web_schema:-}" = 9 ] || [ "${web_schema:-}" = 10 ] || [ "${web_schema:-}" = 11 ] || [ "$PORT_HISTORY" != '{}' ]; then
        reserved_ports="$TROJAN_PORT $ANYTLS_PORT $WS_PORT $ARGO_PORT $REALITY_PORT $NAIVE_PORT $ANYREALITY_PORT $SS2022_PORT $SNELL_V6_PORT $TUIC_PORT ${TSUBASA_PORT:-}"
    fi
    if [ "$PORT_HISTORY" != '{}' ] && [ "${web_replace_config:-0}" = 0 ]; then
        reserve_history_port "$ENABLE_ANYTLS" "$ANYTLS_PORT" anytls 0; ANYTLS_PORT=${history_choice:-$ANYTLS_PORT}
        reserve_history_port "${ENABLE_TROJAN:-0}" "$TROJAN_PORT" trojan 0; TROJAN_PORT=${history_choice:-$TROJAN_PORT}
        reserve_history_port "$ENABLE_WS_TLS" "$WS_PORT" ws_tls 0; WS_PORT=${history_choice:-$WS_PORT}
        reserve_history_port "$ENABLE_WS_ARGO" "$ARGO_PORT" ws_argo 0; ARGO_PORT=${history_choice:-$ARGO_PORT}
        reserve_history_port "$ENABLE_VLESS_REALITY" "$REALITY_PORT" vless_reality 0; REALITY_PORT=${history_choice:-$REALITY_PORT}
        reserve_history_port "$ENABLE_NAIVE" "$NAIVE_PORT" naive 0; NAIVE_PORT=${history_choice:-$NAIVE_PORT}
        reserve_history_port "$ENABLE_ANYTLS_REALITY" "$ANYREALITY_PORT" anytls_reality 0; ANYREALITY_PORT=${history_choice:-$ANYREALITY_PORT}
        reserve_history_port "$ENABLE_SS2022" "$SS2022_PORT" ss2022 1; SS2022_PORT=${history_choice:-$SS2022_PORT}
        reserve_history_port "$ENABLE_SNELL_V6" "$SNELL_V6_PORT" snell_v6 0; SNELL_V6_PORT=${history_choice:-$SNELL_V6_PORT}
        reserve_history_port "$ENABLE_TUIC" "$TUIC_PORT" tuic 1; TUIC_PORT=${history_choice:-$TUIC_PORT}
    fi
    PORT_FALLBACK_USED=0
    for protocol_name in 'Trojan' 'AnyTLS' 'VLESS WS TLS' 'VLESS WS Argo' 'VLESS Reality' 'NaiveProxy' 'AnyTLS + Reality' 'Shadowsocks 2022' 'Snell v6' 'TUIC v5'; do
        case "$protocol_name" in
            'AnyTLS') enabled=$ENABLE_ANYTLS; item_port=$ANYTLS_PORT ;;
            'Trojan') enabled=${ENABLE_TROJAN:-0}; item_port=$TROJAN_PORT ;;
            'VLESS WS TLS') enabled=$ENABLE_WS_TLS; item_port=$WS_PORT ;;
            'VLESS WS Argo') enabled=$ENABLE_WS_ARGO; item_port=$ARGO_PORT ;;
            'Shadowsocks 2022') enabled=$ENABLE_SS2022; item_port=$SS2022_PORT ;;
            'VLESS Reality') enabled=$ENABLE_VLESS_REALITY; item_port=$REALITY_PORT ;;
            'NaiveProxy') enabled=$ENABLE_NAIVE; item_port=$NAIVE_PORT ;;
            'AnyTLS + Reality') enabled=$ENABLE_ANYTLS_REALITY; item_port=$ANYREALITY_PORT ;;
            'Snell v6') enabled=$ENABLE_SNELL_V6; item_port=$SNELL_V6_PORT ;;
            'TUIC v5') enabled=$ENABLE_TUIC; item_port=$TUIC_PORT ;;
        esac
        [ "$enabled" = 1 ] || continue

        if [ -n "$item_port" ]; then
            case " $used_ports " in
                *" $item_port "*)
                    [ "${web_schema:-}" != 7 ] && [ "${web_schema:-}" != 8 ] && [ "${web_schema:-}" != 9 ] && [ "${web_schema:-}" != 10 ] && [ "${web_schema:-}" != 11 ] && [ "${web_schema:-}" != 12 ] && [ "${web_schema:-}" != 13 ] || err "$protocol_name 的端口 $item_port 与其他所选协议重复。请修改网页端口后重试。"
                    warn "$protocol_name 指定端口 $item_port 与已选择协议重复；将自动随机分配。"
                    item_port=""
                    PORT_FALLBACK_USED=1
                    ;;
                *)
                    if ! check_udp_port="$([ "$protocol_name" = 'Shadowsocks 2022' ] || [ "$protocol_name" = 'TUIC v5' ] && printf 1 || printf 0)" manual_port_available "$item_port" \
                        "$PREVIOUS_ANYTLS_PORT" "$PREVIOUS_WS_PORT" "$PREVIOUS_REALITY_PORT" \
                        "$PREVIOUS_NAIVE_PORT" "$PREVIOUS_ANYREALITY_PORT" "${PREVIOUS_ARGO_PORT:-}" "${PREVIOUS_SS2022_PORT:-}" "${PREVIOUS_SNELL_V6_PORT:-}" "${PREVIOUS_TROJAN_PORT:-}" "${PREVIOUS_TUIC_PORT:-}" "${TSUBASA_PORT:-}"; then
                        [ "${web_schema:-}" != 7 ] && [ "${web_schema:-}" != 8 ] && [ "${web_schema:-}" != 9 ] && [ "${web_schema:-}" != 10 ] && [ "${web_schema:-}" != 11 ] && [ "${web_schema:-}" != 12 ] && [ "${web_schema:-}" != 13 ] || err "$protocol_name 的端口 $item_port 已被占用。请修改网页端口后重试。"
                        warn "$protocol_name 指定 TCP 端口 $item_port 已被其他程序占用；将自动随机分配。"
                        item_port=""
                        PORT_FALLBACK_USED=1
                    fi
                    ;;
            esac
        fi

        if [ -z "$item_port" ]; then
            case "$protocol_name" in
                'VLESS WS TLS') item_port=$(pick_random_ws_port $used_ports $reserved_ports) || err 'WS TLS 无可用的 Cloudflare HTTPS 代理端口。' ;;
                'Shadowsocks 2022') item_port=$(check_udp_port=1 pick_random_range_port "${NODE_PORT_MIN:-10000}" "${NODE_PORT_MAX:-65535}" $used_ports $reserved_ports) || err '无法为 Shadowsocks 2022 分配空闲 TCP/UDP 端口。' ;;
                'TUIC v5') item_port=$(check_udp_port=1 pick_random_range_port "${NODE_PORT_MIN:-10000}" "${NODE_PORT_MAX:-65535}" $used_ports $reserved_ports) || err '无法为 TUIC v5 分配空闲 UDP 端口。' ;;
                'VLESS WS Argo') item_port=$(pick_random_range_port "${NODE_PORT_MIN:-10000}" "${NODE_PORT_MAX:-65535}" $used_ports $reserved_ports) || err '无法为 Argo 本机 WS 分配空闲端口。' ;;
                *) item_port=$(pick_random_range_port "${NODE_PORT_MIN:-10000}" "${NODE_PORT_MAX:-65535}" $used_ports $reserved_ports) || err "无法为 $protocol_name 分配可用端口。" ;;
            esac
        fi
        used_ports="$used_ports $item_port"
        case "$protocol_name" in
            'AnyTLS') ANYTLS_PORT=$item_port ;;
            'Trojan') TROJAN_PORT=$item_port ;;
            'VLESS WS TLS') WS_PORT=$item_port ;;
            'VLESS WS Argo') ARGO_PORT=$item_port ;;
            'Shadowsocks 2022') SS2022_PORT=$item_port ;;
            'VLESS Reality') REALITY_PORT=$item_port ;;
            'NaiveProxy') NAIVE_PORT=$item_port ;;
            'AnyTLS + Reality') ANYREALITY_PORT=$item_port ;;
            'Snell v6') SNELL_V6_PORT=$item_port ;;
            'TUIC v5') TUIC_PORT=$item_port ;;
        esac
    done

    msg "已选择协议端口：Trojan=${TROJAN_PORT:-未安装}，AnyTLS=${ANYTLS_PORT:-未安装}，WS TLS=${WS_PORT:-未安装}，Argo=${ARGO_PORT:-未安装}，VLESS Reality=${REALITY_PORT:-未安装}，NaiveProxy=${NAIVE_PORT:-未安装}，AnyTLS Reality=${ANYREALITY_PORT:-未安装}，Shadowsocks 2022=${SS2022_PORT:-未安装}，Snell v6=${SNELL_V6_PORT:-未安装}，TUIC=${TUIC_PORT:-未安装}"
    if [ "$PORT_FALLBACK_USED" -eq 1 ]; then
        warn '至少一个手动端口发生冲突，已自动改用空闲随机端口。请检查 NAT 映射和防火墙。'
    fi
}

ask_ports() {
    if [ "${ENABLE_TROJAN:-0}" = 1 ]; then
        ask_value 'Trojan TCP 端口（留空自动分配）' "${TROJAN_PORT:-}"
        TROJAN_PORT=$REPLY
    fi
    msg '端口留空时优先沿用上次端口，没有可用记录则自动分配；手动填写范围为 1024–65535。'
    if [ "$ENABLE_ANYTLS" = 1 ]; then
        ask_value 'AnyTLS TCP 端口（留空随机选 10000–65535）' "${ANYTLS_PORT:-}"
        ANYTLS_PORT=$REPLY
    else ANYTLS_PORT=""; fi
    if [ "$ENABLE_WS_TLS" = 1 ]; then
        ask_value '直连 VLESS WS TLS TCP 端口（留空自动分配 Cloudflare 支持端口）' "${WS_PORT:-}"
        WS_PORT=$REPLY
    else WS_PORT=""; fi
    if [ "$ENABLE_WS_ARGO" = 1 ]; then
        ask_value 'Argo 本机 WS 端口（留空自动分配；无需公网入站）' "$ARGO_PORT"
        ARGO_PORT=$REPLY
    else ARGO_PORT=""; fi
    if [ "$ENABLE_SS2022" = 1 ]; then
        ask_value 'Shadowsocks 2022 TCP/UDP 端口（留空自动分配）' "$SS2022_PORT"
        SS2022_PORT=$REPLY
    else SS2022_PORT=""; fi
    if [ "$ENABLE_VLESS_REALITY" = 1 ]; then
        ask_value 'VLESS Reality TCP 端口（留空随机选 10000–65535）' "${REALITY_PORT:-}"
        REALITY_PORT=$REPLY
    else REALITY_PORT=""; fi
    if [ "$ENABLE_NAIVE" = 1 ]; then
        ask_value 'NaiveProxy TCP 端口（留空随机选 10000–65535）' "${NAIVE_PORT:-}"
        NAIVE_PORT=$REPLY
    else NAIVE_PORT=""; fi
    if [ "$ENABLE_ANYTLS_REALITY" = 1 ]; then
        ask_value 'AnyTLS + Reality TCP 端口（留空随机选 10000–65535）' "${ANYREALITY_PORT:-}"
        ANYREALITY_PORT=$REPLY
    else ANYREALITY_PORT=""; fi
    if [ "$ENABLE_SNELL_V6" = 1 ]; then
        ask_value 'Snell v6 TCP 端口（留空自动分配）' "$SNELL_V6_PORT"
        SNELL_V6_PORT=$REPLY
    else SNELL_V6_PORT=""; fi
    if [ "$ENABLE_TUIC" = 1 ]; then
        ask_value 'TUIC v5 UDP 端口（留空自动分配）' "$TUIC_PORT"
        TUIC_PORT=$REPLY
    else TUIC_PORT=""; fi
}

ipv6_kernel_enabled() {
    [ -r /proc/net/if_inet6 ] || return 1
    if [ -r /proc/sys/net/ipv6/conf/all/disable_ipv6 ]; then
        [ "$(cat /proc/sys/net/ipv6/conf/all/disable_ipv6 2>/dev/null)" = "0" ] || return 1
    fi
    return 0
}

uri_host() {
    case "$1" in *:*) printf '[%s]' "$1" ;; *) printf '%s' "$1" ;; esac
}

trim_value() {
    printf '%s\n' "$1" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'
}

normalize_tunnel_name() {
    trim_value "$1" | sed 's/  */ /g'
}

ask_value() {
    prompt=$1
    default=${2-}
    if [ -n "$default" ]; then
        printf '%s [%s]: ' "$prompt" "$default"
    else
        printf '%s: ' "$prompt"
    fi
    IFS= read -r REPLY || REPLY=""
    case "$REPLY" in
        *[![:blank:]]*) ;;
        *) REPLY=$default ;;
    esac
}

valid_email() {
    case "$1" in
        *@*.*) return 0 ;;
        *) return 1 ;;
    esac
}

ask_secret() {
    prompt=$1
    printf '%s: ' "$prompt"
    if [ -t 0 ] && command -v stty >/dev/null 2>&1; then
        stty -echo
        IFS= read -r REPLY || REPLY=""
        stty echo
        printf '\n'
    else
        IFS= read -r REPLY || REPLY=""
    fi
}

write_argo_token_file() {
    token_value=$1
    valid_argo_token "$token_value" || return 1
    [ -d "$APP_DIR" ] || return 1
    grep -q '^sing-box:' /etc/group 2>/dev/null || return 1
    token_old_umask=$(umask)
    umask 077
    token_tmp=$(mktemp "$APP_DIR/.cloudflared.token.XXXXXX") || {
        umask "$token_old_umask"
        return 1
    }
    if ! printf '%s' "$token_value" > "$token_tmp"; then
        rm -f "$token_tmp"
        umask "$token_old_umask"
        return 1
    fi
    if ! chown root:sing-box "$token_tmp" || ! chmod 0640 "$token_tmp" || ! mv -f "$token_tmp" "$ARGO_TOKEN_FILE"; then
        rm -f "$token_tmp"
        umask "$token_old_umask"
        return 1
    fi
    umask "$token_old_umask"
    return 0
}

sing_box_version_from() {
    candidate_bin=$1
    [ -x "$candidate_bin" ] || return 1
    version_line=$("$candidate_bin" version 2>/dev/null | sed -n '1p' || true)
    printf '%s\n' "$version_line" |
        sed -n 's/.*version[[:space:]]*v\{0,1\}\([0-9][0-9.]*\).*/\1/p'
}

version_supports_naive() {
    [ -n "${1:-}" ] || return 1
    awk -v v="$1" 'BEGIN {
        n = split(v, a, ".");
        if (n < 2) exit 1;
        major = a[1] + 0;
        minor = a[2] + 0;
        if (major > 1 || (major == 1 && minor >= 13)) exit 0;
        exit 1;
    }'
}

version_supports_snell_v6() {
    [ -n "${1:-}" ] || return 1
    awk -v v="$1" 'BEGIN {
        n = split(v, a, ".");
        if (n < 2) exit 1;
        major = a[1] + 0;
        minor = a[2] + 0;
        patch = (n >= 3 ? a[3] + 0 : 0);
        if (major > 1 || (major == 1 && (minor > 14 || (minor == 14 && patch >= 0)))) exit 0;
        exit 1;
    }'
}

version_supports_required_features() {
    required_version=$1
    version_supports_naive "$required_version" || return 1
    if [ "${ENABLE_SNELL_V6:-0}" = 1 ]; then
        version_supports_snell_v6 "$required_version" || return 1
    fi
    return 0
}

minimum_sing_box_version() {
    if [ "${ENABLE_SNELL_V6:-0}" = 1 ]; then printf '1.14.0\n'; else printf '1.13.0\n'; fi
}

resolve_sing_box_binary() {
    resolved_core=$(command -v sing-box 2>/dev/null || true)
    for core_candidate in "$MANAGED_SB_BIN" /usr/local/bin/sing-box "$resolved_core" /usr/bin/sing-box; do
        if [ -x "$core_candidate" ] && version_supports_required_features "$(sing_box_version_from "$core_candidate")"; then
            printf '%s\n' "$core_candidate"
            return 0
        fi
    done
    return 1
}

mark_managed_core() {
    install -d -m 0750 "$APP_DIR" || return 1
    : > "$APP_DIR/managed-$1"
}

debian_core_is_installed() {
    command -v dpkg-query >/dev/null 2>&1 &&
        dpkg-query -W -f='${Status}' sing-box 2>/dev/null | grep -qx 'install ok installed'
}

apt_bullseye_missing_suite() {
    awk -v suite="$1" '
        /^Err:[0-9]+ / {
            missing = (suite == "backports" && $2 ~ /^https?:\/\/(deb|ftp)\.debian\.org\/debian\/?$/ && $3 == "bullseye-backports" && $4 == "Release") ||
                (suite == "security" && $2 ~ /^https?:\/\/(deb|security)\.debian\.org\/debian-security\/?$/ && $3 ~ /^bullseye-security(\/|$)/)
            next
        }
        missing && /^[[:space:]]+404[[:space:]]/ { found = 1 }
        { missing = 0 }
        END { exit !found }
    ' "$2"
}

apt_filter_bullseye_sources() {
    awk -v format="${1##*.}" -v backports="$apt_skip_backports" -v security="$apt_skip_security" '
        function omit(uri, suite) {
            return (backports && suite == "bullseye-backports" && uri ~ /^https?:\/\/(deb|ftp)\.debian\.org\/debian\/?$/) ||
                (security && suite == "bullseye-security" && uri ~ /^https?:\/\/(deb|security)\.debian\.org\/debian-security\/?$/)
        }
        BEGIN { if (format == "sources") RS = "" }
        format != "sources" {
            entry = $0
            if (sub(/^[[:space:]]*deb(-src)?[[:space:]]+/, "", entry)) {
                sub(/^\[[^]]*\][[:space:]]+/, "", entry)
                split(entry, fields, /[[:space:]]+/)
                if (omit(fields[1], fields[2])) next
            }
            print
            next
        }
        {
            # Deb822 expands URIs × Suites. Filter a failing pair without losing other pairs.
            count = split($0, lines, "\n")
            uris = suites = field = ""
            for (i = 1; i <= count; i++) {
                ids[i] = 0
                line = lines[i]
                if (line ~ /^#/) continue
                name = tolower(line)
                if (name ~ /^uris:/) field = "uris"
                else if (name ~ /^suites:/) field = "suites"
                else if (line !~ /^[[:space:]]/) field = ""
                sub(/^[^[:space:]:]+:/, "", line)
                if (field == "uris") uris = uris " " line
                else if (field == "suites") suites = suites " " line
                if (field != "") ids[i] = 1
            }
            sub(/^[[:space:]]+/, "", uris)
            sub(/^[[:space:]]+/, "", suites)
            uri_count = split(uris, uri_list, /[[:space:]]+/)
            suite_count = split(suites, suite_list, /[[:space:]]+/)
            changed = 0
            for (i = 1; i <= uri_count; i++)
                for (j = 1; j <= suite_count; j++)
                    if (omit(uri_list[i], suite_list[j])) changed = 1
            if (!changed) { print $0 "\n"; next }
            for (i = 1; i <= uri_count; i++) {
                kept = ""
                for (j = 1; j <= suite_count; j++)
                    if (suite_list[j] != "" && !omit(uri_list[i], suite_list[j])) kept = kept " " suite_list[j]
                if (uri_list[i] == "" || kept == "") continue
                print "URIs: " uri_list[i] "\nSuites:" kept
                for (j = 1; j <= count; j++) if (!ids[j]) print lines[j]
                print ""
            }
        }
    ' "$1"
}

debian_install_packages() (
    apt_refresh=0
    if [ "${1:-}" = --refresh ]; then apt_refresh=1; shift; fi
    export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l
    if ! grep -Eq '^ID="?debian"?$' /etc/os-release ||
       ! grep -Eq '^VERSION_CODENAME="?bullseye"?$' /etc/os-release; then
        if [ "$apt_refresh" = 1 ]; then apt-get update || return "$?"; fi
        apt-get install -y "$@"
        return "$?"
    fi

    apt_work=$(mktemp -d /tmp/sb-manager-apt.XXXXXX) || return 1
    trap 'rm -rf -- "$apt_work"' 0
    trap 'exit 130' INT
    trap 'exit 143' TERM
    (umask 077; : > "$apt_work/log" && : > "$apt_work/status") || return 1
    apt_logged() {
        # Keep logs visible while recording the real APT status for the retry decision.
        : > "$apt_work/status"
        (
            apt_log_status=0
            LC_ALL=C apt-get "$@" || apt_log_status=$?
            printf '%s\n' "$apt_log_status" > "$apt_work/status"
        ) 2>&1 | tee "$apt_work/log" || return 1
        read -r apt_log_status < "$apt_work/status" || return 1
        return "$apt_log_status"
    }
    if { [ "$apt_refresh" = 0 ] || apt_logged update; } && apt_logged install -y "$@"; then return 0; else apt_status=$?; fi
    if [ "$apt_refresh" = 0 ] &&
       grep -Eq '^E: (Unable to locate package |Package .+ has no installation candidate)' "$apt_work/log"; then
        if apt_logged update && apt_logged install -y "$@"; then return 0; else apt_status=$?; fi
    fi

    apt_skip_backports=0
    apt_skip_security=0
    if apt_bullseye_missing_suite backports "$apt_work/log"; then
        apt_skip_backports=1
        warn 'Debian 11 的官方 bullseye-backports 已返回 404，本次安装将使用临时软件源配置跳过该套件。'
    elif apt_bullseye_missing_suite security "$apt_work/log"; then
        warn 'Debian 11 的官方 bullseye-security 返回 404，正在使用独立的索引目录重新获取软件包列表。'
    else
        return "$apt_status"
    fi

    # Do not edit the host repositories or write the recovery indices into the host APT cache.
    chmod 0711 "$apt_work" || return 1
    install -d -m 0755 "$apt_work/lists" || return 1
    install -d -m 0700 "$apt_work/sources" || return 1
    (umask 077; : > "$apt_work/sources.list") || return 1
    apt_recovery() {
        apt_logged -o "Dir::Etc::sourcelist=$apt_work/sources.list" \
            -o "Dir::Etc::sourceparts=$apt_work/sources" -o "Dir::State::lists=$apt_work/lists" \
            -o 'Dir::Cache::pkgcache=' -o 'Dir::Cache::srcpkgcache=' \
            -o 'APT::Update::Error-Mode=any' -o 'Acquire::http::No-Cache=true' \
            -o 'Acquire::https::No-Cache=true' "$@"
    }
    while :; do
        : > "$apt_work/sources.list"
        if [ -f /etc/apt/sources.list ]; then
            apt_filter_bullseye_sources /etc/apt/sources.list > "$apt_work/sources.list" || return 1
        fi
        for apt_source in /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources; do
            [ -f "$apt_source" ] || continue
            apt_filter_bullseye_sources "$apt_source" > "$apt_work/sources/${apt_source##*/}" || return 1
        done
        if apt_recovery update && apt_recovery install -y "$@"; then return 0; else apt_status=$?; fi
        if [ "$apt_skip_backports" = 0 ] && apt_bullseye_missing_suite backports "$apt_work/log"; then
            apt_skip_backports=1
            warn '已确认官方 bullseye-backports 返回 404，本次安装将跳过该套件。'
        elif [ "$apt_skip_security" = 0 ] && apt_bullseye_missing_suite security "$apt_work/log"; then
            apt_skip_security=1
            warn '刷新索引后官方 bullseye-security 仍返回 404，本次安装将使用其余已配置的软件源。'
        else
            return "$apt_status"
        fi
    done
)

install_debian_core_package() {
    core_preinstalled=0
    if debian_core_is_installed; then core_preinstalled=1; fi
    debian_install_packages "$@" sing-box || return 1
    if [ "$core_preinstalled" = 0 ]; then mark_managed_core apt-core; fi
}

install_debian_upstream_core() {
    if [ ! -s /etc/apt/keyrings/sagernet.asc ]; then
        install -d -m 0755 /etc/apt/keyrings || return 1
        apt_key_tmp=$(mktemp) || { warn '无法创建 APT 签名密钥临时文件。'; return 1; }
        if ! curl -fsSL --connect-timeout 10 --max-time 45 https://sing-box.app/gpg.key -o "$apt_key_tmp" || [ ! -s "$apt_key_tmp" ]; then
            rm -f "$apt_key_tmp"
            warn '无法下载 sing-box 官方 APT 签名密钥。'
            return 1
        fi
        install -m 0644 "$apt_key_tmp" /etc/apt/keyrings/sagernet.asc || { rm -f "$apt_key_tmp"; return 1; }
        rm -f "$apt_key_tmp"
        mark_managed_core apt-key || return 1
    fi
    if [ ! -s /etc/apt/sources.list.d/sagernet.sources ]; then
        cat > /etc/apt/sources.list.d/sagernet.sources <<'APT_EOF' || return 1
Types: deb
URIs: https://deb.sagernet.org/
Suites: *
Components: *
Enabled: yes
Signed-By: /etc/apt/keyrings/sagernet.asc
APT_EOF
        [ -s /etc/apt/sources.list.d/sagernet.sources ] || return 1
        mark_managed_core apt-source || return 1
    fi
    install_debian_core_package --refresh
}

core_official_release() {
    core_release_json=$(curl -fsSL --retry 2 --connect-timeout 10 --max-time 45 \
        https://api.github.com/repos/SagerNet/sing-box/releases/latest) || return 1
    core_tag=$(printf '%s\n' "$core_release_json" | jq -er '
        select(.draft == false and .prerelease == false) | .tag_name
        | select(type == "string" and test("^v[0-9]+\\.[0-9]+\\.[0-9]+$"))') || return 1
    core_release_version=${core_tag#v}
}

core_download_verified() {
    case "$(uname -m)" in
        x86_64) core_arch=amd64 ;;
        aarch64) core_arch=arm64 ;;
        armv7l|armv7) core_arch=armv7 ;;
        i?86) core_arch=386 ;;
        riscv64) core_arch=riscv64 ;;
        *) warn '当前 CPU 架构没有受支持的 sing-box 官方更新资产。'; return 1 ;;
    esac
    core_prefix="sing-box-$core_release_version-linux-$core_arch"
    if [ -f /etc/alpine-release ] &&
       printf '%s\n' "$core_release_json" | jq -e --arg name "$core_prefix-musl.tar.gz" \
           'any(.assets[]; .name == $name)' >/dev/null; then
        core_prefix="$core_prefix-musl"
    fi
    core_archive="$core_prefix.tar.gz"
    core_asset_url="https://github.com/SagerNet/sing-box/releases/download/$core_tag/$core_archive"
    core_hash=$(printf '%s\n' "$core_release_json" | jq -er \
        --arg name "$core_archive" --arg url "$core_asset_url" '
        [.assets[] | select(.name == $name and .browser_download_url == $url)]
        | select(length == 1) | .[0].digest
        | select(type == "string" and test("^sha256:[0-9a-f]{64}$")) | ltrimstr("sha256:")') || {
        warn '官方发布清单缺少匹配的下载资产或 SHA-256。'
        return 1
    }
    core_archive_path="$1/$core_archive"
    curl -fsSL --retry 2 --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 180 \
        "$core_asset_url" -o "$core_archive_path" || return 1
    core_actual_hash=$(sha256sum "$core_archive_path") || return 1
    [ "${core_actual_hash%% *}" = "$core_hash" ] || { warn 'sing-box 官方压缩包 SHA-256 校验失败。'; return 1; }
    tar -xzf "$core_archive_path" -C "$1" "$core_prefix/sing-box" || return 1
    core_downloaded_bin="$1/$core_prefix/sing-box"
    [ -f "$core_downloaded_bin" ] && [ ! -L "$core_downloaded_bin" ]
}

core_restart_proxy() {
    case "$SERVICE_KIND" in
        systemd) systemctl daemon-reload && systemctl restart sing-box ;;
        openrc) rc-service sing-box restart ;;
    esac
}

core_verify_running_proxy() {
    sleep 1
    case "$SERVICE_KIND" in
        systemd)
            systemctl is-active --quiet sing-box || return 1
            core_pid=$(systemctl show --property=MainPID --value sing-box) || return 1
            ;;
        openrc)
            rc-service sing-box status >/dev/null 2>&1 || return 1
            core_pid=$(cat /run/sing-box.pid) || return 1
            ;;
    esac
    case "$core_pid" in ''|0|*[!0-9]*) return 1 ;; esac
    [ "$(readlink "/proc/$core_pid/exe")" = "$(readlink -f "$1")" ]
}

core_update() (
    core_update_mode=${1:-install}
    case "$core_update_mode" in install|--check) ;; *) err '用法：
sb-manager core update [--check]' ;; esac
    [ -s "$CONFIG_FILE" ] && [ -s "$STATE_FILE" ] || err '请先完成 sing-box 安装。'
    manager_state_is_valid || err '当前管理状态无效，无法核对所需协议。'
    load_state
    detect_service_manager || err '未检测到可用的 systemd 或 OpenRC 服务管理器。'
    case "$SERVICE_KIND" in
        systemd)
            core_service_file=/etc/systemd/system/sing-box.service
            core_current_bin=$(sed -n 's|^ExecStart=\(/[^[:space:]]*\) run -c .*|\1|p' "$core_service_file") || err '无法读取 sing-box 服务。'
            core_old_line="ExecStart=$core_current_bin run -c $CONFIG_FILE"
            core_new_line="ExecStart=$MANAGED_SB_BIN run -c $CONFIG_FILE"
            ;;
        openrc)
            core_service_file=/etc/init.d/sing-box
            core_current_bin=$(sed -n 's|^command="\(/[^[:space:]]*\)"$|\1|p' "$core_service_file") || err '无法读取 sing-box 服务。'
            grep -Fxq "command_args=\"run -c $CONFIG_FILE\"" "$core_service_file" || err 'OpenRC 服务未使用预期的 sing-box 配置文件。'
            core_old_line="command=\"$core_current_bin\""
            core_new_line="command=\"$MANAGED_SB_BIN\""
            ;;
    esac
    [ ! -L "$core_service_file" ] && [ "$(grep -Fxc "$core_old_line" "$core_service_file")" = 1 ] ||
        err '无法识别管理器生成的 sing-box 服务启动配置。'
    core_current_version=$(sing_box_version_from "$core_current_bin") || err '无法执行服务配置中的 sing-box。'
    printf '%s\n' "$core_current_version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || err '无法识别当前内核的版本号。'
    core_official_release || err '无法读取 sing-box 官方稳定版发布清单。'
    printf '当前 sing-box：%s\n官方稳定版：%s\n' "$core_current_version" "$core_release_version"
    if ! awk -v current="$core_current_version" -v candidate="$core_release_version" 'BEGIN {
        split(current,a,"."); split(candidate,b,".");
        for (i=1;i<=3;i++) { if (b[i]+0 > a[i]+0) exit 0; if (b[i]+0 < a[i]+0) exit 1 }
        exit 1
    }'; then
        msg '本机内核版本已达到或高于官方稳定版。'
        exit 0
    fi
    version_supports_required_features "$core_release_version" || err "官方稳定版暂未满足当前协议所需的最低内核版本 $(minimum_sing_box_version)。"
    if [ "$core_update_mode" = --check ]; then
        msg '发现可用的 sing-box 内核更新。'
        exit 0
    fi

    core_tmp=$(mktemp -d "${TMPDIR:-/tmp}/sb-manager-core-update.XXXXXX") || err '无法创建内核更新临时目录。'
    core_candidate= core_unit_candidate= core_old_bin= core_old_unit=
    core_binary_changed=0 core_unit_changed=0 core_restart_started=0 core_success=0
    core_update_cleanup() {
        if [ "$core_success" -eq 0 ]; then
            if [ "$core_binary_changed" -eq 1 ]; then
                if [ -n "$core_old_bin" ]; then
                    mv -f "$core_old_bin" "$MANAGED_SB_BIN" || { warn "恢复原内核失败，备份位于 $core_old_bin"; core_old_bin=; }
                else
                    rm -f "$MANAGED_SB_BIN" || warn '无法移除未完成更新的新内核。'
                fi
            fi
            if [ "$core_unit_changed" -eq 1 ]; then
                mv -f "$core_old_unit" "$core_service_file" || { warn "恢复原服务配置失败，备份位于 $core_old_unit"; core_old_unit=; }
            fi
            if [ "$core_restart_started" -eq 1 ]; then
                if core_restart_proxy; then
                    msg '已恢复原 sing-box 服务。'
                else
                    warn '原 sing-box 服务恢复失败，请检查服务日志。'
                fi
            fi
        fi
        rm -f "$core_candidate" "$core_unit_candidate" "$core_old_bin" "$core_old_unit"
        rm -rf "$core_tmp"
    }
    trap core_update_cleanup 0
    trap '' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM

    core_download_verified "$core_tmp" || err '无法下载并验证官方 sing-box 内核。'
    install -d -m 0755 "${MANAGED_SB_BIN%/*}" || err '无法创建托管内核目录。'
    core_candidate=$(mktemp "$MANAGED_SB_BIN.new.XXXXXX") || err '无法暂存新 sing-box 内核。'
    install -m 0755 "$core_downloaded_bin" "$core_candidate" || err '无法复制新内核。'
    [ "$(sing_box_version_from "$core_candidate")" = "$core_release_version" ] || err '下载内核版本与官方发布清单不一致。'
    "$core_candidate" check -c "$CONFIG_FILE" || err '新内核无法加载现有配置，更新已停止。'

    if [ -e "$MANAGED_SB_BIN" ] || [ -L "$MANAGED_SB_BIN" ]; then
        [ -f "$MANAGED_SB_BIN" ] && [ ! -L "$MANAGED_SB_BIN" ] || err '托管内核路径不是常规文件。'
        core_old_bin=$(mktemp "$MANAGED_SB_BIN.backup.XXXXXX") || err '无法创建内核备份。'
        cp -p "$MANAGED_SB_BIN" "$core_old_bin" || err '无法备份当前托管内核。'
    fi
    if [ "$core_old_line" != "$core_new_line" ]; then
        core_old_unit=$(mktemp "$core_service_file.backup.XXXXXX") || err '无法创建服务配置备份。'
        core_unit_candidate=$(mktemp "$core_service_file.new.XXXXXX") || err '无法暂存新服务配置。'
        cp -p "$core_service_file" "$core_old_unit" && cp -p "$core_service_file" "$core_unit_candidate" || err '无法备份服务配置。'
        awk -v old="$core_old_line" -v new="$core_new_line" '{ print ($0 == old ? new : $0) }' \
            "$core_old_unit" > "$core_unit_candidate" || err '无法更新服务启动路径。'
        core_unit_changed=1
        mv -f "$core_unit_candidate" "$core_service_file" || err '无法应用新服务启动路径。'
    fi
    core_binary_changed=1
    mv -f "$core_candidate" "$MANAGED_SB_BIN" || err '无法切换托管内核。'
    core_restart_started=1
    if ! core_restart_proxy || ! core_verify_running_proxy "$MANAGED_SB_BIN"; then
        err '新内核服务启动检查失败，正在恢复原内核与服务配置。'
    fi
    mark_managed_core release-core || err '无法记录托管内核，正在恢复原内核与服务配置。'
    core_success=1
    msg "sing-box 内核升级完成：$core_current_version → $core_release_version"
)

install_official_core_release() {
    msg '软件源无法提供满足当前协议要求的 sing-box，改用 sing-box 官方 Linux 发布版……'
    core_official_release || err '无法读取 sing-box 官方稳定版发布清单。'
    version_supports_required_features "$core_release_version" ||
        err "官方稳定版暂未满足当前协议所需的最低内核版本 $(minimum_sing_box_version)。"
    unpack_dir=$(mktemp -d /tmp/sing-box-unpack.XXXXXX) || err '无法创建 sing-box 临时解压目录。'
    if ! core_download_verified "$unpack_dir"; then
        rm -rf "$unpack_dir"
        err '无法下载并验证官方 sing-box 内核。'
    fi
    if ! install -d -m 0755 "${MANAGED_SB_BIN%/*}" ||
       ! core_install_candidate=$(mktemp "$MANAGED_SB_BIN.new.XXXXXX"); then
        rm -rf "$unpack_dir"
        err '无法暂存官方 sing-box 内核。'
    fi
    if ! install -m 0755 "$core_downloaded_bin" "$core_install_candidate" ||
       [ "$(sing_box_version_from "$core_install_candidate")" != "$core_release_version" ]; then
        rm -f "$core_install_candidate"
        rm -rf "$unpack_dir"
        err '安装 sing-box 官方 Linux 二进制文件失败。'
    fi
    if [ -x "$MANAGED_SB_BIN" ] && [ -s "$CONFIG_FILE" ] &&
       ! "$core_install_candidate" check -c "$CONFIG_FILE"; then
        rm -f "$core_install_candidate"
        rm -rf "$unpack_dir"
        err '官方 sing-box 无法读取现用配置，已保留当前内核。'
    fi
    if ! mv -f "$core_install_candidate" "$MANAGED_SB_BIN"; then
        rm -f "$core_install_candidate"
        rm -rf "$unpack_dir"
        err '安装 sing-box 官方 Linux 二进制文件失败。'
    fi
    rm -rf "$unpack_dir"
    mark_managed_core release-core

    # Pin the manager/service to the official binary explicitly. Do not let an
    # older /usr/bin/sing-box from a distribution package shadow this version.
    SB_BIN=$MANAGED_SB_BIN
    release_version=$(sing_box_version_from "$SB_BIN" || true)
    version_supports_required_features "$release_version" ||
        err "官方发布版版本检查失败（检测到：${release_version:-无法识别}）；当前所选协议需要 Naive >= 1.13.0，Snell v6 >= 1.14.0。"
    msg "已安装官方 sing-box：$release_version（满足当前协议最低版本要求）。"
}

install_dependencies_and_core() {
    if [ -f /etc/alpine-release ]; then
        OS_FAMILY=alpine
        msg '检测到 Alpine Linux，安装 sing-box 和依赖……'
        apk update
        apk add --no-cache ca-certificates curl jq openssl iproute2 tar gzip kmod
        update-ca-certificates 2>/dev/null || true
    elif [ -f /etc/debian_version ]; then
        OS_FAMILY=debian
        msg '检测到 Debian，安装系统依赖……'
        debian_install_packages --refresh ca-certificates curl jq openssl iproute2 procps tar gzip kmod || return "$?"
    else
        err '仅支持 Debian 和 Alpine Linux。'
    fi

    if SB_BIN=$(resolve_sing_box_binary); then
        msg "复用系统已有 sing-box：$SB_BIN"
    elif [ "$OS_FAMILY" = alpine ]; then
        core_preinstalled=0
        if apk info -e sing-box >/dev/null 2>&1; then core_preinstalled=1; fi
        if apk search -x sing-box 2>/dev/null | grep -q . && apk add --no-cache sing-box; then
            if [ "$core_preinstalled" = 0 ]; then mark_managed_core apk-core; fi
        fi
        SB_BIN=$(resolve_sing_box_binary) || install_official_core_release
    else
        apt_core_candidate=$(apt-cache policy sing-box | awk '$1=="Candidate:" { print $2; exit }')
        min_core_version=$(minimum_sing_box_version)
        if [ -n "$apt_core_candidate" ] && [ "$apt_core_candidate" != '(none)' ] &&
            dpkg --compare-versions "$apt_core_candidate" ge "$min_core_version"; then
            install_debian_core_package || warn '当前 APT 软件源中的 sing-box 安装失败，将尝试官方软件源。'
        fi
        if ! SB_BIN=$(resolve_sing_box_binary); then
            install_debian_upstream_core || warn '无法从 sing-box 官方 APT 软件源安装，将检查官方 Linux 发布版。'
            SB_BIN=$(resolve_sing_box_binary) || install_official_core_release
        fi
    fi

    [ -n "$SB_BIN" ] && [ -x "$SB_BIN" ] ||
        err 'sing-box 安装失败：没有找到可执行文件。请检查软件源或网络后重试。'
    "$SB_BIN" version | head -n 1 || true
    require_core_features
}

require_core_features() {
    version=$(sing_box_version_from "$SB_BIN" || true)
    [ -n "$version" ] || err '无法读取 sing-box 版本，无法确认协议兼容性。'
    version_supports_naive "$version" ||
        err "当前 sing-box 版本 $version 过旧；NaiveProxy 入站需要 sing-box 1.13.0 或更新版本。"
    if [ "$ENABLE_SNELL_V6" = 1 ]; then
        version_supports_snell_v6 "$version" ||
            err "当前 sing-box 版本 $version 不支持 Snell v6；Snell v6 需要 sing-box 1.14.0 或更新版本。"
    fi
}

ensure_service_account() {
    install -d -m 0750 "$APP_DIR"
    if ! grep -q '^sing-box:' /etc/group 2>/dev/null; then
        if [ "$OS_FAMILY" = alpine ]; then addgroup -S sing-box; else addgroup --system sing-box; fi
        touch "$APP_DIR/managed-group"
    fi
    if ! grep -q '^sing-box:' /etc/passwd 2>/dev/null; then
        if [ "$OS_FAMILY" = alpine ]; then
            adduser -S -D -H -s /sbin/nologin -G sing-box sing-box
        else
            useradd --system --no-create-home --shell /usr/sbin/nologin --gid sing-box sing-box
        fi
        touch "$APP_DIR/managed-user"
    fi
    install -d -o root -g sing-box -m 0750 "$APP_DIR" "$CERT_DIR"
}

create_service() {
    detect_service_manager || err '未检测到正在运行的 systemd 或可用的 OpenRC 服务管理器。'
    if [ "$SERVICE_KIND" = systemd ]; then
        cat > /etc/systemd/system/sing-box.service <<EOF_SERVICE
[Unit]
Description=sing-box proxy service
Wants=network-online.target
After=network-online.target

[Service]
User=sing-box
Group=sing-box
Type=simple
ExecStart=$SB_BIN run -c $CONFIG_FILE
Restart=on-failure
RestartSec=3
LimitNOFILE=1048576
NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true

[Install]
WantedBy=multi-user.target
EOF_SERVICE
        systemctl daemon-reload
        systemctl enable sing-box >/dev/null
    elif command -v rc-update >/dev/null 2>&1 && command -v rc-service >/dev/null 2>&1; then
        SERVICE_KIND=openrc
        cat > /etc/init.d/sing-box <<EOF_SERVICE
#!/sbin/openrc-run
description="sing-box proxy service"
command="$SB_BIN"
command_args="run -c $CONFIG_FILE"
command_user="sing-box:sing-box"
command_background="yes"
pidfile="/run/sing-box.pid"

depend() {
    need net
    after firewall
}
EOF_SERVICE
        chmod 0755 /etc/init.d/sing-box
        rc-update add sing-box default >/dev/null 2>&1 || true
    else
        err '未检测到可用的 systemd 或 OpenRC 服务管理器。'
    fi
}

tcp_listener_present() {
    listener_port=$1
    command -v ss >/dev/null 2>&1 || return 1
    ss -H -lntp 2>/dev/null | awk -v suffix=":${listener_port}" '
        $4 ~ (suffix "$") && index($0, "sing-box") > 0 { found=1 }
        END { exit(found ? 0 : 1) }'
}

udp_listener_present() {
    listener_port=$1
    command -v ss >/dev/null 2>&1 || return 1
    ss -H -lnup 2>/dev/null | awk -v suffix=":${listener_port}" '
        $4 ~ (suffix "$") && index($0, "sing-box") > 0 { found=1 }
        END { exit(found ? 0 : 1) }'
}

wait_for_singbox_tcp_listener() {
    listener_port=$1
    listener_label=$2
    listener_wait=0
    while [ "$listener_wait" -lt 15 ]; do
        if tcp_listener_present "$listener_port"; then
            msg "$listener_label TCP/$listener_port 监听正常。"
            return 0
        fi
        listener_wait=$((listener_wait + 1))
        sleep 1
    done
    warn "$listener_label TCP/$listener_port 未检测到 sing-box 监听；请执行 sb-manager ws-check 并查看 sing-box 日志。"
    ss -H -lntp 2>/dev/null | grep -E ":${listener_port}([[:space:]]|$)" || true
    return 1
}

service_restart() {
    if [ "$SERVICE_KIND" = systemd ]; then
        systemctl restart sing-box || return 1
    elif [ "$SERVICE_KIND" = openrc ]; then
        rc-service sing-box restart >/dev/null 2>&1 || rc-service sing-box start || return 1
    else err '服务管理器尚未初始化。'; fi

    if [ "$ENABLE_WS_TLS" = 1 ] && ! wait_for_singbox_tcp_listener "$WS_PORT" 'VLESS WS TLS'; then
        return 1
    fi
    if [ "$ENABLE_WS_ARGO" = 1 ] && ! wait_for_singbox_tcp_listener "$ARGO_PORT" 'Argo 本机 WebSocket'; then
        return 1
    fi
    if [ "$ENABLE_WS_ARGO" = 1 ] && [ "${argo_installing:-0}" = 1 ] && ! start_cloudflared_service; then
        warn 'sing-box 本机 WebSocket 已启动，但 Cloudflare Tunnel 未能确认连接到 Cloudflare Edge。'
        return 1
    fi
}

restart_singbox_from_menu() {
    restart_tunnel=0
    if [ "$ENABLE_WS_ARGO" = 1 ] && ! cloudflared_service_active; then restart_tunnel=1; fi
    argo_installing=$restart_tunnel service_restart
}

service_status() {
    if [ "$SERVICE_KIND" = systemd ]; then systemctl --no-pager --full status sing-box || true
    elif [ "$SERVICE_KIND" = openrc ]; then rc-service sing-box status || true; fi
    if [ "$ENABLE_WS_ARGO" = 1 ]; then cloudflared_status; fi
}

setup_reload_hook() {
    cat > "$RELOAD_HOOK" <<'EOF_HOOK'
#!/bin/sh
set -eu
STATE=${SB_MANAGER_STATE_FILE:-/etc/sing-box/manager.json}
[ -s "$STATE" ] || exit 0
command -v jq >/dev/null 2>&1 || exit 0
domain=$(jq -r '.tls_domain // ""' "$STATE" 2>/dev/null) || exit 0
cert=$(jq -r '.cert_file // "/etc/sing-box/cert/fullchain.pem"' "$STATE" 2>/dev/null) || exit 0
key=$(jq -r '.key_file // "/etc/sing-box/cert/privkey.pem"' "$STATE" 2>/dev/null) || exit 0
[ -n "$domain" ] && [ -r "$cert" ] && [ -r "$key" ] || exit 0
host_check=$(openssl x509 -in "$cert" -noout -checkhost "$domain" 2>/dev/null) || exit 0
case "$host_check" in *'does match certificate'*) ;; *) exit 0 ;; esac
openssl x509 -in "$cert" -noout -checkend 0 >/dev/null 2>&1 || exit 0
cert_pub=$(openssl x509 -in "$cert" -pubkey -noout 2>/dev/null) || exit 0
key_pub=$(openssl pkey -in "$key" -pubout 2>/dev/null) || exit 0
[ -n "$cert_pub" ] && [ "$cert_pub" = "$key_pub" ] || exit 0
cert_dir=${cert%/*}
chown root:sing-box "$cert" "$key" 2>/dev/null || true
chmod 750 "$cert_dir" 2>/dev/null || true
chmod 640 "$key" 2>/dev/null || true
chmod 644 "$cert" 2>/dev/null || true
if command -v systemctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
  systemctl restart sing-box
elif command -v rc-service >/dev/null 2>&1; then
  rc-service sing-box restart
fi
EOF_HOOK
    chmod 0750 "$RELOAD_HOOK"
}

ensure_acme_cron() {
    command -v crontab >/dev/null 2>&1 || return 0
    current_cron=$(crontab -l 2>/dev/null || true)
    has_begin=0; has_end=0
    printf '%s\n' "$current_cron" | grep -Fqx "$ACME_CRON_BEGIN" && has_begin=1 || true
    printf '%s\n' "$current_cron" | grep -Fqx "$ACME_CRON_END" && has_end=1 || true

    if [ "$has_begin" -eq 1 ] || [ "$has_end" -eq 1 ]; then
        if [ "$has_begin" -eq 1 ] && [ "$has_end" -eq 1 ] &&
           printf '%s\n' "$current_cron" | awk -v begin="$ACME_CRON_BEGIN" -v end="$ACME_CRON_END" -v needle="$ACME_CRON_MATCH" '
               $0 == begin { inside=1; next }
               $0 == end { inside=0; next }
               inside && index($0, needle) > 0 { found=1 }
               END { exit !found }
           '; then
            return 0
        fi
        warn '检测到不完整或被修改的 SB-MANAGER Cron 标记；为保护现有定时任务，没有自动改写 crontab。'
        return 0
    fi

    if printf '%s\n' "$current_cron" | grep -Fq "$ACME_CRON_MATCH"; then
        warn '检测到未带 SB-MANAGER 标记的现有 acme.sh 续期任务；为避免接管或重复添加，保留该任务。'
        return 0
    fi

    if [ -n "$current_cron" ]; then
        { printf '%s\n' "$current_cron"; printf '\n%s\n%s\n%s\n' "$ACME_CRON_BEGIN" "$ACME_CRON_COMMAND" "$ACME_CRON_END"; } | crontab - ||
            warn '无法添加带管理标记的 acme.sh 续期任务；请检查 root crontab。'
    else
        printf '%s\n%s\n%s\n' "$ACME_CRON_BEGIN" "$ACME_CRON_COMMAND" "$ACME_CRON_END" | crontab - ||
            warn '无法添加带管理标记的 acme.sh 续期任务；请检查 root crontab。'
    fi
}

start_cron() {
    if [ "$OS_FAMILY" = alpine ]; then
        apk add --no-cache cronie
        if [ "$SERVICE_KIND" = openrc ]; then
            rc-update add crond default >/dev/null 2>&1 || true
            rc-service crond start >/dev/null 2>&1 || true
        fi
    else
        debian_install_packages --no-install-recommends cron || return "$?"
        if [ "$SERVICE_KIND" = systemd ]; then
            systemctl enable --now cron >/dev/null 2>&1 || warn 'cron 服务未能自动启动；请检查系统服务状态。'
        elif [ "$SERVICE_KIND" = openrc ]; then
            rc-update add cron default >/dev/null 2>&1 || true
            rc-service cron start >/dev/null 2>&1 || warn 'OpenRC cron 服务未能自动启动；请检查 cron 服务状态。'
        fi
    fi
    ensure_acme_cron
}

acme_install_from_source_dir() {
    acme_bootstrap_source_dir=$1
    acme_bootstrap_email=$2
    [ -s "$acme_bootstrap_source_dir/acme.sh" ] || return 1
    [ -d "$acme_bootstrap_source_dir/dnsapi" ] || return 1

    if [ ! -e /root/.acme.sh ]; then
        install -d -m 0750 "$APP_DIR" || return 1
        touch "$APP_DIR/managed-acme-home" || return 1
    fi
    install -d -m 0700 /root/.acme.sh || return 1
    set -- --install --home /root/.acme.sh --nocron
    if [ -n "$acme_bootstrap_email" ]; then
        set -- "$@" --accountemail "$acme_bootstrap_email"
    fi
    (
        cd "$acme_bootstrap_source_dir" || exit 1
        HOME=/root sh ./acme.sh "$@"
    ) || return 1

    [ -s /root/.acme.sh/acme.sh ] || return 1
    chmod 0700 /root/.acme.sh/acme.sh || return 1
    return 0
}

acme_download_official_source() {
    acme_bootstrap_tmp=$1
    acme_bootstrap_archive="$acme_bootstrap_tmp/acme.tar.gz"
    ACME_SOURCE_DIR=""

    for acme_bootstrap_url in \
        'https://github.com/acmesh-official/acme.sh/archive/refs/heads/master.tar.gz' \
        'https://codeload.github.com/acmesh-official/acme.sh/tar.gz/refs/heads/master'; do
        rm -f "$acme_bootstrap_archive"
        msg "尝试官方源码入口：$acme_bootstrap_url"
        if command -v curl >/dev/null 2>&1; then
            curl -fsSL --retry 1 --connect-timeout 8 --max-time 120 \
                "$acme_bootstrap_url" -o "$acme_bootstrap_archive" || continue
        elif command -v wget >/dev/null 2>&1; then
            wget -q -T 120 -O "$acme_bootstrap_archive" \
                "$acme_bootstrap_url" || continue
        else
            warn '系统既没有 curl 也没有 wget，无法下载 acme.sh。'
            return 1
        fi

        [ -s "$acme_bootstrap_archive" ] || continue
        tar -tzf "$acme_bootstrap_archive" >/dev/null 2>&1 || {
            warn 'acme.sh 下载内容不是有效的 gzip tar 包；尝试下一个来源。'
            continue
        }
        tar -xzf "$acme_bootstrap_archive" -C "$acme_bootstrap_tmp" || continue
        if [ -s "$acme_bootstrap_tmp/acme.sh-master/acme.sh" ] &&
           [ -d "$acme_bootstrap_tmp/acme.sh-master/dnsapi" ]; then
            ACME_SOURCE_DIR="$acme_bootstrap_tmp/acme.sh-master"
            return 0
        fi
        warn '源码包结构不符合预期；尝试下一个来源。'
    done

    # GitHub archive hosts may be unreachable on networks without IPv4.
    acme_raw_source="$acme_bootstrap_tmp/acme.sh-raw"
    acme_raw_url='https://raw.githubusercontent.com/acmesh-official/acme.sh/3.1.7'
    msg '尝试通过 raw.githubusercontent.com 下载 acme.sh 和 Cloudflare DNS 插件……'
    mkdir -p "$acme_raw_source/dnsapi" || return 1
    for acme_source_file in acme.sh dnsapi/dns_cf.sh; do
        if command -v curl >/dev/null 2>&1; then
            curl -fsSL --proto '=https' --proto-redir '=https' --retry 2 --connect-timeout 10 --max-time 45 \
                "$acme_raw_url/$acme_source_file" -o "$acme_raw_source/$acme_source_file" || return 1
        else
            wget -q -T 45 -O "$acme_raw_source/$acme_source_file" "$acme_raw_url/$acme_source_file" || return 1
        fi
        [ -s "$acme_raw_source/$acme_source_file" ] && sh -n "$acme_raw_source/$acme_source_file" || return 1
    done
    chmod 0700 "$acme_raw_source/acme.sh" || return 1
    ACME_SOURCE_DIR=$acme_raw_source
    return 0
}

acme_install_from_system_package() {
    acme_bootstrap_email=$1
    acme_bootstrap_pkg_dir=/usr/share/acme.sh

    if [ "$OS_FAMILY" = alpine ]; then
        command -v apk >/dev/null 2>&1 || return 1
        if ! apk info -e acme.sh >/dev/null 2>&1; then
            msg 'GitHub 源码不可用，尝试 Alpine 官方 APK 软件源安装 acme.sh……'
            apk add --no-cache acme.sh || return 1
        fi
    elif [ "$OS_FAMILY" = debian ]; then
        command -v apt-get >/dev/null 2>&1 || return 1
        msg 'GitHub 源码不可用，尝试 Debian/Ubuntu 官方 APT 软件源安装 acme.sh……'
        debian_install_packages --no-install-recommends acme.sh || return 1
    else
        return 1
    fi

    if [ ! -s "$acme_bootstrap_pkg_dir/acme.sh" ] ||
       [ ! -d "$acme_bootstrap_pkg_dir/dnsapi" ]; then
        warn "系统软件包已处理，但没有找到完整的 acme.sh 文件树：$acme_bootstrap_pkg_dir"
        return 1
    fi
    acme_install_from_source_dir "$acme_bootstrap_pkg_dir" "$acme_bootstrap_email" || return 1
    msg '已通过系统官方软件源完成 acme.sh 安装。'
    return 0
}

install_acme() {
    if [ ! -x /root/.acme.sh/acme.sh ]; then
        msg '安装 acme.sh（用于自动申请和续期证书）……'
        acme_email=$1
        acme_tmp=$(mktemp -d /tmp/sb-acme.XXXXXX) || err '无法创建 acme.sh 临时目录。'
        acme_bootstrap_installed=0

        if acme_download_official_source "$acme_tmp"; then
            if acme_install_from_source_dir "$ACME_SOURCE_DIR" "$acme_email"; then
                acme_bootstrap_installed=1
                msg '已通过 acme.sh 官方源码完成安装。'
            else
                warn '官方源码已下载，但 acme.sh 安装步骤失败；将尝试系统软件源。'
            fi
        else
            warn '无法连接可用的 GitHub 官方源码入口；将尝试系统软件源。'
        fi
        rm -rf "$acme_tmp"

        if [ "$acme_bootstrap_installed" -ne 1 ]; then
            acme_install_from_system_package "$acme_email" ||
                err 'acme.sh 安装失败：官方源码下载不可用，且当前 Debian/Alpine 软件源无法提供可用的软件包。请检查 GitHub 443 出站连接及 APT/APK 软件源。'
        fi
    fi
    [ -x /root/.acme.sh/acme.sh ] || err 'acme.sh 安装失败：目标程序不存在或不可执行。'
    start_cron
}

acme_supports_dual_listener() {
    acme_candidate=$1
    [ -r "$acme_candidate" ] || return 1
    grep -Fq 'Le_Listen_V4' "$acme_candidate" &&
        grep -Fq 'Le_Listen_V6' "$acme_candidate" &&
        grep -Fq 'ipv6only=1' "$acme_candidate"
}

ensure_acme_dual_listener_support() {
    acme_candidate=$1
    acme_supports_dual_listener "$acme_candidate" && return 0
    msg '当前 acme.sh 版本未确认支持 IPv4 / IPv6 双独立监听，尝试通过官方升级通道更新……'
    if ! run_with_timeout 180 "$acme_candidate" --upgrade --auto-upgrade 0; then
        warn 'acme.sh 官方升级失败；为避免双栈域名只监听一个地址族，HTTP-01 已停止。请检查 GitHub 出站连接，或选择 Cloudflare DNS-01。'
        return 1
    fi
    if ! acme_supports_dual_listener "$acme_candidate"; then
        warn '更新后的 acme.sh 仍未检测到双栈独立监听实现；请选择 Cloudflare DNS-01，避免 A / AAAA 验证不完整。'
        return 1
    fi
    msg 'acme.sh 已更新并确认支持双栈 HTTP-01 监听。'
}

acme_conf_value() {
    conf_file=$1
    conf_key=$2
    [ -r "$conf_file" ] || return 0
    sed -n "s/^${conf_key}='\(.*\)'$/\1/p" "$conf_file" | tail -n 1
}

acme_cf_credentials_match() {
    check_domain=$1
    check_token=$2
    check_zone_id=$3

    domain_conf="/root/.acme.sh/${check_domain}_ecc/${check_domain}.conf"
    [ "$(acme_conf_value "$domain_conf" Le_Webroot)" = dns_cf ] || return 1
    saved_token=$(acme_conf_value "$domain_conf" CF_Token)
    saved_zone_id=$(acme_conf_value "$domain_conf" CF_Zone_ID)
    case "$saved_zone_id" in *[!A-Fa-f0-9]*) return 1 ;; esac
    [ "$saved_token" = "$check_token" ] && [ "${#saved_zone_id}" -eq 32 ] &&
        { [ -z "$check_zone_id" ] || [ "$saved_zone_id" = "$check_zone_id" ]; }
}

lookup_cf_zone_id() {
    cf_lookup_token=$1
    cf_lookup_zone=$2
    cf_lookup_url=https://api.cloudflare.com/client/v4/zones
    if [ -n "$3" ]; then
        cf_lookup_url="$cf_lookup_url/$3"
        set --
    else
        set -- --get --data-urlencode "name=$cf_lookup_zone"
    fi
    cf_lookup_response=$(printf 'Authorization: Bearer %s\n' "$cf_lookup_token" |
        curl -fsS --connect-timeout 10 --max-time 25 --header @- "$@" "$cf_lookup_url") || return 1
    printf '%s\n' "$cf_lookup_response" | jq -er --arg zone "$cf_lookup_zone" '
        select(.success == true) |
        (.result | if type == "object" then [.] elif type == "array" then . else [] end) |
        [.[] | select((.name | ascii_downcase) == ($zone | ascii_downcase)) | .id |
         strings | select(test("^[A-Fa-f0-9]{32}$"))] |
        if length == 1 then .[0] else empty end'
}

save_acme_cf_credentials() (
    [ -s "$1" ] || return 1
    umask 077
    acme_conf_tmp=$(mktemp "$1.tmp.XXXXXX") || return 1
    if ! { sed '/^CF_Token=/d; /^CF_Zone_ID=/d' "$1" &&
           printf "\nCF_Token='%s'\nCF_Zone_ID='%s'\n" "$2" "$3"; } > "$acme_conf_tmp" ||
       ! mv -f "$acme_conf_tmp" "$1"; then
        rm -f "$acme_conf_tmp"
        return 1
    fi
)

restore_acme_cf_credentials() {
    if [ -n "${acme_conf_backup:-}" ]; then
        if ! mv -f "$acme_conf_backup" "$acme_domain_conf"; then
            warn '无法恢复签发前的 ACME 续期配置。'
            return 1
        fi
        acme_conf_backup=""
        return 0
    fi
    if [ "${acme_conf_existed:-1}" = 0 ] && [ -n "${acme_domain_conf:-}" ]; then
        # A first-time failed issue must not leave the DNS API token persisted
        # in a newly-created per-domain ACME config.
        rm -f "$acme_domain_conf" || {
            warn '首次 DNS-01 失败后，无法删除新建的 ACME 域名配置；请检查文件权限。'
            return 1
        }
    fi
    return 0
}

issue_cloudflare_cert() {
    domain=$1
    valid_cert_domain "$domain" || { warn '证书域名格式无效；请填写你控制的 DNS 域名，不要填写 IP 地址。'; return 1; }
    [ -n "$CF_ZONE_NAME" ] || { warn '缺少 Cloudflare DNS 区域主域名；请重新运行安装向导并填写你管理的域名。'; return 1; }
    if ! domain_belongs_to_zone "$domain" "$CF_ZONE_NAME"; then
        warn "证书域名 $domain 不属于 Cloudflare 区域 $CF_ZONE_NAME。"
        warn '请填写你自己管理的域名下的主机名；Reality SNI（例如 www.bing.com）不能作为 TLS 证书域名。'
        return 1
    fi
    [ -s "$CF_TOKEN_FILE" ] || { warn 'Cloudflare API Token 文件不存在。'; return 1; }
    token=$(cat "$CF_TOKEN_FILE")
    case "$token" in ''|*[!A-Za-z0-9._~+/=-]*) warn 'Cloudflare DNS API Token 格式无效。'; return 1 ;; esac

    zone_id=$(cat "$CF_ZONE_ID_FILE" 2>/dev/null || true)
    if [ -n "$zone_id" ]; then
        case "$zone_id" in *[!A-Fa-f0-9]*) warn 'Cloudflare Zone ID 格式无效。'; return 1 ;; esac
        [ "${#zone_id}" -eq 32 ] || { warn 'Cloudflare Zone ID 必须是 32 位十六进制字符串。'; return 1; }
        zone_id=$(printf '%s' "$zone_id" | tr 'A-F' 'a-f')
    fi
    if [ -z "$zone_id" ] || ! acme_cf_credentials_match "$domain" "$token" "$zone_id"; then
        resolved_zone_id=$(lookup_cf_zone_id "$token" "$CF_ZONE_NAME" "$zone_id") || {
            warn "无法验证 Cloudflare 区域 $CF_ZONE_NAME；请检查 DNS API Token 的区域权限和 Zone ID。"
            return 1
        }
        if [ -n "$zone_id" ] && [ "$resolved_zone_id" != "$zone_id" ]; then
            warn 'Cloudflare Zone ID 与填写的区域不匹配。'
            return 1
        fi
        zone_id=$resolved_zone_id
    fi

    [ -x /root/.acme.sh/acme.sh ] || { warn '找不到 acme.sh，请重新运行安装向导安装 ACME 客户端。'; return 1; }
    msg "通过 Cloudflare DNS-01 为 $domain 申请/检查证书……"

    acme_internal_dir="/root/.acme.sh/${domain}_ecc"
    if [ -n "${APP_DIR:-}" ] && [ -d "$APP_DIR" ] && [ ! -e "$acme_internal_dir" ]; then
        printf '%s\n' "$domain" >> "$APP_DIR/managed-acme-domains"
    fi
    acme_domain_conf="$acme_internal_dir/${domain}.conf"
    acme_conf_backup=""
    acme_conf_existed=0
    set -- --issue --server letsencrypt --dns dns_cf -d "$domain" --keylength ec-384
    if [ -s "$acme_domain_conf" ]; then
        acme_conf_existed=1
        acme_conf_backup=$(mktemp "$acme_domain_conf.backup.XXXXXX") || return 1
        if ! cat "$acme_domain_conf" > "$acme_conf_backup"; then rm -f "$acme_conf_backup"; return 1; fi
        if [ "$(acme_conf_value "$acme_domain_conf" Le_Webroot)" != dns_cf ]; then set -- "$@" --force; fi
    fi
    acme_issue_status=0
    CF_Token="$token" CF_Zone_ID="$zone_id" run_with_timeout 300 /root/.acme.sh/acme.sh "$@" || acme_issue_status=$?

    case "$acme_issue_status" in
        0|2)
            if [ "$acme_issue_status" -eq 2 ]; then
                if [ -n "${APP_DIR:-}" ] && [ -d "$APP_DIR" ] && [ ! -e "$acme_internal_dir" ]; then
        printf '%s\n' "$domain" >> "$APP_DIR/managed-acme-domains"
    fi
    acme_internal_cert="$acme_internal_dir/fullchain.cer"
                acme_internal_key="$acme_internal_dir/${domain}.key"
                if [ ! -s "$acme_internal_cert" ] || [ ! -s "$acme_internal_key" ]; then
                    warn 'acme.sh 表示证书无需续期，但找不到完整的现有 ECC 证书/私钥文件。'
                    warn '请检查 /root/.acme.sh 中该域名的证书目录；不要删除该目录。'
                    restore_acme_cf_credentials || true
                    return 1
                fi
                if ! cert_matches_domain "$acme_internal_cert" "$domain" ||
                   ! openssl x509 -in "$acme_internal_cert" -noout -checkend 0 >/dev/null 2>&1; then
                    warn 'acme.sh 现有证书不匹配当前域名或已经过期，拒绝安装。'
                    restore_acme_cf_credentials || true
                    return 1
                fi
                msg 'acme.sh 检测到证书尚未到续期时间；将检查并复用现有证书。'
            else
                msg 'acme.sh 已成功签发或更新证书。'
            fi
            ;;
        *)
            warn "acme.sh 证书申请失败，退出码：$acme_issue_status。"
            warn '请检查 Cloudflare Token、Zone ID、区域权限、域名 DNS 托管状态及 acme.sh 日志。'
            restore_acme_cf_credentials || true
            return 1
            ;;
    esac

    if [ "$(acme_conf_value "$acme_domain_conf" Le_Webroot)" != dns_cf ] ||
       ! save_acme_cf_credentials "$acme_domain_conf" "$token" "$zone_id"; then
        warn '无法保存此证书的 Cloudflare DNS-01 续期凭据。'
        restore_acme_cf_credentials || true
        return 1
    fi

    if ! install_acme_cert_pair /root/.acme.sh/acme.sh "$domain"; then
        restore_acme_cf_credentials || true
        return 1
    fi
    if [ -n "$acme_conf_backup" ]; then rm -f "$acme_conf_backup"; fi
    msg '已保存该证书的 Cloudflare DNS-01 续期凭据。'
}
http01_failure_hint() {
    http01_log_file=$1
    [ -r "$http01_log_file" ] || return 0
    if grep -Eiq 'Invalid status.*521|Invalid response.*: *521|HTTP[^0-9]*521' "$http01_log_file"; then
        warn '检测到 Cloudflare HTTP 521：Cloudflare 边缘节点无法连接到源站。'
        warn '请检查 Cloudflare 中配置的源站 A/AAAA 是否指向当前 VPS，以及 TCP 80 是否允许 Cloudflare 入站。'
        warn '同时检查 VPS 防火墙、安全组和服务商 IPv6 入站规则；HTTP-01 只能使用公网 TCP 80。'
        warn 'NAT64 出站成功不代表公网 IPv4 入站可用，也不能修复 Cloudflare 521。'
        warn '可临时将该域名记录切换为 DNS only（灰云），让 AAAA 直接指向 VPS IPv6 后重试；也可改用 Cloudflare DNS-01。'
    elif grep -Eiq 'Invalid status.*522|Invalid response.*: *522|HTTP[^0-9]*522' "$http01_log_file"; then
        warn '检测到 Cloudflare HTTP 522：Cloudflare 连接源站超时；请检查 IPv6 路由、TCP 80 入站和防火墙规则。'
    fi
}

run_http01_issue_logged() {
    http01_output_log=$1
    http01_status_file=$2
    shift 2
    rm -f "$http01_status_file"
    (
        set +e
        "$@"
        http01_command_status=$?
        printf '%s\n' "$http01_command_status" > "$http01_status_file"
        exit 0
    ) 2>&1 | tee "$http01_output_log"
    [ -s "$http01_status_file" ] || return 1
    return 0
}

issue_http_cert() {
    domain=$1
    valid_cert_domain "$domain" || { warn 'HTTP-01 证书域名格式无效；请输入你管理的 DNS 域名。'; return 1; }
    # Do not reject a busy TCP/80 listener before asking acme.sh: when the
    # existing certificate is not due for renewal, acme.sh skips the challenge
    # entirely and the valid certificate can still be reused. If renewal is due,
    # acme.sh itself reports the standalone HTTP-01 bind/validation failure.
    if ! command -v socat >/dev/null 2>&1; then
        if [ "$OS_FAMILY" = alpine ]; then
            apk add --no-cache socat || return 1
        else
            debian_install_packages --no-install-recommends socat || return 1
        fi
    fi
    install_acme '' || { warn 'acme.sh 安装或检查失败。'; return 1; }
    acme_home=${ACME_HOME:-/root/.acme.sh}
    acme_bin="$acme_home/acme.sh"
    [ -x "$acme_bin" ] || { warn "找不到可执行的 acme.sh：$acme_bin"; return 1; }

    msg "通过 Let's Encrypt HTTP-01 为 $domain 申请/检查证书（不需要 Cloudflare Token）……"
    run_with_timeout 30 "$acme_bin" --set-default-ca --server letsencrypt >/dev/null || {
        warn "无法在 30 秒内将 Let's Encrypt 设置为默认 CA。"; return 1;
    }

    # acme.sh returns 2 when a valid certificate exists but is not yet due for renewal.
    # Treat that as a reusable certificate only after validating both the cert and key.
    acme_internal_dir="$acme_home/${domain}_ecc"
    acme_internal_cert="$acme_internal_dir/fullchain.cer"
    acme_internal_key="$acme_internal_dir/${domain}.key"
    acme_issue_status=0
    acme_issue_log=$(umask 077; mktemp /tmp/sb-manager-http01.XXXXXX) || {
        warn '无法创建 HTTP-01 诊断日志。'; return 1;
    }
    acme_issue_status_file="${acme_issue_log}.status"
    set -- --issue --server letsencrypt --standalone -d "$domain" --keylength ec-384

    # Detect the local listener families independently from advertised node IPs.
    # A NAT VPS may have a private local IPv4 address which is still the correct
    # socket to receive a provider's public IPv4 port mapping.
    http01_local_ipv4=$(ip -o -4 addr show scope global 2>/dev/null || true)
    http01_route_ipv6=$(native_route_source 6 2>/dev/null || true)
    http01_local_ipv6=$(detect_origin_ip 6 "$http01_route_ipv6" 2>/dev/null || true)
    if [ -n "$http01_local_ipv4" ]; then set -- "$@" --listen-v4; fi
    if [ -n "$http01_local_ipv6" ]; then set -- "$@" --listen-v6; fi
    if [ -n "$http01_local_ipv4" ] && [ -n "$http01_local_ipv6" ]; then
        ensure_acme_dual_listener_support "$acme_bin" || {
            warn "HTTP-01 双栈监听无法安全保证；诊断输出保留在：$acme_issue_log"
            return 1
        }
        msg 'HTTP-01 将同时监听 IPv4 和 IPv6 TCP 80，以兼容域名的 A / AAAA 验证。'
    elif [ -n "$http01_local_ipv6" ]; then
        msg 'HTTP-01 将在 IPv6 TCP 80 上监听（纯 IPv6 / IPv6 入站）。'
    elif [ -n "$http01_local_ipv4" ]; then
        msg 'HTTP-01 将在 IPv4 TCP 80 上监听。'
    else
        warn '未检测到本机可用于 HTTP-01 的全局 IPv4 / IPv6 地址；请改用 Cloudflare DNS-01 或检查网络地址配置。'
        warn "诊断输出保留在：$acme_issue_log"
        return 1
    fi
    if ! run_http01_issue_logged "$acme_issue_log" "$acme_issue_status_file" \
        run_with_timeout 300 "$acme_bin" "$@"; then
        warn '无法记录 HTTP-01 ACME 执行状态；请检查系统 tee、临时目录和权限。'
        rm -f "$acme_issue_status_file"
        warn "诊断输出保留在：$acme_issue_log"
        return 1
    fi
    acme_issue_status=$(cat "$acme_issue_status_file" 2>/dev/null || printf 1)
    rm -f "$acme_issue_status_file"
    case "$acme_issue_status" in
        0|2) rm -f "$acme_issue_log" ;;
        *) http01_failure_hint "$acme_issue_log"; warn "HTTP-01 诊断日志保留在：$acme_issue_log" ;;
    esac

    case "$acme_issue_status" in
        0)
            msg 'acme.sh 已成功签发或更新 HTTP-01 证书。'
            ;;
        2)
            if [ ! -s "$acme_internal_cert" ] || [ ! -s "$acme_internal_key" ]; then
                warn 'acme.sh 表示证书无需续期，但找不到完整的现有 ECC 证书/私钥文件。'
                warn "请检查 $acme_internal_dir；不要删除该目录。"
                return 1
            fi
            if ! check_cert_pair "$acme_internal_cert" "$acme_internal_key" "$domain"; then
                warn 'acme.sh 跳过续期，但现有证书或私钥无效、过期或与域名不匹配；拒绝继续。'
                return 1
            fi
            msg 'acme.sh 检测到证书尚未到续期时间；现有证书和私钥有效，将复用现有证书。'
            ;;
        *)
            warn "acme.sh HTTP-01 证书处理失败，退出码：$acme_issue_status。"
            warn '请检查域名 A/AAAA 解析、公网 TCP 80、防火墙及 acme.sh 日志。'
            return 1
            ;;
    esac

    install_acme_cert_pair "$acme_bin" "$domain" || {
        warn 'acme.sh 无法安全安装 HTTP-01 证书；原有证书（如有）已恢复。'
        return 1
    }
    msg 'HTTP-01 证书已安装并通过域名、有效期及证书/私钥匹配检查。'
}

check_cert_pair() {
    cert=$1
    key=$2
    domain=$3
    [ -r "$cert" ] || { warn "证书文件不可读：$cert"; return 1; }
    [ -r "$key" ] || { warn "私钥文件不可读：$key"; return 1; }
    openssl x509 -in "$cert" -noout >/dev/null 2>&1 || { warn '证书 PEM 格式无效。'; return 1; }
    openssl pkey -in "$key" -noout >/dev/null 2>&1 || { warn '私钥 PEM 格式无效或带有不受支持的口令。'; return 1; }
    cert_host_out=$(openssl x509 -in "$cert" -noout -checkhost "$domain" 2>/dev/null) || { warn "证书不包含域名 $domain。"; return 1; }
    case "$cert_host_out" in
        *'does match certificate'*) ;;
        *) warn "证书不包含域名 $domain。"; return 1 ;;
    esac
    openssl x509 -in "$cert" -noout -checkend 0 >/dev/null 2>&1 || { warn "证书已过期：$domain。"; return 1; }
    cert_pub=$(openssl x509 -in "$cert" -pubkey -noout 2>/dev/null) || { warn '无法读取证书公钥。'; return 1; }
    key_pub=$(openssl pkey -in "$key" -pubout 2>/dev/null) || { warn '无法读取私钥对应的公钥。'; return 1; }
    [ -n "$cert_pub" ] && [ "$cert_pub" = "$key_pub" ] || { warn '证书和私钥不匹配。'; return 1; }
    return 0
}

install_acme_cert_pair() {
    install_acme_bin=$1
    install_acme_domain=$2
    acme_pair_backup_dir=$(umask 077; mktemp -d "$CERT_DIR/.acme-cert-backup.XXXXXX") || return 1
    acme_pair_had_cert=0
    acme_pair_had_key=0
    if [ -e "$CERT_FILE" ]; then
        cp -p "$CERT_FILE" "$acme_pair_backup_dir/fullchain.pem" || { rm -rf "$acme_pair_backup_dir"; return 1; }
        acme_pair_had_cert=1
    fi
    if [ -e "$KEY_FILE" ]; then
        cp -p "$KEY_FILE" "$acme_pair_backup_dir/privkey.pem" || { rm -rf "$acme_pair_backup_dir"; return 1; }
        acme_pair_had_key=1
    fi

    acme_pair_old_umask=$(umask)
    umask 027
    if run_with_timeout 180 "$install_acme_bin" --install-cert -d "$install_acme_domain" --ecc \
          --key-file "$KEY_FILE" --fullchain-file "$CERT_FILE" --reloadcmd "$RELOAD_HOOK"; then
        acme_pair_install_status=0
    else
        acme_pair_install_status=1
    fi
    umask "$acme_pair_old_umask"

    if [ "$acme_pair_install_status" -eq 0 ] &&
       chown root:sing-box "$CERT_FILE" "$KEY_FILE" &&
       chmod 0644 "$CERT_FILE" && chmod 0640 "$KEY_FILE" &&
       check_cert_pair "$CERT_FILE" "$KEY_FILE" "$install_acme_domain"; then
        rm -rf "$acme_pair_backup_dir"
        return 0
    fi

    warn 'ACME 证书安装或最终校验失败；正在恢复此前的证书和私钥。'
    acme_pair_restore_status=0
    if [ "$acme_pair_had_cert" -eq 1 ]; then cp -p "$acme_pair_backup_dir/fullchain.pem" "$CERT_FILE" || acme_pair_restore_status=1; else rm -f "$CERT_FILE" || acme_pair_restore_status=1; fi
    if [ "$acme_pair_had_key" -eq 1 ]; then cp -p "$acme_pair_backup_dir/privkey.pem" "$KEY_FILE" || acme_pair_restore_status=1; else rm -f "$KEY_FILE" || acme_pair_restore_status=1; fi
    if [ "$acme_pair_had_cert" -eq 1 ] && [ "$acme_pair_had_key" -eq 1 ]; then
        chown root:sing-box "$CERT_FILE" "$KEY_FILE" 2>/dev/null || acme_pair_restore_status=1
        chmod 0644 "$CERT_FILE" 2>/dev/null || acme_pair_restore_status=1
        chmod 0640 "$KEY_FILE" 2>/dev/null || acme_pair_restore_status=1
    fi
    if [ "$acme_pair_restore_status" -ne 0 ]; then
        warn "原有证书文件未能完全恢复；备份保留在 $acme_pair_backup_dir。"
        return 1
    fi
    if ! "$RELOAD_HOOK" >/dev/null 2>&1; then
        warn '原有证书已恢复，但服务重载失败；请手动检查 sing-box 服务状态。'
    fi
    rm -rf "$acme_pair_backup_dir"
    return 1
}

install_manual_cert() {
    domain=$1
    if [ "$#" -eq 3 ]; then
        src_cert=$2
        src_key=$3
    else
        ask_value '请输入 fullchain.pem / 证书链文件路径' ''
        src_cert=$REPLY
        ask_value '请输入 privkey.pem / 私钥文件路径' ''
        src_key=$REPLY
    fi
    manual_stage_dir=$(umask 077; mktemp -d "$CERT_DIR/.manual-cert-stage.XXXXXX") || err '无法创建证书暂存目录。'
    if ! cp -- "$src_cert" "$manual_stage_dir/fullchain.pem" || ! cp -- "$src_key" "$manual_stage_dir/privkey.pem"; then
        rm -rf "$manual_stage_dir"
        err '复制手动证书到暂存目录失败；现有证书未更改。'
    fi
    chown root:sing-box "$manual_stage_dir/fullchain.pem" "$manual_stage_dir/privkey.pem" || { rm -rf "$manual_stage_dir"; err '无法设置暂存证书所有者。'; }
    chmod 0644 "$manual_stage_dir/fullchain.pem" || { rm -rf "$manual_stage_dir"; err '无法设置暂存证书权限。'; }
    chmod 0640 "$manual_stage_dir/privkey.pem" || { rm -rf "$manual_stage_dir"; err '无法设置暂存私钥权限。'; }
    check_cert_pair "$manual_stage_dir/fullchain.pem" "$manual_stage_dir/privkey.pem" "$domain" || { rm -rf "$manual_stage_dir"; err '手动证书校验失败；现有证书未更改。'; }

    manual_had_cert=0; manual_had_key=0
    if [ -e "$CERT_FILE" ]; then cp -p "$CERT_FILE" "$manual_stage_dir/old-fullchain.pem" || { rm -rf "$manual_stage_dir"; err '无法备份现有证书。'; }; manual_had_cert=1; fi
    if [ -e "$KEY_FILE" ]; then cp -p "$KEY_FILE" "$manual_stage_dir/old-privkey.pem" || { rm -rf "$manual_stage_dir"; err '无法备份现有私钥。'; }; manual_had_key=1; fi
    if ! mv -f "$manual_stage_dir/fullchain.pem" "$CERT_FILE" || ! mv -f "$manual_stage_dir/privkey.pem" "$KEY_FILE" || ! check_cert_pair "$CERT_FILE" "$KEY_FILE" "$domain"; then
        manual_restore_status=0
        if [ "$manual_had_cert" -eq 1 ]; then cp -p "$manual_stage_dir/old-fullchain.pem" "$CERT_FILE" || manual_restore_status=1; else rm -f "$CERT_FILE" || manual_restore_status=1; fi
        if [ "$manual_had_key" -eq 1 ]; then cp -p "$manual_stage_dir/old-privkey.pem" "$KEY_FILE" || manual_restore_status=1; else rm -f "$KEY_FILE" || manual_restore_status=1; fi
        if [ "$manual_restore_status" -eq 0 ]; then
            rm -rf "$manual_stage_dir"
            err '安装手动证书失败；原有证书文件已恢复。'
        else
            warn "原有证书文件未能完全恢复；备份保留在 $manual_stage_dir。"
            err '安装手动证书失败；请检查保留的证书备份目录。'
        fi
    fi
    rm -rf "$manual_stage_dir"
    CERT_MODE=manual
}

cloudflared_supports_token_file() {
    cf_candidate=$1
    cf_version=$("$cf_candidate" --version 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i=="version") {print $(i+1); exit}}' | sed 's/[^0-9.].*$//')
    [ -n "$cf_version" ] || return 1
    awk -F. -v v="$cf_version" 'BEGIN {
        n=split(v,a,"."); if(n<2) exit 1;
        year=a[1]+0; minor=a[2]+0;
        if(year>2025 || (year==2025 && minor>=4)) exit 0;
        exit 1;
    }'
}

download_cloudflared_release() {
    cf_release_asset=$1
    cf_release_target=$2
    cf_release=$(curl -fsSL --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 15 --max-time 60 \
        https://api.github.com/repos/cloudflare/cloudflared/releases/latest) || return 1
    cf_asset=$(printf '%s' "$cf_release" | jq -ce --arg asset "$cf_release_asset" '
        [.assets[] | select(.name == $asset and (.digest | type == "string" and test("^sha256:[0-9a-f]{64}$")))] |
        select(length == 1) | .[0]') || return 1
    cf_url=$(printf '%s' "$cf_asset" | jq -r '.browser_download_url') || return 1
    case "$cf_url" in
        https://github.com/cloudflare/cloudflared/releases/download/*/"$cf_release_asset") ;;
        *) return 1 ;;
    esac
    cf_digest=$(printf '%s' "$cf_asset" | jq -r '.digest | sub("^sha256:"; "")') || return 1
    curl -fL --proto '=https' --proto-redir '=https' --retry 3 --connect-timeout 15 --max-time 180 \
        "$cf_url" -o "$cf_release_target" || return 1
    printf '%s  %s\n' "$cf_digest" "$cf_release_target" | sha256sum -c - >/dev/null || return 2
}

download_cloudflared_package() (
    cf_package_arch=$1
    cf_package_target=$2
    if [ "$OS_FAMILY" = alpine ] && { ! command -v gpgv >/dev/null || ! command -v dpkg-deb >/dev/null; }; then
        apk add --no-cache gpgv dpkg || return 1
    fi
    command -v gpgv >/dev/null && command -v dpkg-deb >/dev/null || return 1
    cf_work=$(mktemp -d) || return 1
    trap 'rm -rf "$cf_work"' EXIT
    trap 'exit 1' HUP INT TERM
    cf_pkg_repo='https://pkg.cloudflare.com/cloudflared'
    cf_pkg_index="main/binary-$cf_package_arch/Packages.gz"
    cf_package_fetch() {
        curl -fsSL --proto '=https' --proto-redir '=https' --connect-timeout 10 --max-time 180 "$1" -o "$2"
    }

    cf_package_fetch 'https://pkg.cloudflare.com/cloudflare-main.gpg' "$cf_work/cloudflare.gpg" &&
        cf_package_fetch "$cf_pkg_repo/dists/any/InRelease" "$cf_work/InRelease" &&
        gpgv --keyring "$cf_work/cloudflare.gpg" --output "$cf_work/Release" "$cf_work/InRelease" || return 1
    cf_index_hash=$(awk -v path="$cf_pkg_index" '
        $0 == "SHA256:" { sha256 = 1; next }
        /^[^[:space:]]/ { sha256 = 0 }
        sha256 && $3 == path { print $1; exit }
    ' "$cf_work/Release")
    [ "${#cf_index_hash}" -eq 64 ] || return 1
    cf_package_fetch "$cf_pkg_repo/dists/any/$cf_pkg_index" "$cf_work/Packages.gz" &&
        printf '%s  %s\n' "$cf_index_hash" "$cf_work/Packages.gz" | sha256sum -c - >/dev/null || return 1
    gzip -dc "$cf_work/Packages.gz" > "$cf_work/Packages" || return 1
    cf_package_info=$(awk -v arch="$cf_package_arch" '
        BEGIN { RS = ""; FS = "\n" }
        {
            name = architecture = file = sha256 = ""
            for (i = 1; i <= NF; i++) {
                if ($i ~ /^Package: /) name = substr($i, 10)
                if ($i ~ /^Architecture: /) architecture = substr($i, 15)
                if ($i ~ /^Filename: /) file = substr($i, 11)
                if ($i ~ /^SHA256: /) sha256 = substr($i, 9)
            }
            if (name == "cloudflared" && architecture == arch && file != "" && length(sha256) == 64) {
                print sha256 " " file
                exit
            }
        }
    ' "$cf_work/Packages")
    cf_deb_path=${cf_package_info#* }
    case "$cf_deb_path" in
        *..*|*[!A-Za-z0-9./_+~-]*) return 1 ;;
        pool/*/*.deb) ;;
        *) return 1 ;;
    esac
    cf_package_fetch "$cf_pkg_repo/$cf_deb_path" "$cf_work/cloudflared.deb" &&
        printf '%s  %s\n' "${cf_package_info%% *}" "$cf_work/cloudflared.deb" | sha256sum -c - >/dev/null &&
        dpkg-deb -x "$cf_work/cloudflared.deb" "$cf_work/extracted" &&
        [ -f "$cf_work/extracted/usr/bin/cloudflared" ] &&
        cp "$cf_work/extracted/usr/bin/cloudflared" "$cf_package_target"
)

install_cloudflared() {
    if [ -x "$CLOUDFLARED_BIN" ] && cloudflared_supports_token_file "$CLOUDFLARED_BIN"; then
        return 0
    fi
    existing_cf=$(command -v cloudflared 2>/dev/null || true)
    if [ -n "$existing_cf" ] && [ -x "$existing_cf" ] && cloudflared_supports_token_file "$existing_cf"; then
        CLOUDFLARED_BIN=$existing_cf
        msg "使用系统已有 cloudflared：$CLOUDFLARED_BIN"
        return 0
    fi

    arch=$(uname -m)
    case "$arch" in
        x86_64|amd64) cf_arch=amd64 ;;
        aarch64|arm64) cf_arch=arm64 ;;
        armv7l|armv6l) cf_arch=arm ;;
        *) err "暂不支持自动安装 cloudflared 的 CPU 架构：$arch" ;;
    esac
    if [ "$OS_FAMILY" = alpine ]; then apk add --no-cache gcompat >/dev/null 2>&1 || true; fi
    install -d -m 0755 "${CLOUDFLARED_BIN%/*}"
    tmp_cf=$(mktemp "${CLOUDFLARED_BIN%/*}/.cloudflared.XXXXXX")
    cf_status=0
    download_cloudflared_release "cloudflared-linux-$cf_arch" "$tmp_cf" || cf_status=$?
    if [ "$cf_status" -eq 2 ]; then
        rm -f "$tmp_cf"; err 'cloudflared 发布文件的 SHA-256 校验失败。'
    elif [ "$cf_status" -ne 0 ]; then
        msg 'GitHub 发布不可用，尝试 Cloudflare 官方签名软件源……'
        download_cloudflared_package "$cf_arch" "$tmp_cf" || {
            rm -f "$tmp_cf"; err '无法下载并校验 cloudflared。请检查 VPS 到 pkg.cloudflare.com 的出站网络。'
        }
    fi
    chmod 0755 "$tmp_cf"
    if ! cloudflared_supports_token_file "$tmp_cf"; then
        rm -f "$tmp_cf"
        err '下载的 cloudflared 版本无法运行或低于 2025.4.0（不支持安全的 --token-file）。'
    fi
    mv -f "$tmp_cf" "$CLOUDFLARED_BIN" || { rm -f "$tmp_cf"; err '无法安装已校验的 cloudflared。'; }
    printf 'managed-by-sb-manager\n' > "$APP_DIR/cloudflared-managed"
    chmod 0600 "$APP_DIR/cloudflared-managed"
    msg "cloudflared 已安装：$CLOUDFLARED_BIN ($arch)"
}

create_cloudflared_service() {
    if [ "$ARGO_MODE" = quick ]; then
        cat > "$CLOUDFLARED_RUN" <<EOF_RUN
#!/bin/sh
set -eu
umask 077
port=\$(jq -er '.inbounds[] | select(.tag == "vless-ws-argo-in" and .listen == "127.0.0.1") | .listen_port | select(type == "number" and . >= 1024 and . <= 65535 and floor == .)' '$CONFIG_FILE')
case "\$port" in ''|*[!0-9]*) exit 1 ;; esac
edge_ip_version=auto
if ! ip -4 route get 1.1.1.1 >/dev/null 2>&1; then
    ip -6 route get 2606:4700:4700::1111 >/dev/null 2>&1 || { echo 'VPS 没有可用的 IPv4 / IPv6 出站路由。' >&2; exit 1; }
    edge_ip_version=6
elif ! ip -6 route get 2606:4700:4700::1111 >/dev/null 2>&1; then
    edge_ip_version=4
fi
cd '$CLOUDFLARED_RUNTIME'
printf '%s\n' "\$\$" > quick.pid
exec > quick.log 2>&1
exec '$CLOUDFLARED_BIN' tunnel --edge-ip-version "\$edge_ip_version" --protocol http2 --no-autoupdate --loglevel info --url "http://127.0.0.1:\$port"
EOF_RUN
    else
        [ -s "$ARGO_TOKEN_FILE" ] || err "Cloudflare Tunnel Token 文件不存在：$ARGO_TOKEN_FILE"
        cat > "$CLOUDFLARED_RUN" <<EOF_RUN
#!/bin/sh
set -eu
umask 077
TOKEN_FILE='$ARGO_TOKEN_FILE'
[ -s "\$TOKEN_FILE" ] || { echo 'Cloudflare Tunnel Token 文件不存在。' >&2; exit 1; }
edge_ip_version=auto
if ! ip -4 route get 1.1.1.1 >/dev/null 2>&1; then
    ip -6 route get 2606:4700:4700::1111 >/dev/null 2>&1 || { echo 'VPS 没有可用的 IPv4 / IPv6 出站路由。' >&2; exit 1; }
    edge_ip_version=6
elif ! ip -6 route get 2606:4700:4700::1111 >/dev/null 2>&1; then
    edge_ip_version=4
fi
cd '$CLOUDFLARED_RUNTIME'
printf '%s\n' "\$\$" > fixed.pid
: > fixed.log
exec >> fixed.log 2>&1
exec '$CLOUDFLARED_BIN' tunnel --edge-ip-version "\$edge_ip_version" --protocol auto --no-autoupdate --loglevel info run --token-file "\$TOKEN_FILE"
EOF_RUN
    fi
    chown root:sing-box "$CLOUDFLARED_RUN"
    chmod 0750 "$CLOUDFLARED_RUN"

    if [ "$SERVICE_KIND" = systemd ]; then
        cat > "/etc/systemd/system/$CLOUDFLARED_SERVICE.service" <<EOF_CF_SERVICE
[Unit]
Description=Cloudflare Tunnel for sing-box VLESS WS
Wants=network-online.target
After=network-online.target sing-box.service

[Service]
Type=simple
User=sing-box
Group=sing-box
ExecStart=$CLOUDFLARED_RUN
RuntimeDirectory=$CLOUDFLARED_SERVICE
RuntimeDirectoryMode=0750
RuntimeDirectoryPreserve=yes
Restart=always
RestartSec=5
NoNewPrivileges=true
PrivateTmp=true
ProtectHome=true

[Install]
WantedBy=multi-user.target
EOF_CF_SERVICE
        systemctl daemon-reload
        systemctl enable "$CLOUDFLARED_SERVICE" >/dev/null
    elif [ "$SERVICE_KIND" = openrc ]; then
        cat > "/etc/init.d/$CLOUDFLARED_SERVICE" <<EOF_CF_SERVICE
#!/sbin/openrc-run
description="Cloudflare Tunnel for sing-box VLESS WS"
command="$CLOUDFLARED_RUN"
command_user="sing-box:sing-box"
command_background="yes"
pidfile="/run/$CLOUDFLARED_SERVICE.pid"

depend() {
    need net
    after sing-box
}

start_pre() {
    checkpath --directory --owner sing-box:sing-box --mode 0750 '$CLOUDFLARED_RUNTIME'
}
EOF_CF_SERVICE
        chmod 0755 "/etc/init.d/$CLOUDFLARED_SERVICE"
        rc-update add "$CLOUDFLARED_SERVICE" default >/dev/null 2>&1 ||
            err "无法将 Cloudflare Tunnel 加入 OpenRC default 启动级别；请检查 rc-update。"
    else
        err '无法识别 systemd / OpenRC，不能创建 Cloudflare Tunnel 服务。'
    fi
}

argo_quick_process_matches_port() {
    IFS= read -r quick_pid < "$CLOUDFLARED_RUNTIME/quick.pid" || return 1
    case "$quick_pid" in ''|0|*[!0-9]*) return 1 ;; esac
    [ -r "/proc/$quick_pid/cmdline" ] || return 1
    tr '\000' '\n' < "/proc/$quick_pid/cmdline" | grep -Fxq "http://127.0.0.1:$ARGO_PORT"
}

argo_quick_hostname() {
    [ -s "$CLOUDFLARED_RUNTIME/quick.pid" ] && argo_quick_process_matches_port || return 1
    [ -f "$CLOUDFLARED_RUNTIME/quick.log" ] || return 1
    awk '
        !host && match($0, /https:\/\/[a-z0-9]([a-z0-9-]*[a-z0-9])?\.trycloudflare\.com([[:space:]|"]|$)/) {
            host = substr($0, RSTART + 8, RLENGTH - 8)
            sub(/[[:space:]|"]$/, "", host)
        }
        host && /Registered tunnel connection/ { print host; exit }
    ' "$CLOUDFLARED_RUNTIME/quick.log" | grep -E '^[a-z0-9]([a-z0-9-]*[a-z0-9])?\.trycloudflare\.com$'
}

start_cloudflared_service() {
    if [ "$ARGO_MODE" != quick ]; then
        [ -s "$ARGO_TOKEN_FILE" ] || return 1
        rm -f "$CLOUDFLARED_RUNTIME/fixed.log" || return 1
    fi
    if [ "$SERVICE_KIND" = systemd ]; then
        systemctl restart "$CLOUDFLARED_SERVICE" || return 1
    elif [ "$SERVICE_KIND" = openrc ]; then
        rc-service "$CLOUDFLARED_SERVICE" restart >/dev/null 2>&1 || rc-service "$CLOUDFLARED_SERVICE" start || return 1
    else return 1; fi

    tunnel_wait=0
    if [ "$ARGO_MODE" = quick ]; then
        until argo_quick_hostname >/dev/null; do
            [ "$tunnel_wait" -lt 60 ] || {
                warn "临时 Tunnel 60 秒内未完成注册，请检查 $CLOUDFLARED_RUNTIME/quick.log、VPS 出站网络和 TCP 7844。"
                tail -n 40 "$CLOUDFLARED_RUNTIME/quick.log" 2>/dev/null || true
                return 1
            }
            sleep 1
            tunnel_wait=$((tunnel_wait + 1))
        done
        msg "Cloudflare Quick Tunnel 已注册：$(argo_quick_hostname)"
        return 0
    fi

    until grep -Fq 'Registered tunnel connection' "$CLOUDFLARED_RUNTIME/fixed.log" 2>/dev/null; do
        [ "$tunnel_wait" -lt 150 ] || {
            warn "固定 Tunnel 150 秒内未确认注册，请检查 $CLOUDFLARED_RUNTIME/fixed.log、Token 和出站 UDP/TCP 7844。"
            tail -n 40 "$CLOUDFLARED_RUNTIME/fixed.log" 2>/dev/null || true
            return 1
        }
        sleep 1
        tunnel_wait=$((tunnel_wait + 1))
    done
    msg 'Cloudflare 固定 Tunnel 已确认注册。请确认 Public Hostname 的 Service 指向 http://127.0.0.1:本机Argo端口。'
}

cloudflared_service_active() {
    case "$SERVICE_KIND" in
        systemd) systemctl is-active --quiet "$CLOUDFLARED_SERVICE" ;;
        openrc) rc-service "$CLOUDFLARED_SERVICE" status >/dev/null 2>&1 ;;
        *) return 1 ;;
    esac
}

ws_probe_upgrade() {
    ws_probe_label=$1 ws_probe_url=$2 ws_probe_host=$3
    shift 3
    # A valid upgrade can hold the connection open until curl's deadline.
    # Validate the response headers independently of that timeout.
    ws_probe_response=$(curl --noproxy '*' --http1.1 --path-as-is --globoff -sS -D - -o /dev/null \
        --connect-timeout 4 --max-time 6 \
        -w '\nWS-Timing %{remote_ip}，连接 %{time_connect}s，TLS %{time_appconnect}s，首字节 %{time_starttransfer}s\n' \
        -H "Host: $ws_probe_host" -H 'Connection: Upgrade' -H 'Upgrade: websocket' \
        -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' -H 'Sec-WebSocket-Version: 13' \
        "$@" -- "$ws_probe_url" 2>&1) || true
    if ws_probe_summary=$(printf '%s\n' "$ws_probe_response" | awk '
        { sub(/\r$/, ""); header = tolower($0) }
        /^HTTP\/1\.[01] [0-9][0-9][0-9]([[:space:]]|$)/ {
            status = $2; upgrade = connection = accept = 0
        }
        header ~ /^upgrade:[[:space:]]*websocket[[:space:]]*$/ { upgrade = 1 }
        header ~ /^connection:[[:space:]]*(.*[,[:space:]])?upgrade([,[:space:]]|$)/ { connection = 1 }
        header ~ /^sec-websocket-accept:/ {
            key = $0; sub(/^[^:]+:[[:space:]]*/, "", key); sub(/[[:space:]]*$/, "", key)
            accept = (key == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=")
        }
        /^WS-Timing / { timing = substr($0, 11) }
        /^curl: / { error = $0 }
        END {
            if (status == 101 && upgrade && connection && accept) {
                print "HTTP 101" (timing ? "，" timing : "")
                exit 0
            }
            if (status == 101) print "HTTP 101，WebSocket 响应头校验失败"
            else if (status) print "HTTP " status
            else print (error ? error : "无 HTTP 响应")
            exit 1
        }
    '); then
        msg "$ws_probe_label：$ws_probe_summary"
    else
        warn "$ws_probe_label：$ws_probe_summary"
        return 1
    fi
}

ws_public_upgrade() {
    ws_check_endpoint="$(uri_host "$1"):$2"
    ws_check_family=''
    case "$1" in
        *:*) ws_check_family=6 ;;
        *) if valid_ipv4_address "$1"; then ws_check_family=4; fi ;;
    esac
    if [ -n "$ws_check_family" ] && [ -z "$(native_route_source "$ws_check_family")" ]; then
        msg "公网 WS 握手（$ws_check_endpoint）：VPS 无原生 IPv$ws_check_family 路由，请从客户端网络测试。"
        return 0
    fi
    ws_probe_upgrade "公网 WS 握手（从 VPS 到 $ws_check_endpoint）" "https://$3:$2$5" "$4" \
        --connect-to "$3:$2:$ws_check_endpoint" || true
}

ws_diagnose() {
    need_root
    [ -s "$STATE_FILE" ] || err '找不到 manager.json；请先完成节点安装。'
    manager_state_is_valid || err 'manager.json 无效；为保护节点凭据，停止诊断。'
    load_state
    derive_runtime_needs
    detect_service_manager || err '未检测到正在运行的 systemd 或 OpenRC。'
    SB_BIN=$(resolve_sing_box_binary 2>/dev/null || printf /usr/bin/sing-box)

    msg '========== VLESS WS TLS / Argo 只读诊断 =========='
    msg "节点模式：$(node_ip_mode_label)"
    msg "TLS 域名：${TLS_DOMAIN:-未配置}；WS Host：${WS_HOST:-未配置}"
    msg "原生 IPv4 路由源：$(native_route_source 4 2>/dev/null || printf 不可用)"
    msg "原生 IPv6 路由源：$(native_route_source 6 2>/dev/null || printf 不可用)"
    if "$SB_BIN" check -c "$CONFIG_FILE" >/dev/null 2>&1; then
        msg 'sing-box 配置校验：通过'
    else
        warn 'sing-box 配置校验失败；执行 sing-box check -c /etc/sing-box/config.json 查看详细错误。'
    fi

    if [ "$ENABLE_WS_TLS" = 1 ]; then
        msg '---------- VLESS WS TLS 直连 ----------'
        msg "端口：$WS_PORT；监听：$(jq -r '.inbounds[] | select(.tag == "vless-ws-tls-in" or (.tag | startswith("vless-ws-tls-in-"))) | [.tag,.listen,(.listen_port|tostring)] | @tsv' "$CONFIG_FILE" 2>/dev/null | tr '\n' ';' || true)"
        if check_cert_pair "$CERT_FILE" "$KEY_FILE" "$TLS_DOMAIN" >/dev/null 2>&1; then
            msg 'TLS 证书、域名和私钥匹配：通过'
        else
            warn 'TLS 证书检查失败：请检查证书 SAN、有效期、私钥匹配和 sing-box 用户读取权限。'
        fi
        if tcp_listener_present "$WS_PORT"; then msg "sing-box TCP/$WS_PORT 监听：通过"; else warn "sing-box 未监听 TCP/$WS_PORT。"; fi
        if node_mode_allows_ipv4; then
            ws_probe_upgrade '本机 IPv4 TLS + WebSocket' "https://$TLS_DOMAIN:$WS_PORT$WS_PATH" "$WS_HOST" \
                --cacert "$CERT_FILE" --connect-to "$TLS_DOMAIN:$WS_PORT:127.0.0.1:$WS_PORT" || true
        fi
        if node_mode_allows_ipv6 && ipv6_kernel_enabled; then
            ws_probe_upgrade '本机 IPv6 TLS + WebSocket' "https://$TLS_DOMAIN:$WS_PORT$WS_PATH" "$WS_HOST" \
                --cacert "$CERT_FILE" --connect-to "$TLS_DOMAIN:$WS_PORT:[::1]:$WS_PORT" || true
        fi
        ws_domain_answers=$(getent ahosts "$TLS_DOMAIN" 2>/dev/null | awk '!seen[$1]++ {printf "%s ",$1}' || true)
        msg "TLS 域名 DNS 结果：${ws_domain_answers:-无法解析}"
        ws_direct_node_addresses | while IFS= read -r ws_check_address; do
            ws_public_upgrade "$ws_check_address" "$WS_PORT" "$TLS_DOMAIN" "${WS_HOST:-$TLS_DOMAIN}" "$WS_PATH"
        done
    else
        msg 'VLESS WS TLS：未安装'
    fi

    if [ "$ENABLE_WS_ARGO" = 1 ]; then
        msg '---------- VLESS WS TLS Argo ----------'
        msg "模式：$ARGO_MODE；本机入口：127.0.0.1:$ARGO_PORT；WS Path：$ARGO_PATH"
        if tcp_listener_present "$ARGO_PORT"; then msg "sing-box 本机 TCP/$ARGO_PORT 监听：通过"; else warn "sing-box 未监听本机 TCP/$ARGO_PORT。"; fi
        cloudflared_service_active && msg 'cloudflared 服务：active' || warn 'cloudflared 服务不是 active。'
        if [ "$ARGO_MODE" = quick ]; then
            argo_diag_host=$(argo_quick_hostname 2>/dev/null || true)
            msg "Quick Tunnel 域名：${argo_diag_host:-尚未注册}"
            argo_diag_log="$CLOUDFLARED_RUNTIME/quick.log"
        else
            argo_diag_host=$ARGO_HOST
            msg "固定 Tunnel 域名：$ARGO_HOST；客户端连接地址：${ARGO_SERVER:-$ARGO_HOST}"
            argo_diag_log="$CLOUDFLARED_RUNTIME/fixed.log"
        fi
        ws_probe_upgrade 'Argo 本机 WebSocket' "http://127.0.0.1:$ARGO_PORT$ARGO_PATH" "${argo_diag_host:-127.0.0.1}" || true
        if grep -Fq 'Registered tunnel connection' "$argo_diag_log" 2>/dev/null; then
            msg 'Cloudflare Edge Connector 注册：通过'
        else
            warn "未在 cloudflared 日志中发现 Registered tunnel connection：$argo_diag_log"
        fi
        if [ -n "$argo_diag_host" ]; then
            ws_public_upgrade "$argo_diag_host" 443 "$argo_diag_host" "$argo_diag_host" "$ARGO_PATH"
            if [ "$ARGO_MODE" = fixed ] && [ -n "$ARGO_SERVER" ] && [ "$ARGO_SERVER" != "$argo_diag_host" ]; then
                ws_public_upgrade "$ARGO_SERVER" 443 "$argo_diag_host" "$argo_diag_host" "$ARGO_PATH"
            fi
        fi
        msg "固定 Tunnel 的 Public Hostname 应启用 WebSockets，Service URL 应为 http://127.0.0.1:$ARGO_PORT。"
        tail -n 12 "$argo_diag_log" 2>/dev/null || true
    else
        msg 'VLESS WS TLS Argo：未安装'
    fi

    if curl -4 --noproxy '*' -fsS --connect-timeout 3 --max-time 6 https://www.cloudflare.com/cdn-cgi/trace >/dev/null 2>&1; then
        msg 'VPS IPv4 出站：可用'
        if jq -e '.route.default_domain_resolver.strategy == "ipv6_only" or
            any(.route.rules[]?; .action == "reject" and .ip_cidr == ["0.0.0.0/0"])' "$CONFIG_FILE" >/dev/null 2>&1; then
            warn '系统 IPv4 出站可用，但当前 sing-box 配置限制了 IPv4 出站。请用新版管理器重新应用配置。'
        fi
    else
        warn 'VPS 原生 IPv4 出站：不可用'
        nat64_diag=$(detect_nat64_public_ipv4 2>/dev/null || true)
        if valid_ipv4_address "$nat64_diag"; then
            msg "NAT64 IPv4 出站：可用（$nat64_diag）；该地址不能用于公网 IPv4 入站。"
        elif [ "${NODE_IP_MODE:-dual}" = ipv6 ]; then
            warn '未检测到原生 IPv4 或 NAT64 出站；IPv4-only 目标网站需要可用的 IPv4 出站。'
        fi
    fi
    if curl -6 --noproxy '*' -fsS --connect-timeout 3 --max-time 6 https://www.cloudflare.com/cdn-cgi/trace >/dev/null 2>&1; then
        msg 'VPS IPv6 出站：可用'
    else
        warn 'VPS 原生 IPv6 出站：不可用'
    fi
    msg '诊断只读取配置、服务和网络状态；没有修改节点、证书、防火墙或默认路由。'
}

cloudflared_status() {
    msg '========== Cloudflare Tunnel 状态 =========='
    if [ "$ARGO_MODE" = quick ]; then
        quick_host=$(argo_quick_hostname) || quick_host='等待注册或服务未运行'
        printf '临时域名：%s\n日志：%s/quick.log\n' "$quick_host" "$CLOUDFLARED_RUNTIME"
    elif [ -s "$ARGO_TOKEN_FILE" ]; then
        printf '固定 Tunnel：%s\nPublic Hostname：%s\n' "${ARGO_TUNNEL_NAME:-未设置}" "$ARGO_HOST"
        token_meta=$(stat -c '%a %U:%G' "$ARGO_TOKEN_FILE" 2>/dev/null || ls -l "$ARGO_TOKEN_FILE" 2>/dev/null || true)
        printf 'Tunnel Token：已配置（内容隐藏；权限：%s）\n' "${token_meta:-未知}"
    else
        printf 'Tunnel Token：缺失\n'
    fi
    if [ -x "$CLOUDFLARED_BIN" ]; then
        "$CLOUDFLARED_BIN" --version 2>/dev/null | sed -n '1p' || true
    fi
    if [ "$SERVICE_KIND" = systemd ]; then
        systemctl --no-pager --full status "$CLOUDFLARED_SERVICE" 2>/dev/null || true
    elif [ "$SERVICE_KIND" = openrc ]; then
        rc-service "$CLOUDFLARED_SERVICE" status 2>/dev/null || true
    else
        warn '尚未识别 systemd / OpenRC。'
    fi
    [ "$ARGO_MODE" = quick ] || msg '请在 Cloudflare 控制台确认 Connector 状态为 Healthy，并从客户端测试节点。'
}

argo_connection_info() {
    if [ "$ARGO_MODE" = quick ]; then
        msg '临时隧道使用 Cloudflare 分配的域名。cloudflared 重启或 VPS 重启后，请执行
sb-manager nodes refresh
获取本次注册的节点，并刷新客户端订阅。'
    else
        msg "请在 Cloudflare Zero Trust 确认 Connector 已连接，并设置 Public Hostname：$ARGO_HOST → http://127.0.0.1:$ARGO_PORT"
    fi
}

refresh_argo_nodes() (
    set -eu
    [ "$ENABLE_WS_ARGO" = 1 ] || err '当前没有启用 VLESS + WS + Argo。'
    [ "${ARGO_MODE:-fixed}" = quick ] || err '当前使用固定 Argo Tunnel；固定域名不需要临时隧道刷新。'
    [ -x "$CLOUDFLARED_BIN" ] || err "找不到可执行的 cloudflared：$CLOUDFLARED_BIN"
    wait_for_singbox_tcp_listener "$ARGO_PORT" 'Argo 本机 WebSocket' ||
        err 'Argo 本机入口没有正常监听；请先检查 sing-box 服务和 sb-manager ws-check。'

    # Recreate the unit/wrapper idempotently so boot-start remains enabled even
    # if a previous manual repair removed the service registration.
    create_cloudflared_service

    if cloudflared_service_active && refreshed_argo_host=$(argo_quick_hostname); then
        msg "复用当前已注册的临时 Tunnel：$refreshed_argo_host"
    else
        msg '临时 Tunnel 尚未完成注册，正在启动并等待 Cloudflare 分配域名……'
        start_cloudflared_service || err '临时 Tunnel 启动或注册失败；请检查 /run/cloudflared-sb-tunnel/quick.log 和 VPS 出站网络。'
        refreshed_argo_host=$(argo_quick_hostname) || err 'Tunnel 已启动，但没有读取到有效的 trycloudflare.com 域名。'
    fi
    [ -n "$refreshed_argo_host" ] || err '没有可用的临时 Tunnel 域名。'
    msg "当前临时 Argo 域名：$refreshed_argo_host"
    msg '正在重新生成节点文件并显示现有订阅地址……'
    show_nodes with-subscriptions
)

save_state() {
    tmp=$(umask 077; mktemp "$STATE_FILE.tmp.XXXXXX") || { warn '无法创建安全的管理状态临时文件。'; return 1; }
    if ! jq -n \
      --arg enable_trojan "${ENABLE_TROJAN:-0}" --arg trojan_port "${TROJAN_PORT:-}" --arg trojan_password "${TROJAN_PASSWORD:-}" \
      --argjson saved_ports "$PORT_HISTORY" \
      --arg origin_addr "$ORIGIN_ADDR" \
      --arg origin_ipv6 "$ORIGIN_IPV6" \
      --arg preferred_ip "$PREFERRED_IP" \
      --arg preferred_ipv6 "$PREFERRED_IPV6" \
      --arg ws_server "$WS_SERVER" \
      --arg enable_ss2022 "$ENABLE_SS2022" \
      --arg ss2022_port "$SS2022_PORT" \
      --arg ss2022_password "$SS2022_PASSWORD" \
      --arg snell_v6_port "$SNELL_V6_PORT" \
      --arg snell_v6_psk "$SNELL_V6_PSK" \
      --arg snell_v6_mode "$SNELL_V6_MODE" \
      --arg enable_snell_v6 "$ENABLE_SNELL_V6" \
      --arg tuic_port "$TUIC_PORT" --arg tuic_uuid "$TUIC_UUID" --arg tuic_password "$TUIC_PASSWORD" \
      --arg tuic_congestion_control "$TUIC_CONGESTION_CONTROL" --arg enable_tuic "$ENABLE_TUIC" \
      --arg enable_ws_argo "$ENABLE_WS_ARGO" \
      --arg argo_mode "${ARGO_MODE:-fixed}" \
      --arg argo_port "$ARGO_PORT" \
      --arg argo_server "$ARGO_SERVER" \
      --arg argo_uuid "$ARGO_UUID" \
      --arg argo_path "$ARGO_PATH" \
      --arg argo_host "$ARGO_HOST" \
      --arg argo_tunnel_name "$ARGO_TUNNEL_NAME" \
      --arg tls_domain "$TLS_DOMAIN" \
      --arg ws_host "$WS_HOST" \
      --arg reality_sni "$REALITY_SNI" \
      --arg anytls_port "$ANYTLS_PORT" \
      --arg ws_port "$WS_PORT" \
      --arg reality_port "$REALITY_PORT" \
      --arg naive_port "$NAIVE_PORT" \
      --arg naive_username "$NAIVE_USERNAME" \
      --arg naive_password "$NAIVE_PASSWORD" \
      --arg anyreality_port "$ANYREALITY_PORT" \
      --arg anyreality_password "$ANYREALITY_PASSWORD" \
      --arg anyreality_private "$ANYREALITY_PRIVATE" \
      --arg anyreality_public "$ANYREALITY_PUBLIC" \
      --arg anyreality_sid "$ANYREALITY_SID" \
      --arg anytls_password "$ANYTLS_PASSWORD" \
      --arg ws_uuid "$WS_UUID" \
      --arg reality_uuid "$REALITY_UUID" \
      --arg reality_private "$REALITY_PRIVATE" \
      --arg reality_public "$REALITY_PUBLIC" \
      --arg reality_sid "$REALITY_SID" \
      --arg ws_path "$WS_PATH" \
      --arg cert_file "$CERT_FILE" \
      --arg key_file "$KEY_FILE" \
      --arg cert_mode "$CERT_MODE" \
      --arg cf_zone_name "$CF_ZONE_NAME" \
      --arg node_prefix "$NODE_PREFIX" \
      --arg node_ip_mode "$NODE_IP_MODE" \
      --arg ws_use_origins "${WS_USE_ORIGINS:-0}" \
      --arg enable_anytls "$ENABLE_ANYTLS" \
      --arg enable_ws_tls "$ENABLE_WS_TLS" \
      --arg enable_vless_reality "$ENABLE_VLESS_REALITY" \
      --arg enable_naive "$ENABLE_NAIVE" \
      --arg enable_anytls_reality "$ENABLE_ANYTLS_REALITY" \
      "$PORT_HISTORY_FILTER"'{enabled_trojan:($enable_trojan=="1"),trojan_port:(if $enable_trojan!="1" then null else ($trojan_port|tonumber) end),trojan_password:$trojan_password,origin_addr:$origin_addr,origin_ipv6:$origin_ipv6,preferred_ip:$preferred_ip,preferred_ipv6:$preferred_ipv6,ws_server:$ws_server,enabled_ws_argo:($enable_ws_argo=="1"),enabled_ss2022:($enable_ss2022=="1"),ss2022_port:(if $enable_ss2022=="1" then ($ss2022_port|tonumber) else null end),ss2022_password:$ss2022_password,enabled_snell_v6:($enable_snell_v6=="1"),snell_v6_port:(if $enable_snell_v6=="1" then ($snell_v6_port|tonumber) else null end),snell_v6_psk:$snell_v6_psk,snell_v6_mode:$snell_v6_mode,enabled_tuic:($enable_tuic=="1"),tuic_port:(if $enable_tuic=="1" then ($tuic_port|tonumber) else null end),tuic_uuid:$tuic_uuid,tuic_password:$tuic_password,tuic_congestion_control:$tuic_congestion_control,argo_port:(if $enable_ws_argo=="1" then ($argo_port|tonumber) else null end),argo_mode:$argo_mode,argo_server:$argo_server,argo_uuid:$argo_uuid,argo_path:$argo_path,argo_host:$argo_host,argo_tunnel_name:$argo_tunnel_name,tls_domain:$tls_domain,ws_host:$ws_host,reality_sni:$reality_sni,enabled_anytls:($enable_anytls=="1"),enabled_ws_tls:($enable_ws_tls=="1"),enabled_vless_reality:($enable_vless_reality=="1"),enabled_naive:($enable_naive=="1"),enabled_anytls_reality:($enable_anytls_reality=="1"),anytls_port:(if $enable_anytls=="1" then ($anytls_port|tonumber) else null end),ws_port:(if $enable_ws_tls=="1" then ($ws_port|tonumber) else null end),reality_port:(if $enable_vless_reality=="1" then ($reality_port|tonumber) else null end),naive_port:(if $enable_naive=="1" then ($naive_port|tonumber) else null end),anyreality_port:(if $enable_anytls_reality=="1" then ($anyreality_port|tonumber) else null end),naive_username:$naive_username,naive_password:$naive_password,anyreality_password:$anyreality_password,anyreality_private:$anyreality_private,anyreality_public:$anyreality_public,anyreality_sid:$anyreality_sid,anytls_password:$anytls_password,ws_uuid:$ws_uuid,reality_uuid:$reality_uuid,reality_private:$reality_private,reality_public:$reality_public,reality_sid:$reality_sid,ws_path:$ws_path,cert_file:$cert_file,key_file:$key_file,cert_mode:$cert_mode,cf_zone_name:$cf_zone_name,node_prefix:$node_prefix,node_ip_mode:$node_ip_mode,ws_use_origins:($ws_use_origins=="1")} | .port_history = ($saved_ports + active_ports)' > "$tmp"; then
        rm -f "$tmp"
        warn '无法生成 manager.json；原有管理状态未更改。'
        return 1
    fi
    if ! chmod 0600 "$tmp" || ! chown root:root "$tmp" || ! mv "$tmp" "$STATE_FILE"; then
        rm -f "$tmp"
        warn '无法安全写入 manager.json；原有管理状态未更改。'
        return 1
    fi
    return 0
}

load_state() {
    [ -s "$STATE_FILE" ] || err '没有找到配置。请先运行安装向导。'
    PORT_HISTORY=$(jq -c "$PORT_HISTORY_FILTER"'(.port_history | usable_ports) + active_ports' "$STATE_FILE")
    ENABLE_TROJAN=$(jq -r 'if .enabled_trojan == true then 1 else 0 end' "$STATE_FILE")
    TROJAN_PORT=$(jq -r '.trojan_port // empty' "$STATE_FILE")
    TROJAN_PASSWORD=$(jq -r '.trojan_password // empty' "$STATE_FILE")
    ORIGIN_ADDR=$(jq -r '.origin_addr // ""' "$STATE_FILE")
    ORIGIN_IPV6=$(jq -r '.origin_ipv6 // ""' "$STATE_FILE")
    PREFERRED_IP=$(jq -r '.preferred_ip // ""' "$STATE_FILE")
    PREFERRED_IPV6=$(jq -r '.preferred_ipv6 // ""' "$STATE_FILE")
    WS_SERVER=$(jq -r '.ws_server // ""' "$STATE_FILE")
    TLS_DOMAIN=$(jq -r '.tls_domain // ""' "$STATE_FILE")
    WS_HOST=$(jq -r '.ws_host // ""' "$STATE_FILE")
    WS_HOST=${WS_HOST:-$TLS_DOMAIN}
    REALITY_SNI=$(jq -r '.reality_sni // "www.bing.com"' "$STATE_FILE")
    ENABLE_ANYTLS=$(jq -r 'if has("enabled_anytls") then (if .enabled_anytls then "1" else "0" end) else "1" end' "$STATE_FILE")
    ENABLE_WS_TLS=$(jq -r 'if has("enabled_ws_tls") then (if .enabled_ws_tls then "1" else "0" end) else "1" end' "$STATE_FILE")
    ENABLE_VLESS_REALITY=$(jq -r 'if has("enabled_vless_reality") then (if .enabled_vless_reality then "1" else "0" end) else "1" end' "$STATE_FILE")
    ENABLE_NAIVE=$(jq -r 'if has("enabled_naive") then (if .enabled_naive then "1" else "0" end) else "1" end' "$STATE_FILE")
    ENABLE_ANYTLS_REALITY=$(jq -r 'if has("enabled_anytls_reality") then (if .enabled_anytls_reality then "1" else "0" end) else "1" end' "$STATE_FILE")
    ENABLE_SS2022=$(jq -r 'if .enabled_ss2022 == true then "1" else "0" end' "$STATE_FILE")
    SS2022_PORT=$(jq -r '.ss2022_port // ""' "$STATE_FILE")
    SS2022_PASSWORD=$(jq -r '.ss2022_password // ""' "$STATE_FILE")
    ENABLE_SNELL_V6=$(jq -r 'if .enabled_snell_v6 == true then "1" else "0" end' "$STATE_FILE")
    ENABLE_TUIC=$(jq -r 'if .enabled_tuic == true then "1" else "0" end' "$STATE_FILE")
    TUIC_PORT=$(jq -r '.tuic_port // ""' "$STATE_FILE")
    TUIC_UUID=$(jq -r '.tuic_uuid // ""' "$STATE_FILE")
    TUIC_PASSWORD=$(jq -r '.tuic_password // ""' "$STATE_FILE")
    TUIC_CONGESTION_CONTROL=$(jq -r '.tuic_congestion_control // "bbr"' "$STATE_FILE")
    SNELL_V6_PORT=$(jq -r '.snell_v6_port // ""' "$STATE_FILE")
    SNELL_V6_PSK=$(jq -r '.snell_v6_psk // ""' "$STATE_FILE")
    SNELL_V6_MODE=$(jq -r '.snell_v6_mode // "default"' "$STATE_FILE")
    ENABLE_WS_ARGO=$(jq -r 'if .enabled_ws_argo == true then "1" else "0" end' "$STATE_FILE")
    ARGO_MODE=$(jq -r '.argo_mode // "fixed"' "$STATE_FILE")
    ARGO_PORT=$(jq -r '.argo_port // ""' "$STATE_FILE")
    ARGO_SERVER=$(jq -r '.argo_server // ""' "$STATE_FILE")
    ARGO_UUID=$(jq -r '.argo_uuid // ""' "$STATE_FILE")
    ARGO_PATH=$(jq -r '.argo_path // ""' "$STATE_FILE")
    ARGO_HOST=$(jq -r '.argo_host // ""' "$STATE_FILE")
    ARGO_TUNNEL_NAME=$(jq -r '.argo_tunnel_name // ""' "$STATE_FILE")
    if [ -z "$WS_SERVER" ]; then
        if [ -n "$PREFERRED_IP" ]; then WS_SERVER=$PREFERRED_IP
        elif [ -n "$PREFERRED_IPV6" ]; then WS_SERVER=$PREFERRED_IPV6
        else WS_SERVER=$TLS_DOMAIN; fi
    fi
    ANYTLS_PORT=$(jq -r '.anytls_port // ""' "$STATE_FILE")
    WS_PORT=$(jq -r '.ws_port // ""' "$STATE_FILE")
    REALITY_PORT=$(jq -r '.reality_port // ""' "$STATE_FILE")
    NAIVE_PORT=$(jq -r '.naive_port // ""' "$STATE_FILE")
    NAIVE_USERNAME=$(jq -r '.naive_username // ""' "$STATE_FILE")
    NAIVE_PASSWORD=$(jq -r '.naive_password // ""' "$STATE_FILE")
    ANYREALITY_PORT=$(jq -r '.anyreality_port // ""' "$STATE_FILE")
    ANYREALITY_PASSWORD=$(jq -r '.anyreality_password // ""' "$STATE_FILE")
    ANYREALITY_PRIVATE=$(jq -r '.anyreality_private // ""' "$STATE_FILE")
    ANYREALITY_PUBLIC=$(jq -r '.anyreality_public // ""' "$STATE_FILE")
    ANYREALITY_SID=$(jq -r '.anyreality_sid // ""' "$STATE_FILE")
    ANYTLS_PASSWORD=$(jq -r '.anytls_password // ""' "$STATE_FILE")
    WS_UUID=$(jq -r '.ws_uuid // ""' "$STATE_FILE")
    REALITY_UUID=$(jq -r '.reality_uuid // ""' "$STATE_FILE")
    REALITY_PRIVATE=$(jq -r '.reality_private // ""' "$STATE_FILE")
    REALITY_PUBLIC=$(jq -r '.reality_public // ""' "$STATE_FILE")
    REALITY_SID=$(jq -r '.reality_sid // ""' "$STATE_FILE")
    WS_PATH=$(jq -r '.ws_path // ""' "$STATE_FILE")
    CERT_FILE=$(jq -r '.cert_file // ""' "$STATE_FILE")
    KEY_FILE=$(jq -r '.key_file // ""' "$STATE_FILE")
    CERT_MODE=$(jq -r '.cert_mode // "none"' "$STATE_FILE")
    CF_ZONE_NAME=$(jq -r '.cf_zone_name // ""' "$STATE_FILE")
    NODE_PREFIX=$(jq -r '.node_prefix // .node_label // ""' "$STATE_FILE")
    NODE_IP_MODE=$(jq -r '.node_ip_mode // "dual"' "$STATE_FILE")
    WS_USE_ORIGINS=$(jq -r 'if .ws_use_origins == true then 1 else 0 end' "$STATE_FILE")
    case "$NODE_IP_MODE" in dual|ipv4|ipv6) ;; *) NODE_IP_MODE=dual ;; esac
    if [ "$ENABLE_WS_TLS" = 1 ] && jq -e 'has("enabled_ws_argo") | not' "$STATE_FILE" >/dev/null &&
        [ "$(jq -r '.ws_mode // "direct"' "$STATE_FILE")" = argo ]; then
        legacy_ws_server=$(jq -r '.ws_server // ""' "$STATE_FILE")
        migrate_legacy_argo
    fi
    [ "$ENABLE_WS_TLS" = 1 ] || { WS_SERVER=""; WS_HOST=""; }
    [ "$ENABLE_WS_ARGO" = 0 ] || ARGO_SERVER=${ARGO_SERVER:-$ARGO_HOST}
    [ -s "$ARGO_TOKEN_FILE" ] && ARGO_TOKEN=$(cat "$ARGO_TOKEN_FILE") || ARGO_TOKEN=""
}

migrate_legacy_argo() {
    ENABLE_WS_TLS=0
    ENABLE_WS_ARGO=1
    ARGO_MODE=fixed
    ARGO_SERVER=${legacy_ws_server:-${PREFERRED_IP:-${PREFERRED_IPV6:-$ARGO_HOST}}}
    ARGO_PORT=$WS_PORT
    ARGO_UUID=${WS_UUID:-}
    ARGO_PATH=${WS_PATH:-}
    WS_SERVER=""; WS_HOST=""; WS_PORT=""; WS_UUID=""; WS_PATH=""
    PREFERRED_IP=""; PREFERRED_IPV6=""
}

derive_runtime_needs() {
    NEED_CERT=0
    NEED_ORIGIN=0
    [ "$ENABLE_ANYTLS" = 1 ] && NEED_CERT=1 && NEED_ORIGIN=1
    [ "${ENABLE_TROJAN:-0}" = 1 ] && NEED_CERT=1 && NEED_ORIGIN=1
    [ "$ENABLE_NAIVE" = 1 ] && NEED_CERT=1 && NEED_ORIGIN=1
    [ "$ENABLE_TUIC" = 1 ] && NEED_CERT=1 && NEED_ORIGIN=1
    [ "$ENABLE_VLESS_REALITY" = 1 ] && NEED_ORIGIN=1
    [ "$ENABLE_ANYTLS_REALITY" = 1 ] && NEED_ORIGIN=1
    [ "$ENABLE_SS2022" = 1 ] && NEED_ORIGIN=1
    [ "$ENABLE_SNELL_V6" = 1 ] && NEED_ORIGIN=1
    [ "$ENABLE_TUIC" = 1 ] && NEED_ORIGIN=1
    if [ "$ENABLE_WS_TLS" = 1 ]; then NEED_CERT=1; fi
}

build_config() {
    # Older domain commands set this directory to 0700, blocking the sing-box service user.
    if [ "$(stat -c '%a' "$APP_DIR" 2>/dev/null || true)" = 700 ]; then
        install -d -o root -g sing-box -m 0750 "$APP_DIR" || {
            warn '无法恢复 sing-box 配置目录的访问权限。'
            return 1
        }
    fi
    tmp=$(umask 077; mktemp "$CONFIG_FILE.tmp.XXXXXX") || { warn '无法创建安全的配置临时文件。'; return 1; }
    case "$NODE_IP_MODE" in
        ipv4) listen_addr="0.0.0.0"; direct_strategy=ipv4_only; rejected_cidr="::/0" ;;
        ipv6)
            # Bind the IPv6 wildcard, not one selected source address. This
            # survives address changes and listens on every assigned global v6.
            listen_addr="::"
            # IPv6 ingress can coexist with IPv4 egress via a NAT gateway.
            if [ -n "$(native_route_source 4)" ]; then
                direct_strategy=prefer_ipv6; rejected_cidr=""
            else
                direct_strategy=ipv6_only; rejected_cidr="0.0.0.0/0"
            fi
            ;;
        *)
            if ipv6_kernel_enabled; then
                # sing-box enables IPv4-mapped addresses on the wildcard TCP
                # socket even when Linux bindv6only defaults to 1.
                listen_addr="::"
            else
                listen_addr="0.0.0.0"
            fi
            direct_strategy=""; rejected_cidr=""
            ;;
    esac

    jq -n \
      --arg enable_trojan "${ENABLE_TROJAN:-0}" --arg trojan_port "${TROJAN_PORT:-}" --arg trojan_password "${TROJAN_PASSWORD:-}" \
      --arg listen_addr "$listen_addr" \
      --arg direct_strategy "$direct_strategy" \
      --arg rejected_cidr "$rejected_cidr" \
      --arg ss2022_port "$SS2022_PORT" \
      --arg ss2022_method "$SS2022_METHOD" \
      --arg ss2022_password "$SS2022_PASSWORD" \
      --arg snell_v6_port "$SNELL_V6_PORT" \
      --arg snell_v6_psk "$SNELL_V6_PSK" \
      --arg snell_v6_mode "$SNELL_V6_MODE" \
      --arg tuic_port "$TUIC_PORT" --arg tuic_uuid "$TUIC_UUID" --arg tuic_password "$TUIC_PASSWORD" --arg tuic_congestion_control "$TUIC_CONGESTION_CONTROL" \
      --argjson enable_tuic "$( [ "$ENABLE_TUIC" = 1 ] && printf true || printf false )" \
      --argjson enable_ss2022 "$([ "$ENABLE_SS2022" = 1 ] && printf true || printf false)" \
      --argjson enable_snell_v6 "$([ "$ENABLE_SNELL_V6" = 1 ] && printf true || printf false)" \
      --arg argo_port "$ARGO_PORT" \
      --arg argo_uuid "$ARGO_UUID" \
      --arg argo_path "$ARGO_PATH" \
      --argjson enable_ws_argo "$([ "$ENABLE_WS_ARGO" = 1 ] && printf true || printf false)" \
      --arg tls_domain "$TLS_DOMAIN" \
      --arg reality_sni "$REALITY_SNI" \
      --arg cert_file "$CERT_FILE" \
      --arg key_file "$KEY_FILE" \
      --arg anytls_password "$ANYTLS_PASSWORD" \
      --arg ws_uuid "$WS_UUID" \
      --arg reality_uuid "$REALITY_UUID" \
      --arg reality_private "$REALITY_PRIVATE" \
      --arg reality_sid "$REALITY_SID" \
      --arg ws_path "$WS_PATH" \
      --arg anytls_port "$ANYTLS_PORT" \
      --arg ws_port "$WS_PORT" \
      --arg reality_port "$REALITY_PORT" \
      --arg naive_port "$NAIVE_PORT" \
      --arg naive_username "$NAIVE_USERNAME" \
      --arg naive_password "$NAIVE_PASSWORD" \
      --arg anyreality_port "$ANYREALITY_PORT" \
      --arg anyreality_password "$ANYREALITY_PASSWORD" \
      --arg anyreality_private "$ANYREALITY_PRIVATE" \
      --arg anyreality_sid "$ANYREALITY_SID" \
      --argjson enable_anytls "$([ "$ENABLE_ANYTLS" = 1 ] && printf true || printf false)" \
      --argjson enable_ws_tls "$([ "$ENABLE_WS_TLS" = 1 ] && printf true || printf false)" \
      --argjson enable_vless_reality "$([ "$ENABLE_VLESS_REALITY" = 1 ] && printf true || printf false)" \
      --argjson enable_naive "$([ "$ENABLE_NAIVE" = 1 ] && printf true || printf false)" \
      --argjson enable_anytls_reality "$([ "$ENABLE_ANYTLS_REALITY" = 1 ] && printf true || printf false)" \
      '{log:{level:"info",timestamp:true},dns:{servers:[{type:"local",tag:"system-dns"}],final:"system-dns"},inbounds:[
        (if $enable_anytls then {type:"anytls",tag:"anytls-in",listen:$listen_addr,listen_port:($anytls_port|tonumber),users:[{name:"primary",password:$anytls_password}],tls:{enabled:true,server_name:$tls_domain,certificate_path:$cert_file,key_path:$key_file}} else empty end),
        (if $enable_trojan == "1" then {type:"trojan",tag:"trojan-in",listen:$listen_addr,listen_port:($trojan_port|tonumber),users:[{name:"primary",password:$trojan_password}],tls:{enabled:true,server_name:$tls_domain,certificate_path:$cert_file,key_path:$key_file}} else empty end),
        (if $enable_ws_tls then {type:"vless",tag:"vless-ws-tls-in",listen:$listen_addr,listen_port:($ws_port|tonumber),users:[{uuid:$ws_uuid}],tls:{enabled:true,server_name:$tls_domain,alpn:["http/1.1"],certificate_path:$cert_file,key_path:$key_file},transport:{type:"ws",path:$ws_path}} else empty end),
        (if $enable_ss2022 then {type:"shadowsocks",tag:"ss2022-in",listen:$listen_addr,listen_port:($ss2022_port|tonumber),method:$ss2022_method,password:$ss2022_password} else empty end),
        (if $enable_snell_v6 then {type:"snell",tag:"snell-v6-in",listen:$listen_addr,listen_port:($snell_v6_port|tonumber),version:6,psk:$snell_v6_psk,mode:$snell_v6_mode} else empty end),
        (if $enable_tuic then {type:"tuic",tag:"tuic-in",listen:$listen_addr,listen_port:($tuic_port|tonumber),users:[{uuid:$tuic_uuid,password:$tuic_password}],congestion_control:$tuic_congestion_control,zero_rtt_handshake:false,heartbeat:"10s",tls:{enabled:true,alpn:["h3"],certificate_path:$cert_file,key_path:$key_file}} else empty end),
        (if $enable_ws_argo then {type:"vless",tag:"vless-ws-argo-in",listen:"127.0.0.1",listen_port:($argo_port|tonumber),users:[{name:"primary",uuid:$argo_uuid}],transport:{type:"ws",path:$argo_path}} else empty end),
        (if $enable_vless_reality then {type:"vless",tag:"vless-reality-in",listen:$listen_addr,listen_port:($reality_port|tonumber),users:[{uuid:$reality_uuid,flow:"xtls-rprx-vision"}],tls:{enabled:true,server_name:$reality_sni,reality:{enabled:true,handshake:{server:$reality_sni,server_port:443},private_key:$reality_private,short_id:[$reality_sid]}}} else empty end),
        (if $enable_naive then {type:"naive",tag:"naive-in",network:"tcp",listen:$listen_addr,listen_port:($naive_port|tonumber),users:[{username:$naive_username,password:$naive_password}],tls:{enabled:true,server_name:$tls_domain,alpn:["h2"],certificate_path:$cert_file,key_path:$key_file}} else empty end),
        (if $enable_anytls_reality then {type:"anytls",tag:"anytls-reality-in",listen:$listen_addr,listen_port:($anyreality_port|tonumber),users:[{name:"primary",password:$anyreality_password}],tls:{enabled:true,server_name:$reality_sni,reality:{enabled:true,handshake:{server:$reality_sni,server_port:443},private_key:$anyreality_private,short_id:[$anyreality_sid]}}} else empty end)
      ],outbounds:[{type:"direct",tag:"direct"}],route:{
          default_domain_resolver:({server:"system-dns"} + (if $direct_strategy != "" then {strategy:$direct_strategy} else {} end)),
          final:"direct"
      }} | if $rejected_cidr != "" then .route.rules = [{ip_cidr:[$rejected_cidr],action:"reject"}] else . end' > "$tmp" || {
        rm -f "$tmp"
        warn '无法生成 sing-box 配置；原配置未更改。'
        return 1
    }
    # Optional Cloudflare WARP local-proxy routing.
    # Keep the VPS default route untouched: only TCP connections matching
    # explicitly configured domains may use the local SOCKS5 proxy.
    warp_routing_applied=0
    if [ -n "${WARP_STATE_FILE:-}" ] && [ -s "$WARP_STATE_FILE" ] && command -v jq >/dev/null 2>&1; then
        warp_enabled=$(jq -r '.enabled // false' "$WARP_STATE_FILE" 2>/dev/null || printf false)
        warp_suffix_count=$(jq -r '(.domain_suffixes // []) | if type == "array" then length else 0 end' "$WARP_STATE_FILE" 2>/dev/null || printf 0)
        if [ "$warp_enabled" = true ] && [ "$warp_suffix_count" -gt 0 ]; then
            if ! command -v warp_proxy_healthcheck >/dev/null 2>&1 || ! warp_proxy_healthcheck; then
                if [ "${1:-}" = require-warp ]; then
                    rm -f "$tmp"
                    warn 'WARP SOCKS5 健康检查失败；原 sing-box 配置未更改。'
                    return 1
                fi
                warn 'WARP SOCKS5 健康检查失败；本次配置将对所有域名使用原有 direct 出站，避免把流量送入失效代理。'
            else
                if ! jq --argjson port "$WARP_PROXY_PORT" --slurpfile warp_state "$WARP_STATE_FILE" '
                    ($warp_state[0].domain_suffixes // []) as $suffixes
                    | .outbounds = ((.outbounds // []) | map(select(.tag != "warp-proxy")) + [
                        {type:"socks",tag:"warp-proxy",server:"127.0.0.1",server_port:$port}
                      ])
                    | .route = (.route // {})
                    | .route.final = (if ((.route.final // "") == "") then "direct" else .route.final end)
                    | .route.rules = ([
                        # Domain metadata must be populated before suffix routing.
                        # Without sniff, clients that connect to a resolved IP can
                        # bypass the configured domain rules.
                        {network:["tcp"],action:"sniff"},
                        {
                          network:["tcp"],
                          domain:$suffixes,
                          domain_suffix:([$suffixes[] | "." + .]),
                          action:"route",
                          outbound:"warp-proxy"
                        }
                      ] + ((.route.rules // []) | map(select(.outbound != "warp-proxy" and .action != "sniff"))))
                ' "$tmp" > "$tmp.warp"; then
                    rm -f "$tmp" "$tmp.warp"
                    warn '无法生成安全的 WARP 分流配置；原配置未更改。'
                    return 1
                fi
                mv -f "$tmp.warp" "$tmp" || { rm -f "$tmp" "$tmp.warp"; return 1; }
                warp_routing_applied=1
            fi
        fi
    fi
    warp_outbound_applied=0
    if [ -s "$WARP_OUTBOUND_STATE_FILE" ] && [ "$(jq -r '.enabled // false' "$WARP_OUTBOUND_STATE_FILE" 2>/dev/null)" = true ]; then
        if [ "$warp_routing_applied" = 1 ] || { [ -s "$WARP_STATE_FILE" ] && [ "$(jq -r '.enabled // false' "$WARP_STATE_FILE" 2>/dev/null)" = true ]; }; then
            rm -f "$tmp"
            warn 'WARP 全局出站与 WARP 域名分流目前互斥。请先关闭其中一种模式，再重新生成配置。'
            return 1
        fi
        if ! jq -e '.endpoint.type == "wireguard" and .endpoint.tag == "warp-out" and (.endpoint.private_key | type == "string" and length > 20) and (.endpoint.peers | type == "array" and length > 0)' "$WARP_OUTBOUND_STATE_FILE" >/dev/null 2>&1; then
            rm -f "$tmp"
            warn 'WARP 全局出站状态文件无效；原 sing-box 配置未更改。请执行 sb-manager warp outbound status 检查。'
            return 1
        fi
        if ! jq --slurpfile warp "$WARP_OUTBOUND_STATE_FILE" '
            .endpoints = ((.endpoints // []) | map(select(.tag != "warp-out")) + [$warp[0].endpoint])
            | .route = (.route // {})
            | .route.final = "warp-out"
            | .route.default_domain_resolver = {server:"warp-dns"}
            | .route.auto_detect_interface = true
            | .dns = {
                servers: [{type:"tls",tag:"warp-dns",server:"1.1.1.1",server_port:853,
                           tls:{enabled:true,server_name:"cloudflare-dns.com"},detour:"warp-out"}],
                final: "warp-dns"
              }
        ' "$tmp" > "$tmp.warp-outbound"; then
            rm -f "$tmp" "$tmp.warp-outbound"
            warn '无法生成 WARP WireGuard Endpoint 出站配置；原 sing-box 配置未更改。'
            return 1
        fi
        mv -f "$tmp.warp-outbound" "$tmp" || { rm -f "$tmp" "$tmp.warp-outbound"; return 1; }
        warp_outbound_applied=1
    fi
    if [ "${1:-}" = require-warp-outbound ] && [ "$warp_outbound_applied" = 0 ]; then
        rm -f "$tmp"
        warn 'WARP 全局出站没有启用；原 sing-box 配置未更改。'
        return 1
    fi
    if [ "${1:-}" = require-warp ] && [ "$warp_routing_applied" = 0 ]; then
        rm -f "$tmp"
        warn '未生成 WARP 域名分流规则；原 sing-box 配置未更改。'
        return 1
    fi

    if ! "$SB_BIN" check -c "$tmp"; then
        rm -f "$tmp"
        warn 'sing-box 配置检查失败，原配置未更改。'
        return 1
    fi

    config_backup="$CONFIG_FILE.rollback.$$"
    state_backup="$STATE_FILE.rollback.$$"
    had_config=0
    had_state=0
    if [ -f "$CONFIG_FILE" ]; then
        cp -p "$CONFIG_FILE" "$config_backup" || { rm -f "$tmp" "$config_backup"; warn '无法备份现有 config.json；原配置未更改。'; return 1; }
        had_config=1
    fi
    if [ -f "$STATE_FILE" ]; then
        cp -p "$STATE_FILE" "$state_backup" || { rm -f "$tmp" "$config_backup" "$state_backup"; warn '无法备份现有 manager.json；原配置未更改。'; return 1; }
        had_state=1
    fi
    if ! chown root:sing-box "$tmp" || ! chmod 0640 "$tmp" || ! mv "$tmp" "$CONFIG_FILE"; then
        rm -f "$tmp"
        [ "$had_config" -eq 0 ] || cp -p "$config_backup" "$CONFIG_FILE"
        rm -f "$config_backup" "$state_backup"
        warn '无法安全写入 config.json；原配置已保留。'
        return 1
    fi
    if ! service_restart; then
        warn '新配置启动失败，正在恢复旧配置和管理状态。'
        if [ "$had_config" -eq 1 ]; then cp -p "$config_backup" "$CONFIG_FILE"; else rm -f "$CONFIG_FILE"; fi
        if [ "$had_state" -eq 1 ]; then cp -p "$state_backup" "$STATE_FILE"; else rm -f "$STATE_FILE"; fi
        if [ "$had_config" -eq 1 ] && [ "${web_protocol_sync:-0}" = 0 ]; then
            ( [ "$had_state" -eq 0 ] || load_state; service_restart ) || true
        elif [ "$had_config" -eq 0 ]; then
            if [ "$SERVICE_KIND" = systemd ]; then systemctl stop sing-box || true
            else rc-service sing-box stop || true; fi
        fi
        rm -f "$config_backup" "$state_backup"
        return 1
    fi
    if ! save_state; then
        warn '管理状态写入失败，正在恢复旧配置和管理状态。'
        if [ "$had_config" -eq 1 ]; then cp -p "$config_backup" "$CONFIG_FILE"; else rm -f "$CONFIG_FILE"; fi
        if [ "$had_state" -eq 1 ]; then cp -p "$state_backup" "$STATE_FILE"; else rm -f "$STATE_FILE"; fi
        if [ "$had_config" -eq 1 ] && [ "${web_protocol_sync:-0}" = 0 ]; then
            ( [ "$had_state" -eq 0 ] || load_state; service_restart ) || true
        elif [ "$had_config" -eq 0 ]; then
            if [ "$SERVICE_KIND" = systemd ]; then systemctl stop sing-box || true
            else rc-service sing-box stop || true; fi
        fi
        rm -f "$config_backup" "$state_backup"
        return 1
    fi
    rm -f "$config_backup" "$state_backup"
    msg '配置已检查并应用，sing-box 已重启。'
}

node_tag() {
    family=$1
    address=$2
    protocol=$3
    family_lc=$(printf '%s' "$family" | tr '[:upper:]' '[:lower:]')
    if [ "$family_lc" = ipv4 ]; then
        case "$address" in *[!0-9.]*) family_lc=domain ;; esac
    fi
    if [ -n "$NODE_PREFIX" ]; then
        tag="${NODE_PREFIX}-${family_lc}-${address}"
    else
        tag="${family_lc}-${address}"
    fi
    printf '%s-%s' "$tag" "$protocol"
}

node_tag_single() {
    case "$2" in
        *:*) family_lc=ipv6 ;;
        *[!0-9.]*) family_lc=domain ;;
        *) family_lc=ipv4 ;;
    esac
    node_tag "$family_lc" "$2" "$1"
}

change_node_prefix() {
    printf '\n当前节点前缀：%s\n' "${NODE_PREFIX:-（未设置）}"
    msg '节点前缀会放在地址族和连接地址之前；每条启用的协议线路都会使用相同前缀。'
    msg '示例：填写 KC 后，节点名称变为 KC-ipv4-23.147.232.192-anytls、KC-ipv6-2602:...-anytls。'
    msg '支持中文、英文字母和数字，可使用点、下划线、短横线；最多 20 个 Unicode 字符。'
    msg '示例：香港、东京、日本01、KC、LAX-01。留空可清除辨识符。'
    ask_value '新的节点前缀（留空清除）' ''
    new_label=$REPLY
    if [ -n "$new_label" ]; then
        label_length=$(jq -nr --arg node_prefix "$new_label" '$node_prefix | length')
        [ "$label_length" -le 20 ] || { warn '节点前缀最多 20 个字符（中文按一个字符计算）。'; return 0; }
        jq -ne --arg node_prefix "$new_label" '$node_prefix | test("^[\\p{L}\\p{N}._-]+$")' >/dev/null 2>&1 ||
            { warn '节点前缀格式无效。支持中文、英文字母、数字、点、下划线和短横线；不支持空格及特殊符号。'; return 0; }
    fi
    NODE_PREFIX=$new_label
    save_state
    msg "节点前缀已保存：${NODE_PREFIX:-（未设置）}"
    show_nodes
}

write_anyreality_client_profile() {
    profile_path=$1
    client_server=$2
    [ -n "$client_server" ] || return 1
    client_json_tmp=$(umask 077; mktemp "${profile_path}.tmp.XXXXXX") || return 1
    jq -n \
      --arg server "$client_server" \
      --arg server_port "$ANYREALITY_PORT" \
      --arg password "$ANYREALITY_PASSWORD" \
      --arg server_name "$REALITY_SNI" \
      --arg public_key "$ANYREALITY_PUBLIC" \
      --arg short_id "$ANYREALITY_SID" \
      '{type:"anytls",tag:"anytls-reality",server:$server,server_port:($server_port|tonumber),password:$password,tls:{enabled:true,server_name:$server_name,utls:{enabled:true,fingerprint:"chrome"},reality:{enabled:true,public_key:$public_key,short_id:$short_id}}}' > "$client_json_tmp" || { rm -f "$client_json_tmp"; return 1; }
    chmod 0600 "$client_json_tmp" || { rm -f "$client_json_tmp"; return 1; }
    chown root:root "$client_json_tmp" || { rm -f "$client_json_tmp"; return 1; }
    mv -f "$client_json_tmp" "$profile_path" || { rm -f "$client_json_tmp"; return 1; }
}

write_anyreality_client_json() {
    if [ "$ENABLE_ANYTLS_REALITY" != 1 ]; then
        rm -f "$APP_DIR/anytls-reality-client.json" "$APP_DIR/anytls-reality-client-ipv6.json"
        return 0
    fi
    case "${NODE_IP_MODE:-dual}" in
        ipv4)
            client_primary=$ORIGIN_ADDR
            client_secondary=""
            ;;
        ipv6)
            client_primary=$ORIGIN_IPV6
            client_secondary=""
            ;;
        *)
            client_primary=${ORIGIN_ADDR:-$ORIGIN_IPV6}
            client_secondary=$ORIGIN_IPV6
            [ "$client_secondary" = "$client_primary" ] && client_secondary=""
            ;;
    esac
    [ -n "$client_primary" ] || return 0
    write_anyreality_client_profile "$APP_DIR/anytls-reality-client.json" "$client_primary" || return 1
    if [ -n "$client_secondary" ]; then
        write_anyreality_client_profile "$APP_DIR/anytls-reality-client-ipv6.json" "$client_secondary" || return 1
    else
        rm -f "$APP_DIR/anytls-reality-client-ipv6.json"
    fi
}

# Build a standalone sing-box client configuration for NaiveProxy.
# The connection target must be an explicitly configured numeric VPS origin IP.
# Never resolve TLS_DOMAIN here: when Cloudflare proxying is enabled, that DNS
# answer is a Cloudflare edge address, not the VPS origin. Keep TLS_DOMAIN only
# as the certificate identity / TLS SNI in the client profile.
naive_client_server_address() {
    case "${NODE_IP_MODE:-dual}" in
        ipv4)
            valid_ipv4_address "${ORIGIN_ADDR:-}" || return 1
            printf '%s\n' "$ORIGIN_ADDR"
            ;;
        ipv6)
            valid_ipv6_address "${ORIGIN_IPV6:-}" || return 1
            printf '%s\n' "$ORIGIN_IPV6"
            ;;
        dual|"")
            if valid_ipv4_address "${ORIGIN_ADDR:-}"; then
                printf '%s\n' "$ORIGIN_ADDR"
                return 0
            fi
            if valid_ipv6_address "${ORIGIN_IPV6:-}"; then
                printf '%s\n' "$ORIGIN_IPV6"
                return 0
            fi
            return 1
            ;;
        *) return 1 ;;
    esac
}

write_naive_client_profile() {
    profile_path=$1
    enable_uot=$2
    profile_server=$3
    [ -n "$TLS_DOMAIN" ] && [ -n "$profile_server" ] || return 1
    if ! valid_ipv4_address "$profile_server" && ! valid_ipv6_address "$profile_server"; then
        warn 'NaiveProxy 客户端连接地址不是有效 IP；拒绝生成空地址或域名地址配置。'
        return 1
    fi
    client_json_tmp=$(umask 077; mktemp "${profile_path}.tmp.XXXXXX") || return 1
    if ! jq -n \
      --arg server "$profile_server" \
      --arg server_port "$NAIVE_PORT" \
      --arg username "$NAIVE_USERNAME" \
      --arg password "$NAIVE_PASSWORD" \
      --arg server_name "$TLS_DOMAIN" \
      --argjson enable_uot "$enable_uot" \
      '{log:{level:"info",timestamp:true},inbounds:[{type:"mixed",tag:"mixed-in",listen:"127.0.0.1",listen_port:2080}],outbounds:[({type:"naive",tag:"naive-proxy",server:$server,server_port:($server_port|tonumber),username:$username,password:$password,quic:false,tls:{enabled:true,server_name:$server_name}} + (if $enable_uot then {udp_over_tcp:{enabled:true,version:2}} else {} end)),{type:"direct",tag:"direct"}],route:{final:"naive-proxy"}}' > "$client_json_tmp"; then
        rm -f "$client_json_tmp"
        return 1
    fi
    chmod 0600 "$client_json_tmp" || { rm -f "$client_json_tmp"; return 1; }
    chown root:root "$client_json_tmp" || { rm -f "$client_json_tmp"; return 1; }
    mv -f "$client_json_tmp" "$profile_path"
}

write_naive_client_json() {
    # Re-create the additional profiles only when a second origin family is usable.
    rm -f "$APP_DIR/naive-client-ipv6.json" "$APP_DIR/naive-client-ipv6-uot.json"
    if [ "$ENABLE_NAIVE" != 1 ]; then
        rm -f "$APP_DIR/naive-client.json" "$APP_DIR/naive-client-uot.json"
        return 0
    fi
    [ -n "$TLS_DOMAIN" ] || return 1
    NAIVE_CLIENT_SERVER=$(naive_client_server_address) || {
        rm -f "$APP_DIR/naive-client.json" "$APP_DIR/naive-client-uot.json"
        warn '无法确定 NaiveProxy 源站连接 IP。请填写 VPS 实际公网 IPv4 / IPv6；NAT VPS 请填写服务商提供的公网映射 IP。不会解析 TLS 域名，以免把 Cloudflare 边缘 IP 当作源站。'
        return 1
    }
    msg "NaiveProxy 客户端 server 使用源站 IP：$NAIVE_CLIENT_SERVER；TLS SNI / 证书域名保留：$TLS_DOMAIN"
    if ! write_naive_client_profile "$APP_DIR/naive-client.json" false "$NAIVE_CLIENT_SERVER" ||
       ! write_naive_client_profile "$APP_DIR/naive-client-uot.json" true "$NAIVE_CLIENT_SERVER"; then
        rm -f "$APP_DIR/naive-client.json" "$APP_DIR/naive-client-uot.json"
        return 1
    fi
    if [ "$NODE_IP_MODE" = dual ] && [ "$ORIGIN_IPV6" != "$NAIVE_CLIENT_SERVER" ] && valid_ipv6_address "$ORIGIN_IPV6"; then
        if ! write_naive_client_profile "$APP_DIR/naive-client-ipv6.json" false "$ORIGIN_IPV6" ||
           ! write_naive_client_profile "$APP_DIR/naive-client-ipv6-uot.json" true "$ORIGIN_IPV6"; then
            rm -f "$APP_DIR/naive-client-ipv6.json" "$APP_DIR/naive-client-ipv6-uot.json"
            warn '无法生成 NaiveProxy IPv6 客户端配置。'
        fi
    fi
}

# Generate sing-box Snell v6 client profiles. These files contain the PSK and
# are intentionally owner-readable only; there is no universal Snell share URI.
write_snell_v6_client_profile() {
    profile_path=$1
    profile_server=$2
    [ -n "$profile_server" ] || return 1
    client_json_tmp=$(umask 077; mktemp "${profile_path}.tmp.XXXXXX") || return 1
    if ! jq -n \
      --arg server "$profile_server" \
      --arg server_port "$SNELL_V6_PORT" \
      --arg psk "$SNELL_V6_PSK" \
      --arg mode "$SNELL_V6_MODE" \
      '{log:{level:"warn",timestamp:true},
        dns:{servers:[{type:"local",tag:"local"}],final:"local"},
        inbounds:[{type:"mixed",tag:"mixed-in",listen:"127.0.0.1",listen_port:2080}],
        outbounds:[{type:"snell",tag:"snell-v6",server:$server,server_port:($server_port|tonumber),version:6,psk:$psk,mode:$mode}],
        route:{default_domain_resolver:"local",final:"snell-v6"}}' > "$client_json_tmp"; then
        rm -f "$client_json_tmp"
        return 1
    fi
    chmod 0600 "$client_json_tmp" || { rm -f "$client_json_tmp"; return 1; }
    chown root:root "$client_json_tmp" || { rm -f "$client_json_tmp"; return 1; }
    mv -f "$client_json_tmp" "$profile_path" || { rm -f "$client_json_tmp"; return 1; }
}

write_snell_v6_mihomo_profile() {
    mihomo_path="$APP_DIR/snell-v6-mihomo.yaml"
    mihomo_tmp=$(umask 077; mktemp "${mihomo_path}.tmp.XXXXXX") || return 1
    # JSON flow mappings are valid YAML and keep the PSK a string.
    if ! jq -s '
        [.[] | .outbounds[] | select(.type == "snell") |
            {name:("snell-v6-" + .server), type, server, port:.server_port, version, psk, mode, udp:true}] as $proxies |
        {"mixed-port":7890,"allow-lan":false,mode:"rule",proxies:$proxies,
         "proxy-groups":[{name:"PROXY",type:"select",proxies:[$proxies[].name]}],rules:["MATCH,PROXY"]}
    ' "$@" > "$mihomo_tmp" || ! chmod 0600 "$mihomo_tmp" ||
        ! chown root:root "$mihomo_tmp" || ! mv -f "$mihomo_tmp" "$mihomo_path"; then
        rm -f "$mihomo_tmp"
        return 1
    fi
}

write_snell_v6_client_json() {
    set -- "$APP_DIR/snell-v6-client-primary.json" "$APP_DIR/snell-v6-client-ipv6.json"
    if [ "$ENABLE_SNELL_V6" != 1 ]; then
        rm -f "$@" "$APP_DIR/snell-v6-mihomo.yaml"
        return $?
    fi
    case "${NODE_IP_MODE:-dual}" in
        ipv4)
            client_primary=$ORIGIN_ADDR
            client_secondary=""
            ;;
        ipv6)
            client_primary=$ORIGIN_IPV6
            client_secondary=""
            ;;
        *)
            client_primary=${ORIGIN_ADDR:-$ORIGIN_IPV6}
            client_secondary=$ORIGIN_IPV6
            [ "$client_secondary" = "$client_primary" ] && client_secondary=""
            ;;
    esac
    if [ -z "$client_primary" ] || ! write_snell_v6_client_profile "$1" "$client_primary" ||
        { [ -n "$client_secondary" ] && ! write_snell_v6_client_profile "$2" "$client_secondary"; }; then
        rm -f "$@" "$APP_DIR/snell-v6-mihomo.yaml"
        return 1
    fi
    if [ -n "$client_secondary" ]; then
        write_snell_v6_mihomo_profile "$@"
    else
        rm -f "$2" && write_snell_v6_mihomo_profile "$1"
    fi || {
        rm -f "$APP_DIR/snell-v6-mihomo.yaml"
        return 1
    }
}

show_ss2022_node() {
    ss_tag=$(node_tag "$1" "$2" ss2022)
    ss_tag_uri=$(jq -nr --arg value "$ss_tag" '$value | @uri')
    ss_auth=$(jq -nr --arg method "$SS2022_METHOD" --arg password "$SS2022_PASSWORD" \
        '[$method, $password] | map(@uri) | join(":")') || { warn 'Shadowsocks 2022 URI 用户信息编码失败。'; return 1; }
    printf '[%s] Shadowsocks 2022 | TCP/UDP：%s\nss://%s@%s:%s#%s\n\n' \
        "$ss_tag" "$SS2022_PORT" "$ss_auth" "$(uri_host "$2")" "$SS2022_PORT" "$ss_tag_uri"
}

node_ip_mode_label() {
    case "${NODE_IP_MODE:-dual}" in
        ipv4) printf '仅 IPv4' ;;
        ipv6) printf '仅 IPv6' ;;
        *) printf 'IPv4 + IPv6 双栈' ;;
    esac
}

node_mode_allows_ipv4() {
    case "${NODE_IP_MODE:-dual}" in dual|ipv4) return 0 ;; *) return 1 ;; esac
}

node_mode_allows_ipv6() {
    case "${NODE_IP_MODE:-dual}" in dual|ipv6) return 0 ;; *) return 1 ;; esac
}

# Domain endpoints remain domain endpoints because TLS/SNI and DNS may rely on
# both A and AAAA records. Only explicit IP literals are filtered by this mode.
node_address_allowed() {
    [ -n "$1" ] || return 1
    case "$1" in
        *:*) node_mode_allows_ipv6 ;;
        *)
            if valid_ipv4_address "$1"; then
                node_mode_allows_ipv4
            else
                return 0
            fi
            ;;
    esac
}

ws_direct_node_addresses() {
    ws_endpoint=${WS_SERVER:-${TLS_DOMAIN:-}}
    if [ "${WS_USE_ORIGINS:-0}" = 1 ]; then
        # A preferred endpoint remains available alongside explicit origin nodes.
        {
            if node_mode_allows_ipv4; then printf '%s\n' "$ORIGIN_ADDR"; fi
            if node_mode_allows_ipv6; then printf '%s\n' "$ORIGIN_IPV6"; fi
            if node_address_allowed "$ws_endpoint"; then printf '%s\n' "$ws_endpoint"; fi
        } | awk 'NF && !seen[$0]++'
    else
        [ -z "$ws_endpoint" ] || printf '%s\n' "$ws_endpoint"
    fi
}

first_public_subscription_ip() {
    python3 -c '
import ipaddress
import sys
for value in sys.argv[1:]:
    try:
        address = ipaddress.ip_address(value)
    except ValueError:
        continue
    if address.is_global and not address.is_multicast and not getattr(address, "ipv4_mapped", None) and "%" not in value:
        print(address)
        sys.exit(0)
sys.exit(1)
' "$@"
}

issue_subscription_certificate() (
    subscription_ip=$1
    acme_home=/root/.acme.sh
    acme_config="$APP_DIR/subscription-acme"
    cert_dir="$APP_DIR/subscription-cert/$subscription_ip"
    install_acme '' || return 1
    acme_bin="$acme_home/acme.sh"
    if ! grep -q -- '--certificate-profile' "$acme_bin"; then
        msg '正在升级 acme.sh 以支持短期 IP 证书……'
        if ! run_with_timeout 180 "$acme_bin" --upgrade --auto-upgrade 0 ||
            ! grep -q -- '--certificate-profile' "$acme_bin"; then
            warn '无法升级到支持 IP 证书的 acme.sh，请检查 GitHub 出站连接。'
            return 1
        fi
    fi
    if ! command -v socat >/dev/null 2>&1; then
        if [ "$OS_FAMILY" = alpine ]; then apk add --no-cache socat || return 1
        else debian_install_packages --no-install-recommends socat || return 1; fi
    fi
    install -d -m 0700 "$acme_config" "$cert_dir" || return 1
    case "$subscription_ip" in *:*) listen_option=--listen-v6 ;; *) listen_option=--listen-v4 ;; esac
    challenge_option=--alpn
    challenge_port=443
    if port_listening 443 && ! port_listening 80; then
        challenge_option=--standalone
        challenge_port=80
        msg '本机 TCP 443 已被占用，改用 TCP 80 的 HTTP-01 验证订阅 IP。'
    fi
    msg "正在为订阅 IP $subscription_ip 申请或复用 Let's Encrypt 证书……"
    issue_status=0
    run_with_timeout 300 "$acme_bin" --issue --home "$acme_home" --config-home "$acme_config" \
        --server letsencrypt --certificate-profile shortlived --days 3 "$challenge_option" "$listen_option" \
        --keylength ec-384 -d "$subscription_ip" || issue_status=$?
    case "$issue_status" in
        0|2) ;;
        *) warn "订阅 IP 证书申请失败。请检查公网 TCP $challenge_port 是否转发到本机且未被占用。"; return 1 ;;
    esac
    case "$SERVICE_KIND" in
        systemd) reload_cmd="if systemctl is-active --quiet $SUBSCRIPTION_SERVICE; then systemctl restart $SUBSCRIPTION_SERVICE; fi" ;;
        openrc) reload_cmd="if rc-service $SUBSCRIPTION_SERVICE status >/dev/null 2>&1; then rc-service $SUBSCRIPTION_SERVICE restart; fi" ;;
        *) return 1 ;;
    esac
    run_with_timeout 60 "$acme_bin" --install-cert --home "$acme_home" --config-home "$acme_config" \
        -d "$subscription_ip" --ecc --key-file "$cert_dir/privkey.pem" \
        --fullchain-file "$cert_dir/fullchain.pem" --reloadcmd "$reload_cmd" || return 1
    chmod 0600 "$cert_dir/privkey.pem" || return 1
    renewal_tmp=$(umask 077; mktemp "$SUBSCRIPTION_RENEWAL.XXXXXX") || return 1
    if ! {
        printf 'PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin\n'
        printf '23 4,16 * * * root %s --cron --home %s --config-home %s\n' "$acme_bin" "$acme_home" "$acme_config"
    } > "$renewal_tmp" || ! chmod 0644 "$renewal_tmp" || ! mv -f "$renewal_tmp" "$SUBSCRIPTION_RENEWAL"; then
        rm -f "$renewal_tmp"
        return 1
    fi
)

setup_ip_subscriptions() (
    install -d -m 0700 "$APP_DIR" || { warn "无法创建订阅状态目录：$APP_DIR"; return 1; }
    if ! command -v python3 >/dev/null 2>&1; then
        if [ "$OS_FAMILY" = alpine ]; then apk add --no-cache python3 || return 1
        else debian_install_packages --no-install-recommends python3 || return 1; fi
    fi
    subscription_tmp=$(umask 077; mktemp -d "${TMPDIR:-/tmp}/sb-subscription.XXXXXX") || return 1
    trap 'rm -f "$subscription_tmp/helper.py"; rmdir "$subscription_tmp"' 0
    trap 'exit 130' INT
    trap 'exit 143' TERM
    helper="$subscription_tmp/helper.py"
    bundled="$(dirname "$0")/scripts/sb-subscription.py"
    subscription_helper_matches() {
        helper_hash=$(sha256sum "$1") || return 1
        [ "${helper_hash%% *}" = "$SUBSCRIPTION_SHA256" ]
    }
    for source in "$SUBSCRIPTION_BIN" "$bundled"; do
        if [ -s "$source" ] && subscription_helper_matches "$source"; then
            cp "$source" "$helper" || return 1
            break
        fi
    done
    if [ ! -s "$helper" ]; then
        curl -fsSL --retry 2 --connect-timeout 8 --max-time 60 \
            "$MANAGER_RAW_BASE/scripts/sb-subscription.py?v=$SUBSCRIPTION_SHA256" -o "$helper" || return 1
    fi
    if ! subscription_helper_matches "$helper"; then
        warn '订阅服务程序 SHA-256 校验失败。请发布与管理器配套的脚本后重试。'
        return 1
    fi

    subscription_config="$APP_DIR/subscription.json"
    if [ -f "$subscription_config" ]; then
        set -- install --quiet
        if [ -n "${SB_TSUBASA_LINK_HOST:-}" ] && [ -s "${TSUBASA_CONFIG:-}" ]; then
            set -- "$@" --tsubasa-host "$SB_TSUBASA_LINK_HOST"
        fi
        if python3 "$helper" "$@"; then return 0; fi
        subscription_ip=$(first_public_subscription_ip "$(jq -er '.ip' "$subscription_config")") || return 1
        [ "$(jq -er '.cert' "$subscription_config")" = "$APP_DIR/subscription-cert/$subscription_ip/fullchain.pem" ] || return 1
        issue_subscription_certificate "$subscription_ip" || return 1
        python3 "$helper" "$@"
        return $?
    fi

    if [ -n "${SB_SUBSCRIPTION_IP:-}" ]; then
        subscription_ip=$(first_public_subscription_ip "$SB_SUBSCRIPTION_IP") || {
            warn 'SB_SUBSCRIPTION_IP 必须是公网 IPv4 或 IPv6。'; return 1;
        }
    else
        subscription_ip=$(
            if node_mode_allows_ipv4; then
                first_public_subscription_ip "${ORIGIN_ADDR:-}" "$(detect_origin_ip 4 "$(native_route_source 4)")" && exit 0
            fi
            if node_mode_allows_ipv6; then
                first_public_subscription_ip "${ORIGIN_IPV6:-}" "$(detect_origin_ip 6 "$(native_route_source 6)")" && exit 0
            fi
            exit 1
        ) || {
            warn '未找到可用于订阅的公网 IP，请设置 SB_SUBSCRIPTION_IP 后重试。'; return 1;
        }
    fi
    subscription_port=${SB_SUBSCRIPTION_PORT:-8443}
    if ! valid_port "$subscription_port"; then
        warn '订阅监听端口必须为 1024–65535。'; return 1
    fi
    if ! port_is_available "$subscription_port"; then
        if [ -n "${SB_SUBSCRIPTION_PORT:-}" ]; then warn '指定的订阅监听端口已被占用。'; return 1; fi
        subscription_port=$(pick_random_range_port 20000 39999) || return 1
    fi
    cert_dir="$APP_DIR/subscription-cert/$subscription_ip"
    set -- install --quiet --ip "$subscription_ip" --port "$subscription_port" \
        --cert "$cert_dir/fullchain.pem" --key "$cert_dir/privkey.pem"
    if [ -n "${SB_TSUBASA_LINK_HOST:-}" ] && [ -s "${TSUBASA_CONFIG:-}" ]; then
        set -- "$@" --tsubasa-host "$SB_TSUBASA_LINK_HOST"
    fi
    if [ -n "${SB_SUBSCRIPTION_PUBLIC_PORT:-}" ]; then
        valid_port "$SB_SUBSCRIPTION_PUBLIC_PORT" || { warn '订阅公网映射端口必须为 1024–65535。'; return 1; }
        set -- "$@" --public-port "$SB_SUBSCRIPTION_PUBLIC_PORT"
    fi
    issue_subscription_certificate "$subscription_ip" || return 1
    python3 "$helper" "$@"
)

subscription_update() (
    need_root
    [ -s "$APP_DIR/subscription.json" ] || err '订阅服务尚未安装；请先执行
sb-manager subscription setup'
    command -v python3 >/dev/null 2>&1 || err '缺少 Python 3，无法更新订阅程序。'
    if ! command -v sha256sum >/dev/null 2>&1 && ! command -v busybox >/dev/null 2>&1; then
        err '缺少 SHA-256 校验工具；拒绝更新订阅程序。'
    fi

    manager_source=${SB_MANAGER_PATH:-$(manager_command_path)}
    [ -f "$manager_source" ] || manager_source=$0
    expected_hash=$(sed -n "s/^SUBSCRIPTION_SHA256='\([0-9a-f]*\)'$/\1/p" "$manager_source" | head -n 1)
    case "$expected_hash" in *[!0-9a-f]*|'') err '无法从当前管理脚本读取有效的订阅程序 SHA-256。' ;; esac
    [ "${#expected_hash}" -eq 64 ] || err '订阅程序 SHA-256 长度无效。'

    update_dir=$(umask 077; mktemp -d "${TMPDIR:-/tmp}/sb-subscription-update.XXXXXX") || err '无法创建订阅更新临时目录。'
    trap 'rm -rf "$update_dir"' 0
    candidate="$update_dir/sb-subscription.py"
    bundled="$(dirname "$0")/scripts/sb-subscription.py"
    helper_sha256() {
        if command -v sha256sum >/dev/null 2>&1; then
            checksum=$(sha256sum "$1") || return 1
        else
            checksum=$(busybox sha256sum "$1") || return 1
        fi
        printf '%s\n' "${checksum%% *}"
    }
    if [ -s "$bundled" ] && [ "$(helper_sha256 "$bundled")" = "$expected_hash" ]; then
        cp "$bundled" "$candidate" || err '无法复制随管理器提供的订阅程序。'
    elif command -v curl >/dev/null 2>&1; then
        curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 10 --max-time 120 \
            "$MANAGER_RAW_BASE/scripts/sb-subscription.py?v=$expected_hash" -o "$candidate" || err '下载订阅程序失败。'
    elif command -v wget >/dev/null 2>&1; then
        wget -q -T 120 -O "$candidate" "$MANAGER_RAW_BASE/scripts/sb-subscription.py?v=$expected_hash" || err '下载订阅程序失败。'
    else
        err '缺少 curl 或 wget，无法下载订阅程序。'
    fi
    [ -s "$candidate" ] || err '待更新的订阅程序为空。'
    actual_hash=$(helper_sha256 "$candidate") || err '无法计算订阅程序 SHA-256。'
    [ "$actual_hash" = "$expected_hash" ] || err "订阅程序 SHA-256 校验失败。期望：$expected_hash；实际：$actual_hash"
    python3 -m py_compile "$candidate" || err '订阅程序 Python 语法检查失败。'

    backup=""
    if [ -f "$SUBSCRIPTION_BIN" ]; then
        stamp=$(date -u +%Y%m%dT%H%M%SZ)
        backup=$(umask 077; mktemp "$SUBSCRIPTION_BIN.backup.$stamp.XXXXXX") || err '无法创建订阅程序备份。'
        cp -p "$SUBSCRIPTION_BIN" "$backup" || { rm -f "$backup"; err '无法备份当前订阅程序。'; }
    fi

    python3 "$candidate" install --quiet || err '订阅程序更新失败。请检查上方错误和订阅服务状态。'
    msg '订阅程序更新成功，订阅端点已通过 HTTPS 健康检查。'
    printf 'SHA-256：%s\n' "$actual_hash"
    if [ -n "$backup" ]; then printf '旧版备份：%s\n' "$backup"; fi
)

ensure_subscription_rotation_support() {
    if [ -x "$SUBSCRIPTION_BIN" ]; then
        installed_subscription_hash=$(sha256sum "$SUBSCRIPTION_BIN" 2>/dev/null || true)
        [ "${installed_subscription_hash%% *}" = "$SUBSCRIPTION_SHA256" ] && return 0
    fi
    msg '订阅程序与当前管理器版本不一致，正在更新。'
    subscription_update || return 1
}

rotate_subscription_address() {
    if [ ! -s "$APP_DIR/subscription.json" ]; then
        warn '订阅服务尚未安装；请先执行 sb-manager subscription setup。'
        return 1
    fi
    if [ "${1:-}" != confirmed ]; then
        printf '重新生成订阅地址会立即撤销旧地址，所有客户端都必须重新导入。\n输入 yes 确认：'
        IFS= read -r rotate_confirm || rotate_confirm=
        [ "$rotate_confirm" = yes ] || { msg '已取消订阅地址轮换。'; return 0; }
    fi
    ensure_subscription_rotation_support || return 1
    subscription_urls=$("$SUBSCRIPTION_BIN" rotate) || {
        rotation_status=$?
        warn '订阅地址轮换失败；请检查订阅服务状态。'
        return "$rotation_status"
    }
    msg '订阅地址已重新生成，旧地址已撤销。'
    printf '%s\n' "$subscription_urls"
}

show_subscription_links() {
    msg '============== HTTPS 订阅链接 =============='
    if [ ! -x "$SUBSCRIPTION_BIN" ]; then
        printf '订阅服务尚未安装。检查公网 IP 和证书验证端口后执行
sb-manager subscription setup\n'
        printf '安装说明：https://github.com/mxw1589/jiedian#vps-ip-订阅\n'
    elif subscription_urls=$("$SUBSCRIPTION_BIN" urls 2>/dev/null) && [ -n "$subscription_urls" ]; then
        printf '%s\n' "$subscription_urls"
    else
        printf '无法读取订阅链接。请退出菜单后运行：\nsb-subscription urls\n'
    fi
}

copy_nodes() {
    copy_helper=$SUBSCRIPTION_BIN
    if [ ! -s "$copy_helper" ]; then
        copy_helper="$(dirname "$0")/scripts/sb-subscription.py"
    fi
    [ -s "$copy_helper" ] || err '找不到节点导出程序，请先运行 sb-manager subscription setup。'
    python3 "$copy_helper" export --state "$STATE_FILE"
}

copy_naive_nodes_fallback() {
    command -v python3 >/dev/null 2>&1 || { warn '缺少 Python 3，无法生成 Naive JSON。'; return 1; }
    python3 - "$STATE_FILE" <<'PY_NAIVE_JSON'
import ipaddress, json, sys
from pathlib import Path

try:
    state = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
except Exception as exc:
    print(f"无法读取 Naive 节点状态：{exc}", file=sys.stderr)
    raise SystemExit(1)

if state.get("enabled_naive", True) not in (True, 1, "1"):
    print("当前未启用 NaiveProxy。", file=sys.stderr)
    raise SystemExit(1)

username = state.get("naive_username")
password = state.get("naive_password")
tls_domain = state.get("tls_domain")
raw_port = state.get("naive_port")
mode = state.get("node_ip_mode", "dual")
prefix = state.get("node_prefix") or state.get("node_label") or ""

try:
    if isinstance(raw_port, bool):
        raise ValueError
    port = int(raw_port)
    if not 1 <= port <= 65535:
        raise ValueError
except (TypeError, ValueError):
    print("Naive 端口无效。", file=sys.stderr)
    raise SystemExit(1)

if not isinstance(username, str) or not username or not isinstance(password, str) or not password:
    print("Naive 用户名或密码为空。", file=sys.stderr)
    raise SystemExit(1)
if not isinstance(tls_domain, str) or not tls_domain:
    print("Naive TLS 证书域名为空。", file=sys.stderr)
    raise SystemExit(1)

candidates = {
    "ipv4": ((state.get("origin_addr"), 4),),
    "ipv6": ((state.get("origin_ipv6"), 6),),
    "dual": ((state.get("origin_addr"), 4), (state.get("origin_ipv6"), 6)),
}.get(mode)
if candidates is None:
    print("Naive 节点 IP 模式无效。", file=sys.stderr)
    raise SystemExit(1)

nodes = []
seen = set()
for raw_address, family in candidates:
    if not isinstance(raw_address, str) or not raw_address or "%" in raw_address:
        continue
    try:
        address = ipaddress.ip_address(raw_address)
    except (ValueError, TypeError):
        continue
    if address.version != family or str(address) in seen:
        continue
    seen.add(str(address))
    tag_parts = [str(prefix).strip(), f"ipv{family}", str(address), f"{port}-naiveproxy"]
    tag = "-".join(part for part in tag_parts if part)
    nodes.append({
        "type": "naive",
        "tag": tag,
        "server": str(address),
        "server_port": port,
        "username": username,
        "password": password,
        "tls": {"enabled": True, "server_name": tls_domain},
    })

if not nodes:
    print("没有有效的 VPS 源站 IP；拒绝把域名写入 Naive server。", file=sys.stderr)
    raise SystemExit(1)

tags = [node["tag"] for node in nodes]
profile = {
    "log": {"level": "warn"},
    "dns": {"servers": [{"type": "local", "tag": "local"}], "final": "local"},
    "inbounds": [{
        "type": "mixed", "tag": "mixed-in", "listen": "127.0.0.1",
        "listen_port": 2080, "set_system_proxy": True,
    }],
    "outbounds": [
        {"type": "selector", "tag": "proxy", "outbounds": tags, "default": tags[0]},
        *nodes,
        {"type": "direct", "tag": "direct"},
    ],
    "route": {
        "rules": [{"action": "sniff"}, {"protocol": "dns", "action": "hijack-dns"}],
        "default_domain_resolver": "local",
        "auto_detect_interface": True,
        "final": "proxy",
    },
}
print(json.dumps(profile, ensure_ascii=False, indent=2))
PY_NAIVE_JSON
}
copy_tuic_nodes_fallback() {
    command -v python3 >/dev/null 2>&1 || { warn '缺少 Python 3，无法生成 TUIC 分享链接。'; return 1; }
    python3 - "$STATE_FILE" <<'PY_TUIC_URI'
import ipaddress, json, re, sys
from pathlib import Path
from urllib.parse import quote, urlencode

try:
    state = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
except Exception as exc:
    print(f"无法读取 TUIC 节点状态：{exc}", file=sys.stderr)
    raise SystemExit(1)
if state.get("enabled_tuic") is not True:
    print("当前未启用 TUIC v5。", file=sys.stderr)
    raise SystemExit(1)
raw_port = state.get("tuic_port")
try:
    if isinstance(raw_port, bool):
        raise ValueError
    port = int(raw_port)
    if not 1 <= port <= 65535:
        raise ValueError
except (TypeError, ValueError):
    print("TUIC UDP 端口无效。", file=sys.stderr)
    raise SystemExit(1)
uid, password, host = state.get("tuic_uuid"), state.get("tuic_password"), state.get("tls_domain")
if not isinstance(uid, str) or not re.fullmatch(r"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}", uid):
    print("TUIC UUID 格式无效；应为标准 8-4-4-4-12 UUID。", file=sys.stderr)
    raise SystemExit(1)
if not isinstance(password, str) or not password:
    print("TUIC 密码为空。", file=sys.stderr)
    raise SystemExit(1)
if not isinstance(host, str) or not re.fullmatch(r"[A-Za-z0-9](?:[A-Za-z0-9.-]{0,251}[A-Za-z0-9])?", host):
    print("TUIC TLS 域名无效。", file=sys.stderr)
    raise SystemExit(1)
cc = state.get("tuic_congestion_control", "bbr")
if cc not in ("bbr", "cubic", "new_reno"):
    print("TUIC 拥塞控制参数无效。", file=sys.stderr)
    raise SystemExit(1)
mode = state.get("node_ip_mode", "dual")
if mode not in ("ipv4", "ipv6", "dual"):
    print("TUIC 源站地址族设置无效；应为 ipv4、ipv6 或 dual。", file=sys.stderr)
    raise SystemExit(1)
origins = [state.get("origin_addr")] if mode == "ipv4" else ([state.get("origin_ipv6")] if mode == "ipv6" else [state.get("origin_addr"), state.get("origin_ipv6")])
prefix = state.get("node_prefix") or state.get("node_label") or ""
seen = set()
for origin in origins:
    if not isinstance(origin, str) or not origin or "%" in origin:
        continue
    try:
        address = ipaddress.ip_address(origin)
        if mode == "ipv4" and address.version != 4: continue
        if mode == "ipv6" and address.version != 6: continue
        server_host = str(address)
        family = f"ipv{address.version}"
        server = f"[{server_host}]" if address.version == 6 else server_host
    except ValueError:
        if mode != "dual" or not re.fullmatch(r"[A-Za-z0-9](?:[A-Za-z0-9.-]{0,251}[A-Za-z0-9])?", origin):
            continue
        server_host = origin
        family = "domain"
        server = server_host
    tag = "-".join(part for part in (prefix, family, server_host, "tuic") if part)
    query = urlencode({"congestion_control": cc, "udp_relay_mode": "native", "alpn": "h3", "sni": host, "allow_insecure": "0"}, quote_via=quote)
    link = f"tuic://{quote(uid, safe='')}:{quote(password, safe='')}@{server}:{port}?{query}#{quote(tag, safe='')}"
    if link not in seen:
        seen.add(link)
        print(link)
if not seen:
    print("没有可用的源站 IP 或有效域名；请检查源站地址族与地址格式。", file=sys.stderr)
    raise SystemExit(1)
PY_TUIC_URI
}

copy_naive_nodes() {
    bundled_helper="$(dirname "$0")/scripts/sb-subscription.py"
    copy_helper=""
    if subscription_helper_matches "$bundled_helper"; then
        copy_helper=$bundled_helper
    elif subscription_helper_matches "$SUBSCRIPTION_BIN"; then
        copy_helper=$SUBSCRIPTION_BIN
    fi
    if [ -n "$copy_helper" ]; then
        helper_output=$(python3 "$copy_helper" export --state "$STATE_FILE" --format naive.json) || helper_output=""
        if [ -n "$helper_output" ]; then
            printf '%s\n' "$helper_output"
            return 0
        fi
        warn '订阅导出程序未返回 Naive JSON；使用管理器内置 IP-only JSON 导出器。'
    else
        warn '订阅导出程序缺失或版本不匹配；使用管理器内置 IP-only JSON 导出器。'
    fi
    copy_naive_nodes_fallback
}

copy_tuic_nodes() {
    bundled_helper="$(dirname "$0")/scripts/sb-subscription.py"
    copy_helper=""
    if subscription_helper_matches "$bundled_helper"; then
        copy_helper=$bundled_helper
    elif subscription_helper_matches "$SUBSCRIPTION_BIN"; then
        copy_helper=$SUBSCRIPTION_BIN
    fi
    if [ -n "$copy_helper" ]; then
        helper_output=$(python3 "$copy_helper" export --state "$STATE_FILE" --format tuic.txt) || helper_output=""
        if [ -n "$helper_output" ]; then
            printf '%s\n' "$helper_output"
            return 0
        fi
        warn '订阅导出程序未返回 TUIC 节点；使用管理器内置 TUIC URI 导出器。'
    else
        warn '订阅导出程序缺失或版本不匹配；使用管理器内置 TUIC URI 导出器。'
    fi
    copy_tuic_nodes_fallback
}

show_nodes() {
    argo_node_host=${ARGO_HOST:-}
    argo_node_server=${ARGO_SERVER:-$argo_node_host}
    if [ "$ENABLE_WS_ARGO" = 1 ] && [ "${ARGO_MODE:-fixed}" = quick ]; then
        argo_node_host=$(argo_quick_hostname) || argo_node_host=""
        argo_node_server=$argo_node_host
    fi
    NAIVE_CLIENT_READY=0
    NAIVE_CLIENT_SERVER=""
    if [ "$ENABLE_NAIVE" = 1 ]; then
        if write_naive_client_json; then
            NAIVE_CLIENT_READY=1
        fi
    else
        write_naive_client_json || true
    fi
    if ! write_snell_v6_client_json; then
        warn 'Snell v6 客户端配置生成失败；请检查所选源站地址和配置目录。'
    fi
    copy_config=""
    naive_json_profile=""
    tuic_share_links=""
    if [ "$ENABLE_NAIVE" = 1 ]; then
        naive_json_profile=$(copy_naive_nodes) || naive_json_profile=""
    fi
    if [ "$ENABLE_TUIC" = 1 ]; then
        tuic_share_links=$(copy_tuic_nodes) || tuic_share_links=""
    fi
    if [ "$NAIVE_CLIENT_READY" = 1 ] || [ "$ENABLE_TUIC" = 1 ] || [ "${2:-}" = with-copy ]; then
        copy_config=$(copy_nodes) || copy_config=""
    fi
    WS_PATH_ENC=$(jq -nr --arg path "$WS_PATH" '$path | @uri')
    nodes_tmp=$(umask 077; mktemp "$APP_DIR/nodes.txt.tmp.XXXXXX") || { warn '无法创建安全的节点信息临时文件。'; return 1; }
    {
        printf 'sing-box 节点信息（仅显示已安装协议）\n节点前缀：%s\n节点 IP 类型：%s\n' "${NODE_PREFIX:-未设置}" "$(node_ip_mode_label)"
        printf 'WS / Argo 域名由客户端 DNS 解析。Naive 客户端 JSON 使用数值型源站 IP，并保留域名 TLS SNI。\n\n'

        if [ -n "$ORIGIN_ADDR" ] && node_mode_allows_ipv4; then
            origin_uri=$(uri_host "$ORIGIN_ADDR")
            origin_family=IPv4
            valid_ipv4_address "$ORIGIN_ADDR" || origin_family=Domain
            [ "$ENABLE_SS2022" = 0 ] || show_ss2022_node "$origin_family" "$ORIGIN_ADDR"
            if [ "$ENABLE_ANYTLS" = 1 ]; then
                tag=$(node_tag "$origin_family" "$ORIGIN_ADDR" anytls); tag_uri=$(jq -nr --arg tag "$tag" '$tag | @uri')
                ANYTLS_LINK="anytls://${ANYTLS_PASSWORD}@${origin_uri}:${ANYTLS_PORT}/?sni=${TLS_DOMAIN}#${tag_uri}"
                printf '[%s] AnyTLS | 地址：%s | TCP：%s\n%s\n\n' "$tag" "$ORIGIN_ADDR" "$ANYTLS_PORT" "$ANYTLS_LINK"
            fi
            if [ "${ENABLE_TROJAN:-0}" = 1 ]; then
                tag=$(node_tag "$origin_family" "$ORIGIN_ADDR" trojan); tag_uri=$(jq -nr --arg tag "$tag" '$tag | @uri')
                TROJAN_LINK="trojan://${TROJAN_PASSWORD}@${origin_uri}:${TROJAN_PORT}?security=tls&type=tcp&sni=${TLS_DOMAIN}#${tag_uri}"
                printf '[%s] Trojan | 地址：%s | TCP：%s\n%s\n\n' "$tag" "$ORIGIN_ADDR" "$TROJAN_PORT" "$TROJAN_LINK"
            fi
            if [ "$ENABLE_ANYTLS_REALITY" = 1 ]; then
                tag=$(node_tag "$origin_family" "$ORIGIN_ADDR" anytls+reality); tag_uri=$(jq -nr --arg tag "$tag" '$tag | @uri')
                ANYREALITY_LINK="anytls://${ANYREALITY_PASSWORD}@${origin_uri}:${ANYREALITY_PORT}?security=reality&type=tcp&sni=${REALITY_SNI}&fp=chrome&pbk=${ANYREALITY_PUBLIC}&sid=${ANYREALITY_SID}#${tag_uri}"
                printf '[%s] AnyTLS + Reality | 地址：%s | TCP：%s\n%s\n\n' "$tag" "$ORIGIN_ADDR" "$ANYREALITY_PORT" "$ANYREALITY_LINK"
            fi
            if [ "$ENABLE_VLESS_REALITY" = 1 ]; then
                tag=$(node_tag "$origin_family" "$ORIGIN_ADDR" vless+reality); tag_uri=$(jq -nr --arg tag "$tag" '$tag | @uri')
                REALITY_LINK="vless://${REALITY_UUID}@${origin_uri}:${REALITY_PORT}?encryption=none&flow=xtls-rprx-vision&security=reality&sni=${REALITY_SNI}&fp=chrome&pbk=${REALITY_PUBLIC}&sid=${REALITY_SID}&type=tcp#${tag_uri}"
                printf '[%s] VLESS + Reality | 地址：%s | TCP：%s\n%s\n\n' "$tag" "$ORIGIN_ADDR" "$REALITY_PORT" "$REALITY_LINK"
            fi
        fi

        if [ "$ENABLE_WS_TLS" = 1 ]; then
            ws_direct_node_addresses | while IFS= read -r ws_node_server; do
                ws_server_uri=$(uri_host "$ws_node_server")
                tag=$(node_tag_single vless+ws+tls "$ws_node_server"); tag_uri=$(jq -nr --arg tag "$tag" '$tag | @uri')
                WS_LINK="vless://${WS_UUID}@${ws_server_uri}:${WS_PORT}?encryption=none&security=tls&sni=${TLS_DOMAIN}&alpn=http%2F1.1&type=ws&host=${WS_HOST:-$TLS_DOMAIN}&path=${WS_PATH_ENC}#${tag_uri}"
                printf '[%s] VLESS + WebSocket + TLS（直连） | 端口：%s\n%s\n\n' "$tag" "$WS_PORT" "$WS_LINK"
            done
        fi
        if [ "$ENABLE_WS_ARGO" = 1 ]; then
            if [ -z "$argo_node_host" ]; then
                printf 'Argo 临时隧道尚无可用域名。注册完成后执行
sb-manager nodes\n\n'
            else
                argo_path_enc=$(jq -nr --arg path "$ARGO_PATH" '$path | @uri')
                argo_server_uri=$(uri_host "$argo_node_server")
                tag=$(node_tag_single vless+ws+tls-argo "$argo_node_server"); tag_uri=$(jq -nr --arg tag "$tag" '$tag | @uri')
                ARGO_LINK="vless://${ARGO_UUID}@${argo_server_uri}:443?encryption=none&security=tls&sni=${argo_node_host}&alpn=http%2F1.1&type=ws&host=${argo_node_host}&path=${argo_path_enc}#${tag_uri}"
                printf '[%s] VLESS + WebSocket + TLS（Argo） | 客户端端口：443 | 本机端口：%s\n%s\n\n' "$tag" "$ARGO_PORT" "$ARGO_LINK"
            fi
        fi

        if [ -n "$ORIGIN_IPV6" ] && node_address_allowed "$ORIGIN_IPV6"; then
            origin6_uri=$(uri_host "$ORIGIN_IPV6")
            [ "$ENABLE_SS2022" = 0 ] || show_ss2022_node IPv6 "$ORIGIN_IPV6"
            if [ "$ENABLE_ANYTLS" = 1 ]; then
                tag=$(node_tag IPv6 "$ORIGIN_IPV6" anytls); tag_uri=$(jq -nr --arg tag "$tag" '$tag | @uri')
                ANYTLS6_LINK="anytls://${ANYTLS_PASSWORD}@${origin6_uri}:${ANYTLS_PORT}/?sni=${TLS_DOMAIN}#${tag_uri}"
                printf '[%s] AnyTLS | 地址：[%s] | TCP：%s\n%s\n\n' "$tag" "$ORIGIN_IPV6" "$ANYTLS_PORT" "$ANYTLS6_LINK"
            fi
            if [ "${ENABLE_TROJAN:-0}" = 1 ]; then
                tag=$(node_tag IPv6 "$ORIGIN_IPV6" trojan); tag_uri=$(jq -nr --arg tag "$tag" '$tag | @uri')
                TROJAN6_LINK="trojan://${TROJAN_PASSWORD}@${origin6_uri}:${TROJAN_PORT}?security=tls&type=tcp&sni=${TLS_DOMAIN}#${tag_uri}"
                printf '[%s] Trojan | 地址：[%s] | TCP：%s\n%s\n\n' "$tag" "$ORIGIN_IPV6" "$TROJAN_PORT" "$TROJAN6_LINK"
            fi
            if [ "$ENABLE_ANYTLS_REALITY" = 1 ]; then
                tag=$(node_tag IPv6 "$ORIGIN_IPV6" anytls+reality); tag_uri=$(jq -nr --arg tag "$tag" '$tag | @uri')
                ANYREALITY6_LINK="anytls://${ANYREALITY_PASSWORD}@${origin6_uri}:${ANYREALITY_PORT}?security=reality&type=tcp&sni=${REALITY_SNI}&fp=chrome&pbk=${ANYREALITY_PUBLIC}&sid=${ANYREALITY_SID}#${tag_uri}"
                printf '[%s] AnyTLS + Reality | 地址：[%s] | TCP：%s\n%s\n\n' "$tag" "$ORIGIN_IPV6" "$ANYREALITY_PORT" "$ANYREALITY6_LINK"
            fi
            if [ "$ENABLE_VLESS_REALITY" = 1 ]; then
                tag=$(node_tag IPv6 "$ORIGIN_IPV6" vless+reality); tag_uri=$(jq -nr --arg tag "$tag" '$tag | @uri')
                REALITY6_LINK="vless://${REALITY_UUID}@${origin6_uri}:${REALITY_PORT}?encryption=none&flow=xtls-rprx-vision&security=reality&sni=${REALITY_SNI}&fp=chrome&pbk=${REALITY_PUBLIC}&sid=${REALITY_SID}&type=tcp#${tag_uri}"
                printf '[%s] VLESS + Reality | 地址：[%s] | TCP：%s\n%s\n\n' "$tag" "$ORIGIN_IPV6" "$REALITY_PORT" "$REALITY6_LINK"
            fi
        fi
        if [ "$ENABLE_SNELL_V6" = 1 ]; then
            case "${NODE_IP_MODE:-dual}" in
                ipv4) snell_server=$ORIGIN_ADDR ;;
                ipv6) snell_server=$ORIGIN_IPV6 ;;
                *) snell_server=${ORIGIN_ADDR:-$ORIGIN_IPV6} ;;
            esac
            snell_family=IPv4
            case "$snell_server" in
                *:*) snell_family=IPv6 ;;
                *) valid_ipv4_address "$snell_server" || snell_family=Domain ;;
            esac
            if [ -n "$snell_server" ]; then
                snell_server_uri=$(uri_host "$snell_server")
                printf '[%s] Snell v6 %s | 地址：%s | TCP：%s | mode：%s\nPSK：%s\n' \
                    "$(node_tag_single snell-v6 "$snell_server")" "$snell_family" "$snell_server_uri" "$SNELL_V6_PORT" "$SNELL_V6_MODE" "$SNELL_V6_PSK"
            fi
            if [ "${NODE_IP_MODE:-dual}" = dual ] && [ -n "$ORIGIN_IPV6" ] && [ "$ORIGIN_IPV6" != "$snell_server" ]; then
                printf '[%s] Snell v6 IPv6 | 地址：[%s] | TCP：%s | mode：%s\nPSK：%s\n' \
                    "$(node_tag_single snell-v6 "$ORIGIN_IPV6")" "$ORIGIN_IPV6" "$SNELL_V6_PORT" "$SNELL_V6_MODE" "$SNELL_V6_PSK"
            fi
            [ -s "$APP_DIR/snell-v6-client-primary.json" ] && printf 'sing-box 客户端配置：%s/snell-v6-client-primary.json\n' "$APP_DIR"
            [ -f "$APP_DIR/snell-v6-client-ipv6.json" ] && printf 'IPv6 客户端配置：%s/snell-v6-client-ipv6.json\n' "$APP_DIR"
            [ -s "$APP_DIR/snell-v6-mihomo.yaml" ] && printf 'Mihomo 1.19.34+ 客户端配置：%s/snell-v6-mihomo.yaml\n' "$APP_DIR"
            printf '注意：PSK 属于敏感凭据；客户端配置文件权限为 0600。\n\n'
        fi

        if [ "$ENABLE_TUIC" = 1 ]; then
            printf 'TUIC v5 | UDP：%s | 拥塞控制：%s\n' "$TUIC_PORT" "$TUIC_CONGESTION_CONTROL"
            if [ -n "$tuic_share_links" ]; then
                printf 'TUIC 分享链接（tuic://）：\n%s\n' "$tuic_share_links"
                printf '单独复制 TUIC 节点：sb-manager nodes tuic-copy\n\n'
            else
                printf 'TUIC 分享链接生成失败；请运行 sb-manager nodes tuic-copy 查看具体原因，并检查 UUID、密码、TLS 域名、源站地址族及 UDP 端口。\n\n'
            fi
        fi

        if [ "$ENABLE_NAIVE" = 1 ]; then
            if [ "$NAIVE_CLIENT_READY" = 1 ]; then
                tag=$(node_tag_single "${NAIVE_PORT}-naiveproxy" "$NAIVE_CLIENT_SERVER")
                printf '[%s] NaiveProxy | server：%s | server_port：%s | tls.server_name：%s\n' \
                    "$tag" "$NAIVE_CLIENT_SERVER" "$NAIVE_PORT" "$TLS_DOMAIN"
                if [ -n "$naive_json_profile" ]; then
                    printf 'NaiveProxy IP + SNI JSON（server 为 VPS 源站 IP，TLS SNI 为证书域名）：\n%s\n' "$naive_json_profile"
                    printf '单独复制 Naive IP + SNI JSON：sb-manager nodes naive-copy\n'
                    printf 'Naive 专用 HTTPS 订阅：在上方订阅列表中选择 naive.json。\n'
                else
                    printf 'NaiveProxy JSON 导出失败。请检查 VPS 源站 IP、TLS 域名、用户名和密码。不会回退到域名 server。\n'
                fi
                if [ -n "$copy_config" ]; then
                    printf 'Naive 单节点复制：每行 JSON 可独立粘贴到 Karing。\n'
                    printf '%s' "$copy_config" | jq -c '
                        . as $profile | .outbounds[] | select(.type == "naive") | . as $node |
                        $profile | .outbounds = [(.outbounds[0] | .outbounds = [$node.tag] | .default = $node.tag), $node, .outbounds[-1]]'
                else
                    jq -c . "$APP_DIR/naive-client.json"
                    if [ -s "$APP_DIR/naive-client-ipv6.json" ]; then jq -c . "$APP_DIR/naive-client-ipv6.json"; fi
                fi
                printf 'sing-box 客户端 JSON：%s/naive-client.json（TCP）\n' "$APP_DIR"
                printf 'sing-box 客户端 JSON：%s/naive-client-uot.json（TCP + UDP-over-TCP v2）\n' "$APP_DIR"
                if [ -f "$APP_DIR/naive-client-ipv6.json" ]; then
                    printf 'IPv6 源站：[%s]\nIPv6 客户端 JSON：%s/naive-client-ipv6.json（TCP）、%s/naive-client-ipv6-uot.json（TCP + UDP-over-TCP v2）\n' "$ORIGIN_IPV6" "$APP_DIR" "$APP_DIR"
                fi
                printf 'Naive 节点只提供 JSON：server 使用源站 IP，tls.server_name 使用证书域名；不再生成会把域名写入 server 的 naive+https URI。\n'
                printf '完整节点批量导入：sb-manager nodes copy；仅 Naive IP + SNI JSON：sb-manager nodes naive-copy。\n\n'
            else
                printf '[NaiveProxy] 未生成客户端配置：请设置实际源站 IPv4 / IPv6；不会回退到 TLS 域名或 Cloudflare 边缘 IP。\n\n'
            fi
        fi

        if [ "${ENABLE_TROJAN:-0}" = 0 ] && [ "$ENABLE_WS_TLS" = 0 ] && [ "$ENABLE_WS_ARGO" = 0 ] && [ "$ENABLE_SS2022" = 0 ] && [ "$ENABLE_ANYTLS" = 0 ] && [ "$ENABLE_VLESS_REALITY" = 0 ] && [ "$ENABLE_NAIVE" = 0 ] && [ "$ENABLE_ANYTLS_REALITY" = 0 ] && [ "$ENABLE_SNELL_V6" = 0 ] && [ "$ENABLE_TUIC" = 0 ]; then
            printf '没有启用任何协议。\n'
        fi
    } > "$nodes_tmp"
    chmod 0600 "$nodes_tmp"
    mv "$nodes_tmp" "$APP_DIR/nodes.txt"
    if [ "${1:-}" = with-subscriptions ]; then
        show_subscription_links
    fi
    if [ "$ENABLE_ANYTLS_REALITY" = 1 ]; then
        if write_anyreality_client_json; then
            printf 'AnyTLS + Reality 客户端配置片段：%s/anytls-reality-client.json\n' "$APP_DIR"
            [ -f "$APP_DIR/anytls-reality-client-ipv6.json" ] && printf 'AnyTLS + Reality IPv6 客户端配置片段：%s/anytls-reality-client-ipv6.json\n' "$APP_DIR"
        else warn 'AnyTLS + Reality 客户端 JSON 片段生成失败。'; fi
    else rm -f "$APP_DIR/anytls-reality-client.json" "$APP_DIR/anytls-reality-client-ipv6.json"; fi
    if [ "$ENABLE_NAIVE" = 1 ] && [ "$NAIVE_CLIENT_READY" = 1 ]; then
        printf 'NaiveProxy sing-box TCP 客户端配置：%s/naive-client.json\n' "$APP_DIR"
        printf 'NaiveProxy sing-box TCP + UDP-over-TCP 客户端配置：%s/naive-client-uot.json\n' "$APP_DIR"
        printf '注意：Naive JSON 含用户名和密码，请通过安全方式传到自己的客户端。\n'
    elif [ "$ENABLE_NAIVE" = 1 ]; then
        warn 'NaiveProxy 客户端 JSON 未生成；请设置真实源站 IP 后重新生成节点信息。'
    fi
    msg '================ 节点信息 ================'
    cat "$APP_DIR/nodes.txt"
    printf '节点文件：%s/nodes.txt\n' "$APP_DIR"
    printf '===========================================\n'
    if [ "${2:-}" = with-copy ]; then
        if [ -n "$copy_config" ]; then
            printf '\n批量导入 Karing / sing-box：复制下方从 { 到 } 的完整 JSON，配置含节点凭据。\n'
            printf '%s\n' "$copy_config"
        else
            warn '批量配置导出失败。请检查上方错误；订阅链接和节点信息仍可查看。'
        fi
    fi
}

check_protocol_listener() {
    check_function=$1
    check_label=$2
    check_port=$3
    if "$check_function" "$check_port"; then
        printf '[通过] %-24s %s/%s（sing-box）\n' "$check_label" "$check_port" "$([ "$check_function" = udp_listener_present ] && printf UDP || printf TCP)"
        return 0
    fi
    printf '[失败] %-24s %s/%s 未检测到 sing-box 监听\n' "$check_label" "$check_port" "$([ "$check_function" = udp_listener_present ] && printf UDP || printf TCP)" >&2
    return 1
}

check_installed_nodes() (
    check_failed=0
    printf '\n========== 已安装协议健康检查（只读） ==========\n'
    if "$SB_BIN" check -c "$CONFIG_FILE" >/dev/null 2>&1; then
        printf '[通过] sing-box 配置语法与结构检查\n'
    else
        printf '[失败] sing-box check -c %s\n' "$CONFIG_FILE" >&2
        check_failed=1
    fi

    if [ "$SERVICE_KIND" = systemd ]; then
        if systemctl is-active --quiet sing-box; then
            printf '[通过] sing-box 服务正在运行\n'
        else
            printf '[失败] sing-box systemd 服务未运行\n' >&2
            check_failed=1
        fi
    elif [ "$SERVICE_KIND" = openrc ]; then
        if rc-service sing-box status >/dev/null 2>&1; then
            printf '[通过] sing-box OpenRC 服务正在运行\n'
        else
            printf '[失败] sing-box OpenRC 服务未运行\n' >&2
            check_failed=1
        fi
    else
        printf '[失败] 未识别 systemd / OpenRC 服务管理器\n' >&2
        check_failed=1
    fi

    [ "$ENABLE_ANYTLS" = 0 ] || check_protocol_listener tcp_listener_present AnyTLS "$ANYTLS_PORT" || check_failed=1
    [ "${ENABLE_TROJAN:-0}" = 0 ] || check_protocol_listener tcp_listener_present Trojan "$TROJAN_PORT" || check_failed=1
    [ "$ENABLE_WS_TLS" = 0 ] || check_protocol_listener tcp_listener_present 'VLESS WS TLS' "$WS_PORT" || check_failed=1
    [ "$ENABLE_VLESS_REALITY" = 0 ] || check_protocol_listener tcp_listener_present 'VLESS Reality' "$REALITY_PORT" || check_failed=1
    [ "$ENABLE_NAIVE" = 0 ] || check_protocol_listener tcp_listener_present NaiveProxy "$NAIVE_PORT" || check_failed=1
    [ "$ENABLE_ANYTLS_REALITY" = 0 ] || check_protocol_listener tcp_listener_present 'AnyTLS + Reality' "$ANYREALITY_PORT" || check_failed=1
    if [ "$ENABLE_WS_ARGO" = 1 ]; then
        check_protocol_listener tcp_listener_present 'Argo loopback WS' "$ARGO_PORT" || check_failed=1
        if cloudflared_service_active; then
            if [ "$ARGO_MODE" = quick ]; then
                if checked_argo_host=$(argo_quick_hostname); then
                    printf '[通过] Cloudflare Quick Tunnel 已注册：%s\n' "$checked_argo_host"
                else
                    printf '[失败] Cloudflare Quick Tunnel 尚未注册；执行 sb-manager nodes refresh\n' >&2
                    check_failed=1
                fi
            elif grep -Fq 'Registered tunnel connection' "$CLOUDFLARED_RUNTIME/fixed.log" 2>/dev/null; then
                printf '[通过] Cloudflare 固定 Tunnel 已注册\n'
            else
                printf '[失败] Cloudflare 固定 Tunnel 尚未确认注册\n' >&2
                check_failed=1
            fi
        else
            printf '[失败] Cloudflare Tunnel 服务未运行\n' >&2
            check_failed=1
        fi
    fi
    if [ "$ENABLE_SS2022" = 1 ]; then
        check_protocol_listener tcp_listener_present 'Shadowsocks 2022 TCP' "$SS2022_PORT" || check_failed=1
        check_protocol_listener udp_listener_present 'Shadowsocks 2022 UDP' "$SS2022_PORT" || check_failed=1
    fi
    [ "$ENABLE_SNELL_V6" = 0 ] || check_protocol_listener tcp_listener_present 'Snell v6' "$SNELL_V6_PORT" || check_failed=1
    [ "$ENABLE_TUIC" = 0 ] || check_protocol_listener udp_listener_present 'TUIC v5' "$TUIC_PORT" || check_failed=1

    printf '\n'
    if [ "$check_failed" -eq 0 ]; then
        printf '%s\n' '结果：所有已安装协议的本机配置、服务和监听检查均通过。'
        printf '%s\n' '注意：本检查不等于从外部网络完成客户端握手或测速。'
        return 0
    fi
    printf '%s\n' '结果：发现一项或多项异常。请检查服务日志、防火墙 / 安全组 / NAT 端口映射。' >&2
    return 1
)

show_install_results() (
    subscription_ready=1
    setup_ip_subscriptions || subscription_ready=0
    if [ -n "${SB_INSTALL_RESULTS_FILE:-}" ]; then
        umask 077
        exec > "$SB_INSTALL_RESULTS_FILE" 2>&1
    fi
    if [ "$subscription_ready" = 1 ]; then
        show_nodes with-subscriptions
    else
        warn '订阅未能启用，节点已安装。请检查安装日志中的订阅错误，修复后执行
sb-manager subscription setup'
        show_nodes
    fi
)

overlay_install() {
    need_root
    msg '========== sing-box 覆盖安装（保留所选协议和现有凭据） =========='
    [ -s "$STATE_FILE" ] || err '找不到现有 manager.json，不能执行覆盖安装。'
    manager_state_is_valid || err '现有 manager.json 缺少已启用协议所需参数；为避免破坏原配置，停止覆盖安装。'

    selected_count=$((ENABLE_ANYTLS + ENABLE_WS_TLS + ENABLE_WS_ARGO + ENABLE_VLESS_REALITY + ENABLE_NAIVE + ENABLE_ANYTLS_REALITY + ENABLE_SS2022 + ENABLE_SNELL_V6 + ENABLE_TUIC + ${ENABLE_TROJAN:-0}))
    [ "$selected_count" -gt 0 ] || err '当前没有启用的协议。'
    derive_runtime_needs
    if [ "$NEED_CERT" = 1 ]; then
        [ -s "$CERT_FILE" ] && [ -s "$KEY_FILE" ] || err '现有 TLS 证书缺失；覆盖升级不会自动重新申请证书。'
        check_cert_pair "$CERT_FILE" "$KEY_FILE" "$TLS_DOMAIN" || err '现有 TLS 证书或私钥无效。'
        if [ "$CERT_MODE" = cloudflare ]; then
            [ -s "$CF_TOKEN_FILE" ] || err 'Cloudflare DNS API Token 文件缺失，停止覆盖升级。'
        fi
    fi
    if [ "$ENABLE_WS_ARGO" = 1 ] && [ "$ARGO_MODE" = fixed ]; then
        [ -s "$ARGO_TOKEN_FILE" ] || err 'Cloudflare Tunnel Token 文件缺失，停止覆盖升级。'
    fi
    web_previous_argo=$ENABLE_WS_ARGO
    apply_existing_install apply_overlay_config
}

apply_overlay_config() {
    install_dependencies_and_core
    web_sync_modified=1
    ensure_service_account
    enable_bbr
    if [ "$NEED_CERT" = 1 ]; then setup_reload_hook; fi
    create_service
    if [ "$ENABLE_WS_ARGO" = 1 ]; then
        web_argo_touched=1
        install_cloudflared
        create_cloudflared_service
    fi
    web_protocol_sync=1 argo_installing=$(argo_restart_needed) build_config || err '覆盖安装未能应用当前所选协议配置。'
    web_sync_modified=0
    if [ "$ENABLE_WS_ARGO" = 1 ]; then
        argo_connection_info
    fi
    msg '覆盖升级完成：保留原有已选协议、UUID、密码、密钥、端口和节点路径。'
    show_install_results
}

argo_restart_needed() {
    if [ "$ENABLE_WS_ARGO" = 0 ]; then
        printf 0
    elif [ "$ARGO_MODE" = quick ] && [ -n "${web_backup:-}" ] &&
        cmp -s "$web_backup/cloudflared-run" "$CLOUDFLARED_RUN" &&
        argo_quick_hostname >/dev/null; then
        printf 0
    else
        printf 1
    fi
}

add_pick_port() {
    add_requested=$1
    add_protocol=$2
    add_port_mode=$3
    add_reserved=$4
    add_history_key=${5:-}

    set -- $add_reserved
    if [ -n "$add_requested" ]; then
        add_requested=$(normalize_optional_port "$add_requested" "$add_protocol") ||
            err "$add_protocol 端口必须是 1024–65535 的整数。"
        if [ "${NODE_PORT_RANGE_ACTIVE:-0}" -eq 1 ] && { [ "$add_requested" -lt "${NODE_PORT_MIN:-10000}" ] || [ "$add_requested" -gt "${NODE_PORT_MAX:-65535}" ]; }; then
            err "$add_protocol 端口必须位于当前落地映射范围 ${NODE_PORT_MIN:-10000}-${NODE_PORT_MAX:-65535}。"
        fi
        if ! check_udp_port="$([ "$add_port_mode" = ss2022 ] || [ "$add_port_mode" = tuic ] && printf 1 || printf 0)" port_is_available "$add_requested" "$@"; then
            err "$add_protocol 端口 $add_requested 已被现有节点或其他进程占用；为避免修改旧节点，请选择其他端口。"
        fi
        printf '%s\n' "$add_requested"
        return 0
    fi

    if [ -n "$add_history_key" ] && [ "$PORT_HISTORY" != '{}' ] &&
       add_previous=$(remembered_port "$add_history_key" "$([ "$add_port_mode" = ss2022 ] || [ "$add_port_mode" = tuic ] && printf 1 || printf 0)" "$@"); then
        printf '%s\n' "$add_previous"
        return 0
    fi
    if [ "$add_port_mode" = ws-direct ]; then
        pick_random_ws_port "$@" || err '没有可用的 VLESS + WS 直连端口（2053、2083、2087、2096、8443）。'
    elif [ "$add_port_mode" = ss2022 ] || [ "$add_port_mode" = tuic ]; then
        check_udp_port=1 pick_random_range_port "${NODE_PORT_MIN:-10000}" "${NODE_PORT_MAX:-65535}" "$@" || err "无法为 $add_protocol 分配新的空闲 UDP 端口。"
    else
        pick_random_range_port "${NODE_PORT_MIN:-10000}" "${NODE_PORT_MAX:-65535}" "$@" || err "无法为 $add_protocol 分配新的空闲 TCP 端口。"
    fi
}

write_cf_credentials_for_add() {
    add_cf_value=$1
    add_zone_value=$2

    if [ -n "$add_cf_value" ]; then
        add_cf_tmp=$(umask 077; mktemp "${CF_TOKEN_FILE}.tmp.XXXXXX") || return 1
        if ! printf '%s' "$add_cf_value" > "$add_cf_tmp" ||
           ! chown root:root "$add_cf_tmp" || ! chmod 0600 "$add_cf_tmp" ||
           ! mv -f "$add_cf_tmp" "$CF_TOKEN_FILE"; then
            rm -f "$add_cf_tmp"
            return 1
        fi
    fi

    if [ -n "$add_zone_value" ]; then
        add_zone_tmp=$(umask 077; mktemp "${CF_ZONE_ID_FILE}.tmp.XXXXXX") || return 1
        if ! printf '%s' "$add_zone_value" > "$add_zone_tmp" ||
           ! chown root:root "$add_zone_tmp" || ! chmod 0600 "$add_zone_tmp" ||
           ! mv -f "$add_zone_tmp" "$CF_ZONE_ID_FILE"; then
            rm -f "$add_zone_tmp"
            return 1
        fi
    else
        rm -f "$CF_ZONE_ID_FILE"
    fi
    return 0
}

prepare_add_certificate() {
    CERT_FILE=${CERT_FILE:-$CERT_DIR/fullchain.pem}
    KEY_FILE=${KEY_FILE:-$CERT_DIR/privkey.pem}
    add_cert_valid=0

    if [ -n "$TLS_DOMAIN" ] &&
       check_cert_pair "$CERT_FILE" "$KEY_FILE" "$TLS_DOMAIN" >/dev/null 2>&1; then
        add_cert_valid=1
    fi

    if [ "$add_cert_valid" -eq 1 ] && { [ "$CERT_MODE" = none ] || [ -z "$CERT_MODE" ]; }; then
        CERT_MODE=manual
    fi

    if [ "$add_cert_valid" -eq 0 ]; then
        if [ "$add_old_need_cert" -eq 0 ]; then
            msg '当前安装没有可复用的有效源站 TLS 证书，需要为新节点配置证书。'
            ask_value '证书方式：1=Cloudflare DNS-01，2=HTTP-01，3=手动导入' '1'
            case "$REPLY" in
                1) CERT_MODE=cloudflare ;;
                2) CERT_MODE=standalone ;;
                3) CERT_MODE=manual ;;
                *) err '证书方式只能选择 1、2 或 3。' ;;
            esac
            if [ "$CERT_MODE" = cloudflare ]; then
                ask_value 'Cloudflare DNS 区域根域名（例如 mouwei.dpdns.org）' "$CF_ZONE_NAME"
                CF_ZONE_NAME=$(trim_value "$REPLY")
            else
                CF_ZONE_NAME=""
            fi
            ask_value 'TLS 证书域名（例如 hinet.mouwei.dpdns.org）' "$TLS_DOMAIN"
            TLS_DOMAIN=$(trim_value "$REPLY")
        else
            valid_cert_domain "$TLS_DOMAIN" ||
                err '现有 TLS 节点的证书域名无效；为保护现有节点，不允许在增量添加时擅自更换域名。'
            if [ "$CERT_MODE" = none ] || [ -z "$CERT_MODE" ]; then
                msg '现有 TLS 节点没有记录证书签发方式。'
                ask_value '请选择证书方式：1=Cloudflare DNS-01，2=HTTP-01，3=手动导入' '1'
                case "$REPLY" in
                    1) CERT_MODE=cloudflare ;;
                    2) CERT_MODE=standalone ;;
                    3) CERT_MODE=manual ;;
                    *) err '证书方式只能选择 1、2 或 3。' ;;
                esac
            fi
            if [ "$CERT_MODE" = cloudflare ] && [ -z "$CF_ZONE_NAME" ]; then
                ask_value 'Cloudflare DNS 区域根域名' ''
                CF_ZONE_NAME=$(trim_value "$REPLY")
            fi
        fi
    fi

    valid_cert_domain "$TLS_DOMAIN" || err 'TLS 证书域名无效；请输入你拥有或获准管理的域名。'

    case "$CERT_MODE" in
        cloudflare)
            if [ -z "$CF_ZONE_NAME" ]; then
                ask_value 'Cloudflare DNS 区域根域名' ''
                CF_ZONE_NAME=$(trim_value "$REPLY")
            fi
            valid_cert_domain "$CF_ZONE_NAME" || err 'Cloudflare 区域根域名格式无效。'
            domain_belongs_to_zone "$TLS_DOMAIN" "$CF_ZONE_NAME" ||
                err "TLS 证书域名 $TLS_DOMAIN 不属于 Cloudflare 区域 $CF_ZONE_NAME。"

            add_cf_existing=""
            [ ! -s "$CF_TOKEN_FILE" ] || add_cf_existing=$(cat "$CF_TOKEN_FILE")
            ask_secret 'Cloudflare DNS API Token（直接回车保留现有；不是 Tunnel Token）'
            add_cf_new=$(trim_value "$REPLY")
            if [ -z "$add_cf_new" ] && [ -z "$add_cf_existing" ]; then
                err 'Cloudflare DNS API Token 不能为空。'
            fi

            add_zone_existing=$(cat "$CF_ZONE_ID_FILE" 2>/dev/null || true)
            ask_value 'Cloudflare Zone ID（可留空自动识别）' "$add_zone_existing"
            add_zone_new=$(trim_value "$REPLY")
            if [ -n "$add_zone_new" ]; then
                case "$add_zone_new" in *[!A-Fa-f0-9]*) err 'Cloudflare Zone ID 必须是 32 位十六进制字符串。' ;; esac
                [ "${#add_zone_new}" -eq 32 ] || err 'Cloudflare Zone ID 必须是 32 位十六进制字符串。'
            fi

            setup_reload_hook
            install_acme ""

            add_cf_backup_dir=""
            add_cf_token_had_old=0
            add_cf_zone_had_old=0
            if [ -n "$add_cf_new" ] || [ "$add_zone_new" != "$add_zone_existing" ]; then
                add_cf_backup_dir=$(mktemp -d) || err '无法创建 Cloudflare 凭据备份目录。'
                if [ -s "$CF_TOKEN_FILE" ]; then
                    cp -p "$CF_TOKEN_FILE" "$add_cf_backup_dir/cloudflare.token" ||
                        { rm -rf "$add_cf_backup_dir"; err '无法备份原 DNS API Token；没有修改凭据。'; }
                    add_cf_token_had_old=1
                fi
                if [ -s "$CF_ZONE_ID_FILE" ]; then
                    cp -p "$CF_ZONE_ID_FILE" "$add_cf_backup_dir/cloudflare-zone-id" ||
                        { rm -rf "$add_cf_backup_dir"; err '无法备份原 Zone ID；没有修改凭据。'; }
                    add_cf_zone_had_old=1
                fi
                if ! write_cf_credentials_for_add "$add_cf_new" "$add_zone_new"; then
                    if [ "$add_cf_token_had_old" -eq 1 ]; then cp -p "$add_cf_backup_dir/cloudflare.token" "$CF_TOKEN_FILE"; else rm -f "$CF_TOKEN_FILE"; fi
                    if [ "$add_cf_zone_had_old" -eq 1 ]; then cp -p "$add_cf_backup_dir/cloudflare-zone-id" "$CF_ZONE_ID_FILE"; else rm -f "$CF_ZONE_ID_FILE"; fi
                    rm -rf "$add_cf_backup_dir"
                    err '无法安全保存 Cloudflare DNS API 凭据；已恢复原凭据。'
                fi
            fi

            add_cf_current=$(cat "$CF_TOKEN_FILE" 2>/dev/null || true)
            add_zone_current=$(cat "$CF_ZONE_ID_FILE" 2>/dev/null || true)
            if [ "$add_cert_valid" -eq 0 ] ||
               [ -n "$add_cf_new" ] ||
               [ "$add_zone_new" != "$add_zone_existing" ] ||
               ! acme_cf_credentials_match "$TLS_DOMAIN" "$add_cf_current" "$add_zone_current"; then
                add_cert_backup_dir=$(mktemp -d) || err '无法创建证书备份目录。'
                [ ! -s "$CERT_FILE" ] || cp -p "$CERT_FILE" "$add_cert_backup_dir/fullchain.pem" ||
                    { rm -rf "$add_cert_backup_dir"; err '无法备份现有证书；停止 DNS-01 更新。'; }
                [ ! -s "$KEY_FILE" ] || cp -p "$KEY_FILE" "$add_cert_backup_dir/privkey.pem" ||
                    { rm -rf "$add_cert_backup_dir"; err '无法备份现有私钥；停止 DNS-01 更新。'; }
                if ! issue_cloudflare_cert "$TLS_DOMAIN"; then
                    if [ -s "$add_cert_backup_dir/fullchain.pem" ]; then cp -p "$add_cert_backup_dir/fullchain.pem" "$CERT_FILE"; fi
                    if [ -s "$add_cert_backup_dir/privkey.pem" ]; then cp -p "$add_cert_backup_dir/privkey.pem" "$KEY_FILE"; fi
                    chown root:sing-box "$CERT_FILE" "$KEY_FILE" 2>/dev/null || true
                    chmod 0644 "$CERT_FILE" 2>/dev/null || true
                    chmod 0640 "$KEY_FILE" 2>/dev/null || true
                    if [ -n "$add_cf_backup_dir" ]; then
                        if [ "$add_cf_token_had_old" -eq 1 ]; then cp -p "$add_cf_backup_dir/cloudflare.token" "$CF_TOKEN_FILE"; else rm -f "$CF_TOKEN_FILE"; fi
                        if [ "$add_cf_zone_had_old" -eq 1 ]; then cp -p "$add_cf_backup_dir/cloudflare-zone-id" "$CF_ZONE_ID_FILE"; else rm -f "$CF_ZONE_ID_FILE"; fi
                        rm -rf "$add_cf_backup_dir"
                    fi
                    rm -rf "$add_cert_backup_dir"
                    err 'Cloudflare DNS-01 证书处理失败。请检查 DNS API Token 的 Zone:DNS:Edit 权限、Zone ID、DNS 托管状态及 ACME 日志。'
                fi
                rm -rf "$add_cert_backup_dir"
            fi
            [ -z "$add_cf_backup_dir" ] || rm -rf "$add_cf_backup_dir"
            ;;
        standalone)
            if [ "$add_cert_valid" -eq 0 ]; then
                setup_reload_hook
                issue_http_cert "$TLS_DOMAIN" ||
                    err 'HTTP-01 证书申请失败；请确认域名解析到 VPS 且公网 TCP 80 可访问。'
            fi
            ;;
        manual)
            if [ "$add_cert_valid" -eq 0 ]; then
                setup_reload_hook
                install_manual_cert "$TLS_DOMAIN"
            fi
            ;;
        *)
            err '当前证书签发方式无效，请重新选择 Cloudflare DNS-01、HTTP-01 或手动导入。'
            ;;
    esac

    check_cert_pair "$CERT_FILE" "$KEY_FILE" "$TLS_DOMAIN" ||
        err '新节点使用的 TLS 证书校验失败；没有继续修改 sing-box 配置。'
}

select_protocols() (
    protocol_filter=$1
    shift
    set -f
    protocol_status="$ENABLE_ANYTLS $ENABLE_WS_TLS $ENABLE_VLESS_REALITY $ENABLE_NAIVE $ENABLE_ANYTLS_REALITY $ENABLE_WS_ARGO $ENABLE_SS2022 $ENABLE_SNELL_V6 ${ENABLE_TROJAN:-0} $ENABLE_TUIC"
    protocol_labels='AnyTLS|VLESS WS TLS 直连|VLESS + Reality|NaiveProxy|AnyTLS + Reality|VLESS WS TLS Argo|Shadowsocks 2022|Snell v6|Trojan|TUIC v5'
    protocol_available=''
    protocol_number=0
    for protocol_enabled in $protocol_status; do
        protocol_number=$((protocol_number + 1))
        protocol_label=${protocol_labels%%|*}
        protocol_labels=${protocol_labels#*|}
        if [ "$protocol_enabled" = "$protocol_filter" ]; then
            protocol_available="$protocol_available $protocol_number"
            [ "$#" -ne 0 ] || printf '%s. %s\n' "$protocol_number" "$protocol_label" >&2
        fi
    done
    if [ -z "$protocol_available" ]; then
        [ "$#" -ne 0 ] || { msg '没有可选协议。' >&2; return 0; }
    fi
    if [ "$#" -eq 0 ]; then
        printf '输入编号（空格、逗号或分号分隔），0 返回：' >&2
        IFS= read -r protocol_input || return 0
    else
        protocol_input=$*
    fi
    protocol_input=$(printf '%s' "$protocol_input" | tr ',;' '  ')
    set -- $protocol_input
    [ "$#" -gt 0 ] && [ "$*" != 0 ] || return 0
    protocol_selected=''
    for protocol_number do
        case "$protocol_available " in
            *" $protocol_number "*) ;;
            *) warn "编号 $protocol_number 不在本次可选协议中。"; return 1 ;;
        esac
        case "$protocol_selected " in
            *" $protocol_number "*) ;;
            *) protocol_selected="$protocol_selected $protocol_number" ;;
        esac
    done
    printf '%s\n' "${protocol_selected# }"
)

add_missing_protocols() (
    set -e
    need_root
    [ -s "$STATE_FILE" ] || err '找不到现有 manager.json；请先完成首次安装。'
    manager_state_is_valid || err '现有 manager.json 无效；为避免覆盖或丢失节点凭据，停止增量添加。'

    load_state
    derive_runtime_needs

    add_old_anytls=$ENABLE_ANYTLS
    add_old_ws=$ENABLE_WS_TLS
    add_old_reality=$ENABLE_VLESS_REALITY
    add_old_naive=$ENABLE_NAIVE
    add_old_anyreality=$ENABLE_ANYTLS_REALITY
    add_old_need_cert=$NEED_CERT
    add_old_need_origin=$NEED_ORIGIN
    add_old_anytls_port=$ANYTLS_PORT
    add_old_ws_port=$WS_PORT
    add_old_reality_port=$REALITY_PORT
    add_old_naive_port=$NAIVE_PORT
    add_old_snell_v6=$ENABLE_SNELL_V6
    add_old_snell_v6_port=$SNELL_V6_PORT
    add_old_tuic=$ENABLE_TUIC
    add_old_tuic_port=$TUIC_PORT
    add_old_anyreality_port=$ANYREALITY_PORT
    add_old_argo=$ENABLE_WS_ARGO
    capture_web_state

    add_anytls=0
    add_argo=0
    add_ss2022=0
    add_ws=0
    add_reality=0
    add_naive=0
    add_anyreality=0
    add_trojan=0
    add_snell_v6=0
    add_tuic=0

    msg '========== 增量添加 sing-box 节点 =========='
    msg '只会添加尚未部署的协议；现有节点的密码、UUID、密钥、端口和 WS 路径不会重新生成。'
    printf '当前状态：AnyTLS=%s，直连 WS=%s，VLESS Reality=%s，NaiveProxy=%s，AnyTLS Reality=%s\n' \
        "$([ "$ENABLE_ANYTLS" = 1 ] && printf 已安装 || printf 未安装)" \
        "$([ "$ENABLE_WS_TLS" = 1 ] && printf 已安装 || printf 未安装)" \
        "$([ "$ENABLE_VLESS_REALITY" = 1 ] && printf 已安装 || printf 未安装)" \
        "$([ "$ENABLE_NAIVE" = 1 ] && printf 已安装 || printf 未安装)" \
        "$([ "$ENABLE_ANYTLS_REALITY" = 1 ] && printf 已安装 || printf 未安装)"

    printf 'Argo WS：%s；Shadowsocks 2022：%s；Snell v6：%s\n' \
        "$([ "$ENABLE_WS_ARGO" = 1 ] && printf 已安装 || printf 未安装)" \
        "$([ "$ENABLE_SS2022" = 1 ] && printf 已安装 || printf 未安装)" \
        "$([ "$ENABLE_SNELL_V6" = 1 ] && printf 已安装 || printf 未安装)"

    add_selection=$(select_protocols 0 "$@") || return 1
    [ -n "$add_selection" ] || return 0
    for add_choice in $add_selection; do
        case "$add_choice" in
            1) add_anytls=1; ENABLE_ANYTLS=1 ;;
            2) add_ws=1; ENABLE_WS_TLS=1 ;;
            3) add_reality=1; ENABLE_VLESS_REALITY=1 ;;
            4) add_naive=1; ENABLE_NAIVE=1 ;;
            5) add_anyreality=1; ENABLE_ANYTLS_REALITY=1 ;;
            6) add_argo=1; ENABLE_WS_ARGO=1 ;;
            7) add_ss2022=1; ENABLE_SS2022=1 ;;
            9) add_trojan=1; ENABLE_TROJAN=1 ;;
            8) add_snell_v6=1; ENABLE_SNELL_V6=1 ;;
            10) add_tuic=1; ENABLE_TUIC=1 ;;
        esac
    done

    [ "$add_argo" -eq 0 ] || ask_argo_install_fields
    if [ "$add_ws" -eq 1 ]; then
        ask_value '直连客户端连接地址 / 优选 IP（留空使用证书域名）' ''
        WS_SERVER=$(trim_value "$REPLY")
    fi

    derive_runtime_needs

    if [ "$add_reality" -eq 1 ] || [ "$add_anyreality" -eq 1 ]; then
        if [ "$add_old_reality" = 0 ] && [ "$add_old_anyreality" = 0 ]; then
            ask_value 'Reality SNI / 握手目标域名' "${REALITY_SNI:-www.bing.com}"
            REALITY_SNI=$(trim_value "$REPLY")
        fi
        valid_domain "$REALITY_SNI" || err 'Reality SNI 必须是有效域名。'
    fi

    if [ "$NEED_ORIGIN" = 1 ] && { [ "$add_old_need_origin" -eq 0 ] ||
       { [ "$add_naive" -eq 1 ] && ! naive_client_server_address >/dev/null; }; }; then
        msg '新节点需要源站公网地址。留空时脚本会尝试通过 IPv4 / IPv6 外部检测服务自动识别。'
        [ "$ENABLE_NAIVE" != 1 ] || msg 'NaiveProxy 客户端配置要求数值型源站 IP；若自动检测不到，请填写 VPS 实际公网 IPv4 / IPv6。'
        ask_value '源站 IPv4 / 域名（留空自动检测）' "$ORIGIN_ADDR"
        ORIGIN_ADDR=$(trim_value "$REPLY")
        ask_value '源站 IPv6（留空自动检测）' "$ORIGIN_IPV6"
        ORIGIN_IPV6=$(trim_value "$REPLY")
    fi

    web_previous_argo=$add_old_argo
    apply_existing_install apply_added_protocols
)

apply_added_protocols() {
    install_dependencies_and_core || err '新增协议所需的系统依赖安装失败。'
    web_sync_modified=1
    ensure_service_account || err '无法准备 sing-box 服务账户。'
    enable_bbr
    SB_BIN=$(resolve_sing_box_binary 2>/dev/null || printf '%s' "$SB_BIN")
    [ -x "$SB_BIN" ] || err '找不到可执行的 sing-box。'
    if [ "$NEED_CERT" = 1 ]; then
        prepare_add_certificate
        resolve_install_domains
        setup_reload_hook
    else
        resolve_install_domains
    fi

    if [ "$add_ws" -eq 1 ]; then
        ask_value 'VLESS + WS HTTP Host（默认使用 TLS 证书域名）' "$TLS_DOMAIN"
        WS_HOST=$(trim_value "$REPLY")
        valid_domain "$WS_HOST" || err 'VLESS + WS HTTP Host 格式无效。'
        [ -n "$WS_SERVER" ] || WS_SERVER=$TLS_DOMAIN
    fi

    resolve_install_addresses

    add_reserved_ports="${TROJAN_PORT:-} $ARGO_PORT $SS2022_PORT $SNELL_V6_PORT $TUIC_PORT"
    [ "$add_old_anytls" = 0 ] || add_reserved_ports="$add_reserved_ports $add_old_anytls_port"
    [ "$add_old_ws" = 0 ] || add_reserved_ports="$add_reserved_ports $add_old_ws_port"
    [ "$add_old_reality" = 0 ] || add_reserved_ports="$add_reserved_ports $add_old_reality_port"
    [ "$add_old_naive" = 0 ] || add_reserved_ports="$add_reserved_ports $add_old_naive_port"
    [ "$add_old_anyreality" = 0 ] || add_reserved_ports="$add_reserved_ports $add_old_anyreality_port"

    if [ "${add_trojan:-0}" -eq 1 ]; then
        ask_value '新增 Trojan TCP 端口（留空自动分配）' ''
        TROJAN_PORT=$(add_pick_port "$(trim_value "$REPLY")" Trojan tcp "$add_reserved_ports" trojan)
        add_reserved_ports="$add_reserved_ports $TROJAN_PORT"
    fi
    if [ "$add_anytls" -eq 1 ]; then
        ask_value '新增 AnyTLS TCP 端口（留空自动分配）' ''
        ANYTLS_PORT=$(add_pick_port "$(trim_value "$REPLY")" 'AnyTLS' tcp "$add_reserved_ports" anytls)
        add_reserved_ports="$add_reserved_ports $ANYTLS_PORT"
    fi
    if [ "$add_ws" -eq 1 ]; then
        ask_value '新增 VLESS + WS 直连 TCP 端口（留空自动分配）' ''
        WS_PORT=$(add_pick_port "$(trim_value "$REPLY")" 'VLESS + WS 直连' ws-direct "$add_reserved_ports" ws_tls)
        add_reserved_ports="$add_reserved_ports $WS_PORT"
    fi
    if [ "$add_argo" -eq 1 ]; then
        ask_value '新增 Argo 本机 WS 端口（留空自动分配）' ''
        ARGO_PORT=$(add_pick_port "$(trim_value "$REPLY")" 'VLESS + WS Argo' argo "$add_reserved_ports" ws_argo)
        add_reserved_ports="$add_reserved_ports $ARGO_PORT"
    fi
    if [ "$add_reality" -eq 1 ]; then
        ask_value '新增 VLESS Reality TCP 端口（留空自动分配）' ''
        REALITY_PORT=$(add_pick_port "$(trim_value "$REPLY")" 'VLESS Reality' tcp "$add_reserved_ports" vless_reality)
        add_reserved_ports="$add_reserved_ports $REALITY_PORT"
    fi
    if [ "$add_naive" -eq 1 ]; then
        ask_value '新增 NaiveProxy TCP 端口（留空自动分配）' ''
        NAIVE_PORT=$(add_pick_port "$(trim_value "$REPLY")" 'NaiveProxy' tcp "$add_reserved_ports" naive)
        add_reserved_ports="$add_reserved_ports $NAIVE_PORT"
    fi
    if [ "$add_anyreality" -eq 1 ]; then
        ask_value '新增 AnyTLS + Reality TCP 端口（留空自动分配）' ''
        ANYREALITY_PORT=$(add_pick_port "$(trim_value "$REPLY")" 'AnyTLS + Reality' tcp "$add_reserved_ports" anytls_reality)
        add_reserved_ports="$add_reserved_ports $ANYREALITY_PORT"
    fi

    if [ "$add_ss2022" -eq 1 ]; then
        ask_value '新增 Shadowsocks 2022 TCP/UDP 端口（留空自动分配）' ''
        SS2022_PORT=$(add_pick_port "$(trim_value "$REPLY")" 'Shadowsocks 2022' ss2022 "$add_reserved_ports" ss2022)
        add_reserved_ports="$add_reserved_ports $SS2022_PORT"
    fi
    if [ "$add_snell_v6" -eq 1 ]; then
        ask_value '新增 Snell v6 TCP 端口（留空自动分配）' ''
        SNELL_V6_PORT=$(add_pick_port "$(trim_value "$REPLY")" 'Snell v6' tcp "$add_reserved_ports" snell_v6)
        add_reserved_ports="$add_reserved_ports $SNELL_V6_PORT"
        ask_value 'Snell v6 流量整形模式（default/unshaped）' 'default'
        SNELL_V6_MODE=$(trim_value "$REPLY")
        case "$SNELL_V6_MODE" in default|unshaped) ;; *) err 'Snell v6 模式只允许 default 或 unshaped。' ;; esac
    fi
    if [ "$add_tuic" -eq 1 ]; then
        ask_value '新增 TUIC v5 UDP 端口（留空自动分配）' ''
        TUIC_PORT=$(add_pick_port "$(trim_value "$REPLY")" 'TUIC v5' tuic "$add_reserved_ports" tuic)
        add_reserved_ports="$add_reserved_ports $TUIC_PORT"
        ask_value 'TUIC 拥塞控制（bbr/cubic/new_reno）' 'bbr'
        TUIC_CONGESTION_CONTROL=$(trim_value "$REPLY")
        case "$TUIC_CONGESTION_CONTROL" in bbr|cubic|new_reno) ;; *) err 'TUIC 拥塞控制只允许 bbr、cubic 或 new_reno。' ;; esac
    fi
    generate_install_credentials

    if [ "$add_argo" -eq 1 ]; then
        web_argo_touched=1
        install_cloudflared
        if [ "$ARGO_MODE" = fixed ]; then
            write_argo_token_file "$ARGO_TOKEN" || err '无法安全保存 Cloudflare Tunnel Token。'
        fi
    fi

    create_service
    [ "$add_argo" -eq 0 ] || create_cloudflared_service
    web_protocol_sync=1 argo_installing=$add_argo build_config || err '新增协议未能通过配置检查或启动检查。'

    if [ "$add_argo" -eq 1 ]; then
        [ "$ARGO_MODE" = fixed ] || rm -f "$ARGO_TOKEN_FILE"
        argo_connection_info
    fi
    web_sync_modified=0

    msg '增量添加完成。旧节点参数保持不变；以下为当前全部已安装节点：'
    show_install_results
    msg '新增协议需要在防火墙 / NAT 服务商开放或映射的 TCP 端口：'
    [ "$add_anytls" -eq 0 ] || printf '  AnyTLS：%s/tcp\n' "$ANYTLS_PORT"
    [ "$add_reality" -eq 0 ] || printf '  VLESS Reality：%s/tcp\n' "$REALITY_PORT"
    [ "$add_naive" -eq 0 ] || printf '  NaiveProxy：%s/tcp\n' "$NAIVE_PORT"
    [ "$add_anyreality" -eq 0 ] || printf '  AnyTLS + Reality：%s/tcp\n' "$ANYREALITY_PORT"
    [ "$add_ss2022" -eq 0 ] || printf '  Shadowsocks 2022：%s/tcp + udp\n' "$SS2022_PORT"
    [ "$add_ws" -eq 0 ] || printf '  VLESS + WS 直连：%s/tcp\n' "$WS_PORT"
    [ "$add_argo" -eq 0 ] || msg 'VLESS + WS Argo 客户端公网端口为 443；本机 WS 端口不需要 NAT 入站映射。'
    [ "$add_snell_v6" -eq 0 ] || printf '  Snell v6：%s/tcp\n' "$SNELL_V6_PORT"
    [ "$add_tuic" -eq 0 ] || printf '  TUIC v5：%s/udp\n' "$TUIC_PORT"
}

ask_argo_install_fields() {
    ask_value 'Argo 隧道类型（1 固定，2 临时）' '2'
    case "$REPLY" in
        1) ARGO_MODE=fixed ;;
        2) ARGO_MODE=quick; ARGO_HOST=""; ARGO_SERVER=""; ARGO_TUNNEL_NAME=""; ARGO_TOKEN=""; return 0 ;;
        *) err '请选择 1（固定）或 2（临时）。' ;;
    esac
    ask_value 'Cloudflare Tunnel Public Hostname（例如 tunnel.example.com）' ''
    ARGO_HOST=$(trim_value "$REPLY")
    ask_value 'Tunnel 备注名（可选）' ''
    ARGO_TUNNEL_NAME=$(trim_value "$REPLY")
    ask_secret 'Cloudflare Tunnel Token（粘贴完整 eyJ... Token；不是 DNS API Token）'
    ARGO_TOKEN=$(trim_value "$REPLY")
    valid_argo_token "$ARGO_TOKEN" || err 'Cloudflare Tunnel Token 格式无效。'
    ask_value 'Argo 客户端连接地址 / 优选 IP（留空使用 Public Hostname）' "$ARGO_HOST"
    ARGO_SERVER=$(trim_value "$REPLY")
}

install_wizard() {
    need_root
    ORIGIN_ADDR=""; ORIGIN_IPV6=""; WS_SERVER=""; WS_HOST=""; NODE_IP_MODE=dual
    ENABLE_ANYTLS=0; ENABLE_WS_TLS=0; ENABLE_WS_ARGO=0; ENABLE_SS2022=0; ENABLE_VLESS_REALITY=0; ENABLE_NAIVE=0; ENABLE_ANYTLS_REALITY=0; ENABLE_SNELL_V6=0; ENABLE_TUIC=0; SNELL_V6_MODE=default; TUIC_CONGESTION_CONTROL=bbr
    msg '========== sing-box 选择性安装向导 =========='
    ask_value '安装普通 AnyTLS？(y/N)' 'n'; case "$REPLY" in y|Y|yes|YES) ENABLE_ANYTLS=1 ;; esac
    ask_value '安装 Trojan？(y/N)' 'n'; case "$REPLY" in y|Y|yes|YES) ENABLE_TROJAN=1 ;; *) ENABLE_TROJAN=0 ;; esac
    ask_value '安装 VLESS + WS + TLS 直连？(y/N)' 'n'; case "$REPLY" in y|Y|yes|YES) ENABLE_WS_TLS=1 ;; esac
    ask_value '安装 VLESS + WS + TLS Argo？(Y/n)' 'y'; case "$REPLY" in y|Y|yes|YES) ENABLE_WS_ARGO=1 ;; esac
    ask_value '安装 VLESS + Reality？(y/N)' 'n'; case "$REPLY" in y|Y|yes|YES) ENABLE_VLESS_REALITY=1 ;; esac
    ask_value '安装 NaiveProxy？(y/N)' 'n'; case "$REPLY" in y|Y|yes|YES) ENABLE_NAIVE=1 ;; esac
    ask_value '安装 Shadowsocks 2022？(y/N)' 'n'; case "$REPLY" in y|Y|yes|YES) ENABLE_SS2022=1 ;; esac
    ask_value '安装 AnyTLS + Reality？(y/N)' 'n'; case "$REPLY" in y|Y|yes|YES) ENABLE_ANYTLS_REALITY=1 ;; esac
    ask_value '安装 Snell v6？(y/N)' 'n'; case "$REPLY" in y|Y|yes|YES) ENABLE_SNELL_V6=1 ;; esac
    ask_value '安装 TUIC v5？(y/N)' 'n'; case "$REPLY" in y|Y|yes|YES) ENABLE_TUIC=1 ;; esac
    if [ "$ENABLE_TUIC" = 1 ]; then
        ask_value 'TUIC 拥塞控制（bbr/cubic/new_reno）' 'bbr'
        TUIC_CONGESTION_CONTROL=$(trim_value "$REPLY")
        case "$TUIC_CONGESTION_CONTROL" in bbr|cubic|new_reno) ;; *) err 'TUIC 拥塞控制只允许 bbr、cubic 或 new_reno。' ;; esac
    fi
    if [ "$ENABLE_SNELL_V6" = 1 ]; then
        ask_value 'Snell v6 流量整形模式（default/unshaped）' 'default'
        SNELL_V6_MODE=$(trim_value "$REPLY")
        case "$SNELL_V6_MODE" in default|unshaped) ;; *) err 'Snell v6 模式只允许 default 或 unshaped。' ;; esac
    fi
    selected_count=$((ENABLE_ANYTLS + ENABLE_WS_TLS + ENABLE_WS_ARGO + ENABLE_VLESS_REALITY + ENABLE_NAIVE + ENABLE_ANYTLS_REALITY + ENABLE_SS2022 + ENABLE_SNELL_V6 + ENABLE_TUIC + ${ENABLE_TROJAN:-0}))
    [ "$selected_count" -gt 0 ] || err '至少选择一种协议。'

    ARGO_HOST=""; ARGO_TUNNEL_NAME=""; ARGO_TOKEN=""; ARGO_SERVER=""
    [ "$ENABLE_WS_ARGO" = 0 ] || ask_argo_install_fields

    derive_runtime_needs
    if [ "$NEED_CERT" = 1 ]; then
        msg '所选协议需要 TLS 证书。证书方式：1=Cloudflare DNS-01，2=HTTP-01，3=手动导入。'
        ask_value '请选择证书方式（1/2/3）' '1'
        case "$REPLY" in 1) CERT_MODE=cloudflare ;; 2) CERT_MODE=standalone ;; 3) CERT_MODE=manual ;; *) err '证书方式只能选择 1、2 或 3。' ;; esac
        if [ "$CERT_MODE" = cloudflare ]; then
            ask_value 'Cloudflare DNS 区域根域名（例如 example.com）' ''
            CF_ZONE_NAME=$(trim_value "$REPLY")
            ask_value 'TLS 证书域名（例如 node.example.com）' "$CF_ZONE_NAME"
            TLS_DOMAIN=$(trim_value "$REPLY")
            ask_secret 'Cloudflare DNS API Token（Zone:DNS:Edit）'
            cf_token=$(trim_value "$REPLY")
            ask_value '证书账户邮箱（可留空）' ''; cert_email=$(trim_value "$REPLY")
            ask_value 'Cloudflare Zone ID（可选）' ''; zone_id=$(trim_value "$REPLY")
        else
            CF_ZONE_NAME=""
            ask_value 'TLS 证书域名（例如 node.example.com）' ''
            TLS_DOMAIN=$(trim_value "$REPLY")
            if [ "$CERT_MODE" = manual ]; then
                msg '稍后会要求输入现有证书链和私钥文件路径。'
            fi
        fi
    else
        CERT_MODE=none; TLS_DOMAIN=""; CF_ZONE_NAME=""; cf_token=""; cert_email=""; zone_id=""
    fi

    if [ "$ENABLE_WS_TLS" = 1 ]; then
        ask_value 'WS 客户端连接地址/优选 IP（可留空使用 TLS 域名）' "$TLS_DOMAIN"
        WS_SERVER=$(trim_value "$REPLY")
    fi
    if [ "$ENABLE_VLESS_REALITY" = 1 ] || [ "$ENABLE_ANYTLS_REALITY" = 1 ]; then
        ask_value 'Reality SNI / 握手目标域名' 'www.bing.com'
        REALITY_SNI=$(trim_value "$REPLY")
    else REALITY_SNI=""; fi
    ask_value '节点前缀（支持中文；可留空）' ''
    NODE_PREFIX=$(trim_value "$REPLY")
    ask_ports
    install_from_config
}

resolve_install_domains() {
    if [ "$NEED_CERT" = 1 ]; then
        case "$CERT_MODE" in
            cloudflare)
                valid_cert_domain "$CF_ZONE_NAME" || err '请输入有效的 Cloudflare DNS 区域根域名。'
                TLS_DOMAIN=${TLS_DOMAIN:-$CF_ZONE_NAME}
                valid_cert_domain "$TLS_DOMAIN" || err '请输入有效的 TLS 证书域名。'
                domain_belongs_to_zone "$TLS_DOMAIN" "$CF_ZONE_NAME" || err "TLS 证书域名 $TLS_DOMAIN 必须属于 Cloudflare 区域 $CF_ZONE_NAME。"
                ;;
            standalone|manual) valid_cert_domain "$TLS_DOMAIN" || err '请输入有效的 TLS 证书域名。' ;;
            *) err '所选协议需要 TLS 证书，但证书方式无效。' ;;
        esac
    else
        TLS_DOMAIN=""
        WS_HOST=""
    fi

    if [ "$ENABLE_WS_ARGO" = 1 ] && [ "$ARGO_MODE" = fixed ]; then
        valid_cert_domain "$ARGO_HOST" || err '请输入有效且已接入 Cloudflare 的 Argo 公网主机名。'
        ARGO_SERVER=${ARGO_SERVER:-$ARGO_HOST}
        ARGO_TUNNEL_NAME=$(normalize_tunnel_name "$ARGO_TUNNEL_NAME")
    else ARGO_SERVER=""; fi
    if [ "$ENABLE_WS_TLS" = 1 ]; then
        WS_SERVER=${WS_SERVER:-$TLS_DOMAIN}
        WS_HOST=${WS_HOST:-$TLS_DOMAIN}
        valid_domain "$WS_HOST" || err 'WS HTTP Host 必须是有效域名。'
        if [ "$ENABLE_WS_ARGO" = 1 ] && [ "$(printf '%s' "$ARGO_HOST" | tr '[:upper:]' '[:lower:]')" = "$(printf '%s' "$WS_HOST" | tr '[:upper:]' '[:lower:]')" ]; then
            warn '两条线路使用相同的 WS Host；若均通过 DNS 访问，请为直连和 Argo 分别配置不同的主机名。'
        fi
    else
        WS_SERVER=""; WS_HOST=""
    fi
}

native_route_source() {
    case "$1" in
        4) route_probe=1.1.1.1 ;;
        6) route_probe=2606:4700:4700::1111 ;;
    esac
    ip "-$1" route get "$route_probe" 2>/dev/null |
        awk '$1 !~ /^(local|unreachable|blackhole|prohibit)$/ {
            for (i=1; i<NF; i++) if ($i=="src") { print $(i+1); exit }
        }'
}

detect_origin_ip() {
    # A locally assigned public address can be advertised for ingress. The IP
    # observed by a remote HTTPS probe may belong to a shared NAT gateway.
    ip "-$1" -o addr show scope global 2>/dev/null |
        awk -v family="$1" -v preferred="$2" '
          $0 !~ /(^| )(tentative|dadfailed|deprecated|temporary)( |$)/ {
            split($4,parts,"/"); addr=parts[1]
            if (family==4) {
              split(addr,a,".")
              if (a[1]==0 || a[1]==10 || a[1]==127 || a[1]>=224 ||
                  (a[1]==100 && a[2]>=64 && a[2]<=127) ||
                  (a[1]==169 && a[2]==254) || (a[1]==172 && a[2]>=16 && a[2]<=31) ||
                  (a[1]==192 && (a[2]==168 || (a[2]==0 && (a[3]==0 || a[3]==2)))) ||
                  (a[1]==198 && (a[2]==18 || a[2]==19 || (a[2]==51 && a[3]==100))) ||
                  (a[1]==203 && a[2]==0 && a[3]==113)) next
            } else if (tolower(addr) !~ /^[23][0-9a-f]*:/ || tolower(addr) ~ /^(2001:0?db8:|3fff:)/) next
            if (addr==preferred) { chosen=addr; exit }
            if (chosen=="") chosen=addr
          }
          END { if (chosen!="") print chosen }'
}

detect_nat64_public_ipv4() {
    # Force IPv6 to an IPv4-only hostname. A returned IPv4 literal means
    # DNS64 synthesis + NAT64 translation worked for this outbound request.
    # This is an egress diagnostic only and must never be used as an inbound
    # source/listener address.
    for nat64_test_url in \
        'https://ipv4.icanhazip.com/' \
        'https://v4.ident.me/'; do
        nat64_test_ip=$(curl -6 --noproxy '*' -fsS --connect-timeout 5 --max-time 10 "$nat64_test_url" 2>/dev/null |
            tr -d ' \r\n\t') || nat64_test_ip=""
        if valid_ipv4_address "$nat64_test_ip"; then
            printf '%s\n' "$nat64_test_ip"
            return 0
        fi
    done
    return 1
}

resolve_install_addresses() {
    native_v4=$(native_route_source 4)
    native_v6=$(native_route_source 6)
    if [ "$NEED_ORIGIN" = 1 ] || [ "$ENABLE_WS_TLS" = 1 ]; then
        if [ -z "$ORIGIN_ADDR" ] && [ -n "$native_v4" ]; then ORIGIN_ADDR=$(detect_origin_ip 4 "$native_v4"); fi
        if [ -z "$ORIGIN_IPV6" ] && [ -n "$native_v6" ]; then ORIGIN_IPV6=$(detect_origin_ip 6 "$native_v6"); fi
    else
        ORIGIN_ADDR=""
        ORIGIN_IPV6=""
    fi
    [ "$ORIGIN_ADDR" = "-" ] && ORIGIN_ADDR=""
    [ "$ORIGIN_IPV6" = "-" ] && ORIGIN_IPV6=""
    if [ -n "$ORIGIN_ADDR" ]; then valid_main_address "$ORIGIN_ADDR" || err '源站主地址必须是 IPv4 地址或域名。'; fi
    if [ -n "$ORIGIN_IPV6" ]; then valid_ipv6_literal "$ORIGIN_IPV6" || err '源站 IPv6 地址格式不正确。'; fi

    usable_v4=$native_v4; usable_v6=$native_v6
    if [ "$NEED_ORIGIN" = 1 ]; then
        [ -n "$ORIGIN_ADDR" ] || usable_v4=""
        [ -n "$ORIGIN_IPV6" ] || usable_v6=""
    fi
    case "$NODE_IP_MODE" in
        dual)
            if [ "${WEB_REQUIRE_DUAL_STACK:-0}" = 1 ]; then
                [ "$NEED_ORIGIN" = 1 ] || [ "$ENABLE_WS_TLS" = 1 ] ||
                    err 'IPv4 + IPv6 需要至少一个直连协议。仅使用 Argo 时，请选自动检测。'
                ORIGIN_ADDR=$(node_ip_origin 4 "$ORIGIN_ADDR" </dev/null) ||
                    err 'IPv4 + IPv6 未应用：请补齐 IPv4 公网入口和原生 IPv4 路由。'
                ORIGIN_IPV6=$(node_ip_origin 6 "$ORIGIN_IPV6" </dev/null) ||
                    err 'IPv4 + IPv6 未应用：请补齐 IPv6 公网入口和原生 IPv6 路由。'
                if [ "$ENABLE_WS_TLS" = 1 ]; then WS_USE_ORIGINS=1; fi
                msg 'IPv4 / IPv6 双栈条件满足，将生成两种地址族的直连节点。'
            # Without an explicit dual-stack request, the legacy mode is automatic.
            elif [ -n "$usable_v4" ] && [ -n "$usable_v6" ]; then
                NODE_IP_MODE=dual
                msg 'IPv4 / IPv6 双栈条件满足：将生成双族客户端入口，服务端使用双栈监听，出站保留两种原生地址族。'
            elif [ -n "$usable_v6" ]; then
                NODE_IP_MODE=ipv6
                warn '缺少可用的 IPv4 原生路由或公网入口，自动选择仅 IPv6。补齐后可运行 sb-manager nodes ip dual 添加 IPv4 节点。'
            elif [ -n "$usable_v4" ]; then
                NODE_IP_MODE=ipv4
                warn '缺少可用的 IPv6 原生路由或公网入口，自动选择仅 IPv4。补齐后可运行 sb-manager nodes ip dual 添加 IPv6 节点。'
            else
                err '未检测到可用的 IPv4 或 IPv6 网络；直连协议需要至少一种可用的公网入口与对应原生出站路由。'
            fi
            ;;
        ipv4) [ -n "$usable_v4" ] || err '缺少可用的 IPv4 源站或原生 IPv4 出站路由。NAT VPS 可填写服务商分配的 IPv4 映射入口。' ;;
        ipv6) [ -n "$usable_v6" ] || err '缺少可用的 IPv6 源站或原生 IPv6 出站路由。' ;;
        *) err '节点 IP 类型无效；请刷新网页并重新生成安装命令。' ;;
    esac
    if [ "${ENABLE_NAIVE:-0}" = 1 ] && ! naive_client_server_address >/dev/null; then
        err 'NaiveProxy 需要与所选节点 IP 类型匹配的实际公网源站 IP。请填写数值型 IPv4 或 IPv6；NAT VPS 请使用服务商提供的公网映射 IP。'
    fi

    PREFERRED_IP=""
    PREFERRED_IPV6=""
    if [ "$ENABLE_WS_TLS" = 1 ] && [ -n "$WS_SERVER" ]; then
        case "$WS_SERVER" in
            *:*)
                valid_ipv6_literal "$WS_SERVER" || err 'WS 客户端 IPv6 地址格式不正确。'
                PREFERRED_IPV6=$WS_SERVER
                ;;
            *)
                valid_main_address "$WS_SERVER" || err 'WS TLS 地址应为 IPv4 或域名；IPv6 请填写不带方括号的 IPv6 地址。'
                PREFERRED_IP=$WS_SERVER
                ;;
        esac
    fi
    if [ "$ENABLE_WS_ARGO" = 1 ] && [ "$ARGO_MODE" = fixed ]; then
        case "$ARGO_SERVER" in
            *:*) valid_ipv6_literal "$ARGO_SERVER" || err 'Argo 客户端 IPv6 地址格式不正确。' ;;
            *) valid_main_address "$ARGO_SERVER" || err 'Argo 客户端连接地址应为 IPv4、IPv6 或域名。' ;;
        esac
    fi
    msg "节点 IP 类型：$(node_ip_mode_label)"
    msg "客户端公网入口：IPv4=$(if node_mode_allows_ipv4; then printf '%s' "${ORIGIN_ADDR:-未配置}"; else printf '未启用'; fi)，IPv6=$(if node_mode_allows_ipv6; then printf '%s' "${ORIGIN_IPV6:-未配置}"; else printf '未启用'; fi)"
    msg "VPS 原生出站路由源地址：IPv4=${native_v4:-未检测到}，IPv6=${native_v6:-未检测到}"
    if [ -z "$native_v4" ] && [ -n "$native_v6" ]; then
        nat64_egress_ipv4=$(detect_nat64_public_ipv4 2>/dev/null || true)
        if valid_ipv4_address "$nat64_egress_ipv4"; then
            msg "NAT64 出站测试：成功，检测到 IPv4 出口地址：$nat64_egress_ipv4"
            msg '注意：该 IPv4 是 NAT64 共享出站出口，不是 VPS 公网 IPv4 入站地址，不能填写为源站 IPv4。'
        else
            msg 'NAT64 出站测试：未检测到可用 IPv4 出口；这不影响已检测到的原生 IPv6 网络。'
        fi
    fi
}

generate_install_credentials() {
    if [ "${1:-}" = rotate ]; then
        PREVIOUS_ANYTLS_PORT= PREVIOUS_SS2022_PORT= PREVIOUS_SNELL_V6_PORT=
        PREVIOUS_WS_PORT= PREVIOUS_ARGO_PORT= PREVIOUS_NAIVE_PORT=
        PREVIOUS_REALITY_PORT= PREVIOUS_ANYREALITY_PORT= PREVIOUS_TUIC_PORT=
    fi
    if [ "${ENABLE_TROJAN:-0}" = 0 ]; then TROJAN_PASSWORD=""
    elif [ -z "${TROJAN_PASSWORD:-}" ] || [ "${1:-}" = rotate ]; then
        TROJAN_PASSWORD=$(openssl rand -hex 24) || err 'Trojan 密码生成失败。'
    fi
    if [ "$ENABLE_ANYTLS" = 0 ]; then ANYTLS_PASSWORD=""
    elif [ -z "${PREVIOUS_ANYTLS_PORT:-}" ]; then ANYTLS_PASSWORD=$(openssl rand -hex 24) || err 'AnyTLS 密码生成失败。'; fi
    if [ "$ENABLE_SS2022" = 0 ]; then SS2022_PASSWORD=""
    elif [ -z "${PREVIOUS_SS2022_PORT:-}" ]; then SS2022_PASSWORD=$(openssl rand -base64 16) || err 'Shadowsocks 2022 密码生成失败。'; fi
    if [ "$ENABLE_TUIC" = 0 ]; then TUIC_UUID=""; TUIC_PASSWORD=""; TUIC_CONGESTION_CONTROL=bbr
elif [ -z "${PREVIOUS_TUIC_PORT:-}" ]; then TUIC_UUID=$("$SB_BIN" generate uuid) && TUIC_PASSWORD=$(openssl rand -hex 24) || err 'TUIC 凭据生成失败。'; fi
    case "$TUIC_CONGESTION_CONTROL" in bbr|cubic|new_reno) ;; *) err 'TUIC 拥塞控制只允许 bbr、cubic 或 new_reno。' ;; esac
    if [ "$ENABLE_SNELL_V6" = 0 ]; then SNELL_V6_PSK=""; SNELL_V6_MODE=default
    elif [ -z "${PREVIOUS_SNELL_V6_PORT:-}" ]; then SNELL_V6_PSK=$(openssl rand -hex 32) || err 'Snell v6 PSK 生成失败。'; fi
    case "$SNELL_V6_MODE" in default|unshaped) ;; *) err 'Snell v6 模式只允许 default 或 unshaped。' ;; esac
    if [ "$ENABLE_SNELL_V6" = 1 ]; then
        snell_psk_bytes=$(printf '%s' "$SNELL_V6_PSK" | wc -c)
        [ "$snell_psk_bytes" -ge 12 ] && [ "$snell_psk_bytes" -le 255 ] || err 'Snell v6 PSK 长度必须为 12–255 字节。'
    fi
    if [ "$ENABLE_WS_TLS" = 0 ]; then WS_UUID=""; WS_PATH=""
    elif [ -z "${PREVIOUS_WS_PORT:-}" ]; then
        WS_UUID=$("$SB_BIN" generate uuid) && ws_path_suffix=$(openssl rand -hex 8) || err '直连 WS 凭据生成失败。'
        WS_PATH="/ws-$ws_path_suffix"
    fi
    if [ "$ENABLE_WS_ARGO" = 0 ]; then ARGO_UUID=""; ARGO_PATH=""; ARGO_HOST=""; ARGO_TUNNEL_NAME=""
    elif [ -z "${PREVIOUS_ARGO_PORT:-}" ]; then
        ARGO_UUID=$("$SB_BIN" generate uuid) && ws_path_suffix=$(openssl rand -hex 8) || err 'Argo WS 凭据生成失败。'
        ARGO_PATH="/ws-$ws_path_suffix"
    fi
    if [ "$ENABLE_NAIVE" = 0 ]; then NAIVE_USERNAME=""; NAIVE_PASSWORD=""
    elif [ -z "${PREVIOUS_NAIVE_PORT:-}" ]; then
        naive_suffix=$(openssl rand -hex 6) && NAIVE_PASSWORD=$(openssl rand -hex 24) || err 'NaiveProxy 凭据生成失败。'
        NAIVE_USERNAME="naive-$naive_suffix"
    fi

    if [ "$ENABLE_VLESS_REALITY" = 0 ]; then REALITY_UUID=""; REALITY_PRIVATE=""; REALITY_PUBLIC=""; REALITY_SID=""
    elif [ -z "${PREVIOUS_REALITY_PORT:-}" ]; then
        REALITY_UUID=$("$SB_BIN" generate uuid) && keypair=$("$SB_BIN" generate reality-keypair) || err 'VLESS Reality 密钥生成失败。'
        REALITY_PRIVATE=$(printf '%s\n' "$keypair" | awk '/PrivateKey/ {print $2}')
        REALITY_PUBLIC=$(printf '%s\n' "$keypair" | awk '/PublicKey/ {print $2}')
        REALITY_SID=$("$SB_BIN" generate rand --hex 8) || err 'VLESS Reality Short ID 生成失败。'
        [ -n "$REALITY_PRIVATE" ] && [ -n "$REALITY_PUBLIC" ] && [ -n "$REALITY_SID" ] || err 'VLESS Reality 密钥生成失败。'
    fi
    if [ "$ENABLE_ANYTLS_REALITY" = 0 ]; then ANYREALITY_PASSWORD=""; ANYREALITY_PRIVATE=""; ANYREALITY_PUBLIC=""; ANYREALITY_SID=""
    elif [ -z "${PREVIOUS_ANYREALITY_PORT:-}" ]; then
        ANYREALITY_PASSWORD=$(openssl rand -hex 24) && anyreality_keypair=$("$SB_BIN" generate reality-keypair) || err 'AnyTLS + Reality 密钥生成失败。'
        ANYREALITY_PRIVATE=$(printf '%s\n' "$anyreality_keypair" | awk '/PrivateKey/ {print $2}')
        ANYREALITY_PUBLIC=$(printf '%s\n' "$anyreality_keypair" | awk '/PublicKey/ {print $2}')
        ANYREALITY_SID=$("$SB_BIN" generate rand --hex 8) || err 'AnyTLS + Reality Short ID 生成失败。'
        [ -n "$ANYREALITY_PRIVATE" ] && [ -n "$ANYREALITY_PUBLIC" ] && [ -n "$ANYREALITY_SID" ] || err 'AnyTLS + Reality 密钥生成失败。'
    fi
}

reuse_web_certificate() {
    [ "${web_protocol_sync:-0}" = 1 ] &&
        [ "$TLS_DOMAIN" = "$web_previous_tls_domain" ] && [ "$CERT_MODE" = "$web_previous_cert_mode" ] || return 1
    if [ "$CERT_MODE" = cloudflare ]; then
        [ "$CF_ZONE_NAME" = "$web_previous_cf_zone" ] &&
            [ "$cf_token" = "$(cat "$CF_TOKEN_FILE" 2>/dev/null || true)" ] &&
            [ "$zone_id" = "$(cat "$CF_ZONE_ID_FILE" 2>/dev/null || true)" ] &&
            acme_cf_credentials_match "$TLS_DOMAIN" "$cf_token" "$zone_id" || return 1
    fi
    if [ "$CERT_MODE" = manual ] && [ -n "${web_manual_cert_path:-}" ]; then return 1; fi
    check_cert_pair "$CERT_FILE" "$KEY_FILE" "$TLS_DOMAIN" >/dev/null 2>&1
}

install_from_config() {
    selected_count=0
    for enabled in "$ENABLE_ANYTLS" "$ENABLE_WS_TLS" "$ENABLE_WS_ARGO" "$ENABLE_VLESS_REALITY" "$ENABLE_NAIVE" "$ENABLE_ANYTLS_REALITY" "$ENABLE_SS2022" "$ENABLE_SNELL_V6" "$ENABLE_TUIC" "${ENABLE_TROJAN:-0}"; do
        [ "$enabled" = 1 ] && selected_count=$((selected_count + 1))
    done
    [ "$selected_count" -gt 0 ] || err '至少选择一种协议。'

    derive_runtime_needs
    if [ "$ENABLE_WS_ARGO" = 1 ] && [ "$ARGO_MODE" = fixed ]; then
        valid_argo_token "$ARGO_TOKEN" || err 'Cloudflare Tunnel Token 格式无效；请粘贴完整的 eyJ... Token。'
    fi

    if [ "$NEED_CERT" = 1 ]; then
        resolve_install_domains
        case "$CERT_MODE" in
            cloudflare)
                [ -n "$cf_token" ] || err 'Cloudflare DNS-01 API Token 不能为空。'
                [ -z "$cert_email" ] || valid_email "$cert_email" || err '证书账户邮箱格式不正确。'
                if [ -n "$zone_id" ]; then
                    case "$zone_id" in *[!A-Fa-f0-9]*) err 'Zone ID 必须是 32 位十六进制字符串。' ;; esac
                    [ "${#zone_id}" -eq 32 ] || err 'Zone ID 必须是 32 位十六进制字符串。'
                fi
                ;;
            standalone|manual) ;;
            *) err '所选协议需要 TLS 证书，请选择 Cloudflare DNS-01、HTTP-01 或手动证书。' ;;
        esac
    else
        CERT_MODE=none
        TLS_DOMAIN=""
        CF_ZONE_NAME=""
        if [ "${web_replace_config:-0}" = 1 ]; then
            CERT_FILE=""
            KEY_FILE=""
        fi
        cf_token=""
        cert_email=""
        zone_id=""
    fi

    if [ "$ENABLE_VLESS_REALITY" = 1 ] || [ "$ENABLE_ANYTLS_REALITY" = 1 ]; then
        REALITY_SNI=${REALITY_SNI:-www.bing.com}
        valid_domain "$REALITY_SNI" || err 'Reality SNI 必须是有效域名。'
    else REALITY_SNI=""; fi

    resolve_install_domains
    if [ ! -e "$STATE_FILE" ] && [ -d "$APP_DIR" ]; then backup_existing_install; fi
    if [ ! -e "$STATE_FILE" ] && [ -s "$PORT_HISTORY_FILE" ]; then
        PORT_HISTORY=$(jq -ce "$PORT_HISTORY_FILTER"'usable_ports' "$PORT_HISTORY_FILE" 2>/dev/null) || PORT_HISTORY='{}'
    fi
    install_progress 35 '安装系统依赖并检查 sing-box 内核'
    install_dependencies_and_core
    if [ "${WEB_REQUIRE_DUAL_STACK:-0}" = 1 ] && ! command -v python3 >/dev/null 2>&1; then
        if [ "$OS_FAMILY" = alpine ]; then apk add --no-cache python3 || err '无法安装 Python 3。'
        else debian_install_packages --no-install-recommends python3 || err '无法安装 Python 3。'; fi
    fi
    install_progress 50 '检测 IPv4 / IPv6 网络并分配端口'
    resolve_install_addresses
    PREVIOUS_ANYTLS_PORT=${PREVIOUS_ANYTLS_PORT:-}; PREVIOUS_WS_PORT=${PREVIOUS_WS_PORT:-}
    PREVIOUS_REALITY_PORT=${PREVIOUS_REALITY_PORT:-}; PREVIOUS_NAIVE_PORT=${PREVIOUS_NAIVE_PORT:-}; PREVIOUS_ANYREALITY_PORT=${PREVIOUS_ANYREALITY_PORT:-}
    assign_ports

    if [ -n "$NODE_PREFIX" ]; then
        label_length=$(jq -nr --arg node_prefix "$NODE_PREFIX" '$node_prefix | length')
        [ "$label_length" -le 20 ] || err '节点前缀最多 20 个字符。'
        jq -ne --arg node_prefix "$NODE_PREFIX" '$node_prefix | test("^[\\p{L}\\p{N}._-]+$")' >/dev/null 2>&1 || err '节点前缀仅支持中文、英文字母、数字、点、下划线和短横线。'
    fi

    generate_install_credentials
    web_sync_modified=1
    ensure_service_account
    enable_bbr
    create_service
    if [ "$NEED_CERT" = 1 ] && ! reuse_web_certificate; then
        install_progress 65 '准备 TLS 证书'
        CERT_FILE="$CERT_DIR/fullchain.pem"; KEY_FILE="$CERT_DIR/privkey.pem"
        setup_reload_hook
        case "$CERT_MODE" in
            cloudflare)
                write_cf_credentials_for_add "$cf_token" "$zone_id" || err '无法安全写入 Cloudflare DNS-01 凭据。'
                install_acme "$cert_email"
                issue_cloudflare_cert "$TLS_DOMAIN" || err 'Cloudflare DNS-01 证书处理失败；请检查 Token 权限、Zone ID 和域名托管状态。'
                ;;
            standalone)
                CF_ZONE_NAME=""; rm -f "$CF_TOKEN_FILE" "$CF_ZONE_ID_FILE"
                issue_http_cert "$TLS_DOMAIN" || err 'HTTP-01 证书申请失败；请确认域名解析到 VPS，且公网 TCP 80 可访问。'
                ;;
            manual)
                CF_ZONE_NAME=""; rm -f "$CF_TOKEN_FILE" "$CF_ZONE_ID_FILE"
                if [ -n "${web_manual_cert_path:-}" ]; then
                    install_manual_cert "$TLS_DOMAIN" "$web_manual_cert_path" "$web_manual_key_path"
                elif [ -n "${web_cfg:-}" ] && [ ! -t 0 ]; then
                    err '没有可复用的手动证书。请在网页填写 VPS 上的证书链和私钥路径。'
                else
                    install_manual_cert "$TLS_DOMAIN"
                fi
                ;;
        esac
    elif [ "$NEED_CERT" = 0 ] && { [ "${web_protocol_sync:-0}" = 0 ] || [ "${web_replace_config:-0}" = 1 ]; }; then
        rm -f "$CF_TOKEN_FILE" "$CF_ZONE_ID_FILE"
    fi

    if [ "$ENABLE_WS_ARGO" = 1 ]; then
        install_progress 77 '安装并配置 Argo 隧道'
        web_argo_touched=1
        if [ "$ARGO_MODE" = fixed ]; then
            write_argo_token_file "$ARGO_TOKEN" || err '无法安全写入 Cloudflare Tunnel Token 文件；请检查 /etc/sing-box 权限。'
        fi
        install_cloudflared
        create_cloudflared_service
    fi

    install_progress 88 '校验配置并启动服务'
    if ! argo_installing=$(argo_restart_needed) build_config; then
        if [ "${web_protocol_sync:-0}" = 0 ] && [ "$ENABLE_WS_ARGO" = 1 ]; then remove_cloudflared_local_service; fi
        err '配置未能成功应用，请检查 sing-box 或 Cloudflare Tunnel 日志。'
    fi
    if [ "${web_previous_argo:-0}" = 1 ] && [ "$ENABLE_WS_ARGO" = 0 ]; then
        web_argo_touched=1
        remove_cloudflared_local_service
        msg '已移除本机 Argo 服务；Cloudflare 控制台中的 Tunnel 和 DNS 路由未更改。'
    fi
    if [ "$ENABLE_WS_ARGO" = 1 ]; then
        [ "$ARGO_MODE" = fixed ] || rm -f "$ARGO_TOKEN_FILE"
        argo_connection_info
        msg 'Argo 模式客户端使用 TLS 443；本机 WS 监听端口不需要 NAT 入站映射。'
    fi
    web_sync_modified=0

    install_progress 96 '配置 HTTPS IP 订阅并生成客户端节点'
    show_install_results
    msg '需要公网入站放行的 TCP 端口（Argo WS 不需要 NAT 入站端口）：'
    [ "${ENABLE_TROJAN:-0}" = 0 ] || printf '  Trojan: %s/tcp\n' "$TROJAN_PORT"
    [ "$ENABLE_ANYTLS" = 0 ] || printf '  AnyTLS: %s/tcp\n' "$ANYTLS_PORT"
    [ "$ENABLE_VLESS_REALITY" = 0 ] || printf '  VLESS Reality: %s/tcp\n' "$REALITY_PORT"
    [ "$ENABLE_NAIVE" = 0 ] || printf '  NaiveProxy: %s/tcp\n' "$NAIVE_PORT"
    [ "$ENABLE_ANYTLS_REALITY" = 0 ] || printf '  AnyTLS Reality: %s/tcp\n' "$ANYREALITY_PORT"
    [ "$ENABLE_SS2022" = 0 ] || printf '  Shadowsocks 2022: %s/tcp + udp\n' "$SS2022_PORT"
    [ "$ENABLE_SNELL_V6" = 0 ] || printf '  Snell v6: %s/tcp\n' "$SNELL_V6_PORT"
    [ "$ENABLE_TUIC" = 0 ] || printf '  TUIC v5: %s/udp（需在系统防火墙和云安全组放行 UDP）\n' "$TUIC_PORT"
    [ "$ENABLE_WS_TLS" = 0 ] || printf '  VLESS WS TLS: %s/tcp\n' "$WS_PORT"
    [ "$ENABLE_WS_ARGO" = 0 ] || msg '  VLESS WS Argo: 无需公网入站端口（cloudflared 主动出站连接）'
    printf '%s\n' '管理命令：' 'sb-manager'
}

web_string() {
    trim_value "$(jq -r --arg key "$1" '.[$key] // ""' "$web_cfg")"
}

web_ws_setting() {
    web_ws_input=$(web_string "$1")
    case "$web_ws_input" in
        -) ;;
        '') [ "${web_replace_config:-0}" = 1 ] || printf '%s' "$2" ;;
        *) printf '%s' "$web_ws_input" ;;
    esac
}

web_port() {
    web_port_value=$(trim_value "$(jq -r --arg key "$1" '.ports[$key] // ""' "$web_cfg")")
    if [ "${web_replace_config:-0}" = 0 ]; then
        web_port_value=${web_port_value:-${2:-}}
    fi
    printf '%s\n' "$web_port_value"
}

backup_existing_install() {
    [ -d "$APP_DIR" ] || return 0

    backup_root=/var/backups/sb-manager
    backup_stamp=$(date -u +%Y%m%dT%H%M%SZ 2>/dev/null || printf unknown)
    backup_dir="$backup_root/pre-install-$backup_stamp-$$"
    install -d -m 0700 "$backup_root" || err "无法创建备份目录：$backup_root"
    install -d -m 0700 "$backup_dir" || err "无法创建备份目录：$backup_dir"

    if ! cp -a "$APP_DIR" "$backup_dir/sing-box"; then
        rm -rf "$backup_dir"
        err '备份现有 /etc/sing-box 失败；为避免覆盖数据，已停止安装。'
    fi
    [ ! -f /etc/systemd/system/sing-box.service ] || cp -p /etc/systemd/system/sing-box.service "$backup_dir/systemd-sing-box.service" || {
        rm -rf "$backup_dir"
        err '备份现有 systemd 服务文件失败；为避免覆盖数据，已停止安装。'
    }
    [ ! -f /etc/init.d/sing-box ] || cp -p /etc/init.d/sing-box "$backup_dir/openrc-sing-box" || {
        rm -rf "$backup_dir"
        err '备份现有 OpenRC 服务文件失败；为避免覆盖数据，已停止安装。'
    }
    [ ! -f "$RELOAD_HOOK" ] || cp -p "$RELOAD_HOOK" "$backup_dir/sing-box-cert-reload" || {
        rm -rf "$backup_dir"
        err '备份现有证书重载钩子失败；为避免覆盖数据，已停止安装。'
    }
    if [ "${web_protocol_sync:-0}" = 0 ]; then chmod -R go-rwx "$backup_dir" 2>/dev/null || true; fi
    msg "已备份原有 sing-box 数据及服务文件：$backup_dir"
}

manager_state_is_valid() {
    [ -s "$STATE_FILE" ] || return 1
    jq -e '
      def enabled($k): if has($k) then .[$k] == true else true end;
      def nonempty($v): ($v | type == "string" and length > 0);
      type == "object" and
      ((.enabled_trojan != true) or (nonempty(.trojan_password) and (.trojan_port | type == "number" and floor == . and . >= 1024 and . <= 65535))) and
      ((enabled("enabled_anytls") | not) or (nonempty(.anytls_password) and (.anytls_port | type == "number"))) and
      ((enabled("enabled_ws_tls") | not) or (nonempty(.ws_uuid) and (.ws_port | type == "number") and nonempty(.ws_path) and
        (if .ws_mode == "argo" then nonempty(.argo_host) else nonempty(.tls_domain) and ((.ws_host // "") | type == "string") end))) and
      ((.enabled_ss2022 != true) or (nonempty(.ss2022_password) and (.ss2022_port | type == "number"))) and
      ((.enabled_tuic != true) or (nonempty(.tuic_uuid) and nonempty(.tuic_password) and (.tuic_port | type == "number" and floor == . and . >= 1024 and . <= 65535) and ((.tuic_congestion_control // "bbr") == "bbr" or (.tuic_congestion_control // "bbr") == "cubic" or (.tuic_congestion_control // "bbr") == "new_reno"))) and
      ((.enabled_snell_v6 != true) or (nonempty(.snell_v6_psk) and (.snell_v6_psk | utf8bytelength >= 12 and utf8bytelength <= 255) and
        (.snell_v6_port | type == "number" and floor == . and . >= 1 and . <= 65535) and
        ((.snell_v6_mode // "default") == "default" or (.snell_v6_mode // "default") == "unshaped"))) and
      ((.enabled_ws_argo != true) or (
        ((.argo_mode // "fixed") == "quick" or ((.argo_mode // "fixed") == "fixed" and nonempty(.argo_host))) and
        nonempty(.argo_uuid) and (.argo_port | type == "number") and nonempty(.argo_path))) and
      ((enabled("enabled_vless_reality") | not) or (nonempty(.reality_uuid) and nonempty(.reality_private) and nonempty(.reality_public) and nonempty(.reality_sid) and (.reality_port | type == "number") and nonempty(.reality_sni))) and
      ((enabled("enabled_naive") | not) or (nonempty(.naive_username) and nonempty(.naive_password) and (.naive_port | type == "number") and nonempty(.tls_domain))) and
      ((enabled("enabled_anytls_reality") | not) or (nonempty(.anyreality_password) and nonempty(.anyreality_private) and nonempty(.anyreality_public) and nonempty(.anyreality_sid) and (.anyreality_port | type == "number") and nonempty(.reality_sni))) and
      (if (.enabled_trojan == true or .enabled_ss2022 == true or enabled("enabled_anytls") or enabled("enabled_naive") or enabled("enabled_vless_reality") or enabled("enabled_anytls_reality") or (.enabled_snell_v6 == true) or (.enabled_tuic == true)) then (nonempty(.origin_addr) or nonempty(.origin_ipv6)) else true end) and
      (if (.enabled_trojan == true or enabled("enabled_anytls") or enabled("enabled_naive") or (.enabled_tuic == true) or (enabled("enabled_ws_tls") and (.ws_mode // "direct") == "direct")) then nonempty(.tls_domain) and nonempty(.cert_file) and nonempty(.key_file) and nonempty(.cert_mode) else true end)
    ' "$STATE_FILE" >/dev/null 2>&1
}

capture_web_state() {
    PREVIOUS_TROJAN_PORT=""
    PREVIOUS_ANYTLS_PORT=""; PREVIOUS_WS_PORT=""; PREVIOUS_ARGO_PORT=""
    PREVIOUS_REALITY_PORT=""; PREVIOUS_NAIVE_PORT=""; PREVIOUS_ANYREALITY_PORT=""; PREVIOUS_SS2022_PORT=""; PREVIOUS_SNELL_V6_PORT=""; PREVIOUS_TUIC_PORT=""
    [ "$ENABLE_ANYTLS" = 0 ] || PREVIOUS_ANYTLS_PORT=$ANYTLS_PORT
    [ "${ENABLE_TROJAN:-0}" = 0 ] || PREVIOUS_TROJAN_PORT=$TROJAN_PORT
    [ "$ENABLE_WS_TLS" = 0 ] || PREVIOUS_WS_PORT=$WS_PORT
    [ "$ENABLE_WS_ARGO" = 0 ] || PREVIOUS_ARGO_PORT=$ARGO_PORT
    [ "$ENABLE_VLESS_REALITY" = 0 ] || PREVIOUS_REALITY_PORT=$REALITY_PORT
    [ "$ENABLE_NAIVE" = 0 ] || PREVIOUS_NAIVE_PORT=$NAIVE_PORT
    [ "$ENABLE_ANYTLS_REALITY" = 0 ] || PREVIOUS_ANYREALITY_PORT=$ANYREALITY_PORT
    [ "$ENABLE_SS2022" = 0 ] || PREVIOUS_SS2022_PORT=$SS2022_PORT
    [ "$ENABLE_SNELL_V6" = 0 ] || PREVIOUS_SNELL_V6_PORT=$SNELL_V6_PORT
    [ "$ENABLE_TUIC" = 0 ] || PREVIOUS_TUIC_PORT=$TUIC_PORT
    web_previous_argo=$ENABLE_WS_ARGO
    web_previous_tls_domain=$TLS_DOMAIN
    web_previous_cert_mode=$CERT_MODE
    web_previous_cf_zone=$CF_ZONE_NAME
    web_previous_ws_server=""; web_previous_ws_host=""; web_previous_argo_server=""
    if [ "$ENABLE_WS_TLS" = 1 ]; then
        [ "$WS_SERVER" = "$TLS_DOMAIN" ] || web_previous_ws_server=$WS_SERVER
        [ "$WS_HOST" = "$TLS_DOMAIN" ] || web_previous_ws_host=$WS_HOST
    fi
    if [ "$ENABLE_WS_ARGO" = 1 ] && [ "$ARGO_SERVER" != "$ARGO_HOST" ]; then
        web_previous_argo_server=$ARGO_SERVER
    fi
}


apply_web_protocol_policy() {
    [ "${web_protocol_sync:-0}" = 1 ] || return 0
    [ "${web_protocol_policy:-replace}" = preserve ] || return 0

    # Preserve mode is additive: selected protocols may be added/updated,
    # while every previously enabled but unselected protocol remains enabled.
    web_requested_anytls=$ENABLE_ANYTLS
    web_requested_ws=$ENABLE_WS_TLS
    web_requested_argo=$ENABLE_WS_ARGO
    web_requested_ss2022=$ENABLE_SS2022
    web_requested_reality=$ENABLE_VLESS_REALITY
    web_requested_naive=$ENABLE_NAIVE
    web_requested_anyreality=$ENABLE_ANYTLS_REALITY
    web_requested_snell_v6=$ENABLE_SNELL_V6
    web_requested_tuic=$ENABLE_TUIC

    web_preserve_old_tls=0
    if [ "${web_old_enable_trojan:-0}" = 1 ]; then
        [ "${ENABLE_TROJAN:-0}" = 1 ] || web_preserve_old_tls=1
        ENABLE_TROJAN=1
        TROJAN_PORT=${TROJAN_PORT:-$PREVIOUS_TROJAN_PORT}
    fi
    web_preserve_old_reality=0
    web_preserve_old_argo=0
    web_preserve_old_snell=0

    if [ "$web_old_enable_anytls" = 1 ]; then
        [ "$web_requested_anytls" = 1 ] || web_preserve_old_tls=1
        ENABLE_ANYTLS=1
    fi
    if [ "$web_old_enable_ws" = 1 ]; then
        [ "$web_requested_ws" = 1 ] || web_preserve_old_tls=1
        ENABLE_WS_TLS=1
    fi
    if [ "$web_old_enable_naive" = 1 ]; then
        [ "$web_requested_naive" = 1 ] || web_preserve_old_tls=1
        ENABLE_NAIVE=1
    fi
    if [ "$web_old_enable_argo" = 1 ]; then
        [ "$web_requested_argo" = 1 ] || web_preserve_old_argo=1
        ENABLE_WS_ARGO=1
    fi
    if [ "$web_old_enable_ss2022" = 1 ]; then ENABLE_SS2022=1; fi
    if [ "$web_old_enable_reality" = 1 ]; then
        [ "$web_requested_reality" = 1 ] || web_preserve_old_reality=1
        ENABLE_VLESS_REALITY=1
    fi
    if [ "$web_old_enable_anyreality" = 1 ]; then
        [ "$web_requested_anyreality" = 1 ] || web_preserve_old_reality=1
        ENABLE_ANYTLS_REALITY=1
    fi
    if [ "$web_old_enable_snell_v6" = 1 ]; then
        [ "$web_requested_snell_v6" = 1 ] || web_preserve_old_snell=1
        ENABLE_SNELL_V6=1
    fi
    if [ "${web_old_enable_tuic:-0}" = 1 ]; then
        [ "$web_requested_tuic" = 1 ] || web_preserve_old_tls=1
        ENABLE_TUIC=1
        TUIC_PORT=${TUIC_PORT:-$PREVIOUS_TUIC_PORT}
        TUIC_CONGESTION_CONTROL=${web_old_tuic_congestion_control:-$TUIC_CONGESTION_CONTROL}
    fi

    # TLS domain and certificate mode are shared by AnyTLS, NaiveProxy and
    # direct WS. If any old TLS protocol is being kept untouched, retain its
    # shared certificate identity rather than silently changing old nodes.
    if [ "$web_preserve_old_tls" = 1 ]; then
        if [ -n "$TLS_DOMAIN" ] && [ "$TLS_DOMAIN" != "$web_old_tls_domain" ]; then
            err '保留旧协议时，仍保留的 TLS 协议共用原证书域名；请恢复原域名，或选择“不保留以前的协议”后再更改。'
        fi
        TLS_DOMAIN=$web_old_tls_domain
        case "$web_old_cert_mode" in
            standalone) cert_mode=http01 ;;
            cloudflare|manual) cert_mode=$web_old_cert_mode ;;
            *) err '无法识别旧 TLS 证书模式；为避免影响保留节点，停止同步。' ;;
        esac
        CF_ZONE_NAME=$web_old_cf_zone_name
        cf_token=$web_old_cf_token
        zone_id=$web_old_cf_zone_id
        web_manual_cert_path=""
        web_manual_key_path=""
    fi

    # Reality SNI is shared by both Reality inbounds.
    if [ "$web_preserve_old_reality" = 1 ]; then
        if [ -n "$REALITY_SNI" ] && [ "$REALITY_SNI" != "$web_old_reality_sni" ]; then
            err '保留旧 Reality 协议时不能更改共享 SNI；请恢复原 SNI，或选择“不保留以前的协议”后再更改。'
        fi
        REALITY_SNI=$web_old_reality_sni
    fi

    if [ "$web_preserve_old_argo" = 1 ]; then
        ARGO_MODE=${web_old_argo_mode:-fixed}
        ARGO_HOST=${ARGO_HOST:-$web_old_argo_host}
        ARGO_SERVER=${ARGO_SERVER:-$web_old_argo_server}
        ARGO_TUNNEL_NAME=${ARGO_TUNNEL_NAME:-$web_old_argo_tunnel_name}
        ARGO_TOKEN=${ARGO_TOKEN:-$web_old_argo_token}
    fi

    if [ "$web_preserve_old_snell" = 1 ]; then
        SNELL_V6_MODE=$web_old_snell_v6_mode
    fi

    # Address and node prefix are shared presentation / client-link settings.
    ORIGIN_ADDR=${ORIGIN_ADDR:-$web_old_origin_addr}
    ORIGIN_IPV6=${ORIGIN_IPV6:-$web_old_origin_ipv6}
    NODE_PREFIX=${NODE_PREFIX:-$web_old_node_prefix}
}

restore_web_file() {
    if [ -f "$1" ]; then cp -p "$1" "$2"; else rm -f "$2"; fi
}

restore_web_sync() {
    web_exit_status=$1
    trap - 0
    if [ "$web_exit_status" -ne 0 ] && [ "$web_sync_modified" = 1 ]; then
        warn '同步失败，正在恢复原配置、凭据和服务。'
        web_restore_failed=0
        if [ "$web_previous_argo" = 0 ] && [ "$web_argo_touched" = 1 ]; then
            remove_cloudflared_local_service || web_restore_failed=1
        fi
        for web_restore_file in config.json manager.json cloudflare.token cloudflare-zone-id cloudflared.token cert/fullchain.pem cert/privkey.pem; do
            restore_web_file "$web_backup/sing-box/$web_restore_file" "$APP_DIR/$web_restore_file" || web_restore_failed=1
        done
        restore_web_file "$web_backup/sing-box-cert-reload" "$RELOAD_HOOK" || web_restore_failed=1
        restore_web_file "$web_backup/cloudflared-run" "$CLOUDFLARED_RUN" || web_restore_failed=1
        if [ "$SERVICE_KIND" = systemd ]; then
            restore_web_file "$web_backup/systemd-sing-box.service" /etc/systemd/system/sing-box.service || web_restore_failed=1
            restore_web_file "$web_backup/systemd-cloudflared.service" "/etc/systemd/system/$CLOUDFLARED_SERVICE.service" || web_restore_failed=1
            systemctl daemon-reload || web_restore_failed=1
            if [ "$web_previous_argo" = 1 ]; then systemctl enable "$CLOUDFLARED_SERVICE" >/dev/null || web_restore_failed=1; fi
        elif [ "$SERVICE_KIND" = openrc ]; then
            restore_web_file "$web_backup/openrc-sing-box" /etc/init.d/sing-box || web_restore_failed=1
            restore_web_file "$web_backup/openrc-cloudflared" "/etc/init.d/$CLOUDFLARED_SERVICE" || web_restore_failed=1
            if [ "$web_previous_argo" = 1 ]; then rc-update add "$CLOUDFLARED_SERVICE" default >/dev/null || web_restore_failed=1; fi
        fi
        if [ -n "$SERVICE_KIND" ]; then
            load_state
            argo_installing=$web_argo_touched service_restart || web_restore_failed=1
        fi
        if [ "$web_restore_failed" = 1 ]; then warn "未能完全恢复服务；原文件备份位于 $web_backup。"; fi
    fi
    exit "$web_exit_status"
}

apply_existing_install() (
    backup_existing_install
    web_backup=$backup_dir
    [ ! -f "$CLOUDFLARED_RUN" ] || cp -p "$CLOUDFLARED_RUN" "$web_backup/cloudflared-run"
    [ ! -f "/etc/systemd/system/$CLOUDFLARED_SERVICE.service" ] || cp -p "/etc/systemd/system/$CLOUDFLARED_SERVICE.service" "$web_backup/systemd-cloudflared.service"
    [ ! -f "/etc/init.d/$CLOUDFLARED_SERVICE" ] || cp -p "/etc/init.d/$CLOUDFLARED_SERVICE" "$web_backup/openrc-cloudflared"
    web_sync_modified=0
    web_argo_touched=0
    trap 'restore_web_sync "$?"' 0
    trap 'exit 130' INT
    trap 'exit 143' TERM
    "$@"
)

apply_web_selection() {
    if [ "${web_protocol_policy:-replace}" = preserve ]; then
        msg '旧协议处理方式：保留以前的协议。本次勾选项新增或更新，未勾选的旧协议继续保留。'
    else
        msg '覆盖安装：应用本次网页配置，移除未勾选的旧协议。'
    fi
    apply_existing_install install_from_config
}

legacy_web_selection_matches() {
    jq -e \
      --arg anytls "$ENABLE_ANYTLS" --arg ws_tls "$ENABLE_WS_TLS" --arg ws_argo "$ENABLE_WS_ARGO" \
      --arg reality "$ENABLE_VLESS_REALITY" --arg naive "$ENABLE_NAIVE" \
      --arg anyreality "$ENABLE_ANYTLS_REALITY" --arg ss2022 "$ENABLE_SS2022" --arg snell_v6 "$ENABLE_SNELL_V6" --arg tuic "$ENABLE_TUIC" '
        def selected($key): .protocols[$key] == true;
        def legacy_argo: .schema == 5 and selected("ws_tls") and .ws_mode == "argo";
        selected("anytls") == ($anytls == "1") and
        (selected("ws_tls") and (legacy_argo | not)) == ($ws_tls == "1") and
        (legacy_argo or (.schema == 6 and selected("ws_argo"))) == ($ws_argo == "1") and
        selected("vless_reality") == ($reality == "1") and
        selected("naive") == ($naive == "1") and
        selected("anytls_reality") == ($anyreality == "1") and
        (.schema == 6 and selected("ss2022")) == ($ss2022 == "1") and
        ((.schema >= 9 and .schema <= 11 and selected("snell_v6")) or (.schema == 12 and selected("snell_v6"))) == ($snell_v6 == "1") and
        (.schema == 12 and selected("tuic")) == ($tuic == "1")
      ' "$web_cfg" >/dev/null
}

install_web_config() {
    need_root
    install_progress 28 '准备并读取网页配置'
    web_cfg=${1:-}
    [ -n "$web_cfg" ] && [ -s "$web_cfg" ] || err '请提供网页生成的 JSON 配置文件。'
    if ! command -v jq >/dev/null 2>&1; then
        if [ -f /etc/alpine-release ]; then apk add --no-cache jq curl openssl ca-certificates
        elif [ -f /etc/debian_version ]; then debian_install_packages --refresh jq curl openssl ca-certificates
        else err '网页配置安装仅支持 Debian/Ubuntu 和 Alpine。'; fi
    fi
    jq -e '
      def text: type == "string" and (explode | all(. != 0 and . != 10 and . != 13));
      type == "object" and (.schema == 5 or .schema == 6 or .schema == 7 or .schema == 8 or .schema == 9 or .schema == 10 or .schema == 11 or .schema == 12 or .schema == 13) and
      (.protocols | type == "object") and
      (if (.schema == 7 or .schema == 8) then
        .protocols | [.anytls,.ws_tls,.ws_argo,.vless_reality,.naive,.anytls_reality,.ss2022] | all(type == "boolean")
       elif (.schema == 9 or .schema == 10 or .schema == 11) then
        (.protocols | [.anytls,.ws_tls,.ws_argo,.vless_reality,.naive,.anytls_reality,.ss2022,.snell_v6] | all(type == "boolean")) and
        (.snell_v6_mode == null or .snell_v6_mode == "default" or .snell_v6_mode == "unshaped") and
        (if (.schema == 10 or .schema == 11) then (.protocol_policy == "preserve" or .protocol_policy == "replace") else true end) and
        (if .schema == 11 then (.node_ip_mode == "dual" or .node_ip_mode == "ipv4" or .node_ip_mode == "ipv6") else true end)
       elif (.schema == 12 or .schema == 13) then
        (.protocols | [.anytls,.ws_tls,.ws_argo,.vless_reality,.naive,.anytls_reality,.ss2022,.snell_v6,.tuic] | all(type == "boolean")) and
        (.snell_v6_mode == null or .snell_v6_mode == "default" or .snell_v6_mode == "unshaped") and
        (.tuic_congestion_control == "bbr" or .tuic_congestion_control == "cubic" or .tuic_congestion_control == "new_reno") and
        (.protocol_policy == "preserve" or .protocol_policy == "replace") and
        (.node_ip_mode == "dual" or .node_ip_mode == "ipv4" or .node_ip_mode == "ipv6") and
        (.ports.tsubasa == null or (.ports.tsubasa | text))
       else true end) and
      (if .schema == 13 then (.protocols.tsubasa | type == "boolean") and (.tsubasa_host == null or (.tsubasa_host | text)) and (.tsubasa_network == null or (.tsubasa_network | text)) and (.tsubasa_license_accepted == null or (.tsubasa_license_accepted | type == "boolean")) else true end) and
      (.require_dual_stack == null or .require_dual_stack == false or
        (.schema == 13 and .node_ip_mode == "dual" and .require_dual_stack == true)) and
      (.argo_mode == null or .argo_mode == "fixed" or (.schema >= 11 and .argo_mode == "quick")) and
      ([.origin_ipv4,.origin_ipv6,.ws_server,.argo_server,.ws_mode,.argo_host,.argo_tunnel_name,.argo_token,.tls_domain,.ws_host,.reality_sni,.node_label,.node_prefix,.snell_v6_mode,.tuic_congestion_control,.node_ip_mode,.cert_mode,.cf_zone_name,.cf_token,.cf_email,.cf_zone_id,.manual_cert_path,.manual_key_path]
        | all(. == null or text)) and
      (.protocols.trojan == null or (.protocols.trojan | type == "boolean")) and (.ports | type == "object")
    ' "$web_cfg" >/dev/null 2>&1 || err '网页配置 JSON 格式不正确或版本不匹配，请刷新最新版 HTML 后重新生成命令。'

    web_schema=$(jq -r '.schema' "$web_cfg")
    web_tsubasa_enabled=$(jq -r 'if .schema >= 13 and .protocols.tsubasa == true then 1 else 0 end' "$web_cfg")
    web_tsubasa_host=$(jq -r '.tsubasa_host // ""' "$web_cfg")
    web_tsubasa_network=$(jq -r '.tsubasa_network // "10.9.0.0/24"' "$web_cfg")
    web_tsubasa_license=$(jq -r 'if .tsubasa_license_accepted == true then 1 else 0 end' "$web_cfg")
    TSUBASA_PORT=$(sed -n 's/^listen = ":\([0-9][0-9]*\)".*/\1/p' "$TSUBASA_CONFIG" 2>/dev/null | head -n 1)
    if [ "$web_tsubasa_enabled" = 1 ]; then TSUBASA_PORT=$(web_port tsubasa "$TSUBASA_PORT"); fi
    if [ "$web_tsubasa_enabled" = 1 ]; then
        [ "$web_tsubasa_license" = 1 ] || err '请确认 Tsubasa / Yamabiko PolyForm Noncommercial 许可；商业用途必须先取得作者授权。'
        case "$TSUBASA_PORT" in *[!0-9]*|'') err 'Tsubasa 端口必须为 1024–65535 的整数。' ;; esac
        [ "$TSUBASA_PORT" -ge 1024 ] && [ "$TSUBASA_PORT" -le 65535 ] || err 'Tsubasa 端口必须为 1024–65535。'
    fi
    web_protocol_policy=$(jq -r '.protocol_policy // "replace"' "$web_cfg")
    case "$web_protocol_policy" in preserve|replace) ;; *) err '旧协议处理方式无效。' ;; esac
    web_replace_config=0
    case "$web_schema:$web_protocol_policy" in
        10:replace|11:replace|12:replace|13:replace) web_replace_config=1 ;;
    esac
    web_protocol_sync=0
    if [ -e "$STATE_FILE" ] || [ -L "$STATE_FILE" ]; then
        if ! manager_state_is_valid; then backup_existing_install; err '现有 manager.json 无效；已备份原目录，停止覆盖。'; fi
        load_state
        derive_runtime_needs
        if [ "$web_schema" != 7 ] && [ "$web_schema" != 8 ] && [ "$web_schema" != 9 ] && [ "$web_schema" != 10 ] && [ "$web_schema" != 11 ] && [ "$web_schema" != 12 ] && [ "$web_schema" != 13 ]; then
            legacy_web_selection_matches || err '旧版网页命令的协议勾选与现有节点不同，未修改 VPS 配置。请刷新配置页，重新勾选需要保留的协议并复制新版命令。'
            warn '旧版网页命令只执行覆盖升级，不会同步协议勾选；请刷新页面重新生成命令。'
            overlay_install
            return 0
        fi
        web_protocol_sync=1
        capture_web_state
        web_old_enable_trojan=${ENABLE_TROJAN:-0}
        web_old_enable_anytls=$ENABLE_ANYTLS
        web_old_enable_ws=$ENABLE_WS_TLS
        web_old_enable_argo=$ENABLE_WS_ARGO
        web_old_enable_ss2022=$ENABLE_SS2022
        web_old_enable_reality=$ENABLE_VLESS_REALITY
        web_old_enable_naive=$ENABLE_NAIVE
        web_old_enable_anyreality=$ENABLE_ANYTLS_REALITY
        web_old_enable_snell_v6=$ENABLE_SNELL_V6
        web_old_enable_tuic=$ENABLE_TUIC
        web_old_tuic_congestion_control=$TUIC_CONGESTION_CONTROL
        web_old_origin_addr=$ORIGIN_ADDR
        web_old_origin_ipv6=$ORIGIN_IPV6
        web_old_tls_domain=$TLS_DOMAIN
        web_old_cert_mode=$CERT_MODE
        web_old_cf_zone_name=$CF_ZONE_NAME
        web_old_cf_token=$(cat "$CF_TOKEN_FILE" 2>/dev/null || true)
        web_old_cf_zone_id=$(cat "$CF_ZONE_ID_FILE" 2>/dev/null || true)
        web_old_argo_host=$ARGO_HOST
        web_old_argo_server=$ARGO_SERVER
        web_old_argo_tunnel_name=$ARGO_TUNNEL_NAME
        web_old_argo_token=$ARGO_TOKEN
        web_old_argo_mode=$ARGO_MODE
        web_old_reality_sni=$REALITY_SNI
        web_old_snell_v6_mode=$SNELL_V6_MODE
        web_old_node_prefix=$NODE_PREFIX
    fi

    ENABLE_ANYTLS=$(jq -r 'if .protocols.anytls == true then "1" else "0" end' "$web_cfg")
    ENABLE_WS_TLS=$(jq -r 'if .protocols.ws_tls == true then "1" else "0" end' "$web_cfg")
    ENABLE_VLESS_REALITY=$(jq -r 'if .protocols.vless_reality == true then "1" else "0" end' "$web_cfg")
    ENABLE_NAIVE=$(jq -r 'if .protocols.naive == true then "1" else "0" end' "$web_cfg")
    ENABLE_ANYTLS_REALITY=$(jq -r 'if .protocols.anytls_reality == true then "1" else "0" end' "$web_cfg")
    ENABLE_SS2022=$(jq -r 'if .schema >= 6 and .protocols.ss2022 == true then "1" else "0" end' "$web_cfg")
    SS2022_PORT=$(web_port ss2022 "${PREVIOUS_SS2022_PORT:-}")
    ENABLE_SNELL_V6=$(jq -r 'if .schema >= 9 and .protocols.snell_v6 == true then "1" else "0" end' "$web_cfg")
    SNELL_V6_PORT=$(web_port snell_v6 "${PREVIOUS_SNELL_V6_PORT:-}")
    SNELL_V6_MODE=$(jq -r '.snell_v6_mode // "default"' "$web_cfg")
    ENABLE_TUIC=$(jq -r 'if .schema >= 12 and .protocols.tuic == true then "1" else "0" end' "$web_cfg")
    TUIC_PORT=$(web_port tuic "${PREVIOUS_TUIC_PORT:-}")
    TUIC_CONGESTION_CONTROL=$(jq -r '.tuic_congestion_control // "bbr"' "$web_cfg")
    ENABLE_WS_ARGO=$(jq -r 'if .schema >= 6 and .protocols.ws_argo == true then "1" else "0" end' "$web_cfg")
    ARGO_MODE=$(jq -r '.argo_mode // "fixed"' "$web_cfg")
    ARGO_HOST=$(web_string argo_host)
    ARGO_TUNNEL_NAME=$(web_string argo_tunnel_name)
    ARGO_TOKEN=$(web_string argo_token)
    ORIGIN_ADDR=$(web_string origin_ipv4); ORIGIN_IPV6=$(web_string origin_ipv6)
    NODE_IP_MODE=$(jq -r '.node_ip_mode // "dual"' "$web_cfg")
    WEB_REQUIRE_DUAL_STACK=$(jq -r 'if .require_dual_stack == true then 1 else 0 end' "$web_cfg")
    case "$NODE_IP_MODE" in dual|ipv4|ipv6) ;; *) err '节点 IP 类型无效。' ;; esac
    WS_SERVER=$(web_ws_setting ws_server "${web_previous_ws_server:-}")
    TLS_DOMAIN=$(web_string tls_domain); WS_HOST=$(web_ws_setting ws_host "${web_previous_ws_host:-}")
    REALITY_SNI=$(web_string reality_sni); NODE_PREFIX=$(jq -r '.node_prefix // .node_label // ""' "$web_cfg")
    ANYTLS_PORT=$(web_port anytls "${PREVIOUS_ANYTLS_PORT:-}")
    WS_PORT=$(web_port ws_tls "${PREVIOUS_WS_PORT:-}")
    ARGO_PORT=$(web_port ws_argo "${PREVIOUS_ARGO_PORT:-}")
    ARGO_SERVER=$(web_ws_setting argo_server "${web_previous_argo_server:-}")
    if [ "$ARGO_MODE" = quick ]; then ARGO_HOST=""; ARGO_SERVER=""; ARGO_TUNNEL_NAME=""; ARGO_TOKEN=""; fi
    if [ "$web_schema" = 5 ] && [ "$ENABLE_WS_TLS" = 1 ]; then
        case "$(web_string ws_mode)" in
            argo) legacy_ws_server=$WS_SERVER; migrate_legacy_argo ;;
            direct|'') ;;
            *) err '不支持的旧版 WS 接入方式。' ;;
        esac
    fi
    REALITY_PORT=$(web_port vless_reality "${PREVIOUS_REALITY_PORT:-}")
    ENABLE_TROJAN=$(jq -r 'if .protocols.trojan == true then 1 else 0 end' "$web_cfg")
    TROJAN_PORT=$(web_port trojan "${PREVIOUS_TROJAN_PORT:-}")
    NAIVE_PORT=$(web_port naive "${PREVIOUS_NAIVE_PORT:-}")
    ANYREALITY_PORT=$(web_port anytls_reality "${PREVIOUS_ANYREALITY_PORT:-}")
    cert_mode=$(web_string cert_mode); CF_ZONE_NAME=$(web_string cf_zone_name)
    cf_token=$(web_string cf_token); cert_email=$(web_string cf_email); zone_id=$(web_string cf_zone_id)
    web_manual_cert_path=$(web_string manual_cert_path); web_manual_key_path=$(web_string manual_key_path)
    apply_web_protocol_policy
    case "$cert_mode" in cloudflare) CERT_MODE=cloudflare ;; http01) CERT_MODE=standalone ;; manual) CERT_MODE=manual ;; none|'') CERT_MODE=none ;; *) err '不支持的证书方式。' ;; esac

    selected_count=$((ENABLE_ANYTLS + ENABLE_WS_TLS + ENABLE_WS_ARGO + ENABLE_VLESS_REALITY + ENABLE_NAIVE + ENABLE_ANYTLS_REALITY + ENABLE_SS2022 + ENABLE_SNELL_V6 + ENABLE_TUIC + ${ENABLE_TROJAN:-0}))
    if [ "$selected_count" -eq 0 ]; then
        if [ "$web_tsubasa_enabled" = 1 ]; then
            if [ "$web_protocol_sync" = 1 ] && [ "$web_protocol_policy" = replace ] && { [ -s "$STATE_FILE" ] || [ -s /etc/sing-box/config.json ]; }; then
                err 'Tsubasa 独立于 sing-box。已有 sing-box 安装时，若只新增 Tsubasa，请选择“保留以前的协议”；覆盖模式必须至少选择一种 sing-box 协议。'
            fi
            tsubasa_install "$web_tsubasa_host" "$TSUBASA_PORT" "$web_tsubasa_network" || err 'Tsubasa 安装失败；请运行 sb-manager tsubasa logs 查看原因。'
            msg 'Tsubasa 独立安装不会修改现有 sing-box 节点。'
            tsubasa_command links
            return 0
        fi
        err '请至少选择一种 sing-box 协议或 Tsubasa VPN。'
    fi
    derive_runtime_needs
    if [ "$NEED_CERT" = 1 ] && [ "$CERT_MODE" = manual ] && [ -n "$web_manual_cert_path$web_manual_key_path" ]; then
        case "$web_manual_cert_path" in /*) ;; *) err '手动证书链必须使用 VPS 上的绝对路径。' ;; esac
        case "$web_manual_key_path" in /*) ;; *) err '手动证书私钥必须使用 VPS 上的绝对路径。' ;; esac
        [ -f "$web_manual_cert_path" ] && [ -r "$web_manual_cert_path" ] &&
            [ -f "$web_manual_key_path" ] && [ -r "$web_manual_key_path" ] || err '无法读取 VPS 上的手动证书链或私钥文件。'
    fi
    if [ "$NEED_CERT" = 1 ] && [ "$CERT_MODE" = cloudflare ] && [ -z "$cf_token" ]; then
        [ -t 0 ] || err '缺少 Cloudflare DNS API Token。请重新生成网页命令，或在 VPS 终端手动运行配置文件。'
        ask_secret 'Cloudflare DNS API Token（网页未提供；输入时不会显示）'
        cf_token=$(trim_value "$REPLY")
    fi
    if [ "$web_tsubasa_enabled" = 1 ]; then
        tsubasa_preflight "$web_tsubasa_host" "$TSUBASA_PORT" "$web_tsubasa_network"
    fi
    if [ "$web_protocol_sync" = 1 ]; then
        apply_web_selection
    else
        msg '正在使用网页选择的协议和参数启动 sing-box 安装流程……'
        install_from_config
    fi
    if [ "$web_tsubasa_enabled" = 1 ]; then
        tsubasa_install "$web_tsubasa_host" "$TSUBASA_PORT" "$web_tsubasa_network" || err 'Tsubasa 安装失败；请运行 sb-manager tsubasa logs 查看原因。'
        tsubasa_command links
    fi
}

change_tls_sni() {
    if [ "$NEED_CERT" = 0 ]; then warn '当前所选协议不使用源站 TLS 证书；Argo WS 的 TLS SNI 由 Argo 公网主机名决定。'; return 0; fi
    msg '此域名用于普通 AnyTLS、直连 VLESS + WS + TLS 和 NaiveProxy 的 TLS SNI，必须是你拥有/获准管理且有匹配证书的域名。'
    msg 'www.bing.com 只作为 Reality SNI 默认值；不能用它申请 AnyTLS / WS TLS 证书。'
    ask_value '新的 TLS 证书域名 / TLS SNI（自己的域名）' "$TLS_DOMAIN"
    new_domain=$REPLY
    valid_cert_domain "$new_domain" || { warn 'TLS 证书域名格式无效；请输入你管理的 DNS 域名，不能填写 IP 或第三方域名。'; return 0; }
    if [ "$CERT_MODE" = cloudflare ]; then
        [ -n "$CF_ZONE_NAME" ] || { warn '缺少 Cloudflare 区域主域名，请先使用菜单 12 设置 Cloudflare 绑定区域。'; return 0; }
        domain_belongs_to_zone "$new_domain" "$CF_ZONE_NAME" || { warn "新域名必须属于 Cloudflare 区域 $CF_ZONE_NAME。"; return 0; }
    fi
    msg "将为 $new_domain 使用 TLS 证书。请确保你拥有或获准管理该域名。"

    old_domain=$TLS_DOMAIN
    old_ws_host=$WS_HOST
    backup_dir=$(mktemp -d) || { warn '无法创建临时证书备份目录。'; return 0; }
    cp -p "$CERT_FILE" "$backup_dir/fullchain.pem" 2>/dev/null || true
    cp -p "$KEY_FILE" "$backup_dir/privkey.pem" 2>/dev/null || true

    TLS_DOMAIN=$new_domain
    # If WS Host was following the old TLS domain, keep the two synchronized.
    # Preserve a deliberately customized Host value.
    if [ "$WS_HOST" = "$old_domain" ]; then
        WS_HOST=$new_domain
    fi

    if [ "$CERT_MODE" = cloudflare ] && [ -s "$CF_TOKEN_FILE" ]; then
        if ! issue_cloudflare_cert "$TLS_DOMAIN"; then
            TLS_DOMAIN=$old_domain
            WS_HOST=$old_ws_host
            [ ! -s "$backup_dir/fullchain.pem" ] || cp -p "$backup_dir/fullchain.pem" "$CERT_FILE"
            [ ! -s "$backup_dir/privkey.pem" ] || cp -p "$backup_dir/privkey.pem" "$KEY_FILE"
            chown root:sing-box "$CERT_FILE" "$KEY_FILE" 2>/dev/null || true
            chmod 0644 "$CERT_FILE" 2>/dev/null || true
            chmod 0640 "$KEY_FILE" 2>/dev/null || true
            service_restart || true
            rm -rf "$backup_dir"
            warn '证书签发失败，已恢复旧证书、TLS 域名和 WS Host。请检查 Cloudflare Token 权限、Zone ID 和 DNS。'
            return 0
        fi
    elif [ "$CERT_MODE" = standalone ]; then
        if ! issue_http_cert "$TLS_DOMAIN"; then
            TLS_DOMAIN=$old_domain
            WS_HOST=$old_ws_host
            [ ! -s "$backup_dir/fullchain.pem" ] || cp -p "$backup_dir/fullchain.pem" "$CERT_FILE"
            [ ! -s "$backup_dir/privkey.pem" ] || cp -p "$backup_dir/privkey.pem" "$KEY_FILE"
            chown root:sing-box "$CERT_FILE" "$KEY_FILE" 2>/dev/null || true
            chmod 0644 "$CERT_FILE" 2>/dev/null || true
            chmod 0640 "$KEY_FILE" 2>/dev/null || true
            service_restart || true
            rm -rf "$backup_dir"
            warn 'HTTP-01 证书签发失败，已恢复旧证书、TLS 域名和 WS Host。请检查域名解析和 TCP 80 端口。'
            return 0
        fi
    else
        if ! cert_matches_domain "$CERT_FILE" "$TLS_DOMAIN"; then
            TLS_DOMAIN=$old_domain
            WS_HOST=$old_ws_host
            rm -rf "$backup_dir"
            warn '现有证书不包含这个域名。请先更换证书，或使用 Cloudflare / HTTP 自动证书签发。'
            return 0
        fi
    fi

    if ! build_config; then
        TLS_DOMAIN=$old_domain
        WS_HOST=$old_ws_host
        [ ! -s "$backup_dir/fullchain.pem" ] || cp -p "$backup_dir/fullchain.pem" "$CERT_FILE"
        [ ! -s "$backup_dir/privkey.pem" ] || cp -p "$backup_dir/privkey.pem" "$KEY_FILE"
        chown root:sing-box "$CERT_FILE" "$KEY_FILE" 2>/dev/null || true
        chmod 0644 "$CERT_FILE" 2>/dev/null || true
        chmod 0640 "$KEY_FILE" 2>/dev/null || true
        service_restart || true
        rm -rf "$backup_dir"
        warn '新 TLS 配置应用失败，已恢复旧证书、TLS 域名和 WS Host。'
        return 0
    fi
    rm -rf "$backup_dir"
    msg "TLS SNI 已更新为：$TLS_DOMAIN"
    msg "WS HTTP Host 当前为：$WS_HOST（若原来跟随 TLS 域名，已自动同步）"
    # Refresh share links and the generated Naive client JSON with the new SNI.
    show_nodes
}

change_cloudflare_zone() {
    if [ "$CERT_MODE" != cloudflare ]; then
        warn '当前证书模式不是 Cloudflare DNS-01。请先使用 Cloudflare DNS-01 申请证书，才能修改 Cloudflare 绑定区域。'
        return 0
    fi
    cf_token_exists=0
    [ ! -s "$CF_TOKEN_FILE" ] || cf_token_exists=1

    msg '修改 Cloudflare 绑定域名会重新申请 TLS 证书。脚本只管理 ACME 验证 TXT 记录，不会自动修改 A/AAAA 解析记录。'
    msg 'Token 必须具有新区域的 Zone:DNS:Edit 权限；若 Token 只授权旧区域，申请会失败。'
    ask_value '新的 Cloudflare DNS 区域主域名（例如 example.com）' "$CF_ZONE_NAME"
    new_zone=$(trim_value "$REPLY")
    new_zone=${new_zone:-$CF_ZONE_NAME}
    valid_cert_domain "$new_zone" || { warn 'Cloudflare 区域域名无效。'; return 0; }

    ask_value '已解析到本机的完整域名（留空使用根域名）' "$new_zone"
    new_cert_domain=$(trim_value "$REPLY")
    new_cert_domain=${new_cert_domain:-$new_zone}
    valid_cert_domain "$new_cert_domain" || { warn 'TLS 证书域名无效；不能填写 IP。'; return 0; }
    domain_belongs_to_zone "$new_cert_domain" "$new_zone" || {
        warn "证书域名 $new_cert_domain 不属于 Cloudflare 区域 $new_zone。"
        return 0
    }

    # Keep a custom WS Host only if it remains within the new zone.
    # If it was following the old TLS hostname (or falls outside the new zone),
    # automatically follow the new TLS certificate hostname.
    if [ "$WS_HOST" = "$TLS_DOMAIN" ] || ! domain_belongs_to_zone "$WS_HOST" "$new_zone"; then
        new_ws_host=$new_cert_domain
    else
        new_ws_host=$WS_HOST
    fi
    msg "新的 WS HTTP Host 将设置为：$new_ws_host"
    msg '如需自定义直连 WS 的 HTTP Host，可在管理菜单 11 修改。'

    if [ "$new_zone" = "$CF_ZONE_NAME" ]; then
        current_zone_id=$(cat "$CF_ZONE_ID_FILE" 2>/dev/null || true)
    else
        current_zone_id=""
    fi
    ask_value '新 Cloudflare Zone ID（留空保留当前；输入 - 自动查询）' "$current_zone_id"
    new_zone_id_input=$(trim_value "$REPLY")
    if [ "$new_zone_id_input" = '-' ]; then
        new_zone_id=""
    elif [ -z "$new_zone_id_input" ]; then
        new_zone_id=$current_zone_id
    else
        new_zone_id=$new_zone_id_input
    fi
    if [ -n "$new_zone_id" ]; then
        case "$new_zone_id" in *[!A-Fa-f0-9]*) warn 'Zone ID 必须是 32 位十六进制字符串。'; return 0 ;; esac
        [ "${#new_zone_id}" -eq 32 ] || { warn 'Zone ID 必须是 32 位十六进制字符串，或留空自动查询。'; return 0; }
    fi
    ask_secret '新的 Cloudflare DNS API Token（留空保留当前 Token；若当前缺失则必须填写）'
    new_cf_token=$(trim_value "$REPLY")
    if [ -z "$new_cf_token" ] && [ "$cf_token_exists" -eq 0 ]; then
        warn '当前没有保存 Cloudflare DNS API Token；必须输入新 Token 才能申请证书。'
        return 0
    fi

    msg "将为 $new_cert_domain 使用 Cloudflare DNS-01 签发 TLS 证书。Zone ID 可自动查询；DNS API Token 留空则沿用当前 Token。"

    backup_dir=$(umask 077; mktemp -d) || { warn '无法创建临时证书备份目录。'; return 0; }
    if [ -f "$CERT_FILE" ] && ! cp -p "$CERT_FILE" "$backup_dir/fullchain.pem"; then rm -rf "$backup_dir"; warn '无法备份当前证书；未修改 Cloudflare 设置。'; return 0; fi
    if [ -f "$KEY_FILE" ] && ! cp -p "$KEY_FILE" "$backup_dir/privkey.pem"; then rm -rf "$backup_dir"; warn '无法备份当前私钥；未修改 Cloudflare 设置。'; return 0; fi
    if [ -f "$CF_ZONE_ID_FILE" ] && ! cp -p "$CF_ZONE_ID_FILE" "$backup_dir/zone-id"; then rm -rf "$backup_dir"; warn '无法备份当前 Zone ID；未修改 Cloudflare 设置。'; return 0; fi
    if [ -f "$CF_TOKEN_FILE" ] && ! cp -p "$CF_TOKEN_FILE" "$backup_dir/cloudflare.token"; then rm -rf "$backup_dir"; warn '无法备份当前 Cloudflare Token；未修改 Cloudflare 设置。'; return 0; fi

    old_zone=$CF_ZONE_NAME
    old_tls_domain=$TLS_DOMAIN
    old_ws_host=$WS_HOST
    old_ws_server=$WS_SERVER
    old_preferred_ip=$PREFERRED_IP

    if ! write_cf_credentials_for_add "$new_cf_token" "$new_zone_id"; then
        if [ -s "$backup_dir/zone-id" ]; then cp -p "$backup_dir/zone-id" "$CF_ZONE_ID_FILE"; else rm -f "$CF_ZONE_ID_FILE"; fi
        if [ -s "$backup_dir/cloudflare.token" ]; then cp -p "$backup_dir/cloudflare.token" "$CF_TOKEN_FILE"; else rm -f "$CF_TOKEN_FILE"; fi
        rm -rf "$backup_dir"
        warn '无法安全写入新的 Cloudflare 凭据；已恢复原凭据。'
        return 0
    fi
    CF_ZONE_NAME=$new_zone
    TLS_DOMAIN=$new_cert_domain
    WS_HOST=$new_ws_host
    if [ "$WS_SERVER" = "$old_tls_domain" ]; then
        WS_SERVER=$new_cert_domain
        PREFERRED_IP=$new_cert_domain
    fi

    if ! issue_cloudflare_cert "$TLS_DOMAIN"; then
        CF_ZONE_NAME=$old_zone
        TLS_DOMAIN=$old_tls_domain
        WS_HOST=$old_ws_host
        WS_SERVER=$old_ws_server
        PREFERRED_IP=$old_preferred_ip
        if [ -s "$backup_dir/fullchain.pem" ]; then cp -p "$backup_dir/fullchain.pem" "$CERT_FILE"; fi
        if [ -s "$backup_dir/privkey.pem" ]; then cp -p "$backup_dir/privkey.pem" "$KEY_FILE"; fi
        if [ -s "$backup_dir/zone-id" ]; then cp -p "$backup_dir/zone-id" "$CF_ZONE_ID_FILE"; else rm -f "$CF_ZONE_ID_FILE"; fi
        if [ -s "$backup_dir/cloudflare.token" ]; then cp -p "$backup_dir/cloudflare.token" "$CF_TOKEN_FILE"; else rm -f "$CF_TOKEN_FILE"; fi
        chown root:sing-box "$CERT_FILE" "$KEY_FILE" 2>/dev/null || true
        chmod 0644 "$CERT_FILE" 2>/dev/null || true
        chmod 0640 "$KEY_FILE" 2>/dev/null || true
        service_restart || true
        rm -rf "$backup_dir"
        warn 'Cloudflare 区域/域名修改失败，已恢复原证书和原设置。请检查 Token 是否授权新区域、Zone ID 是否正确、DNS 是否托管在 Cloudflare。'
        return 0
    fi

    if ! build_config; then
        CF_ZONE_NAME=$old_zone
        TLS_DOMAIN=$old_tls_domain
        WS_HOST=$old_ws_host
        WS_SERVER=$old_ws_server
        PREFERRED_IP=$old_preferred_ip
        if [ -s "$backup_dir/fullchain.pem" ]; then cp -p "$backup_dir/fullchain.pem" "$CERT_FILE"; fi
        if [ -s "$backup_dir/privkey.pem" ]; then cp -p "$backup_dir/privkey.pem" "$KEY_FILE"; fi
        if [ -s "$backup_dir/zone-id" ]; then cp -p "$backup_dir/zone-id" "$CF_ZONE_ID_FILE"; else rm -f "$CF_ZONE_ID_FILE"; fi
        if [ -s "$backup_dir/cloudflare.token" ]; then cp -p "$backup_dir/cloudflare.token" "$CF_TOKEN_FILE"; else rm -f "$CF_TOKEN_FILE"; fi
        chown root:sing-box "$CERT_FILE" "$KEY_FILE" 2>/dev/null || true
        chmod 0644 "$CERT_FILE" 2>/dev/null || true
        chmod 0640 "$KEY_FILE" 2>/dev/null || true
        service_restart || true
        rm -rf "$backup_dir"
        warn '新配置未能应用，已恢复原 Cloudflare 区域、证书和节点设置。'
        return 0
    fi
    rm -rf "$backup_dir"
    show_nodes
    msg 'Cloudflare 绑定区域、TLS 证书域名和 WS Host 已更新。'
}

change_reality_sni() {
    if [ "$ENABLE_VLESS_REALITY" = 0 ] && [ "$ENABLE_ANYTLS_REALITY" = 0 ]; then warn '当前没有安装 Reality 协议。'; return 0; fi
    ask_value '新的 Reality SNI / 握手目标域名' "$REALITY_SNI"
    new_sni=$REPLY
    valid_domain "$new_sni" || { warn '域名格式无效。'; return; }
    old_sni=$REALITY_SNI
    REALITY_SNI=$new_sni
    if ! build_config; then
        REALITY_SNI=$old_sni
        return 0
    fi
    msg "Reality SNI 已更新：VLESS Reality 和 AnyTLS + Reality 现在共用 $REALITY_SNI"
    show_nodes
}

change_preferred_ip() {
    [ "$ENABLE_WS_TLS" = 1 ] || { warn '当前未安装 VLESS + WS。'; return 0; }
    ask_value '新的 VLESS WS TLS 单一连接地址（IPv4 / IPv6 / 域名；输入 - 恢复证书域名）' "$WS_SERVER"
    new_ws_server=$REPLY
    if [ "$new_ws_server" = "-" ]; then
        new_ws_server=""
    fi
    if [ -z "$new_ws_server" ]; then
        WS_SERVER=$TLS_DOMAIN
        PREFERRED_IP=""
        PREFERRED_IPV6=""
        save_state
        show_nodes
        msg "WS TLS 连接地址已恢复为证书域名：$TLS_DOMAIN"
        return 0
    fi

    case "$new_ws_server" in
        *:*)
            ipv6_kernel_enabled || { warn '系统内核未启用 IPv6。'; return; }
            valid_ipv6_address "$new_ws_server" || { warn 'IPv6 地址格式无效，或服务器没有到该地址的 IPv6 路由。'; return; }
            PREFERRED_IP=""
            PREFERRED_IPV6=$new_ws_server
            ;;
        *)
            valid_main_address "$new_ws_server" || { warn 'IPv4 地址 / 域名格式无效。'; return; }
            PREFERRED_IP=$new_ws_server
            PREFERRED_IPV6=""
            ;;
    esac

    WS_SERVER=$new_ws_server
    save_state
    show_nodes
}

change_argo_address() {
    [ "$ARGO_MODE" = fixed ] || { warn '临时隧道使用当前分配的域名。执行
sb-manager nodes'; return 0; }
    ask_value '新的 Argo 连接地址（IPv4 / IPv6 / 域名；输入 - 恢复 Public Hostname）' "$ARGO_SERVER"
    new_argo_server=$(trim_value "$REPLY")
    [ "$new_argo_server" != '-' ] || new_argo_server=$ARGO_HOST
    case "$new_argo_server" in
        *:*) valid_ipv6_literal "$new_argo_server" || { warn 'IPv6 地址格式无效。'; return 0; } ;;
        *) valid_main_address "$new_argo_server" || { warn 'IPv4 地址 / 域名格式无效。'; return 0; } ;;
    esac
    old_argo_server=$ARGO_SERVER
    ARGO_SERVER=$new_argo_server
    if ! save_state; then ARGO_SERVER=$old_argo_server; return 0; fi
    show_nodes
}

change_argo_binding() {
    [ "$ENABLE_WS_ARGO" = 1 ] || {
        warn '当前未启用 VLESS + WS 固定 Argo Tunnel。'
        return 0
    }
    [ "$ARGO_MODE" = fixed ] || { warn '临时隧道域名由 Cloudflare 分配。需要切换到固定隧道时，请使用网页重新同步。'; return 0; }
    old_argo_token_exists=0
    [ ! -s "$ARGO_TOKEN_FILE" ] || old_argo_token_exists=1

    msg '修改固定 Tunnel 的 Public Hostname、备注名或轮换 Token。'
    msg 'Token 留空表示保留当前 Token；不会显示或回显现有 Token。'
    old_argo_host=$ARGO_HOST
    old_argo_name=$ARGO_TUNNEL_NAME
    old_argo_server=$ARGO_SERVER
    backup_dir=$(mktemp -d) || { warn '无法创建临时备份目录。'; return 0; }
    if [ "$old_argo_token_exists" -eq 1 ] && ! cp -p "$ARGO_TOKEN_FILE" "$backup_dir/cloudflared.token"; then
        rm -rf "$backup_dir"
        warn '无法备份当前 Tunnel Token；没有修改任何配置。'
        return 0
    fi

    ask_value '新的固定 Tunnel Public Hostname' "$ARGO_HOST"
    new_argo_host=$(trim_value "$REPLY")
    valid_cert_domain "$new_argo_host" || {
        rm -rf "$backup_dir"
        warn 'Public Hostname 格式无效；请输入你在 Cloudflare 管理的域名，例如 ws.example.com。'
        return 0
    }
    ask_value 'Tunnel 备注名（留空保持；输入 - 清除备注）' "$ARGO_TUNNEL_NAME"
    new_argo_name=$(normalize_tunnel_name "$REPLY")
    [ "$new_argo_name" = '-' ] && new_argo_name=""
    ask_secret '新的 Cloudflare Tunnel Token（留空保留当前 Token；若当前缺失则必须填写）'
    new_argo_token=$(trim_value "$REPLY")
    if [ -z "$new_argo_token" ] && [ "$old_argo_token_exists" -eq 0 ]; then
        rm -rf "$backup_dir"
        warn '当前 Tunnel Token 缺失；必须输入新的 Tunnel Token。'
        return 0
    fi
    if [ -n "$new_argo_token" ] && ! valid_argo_token "$new_argo_token"; then
        rm -rf "$backup_dir"
        warn '新 Tunnel Token 格式无效；没有修改任何配置。'
        return 0
    fi

    ARGO_HOST=$new_argo_host
    ARGO_TUNNEL_NAME=$new_argo_name
    if [ -z "$old_argo_server" ] || [ "$old_argo_server" = "$old_argo_host" ]; then
        ARGO_SERVER=$new_argo_host
        PREFERRED_IP=""
        PREFERRED_IPV6=""
    fi

    if [ -n "$new_argo_token" ]; then
        if ! write_argo_token_file "$new_argo_token"; then
            ARGO_HOST=$old_argo_host
            ARGO_TUNNEL_NAME=$old_argo_name
            ARGO_SERVER=$old_argo_server
            rm -rf "$backup_dir"
            warn '新 Token 无法安全写入；原配置保持不变。'
            return 0
        fi
        if ! start_cloudflared_service; then
            if [ "$old_argo_token_exists" -eq 1 ]; then cp -p "$backup_dir/cloudflared.token" "$ARGO_TOKEN_FILE"; else rm -f "$ARGO_TOKEN_FILE"; fi
            chown root:sing-box "$ARGO_TOKEN_FILE" 2>/dev/null || true
            chmod 0640 "$ARGO_TOKEN_FILE" 2>/dev/null || true
            start_cloudflared_service >/dev/null 2>&1 || true
            ARGO_HOST=$old_argo_host
            ARGO_TUNNEL_NAME=$old_argo_name
            ARGO_SERVER=$old_argo_server
            rm -rf "$backup_dir"
            warn 'Tunnel 服务重启失败，已恢复本机旧 Token 文件和旧节点参数。若你已在 Cloudflare 控制台执行 Rotate Token，旧 Token 可能已失效，请重新输入新 Token。'
            return 0
        fi
        sleep 3
        if [ "$SERVICE_KIND" = systemd ]; then
            if ! systemctl is-active --quiet "$CLOUDFLARED_SERVICE"; then
                if [ "$old_argo_token_exists" -eq 1 ]; then cp -p "$backup_dir/cloudflared.token" "$ARGO_TOKEN_FILE"; else rm -f "$ARGO_TOKEN_FILE"; fi
                chown root:sing-box "$ARGO_TOKEN_FILE" 2>/dev/null || true
                chmod 0640 "$ARGO_TOKEN_FILE" 2>/dev/null || true
                start_cloudflared_service >/dev/null 2>&1 || true
                ARGO_HOST=$old_argo_host
                ARGO_TUNNEL_NAME=$old_argo_name
                ARGO_SERVER=$old_argo_server
                rm -rf "$backup_dir"
                warn '新 Token 启动后服务未处于 active，已恢复本机旧 Token 文件和旧节点参数。若 Cloudflare 已轮换 Token，旧 Token 可能已失效。'
                return 0
            fi
        elif [ "$SERVICE_KIND" = openrc ]; then
            if ! rc-service "$CLOUDFLARED_SERVICE" status >/dev/null 2>&1; then
                if [ "$old_argo_token_exists" -eq 1 ]; then cp -p "$backup_dir/cloudflared.token" "$ARGO_TOKEN_FILE"; else rm -f "$ARGO_TOKEN_FILE"; fi
                chown root:sing-box "$ARGO_TOKEN_FILE" 2>/dev/null || true
                chmod 0640 "$ARGO_TOKEN_FILE" 2>/dev/null || true
                start_cloudflared_service >/dev/null 2>&1 || true
                ARGO_HOST=$old_argo_host
                ARGO_TUNNEL_NAME=$old_argo_name
                ARGO_SERVER=$old_argo_server
                rm -rf "$backup_dir"
                warn '新 Token 启动后 OpenRC 服务未运行，已恢复本机旧 Token 文件和旧节点参数。若 Cloudflare 已轮换 Token，旧 Token 可能已失效。'
                return 0
            fi
        fi
    fi

    if ! save_state; then
        if [ "$old_argo_token_exists" -eq 1 ]; then cp -p "$backup_dir/cloudflared.token" "$ARGO_TOKEN_FILE"; else rm -f "$ARGO_TOKEN_FILE"; fi
        chown root:sing-box "$ARGO_TOKEN_FILE" 2>/dev/null || true
        chmod 0640 "$ARGO_TOKEN_FILE" 2>/dev/null || true
        start_cloudflared_service >/dev/null 2>&1 || true
        ARGO_HOST=$old_argo_host
        ARGO_TUNNEL_NAME=$old_argo_name
        ARGO_SERVER=$old_argo_server
        rm -rf "$backup_dir"
        warn '保存管理状态失败；已尽力恢复旧 Token 和节点参数。'
        return 0
    fi

    rm -rf "$backup_dir"
    show_nodes
    if [ "$old_argo_host" != "$ARGO_HOST" ]; then
        msg "Public Hostname 已更新为 $ARGO_HOST。请在 Cloudflare Zero Trust 的该 Tunnel 中同步添加/修改 Public Hostname，并将 Service URL 指向 http://127.0.0.1:$ARGO_PORT。"
    fi
    if [ -n "$new_argo_token" ]; then
        msg '新 Tunnel Token 已写入受限权限文件并重启 cloudflared。请在 Cloudflare 控制台确认 Connector 状态为 Healthy。'
    else
        msg 'Tunnel 节点参数已保存；现有 Token 保持不变。'
    fi
}

change_ws_host() {
    [ "$ENABLE_WS_TLS" = 1 ] || { warn '当前未安装直连 WS；Argo 的 Host 由 Public Hostname 决定。'; return 0; }
    msg 'WS HTTP Host 是 WebSocket HTTP 请求头，不是 TLS SNI。默认建议与 TLS 证书域名相同。'
    ask_value '新的 VLESS WS HTTP Host（留空保持；输入 - 恢复默认域名）' "$WS_HOST"
    new_host=$(trim_value "$REPLY")
    [ "$new_host" = '-' ] && new_host=$TLS_DOMAIN
    valid_domain "$new_host" || { warn '域名格式无效。'; return; }
    old_host=$WS_HOST
    WS_HOST=$new_host
    if ! save_state; then WS_HOST=$old_host; warn '保存 WS Host 失败，原值保持不变。'; return 0; fi
    show_nodes
}


change_single_port() {
    selected_choice=${1:-}
    if [ -z "$selected_choice" ]; then
        printf '\n当前协议端口：\n'
        printf '9. Trojan              %s/tcp\n' "$TROJAN_PORT"
        printf '1. AnyTLS              %s/tcp\n' "$ANYTLS_PORT"
        printf '2. VLESS + WS + TLS 直连 %s/tcp\n' "$WS_PORT"
        printf '3. VLESS + Reality     %s/tcp\n' "$REALITY_PORT"
        printf '4. NaiveProxy          %s/tcp\n' "$NAIVE_PORT"
        printf '5. AnyTLS + Reality    %s/tcp\n' "$ANYREALITY_PORT"
        printf '6. VLESS + WS + TLS Argo %s/tcp（本机）\n' "$ARGO_PORT"
        printf '7. Shadowsocks 2022     %s/tcp + udp\n' "$SS2022_PORT"
        printf '8. Snell v6             %s/tcp\n' "$SNELL_V6_PORT"
        printf '10. TUIC v5             %s/udp\n' "$TUIC_PORT"
        printf '0. 返回\n'
        printf '请选择要修改端口的单个节点：'
        IFS= read -r selected_choice || selected_choice=0
    fi

    case "$selected_choice" in
        9)
            [ "${ENABLE_TROJAN:-0}" = 1 ] || { warn '当前未安装 Trojan。'; return 0; }
            selected_name=Trojan
            selected_current=$TROJAN_PORT
            other_ports="$ANYTLS_PORT $WS_PORT $REALITY_PORT $NAIVE_PORT $ANYREALITY_PORT $ARGO_PORT $SS2022_PORT $SNELL_V6_PORT $TUIC_PORT"
            selected_kind=range
            ;;
        1)
            [ "$ENABLE_ANYTLS" = 1 ] || { warn '当前未安装 AnyTLS。'; return 0; }
            selected_name='AnyTLS'
            selected_current=$ANYTLS_PORT
            other_ports="$SS2022_PORT $ARGO_PORT $WS_PORT $REALITY_PORT $NAIVE_PORT $ANYREALITY_PORT $SNELL_V6_PORT"
            selected_kind=range
            ;;
        2)
            [ "$ENABLE_WS_TLS" = 1 ] || { warn '当前未安装 VLESS + WS + TLS。'; return 0; }
            selected_name='VLESS + WS + TLS'
            selected_current=$WS_PORT
            other_ports="$SS2022_PORT $ARGO_PORT $ANYTLS_PORT $REALITY_PORT $NAIVE_PORT $ANYREALITY_PORT $SNELL_V6_PORT"
            selected_kind=ws
            ;;
        6)
            [ "$ENABLE_WS_ARGO" = 1 ] || { warn '当前未安装 Argo WS。'; return 0; }
            selected_name='VLESS + WS + TLS Argo'
            selected_current=$ARGO_PORT
            other_ports="$SS2022_PORT $ANYTLS_PORT $WS_PORT $REALITY_PORT $NAIVE_PORT $ANYREALITY_PORT $SNELL_V6_PORT"
            selected_kind=argo
            ;;
        3)
            [ "$ENABLE_VLESS_REALITY" = 1 ] || { warn '当前未安装 VLESS + Reality。'; return 0; }
            selected_name='VLESS + Reality'
            selected_current=$REALITY_PORT
            other_ports="$SS2022_PORT $ARGO_PORT $ANYTLS_PORT $WS_PORT $NAIVE_PORT $ANYREALITY_PORT $SNELL_V6_PORT"
            selected_kind=range
            ;;
        4)
            [ "$ENABLE_NAIVE" = 1 ] || { warn '当前未安装 NaiveProxy。'; return 0; }
            selected_name='NaiveProxy'
            selected_current=$NAIVE_PORT
            other_ports="$SS2022_PORT $ARGO_PORT $ANYTLS_PORT $WS_PORT $REALITY_PORT $ANYREALITY_PORT $SNELL_V6_PORT"
            selected_kind=range
            ;;
        5)
            [ "$ENABLE_ANYTLS_REALITY" = 1 ] || { warn '当前未安装 AnyTLS + Reality。'; return 0; }
            selected_name='AnyTLS + Reality'
            selected_current=$ANYREALITY_PORT
            other_ports="$SS2022_PORT $ARGO_PORT $ANYTLS_PORT $WS_PORT $REALITY_PORT $NAIVE_PORT $SNELL_V6_PORT"
            selected_kind=range
            ;;
        7)
            [ "$ENABLE_SS2022" = 1 ] || { warn '当前未安装 Shadowsocks 2022。'; return 0; }
            selected_name='Shadowsocks 2022'
            selected_current=$SS2022_PORT
            other_ports="$ARGO_PORT $ANYTLS_PORT $WS_PORT $REALITY_PORT $NAIVE_PORT $ANYREALITY_PORT $SNELL_V6_PORT"
            selected_kind=ss2022
            ;;
        8)
            [ "$ENABLE_SNELL_V6" = 1 ] || { warn '当前未安装 Snell v6。'; return 0; }
            selected_name='Snell v6'
            selected_current=$SNELL_V6_PORT
            other_ports="$ARGO_PORT $ANYTLS_PORT $WS_PORT $REALITY_PORT $NAIVE_PORT $ANYREALITY_PORT $SS2022_PORT $TUIC_PORT"
            selected_kind=range
            ;;
        10)
            [ "$ENABLE_TUIC" = 1 ] || { warn '当前未安装 TUIC v5。'; return 0; }
            selected_name='TUIC v5'
            selected_current=$TUIC_PORT
            other_ports="$ARGO_PORT $ANYTLS_PORT $WS_PORT $REALITY_PORT $NAIVE_PORT $ANYREALITY_PORT $SS2022_PORT $SNELL_V6_PORT $TUIC_PORT"
            selected_kind=tuic
            ;;
        0) return 0 ;;
        *) warn '无效选择。'; return 0 ;;
    esac

    [ "$selected_choice" = 9 ] || other_ports="$other_ports ${TROJAN_PORT:-}"
    selected_udp=0
    selected_transport=tcp
    if [ "$selected_kind" = ss2022 ]; then selected_udp=1; selected_transport='tcp + udp'; fi
    if [ "$selected_kind" = tuic ]; then selected_udp=1; selected_transport='udp'; fi
    printf '\n当前 %s 端口：%s/%s\n' "$selected_name" "$selected_current" "$selected_transport"
    if [ "$selected_kind" = ws ]; then
        msg '直连 Cloudflare 橙云 WS TLS 端口请使用 443、2053、2083、2087、2096 或 8443。'
        ask_value '输入新端口（留空自动随机）' ''
    elif [ "$selected_kind" = argo ]; then
        if [ "$ARGO_MODE" = quick ]; then
            msg '临时隧道会用新的本机端口重新注册。请刷新并导入新节点。'
        else
            msg '修改本机端口后，请在 Cloudflare 更新固定 Tunnel 的 Service URL。'
        fi
        ask_value '输入新的本机 WS 端口（留空自动随机）' ''
    elif [ "$selected_kind" = range ] || [ "$selected_kind" = ss2022 ] || [ "$selected_kind" = tuic ]; then
        ask_value '输入新端口（1024–65535；留空自动随机）' ''
    fi
    requested_port=$(trim_value "$REPLY")

    if [ -n "$requested_port" ]; then
        if ! valid_port "$requested_port"; then
            warn '端口必须是 1024–65535 的整数；没有修改任何配置。'
            return 0
        fi
        requested_port=$(printf '%s\n' "$requested_port" | sed 's/^0*//')
        if [ "$requested_port" = "$selected_current" ]; then
            msg "$selected_name 已经使用端口 $selected_current，无需修改。"
            return 0
        fi

        case " $other_ports " in
            *" $requested_port "*)
                warn "端口 $requested_port 已被本脚本的其他协议使用；将为 $selected_name 自动选择备用端口。"
                requested_port=""
                ;;
        esac
    fi

    if [ -n "$requested_port" ] && check_udp_port="$selected_udp" port_listening "$requested_port"; then
        warn "端口 $requested_port 已被其他进程监听；将为 $selected_name 自动选择备用端口。"
        requested_port=""
    fi

    if [ -z "$requested_port" ]; then
        if [ "$selected_kind" = ws ]; then
            if ! selected_new_port=$(pick_random_ws_port $other_ports "$selected_current"); then
                warn '没有可用的 Cloudflare WS TLS 代理端口（2053、2083、2087、2096、8443）；原配置保持不变。'
                return 0
            fi
        else
            if ! selected_new_port=$(check_udp_port="$selected_udp" pick_random_range_port "${NODE_PORT_MIN:-10000}" "${NODE_PORT_MAX:-65535}" $other_ports "$selected_current"); then
                warn "无法为 $selected_name 找到空闲端口；原配置保持不变。"
                return 0
            fi
        fi
        msg "$selected_name 的新端口已自动分配：$selected_new_port/$selected_transport"
    else
        selected_new_port=$requested_port
    fi

    if [ "$selected_kind" = ws ]; then
        case " 443 2053 2083 2087 2096 8443 " in
            *" $selected_new_port "*) ;;
            *)
                warn "端口 $selected_new_port 不在 Cloudflare 橙云 HTTPS 代理端口列表内；仅适合 DNS Only/直连，橙云代理可能无法连接。"
                ;;
        esac
    fi

    old_selected_port=$selected_current
    case "$selected_choice" in
        9) TROJAN_PORT=$selected_new_port ;;
        1) ANYTLS_PORT=$selected_new_port ;;
        2) WS_PORT=$selected_new_port ;;
        6) ARGO_PORT=$selected_new_port ;;
        7) SS2022_PORT=$selected_new_port ;;
        8) SNELL_V6_PORT=$selected_new_port ;;
        10) TUIC_PORT=$selected_new_port ;;
        3) REALITY_PORT=$selected_new_port ;;
        4) NAIVE_PORT=$selected_new_port ;;
        5) ANYREALITY_PORT=$selected_new_port ;;
    esac

    msg "正在仅修改 $selected_name 端口，并检查完整 sing-box 配置……"
    argo_port_update=0
    if [ "$selected_kind" = argo ] && [ "$ARGO_MODE" = quick ]; then argo_port_update=1; fi
    if ! argo_installing=$argo_port_update build_config; then
        case "$selected_choice" in
            9) TROJAN_PORT=$old_selected_port ;;
            1) ANYTLS_PORT=$old_selected_port ;;
            2) WS_PORT=$old_selected_port ;;
            6) ARGO_PORT=$old_selected_port ;;
            7) SS2022_PORT=$old_selected_port ;;
            8) SNELL_V6_PORT=$old_selected_port ;;
            10) TUIC_PORT=$old_selected_port ;;
            3) REALITY_PORT=$old_selected_port ;;
            4) NAIVE_PORT=$old_selected_port ;;
            5) ANYREALITY_PORT=$old_selected_port ;;
        esac
        warn "$selected_name 端口修改失败；已恢复原端口 $old_selected_port，其他节点参数未修改。"
        return 0
    fi

    msg "$selected_name 端口修改成功：$old_selected_port → $selected_new_port"
    show_nodes
    if [ "$selected_choice" = 6 ]; then argo_connection_info; else msg '请同步更新系统防火墙、云安全组及 NAT 服务商公网端口映射。'; fi
}
change_ports() {
    [ "$ENABLE_WS_ARGO" = 0 ] || printf 'Argo 本机端口：%s/tcp\n' "$ARGO_PORT"
    [ "$ENABLE_SS2022" = 0 ] || printf 'Shadowsocks 2022 端口：%s/tcp + udp\n' "$SS2022_PORT"
    printf '当前端口：AnyTLS=%s, WS+TLS=%s, VLESS Reality=%s, NaiveProxy=%s, AnyTLS Reality=%s, Snell v6=%s, TUIC UDP=%s\n' "$ANYTLS_PORT" "$WS_PORT" "$REALITY_PORT" "$NAIVE_PORT" "$ANYREALITY_PORT" "$SNELL_V6_PORT" "$TUIC_PORT"
    old_trojan=${TROJAN_PORT:-}
    PREVIOUS_TROJAN_PORT=$old_trojan
    old_anytls=$ANYTLS_PORT
    old_ws=$WS_PORT
    old_argo=$ARGO_PORT
    old_ss2022=$SS2022_PORT
    old_snell_v6=$SNELL_V6_PORT
    old_tuic=$TUIC_PORT
    old_reality=$REALITY_PORT
    old_naive=$NAIVE_PORT
    old_anyreality=$ANYREALITY_PORT
    PREVIOUS_ANYTLS_PORT=$old_anytls
    PREVIOUS_WS_PORT=$old_ws
    PREVIOUS_ARGO_PORT=$old_argo
    PREVIOUS_SS2022_PORT=$old_ss2022
    PREVIOUS_SNELL_V6_PORT=$old_snell_v6
    PREVIOUS_TUIC_PORT=$old_tuic
    PREVIOUS_REALITY_PORT=$old_reality
    PREVIOUS_NAIVE_PORT=$old_naive
    PREVIOUS_ANYREALITY_PORT=$old_anyreality
    ask_ports
    assign_ports
    argo_port_update=0
    if [ "$ARGO_MODE" = quick ] && [ "$ARGO_PORT" != "$old_argo" ]; then argo_port_update=1; fi
    if ! argo_installing=$argo_port_update build_config; then
        TROJAN_PORT=$old_trojan
        ANYTLS_PORT=$old_anytls
        WS_PORT=$old_ws
        ARGO_PORT=$old_argo
        SS2022_PORT=$old_ss2022
        SNELL_V6_PORT=$old_snell_v6
        TUIC_PORT=$old_tuic
        REALITY_PORT=$old_reality
        NAIVE_PORT=$old_naive
        ANYREALITY_PORT=$old_anyreality
        return 0
    fi
    show_nodes
    if [ "$ENABLE_WS_ARGO" = 1 ] && [ "$ARGO_PORT" != "$old_argo" ]; then argo_connection_info; fi
    msg '请同步修改其他已安装直连协议的云安全组、系统防火墙和 NAT 映射。'
}

node_ip_origin() {
    family=$1
    current_address=$2
    route_source=$(native_route_source "$family")
    if [ -z "$route_source" ]; then
        warn "缺少原生 IPv$family 路由，请检查 VPS 网络配置与服务商支持。" >&2
        return 1
    fi
    if [ "$current_address" = auto ]; then current_address=""; fi
    if [ -z "$current_address" ]; then
        current_address=$(detect_origin_ip "$family" "$route_source")
    fi
    if [ -z "$current_address" ] && [ "$family" = 4 ] && [ "${3:-}" = allow-egress ]; then
        if valid_ipv4_address "$route_source" && first_public_subscription_ip "$route_source" >/dev/null; then
            current_address=$route_source
            msg "检测到本机 IPv4 路由源地址：$current_address" >&2
        else
            for ipv4_lookup_url in https://api.ipify.org https://ipv4.icanhazip.com; do
                ipv4_candidate=$(curl -4 --noproxy '*' -fsS --connect-timeout 3 --max-time 5 \
                    "$ipv4_lookup_url" 2>/dev/null) || continue
                if valid_ipv4_address "$ipv4_candidate" && first_public_subscription_ip "$ipv4_candidate" >/dev/null; then
                    current_address=$ipv4_candidate
                    warn "自动检测到 IPv4 公网出口：$current_address。若使用 NAT，请确认该地址及节点端口可用于公网入站。"
                    break
                fi
            done
        fi
    fi
    if [ -z "$current_address" ] && [ -t 0 ]; then
        ask_value "请输入 IPv$family 公网入口（NAT 填公网映射地址）" '' >&2
        current_address=$(trim_value "$REPLY")
    fi
    case "$family" in
        4) valid_ipv4_address "$current_address" ;;
        6) ipv6_kernel_enabled && valid_ipv6_address "$current_address" ;;
    esac || {
        warn "缺少有效的 IPv$family 公网入口。可在命令中指定地址，NAT VPS 请使用服务商分配的映射地址。" >&2
        return 1
    }
    first_public_subscription_ip "$current_address" >/dev/null || {
        warn "IPv$family 入口必须是公网数值地址。" >&2
        return 1
    }
    printf '%s\n' "$current_address"
}

change_node_ip_mode() (
    if [ "$#" -gt 3 ]; then
        err '用法：sb-manager nodes ip [ipv4|ipv6|dual [IPv4地址、auto 或- [IPv6地址、auto 或-]]]'
    fi
    load_state
    derive_runtime_needs
    requested_mode=${1:-}
    if [ "$#" -eq 0 ]; then
        printf '\n当前节点 IP 类型：%s\n' "$(node_ip_mode_label)"
        printf '1. 仅 IPv4\n2. 仅 IPv6\n3. IPv4 + IPv6（补齐缺少的地址族）\n0. 返回\n'
        ask_value '请选择' 0
        case "$REPLY" in
            1) requested_mode=ipv4 ;;
            2) requested_mode=ipv6 ;;
            3) requested_mode=dual ;;
            0) return 0 ;;
            *) err '无效选项。' ;;
        esac
    fi
    case "$requested_mode" in
        ipv4|ipv6|dual) ;;
        *) err '用法：sb-manager nodes ip [ipv4|ipv6|dual [IPv4地址、auto 或- [IPv6地址、auto 或-]]]' ;;
    esac
    [ "$NEED_ORIGIN" = 1 ] || [ "$ENABLE_WS_TLS" = 1 ] || {
        warn '当前没有可按源站 IP 生成节点的直连协议。'
        return 1
    }
    stored_ipv4=$ORIGIN_ADDR
    if ! valid_ipv4_address "$stored_ipv4"; then stored_ipv4=""; fi
    requested_ipv4=${2:-$stored_ipv4}
    requested_ipv6=${3:-$ORIGIN_IPV6}
    [ "$requested_ipv4" != - ] || requested_ipv4=$stored_ipv4
    [ "$requested_ipv6" != - ] || requested_ipv6=$ORIGIN_IPV6
    NODE_IP_MODE=$requested_mode
    if node_mode_allows_ipv4; then
        ORIGIN_ADDR=$(node_ip_origin 4 "$requested_ipv4" allow-egress) || return 1
    fi
    if node_mode_allows_ipv6; then
        ORIGIN_IPV6=$(node_ip_origin 6 "$requested_ipv6") || return 1
    fi
    if [ "$ENABLE_WS_TLS" = 1 ]; then WS_USE_ORIGINS=1; fi
    build_config || return 1
    msg "节点 IP 类型已更新：$(node_ip_mode_label)"
    show_nodes with-subscriptions
)

change_origin_addresses() {
    [ "$NEED_ORIGIN" = 1 ] || [ "$ENABLE_WS_TLS" = 1 ] || { warn '当前已安装协议不需要源站地址。'; return 0; }
    msg '源站 IPv4 / IPv6 是直连协议共用的连接地址；修改后会影响 AnyTLS、NaiveProxy、Reality 等使用源站地址的节点。'
    [ "$ENABLE_NAIVE" != 1 ] || msg '注意：NaiveProxy 客户端 server 必须使用 VPS 实际公网数值 IP；不要填写 Cloudflare 橙云域名，管理器不会把 TLS 域名解析成连接 IP。'
    msg '留空保持当前值；输入 - 清除此地址；输入 auto 重新自动检测该地址。'
    old_ipv4=$ORIGIN_ADDR
    old_ipv6=$ORIGIN_IPV6
    ask_value '新的源站 IPv4 / 域名' "$ORIGIN_ADDR"
    new_ipv4=$(trim_value "$REPLY")
    ask_value '新的源站 IPv6' "$ORIGIN_IPV6"
    new_ipv6=$(trim_value "$REPLY")

    if [ "$new_ipv4" = '-' ]; then new_ipv4=""; fi
    if [ "$new_ipv6" = '-' ]; then new_ipv6=""; fi
    if [ "$new_ipv4" = 'auto' ]; then
        new_ipv4=$(detect_origin_ip 4 "$(native_route_source 4)")
        valid_ipv4_address "$new_ipv4" || new_ipv4=""
    fi
    if [ "$new_ipv6" = 'auto' ]; then
        if ipv6_kernel_enabled; then
            new_ipv6=$(detect_origin_ip 6 "$(native_route_source 6)")
            valid_ipv6_address "$new_ipv6" || new_ipv6=""
        else new_ipv6=""; fi
    fi
    [ -n "$new_ipv4" ] || [ -n "$new_ipv6" ] || {
        warn '至少需要一个可用的源站 IPv4 / IPv6 地址；NAT VPS 请填写服务商提供的实际公网入口地址。'
        return 0
    }
    if [ -n "$new_ipv4" ]; then
        valid_main_address "$new_ipv4" || { warn '源站 IPv4 / 域名格式无效。'; return 0; }
    fi
    if [ -n "$new_ipv6" ]; then
        ipv6_kernel_enabled || { warn '系统未启用 IPv6，不能设置 IPv6 地址。'; return 0; }
        valid_ipv6_address "$new_ipv6" || { warn '源站 IPv6 格式无效，或 VPS 没有到该地址的 IPv6 路由。'; return 0; }
    fi
    ORIGIN_ADDR=$new_ipv4
    ORIGIN_IPV6=$new_ipv6
    if [ "$ENABLE_NAIVE" = 1 ] && ! naive_client_server_address >/dev/null; then
        ORIGIN_ADDR=$old_ipv4
        ORIGIN_IPV6=$old_ipv6
        warn 'NaiveProxy 需要与当前节点 IP 类型匹配的实际公网源站 IP。'
        return 0
    fi
    if ! save_state; then
        ORIGIN_ADDR=$old_ipv4
        ORIGIN_IPV6=$old_ipv6
        warn '保存源站地址失败；已保留旧地址。'
        return 0
    fi
    show_nodes
    msg '源站地址已更新。注意：NAT VPS 的出站检测 IP 不一定等于服务商分配的入站映射 IP，请核对公网映射。'
}

print_protocol_field_guide() {
    case "$1" in
        1)
            msg 'AnyTLS 参数说明：'
            printf '  必填：TLS 证书域名 / SNI（与 Naive、直连 WS 共用证书域名）。\n'
            printf '  必填：至少一个源站 IPv4 / IPv6（可尝试自动检测；NAT 映射地址建议手动填写）。\n'
            printf '  自动生成：AnyTLS 密码。可在“专属参数”中自定义或重新生成。\n'
            printf '  可选：TCP 监听端口；留空时自动分配。Cloudflare Zone ID 可自动查询。\n' ;;
        2)
            msg '直连 VLESS WS TLS：需要源站 TLS 证书，可修改连接地址、HTTP Host、端口、UUID 和路径。' ;;
        6)
            msg 'Argo VLESS WS TLS：需要 Tunnel Public Hostname 和 Token，可修改连接地址、备注、本机端口、UUID 和路径。'
            msg '客户端使用 Cloudflare TLS 443；源站不需要 TLS 证书或公网入站端口。' ;;
        9) msg 'Trojan 使用源站地址、TCP 端口、独立密码和共享 TLS 证书域名。' ;;
        7) msg 'Shadowsocks 2022 不需要证书或 SNI；使用源站地址与 TCP/UDP 端口，密钥可在专属参数中轮换。' ;;
        8) msg 'Snell v6 不需要 TLS 证书或 SNI；需要 sing-box 1.14.0+、源站 IPv4/IPv6、TCP 端口和 12–255 字节 PSK。PSK 自动生成，可在专属参数中轮换；默认 mode=default。' ;;
        10) msg 'TUIC v5 使用 UDP/QUIC，需要 TLS 证书域名、源站公网 IP、UDP 端口、UUID 和密码；默认关闭 0-RTT，并使用 BBR 拥塞控制。请在 VPS 防火墙和云安全组放行 UDP 端口。' ;;
        3)
            msg 'VLESS + Reality 参数说明：'
            printf '  必填：Reality SNI / 握手目标域名；默认 www.bing.com。\n'
            printf '  必填：至少一个源站 IPv4 / IPv6（可尝试自动检测）。\n'
            printf '  自动生成：UUID、Reality 密钥对和 Short ID。\n'
            printf '  可选：TCP 监听端口；留空时自动分配。\n'
            if [ "$ENABLE_ANYTLS_REALITY" = 1 ]; then printf '  注意：当前 Reality SNI 与 AnyTLS + Reality 共用。\n'; fi ;;
        4)
            msg 'NaiveProxy 参数说明：'
            printf '  必填：TLS 证书域名 / SNI 和有效证书。\n'
            printf '  必填：至少一个源站 IPv4 / IPv6（可尝试自动检测）。\n'
            printf '  自动生成：Naive 用户名和密码；可在“专属参数”中自定义或重新生成。\n'
            printf '  可选：TCP 监听端口；留空时自动分配。\n' ;;
        5)
            msg 'AnyTLS + Reality 参数说明：'
            printf '  必填：Reality SNI / 握手目标域名；默认 www.bing.com。\n'
            printf '  必填：至少一个源站 IPv4 / IPv6（可尝试自动检测）。\n'
            printf '  自动生成：密码、Reality 密钥对和 Short ID。\n'
            printf '  可选：TCP 监听端口；留空时自动分配。\n'
            if [ "$ENABLE_VLESS_REALITY" = 1 ]; then printf '  注意：当前 Reality SNI 与 VLESS + Reality 共用。\n'; fi ;;
    esac
}

change_protocol_extra_settings() {
    selected_protocol=$1
    case "$selected_protocol" in
        1|9)
            if [ "$selected_protocol" = 9 ]; then protocol_label=Trojan; else protocol_label=AnyTLS; fi
            ask_secret "新的 $protocol_label 密码（留空保持；输入 - 随机生成）"
            new_secret=$(trim_value "$REPLY")
            [ -n "$new_secret" ] || return 0
            if [ "$new_secret" = '-' ]; then new_secret=$(openssl rand -hex 24); fi
            case "$new_secret" in *[!A-Za-z0-9._~-]*) warn '密码只允许字母、数字、点、下划线、波浪线和短横线。'; return 0 ;; esac
            [ "${#new_secret}" -ge 8 ] && [ "${#new_secret}" -le 128 ] || { warn '密码长度必须为 8–128 个字符。'; return 0; }
            if [ "$selected_protocol" = 9 ]; then TROJAN_PASSWORD=$new_secret; else ANYTLS_PASSWORD=$new_secret; fi
            ;;
        7)
            ask_value '重新生成 Shadowsocks 2022 密钥？旧客户端需要更新节点。(y/N)' 'n'
            case "$REPLY" in y|Y|yes|YES) SS2022_PASSWORD=$(openssl rand -base64 16) ;; *) return 0 ;; esac
            ;;
        10)
            ask_value 'TUIC 拥塞控制（bbr/cubic/new_reno；留空保持）' "$TUIC_CONGESTION_CONTROL"
            new_cc=$(trim_value "$REPLY")
            [ -z "$new_cc" ] || case "$new_cc" in bbr|cubic|new_reno) TUIC_CONGESTION_CONTROL=$new_cc ;; *) warn 'TUIC 拥塞控制只允许 bbr、cubic 或 new_reno。'; return 0 ;; esac
            ask_value '重新生成 TUIC UUID 和密码？旧客户端需要重新导入。(y/N)' 'n'
            case "$REPLY" in y|Y|yes|YES) TUIC_UUID=$("$SB_BIN" generate uuid) && TUIC_PASSWORD=$(openssl rand -hex 24) || { warn 'TUIC 凭据生成失败。'; return 0; } ;; esac
            ;;
        8)
            ask_value 'Snell v6 mode（default/unshaped；留空保持）' "$SNELL_V6_MODE"
            new_mode=$(trim_value "$REPLY")
            [ -z "$new_mode" ] || case "$new_mode" in default|unshaped) SNELL_V6_MODE=$new_mode ;; *) warn 'Snell v6 mode 只允许 default 或 unshaped。'; return 0 ;; esac
            ask_secret 'Snell v6 PSK（留空保持；输入 - 随机生成 32 字节）'
            new_psk=$(trim_value "$REPLY")
            if [ "$new_psk" = "-" ]; then new_psk=$(openssl rand -hex 32); fi
            if [ -n "$new_psk" ]; then
                case "$new_psk" in *[!A-Za-z0-9._~-]*) warn 'PSK 只允许字母、数字、点、下划线、波浪线和短横线。'; return 0 ;; esac
                [ "${#new_psk}" -ge 12 ] && [ "${#new_psk}" -le 255 ] || { warn 'Snell v6 PSK 长度必须为 12–255 字节。'; return 0; }
                SNELL_V6_PSK=$new_psk
            fi
            ;;
        2|6)
            if [ "$selected_protocol" = 2 ]; then
                ask_value 'WS HTTP Host（留空保持；输入 - 恢复 TLS 域名默认值）' "$WS_HOST"
                new_host=$(trim_value "$REPLY")
                [ "$new_host" = '-' ] && new_host=$TLS_DOMAIN
                valid_domain "$new_host" || { warn 'WS HTTP Host 必须是有效域名。'; return 0; }
                WS_HOST=$new_host
            else
                msg 'Argo 模式的 HTTP Host 与 Public Hostname 绑定，不能单独修改；请修改 Cloudflare Tunnel Public Hostname。'
            fi
            if [ "$selected_protocol" = 6 ]; then current_ws_path=$ARGO_PATH; current_ws_uuid=$ARGO_UUID
            else current_ws_path=$WS_PATH; current_ws_uuid=$WS_UUID; fi
            ask_value 'WS Path（留空保持；输入 - 随机生成）' "$current_ws_path"
            new_path=$(trim_value "$REPLY")
            if [ "$new_path" = '-' ]; then new_path="/ws-$(openssl rand -hex 8)"; fi
            case "$new_path" in /*) ;; *) warn 'WS Path 必须以 / 开头。'; return 0 ;; esac
            case "$new_path" in *[!A-Za-z0-9/_~-]*) warn 'WS Path 只允许字母、数字、斜线、下划线、短横线和波浪线。'; return 0 ;; esac
            [ "${#new_path}" -le 160 ] || { warn 'WS Path 最长 160 个字符。'; return 0; }
            ask_value 'WS UUID（留空保持；输入 - 自动生成新 UUID）' "$current_ws_uuid"
            new_uuid=$(trim_value "$REPLY")
            if [ "$new_uuid" = '-' ]; then new_uuid=$("$SB_BIN" generate uuid); fi
            if [ -n "$new_uuid" ]; then
                printf '%s\n' "$new_uuid" | grep -Eq '^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[1-8][0-9A-Fa-f]{3}-[89ABab][0-9A-Fa-f]{3}-[0-9A-Fa-f]{12}$' || { warn 'UUID 格式无效。'; return 0; }
            fi
            if [ "$selected_protocol" = 6 ]; then ARGO_PATH=$new_path; ARGO_UUID=${new_uuid:-$current_ws_uuid}
            else WS_PATH=$new_path; WS_UUID=${new_uuid:-$current_ws_uuid}; fi
            ;;
        3)
            ask_value 'VLESS Reality UUID（留空保持；输入 - 自动生成）' "$REALITY_UUID"
            new_uuid=$(trim_value "$REPLY")
            if [ "$new_uuid" = '-' ]; then new_uuid=$("$SB_BIN" generate uuid); fi
            if [ -n "$new_uuid" ]; then
                printf '%s\n' "$new_uuid" | grep -Eq '^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[1-8][0-9A-Fa-f]{3}-[89ABab][0-9A-Fa-f]{3}-[0-9A-Fa-f]{12}$' || { warn 'UUID 格式无效。'; return 0; }
                REALITY_UUID=$new_uuid
            fi
            ask_value '是否重新生成 Reality 密钥对和 Short ID？(y/N)' 'n'
            case "$REPLY" in
                y|Y|yes|YES)
                    pair=$($SB_BIN generate reality-keypair)
                    new_private=$(printf '%s\n' "$pair" | awk '/PrivateKey/ {print $2}')
                    new_public=$(printf '%s\n' "$pair" | awk '/PublicKey/ {print $2}')
                    new_sid=$($SB_BIN generate rand --hex 8)
                    [ -n "$new_private" ] && [ -n "$new_public" ] && [ -n "$new_sid" ] || { warn 'Reality 密钥生成失败。'; return 0; }
                    REALITY_PRIVATE=$new_private; REALITY_PUBLIC=$new_public; REALITY_SID=$new_sid
                    msg 'Reality 密钥已轮换；所有使用旧公钥的客户端必须更新节点。'
                    ;;
            esac
            ;;
        4)
            ask_value 'NaiveProxy 用户名（留空保持；输入 - 随机生成）' "$NAIVE_USERNAME"
            new_username=$(trim_value "$REPLY")
            if [ "$new_username" = '-' ]; then new_username="naive-$(openssl rand -hex 6)"; fi
            if [ -n "$new_username" ]; then
                case "$new_username" in *[!A-Za-z0-9._-]*) warn '用户名只允许字母、数字、点、下划线和短横线。'; return 0 ;; esac
                [ "${#new_username}" -ge 3 ] && [ "${#new_username}" -le 64 ] || { warn '用户名长度必须为 3–64 个字符。'; return 0; }
                NAIVE_USERNAME=$new_username
            fi
            ask_secret 'NaiveProxy 密码（留空保持；输入 - 随机生成）'
            new_secret=$(trim_value "$REPLY")
            if [ "$new_secret" = '-' ]; then new_secret=$(openssl rand -hex 24); fi
            if [ -n "$new_secret" ]; then
                case "$new_secret" in *[!A-Za-z0-9._~-]*) warn '密码只允许字母、数字、点、下划线、波浪线和短横线。'; return 0 ;; esac
                [ "${#new_secret}" -ge 8 ] && [ "${#new_secret}" -le 128 ] || { warn '密码长度必须为 8–128 个字符。'; return 0; }
                NAIVE_PASSWORD=$new_secret
            fi
            ;;
        5)
            ask_secret '新的 AnyTLS + Reality 密码（留空保持；输入 - 随机生成）'
            new_secret=$(trim_value "$REPLY")
            if [ "$new_secret" = '-' ]; then new_secret=$(openssl rand -hex 24); fi
            if [ -n "$new_secret" ]; then
                case "$new_secret" in *[!A-Za-z0-9._~-]*) warn '密码只允许字母、数字、点、下划线、波浪线和短横线。'; return 0 ;; esac
                [ "${#new_secret}" -ge 8 ] && [ "${#new_secret}" -le 128 ] || { warn '密码长度必须为 8–128 个字符。'; return 0; }
                ANYREALITY_PASSWORD=$new_secret
            fi
            ask_value '是否重新生成 AnyTLS + Reality 密钥对和 Short ID？(y/N)' 'n'
            case "$REPLY" in
                y|Y|yes|YES)
                    pair=$($SB_BIN generate reality-keypair)
                    new_private=$(printf '%s\n' "$pair" | awk '/PrivateKey/ {print $2}')
                    new_public=$(printf '%s\n' "$pair" | awk '/PublicKey/ {print $2}')
                    new_sid=$($SB_BIN generate rand --hex 8)
                    [ -n "$new_private" ] && [ -n "$new_public" ] && [ -n "$new_sid" ] || { warn 'AnyTLS + Reality 密钥生成失败。'; return 0; }
                    ANYREALITY_PRIVATE=$new_private; ANYREALITY_PUBLIC=$new_public; ANYREALITY_SID=$new_sid
                    msg 'AnyTLS + Reality 密钥已轮换；客户端必须更新公钥和 Short ID。'
                    ;;
            esac
            ;;
        *) warn '未知协议。'; return 0 ;;
    esac

    if ! build_config; then
        load_state
        derive_runtime_needs
        warn '新参数未能通过配置检查或服务启动检查；已恢复原配置。'
        return 0
    fi
    show_nodes
}

remove_cloudflared_local_service() {
    if [ "$SERVICE_KIND" = systemd ]; then
        systemctl disable --now "$CLOUDFLARED_SERVICE" >/dev/null 2>&1 || true
        rm -f "/etc/systemd/system/$CLOUDFLARED_SERVICE.service"
        systemctl daemon-reload >/dev/null 2>&1 || true
    elif [ "$SERVICE_KIND" = openrc ]; then
        rc-service "$CLOUDFLARED_SERVICE" stop >/dev/null 2>&1 || true
        rc-update del "$CLOUDFLARED_SERVICE" default >/dev/null 2>&1 || true
        rm -f "/etc/init.d/$CLOUDFLARED_SERVICE"
    fi
    rm -f "$CLOUDFLARED_RUN" "$ARGO_TOKEN_FILE"
}

remove_protocol() (
    set -e
    need_root
    removed_argo=0
    load_state
    derive_runtime_needs
    msg '========== 删除已安装协议 =========='
    remove_selection=$(select_protocols 1 "$@") || return 1
    [ -n "$remove_selection" ] || return 0
    for remove_choice in $remove_selection; do
        case "$remove_choice" in
            1) ENABLE_ANYTLS=0; ANYTLS_PORT=""; ANYTLS_PASSWORD="" ;;
            2) ENABLE_WS_TLS=0; WS_PORT=""; WS_UUID=""; WS_PATH=""; WS_SERVER=""; WS_HOST=""; PREFERRED_IP=""; PREFERRED_IPV6="" ;;
            3) ENABLE_VLESS_REALITY=0; REALITY_PORT=""; REALITY_UUID=""; REALITY_PRIVATE=""; REALITY_PUBLIC=""; REALITY_SID="" ;;
            4) ENABLE_NAIVE=0; NAIVE_PORT=""; NAIVE_USERNAME=""; NAIVE_PASSWORD="" ;;
            5) ENABLE_ANYTLS_REALITY=0; ANYREALITY_PORT=""; ANYREALITY_PASSWORD=""; ANYREALITY_PRIVATE=""; ANYREALITY_PUBLIC=""; ANYREALITY_SID="" ;;
            6) ENABLE_WS_ARGO=0; removed_argo=1; ARGO_PORT=""; ARGO_UUID=""; ARGO_PATH=""; ARGO_SERVER=""; ARGO_HOST=""; ARGO_TUNNEL_NAME=""; ARGO_TOKEN="" ;;
            7) ENABLE_SS2022=0; SS2022_PORT=""; SS2022_PASSWORD="" ;;
            9) ENABLE_TROJAN=0; TROJAN_PORT=""; TROJAN_PASSWORD="" ;;
            8) ENABLE_SNELL_V6=0; SNELL_V6_PORT=""; SNELL_V6_PSK=""; SNELL_V6_MODE=default ;;
            10) ENABLE_TUIC=0; TUIC_PORT=""; TUIC_UUID=""; TUIC_PASSWORD=""; TUIC_CONGESTION_CONTROL=bbr ;;
        esac
    done

    remaining_protocols=$((ENABLE_ANYTLS + ENABLE_WS_TLS + ENABLE_WS_ARGO + ENABLE_VLESS_REALITY + ENABLE_NAIVE + ENABLE_ANYTLS_REALITY + ENABLE_SS2022 + ENABLE_SNELL_V6 + ENABLE_TUIC + ${ENABLE_TROJAN:-0}))
    if [ "$remaining_protocols" -eq 0 ]; then
        warn '不能删除最后一个协议。若要移除整个 sing-box 安装，请使用菜单 29 或执行
sb-manager uninstall'
        return 1
    fi
    if [ "$ENABLE_VLESS_REALITY" = 0 ] && [ "$ENABLE_ANYTLS_REALITY" = 0 ]; then REALITY_SNI=www.bing.com; fi
    msg "将移除协议编号 $remove_selection。"
    ask_value '确认删除？输入 DELETE 继续' ''
    [ "$REPLY" = DELETE ] || { msg '已取消删除。'; return 0; }
    derive_runtime_needs
    build_config || return 1
    if [ "${removed_argo:-0}" -eq 1 ]; then
        remove_cloudflared_local_service
        msg '已停止并移除本机 Cloudflare Tunnel 服务和 Token 文件；Cloudflare 控制台中的 Tunnel / DNS 路由不会被删除。'
    fi
    show_nodes with-subscriptions
    msg '协议删除完成。'
)

regenerate_installed_nodes() (
    set -e
    load_state
    derive_runtime_needs
    msg '将为所有已安装协议轮换密码、UUID、密钥和各自的 WebSocket 路径。客户端需要刷新订阅或重新导入节点。'
    ask_value '确认轮换？输入 y 继续' ''
    [ "$REPLY" = y ] || { msg '已取消轮换。'; return 0; }
    generate_install_credentials rotate
    build_config || return 1
    show_nodes with-subscriptions
    msg '已重新生成全部已安装协议的节点。'
)

edit_selected_protocol() {
    need_root
    load_state
    derive_runtime_needs
    msg '========== 选择协议并修改参数 =========='
    printf '9. Trojan              %s\n' "$([ "$ENABLE_TROJAN" = 1 ] && printf 已安装 || printf 未安装)"
    printf '1. AnyTLS              %s\n' "$([ "$ENABLE_ANYTLS" = 1 ] && printf 已安装 || printf 未安装)"
    printf '2. VLESS WS TLS 直连   %s\n' "$([ "$ENABLE_WS_TLS" = 1 ] && printf 已安装 || printf 未安装)"
    printf '3. VLESS + Reality     %s\n' "$([ "$ENABLE_VLESS_REALITY" = 1 ] && printf 已安装 || printf 未安装)"
    printf '4. NaiveProxy          %s\n' "$([ "$ENABLE_NAIVE" = 1 ] && printf 已安装 || printf 未安装)"
    printf '5. AnyTLS + Reality    %s\n' "$([ "$ENABLE_ANYTLS_REALITY" = 1 ] && printf 已安装 || printf 未安装)"
    printf '6. VLESS WS TLS Argo   %s\n' "$([ "$ENABLE_WS_ARGO" = 1 ] && printf 已安装 || printf 未安装)"
    printf '7. Shadowsocks 2022    %s\n' "$([ "$ENABLE_SS2022" = 1 ] && printf 已安装 || printf 未安装)"
    printf '8. Snell v6            %s\n' "$([ "$ENABLE_SNELL_V6" = 1 ] && printf 已安装 || printf 未安装)"
    printf '10. TUIC v5            %s\n' "$([ "$ENABLE_TUIC" = 1 ] && printf 已安装 || printf 未安装)"
    printf '0. 返回\n'
    printf '选择要修改的协议：'
    IFS= read -r selected_protocol || selected_protocol=0
    case "$selected_protocol" in
        9) [ "$ENABLE_TROJAN" = 1 ] || { warn 'Trojan 当前未安装。'; return 0; } ;;
        1) [ "$ENABLE_ANYTLS" = 1 ] || { warn 'AnyTLS 当前未安装。'; return 0; } ;;
        2) [ "$ENABLE_WS_TLS" = 1 ] || { warn '直连 WS 当前未安装。'; return 0; } ;;
        6) [ "$ENABLE_WS_ARGO" = 1 ] || { warn 'Argo WS 当前未安装。'; return 0; } ;;
        7) [ "$ENABLE_SS2022" = 1 ] || { warn 'Shadowsocks 2022 当前未安装。'; return 0; } ;;
        8) [ "$ENABLE_SNELL_V6" = 1 ] || { warn 'Snell v6 当前未安装。'; return 0; } ;;
        10) [ "$ENABLE_TUIC" = 1 ] || { warn 'TUIC v5 当前未安装。'; return 0; } ;;
        3) [ "$ENABLE_VLESS_REALITY" = 1 ] || { warn 'VLESS + Reality 当前未安装。'; return 0; } ;;
        4) [ "$ENABLE_NAIVE" = 1 ] || { warn 'NaiveProxy 当前未安装。'; return 0; } ;;
        5) [ "$ENABLE_ANYTLS_REALITY" = 1 ] || { warn 'AnyTLS + Reality 当前未安装。'; return 0; } ;;
        0) return 0 ;;
        *) warn '无效选择。'; return 0 ;;
    esac

    print_protocol_field_guide "$selected_protocol"
    while :; do
        printf '\n---------- 协议参数修改 ----------\n'
        printf '1. 修改 SNI / TLS 证书域名\n'
        printf '2. 修改连接地址 / WS 优选 IP\n'
        printf '3. 修改 Cloudflare 绑定域名 / Tunnel Public Hostname\n'
        printf '4. 修改该协议端口\n'
        printf '5. 修改该协议专属必填值 / 可选值 / 凭据\n'
        printf '0. 返回协议列表\n'
        printf '请选择：'
        IFS= read -r edit_choice || edit_choice=0
        case "$edit_choice" in
            1)
                case "$selected_protocol" in
                    1|4|9) change_tls_sni ;;
                    2) change_tls_sni ;;
                    6) change_argo_binding ;;
                    3|5) change_reality_sni ;;
                    7|8) msg '所选协议不使用 TLS 证书或 SNI。' ;;
                esac
                ;;
            2)
                case "$selected_protocol" in 2) change_preferred_ip ;; 6) change_argo_address ;; *) change_origin_addresses ;; esac
                ;;
            3)
                if [ "$selected_protocol" = 6 ]; then
                    change_argo_binding
                elif [ "$CERT_MODE" = cloudflare ] && { [ "$selected_protocol" = 1 ] || [ "$selected_protocol" = 4 ] || [ "$selected_protocol" = 9 ] || [ "$selected_protocol" = 2 ]; }; then
                    change_cloudflare_zone
                else
                    warn '当前协议没有可编辑的 Cloudflare 域名绑定：Argo WS 修改 Public Hostname；DNS-01 TLS 协议修改 Cloudflare Zone / 证书域名。'
                fi
                ;;
            4) change_single_port "$selected_protocol" ;;
            5) change_protocol_extra_settings "$selected_protocol" ;;
            0) return 0 ;;
            *) warn '无效选项。' ;;
        esac
        load_state
        derive_runtime_needs
    done
}

remove_acme_cron_entry() {
    command -v crontab >/dev/null 2>&1 || return 0
    current_cron=$(crontab -l 2>/dev/null || true)
    has_begin=0; has_end=0
    printf '%s\n' "$current_cron" | grep -Fqx "$ACME_CRON_BEGIN" && has_begin=1 || true
    printf '%s\n' "$current_cron" | grep -Fqx "$ACME_CRON_END" && has_end=1 || true

    if [ "$has_begin" -eq 0 ] && [ "$has_end" -eq 0 ]; then
        if printf '%s\n' "$current_cron" | grep -Fq "$ACME_CRON_MATCH"; then
            warn '发现未带 SB-MANAGER 标记的旧式 acme.sh Cron 任务；为避免误删用户任务，卸载时保留它。若确认该任务由旧版管理器创建，可在卸载后手动删除。'
        fi
        return 0
    fi
    if [ "$has_begin" -ne 1 ] || [ "$has_end" -ne 1 ]; then
        warn 'Cron 管理标记不完整；为保护现有任务，未自动修改 root crontab。'
        return 0
    fi

    filtered_cron=$(printf '%s\n' "$current_cron" | awk -v begin="$ACME_CRON_BEGIN" -v end="$ACME_CRON_END" '
        $0 == begin { if (inside) bad=1; inside=1; found=1; next }
        $0 == end { if (!inside) bad=1; else inside=0; next }
        !inside { print }
        END { if (inside || bad || !found) exit 2 }
    ') || {
        warn 'Cron 管理区块格式异常；为保护现有任务，未自动修改 root crontab。'
        return 0
    }
    if [ -n "$filtered_cron" ]; then
        printf '%s\n' "$filtered_cron" | crontab - || warn '无法移除 SB-MANAGER 管理的 acme.sh Cron 区块。'
    else
        crontab -r >/dev/null 2>&1 || true
    fi
}


save_uninstall_port_history() (
    [ -s "$STATE_FILE" ] || return 0
    command -v jq >/dev/null 2>&1 || return 1
    umask 077
    install -d -m 0700 "${PORT_HISTORY_FILE%/*}" || return 1
    history_tmp=$(mktemp "$PORT_HISTORY_FILE.tmp.XXXXXX") || return 1
    if ! jq -ce "$PORT_HISTORY_FILTER"'select(type == "object") | (.port_history | usable_ports) + active_ports' "$STATE_FILE" > "$history_tmp" ||
       ! mv -f "$history_tmp" "$PORT_HISTORY_FILE"; then
        rm -f "$history_tmp"
        return 1
    fi
)

confirm_uninstall() {
    msg '========== 确认卸载 sing-box 管理器 =========='
    printf '%s\n' '将删除：/etc/sing-box、/usr/local/sbin/sb-manager、sing-box 服务文件、Argo 专用 cloudflared 服务及本脚本安装的软件包/二进制。'
    printf '%s\n' '会保留：预装的 sing-box、共用的 ACME 目录、系统依赖包、防火墙和其他 cron 任务。'
    ask_value '确认在当前 VPS 上卸载？(y/N)' 'n'
    case "$(trim_value "$REPLY")" in
        y|Y) return 0 ;;
        *) msg '已取消卸载，未修改系统。'; return 1 ;;
    esac
}

uninstall_manager() {
    need_root
    if [ -f /etc/alpine-release ]; then OS_FAMILY=alpine
    elif [ -f /etc/debian_version ]; then OS_FAMILY=debian
    else err '仅支持 Debian 和 Alpine Linux。'; fi
    detect_service_manager || warn '未检测到活动的 systemd / OpenRC；将继续清理服务文件。'
    manager_path=$(manager_command_path)
    cf_managed=0; [ ! -f "$APP_DIR/cloudflared-managed" ] || cf_managed=1
    msg '正在停止 sing-box / Cloudflare Tunnel 服务……'
    if [ "$SERVICE_KIND" = systemd ]; then
        systemctl disable --now "$SUBSCRIPTION_SERVICE" >/dev/null 2>&1 || true
        systemctl disable --now "$CLOUDFLARED_SERVICE" >/dev/null 2>&1 || true
        rm -f "/etc/systemd/system/$CLOUDFLARED_SERVICE.service"
        systemctl daemon-reload >/dev/null 2>&1 || true
    elif [ "$SERVICE_KIND" = openrc ]; then
        rc-service "$SUBSCRIPTION_SERVICE" stop >/dev/null 2>&1 || true
        rc-update del "$SUBSCRIPTION_SERVICE" default >/dev/null 2>&1 || true
        rc-service "$CLOUDFLARED_SERVICE" stop >/dev/null 2>&1 || true
        rc-update del "$CLOUDFLARED_SERVICE" default >/dev/null 2>&1 || true
        rm -f "/etc/init.d/$CLOUDFLARED_SERVICE"
    fi
    rm -f "/etc/systemd/system/$SUBSCRIPTION_SERVICE.service" "/etc/init.d/$SUBSCRIPTION_SERVICE" "$SUBSCRIPTION_RENEWAL"
    rm -f "$SUBSCRIPTION_BIN" "$SUBSCRIPTION_BIN".backup.[0-9]*T[0-9]*Z
    rm -f "$CLOUDFLARED_RUN"
    if [ "$SERVICE_KIND" = systemd ]; then
        systemctl disable --now sing-box >/dev/null 2>&1 || true
        rm -f /etc/systemd/system/sing-box.service
        systemctl daemon-reload >/dev/null 2>&1 || true
        systemctl reset-failed sing-box >/dev/null 2>&1 || true
    elif [ "$SERVICE_KIND" = openrc ]; then
        rc-service sing-box stop >/dev/null 2>&1 || true
        rc-update del sing-box default >/dev/null 2>&1 || true
        rm -f /etc/init.d/sing-box
    fi

    remove_acme_cron_entry
    tcp_tune_restore || warn 'TCP 调优参数未能完全恢复；请检查 /etc/sing-box/tcp-tune-previous.conf.restored.* 及 sysctl 配置。'
    restore_bbr

    msg '正在删除 sing-box 配置、证书副本和管理脚本……'
    rm -f "$RELOAD_HOOK"
    [ "$cf_managed" -eq 0 ] || rm -f "$CLOUDFLARED_BIN"
    rm -rf /var/backups/sb-manager /var/log/sb-manager-installer "$CLOUDFLARED_RUNTIME"
    if [ -f "/etc/systemd/system/$WARP_WIREPROXY_SERVICE" ]; then
        systemctl disable --now "$WARP_WIREPROXY_SERVICE" >/dev/null 2>&1 || true
        rm -f "/etc/systemd/system/$WARP_WIREPROXY_SERVICE"
    fi
    for binary in "$WARP_WGCF_BIN" "$WARP_WIREPROXY_BIN"; do
        [ ! -f "$APP_DIR/managed-${binary##*/}" ] || rm -f "$binary"
    done

    if [ -f /etc/alpine-release ]; then
        if [ -f "$APP_DIR/managed-apk-core" ] && command -v apk >/dev/null 2>&1 && apk info -e sing-box >/dev/null 2>&1; then
            apk del sing-box || warn 'sing-box apk 软件包卸载失败，请检查 apk 日志。'
        fi
        rm -f /etc/init.d/sing-box "/etc/init.d/$CLOUDFLARED_SERVICE"
    elif [ -f /etc/debian_version ]; then
        if [ -f "$APP_DIR/managed-apt-core" ] && debian_core_is_installed; then
            DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l apt-get purge -y sing-box || warn 'sing-box apt 软件包卸载失败，请手动执行：
apt-get purge sing-box'
        fi
        rm -f /etc/systemd/system/sing-box.service "/etc/systemd/system/$CLOUDFLARED_SERVICE.service"
        rm -f /etc/init.d/sing-box "/etc/init.d/$CLOUDFLARED_SERVICE"
        [ ! -f "$APP_DIR/managed-apt-source" ] || rm -f /etc/apt/sources.list.d/sagernet.sources
        [ ! -f "$APP_DIR/managed-apt-key" ] || rm -f /etc/apt/keyrings/sagernet.asc
        if [ "$SERVICE_KIND" = systemd ]; then systemctl daemon-reload >/dev/null 2>&1 || true; fi
    fi
    [ ! -f "$APP_DIR/managed-release-core" ] || rm -f "$MANAGED_SB_BIN"
    if [ -f "$APP_DIR/managed-user" ] && id sing-box >/dev/null 2>&1; then
        if [ "$OS_FAMILY" = alpine ]; then deluser sing-box; else userdel sing-box; fi
    fi
    if [ -f "$APP_DIR/managed-group" ] && grep -q '^sing-box:' /etc/group; then
        if [ "$OS_FAMILY" = alpine ]; then delgroup sing-box; else groupdel sing-box; fi
    fi
    if [ -f "$APP_DIR/managed-warp-package" ]; then
        DEBIAN_FRONTEND=noninteractive apt-get purge -y cloudflare-warp || return 1
    fi
    [ ! -f "$APP_DIR/managed-warp-key" ] || rm -f /usr/share/keyrings/cloudflare-warp-archive-keyring.gpg
    [ ! -f "$APP_DIR/managed-warp-source" ] || rm -f /etc/apt/sources.list.d/cloudflare-client.list
    if [ -f "$APP_DIR/managed-acme-domains" ]; then
        while IFS= read -r owned_domain; do
            valid_cert_domain "$owned_domain" || continue
            rm -rf "/root/.acme.sh/${owned_domain}_ecc"
        done < "$APP_DIR/managed-acme-domains"
    fi
    if [ -f "$APP_DIR/managed-acme-home" ] && [ -d /root/.acme.sh ]; then
        # Independently issued certificates still need the shared ACME client.
        other_cert=$(find /root/.acme.sh -name '*.cer' -print | head -n 1)
        [ -n "$other_cert" ] || rm -rf /root/.acme.sh
    fi
    rmdir /usr/local/libexec/sb-manager 2>/dev/null || true
    rm -rf "$APP_DIR"

    command_entry=$(command -v sb-manager 2>/dev/null || true)
    if [ -L "$command_entry" ] && [ "$(readlink -f "$command_entry")" = "$manager_path" ]; then rm -f "$command_entry"; fi
    rm -f "$manager_path" "$manager_path".backup.[0-9]*T[0-9]*Z
    msg '卸载流程已完成。'
    printf '%s\n' '保留说明：保留共享的 ACME 目录、系统依赖包和预先存在的用户/组、系统防火墙规则或云厂商安全组。'
    printf '%s\n' '如需恢复服务，需要重新运行安装命令。'
}

show_logs() {
    if [ "$SERVICE_KIND" = systemd ]; then
        journalctl -u sing-box -n 80 --no-pager || true
        if [ "$ENABLE_WS_ARGO" = 1 ]; then journalctl -u "$CLOUDFLARED_SERVICE" -n 80 --no-pager || true; fi
    else
        tail -n 80 /var/log/messages 2>/dev/null || true
        rc-service sing-box status || true
        if [ "$ENABLE_WS_ARGO" = 1 ]; then tail -n 80 /var/log/messages 2>/dev/null | grep -i cloudflared || true; rc-service "$CLOUDFLARED_SERVICE" status || true; fi
    fi
}


diagnose_naive() {
    [ "$ENABLE_NAIVE" = 1 ] || { warn '当前未安装 NaiveProxy。'; return 1; }
    need_root
    msg '========== NaiveProxy 完整诊断 =========='
    printf '端口：%s/tcp\nTLS 域名 / SNI：%s\n' "$NAIVE_PORT" "$TLS_DOMAIN"

    [ -n "$TLS_DOMAIN" ] || { warn 'TLS 域名为空，无法验证 NaiveProxy 证书。'; return 1; }
    [ -s "$CERT_FILE" ] || { warn "证书文件不存在：$CERT_FILE"; return 1; }
    [ -s "$KEY_FILE" ] || { warn "私钥文件不存在：$KEY_FILE"; return 1; }

    if ! cert_matches_domain "$CERT_FILE" "$TLS_DOMAIN"; then
        warn "证书不包含 TLS 域名 $TLS_DOMAIN。"
        return 1
    fi
    if ! openssl x509 -in "$CERT_FILE" -noout -checkend 0 >/dev/null 2>&1; then
        warn 'TLS 证书已经过期。'
        return 1
    fi
    if ! openssl x509 -in "$CERT_FILE" -noout -checkend 604800 >/dev/null 2>&1; then
        warn 'TLS 证书将在 7 天内到期，请确认 ACME 自动续期任务正常。'
    fi

    cert_pub=$(openssl x509 -in "$CERT_FILE" -pubkey -noout 2>/dev/null || true)
    key_pub=$(openssl pkey -in "$KEY_FILE" -pubout 2>/dev/null || true)
    if [ -z "$cert_pub" ] || [ -z "$key_pub" ] || [ "$cert_pub" != "$key_pub" ]; then
        warn '证书与私钥不匹配或无法读取。'
        return 1
    fi
    msg '证书检查：域名匹配、未过期、证书与私钥匹配。'

    if command -v getent >/dev/null 2>&1; then
        dns_a=$(getent ahostsv4 "$TLS_DOMAIN" 2>/dev/null | awk '{print $1}' | sort -u || true)
        dns_aaaa=$(getent ahostsv6 "$TLS_DOMAIN" 2>/dev/null | awk '{print $1}' | sort -u || true)
        printf 'DNS A：%s\n' "${dns_a:-未解析到 IPv4}"
        printf 'DNS AAAA：%s\n' "${dns_aaaa:-未解析到 IPv6}"
        if [ -n "$ORIGIN_ADDR" ] && [ -n "$dns_a" ] &&
            ! printf '%s\n' "$dns_a" | grep -Fxq "$ORIGIN_ADDR"; then
            warn "A 记录没有包含配置的源站 IPv4 $ORIGIN_ADDR。若使用 Cloudflare 橙云/其他 CDN，NaiveProxy 的直连 TCP 端口通常无法透传；请确认 DNS 直达源站。"
        fi
        if [ -n "$ORIGIN_IPV6" ] && [ -n "$dns_aaaa" ] &&
            ! printf '%s\n' "$dns_aaaa" | grep -Fxq "$ORIGIN_IPV6"; then
            warn "AAAA 记录没有包含配置的源站 IPv6 $ORIGIN_IPV6。请确认域名直接解析到当前 VPS。"
        fi
        if [ -n "$ORIGIN_IPV6" ] && [ -z "$dns_aaaa" ]; then
            warn '当前配置有 IPv6 源站地址，但 TLS 域名没有解析出 AAAA；IPv6-only 客户端将无法通过域名连接。'
        fi
    else
        warn '系统没有 getent，跳过 A/AAAA 解析核对。'
    fi

    if ! port_listening "$NAIVE_PORT"; then
        warn "本机没有检测到 NaiveProxy TCP 监听端口 $NAIVE_PORT。请查看 sing-box 状态和日志。"
        return 1
    fi
    msg "本机 TCP 监听：正常（$NAIVE_PORT/tcp）"

    probe_log=$(mktemp) || { warn '无法创建 TLS 诊断临时文件。'; return 1; }
    : > "$probe_log"
    probe_ok=0
    for probe_target in "[::1]:$NAIVE_PORT" "127.0.0.1:$NAIVE_PORT"; do
        case "$probe_target" in
            "[::1]:"*) ipv6_kernel_enabled || continue ;;
        esac
        probe_tmp=$(mktemp) || continue
        if run_with_timeout 10 openssl s_client \
            -connect "$probe_target" \
            -servername "$TLS_DOMAIN" \
            -alpn h2 \
            -verify_hostname "$TLS_DOMAIN" \
            -verify_return_error </dev/null > "$probe_tmp" 2>&1 &&
            grep -qx 'ALPN protocol: h2' "$probe_tmp"; then
            grep -E '^(ALPN protocol:|Verification:|Verify return code:)' "$probe_tmp"
            probe_ok=1
            rm -f "$probe_tmp"
            break
        fi
        {
            printf '\n--- 本机探测目标 %s ---\n' "$probe_target"
            grep -Ei '(^ALPN protocol:|^No ALPN|^Verification:|^Verify return code:|error|refused|timed out)' "$probe_tmp" || true
        } >> "$probe_log"
        rm -f "$probe_tmp"
    done

    if [ "$probe_ok" -ne 1 ]; then
        cat "$probe_log"
        rm -f "$probe_log"
        warn '本机 TLS / HTTP/2（h2）探测未通过。请检查 sing-box 日志、监听地址、证书链和 ALPN。'
        return 1
    fi
    rm -f "$probe_log"
    msg 'NaiveProxy 本机检查通过：TLS 证书验证成功，ALPN 协商为 HTTP/2（h2）。'
    msg '外网还需确认：DNS A/AAAA 直达源站、TCP 端口放行，并从另一条网络实际连接测试。'
    msg '批量复制到 Karing 请执行 sb-manager nodes copy。也可导入 IP 连接版 naive-client.json。'
}


warp_settings_is_proxy() {
    proxy_mode='^[[:space:]]*(Service[[:space:]]+)?Mode:[[:space:]]*(WarpProxy|proxy)([[:space:],({]|$)'
    printf '%s\n' "$1" | grep -Eiq "$proxy_mode" &&
        printf '%s\n' "$1" | grep -Eiq "($proxy_mode.*|^[[:space:]]*Proxy[[:space:]]+)port[:[:space:]]+[[:space:]]*${WARP_PROXY_PORT}([^0-9]|$)"
}

warp_settings_use_masque() {
    printf '%s\n' "$1" | grep -Eiq '^[[:space:]]*((Warp[[:space:]]+)?Tunnel[[:space:]]+)?Protocol:[[:space:]]*MASQUE([[:space:]]|$)'
}

warp_proxy_healthcheck() {
    command -v curl >/dev/null 2>&1 || return 1
    warp_trace=$(curl -fsS --connect-timeout 5 --max-time 15 \
        --noproxy '' --socks5-hostname "127.0.0.1:${WARP_PROXY_PORT}" \
        'https://www.cloudflare.com/cdn-cgi/trace' 2>/dev/null) || return 1
    printf '%s\n' "$warp_trace" | grep -Eq '^warp=(on|plus)$'
}

warp_configure_proxy_mode() {
    need_root
    command -v warp-cli >/dev/null 2>&1 || { warn '未安装 Cloudflare WARP 客户端。'; return 1; }

    # Disconnect first so a previous full-tunnel mode cannot replace the VPS
    # default route. Local proxy mode must be configured and verified before
    # any subsequent connect command is allowed.
    warp-cli disconnect || { warn '无法确认官方 WARP 已断开，已停止配置。'; return 1; }

    # Cloudflare Local Proxy mode requires MASQUE; WireGuard is not supported.
    warp-cli tunnel protocol set MASQUE || {
        warp_settings=$(warp-cli settings) && warp_settings_use_masque "$warp_settings" || {
            warn '官方客户端无法设为 MASQUE。Linux VPS 请使用 sb-manager warp install 安装 WireProxy。'
            return 1
        }
    }

    warp-cli mode proxy || { warn '设置 WARP Local Proxy 模式失败；没有执行 connect，VPS 默认路由不会被本脚本切换。'; return 1; }
    warp-cli proxy port "$WARP_PROXY_PORT" || { warn '设置 WARP SOCKS5 代理端口失败；没有执行 connect。'; return 1; }

    warp_settings=$(warp-cli settings) || return 1
    if ! warp_settings_is_proxy "$warp_settings" || ! warp_settings_use_masque "$warp_settings"; then
        warn "WARP 设置未能确认 Local Proxy / MASQUE 和端口 $WARP_PROXY_PORT，已停止连接。"
        printf '%s\n' "$warp_settings"
        return 1
    fi
    return 0
}

warp_official_connect_and_verify() {
    command -v warp-cli >/dev/null 2>&1 || return 1
    warp_settings=$(warp-cli settings) || return 1
    warp_settings_is_proxy "$warp_settings" && warp_settings_use_masque "$warp_settings" || return 1
    if warp-cli connect; then
        warp_attempt=0
        while [ "$warp_attempt" -lt 15 ]; do
            if warp_official_proxy_ready; then
                msg "WARP Local Proxy 检查通过：127.0.0.1:$WARP_PROXY_PORT，Cloudflare trace 返回 warp=on/plus。"
                return 0
            fi
            sleep 2
            warp_attempt=$((warp_attempt + 1))
        done
    fi
    warp-cli disconnect >/dev/null 2>&1 || true
    warn '官方 WARP Local Proxy 未通过 SOCKS5 健康检查。'
    return 1
}

warp_connect_and_verify() {
    selected_backend=$(warp_active_backend 2>/dev/null || true)
    case "$selected_backend" in
        official)
            msg "检测到已运行且健康的 Cloudflare 官方 WARP Local Proxy；继续使用 127.0.0.1:$WARP_PROXY_PORT，不启动 WireProxy。"
            return 0
            ;;
        wireproxy)
            msg "检测到已运行且健康的 WireProxy/WARP SOCKS5；继续使用 127.0.0.1:$WARP_PROXY_PORT。"
            return 0
            ;;
    esac

    # Stop only this manager-owned service if it is active but unhealthy.
    if warp_wireproxy_configured && warp_wireproxy_service_active; then
        warn 'WireProxy 服务处于 active，但 SOCKS5 健康检查未通过；先停止该管理器自有服务以释放端口。'
        systemctl stop "$WARP_WIREPROXY_SERVICE" >/dev/null 2>&1 || {
            warn '无法停止异常 WireProxy 服务；为避免抢占 40000 端口，停止连接流程。'
            return 1
        }
    fi

    if port_listening "$WARP_PROXY_PORT"; then
        warn "TCP $WARP_PROXY_PORT 已被进程占用且未通过 WARP 检查。请运行：
sb-manager cf diagnose"
    else
        if warp_wireproxy_configured; then
            warp_wireproxy_start_and_verify && return 0
        fi
        if ! port_listening "$WARP_PROXY_PORT"; then
            warp_official_connect_and_verify && return 0
        fi
    fi

    warn '没有可用且健康的 WARP SOCKS5 后端。Debian/Ubuntu VPS 可运行 sb-manager warp install 安装 WireProxy。'
    if [ -s "$WARP_STATE_FILE" ] && [ "$(jq -r '.enabled // false' "$WARP_STATE_FILE" 2>/dev/null)" = true ]; then
        warn '检测到已有 WARP 分流处于启用状态；正在关闭分流并恢复 direct 出站。'
        warp_disable_routing || warn '自动关闭分流失败，请执行：
sb-manager warp recover'
    fi
    return 1
}

warp_status() {
    printf '%s\n' '========== WARP 后端状态 =========='
    if warp_wireproxy_configured; then
        printf '%s\n' 'Linux WireProxy：已安装 / 已配置'
        if warp_wireproxy_service_active; then
            printf '%s\n' 'WireProxy 服务：active'
        else
            printf '%s\n' 'WireProxy 服务：inactive（仅安装不代表正在使用）'
        fi
    else
        printf '%s\n' 'Linux WireProxy：未配置'
    fi

    if command -v warp-cli >/dev/null 2>&1; then
        printf '\n--- Cloudflare 官方 WARP 客户端 ---\n'
        warp-cli status 2>&1 || true
        warp-cli settings 2>&1 || true
    else
        printf '%s\n' 'Cloudflare 官方 WARP 客户端：未安装'
    fi

    if [ -s "$WARP_OUTBOUND_STATE_FILE" ] && [ "$(jq -r '.enabled // false' "$WARP_OUTBOUND_STATE_FILE" 2>/dev/null)" = true ]; then
        msg '当前实际出站：sing-box WireGuard Endpoint（Cloudflare WARP）；此模式不使用本地 SOCKS5 端口。'
    else
        selected_backend=$(warp_active_backend 2>/dev/null || true)
        case "$selected_backend" in
            official) msg "当前实际可用后端：Cloudflare 官方 WARP Local Proxy（127.0.0.1:$WARP_PROXY_PORT）。WireProxy 不会被启动。" ;;
            wireproxy) msg "当前实际可用后端：Linux WireProxy/WARP（127.0.0.1:$WARP_PROXY_PORT）。" ;;
            *) warn "没有检测到健康的 WARP SOCKS5 后端（端口 $WARP_PROXY_PORT）。请执行：
sb-manager cf diagnose" ;;
        esac
    fi

    if [ -s "$WARP_STATE_FILE" ]; then
        printf '\nWARP 域名分流状态：'
        jq -r '"enabled=" + ((.enabled // false)|tostring) + "\n域名后缀=" + ((.domain_suffixes // [])|join(","))' "$WARP_STATE_FILE" 2>/dev/null || cat "$WARP_STATE_FILE"
    fi
    if [ -s "$WARP_OUTBOUND_STATE_FILE" ]; then
        printf '\nWARP 全局出站状态：'
        jq -r '"enabled=" + ((.enabled // false)|tostring) + "\n出口：Cloudflare WARP WireGuard Endpoint"' "$WARP_OUTBOUND_STATE_FILE" 2>/dev/null || true
    else
        printf '\nWARP 全局出站状态：未配置\n'
    fi
}

warp_udp_family_probe() {
    warp_probe_family=$1
    warp_probe_address=$2
    warp_probe_port=$3
    command -v python3 >/dev/null 2>&1 || return 1
    python3 - "$warp_probe_family" "$warp_probe_address" "$warp_probe_port" <<'PY'
import socket
import sys
family, address, port = sys.argv[1], sys.argv[2], int(sys.argv[3])
af = socket.AF_INET if family == "4" else socket.AF_INET6
sock = None
try:
    sock = socket.socket(af, socket.SOCK_DGRAM)
    target = (address, port) if family == "4" else (address, port, 0, 0)
    sock.connect(target)
except OSError:
    sys.exit(1)
finally:
    if sock is not None:
        sock.close()
PY
}

# Resolve WGCF's endpoint to a numeric address that the host can actually use.
# Prefer IPv4 when both families have a route; keep the original profile intact.
warp_wireproxy_select_endpoint() {
    warp_endpoint=$1
    case "$warp_endpoint" in
        \[*\]:*)
            warp_host=${warp_endpoint#\[}
            warp_host=${warp_host%%]*}
            warp_port=${warp_endpoint##*:}
            ;;
        *:*)
            warp_host=${warp_endpoint%:*}
            warp_port=${warp_endpoint##*:}
            ;;
        *)
            warp_host=$warp_endpoint
            warp_port=2408
            ;;
    esac
    case "$warp_port" in ''|*[!0-9]*) return 1 ;; esac
    [ "$warp_port" -ge 1 ] && [ "$warp_port" -le 65535 ] || return 1

    warp_v4_candidates=
    warp_v6_candidates=
    if valid_ipv4_address "$warp_host"; then
        warp_v4_candidates=$warp_host
    elif valid_ipv6_literal "$warp_host"; then
        warp_v6_candidates=$warp_host
    else
        command -v getent >/dev/null 2>&1 || return 1
        warp_v4_candidates=$(getent ahostsv4 "$warp_host" 2>/dev/null | awk '!seen[$1]++ {print $1}')
        warp_v6_candidates=$(getent ahostsv6 "$warp_host" 2>/dev/null | awk '!seen[$1]++ {print $1}')
    fi

    for warp_family in 4 6; do
        if [ "$warp_family" = 4 ]; then
            warp_candidates=$warp_v4_candidates
        else
            warp_candidates=$warp_v6_candidates
        fi
        for warp_candidate in $warp_candidates; do
            if [ "$warp_family" = 4 ]; then
                valid_ipv4_address "$warp_candidate" || continue
            else
                valid_ipv6_literal "$warp_candidate" || continue
            fi
            command -v ip >/dev/null 2>&1 || continue
            ip -"$warp_family" route get "$warp_candidate" >/dev/null 2>&1 || continue
            warp_udp_family_probe "$warp_family" "$warp_candidate" "$warp_port" || continue
            printf '%s|%s|%s\n' "$warp_candidate" "$warp_port" "$warp_family"
            return 0
        done
    done
    return 1
}

warp_wireproxy_prepare_profile() {
    warp_profile_source="$WARP_WIREPROXY_DIR/wgcf-profile.conf"
    warp_profile_target="$WARP_WIREPROXY_DIR/wgcf-profile-wireproxy.conf"
    [ -s "$warp_profile_source" ] || { warn '缺少 WGCF 原始配置；请先执行 sb-manager warp install。'; return 1; }
    chmod 0600 "$warp_profile_source" || { warn '无法保护 WGCF 原始 profile 权限。'; return 1; }
    warp_profile_endpoint=$(awk '
        /^\[Peer\][[:space:]]*$/ { in_peer=1; next }
        /^\[/ { if (in_peer) exit }
        in_peer && tolower($0) ~ /^[[:space:]]*endpoint[[:space:]]*=/ {
            sub(/^[^=]*=[[:space:]]*/, "")
            gsub(/[[:space:]]+$/, "")
            print
            exit
        }
    ' "$warp_profile_source")
    [ -n "$warp_profile_endpoint" ] || { warn 'WGCF 配置中没有找到 Peer Endpoint。'; return 1; }
    warp_selected_endpoint=$(warp_wireproxy_select_endpoint "$warp_profile_endpoint") || {
        warn '无法为 WireProxy 选择可用的 UDP Endpoint 地址族。请检查 IPv4/IPv6 Socket、默认路由和 Endpoint DNS；原始 WGCF 配置未修改。'
        return 1
    }
    old_ifs=$IFS
    IFS='|'
    set -- $warp_selected_endpoint
    IFS=$old_ifs
    warp_selected_ip=$1
    warp_selected_port=$2
    warp_selected_family=$3
    if [ "$warp_selected_family" = 6 ]; then
        warp_selected_endpoint="[$warp_selected_ip]:$warp_selected_port"
    else
        warp_selected_endpoint="$warp_selected_ip:$warp_selected_port"
    fi

    warp_profile_tmp="$warp_profile_target.tmp.$$"
    if ! awk -v endpoint="$warp_selected_endpoint" '
        BEGIN { section=""; replaced=0; count=0 }
        {
            trimmed=$0
            sub(/^[[:space:]]+/, "", trimmed)
            if (trimmed ~ /^\[[^]]+\][[:space:]]*$/) {
                section=tolower(trimmed)
                gsub(/[[:space:]]/, "", section)
            }
            if (section == "[peer]" && tolower(trimmed) ~ /^endpoint[[:space:]]*=/) {
                count++
                if (count == 1) {
                    print "Endpoint = " endpoint
                    replaced=1
                    next
                }
            }
            print
        }
        END { if (!replaced || count != 1) exit 9 }
    ' "$warp_profile_source" > "$warp_profile_tmp"; then
        rm -f "$warp_profile_tmp"
        warn '无法安全改写 WGCF Peer Endpoint（要求恰好一个 Peer Endpoint）；原始配置未修改。'
        return 1
    fi
    chmod 0600 "$warp_profile_tmp" || { rm -f "$warp_profile_tmp"; return 1; }
    if [ -s "$warp_profile_target" ]; then
        if ! cmp -s "$warp_profile_target" "$warp_profile_tmp"; then
            cp -p "$warp_profile_target" "$warp_profile_target.backup.$(date -u +%Y%m%dT%H%M%SZ)" || { rm -f "$warp_profile_tmp"; return 1; }
        fi
    fi
    mv -f "$warp_profile_tmp" "$warp_profile_target" || return 1
    msg "WireProxy 外层 UDP Endpoint 已固定为 IPv$warp_selected_family：$warp_selected_endpoint；原 WGCF profile 保留不变。"
}

warp_wireproxy_prepare_config() {
    warp_wireproxy_prepare_profile || return 1
    wireproxy_tmp="$WARP_WIREPROXY_CONFIG.tmp.$$"
    cat > "$wireproxy_tmp" <<EOF || return 1
WGConfig = $WARP_WIREPROXY_DIR/wgcf-profile-wireproxy.conf

[Socks5]
BindAddress = 127.0.0.1:$WARP_PROXY_PORT
EOF
    chmod 0600 "$wireproxy_tmp" || { rm -f "$wireproxy_tmp"; return 1; }
    if ! "$WARP_WIREPROXY_BIN" -c "$wireproxy_tmp" -n >/dev/null 2>&1; then
        rm -f "$wireproxy_tmp"
        warn 'WireProxy 配置检查失败；没有覆盖当前配置。'
        return 1
    fi
    if [ -s "$WARP_WIREPROXY_CONFIG" ] && ! cmp -s "$WARP_WIREPROXY_CONFIG" "$wireproxy_tmp"; then
        cp -p "$WARP_WIREPROXY_CONFIG" "$WARP_WIREPROXY_CONFIG.backup.$(date -u +%Y%m%dT%H%M%SZ)" || { rm -f "$wireproxy_tmp"; return 1; }
    fi
    mv -f "$wireproxy_tmp" "$WARP_WIREPROXY_CONFIG" || return 1
}

warp_wireproxy_write_service() {
    service_tmp="/etc/systemd/system/$WARP_WIREPROXY_SERVICE.new.$$"
    cat > "$service_tmp" <<EOF || return 1
[Unit]
Description=Cloudflare WARP WireGuard userspace SOCKS5 proxy for sing-box
Wants=network-online.target
After=network-online.target
StartLimitIntervalSec=60
StartLimitBurst=3

[Service]
Type=simple
ExecStart=$WARP_WIREPROXY_BIN -c $WARP_WIREPROXY_CONFIG
Restart=on-failure
RestartSec=10
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=true
ReadOnlyPaths=$WARP_WIREPROXY_CONFIG $WARP_WIREPROXY_DIR/wgcf-profile-wireproxy.conf
RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX AF_NETLINK

[Install]
WantedBy=multi-user.target
EOF
    chmod 0644 "$service_tmp" || { rm -f "$service_tmp"; return 1; }
    service_target="/etc/systemd/system/$WARP_WIREPROXY_SERVICE"
    if [ -s "$service_target" ] && ! cmp -s "$service_target" "$service_tmp"; then
        cp -p "$service_target" "$service_target.backup.$(date -u +%Y%m%dT%H%M%SZ).$$" || { rm -f "$service_tmp"; return 1; }
    fi
    mv -f "$service_tmp" "$service_target" || { rm -f "$service_tmp"; return 1; }
}

warp_wireproxy_configured() {
    [ -x "$WARP_WIREPROXY_BIN" ] &&
        [ -s "$WARP_WIREPROXY_CONFIG" ] &&
        [ -s "$WARP_WIREPROXY_DIR/wgcf-profile.conf" ] &&
        [ -s "/etc/systemd/system/$WARP_WIREPROXY_SERVICE" ]
}

warp_wireproxy_service_active() {
    command -v systemctl >/dev/null 2>&1 && systemctl is-active --quiet "$WARP_WIREPROXY_SERVICE"
}

# Return the process name currently listening on the shared local SOCKS port,
# when ss exposes process metadata. Empty output means owner is unknown.
warp_proxy_listener_owner() {
    command -v ss >/dev/null 2>&1 || return 1
    ss -lntp 2>/dev/null |
        grep -E "127\\.0\\.0\\.1:${WARP_PROXY_PORT}([[:space:]]|$)|\\[::1\\]:${WARP_PROXY_PORT}([[:space:]]|$)" |
        sed -n 's/.*users:(("\([^"]*\)".*/\1/p' |
        head -n 1
}

warp_official_proxy_ready() {
    command -v warp-cli >/dev/null 2>&1 || return 1
    official_settings=$(warp-cli settings 2>/dev/null) || return 1
    warp_settings_is_proxy "$official_settings" || return 1
    warp_settings_use_masque "$official_settings" || return 1
    official_owner=$(warp_proxy_listener_owner 2>/dev/null || true)
    [ -z "$official_owner" ] || [ "$official_owner" = warp-svc ] || return 1
    if [ -z "$official_owner" ] && warp_wireproxy_service_active; then
        return 1
    fi
    warp_proxy_healthcheck
}

warp_wireproxy_ready() {
    warp_wireproxy_configured || return 1
    warp_wireproxy_service_active || return 1
    wireproxy_owner=$(warp_proxy_listener_owner 2>/dev/null || true)
    [ -z "$wireproxy_owner" ] || [ "$wireproxy_owner" = wireproxy ] || return 1
    # If process metadata is unavailable and the official client is also
    # configured for Local Proxy, the shared port owner is ambiguous. Fail
    # closed instead of attributing the other backend's response to WireProxy.
    if [ -z "$wireproxy_owner" ] && command -v warp-cli >/dev/null 2>&1; then
        wireproxy_official_settings=$(warp-cli settings 2>&1 || true)
        warp_settings_is_proxy "$wireproxy_official_settings" && return 1
    fi
    warp_proxy_healthcheck
}

# Print exactly one selected healthy backend. An already healthy official
# WARP proxy takes precedence over an installed but inactive WireProxy unit.
warp_active_backend() {
    if warp_official_proxy_ready; then
        printf '%s\n' official
        return 0
    fi
    if warp_wireproxy_ready; then
        printf '%s\n' wireproxy
        return 0
    fi
    return 1
}

warp_wireproxy_start_and_verify() {
    warp_wireproxy_configured || return 1
    warp_wireproxy_prepare_config || return 1
    warp_wireproxy_write_service || return 1
    systemctl daemon-reload || return 1
    systemctl reset-failed "$WARP_WIREPROXY_SERVICE" >/dev/null 2>&1 || true
    systemctl "${1:-start}" "$WARP_WIREPROXY_SERVICE" || return 1
    warp_attempt=0
    while [ "$warp_attempt" -lt 20 ]; do
        if warp_wireproxy_ready; then
            msg "Linux WireGuard/WARP SOCKS5 已就绪：127.0.0.1:$WARP_PROXY_PORT；Cloudflare trace 返回 warp=on/plus。"
            return 0
        fi
        sleep 2
        warp_attempt=$((warp_attempt + 1))
    done
    warn 'WireProxy 服务已启动，但 SOCKS5/WARP trace 健康检查失败。最近服务日志：'
    journalctl -u "$WARP_WIREPROXY_SERVICE" -n 35 --no-pager 2>&1 || true
    systemctl stop "$WARP_WIREPROXY_SERVICE" || true
    return 1
}

warp_wireproxy_install() {
    need_root
    [ -f /etc/debian_version ] || { warn 'WireProxy 自动部署目前仅支持 Debian/Ubuntu systemd。'; return 1; }
    [ -d /run/systemd/system ] && command -v systemctl >/dev/null 2>&1 || { warn '未检测到运行中的 systemd。'; return 1; }
    set --
    for package in curl jq tar python3; do
        command -v "$package" >/dev/null 2>&1 || set -- "$@" "$package"
    done
    command -v ip >/dev/null 2>&1 || set -- "$@" iproute2
    command -v sha256sum >/dev/null 2>&1 || set -- "$@" coreutils
    command -v ss >/dev/null 2>&1 || set -- "$@" iproute2
    if [ "$#" -gt 0 ]; then
        apt-get update && debian_install_packages --no-install-recommends "$@" || return 1
    fi
    if port_listening "$WARP_PROXY_PORT" && ! warp_official_proxy_ready && ! warp_wireproxy_service_active; then
        warn "TCP $WARP_PROXY_PORT 已被进程占用。请运行 sb-manager warp diagnose。"
        return 1
    fi

    case "$(uname -m)" in
        x86_64|amd64) wgcf_asset=wgcf_2.3.1_linux_amd64; wireproxy_asset=wireproxy_linux_amd64.tar.gz ;;
        aarch64|arm64) wgcf_asset=wgcf_2.3.1_linux_arm64; wireproxy_asset=wireproxy_linux_arm64.tar.gz ;;
        *) warn "WireProxy/WGCF 自动安装暂不支持架构：$(uname -m)"; return 1 ;;
    esac

    install -d -m 0700 "$WARP_WIREPROXY_DIR" || return 1
    download_dir=$(mktemp -d "${TMPDIR:-/tmp}/sb-warp-wireproxy.XXXXXX") || return 1
    download_cleanup() { rm -rf "$download_dir"; }

    wgcf_base='https://github.com/ViRb3/wgcf/releases/download/v2.3.1'
    wireproxy_base='https://github.com/windtf/wireproxy/releases/download/v1.1.3'
    msg '正在下载并校验 WGCF / WireProxy（均为第三方开源工具，不是 Cloudflare 官方二进制）。'

    curl -fsSL --retry 3 --connect-timeout 10 --max-time 180 "$wgcf_base/checksums.txt" -o "$download_dir/wgcf-checksums.txt" || {
        download_cleanup; warn '无法下载 WGCF 校验清单。'; return 1;
    }
    curl -fsSL --retry 3 --connect-timeout 10 --max-time 180 "$wgcf_base/$wgcf_asset" -o "$download_dir/$wgcf_asset" || {
        download_cleanup; warn '无法下载 WGCF。'; return 1;
    }
    wgcf_expected=$(awk -v file="$wgcf_asset" '$2 == file || $2 == "*" file {print $1; exit}' "$download_dir/wgcf-checksums.txt")
    [ -n "$wgcf_expected" ] || { download_cleanup; warn 'WGCF 校验清单中没有当前架构的文件。'; return 1; }
    wgcf_actual=$(sha256sum "$download_dir/$wgcf_asset" | awk '{print $1}')
    [ "$wgcf_actual" = "$wgcf_expected" ] || { download_cleanup; warn 'WGCF SHA-256 校验失败。'; return 1; }

    curl -fsSL --retry 3 --connect-timeout 10 --max-time 180 "$wireproxy_base/checksums.txt" -o "$download_dir/wireproxy-checksums.txt" || {
        download_cleanup; warn '无法下载 WireProxy 校验清单。'; return 1;
    }
    curl -fsSL --retry 3 --connect-timeout 10 --max-time 180 "$wireproxy_base/$wireproxy_asset" -o "$download_dir/$wireproxy_asset" || {
        download_cleanup; warn '无法下载 WireProxy。'; return 1;
    }
    wireproxy_expected=$(awk -v file="$wireproxy_asset" '$2 == file || $2 == "*" file {print $1; exit}' "$download_dir/wireproxy-checksums.txt")
    [ -n "$wireproxy_expected" ] || { download_cleanup; warn 'WireProxy 校验清单中没有当前架构的文件。'; return 1; }
    wireproxy_actual=$(sha256sum "$download_dir/$wireproxy_asset" | awk '{print $1}')
    [ "$wireproxy_actual" = "$wireproxy_expected" ] || { download_cleanup; warn 'WireProxy SHA-256 校验失败。'; return 1; }

    mkdir -p "$download_dir/wireproxy" || { download_cleanup; return 1; }
    tar -xzf "$download_dir/$wireproxy_asset" -C "$download_dir/wireproxy" || { download_cleanup; warn 'WireProxy 压缩包解压失败。'; return 1; }
    wireproxy_candidate=$(find "$download_dir/wireproxy" -type f -name wireproxy -print | head -n 1)
    [ -n "$wireproxy_candidate" ] || { download_cleanup; warn '压缩包中没有 wireproxy 可执行文件。'; return 1; }
    for binary in "$WARP_WGCF_BIN" "$WARP_WIREPROXY_BIN"; do
        [ -e "$binary" ] || touch "$APP_DIR/managed-${binary##*/}" || { download_cleanup; return 1; }
    done
    if ! install -m 0755 "$download_dir/$wgcf_asset" "$WARP_WGCF_BIN.new.$$" ||
        ! install -m 0755 "$wireproxy_candidate" "$WARP_WIREPROXY_BIN.new.$$" ||
        ! mv -f "$WARP_WGCF_BIN.new.$$" "$WARP_WGCF_BIN" ||
        ! mv -f "$WARP_WIREPROXY_BIN.new.$$" "$WARP_WIREPROXY_BIN"; then
        rm -f "$WARP_WGCF_BIN.new.$$" "$WARP_WIREPROXY_BIN.new.$$"
        download_cleanup
        return 1
    fi
    download_cleanup

    if [ ! -s "$WARP_WIREPROXY_DIR/wgcf-account.toml" ]; then
        msg '首次注册 Cloudflare WARP 账户。WGCF 会在终端要求确认服务条款，请按提示输入。'
        (cd "$WARP_WIREPROXY_DIR" && "$WARP_WGCF_BIN" register) || { warn 'WGCF 注册失败。'; return 1; }
    else
        msg '检测到已有 WGCF 账户，保留并继续使用。'
    fi
    if [ -s "$WARP_WIREPROXY_DIR/wgcf-profile.conf" ]; then
        cp -p "$WARP_WIREPROXY_DIR/wgcf-profile.conf" "$WARP_WIREPROXY_DIR/wgcf-profile.conf.backup.$(date -u +%Y%m%dT%H%M%SZ)" || return 1
    fi
    (cd "$WARP_WIREPROXY_DIR" && "$WARP_WGCF_BIN" generate --keepalive=25) || { warn 'WGCF WireGuard 配置生成失败。'; return 1; }
    [ -s "$WARP_WIREPROXY_DIR/wgcf-profile.conf" ] || { warn 'WGCF 没有生成 wgcf-profile.conf。'; return 1; }
    chmod 0600 "$WARP_WIREPROXY_DIR/wgcf-account.toml" "$WARP_WIREPROXY_DIR/wgcf-profile.conf" || return 1

    warp_wireproxy_prepare_config || return 1
    warp_wireproxy_write_service || return 1
    systemctl daemon-reload || { warn 'systemd daemon-reload 失败。'; return 1; }

    if warp_official_proxy_ready; then
        systemctl disable --now "$WARP_WIREPROXY_SERVICE" >/dev/null 2>&1 || true
        msg "检测到官方 WARP Local Proxy 已健康运行；WireProxy 已安装但保持 disabled，避免争抢 127.0.0.1:$WARP_PROXY_PORT。当前继续使用官方 WARP。"
        return 0
    fi

    if ! warp_wireproxy_start_and_verify restart; then
        warn 'WireProxy 已安装但未通过健康检查。日志：journalctl -u '$WARP_WIREPROXY_SERVICE' -n 100 --no-pager'
        return 1
    fi
    systemctl enable "$WARP_WIREPROXY_SERVICE" || { warn 'WireProxy systemd 服务启用失败。'; return 1; }
    if [ -s "$WARP_STATE_FILE" ] && [ "$(jq -r '.enabled // false' "$WARP_STATE_FILE" 2>/dev/null || printf false)" = true ]; then
        build_config require-warp || return 1
    fi
    msg 'Linux WARP WireProxy 后端已安装。它使用用户态 WireGuard，不创建 wg0、不修改 VPS 默认路由；sing-box 仍只把配置的 TCP 域名交给本机 SOCKS5。'
}


warp_wireproxy_repair_fail_safe() {
    if [ -s "$WARP_STATE_FILE" ] && [ "$(jq -r '.enabled // false' "$WARP_STATE_FILE" 2>/dev/null || printf false)" = true ]; then
        warn 'WireProxy 修复未成功；为避免目标域名流量被送入失效代理，正在关闭 WARP 域名分流并恢复 Direct（已保存的域名后缀会保留）。'
        warp_disable_routing || warn '自动恢复 Direct 失败；请立即执行 sb-manager warp recover。'
    fi
}

warp_wireproxy_repair() {
    need_root
    [ -f /etc/debian_version ] || { warn 'WireProxy 自动修复目前仅支持 Debian/Ubuntu systemd。'; return 1; }
    [ -d /run/systemd/system ] && command -v systemctl >/dev/null 2>&1 || { warn '未检测到运行中的 systemd。'; return 1; }
    if [ -s "$WARP_OUTBOUND_STATE_FILE" ] && [ "$(jq -r '.enabled // false' "$WARP_OUTBOUND_STATE_FILE" 2>/dev/null)" = true ]; then
        warn '当前启用了 WARP 全局出站；请先关闭全局出站，再修复域名分流后端。'
        return 1
    fi
    if warp_official_proxy_ready; then
        msg '检测到官方 WARP Local Proxy 已健康运行；无需启动 WireProxy，也不会争抢 SOCKS5 端口。'
        return 0
    fi
    if [ ! -x "$WARP_WIREPROXY_BIN" ] || [ ! -x "$WARP_WGCF_BIN" ] ||
       [ ! -s "$WARP_WIREPROXY_DIR/wgcf-account.toml" ] ||
       [ ! -s "$WARP_WIREPROXY_DIR/wgcf-profile.conf" ] ||
       [ ! -s "/etc/systemd/system/$WARP_WIREPROXY_SERVICE" ]; then
        msg 'WireProxy 安装文件或 WGCF profile 不完整，转入完整安装流程。'
        if warp_wireproxy_install; then return 0; fi
        warp_wireproxy_repair_fail_safe
        return 1
    fi
    if ! command -v python3 >/dev/null 2>&1; then
        if ! apt-get update || ! debian_install_packages --no-install-recommends python3; then
            warp_wireproxy_repair_fail_safe
            return 1
        fi
    fi
    if ! command -v ip >/dev/null 2>&1; then
        if ! apt-get update || ! debian_install_packages --no-install-recommends iproute2; then
            warp_wireproxy_repair_fail_safe
            return 1
        fi
    fi
    systemctl stop "$WARP_WIREPROXY_SERVICE" >/dev/null 2>&1 || true
    systemctl reset-failed "$WARP_WIREPROXY_SERVICE" >/dev/null 2>&1 || true
    if port_listening "$WARP_PROXY_PORT"; then
        warn "本机 SOCKS5 端口 $WARP_PROXY_PORT 仍被占用；为避免覆盖其他进程，停止 WireProxy 修复。"
        warp_wireproxy_repair_fail_safe
        return 1
    fi
    if ! warp_wireproxy_prepare_config; then
        warp_wireproxy_repair_fail_safe
        return 1
    fi
    if ! warp_wireproxy_write_service; then
        warp_wireproxy_repair_fail_safe
        return 1
    fi
    if ! systemctl daemon-reload; then
        warp_wireproxy_repair_fail_safe
        return 1
    fi
    if ! warp_wireproxy_start_and_verify restart; then
        warp_wireproxy_repair_fail_safe
        warn 'WireProxy 自动修复未通过健康检查；请检查 journalctl -u sing-box-warp-wireproxy.service -n 100 --no-pager。'
        return 1
    fi
    systemctl enable "$WARP_WIREPROXY_SERVICE" || { warn 'WireProxy 已运行，但无法设置开机启动。'; return 1; }
    msg 'WireProxy 修复完成：已使用本机可用的 IPv4/IPv6 UDP Endpoint，SOCKS5/WARP trace 健康检查通过。'
}

warp_official_install() {
    need_root
    if [ -f /etc/alpine-release ]; then
        warn '当前 Alpine 不提供本脚本自动安装 Cloudflare WARP 的受支持官方仓库；请使用 Debian/Ubuntu，或自行安装兼容的 warp-cli。'
        return 1
    fi
    [ -f /etc/debian_version ] || { warn 'WARP 自动安装仅支持 Debian/Ubuntu。'; return 1; }
    command -v curl >/dev/null 2>&1 || { apt-get update && apt-get install -y curl || return 1; }
    command -v gpg >/dev/null 2>&1 || { apt-get update && apt-get install -y gpg || return 1; }
    install -d -m 0755 /usr/share/keyrings || return 1
    install -d -m 0750 "$APP_DIR" || return 1
    [ -e /usr/share/keyrings/cloudflare-warp-archive-keyring.gpg ] || touch "$APP_DIR/managed-warp-key" || return 1
    [ -e /etc/apt/sources.list.d/cloudflare-client.list ] || touch "$APP_DIR/managed-warp-source" || return 1
    if ! dpkg-query -W -f='${Status}' cloudflare-warp 2>/dev/null | grep -qx 'install ok installed'; then
        touch "$APP_DIR/managed-warp-package" || return 1
    fi
    curl -fsSL https://pkg.cloudflareclient.com/pubkey.gpg | gpg --dearmor --yes -o /usr/share/keyrings/cloudflare-warp-archive-keyring.gpg || return 1
    printf '%s\n' "deb [signed-by=/usr/share/keyrings/cloudflare-warp-archive-keyring.gpg] https://pkg.cloudflareclient.com/ $(. /etc/os-release && printf '%s' "$VERSION_CODENAME") main" > /etc/apt/sources.list.d/cloudflare-client.list || return 1
    apt-get update || return 1
    DEBIAN_FRONTEND=noninteractive apt-get install -y cloudflare-warp || return 1
    command -v warp-cli >/dev/null 2>&1 || return 1

    if [ -d /run/systemd/system ] && command -v systemctl >/dev/null 2>&1; then
        systemctl enable --now warp-svc.service || { warn '无法启动 warp-svc.service。'; return 1; }
    elif command -v service >/dev/null 2>&1; then
        service warp-svc start || { warn '无法启动 warp-svc 服务。'; return 1; }
    else
        warn '未找到可用的服务管理器，无法启动 warp-svc。'
        return 1
    fi

    if ! warp-cli registration show >/dev/null 2>&1; then
        warp-cli --accept-tos registration new || { warn 'WARP 注册失败。'; return 1; }
    fi

    # Never connect until Local Proxy mode, MASQUE and its port are verified.
    if ! warp_official_proxy_ready; then
        warp_configure_proxy_mode && warp_official_connect_and_verify || return 1
    fi
    if [ -s "$WARP_STATE_FILE" ] && [ "$(jq -r '.enabled // false' "$WARP_STATE_FILE" 2>/dev/null)" = true ]; then
        build_config require-warp || return 1
    fi
    msg 'WARP 安装和 Local Proxy 连通性检查完成。VPS 默认路由保持直连。'
}

warp_enable_routing() {
    need_root
    if [ -s "$WARP_OUTBOUND_STATE_FILE" ] && [ "$(jq -r '.enabled // false' "$WARP_OUTBOUND_STATE_FILE" 2>/dev/null)" = true ]; then
        warn '当前已启用 WARP 全局出站。请先执行 sb-manager warp outbound disable，再启用域名分流。'
        return 1
    fi
    [ -s "$WARP_STATE_FILE" ] || { warn '请先添加一个或多个域名后缀，例如：
sb-manager domain add example.com google.com'; return 1; }
    jq -e '(.domain_suffixes // []) | type == "array" and length > 0 and all(.[]; type == "string")' "$WARP_STATE_FILE" >/dev/null 2>&1 ||
        { warn '没有可用的域名后缀规则。请先执行
sb-manager domain add example.com google.com'; return 1; }

    # Verify the actual SOCKS5 proxy before writing an enabled route.
    warp_connect_and_verify || { warn 'WARP 代理不可用，未启用域名分流；原 sing-box 配置保持不变。'; return 1; }

    warp_state_backup="$WARP_STATE_FILE.rollback.$$"
    cp -p "$WARP_STATE_FILE" "$warp_state_backup" || { warn '无法备份 WARP 分流状态。'; return 1; }
    warp_state_tmp="$WARP_STATE_FILE.tmp.$$"
    if ! jq '.enabled=true' "$WARP_STATE_FILE" > "$warp_state_tmp" ||
        ! chmod 0600 "$warp_state_tmp" ||
        ! mv -f "$warp_state_tmp" "$WARP_STATE_FILE"; then
        rm -f "$warp_state_tmp"
        cp -p "$warp_state_backup" "$WARP_STATE_FILE"
        rm -f "$warp_state_backup"
        warn '无法保存 WARP 分流状态；原配置未更改。'
        return 1
    fi

    if ! build_config require-warp; then
        cp -p "$warp_state_backup" "$WARP_STATE_FILE"
        rm -f "$warp_state_backup"
        warn 'WARP 分流配置未能安全应用，已恢复原分流状态。'
        return 1
    fi
    rm -f "$warp_state_backup"
    msg "已启用 TCP 域名后缀 WARP 分流；UDP、DNS 和未匹配域名继续使用原有直连路径。"
}

warp_disable_routing() {
    need_root
    [ -s "$WARP_STATE_FILE" ] || { msg 'WARP 分流尚未配置。'; return 0; }
    warp_state_backup="$WARP_STATE_FILE.rollback.$$"
    cp -p "$WARP_STATE_FILE" "$warp_state_backup" || { warn '无法备份 WARP 分流状态。'; return 1; }
    warp_state_tmp="$WARP_STATE_FILE.tmp.$$"
    if ! jq '.enabled=false' "$WARP_STATE_FILE" > "$warp_state_tmp" ||
        ! chmod 0600 "$warp_state_tmp" ||
        ! mv -f "$warp_state_tmp" "$WARP_STATE_FILE"; then
        rm -f "$warp_state_tmp"
        cp -p "$warp_state_backup" "$WARP_STATE_FILE"
        rm -f "$warp_state_backup"
        warn '无法关闭 WARP 分流状态。'
        return 1
    fi
    if ! build_config; then
        cp -p "$warp_state_backup" "$WARP_STATE_FILE"
        rm -f "$warp_state_backup"
        warn '关闭 WARP 分流失败，已恢复原状态和配置。'
        return 1
    fi
    rm -f "$warp_state_backup"
    msg '已关闭 sing-box 的 WARP 域名分流；所有流量恢复原有直连规则。WARP 客户端仍保持连接。'
}

domain_suffix_command() {
    need_root
    action=${1:-list}
    if [ "$#" -gt 0 ]; then shift; fi
    if [ "$action" = list ]; then
        [ -s "$WARP_STATE_FILE" ] && jq -r '.domain_suffixes[]? // empty' "$WARP_STATE_FILE" || true
        return 0
    fi

    case "$action" in
        add|remove|del|delete)
            [ "$#" -gt 0 ] || err "用法：
sb-manager domain $action example.com another.example"
            # Accept multiple argv values, or one value containing commas,
            # semicolons, spaces, tabs, or newlines. Also accept *.example.com
            # and .example.com as user-friendly suffix notation.
            suffixes_json=$(jq -cn --args '
                def valid_suffix:
                    length > 0 and length <= 253 and
                    (split(".") as $labels
                     | all($labels[]; length > 0 and length <= 63 and
                         test("^[a-z0-9]([a-z0-9-]*[a-z0-9])?$")));
                [$ARGS.positional[]
                 | splits("[,;[:space:]]+")
                 | ascii_downcase
                 | sub("^\\*\\."; "")
                 | sub("^\\."; "")
                 | sub("\\.$"; "")]
                | map(select(length > 0))
                | unique
                | if length == 0 then error("no domain suffixes")
                  elif any(.[]; valid_suffix | not) then error("invalid domain suffix")
                  else .
                  end
            ' -- "$@") || err '域名后缀格式无效。请使用 example.com；多个后缀可用空格、逗号、分号或换行分隔。不要输入 URL、路径或端口。'
            suffix_count=$(printf '%s' "$suffixes_json" | jq 'length')
            [ "$suffix_count" -gt 0 ] || err '没有识别到有效的域名后缀。'
            ;;
        clear)
            ;;
        *)
            err '用法：
sb-manager domain {list|add|remove|clear} [suffix1 suffix2 ...]'
            ;;
    esac

    [ -s "$WARP_STATE_FILE" ] || (umask 077; printf '%s\n' '{"enabled":false,"domain_suffixes":[]}' > "$WARP_STATE_FILE") ||
        { warn '无法创建 WARP 分流状态文件。'; return 1; }
    jq -e 'type == "object" and ((.domain_suffixes // []) | type == "array" and all(.[]; type == "string"))' "$WARP_STATE_FILE" >/dev/null 2>&1 ||
        { warn 'WARP 分流状态文件格式无效；为保护现有配置，停止修改。'; return 1; }

    warp_was_enabled=$(jq -r '.enabled // false' "$WARP_STATE_FILE" 2>/dev/null || printf false)
    if [ "$action" = add ] && [ "$warp_was_enabled" = true ] && ! warp_proxy_healthcheck; then
        warn 'WARP 代理当前不可用；未添加规则，避免新域名被路由到失效代理。'
        return 1
    fi

    warp_state_backup="$WARP_STATE_FILE.rollback.$$"
    cp -p "$WARP_STATE_FILE" "$warp_state_backup" || { warn '无法备份 WARP 分流状态。'; return 1; }
    warp_state_tmp="$WARP_STATE_FILE.tmp.$$"
    case "$action" in
        add)
            if ! jq --argjson add "$suffixes_json" '
                .domain_suffixes =
                  (((.domain_suffixes // [])
                    | map(ascii_downcase | sub("^\\*\\."; "") | sub("^\\."; "") | sub("\\.$"; "")))
                   + $add | unique)
            ' "$WARP_STATE_FILE" > "$warp_state_tmp"; then
                rm -f "$warp_state_tmp" "$warp_state_backup"
                warn '无法生成批量添加后的域名规则。'
                return 1
            fi
            ;;
        remove|del|delete)
            if ! jq --argjson remove "$suffixes_json" '
                .domain_suffixes =
                  ((.domain_suffixes // [])
                   | map(ascii_downcase | sub("^\\*\\."; "") | sub("^\\."; "") | sub("\\.$"; ""))
                   | map(. as $suffix | select(($remove | index($suffix)) == null))
                   | unique)
                | if (.domain_suffixes | length) == 0 then .enabled = false else . end
            ' "$WARP_STATE_FILE" > "$warp_state_tmp"; then
                rm -f "$warp_state_tmp" "$warp_state_backup"
                warn '无法生成批量删除后的域名规则。'
                return 1
            fi
            ;;
        clear)
            if ! jq '.domain_suffixes=[] | .enabled=false' "$WARP_STATE_FILE" > "$warp_state_tmp"; then
                rm -f "$warp_state_tmp" "$warp_state_backup"
                return 1
            fi
            ;;
    esac

    if ! chmod 0600 "$warp_state_tmp" || ! mv -f "$warp_state_tmp" "$WARP_STATE_FILE"; then
        rm -f "$warp_state_tmp"
        cp -p "$warp_state_backup" "$WARP_STATE_FILE"
        rm -f "$warp_state_backup"
        warn '无法保存域名后缀规则。'
        return 1
    fi

    warp_now_enabled=$(jq -r '.enabled // false' "$WARP_STATE_FILE" 2>/dev/null || printf false)
    if [ "$warp_was_enabled" = true ] || [ "$warp_now_enabled" = true ]; then
        warp_build_mode=
        if [ "$action" = add ] && [ "$warp_now_enabled" = true ]; then
            warp_build_mode=require-warp
        fi
        if ! build_config "$warp_build_mode"; then
            cp -p "$warp_state_backup" "$WARP_STATE_FILE"
            rm -f "$warp_state_backup"
            warn '域名规则应用失败，已恢复原规则和 sing-box 配置。'
            return 1
        fi
    fi
    rm -f "$warp_state_backup"

    case "$action" in
        add) msg "已添加/确认 $suffix_count 个域名后缀：$(printf '%s' "$suffixes_json" | jq -r 'join(", ")')" ;;
        remove|del|delete) msg "已批量删除 $suffix_count 个域名后缀：$(printf '%s' "$suffixes_json" | jq -r 'join(", ")')" ;;
        clear) msg '已清空域名后缀并关闭域名分流。' ;;
    esac
}
warp_diagnose() {
    need_root
    diagnose_domain=${1:-}
    diagnose_failed=0
    msg '========== WARP 域名分流诊断 =========='
    printf '系统：'
    if [ -r /etc/os-release ]; then . /etc/os-release; printf '%s %s\n' "${PRETTY_NAME:-${ID:-Linux}}" "${VERSION_ID:-}"; else printf '未知\n'; fi
    printf 'sing-box：%s\n' "${SB_BIN:-未检测}"

    if [ -s "$WARP_STATE_FILE" ]; then
        if jq -e 'type == "object" and ((.enabled // false) | type == "boolean") and ((.domain_suffixes // []) | type == "array" and all(.[]; type == "string"))' "$WARP_STATE_FILE" >/dev/null 2>&1; then
            diagnose_enabled=$(jq -r '.enabled // false' "$WARP_STATE_FILE")
            diagnose_suffixes=$(jq -r '(.domain_suffixes // []) | join(", ")' "$WARP_STATE_FILE")
            printf '分流开关：%s\n域名后缀：%s\n' "$diagnose_enabled" "${diagnose_suffixes:-（空）}"
            [ "$diagnose_enabled" = true ] || { warn '分流状态未启用。'; diagnose_failed=1; }
            [ -n "$diagnose_suffixes" ] || { warn '域名后缀列表为空。'; diagnose_failed=1; }
        else
            warn "WARP 状态文件格式无效：$WARP_STATE_FILE"
            diagnose_failed=1
        fi
    else
        warn "WARP 状态文件不存在：$WARP_STATE_FILE"
        diagnose_failed=1
    fi

    selected_backend=$(warp_active_backend 2>/dev/null || true)
    case "$selected_backend" in
        official)
            printf '\n--- 当前活动后端：Cloudflare 官方 WARP ---\n'
            warp-cli --version 2>&1 || true
            warp-cli status 2>&1 || true
            warp-cli settings 2>&1 || true
            msg "官方 WARP Local Proxy 正在提供 SOCKS5：127.0.0.1:$WARP_PROXY_PORT。"
            msg 'SOCKS5 实际出站测试：通过（Cloudflare trace warp=on/plus）。'
            ;;
        wireproxy)
            printf '\n--- 当前活动后端：Linux WireProxy / WGCF ---\n'
            "$WARP_WIREPROXY_BIN" --version 2>&1 || true
            systemctl status "$WARP_WIREPROXY_SERVICE" --no-pager 2>&1 | tail -n 12 || true
            diagnose_families=$(systemctl show "$WARP_WIREPROXY_SERVICE" -p RestrictAddressFamilies --no-pager 2>/dev/null | sed -n 's/^RestrictAddressFamilies=//p')
            printf 'systemd RestrictAddressFamilies：%s\n' "${diagnose_families:-（systemd 未返回该属性）}"
            case " $diagnose_families " in
                *' AF_NETLINK '*) msg 'systemd 地址族白名单包含 AF_NETLINK：通过。' ;;
                *) warn 'systemd 地址族白名单缺少 AF_NETLINK；WireProxy 下次启动可能再次失败。请执行 sb-manager warp repair。'; diagnose_failed=1 ;;
            esac
            msg "WireProxy systemd 服务 active；SOCKS5 实际出站测试通过：127.0.0.1:$WARP_PROXY_PORT。"
            ;;
        *)
            warn '没有检测到健康的活动 WARP 后端。'
            diagnose_failed=1
            if warp_wireproxy_configured; then
                printf 'WireProxy 服务状态：'
                systemctl is-active "$WARP_WIREPROXY_SERVICE" 2>&1 || true
                diagnose_families=$(systemctl show "$WARP_WIREPROXY_SERVICE" -p RestrictAddressFamilies --no-pager 2>/dev/null | sed -n 's/^RestrictAddressFamilies=//p')
                printf 'systemd RestrictAddressFamilies：%s\n' "${diagnose_families:-（systemd 未返回该属性）}"
                case " $diagnose_families " in
                    *' AF_NETLINK '*) : ;;
                    *) warn '当前服务单元缺少 AF_NETLINK；warp repair 会重新生成正确的地址族白名单。' ;;
                esac
                diagnose_peer_endpoint=$(awk '/^\[Peer\][[:space:]]*$/ {p=1;next} /^\[/ {if(p)exit} p && tolower($0) ~ /^[[:space:]]*endpoint[[:space:]]*=/ {sub(/^[^=]*=[[:space:]]*/, ""); print; exit}' "$WARP_WIREPROXY_DIR/wgcf-profile.conf" 2>/dev/null || true)
                if [ -n "$diagnose_peer_endpoint" ]; then
                    diagnose_selected_endpoint=$(warp_wireproxy_select_endpoint "$diagnose_peer_endpoint" 2>/dev/null || true)
                    if [ -n "$diagnose_selected_endpoint" ]; then
                        printf 'WireProxy Endpoint 可用地址族候选：%s（IP|端口|地址族）\n' "$diagnose_selected_endpoint"
                    else
                        warn 'WireProxy Endpoint 没有找到可用的 UDP 地址族/路由；检查 IPv4/IPv6 Socket、路由和 DNS。'
                    fi
                fi
                printf '\n--- WireProxy 最近日志（不显示 WGCF 私钥）---\n'
                journalctl -u "$WARP_WIREPROXY_SERVICE" -n 35 --no-pager 2>&1 || true
                printf '\n修复命令：sb-manager warp repair\n'
            fi
            if command -v warp-cli >/dev/null 2>&1; then
                printf '\n官方 WARP 状态：\n'
                warp-cli status 2>&1 || true
                warp-cli settings 2>&1 || true
            fi
            ;;
    esac
    printf '\n--- sing-box 实际配置 ---\n'
    if [ -s "$CONFIG_FILE" ] && jq empty "$CONFIG_FILE" >/dev/null 2>&1; then
        if jq -e --argjson port "$WARP_PROXY_PORT" --slurpfile warp_state "$WARP_STATE_FILE" '
          ($warp_state[0].domain_suffixes // []) as $suffixes
          | ([.outbounds[]? | select(.tag == "warp-proxy")] ==
              [{type:"socks",tag:"warp-proxy",server:"127.0.0.1",server_port:$port}])
            and ([.route.rules[]? | select((.action == "sniff" and .network == ["tcp"]) or .outbound == "warp-proxy")] == [
              {network:["tcp"],action:"sniff"},
              {network:["tcp"],action:"route",outbound:"warp-proxy",domain:$suffixes,domain_suffix:($suffixes | map("." + .))}
            ])
            and (.route.final == "direct")
        ' "$CONFIG_FILE" >/dev/null 2>&1; then
            msg 'sing-box 配置包含 SOCKS WARP outbound、TCP sniff、WARP route 和 direct fallback。'
            jq -r '
              "WARP outbound：" + ([.outbounds[]? | select(.tag == "warp-proxy") | (.server + ":" + (.server_port|tostring))][0] // "missing") ,
              "路由规则：" + ([.route.rules[]? | select(.outbound == "warp-proxy") | ((.domain // []) + (.domain_suffix // [])) | join(", ")][0] // "missing") ,
              "route.final：" + (.route.final // "未设置")
            ' "$CONFIG_FILE"
        else
            warn 'sing-box 当前配置与已保存的 WARP 后缀、嗅探规则或 SOCKS5 端口不一致。'
            diagnose_failed=1
        fi
        if "$SB_BIN" check -c "$CONFIG_FILE" >/dev/null 2>&1; then
            msg 'sing-box 配置校验：通过。'
        else
            warn 'sing-box check 未通过；请查看 sing-box 日志。'
            diagnose_failed=1
        fi
    else
        warn "sing-box 配置不存在或不是有效 JSON：$CONFIG_FILE"
        diagnose_failed=1
    fi

    if [ "$SERVICE_KIND" = systemd ] && command -v systemctl >/dev/null 2>&1; then
        systemctl is-active --quiet sing-box && msg 'sing-box 服务：active' || { warn 'sing-box 服务未处于 active 状态。'; diagnose_failed=1; }
    fi

    if [ -n "$diagnose_domain" ]; then
        printf '\n--- 域名匹配模拟：%s ---\n' "$diagnose_domain"
        if printf '%s' "$diagnose_domain" | grep -Eq '^[A-Za-z0-9.-]+$' &&
            jq -e --arg host "$(printf '%s' "$diagnose_domain" | tr '[:upper:]' '[:lower:]' | sed 's/\.$//')" '
              any((.domain_suffixes // [])[]; . as $suffix | $host == $suffix or ($host | endswith("." + $suffix)))
            ' "$WARP_STATE_FILE" >/dev/null 2>&1; then
            msg '该域名命中当前保存的后缀列表（前提是 sing-box 能从代理请求或 TLS SNI/HTTP Host 获得域名）。'
        else
            warn '该域名没有命中当前保存的后缀列表。'
        fi
    fi

    printf '\n--- 匹配范围说明 ---\n'
    printf '%s\n' '当前分流只处理 TCP。UDP/QUIC、普通 DNS、裸 IP、TLS ECH 隐藏的内层 SNI，以及无法嗅探出域名的流量不会命中 WARP 域名规则，按 direct 处理。'
    printf '%s\n' 'Cloudflare 官方说明 Local Proxy 目前仅适用于桌面客户端；Linux VPS 推荐使用 wireproxy-install 部署用户态 WireGuard + SOCKS5 后端。'

    [ "$diagnose_failed" -eq 0 ] || return 1
    msg '诊断通过：本机 WARP SOCKS5 与 sing-box WARP 路由配置均已就绪。'
}

cf_http_probe() {
    cf_label=$1
    cf_url=$2
    shift 2
    cf_headers="$CF_DIAG_TMP/headers-$$"
    CF_HTTP_CODE=$(curl -sS -L --max-redirs 5 --connect-timeout 7 --max-time 25 "$@" \
        -D "$cf_headers" -o /dev/null -w '%{http_code}' "$cf_url" 2>/dev/null) || CF_HTTP_CODE=000
    [ -n "$CF_HTTP_CODE" ] || CF_HTTP_CODE=000
    CF_HTTP_CHALLENGE=$(awk 'tolower($1) == "cf-mitigated:" {gsub("\\r",""); value=$2} END {print value}' "$cf_headers" 2>/dev/null || true)
    CF_HTTP_RAY=$(awk 'tolower($1) == "cf-ray:" {$1=""; sub(/^[ \t]+/,""); gsub("\\r",""); value=$0} END {print value}' "$cf_headers" 2>/dev/null || true)
    printf '%s：HTTP %s' "$cf_label" "$CF_HTTP_CODE"
    [ -z "$CF_HTTP_CHALLENGE" ] || printf ' | cf-mitigated=%s' "$CF_HTTP_CHALLENGE"
    [ -z "$CF_HTTP_RAY" ] || printf ' | cf-ray=%s' "$CF_HTTP_RAY"
    printf '\n'
}

cf_trace_family() {
    cf_family=$1
    cf_trace=$(curl "-$cf_family" -fsS --connect-timeout 7 --max-time 15 \
        'https://www.cloudflare.com/cdn-cgi/trace' 2>/dev/null) || cf_trace=
    if [ -n "$cf_trace" ]; then
        cf_ip=$(printf '%s\n' "$cf_trace" | sed -n 's/^ip=//p' | head -n 1)
        cf_warp=$(printf '%s\n' "$cf_trace" | sed -n 's/^warp=//p' | head -n 1)
        cf_colo=$(printf '%s\n' "$cf_trace" | sed -n 's/^colo=//p' | head -n 1)
        printf 'IPv%s 直连：可访问 | IP=%s | warp=%s | colo=%s\n' "$cf_family" "${cf_ip:-未知}" "${cf_warp:-未知}" "${cf_colo:-未知}"
        return 0
    fi
    printf 'IPv%s 直连：失败或该地址族不可用。\n' "$cf_family"
    return 1
}

cf_warp_trace() {
    cf_trace=$(curl -fsS --connect-timeout 7 --max-time 15 \
        --socks5-hostname "127.0.0.1:${WARP_PROXY_PORT}" \
        'https://www.cloudflare.com/cdn-cgi/trace' 2>/dev/null) || cf_trace=
    if [ -n "$cf_trace" ]; then
        cf_ip=$(printf '%s\n' "$cf_trace" | sed -n 's/^ip=//p' | head -n 1)
        cf_warp=$(printf '%s\n' "$cf_trace" | sed -n 's/^warp=//p' | head -n 1)
        cf_colo=$(printf '%s\n' "$cf_trace" | sed -n 's/^colo=//p' | head -n 1)
        printf 'WARP SOCKS5：可访问 | IP=%s | warp=%s | colo=%s\n' "${cf_ip:-未知}" "${cf_warp:-未知}" "${cf_colo:-未知}"
        printf '%s\n' "$cf_warp" | grep -Eq '^(on|plus)$'
        return $?
    fi
    printf '%s\n' 'WARP SOCKS5：无法访问 Cloudflare trace。'
    return 1
}

cf_diagnose() {
    need_root
    command -v curl >/dev/null 2>&1 || { warn '缺少 curl；请先安装 curl。'; return 1; }
    cf_domain=${1:-}
    if [ -n "$cf_domain" ]; then
        valid_domain "$cf_domain" || { warn '域名格式无效。用法：
sb-manager cf diagnose example.com'; return 1; }
        cf_domain=$(printf '%s' "$cf_domain" | tr '[:upper:]' '[:lower:]')
    fi

    CF_DIAG_TMP=$(mktemp -d "${TMPDIR:-/tmp}/sb-cf-diagnose.XXXXXX") || return 1

    msg '========== Cloudflare IP / Turnstile / WARP 诊断 =========='
    printf '时间：%s UTC\n' "$(date -u '+%Y-%m-%d %H:%M:%S')"
    printf '系统：'
    if [ -r /etc/os-release ]; then . /etc/os-release; printf '%s %s\n' "${PRETTY_NAME:-${ID:-Linux}}" "${VERSION_ID:-}"; else printf '未知\n'; fi

    printf '\n--- VPS 直连出口 ---\n'
    cf_trace_family 4 || true
    cf_trace_family 6 || true

    printf '\n--- Cloudflare Turnstile 静态资源连通性 ---\n'
    cf_http_probe 'Turnstile JS 直连' 'https://challenges.cloudflare.com/turnstile/v0/api.js'

    cf_backend=$(warp_active_backend 2>/dev/null || true)
    cf_warp_healthy=0
    printf '\n--- WARP 出口 ---\n'
    if [ -n "$cf_backend" ]; then
        printf '活动后端：%s\n' "$cf_backend"
        cf_warp_trace && cf_warp_healthy=1 || warn 'WARP trace 未返回 warp=on/plus。'
    else
        printf '%s\n' '当前没有健康的 WARP SOCKS5 后端；仅执行直连检测。'
    fi

    if [ -n "$cf_domain" ]; then
        printf '\n--- 目标域名解析 ---\n'
        if command -v getent >/dev/null 2>&1; then
            getent ahosts "$cf_domain" 2>/dev/null | awk '!seen[$1]++ {print $1}' | head -n 8 || true
        else
            warn '未安装 getent，跳过 DNS 地址显示。'
        fi

        printf '\n--- 目标站 Cloudflare 响应 ---\n'
        cf_http_probe 'VPS 原始出口' "https://$cf_domain/"
        cf_direct_code=$CF_HTTP_CODE
        cf_direct_challenge=$CF_HTTP_CHALLENGE

        if [ "$cf_warp_healthy" -eq 1 ]; then
            cf_http_probe 'WARP SOCKS5 出口' "https://$cf_domain/" --socks5-hostname "127.0.0.1:${WARP_PROXY_PORT}"
            cf_warp_code=$CF_HTTP_CODE
            cf_warp_challenge=$CF_HTTP_CHALLENGE
        else
            cf_warp_code=000
            cf_warp_challenge=
            printf '%s\n' 'WARP 目标站测试：跳过（后端未通过健康检查）。'
        fi

        printf '\n--- 域名分流规则 ---\n'
        if [ -s "$WARP_STATE_FILE" ] && jq -e --arg host "$cf_domain" '
          (.enabled == true) and
          any((.domain_suffixes // [])[]; . as $suffix | $host == $suffix or ($host | endswith("." + $suffix)))
        ' "$WARP_STATE_FILE" >/dev/null 2>&1; then
            msg '目标域名命中已启用的 WARP 后缀规则。'
        elif [ -s "$WARP_STATE_FILE" ] && jq -e --arg host "$cf_domain" '
          any((.domain_suffixes // [])[]; . as $suffix | $host == $suffix or ($host | endswith("." + $suffix)))
        ' "$WARP_STATE_FILE" >/dev/null 2>&1; then
            warn '目标域名在列表中，但 WARP 分流开关未启用。'
        else
            warn '目标域名没有命中当前 WARP 域名后缀列表。'
        fi

        printf '\n--- 结果判读 ---\n'
        if [ "$cf_direct_challenge" = challenge ] && [ "$cf_warp_code" != 000 ] && [ "$cf_warp_challenge" != challenge ]; then
            warn '原始出口遭遇 Cloudflare challenge，而 WARP 出口未遭遇同类 challenge。源站规则、IP 信誉或请求特征可能对原始出口更严格；这不代表 VPS IP 永久失效。'
        elif [ "$cf_direct_challenge" = challenge ] && [ "$cf_warp_challenge" = challenge ]; then
            warn '原始出口和 WARP 出口都遭遇 challenge；不能单凭此结果归因于 VPS IP，需进一步检查站点安全规则、浏览器指纹、Cookie 和访问行为。'
        elif [ "$cf_direct_code" = 000 ]; then
            warn 'VPS 原始出口无法完成目标站 HTTPS 请求；先检查 DNS、路由、TLS 和目标站可用性。'
        else
            msg '原始出口没有检测到明确的 cf-mitigated: challenge 响应；这不等于所有 Cloudflare 站点都不会拦截该 IP。'
        fi
    else
        printf '\n未提供目标域名；如需比较具体网站，请运行：
sb-manager cf diagnose example.com\n'
    fi

    printf '\n诊断说明：Cloudflare challenge / 403 不是“IP 永久废弃”的充分证据；不同站点、路径、浏览器和访问频率可能得到不同结果。\n'
    rm -rf "$CF_DIAG_TMP"
    CF_DIAG_TMP=
    return 0
}

cf_command() {
    case "${1:-diagnose}" in
        diagnose|diag) shift || true; cf_diagnose "$@" ;;
        *) err '用法：
sb-manager cf diagnose [domain]' ;;
    esac
}

warp_profile_field() {
    profile_file=$1
    profile_section=$2
    profile_key=$3
    awk -F= -v wanted_section="$profile_section" -v wanted_key="$profile_key" '
        /^\[/ {
            section=$0
            gsub(/\[|\]/, "", section)
            next
        }
        index($0, "=") {
            key=$1
            gsub(/^[[:space:]]+|[[:space:]]+$/, "", key)
            if (section == wanted_section && key == wanted_key) {
                value=substr($0, index($0, "=") + 1)
                gsub(/^[[:space:]]+|[[:space:]]+$/, "", value)
                if (result != "") result=result ", "
                result=result value
            }
        }
        END { print result }
    ' "$profile_file"
}

warp_profile_to_endpoint() {
    profile_file="$WARP_WIREPROXY_DIR/wgcf-profile.conf"
    [ -s "$profile_file" ] || { warn '缺少 WGCF 配置文件。请先执行 sb-manager warp install。'; return 1; }
    warp_addresses=$(warp_profile_field "$profile_file" Interface Address)
    warp_private_key=$(warp_profile_field "$profile_file" Interface PrivateKey)
    warp_public_key=$(warp_profile_field "$profile_file" Peer PublicKey)
    warp_peer_endpoint=$(warp_profile_field "$profile_file" Peer Endpoint)
    warp_reserved=$(warp_profile_field "$profile_file" Peer Reserved)
    warp_keepalive=$(warp_profile_field "$profile_file" Peer PersistentKeepalive)
    [ -n "$warp_addresses" ] && [ -n "$warp_private_key" ] && [ -n "$warp_public_key" ] && [ -n "$warp_peer_endpoint" ] || {
        warn 'WGCF 配置缺少 Address、PrivateKey、Peer PublicKey 或 Endpoint。'
        return 1
    }
    warp_private_bytes=$(printf '%s' "$warp_private_key" | base64 -d 2>/dev/null | wc -c | tr -d ' ')
    warp_public_bytes=$(printf '%s' "$warp_public_key" | base64 -d 2>/dev/null | wc -c | tr -d ' ')
    [ "$warp_private_bytes" = 32 ] && [ "$warp_public_bytes" = 32 ] || { warn 'WGCF PrivateKey / PublicKey 不是有效的 32 字节 WireGuard Base64 密钥。'; return 1; }

    case "$warp_peer_endpoint" in
        \[*\]:*) warp_peer_host=${warp_peer_endpoint#\[}; warp_peer_host=${warp_peer_host%%]*}; warp_peer_port=${warp_peer_endpoint##*:} ;;
        *:*) warp_peer_host=${warp_peer_endpoint%:*}; warp_peer_port=${warp_peer_endpoint##*:} ;;
        *) warp_peer_host=$warp_peer_endpoint; warp_peer_port=2408 ;;
    esac
    case "$warp_peer_port" in *[!0-9]*|'') warn 'WGCF Endpoint 端口格式无效。'; return 1 ;; esac
    [ "$warp_peer_port" -ge 1 ] && [ "$warp_peer_port" -le 65535 ] || { warn 'WGCF Endpoint 端口超出范围。'; return 1; }
    if valid_ipv4_address "$warp_peer_host" || valid_ipv6_address "$warp_peer_host"; then
        warp_peer_ip=$warp_peer_host
    else
        command -v getent >/dev/null 2>&1 || { warn '系统缺少 getent，无法把 WARP Endpoint 域名解析为固定 IP。'; return 1; }
        warp_peer_ip=$(getent ahostsv4 "$warp_peer_host" 2>/dev/null | awk 'NR==1 {print $1}')
        [ -n "$warp_peer_ip" ] || warp_peer_ip=$(getent ahostsv6 "$warp_peer_host" 2>/dev/null | awk 'NR==1 {print $1}')
        [ -n "$warp_peer_ip" ] || { warn '无法解析 WGCF Endpoint；请检查 DNS 后重试。'; return 1; }
    fi
    warp_addresses_json=$(printf '%s' "$warp_addresses" | jq -R 'split(",") | map(gsub("^[[:space:]]+|[[:space:]]+$"; "")) | map(select(length > 0))') || return 1
    jq -e 'length > 0 and all(.[]; test("^[0-9A-Fa-f:.]+/[0-9]{1,3}$"))' >/dev/null 2>&1 <<EOF
$warp_addresses_json
EOF
    if [ -n "$warp_reserved" ]; then
        warp_reserved_json=$(printf '%s' "$warp_reserved" | jq -R 'gsub("[\\[\\][:space:]]"; "") | split(",") | map(tonumber)') || return 1
        jq -e 'length == 3 and all(.[]; . >= 0 and . <= 255)' >/dev/null 2>&1 <<EOF
$warp_reserved_json
EOF
        [ $? -eq 0 ] || { warn 'WGCF Reserved 必须是 3 个 0–255 的整数。'; return 1; }
    else
        # The upstream ArgosBX WARP endpoint uses this Cloudflare reserved-byte fallback.
        warp_reserved_json='[215,69,233]'
    fi
    case "$warp_keepalive" in *[!0-9]*|'') warp_keepalive=25 ;; esac
    [ "$warp_keepalive" -ge 0 ] && [ "$warp_keepalive" -le 65535 ] || warp_keepalive=25

    WARP_ENDPOINT_JSON=$(jq -cn \
        --argjson address "$warp_addresses_json" \
        --arg private_key "$warp_private_key" \
        --arg peer_address "$warp_peer_ip" \
        --argjson peer_port "$warp_peer_port" \
        --arg public_key "$warp_public_key" \
        --argjson reserved "$warp_reserved_json" \
        --argjson keepalive "$warp_keepalive" \
        '{type:"wireguard",tag:"warp-out",address:$address,private_key:$private_key,mtu:1280,peers:[{address:$peer_address,port:$peer_port,public_key:$public_key,allowed_ips:["0.0.0.0/0","::/0"],reserved:$reserved,persistent_keepalive_interval:$keepalive}]}') || return 1
    printf '%s\n' "$WARP_ENDPOINT_JSON" | jq -e '.type == "wireguard" and .tag == "warp-out" and (.address|length > 0) and (.peers[0].port >= 1 and .peers[0].port <= 65535)' >/dev/null || return 1
}

warp_outbound_status() {
    printf '%s\n' '========== WARP 全局出站状态 =========='
    if [ ! -s "$WARP_OUTBOUND_STATE_FILE" ]; then
        printf '%s\n' '状态：未配置'
        return 0
    fi
    jq -r '
      "状态：" + (if (.enabled // false) then "已启用" else "已配置但关闭" end),
      "类型：sing-box WireGuard Endpoint",
      "Endpoint：" + ((.endpoint.peers[0].address // "未知")|tostring) + ":" + ((.endpoint.peers[0].port // "未知")|tostring),
      "地址族：" + ((.endpoint.address // [])|join(", ")),
      "最后生成：" + (.updated_at // "未知")
    ' "$WARP_OUTBOUND_STATE_FILE" 2>/dev/null || { warn 'WARP 全局出站状态文件损坏。'; return 1; }
}

warp_outbound_enable() {
    need_root
    [ -f /etc/debian_version ] || { warn 'WARP WireGuard Endpoint 自动配置目前仅支持 Debian/Ubuntu systemd。'; return 1; }
    [ -d /run/systemd/system ] || { warn 'WARP 全局出站需要运行中的 systemd。'; return 1; }
    if [ -s "$WARP_STATE_FILE" ] && [ "$(jq -r '.enabled // false' "$WARP_STATE_FILE" 2>/dev/null)" = true ]; then
        warn '当前已启用 WARP 域名分流。请先执行 sb-manager warp disable，再启用全局 WARP 出站。'
        return 1
    fi
    warp_wireproxy_was_active=false
    warp_wireproxy_was_enabled=false
    if warp_wireproxy_configured; then
        warp_wireproxy_service_active && warp_wireproxy_was_active=true || true
        systemctl is-enabled --quiet "$WARP_WIREPROXY_SERVICE" 2>/dev/null && warp_wireproxy_was_enabled=true || true
    fi
    if [ ! -s "$WARP_WIREPROXY_DIR/wgcf-profile.conf" ]; then
        msg '未找到 WGCF WARP 配置；先安装 / 注册 WARP 账户并生成 WireGuard profile。'
        warp_wireproxy_install || return 1
    fi
    warp_profile_to_endpoint || return 1

    warp_outbound_tmp="$WARP_OUTBOUND_STATE_FILE.tmp.$$"
    warp_outbound_backup="$WARP_OUTBOUND_STATE_FILE.rollback.$$"
    warp_outbound_had_old=0
    if [ -s "$WARP_OUTBOUND_STATE_FILE" ]; then
        cp -p "$WARP_OUTBOUND_STATE_FILE" "$warp_outbound_backup" || return 1
        warp_outbound_had_old=1
    fi
    jq -cn --argjson endpoint "$WARP_ENDPOINT_JSON" --arg updated_at "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
        '{enabled:true,endpoint:$endpoint,updated_at:$updated_at,source:"wgcf-profile.conf",wireproxy_was_active:$wireproxy_was_active,wireproxy_was_enabled:$wireproxy_was_enabled}' > "$warp_outbound_tmp" || return 1
    chmod 0600 "$warp_outbound_tmp" && chown root:root "$warp_outbound_tmp" && mv -f "$warp_outbound_tmp" "$WARP_OUTBOUND_STATE_FILE" || return 1

    # The profile is now consumed by sing-box directly; stop the optional SOCKS
    # backend to avoid running two tunnels with the same WGCF account/profile.
    if [ -f "/etc/systemd/system/$WARP_WIREPROXY_SERVICE" ]; then
        systemctl disable --now "$WARP_WIREPROXY_SERVICE" >/dev/null 2>&1 || true
    fi
    if ! build_config require-warp-outbound; then
        if [ "$warp_outbound_had_old" = 1 ]; then cp -p "$warp_outbound_backup" "$WARP_OUTBOUND_STATE_FILE"; else rm -f "$WARP_OUTBOUND_STATE_FILE"; fi
        if [ -f "/etc/systemd/system/$WARP_WIREPROXY_SERVICE" ]; then
            [ "$warp_wireproxy_was_enabled" = true ] && systemctl enable "$WARP_WIREPROXY_SERVICE" >/dev/null 2>&1 || systemctl disable "$WARP_WIREPROXY_SERVICE" >/dev/null 2>&1 || true
            [ "$warp_wireproxy_was_active" = true ] && systemctl start "$WARP_WIREPROXY_SERVICE" >/dev/null 2>&1 || true
        fi
        rm -f "$warp_outbound_backup" "$warp_outbound_tmp"
        return 1
    fi
    rm -f "$warp_outbound_backup" "$warp_outbound_tmp"
    msg 'WARP 全局出站已启用。sing-box 入站代理流量默认经 Cloudflare WARP WireGuard Endpoint 出口；VPS 主机自身网络路由不变。'
    warp_outbound_status
}

warp_outbound_disable() {
    need_root
    [ -s "$WARP_OUTBOUND_STATE_FILE" ] || { msg 'WARP 全局出站尚未配置。'; return 0; }
    warp_outbound_backup="$WARP_OUTBOUND_STATE_FILE.rollback.$$"
    cp -p "$WARP_OUTBOUND_STATE_FILE" "$warp_outbound_backup" || return 1
    warp_outbound_tmp="$WARP_OUTBOUND_STATE_FILE.tmp.$$"
    jq '.enabled = false' "$WARP_OUTBOUND_STATE_FILE" > "$warp_outbound_tmp" || { rm -f "$warp_outbound_tmp"; return 1; }
    chmod 0600 "$warp_outbound_tmp" && chown root:root "$warp_outbound_tmp" && mv -f "$warp_outbound_tmp" "$WARP_OUTBOUND_STATE_FILE" || return 1
    if ! build_config; then
        cp -p "$warp_outbound_backup" "$WARP_OUTBOUND_STATE_FILE"
        rm -f "$warp_outbound_backup" "$warp_outbound_tmp"
        return 1
    fi
    wireproxy_was_enabled=$(jq -r '.wireproxy_was_enabled // false' "$warp_outbound_backup" 2>/dev/null)
    wireproxy_was_active=$(jq -r '.wireproxy_was_active // false' "$warp_outbound_backup" 2>/dev/null)
    if [ -f "/etc/systemd/system/$WARP_WIREPROXY_SERVICE" ]; then
        if [ "$wireproxy_was_enabled" = true ]; then systemctl enable "$WARP_WIREPROXY_SERVICE" >/dev/null 2>&1 || true
        else systemctl disable "$WARP_WIREPROXY_SERVICE" >/dev/null 2>&1 || true; fi
        if [ "$wireproxy_was_active" = true ]; then systemctl start "$WARP_WIREPROXY_SERVICE" >/dev/null 2>&1 || true
        else systemctl stop "$WARP_WIREPROXY_SERVICE" >/dev/null 2>&1 || true; fi
    fi
    rm -f "$warp_outbound_backup" "$warp_outbound_tmp"
    msg 'WARP 全局出站已关闭；sing-box 已恢复原 direct 出站配置。'
    warp_outbound_status
}

warp_outbound_command() {
    case "${1:-status}" in
        enable|on) warp_outbound_enable ;;
        disable|off) warp_outbound_disable ;;
        status) warp_outbound_status ;;
        *) err '用法：sb-manager warp outbound {enable|disable|status}' ;;
    esac
}

warp_recover() {
    need_root
    if [ -s "$WARP_OUTBOUND_STATE_FILE" ] && [ "$(jq -r '.enabled // false' "$WARP_OUTBOUND_STATE_FILE" 2>/dev/null)" = true ]; then
        warp_outbound_disable || { warn '关闭 WARP 全局出站失败，停止恢复操作。'; return 1; }
    fi
    # Disconnect first: if an older/failed setup left WARP in full-tunnel mode,
    # this restores the host's normal routing table immediately.
    if command -v warp-cli >/dev/null 2>&1; then
        warp-cli disconnect >/dev/null 2>&1 || true
    fi
    if warp_wireproxy_configured && command -v systemctl >/dev/null 2>&1; then
        systemctl stop "$WARP_WIREPROXY_SERVICE" >/dev/null 2>&1 || true
    fi
    warp_disable_routing || {
        warn 'WARP 已断开；但 sing-box 分流配置恢复失败，请检查 sing-box 配置和日志。'
        return 1
    }
    msg 'WARP 已断开，sing-box WARP 分流已关闭；VPS 恢复使用原始网络出口。'
}

warp_command() {
    case "${1:-status}" in
        install|wireproxy-install) warp_wireproxy_install ;;
        repair|fix) warp_wireproxy_repair ;;
        official-install) warp_official_install ;;
        enable) warp_enable_routing ;;
        disable) warp_disable_routing ;;
        connect)
            warp_connect_and_verify || return 1
            if [ -s "$WARP_STATE_FILE" ] && [ "$(jq -r '.enabled // false' "$WARP_STATE_FILE" 2>/dev/null)" = true ]; then
                build_config require-warp || return 1
            fi
            ;;
        recover) warp_recover ;;
        outbound) shift; warp_outbound_command "$@" ;;
        disconnect)
            # Remove sing-box routes before stopping the selected WARP backend.
            if [ -s "$WARP_OUTBOUND_STATE_FILE" ] && [ "$(jq -r '.enabled // false' "$WARP_OUTBOUND_STATE_FILE" 2>/dev/null)" = true ]; then warp_outbound_disable || return 1; fi
            warp_disable_routing || return 1
            if warp_wireproxy_configured; then
                systemctl stop "$WARP_WIREPROXY_SERVICE" || return 1
                if command -v warp-cli >/dev/null 2>&1; then warp-cli disconnect >/dev/null 2>&1 || true; fi
            elif command -v warp-cli >/dev/null 2>&1; then
                warp-cli disconnect
            else
                warn '没有可用的 WARP 后端。'
                return 1
            fi
            ;;
        status) warp_status ;;
        diagnose|diag) shift || true; warp_diagnose "$@" ;;
        *) err '用法：
sb-manager warp {install|wireproxy-install|repair|official-install|enable|disable|connect|disconnect|recover|status|diagnose [domain]|outbound {enable|disable|status}}' ;;
    esac
}

warp_menu() {
    warp_status
    printf '\n1. 安装 Linux WireProxy 后端（Debian/Ubuntu）\n2. 启用域名分流\n3. 关闭域名分流\n'
    printf '4. 连接 WARP\n5. 断开 WARP\n6. 恢复直连网络\n7. 诊断\n8. 安装官方 Local Proxy（兼容入口）\n9. 启用 WARP 全局 IP 出站\n10. 关闭 WARP 全局 IP 出站\n11. 查看全局出站状态\n12. 修复 WireProxy 地址族/服务\n13. 返回\n请选择：'
    IFS= read -r warp_choice || warp_choice=9
    case "$warp_choice" in
        1) warp_command install ;;
        2) warp_command enable ;;
        3) warp_command disable ;;
        4) warp_command connect ;;
        5) warp_command disconnect ;;
        6) warp_command recover ;;
        7) warp_command diagnose ;;
        8) warp_command official-install ;;
        9) warp_command outbound enable ;;
        10) warp_command outbound disable ;;
        11) warp_command outbound status ;;
        12) warp_command repair ;;
        13|0) return 0 ;;
        *) warn '无效选项。' ;;
    esac
}

domain_suffix_menu() {
    printf '\n1. 查看规则\n2. 批量添加\n3. 批量删除\n4. 清空规则\n5. 返回\n请选择：'
    IFS= read -r domain_choice || domain_choice=5
    case "$domain_choice" in
        1) domain_suffix_command list ;;
        2|3)
            if [ "$domain_choice" = 2 ]; then domain_action=add; else domain_action=remove; fi
            printf '输入一个或多个域名后缀（空格/逗号/分号分隔）：'
            IFS= read -r domain_value || domain_value=
            domain_suffix_command "$domain_action" "$domain_value"
            ;;
        4) domain_suffix_command clear ;;
        5|0) return 0 ;;
        *) warn '无效选项。' ;;
    esac
}

NETWORK_TOOLS_DIR=/usr/local/libexec/sb-manager/network
network_tool_path() {
    case "$1" in
        relay) printf '%s\n' "$NETWORK_TOOLS_DIR/deploy_nat_relay.sh" ;;
        nat-landing) printf '%s\n' "$NETWORK_TOOLS_DIR/deploy_nat_landing.sh" ;;
        ss2022-landing) printf '%s\n' "$NETWORK_TOOLS_DIR/deploy_ss2022_landing.sh" ;;
        reality-landing) printf '%s\n' "$NETWORK_TOOLS_DIR/deploy_landing.sh" ;;
        ws-relay) printf '%s\n' "$NETWORK_TOOLS_DIR/deploy_relay.sh" ;;
        xray-relay) printf '%s\n' "$NETWORK_TOOLS_DIR/xray-relay.sh" ;;
        xray-multi) printf '%s\n' "$NETWORK_TOOLS_DIR/xray-relay-multi.sh" ;;
        multi-network) printf '%s\n' "$NETWORK_TOOLS_DIR/jiedian-multi-network.sh" ;;
        *) return 1 ;;
    esac
}
network_run_tool() {
    network_role=$1; shift
    network_ensure_tools
    network_script=$(network_tool_path "$network_role") || err "未知网络角色：$network_role"
    [ -x "$network_script" ] || err "网络部署工具仍缺失：$network_script。请重新上传完整 ZIP 后运行安装器。"
    sh "$network_script" "$@"
}
# Self-healing network tool bundle: restores helper scripts if a manager-only
# update installed the menu but did not copy the companion scripts.
network_tool_payload() {
    base64 -d <<'JIEDIAN_NETWORK_TOOLS_B64'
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
9mf7s/35//nzHwLj6SgAqAIA
JIEDIAN_NETWORK_TOOLS_B64
}
network_ensure_tools() {
    network_restore=0
    for network_tool in deploy_nat_relay.sh deploy_nat_landing.sh deploy_ss2022_landing.sh deploy_landing.sh deploy_relay.sh xray-relay.sh xray-relay-multi.sh jiedian-multi-network.sh jiedian-multi-network.py; do
        [ -s "$NETWORK_TOOLS_DIR/$network_tool" ] || network_restore=1
    done
    if [ -s "$NETWORK_TOOLS_DIR/jiedian-multi-network.py" ] &&
       ! grep -Fq 'HEALTH_FAILOVER_VERSION=1.5.50' "$NETWORK_TOOLS_DIR/jiedian-multi-network.py"; then
        network_restore=1
    fi
    [ "$network_restore" -eq 1 ] || return 0
    command -v base64 >/dev/null 2>&1 || err '系统缺少 base64，无法恢复内置网络部署工具。'
    command -v tar >/dev/null 2>&1 || err '系统缺少 tar，无法恢复内置网络部署工具。'
    network_tmp=$(mktemp -d "${TMPDIR:-/tmp}/jiedian-network-tools.XXXXXX") || err '无法创建网络工具临时目录。'
    if ! network_tool_payload | tar -xz -C "$network_tmp"; then
        rm -rf "$network_tmp"
        err '管理器内置网络工具包解压失败；请重新安装完整 ZIP。'
    fi
    install -d -m 0755 "$NETWORK_TOOLS_DIR" || { rm -rf "$network_tmp"; err '无法创建网络部署工具目录。'; }
    for network_tool in deploy_nat_relay.sh deploy_nat_landing.sh deploy_ss2022_landing.sh deploy_landing.sh deploy_relay.sh xray-relay.sh xray-relay-multi.sh jiedian-multi-network.sh; do
        [ -s "$network_tmp/$network_tool" ] || { rm -rf "$network_tmp"; err "内置网络工具包缺少文件：$network_tool"; }
        sh -n "$network_tmp/$network_tool" || { rm -rf "$network_tmp"; err "内置网络工具语法检查失败：$network_tool"; }
        install -m 0700 "$network_tmp/$network_tool" "$NETWORK_TOOLS_DIR/$network_tool" || { rm -rf "$network_tmp"; err "恢复网络部署工具失败：$network_tool"; }
    done
    [ -s "$network_tmp/jiedian-multi-network.py" ] || { rm -rf "$network_tmp"; err "内置网络工具包缺少 Python 管理器"; }
    python3 -m py_compile "$network_tmp/jiedian-multi-network.py" || { rm -rf "$network_tmp"; err "多中转管理器 Python 语法检查失败"; }
    install -m 0700 "$network_tmp/jiedian-multi-network.py" "$NETWORK_TOOLS_DIR/jiedian-multi-network.py" || { rm -rf "$network_tmp"; err "恢复多中转管理器失败"; }
    rm -rf "$network_tmp"
    printf '[修复] 已从管理器内置工具包恢复网络部署脚本。\n'
}
network_tools_menu() {
    while :; do
        printf '\n========== Jiedian 中转 / 落地部署中心 =========='
        printf '\n当前版本：1.5.50 | 原有 sing-box 节点配置不会被这些独立部署脚本覆盖。\n'
        printf '1. 公网中转机初始化（WireGuard + TCP/UDP 转发）\n'
        printf '2. NAT 落地机接入（主动 WireGuard 隧道）\n'
        printf '3. 公网中转机状态检查\n'
        printf '4. NAT 落地机状态检查\n'
        printf '5. SS-2022 独立落地部署（TCP/UDP）\n'
        printf '6. VLESS Reality 落地部署（旧式双机链路）\n'
        printf '7. sing-box Cloudflare WS TLS 中转部署（VLESS Reality 落地）\n'
        printf '8. Xray Cloudflare WS TLS 中转（单落地：VLESS Reality）\n'
        printf '9. Xray 多落地中转（SS-2022 / VLESS Reality，可增量添加）\n'
        printf '10. 查看 Xray 中转节点信息\n'
        printf '11. 删除 Xray 多落地中的一条规则\n'
        printf '12. 卸载 Xray 中转服务（危险操作，二次确认）\n'
        printf '13. 多中转 / 多落地管理（独立隧道、Peer 生命周期、自动备份）\n'
        printf '0. 返回主菜单\n请选择：'
        IFS= read -r network_choice || network_choice=0
        case "$network_choice" in
            1) network_run_tool relay --init ;;
            2) network_run_tool nat-landing --init ;;
            3) network_run_tool relay --status ;;
            4) network_run_tool nat-landing --status ;;
            5) network_run_tool ss2022-landing --init ;;
            6) network_run_tool reality-landing ;;
            7) network_run_tool ws-relay ;;
            8) network_run_tool xray-relay ;;
            9) network_run_tool xray-multi ;;
            10) network_run_tool xray-multi --info ;;
            11) network_run_tool xray-multi --del ;;
            12) network_run_tool xray-multi --uninstall ;;
            13) network_run_tool multi-network menu ;;
            0|q|Q) return 0 ;;
            *) warn '无效选项。' ;;
        esac
        printf '\n按回车返回网络部署菜单…'; IFS= read -r _network_pause || true
    done
}
network_tools_command() {
    if [ "$#" -eq 0 ] || [ "${1:-}" = menu ]; then network_tools_menu; return 0; fi
    role=$1; shift
    case "$role" in
        relay|nat-landing|ss2022-landing|reality-landing|ws-relay|xray-relay|xray-multi|multi-network) network_run_tool "$role" "$@" ;;
        xray-info) network_run_tool xray-multi --info ;;
        xray-delete) network_run_tool xray-multi --del ;;
        xray-uninstall) network_run_tool xray-multi --uninstall ;;
        status)
            network_run_tool relay --status
            network_run_tool nat-landing --status
            ;;
        *) err '用法：sb-manager network [menu|relay|nat-landing|ss2022-landing|reality-landing|ws-relay|xray-relay|xray-multi|xray-info|xray-delete|xray-uninstall|multi-network|status] [脚本参数]' ;;
    esac
}

menu() {
    need_root
    load_state
    derive_runtime_needs
    enable_bbr
    while :; do
        load_state
        derive_runtime_needs
        printf '\n========== sing-box 节点管理 =========='
        if [ -s "$TSUBASA_CONFIG" ]; then printf '\nTsubasa VPN：已安装（IPv4）| 管理菜单：32'; fi
        printf '\n源站 IPv4/域名：%s | 源站 IPv6：%s' "${ORIGIN_ADDR:-未设置}" "${ORIGIN_IPV6:-未设置}"
        printf '\n直连 WS 优选入口：%s' "${WS_SERVER:-未设置}"
        printf '\nTLS 证书域名 / TLS SNI（证书协议）：%s' "${TLS_DOMAIN:-未配置}"
        printf '\n直连 WS HTTP Host：%s' "${WS_HOST:-未设置}"
        if [ "$ENABLE_WS_ARGO" = 1 ]; then
            if [ "$ARGO_MODE" = quick ]; then
                menu_quick_host=$(argo_quick_hostname) || menu_quick_host='等待注册'
                printf '\n临时 Tunnel：%s | 本机端口：%s' "$menu_quick_host" "$ARGO_PORT"
            else
                printf '\n固定 Tunnel：%s | Public Hostname：%s | 连接地址：%s | 本机端口：%s' "${ARGO_TUNNEL_NAME:-未命名}" "$ARGO_HOST" "$ARGO_SERVER" "$ARGO_PORT"
            fi
        fi
        [ "${ENABLE_TROJAN:-0}" = 0 ] || printf '\nTrojan：%s/tcp' "$TROJAN_PORT"
        [ "$ENABLE_SS2022" = 0 ] || printf '\nShadowsocks 2022：%s/tcp + udp' "$SS2022_PORT"
        [ "$ENABLE_SNELL_V6" = 0 ] || printf '\nSnell v6：%s/tcp | mode=%s' "$SNELL_V6_PORT" "$SNELL_V6_MODE"
        printf '\nReality SNI（VLESS Reality + AnyTLS Reality；默认 www.bing.com）：%s' "$REALITY_SNI"
        printf '\n节点前缀：%s' "${NODE_PREFIX:-未设置}"
        printf '\n端口：AnyTLS %s | WS TLS %s | VLESS Reality %s | NaiveProxy %s/TCP | AnyTLS Reality %s | Snell v6 %s/TCP' "$ANYTLS_PORT" "$WS_PORT" "$REALITY_PORT" "$NAIVE_PORT" "$ANYREALITY_PORT" "$SNELL_V6_PORT"
        printf '\n---------------------------------------\n'
        printf '\n节点与订阅\n'
        printf '1. 查看订阅链接和已安装节点\n'
        printf '2. 批量添加未安装的协议\n'
        printf '3. 批量删除已安装的协议\n'
        printf '4. 重新生成全部已安装协议的节点\n'
        printf '5. 重新生成订阅地址（立即撤销旧地址）\n'
        printf '\n节点设置\n'
        printf '6. 按协议修改连接参数和凭据\n'
        printf '7. 自定义节点前缀\n'
        printf '8. 修改 TLS 证书域名 / TLS SNI（AnyTLS + 直连 WS + NaiveProxy）\n'
        printf '9. 修改 Reality SNI（VLESS Reality + AnyTLS Reality；新安装默认 www.bing.com）\n'
        printf '10. 修改直连 VLESS WS TLS 客户端连接地址（优选 IP/域名）\n'
        printf '11. 修改 VLESS WS HTTP Host（直连模式；Argo Host 由 Tunnel 主机名决定）\n'
        printf '12. 修改 Cloudflare DNS 区域 / TLS 证书域名（WS Host 自动跟随）\n'
        printf '13. 选择单个协议节点并修改端口（其他节点不变）\n'
        printf '14. 批量修改已安装协议端口（留空随机）\n'
        printf '15. 修改固定 Argo Tunnel 域名 / 备注 / Token\n'
        printf '\n服务与诊断\n'
        printf '16. 重启 sing-box\n'
        printf '17. 查看服务状态\n'
        printf '18. 查看最近日志\n'
        printf '19. 诊断 NaiveProxy（本机监听 / TLS 证书 / HTTP2）\n'
        printf '20. 查看 Cloudflare Tunnel 状态（Argo 模式）\n'
        printf '21. 诊断 WS TLS / Argo 的本机及公网握手\n'
        printf '22. Cloudflare IP / Turnstile / WARP 验证诊断\n'
        printf '\n网络设置\n'
        printf '23. Cloudflare WARP 状态 / 安装 / 启用分流\n'
        printf '24. 自定义域名后缀分流管理\n'
        printf '25. 查看 TCP BBR 加速状态\n'
        printf '26. TCP BBR 智能网络调优\n'
        printf '\n更新与卸载\n'
        printf '27. 检查管理器更新\n'
        printf '28. 更新管理器、应用现有配置及刷新订阅程序\n'
        printf '29. 卸载 sing-box 和本脚本配置\n'
        printf '30. 退出\n'
        printf '31. 中转 / 落地部署中心（公网 IP / NAT 通用）\n'
        printf '32. Tsubasa VPN / Yamabiko 设备管理\n'
        printf '33. 添加或切换 IPv4 / IPv6 节点（当前：%s）\n' "$(node_ip_mode_label)"
        printf '请选择：'
        IFS= read -r choice || choice=30
        case "$choice" in
            1) show_nodes with-subscriptions with-copy ;;
            2|3|4)
                set +e
                case "$choice" in
                    2) add_missing_protocols ;;
                    3) remove_protocol ;;
                    4) regenerate_installed_nodes ;;
                esac
                set -e
                ;;
            5) rotate_subscription_address || true ;;
            6) edit_selected_protocol ;;
            7) change_node_prefix ;;
            8) change_tls_sni ;;
            9) change_reality_sni ;;
            10) change_preferred_ip ;;
            11) change_ws_host ;;
            12) change_cloudflare_zone ;;
            13) change_single_port ;;
            14) change_ports ;;
            15) change_argo_binding ;;
            16) restart_singbox_from_menu && msg '服务已重启。' ;;
            17) service_status ;;
            18) show_logs ;;
            19)
                if [ "$ENABLE_NAIVE" = 1 ]; then
                    diagnose_naive || true
                else
                    warn '当前未安装 NaiveProxy。'
                fi
                ;;
            20) [ "$ENABLE_WS_ARGO" = 1 ] && cloudflared_status || warn '当前未启用 Argo Tunnel。' ;;
            21) (ws_diagnose) || true ;;
            22)
                printf '输入需要检测的域名（留空仅检测出口与 Turnstile）：'
                IFS= read -r cf_domain || cf_domain=
                cf_diagnose "$cf_domain"
                ;;
            23) (warp_menu) || true ;;
            24) (domain_suffix_menu) || true ;;
            25) show_bbr_status ;;
            26) tcp_tune_menu ;;
            27) manager_update --check || true ;;
            28) update_and_apply || true ;;
            29) if confirm_uninstall; then uninstall_manager; exit 0; fi ;;
            30|0) exit 0 ;;
            31) network_tools_menu ;;
            32) tsubasa_menu ;;
            33) change_node_ip_mode || true ;;
            *) warn '无效选项。' ;;
        esac
    done
}

# ------------------------------ Tsubasa VPN ------------------------------
# WEB_TSUBASA_VPN=1; separate tsubasa-tun VPN service, per-device Yamabiko links
TSUBASA_VERSION=314.03
TSUBASA_BIN=/usr/local/bin/tsubasa-tun
TSUBASA_DIR=/etc/tsubasa
TSUBASA_CONFIG="$TSUBASA_DIR/exit.toml"
TSUBASA_PEERS="$TSUBASA_DIR/peers.toml"
TSUBASA_META="$TSUBASA_DIR/manager.json"
TSUBASA_HELPER=/usr/local/libexec/sb-manager/tsubasa_peers.py
TSUBASA_SYSTEMD_UNIT=/etc/systemd/system/tsubasa-tun.service
TSUBASA_OPENRC_UNIT=/etc/init.d/tsubasa-tun
TSUBASA_ENV="$TSUBASA_DIR/tun.env"

install_tsubasa_peers_helper() {
    install -d -m 0750 /usr/local/libexec/sb-manager || err '无法创建 Tsubasa 管理目录。'
    cat > "$TSUBASA_HELPER" <<'PY_TSUBASA_HELPER'
#!/usr/bin/env python3
"""Manage per-device Tsubasa peer credentials and Yamabiko share links.

Only the small TOML subset written by this tool is accepted. This keeps the
manager independent of third-party TOML packages on Debian and Alpine.
"""
from __future__ import annotations
import argparse
import ipaddress
import os
from pathlib import Path
import re
import secrets
import sys
import tempfile

NAME_RE = re.compile(r"^[A-Za-z0-9_-]{1,32}$")
DOMAIN_RE = re.compile(r"^(?=.{1,253}$)(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}$")
SECTION_RE = re.compile(r"^\[([A-Za-z0-9_-]{1,32})\]$")
PASSWORD_RE = re.compile(r'^password\s*=\s*"([0-9a-f]{32,128})"\s*$')
IPS_RE = re.compile(r'^ips\s*=\s*\[\s*"((?:\d{1,3}\.){3}\d{1,3})"\s*\]\s*$')


def network_value(value: str) -> ipaddress.IPv4Network:
    try:
        net = ipaddress.ip_network(value, strict=True)
    except ValueError as exc:
        raise ValueError(f"invalid network: {exc}") from exc
    rfc1918 = (ipaddress.ip_network("10.0.0.0/8"), ipaddress.ip_network("172.16.0.0/12"), ipaddress.ip_network("192.168.0.0/16"))
    if not isinstance(net, ipaddress.IPv4Network) or not any(net.subnet_of(block) for block in rfc1918) or not 16 <= net.prefixlen <= 30:
        raise ValueError("network must be an RFC1918 private IPv4 CIDR between /16 and /30")
    return net


def validate_host(host: str) -> str:
    host = host.strip()
    try:
        ip = ipaddress.ip_address(host)
        if not isinstance(ip, ipaddress.IPv4Address) or not ip.is_global:
            raise ValueError("Tsubasa share links require a public IPv4 address or DNS hostname")
        return str(ip)
    except ValueError as exc:
        if "require an IPv4" in str(exc):
            raise
    if not DOMAIN_RE.fullmatch(host):
        raise ValueError("host must be a public IPv4 address or DNS hostname")
    return host.lower()


def read_peers(path: Path):
    peers = []
    current = None
    if not path.exists():
        return peers
    for lineno, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        match = SECTION_RE.fullmatch(line)
        if match:
            if current is not None:
                if not current.get("password") or not current.get("ip"):
                    raise ValueError(f"incomplete peer section before line {lineno}")
                peers.append(current)
            current = {"name": match.group(1)}
            continue
        if current is None:
            raise ValueError(f"unexpected content at line {lineno}")
        pm = PASSWORD_RE.fullmatch(line)
        im = IPS_RE.fullmatch(line)
        if pm:
            current["password"] = pm.group(1)
        elif im:
            ip = ipaddress.ip_address(im.group(1))
            if not isinstance(ip, ipaddress.IPv4Address):
                raise ValueError(f"invalid peer IPv4 at line {lineno}")
            current["ip"] = str(ip)
        else:
            raise ValueError(f"unsupported TOML entry at line {lineno}: {line}")
    if current is not None:
        if not current.get("password") or not current.get("ip"):
            raise ValueError("incomplete final peer section")
        peers.append(current)
    names = [p["name"] for p in peers]
    ips = [p["ip"] for p in peers]
    if len(names) != len(set(names)) or len(ips) != len(set(ips)):
        raise ValueError("duplicate peer name or IP in peers file")
    return peers


def write_peers(path: Path, peers):
    path.parent.mkdir(parents=True, exist_ok=True)
    lines = ["# Managed by Jiedian Manager. Keep this file root-only (0600).", ""]
    for peer in peers:
        lines.extend((f'[{peer["name"]}]', f'password = "{peer["password"]}"', f'ips = ["{peer["ip"]}"]', ""))
    fd, temp_name = tempfile.mkstemp(prefix=path.name + ".", suffix=".tmp", dir=str(path.parent))
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            stream.write("\n".join(lines))
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temp_name, path)
        os.chmod(path, 0o600)
    except Exception:
        try:
            os.unlink(temp_name)
        except OSError:
            pass
        raise


def check_peers_network(peers, net):
    for peer in peers:
        ip = ipaddress.ip_address(peer["ip"])
        if ip not in net or ip in (net.network_address, net.network_address + 1, net.broadcast_address):
            raise ValueError(f"peer {peer['name']} address {ip} is outside the usable client range of {net}; remove devices before changing the subnet")


def server_address(net):
    return f"{net.network_address + 1}/{net.prefixlen}"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=("add", "remove", "list", "server-address", "validate", "profile"))
    parser.add_argument("--file", required=True)
    parser.add_argument("--network", required=True)
    parser.add_argument("--host", default="")
    parser.add_argument("--port", type=int, default=15300)
    parser.add_argument("--name", default="")
    parser.add_argument("--transport", choices=("udp", "faketcp-auto"), default="udp")
    args = parser.parse_args()
    path = Path(args.file)
    net = network_value(args.network)
    peers = read_peers(path)
    check_peers_network(peers, net)
    if args.action == "server-address":
        print(server_address(net))
        return 0
    if args.action == "validate":
        if args.host:
            validate_host(args.host)
        if not 1024 <= args.port <= 65535:
            raise ValueError("port must be 1024-65535")
        print(f"OK: {len(peers)} peer(s), server address {server_address(net)}")
        return 0
    host = validate_host(args.host)
    if not 1024 <= args.port <= 65535:
        raise ValueError("port must be 1024-65535")
    if args.action == "profile":
        if not NAME_RE.fullmatch(args.name):
            raise ValueError("invalid device name")
        peer = next((item for item in peers if item["name"] == args.name), None)
        if peer is None:
            raise ValueError(f"device not found: {args.name}")
        # Emit a complete, conservative Yamabiko adapter profile. The profile
        # keeps every country on the tunnel, enables matching FEC and TLS-prefix
        # obfuscation, and uses four paths. UDP is the portable default;
        # faketcp-auto is an explicit opt-in for networks that impair UDP.
        client_cidr = f"{peer['ip']}/{net.prefixlen}"
        print("# Generated by Jiedian Manager. This file contains a device secret.")
        print("# Keep it private; revoke this device if the file or password leaks.")
        print(f'password = "{peer["password"]}"')
        print(f'exits = ["{args.name}={host}:{args.port}"]')
        print(f'active = "{args.name}"')
        print(f'tun-addr = "{client_cidr}"')
        print(f'transport = "{args.transport}"')
        print("paths = 4")
        print('tun-mtu = 1380')
        print("reorder = true")
        print('dns = ["1.1.1.1", "8.8.8.8"]')
        print()
        print("[route]")
        print('domestic = "none"')
        print()
        print("[fec]")
        print("enabled = true")
        print()
        print("[obfs]")
        print("enabled = true")
        print('prefix = "tls"')
        return 0
    if not 1024 <= args.port <= 65535:
        raise ValueError("port must be 1024-65535")
    if args.action == "add":
        if not NAME_RE.fullmatch(args.name):
            raise ValueError("device name must be 1-32 ASCII letters, digits, _ or -")
        if any(p["name"] == args.name for p in peers):
            raise ValueError(f"device already exists: {args.name}")
        if len(peers) >= 64:
            raise ValueError("Tsubasa peers file supports at most 64 devices")
        used = {ipaddress.ip_address(p["ip"]) for p in peers}
        client_ip = next((ipaddress.IPv4Address(int(net.network_address) + offset)
                          for offset in range(2, net.num_addresses - 1)
                          if ipaddress.IPv4Address(int(net.network_address) + offset) not in used), None)
        if client_ip is None:
            raise ValueError("no free client address remains in the Tsubasa subnet")
        peer = {"name": args.name, "password": secrets.token_hex(32), "ip": str(client_ip)}
        peers.append(peer)
        write_peers(path, peers)
        print(f"Added device {peer['name']} with tunnel IP {peer['ip']}")
        return 0
    if args.action == "remove":
        if not NAME_RE.fullmatch(args.name):
            raise ValueError("invalid device name")
        kept = [p for p in peers if p["name"] != args.name]
        if len(kept) == len(peers):
            raise ValueError(f"device not found: {args.name}")
        write_peers(path, kept)
        print(f"Removed device {args.name}; its credential is no longer accepted after server reload.")
        return 0
    for peer in peers:
        print(f"{peer['name']}\t{peer['ip']}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (ValueError, OSError) as exc:
        print(f"tsubasa peers: {exc}", file=sys.stderr)
        raise SystemExit(2)
PY_TSUBASA_HELPER
    chmod 0700 "$TSUBASA_HELPER" || err '无法设置 Tsubasa 管理工具权限。'
    python3 -c 'import pathlib,sys; compile(pathlib.Path(sys.argv[1]).read_text(encoding="utf-8"), sys.argv[1], "exec")' "$TSUBASA_HELPER" || err 'Tsubasa 设备管理工具语法检查失败。'
}

tsubasa_detect_service_kind() {
    if [ -d /run/systemd/system ] && command -v systemctl >/dev/null 2>&1; then
        TSUBASA_SERVICE_KIND=systemd
    elif command -v rc-service >/dev/null 2>&1 && [ -x /sbin/openrc-run ]; then
        TSUBASA_SERVICE_KIND=openrc
    else
        err 'Tsubasa 需要 systemd 或 OpenRC；当前系统未检测到受支持的服务管理器。'
    fi
}

tsubasa_install_dependencies() {
    if [ -f /etc/alpine-release ]; then
        tsubasa_pkgs=""
        command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || tsubasa_pkgs="$tsubasa_pkgs curl"
        [ -f /etc/ssl/cert.pem ] || [ -f /etc/ssl/certs/ca-certificates.crt ] || tsubasa_pkgs="$tsubasa_pkgs ca-certificates"
        command -v python3 >/dev/null 2>&1 || tsubasa_pkgs="$tsubasa_pkgs python3"
        command -v nft >/dev/null 2>&1 || command -v iptables >/dev/null 2>&1 || tsubasa_pkgs="$tsubasa_pkgs nftables"
        command -v ss >/dev/null 2>&1 || tsubasa_pkgs="$tsubasa_pkgs iproute2"
        command -v tar >/dev/null 2>&1 || tsubasa_pkgs="$tsubasa_pkgs tar"
        [ -z "$tsubasa_pkgs" ] || apk add --no-cache $tsubasa_pkgs || err '无法安装 Tsubasa 所需依赖。'
    elif [ -f /etc/debian_version ]; then
        tsubasa_pkgs=""
        command -v curl >/dev/null 2>&1 || command -v wget >/dev/null 2>&1 || tsubasa_pkgs="$tsubasa_pkgs curl"
        command -v python3 >/dev/null 2>&1 || tsubasa_pkgs="$tsubasa_pkgs python3"
        command -v nft >/dev/null 2>&1 || command -v iptables >/dev/null 2>&1 || tsubasa_pkgs="$tsubasa_pkgs nftables"
        command -v ss >/dev/null 2>&1 || tsubasa_pkgs="$tsubasa_pkgs iproute2"
        command -v tar >/dev/null 2>&1 || tsubasa_pkgs="$tsubasa_pkgs tar"
        [ -f /etc/ssl/certs/ca-certificates.crt ] || tsubasa_pkgs="$tsubasa_pkgs ca-certificates"
        [ -z "$tsubasa_pkgs" ] || debian_install_packages --refresh $tsubasa_pkgs || err '无法安装 Tsubasa 所需依赖。'
    else
        err 'Tsubasa 仅支持 Debian / Ubuntu 或 Alpine Linux。'
    fi
    command -v tar >/dev/null 2>&1 || err '缺少 tar，无法解压 Tsubasa 官方程序。'
    command -v python3 >/dev/null 2>&1 || err 'Tsubasa 设备管理需要 Python 3。'
    command -v ss >/dev/null 2>&1 || err '缺少 ss，无法可靠检查 Tsubasa TCP/UDP 端口冲突。'
}

tsubasa_version_from_output() {
    printf '%s\n' "$1" | grep -oE '[0-9]{3}\.[0-9]+' | head -n 1
}

tsubasa_version_at_least_pinned() {
    awk -v version="$1" -v required="$TSUBASA_VERSION" 'BEGIN {
        split(version, a, /[.]/); split(required, b, /[.]/);
        if (a[1] + 0 > b[1] + 0 || (a[1] + 0 == b[1] + 0 && a[2] + 0 >= b[2] + 0)) exit 0;
        exit 1;
    }'
}

tsubasa_get_installed_version() {
    [ -x "$TSUBASA_BIN" ] || return 1
    tsubasa_version_output=$("$TSUBASA_BIN" -version 2>&1) || return 1
    tsubasa_version_from_output "$tsubasa_version_output"
}

tsubasa_ensure_binary() {
    tsubasa_installed_version=$(tsubasa_get_installed_version 2>/dev/null || true)
    if [ -z "$tsubasa_installed_version" ] || ! tsubasa_version_at_least_pinned "$tsubasa_installed_version"; then
        tsubasa_download_binary
        tsubasa_installed_version=$(tsubasa_get_installed_version 2>/dev/null || true)
    fi
    [ -n "$tsubasa_installed_version" ] && tsubasa_version_at_least_pinned "$tsubasa_installed_version" || err 'Tsubasa 程序版本低于安全基线，或无法识别版本号。'
}

tsubasa_download_binary() {
    tsubasa_arch=$(uname -m)
    case "$tsubasa_arch" in
        x86_64|amd64) tsubasa_asset="tsubasa-314.03-linux-amd64.tar.gz"; tsubasa_sha='231b2512a50da41e0e3c6f26368c56453a38921fe8f68f9568b92ade9218e4a0' ;;
        aarch64|arm64) tsubasa_asset="tsubasa-314.03-linux-arm64.tar.gz"; tsubasa_sha='5d8a8c819e7cb91ed290dddc67f0c2467b49c99c3f8c47595374fd7d4e92a57' ;;
        *) err "Tsubasa 官方 Linux 构建暂不支持 CPU 架构：$tsubasa_arch（仅 amd64 / arm64）。" ;;
    esac
    tsubasa_tmp=$(mktemp -d "${TMPDIR:-/tmp}/sb-manager-tsubasa.XXXXXX") || err '无法创建 Tsubasa 下载目录。'
    tsubasa_archive="$tsubasa_tmp/$tsubasa_asset"
    tsubasa_url="https://github.com/AFK-in-RL/tsubasa/releases/download/v$TSUBASA_VERSION/$tsubasa_asset"
    if command -v curl >/dev/null 2>&1; then
        curl -fL --retry 2 --retry-delay 2 --connect-timeout 10 --max-time 300 "$tsubasa_url" -o "$tsubasa_archive" || { rm -rf "$tsubasa_tmp"; err '下载 Tsubasa 官方发行包失败。'; }
    else
        wget -q -T 300 -O "$tsubasa_archive" "$tsubasa_url" || { rm -rf "$tsubasa_tmp"; err '下载 Tsubasa 官方发行包失败。'; }
    fi
    if command -v sha256sum >/dev/null 2>&1; then tsubasa_actual=$(sha256sum "$tsubasa_archive" | awk '{print $1}')
    elif command -v busybox >/dev/null 2>&1; then tsubasa_actual=$(busybox sha256sum "$tsubasa_archive" | awk '{print $1}')
    else rm -rf "$tsubasa_tmp"; err '系统缺少 SHA-256 校验工具，拒绝安装 Tsubasa。'; fi
    [ "$tsubasa_actual" = "$tsubasa_sha" ] || { rm -rf "$tsubasa_tmp"; err "Tsubasa 官方发行包 SHA-256 校验失败：$tsubasa_actual"; }
    tar -xzf "$tsubasa_archive" -C "$tsubasa_tmp" || { rm -rf "$tsubasa_tmp"; err '无法解压 Tsubasa 官方发行包。'; }
    tsubasa_extracted=$(find "$tsubasa_tmp" -type f -name tsubasa-tun -print -quit)
    [ -n "$tsubasa_extracted" ] && [ -s "$tsubasa_extracted" ] || { rm -rf "$tsubasa_tmp"; err '官方发行包中缺少 tsubasa-tun。'; }
    chmod 0755 "$tsubasa_extracted" || { rm -rf "$tsubasa_tmp"; err '无法设置 tsubasa-tun 执行权限。'; }
    tsubasa_license_file=$(find "$tsubasa_tmp" -type f -name LICENSE -print -quit)
    tsubasa_notice_file=$(find "$tsubasa_tmp" -type f -name NOTICE -print -quit)
    [ -n "$tsubasa_license_file" ] && [ -n "$tsubasa_notice_file" ] || { rm -rf "$tsubasa_tmp"; err '官方 Tsubasa 发行包缺少 LICENSE 或 NOTICE，拒绝安装。'; }
    install -d -m 0755 /usr/share/doc/tsubasa || { rm -rf "$tsubasa_tmp"; err '无法创建 Tsubasa 第三方许可目录。'; }
    install -m 0644 "$tsubasa_license_file" /usr/share/doc/tsubasa/LICENSE || { rm -rf "$tsubasa_tmp"; err '无法保存 Tsubasa LICENSE。'; }
    install -m 0644 "$tsubasa_notice_file" /usr/share/doc/tsubasa/NOTICE || { rm -rf "$tsubasa_tmp"; err '无法保存 Tsubasa NOTICE。'; }
    for tsubasa_doc_name in README.md CHANGELOG.md THREAT-MODEL.md PROTOCOL.md THIRD-PARTY-LICENSES.txt; do
        tsubasa_doc_file=$(find "$tsubasa_tmp" -type f -name "$tsubasa_doc_name" -print -quit)
        [ -z "$tsubasa_doc_file" ] || install -m 0644 "$tsubasa_doc_file" "/usr/share/doc/tsubasa/$tsubasa_doc_name" || { rm -rf "$tsubasa_tmp"; err "无法保存 Tsubasa 文档：$tsubasa_doc_name"; }
    done
    tsubasa_version_output=$("$tsubasa_extracted" -version 2>&1 || true)
    tsubasa_downloaded_version=$(tsubasa_version_from_output "$tsubasa_version_output" || true)
    [ -n "$tsubasa_downloaded_version" ] && tsubasa_version_at_least_pinned "$tsubasa_downloaded_version" || { rm -rf "$tsubasa_tmp"; err "Tsubasa 版本自检失败：$tsubasa_version_output"; }
    install -d -m 0755 /usr/local/bin || { rm -rf "$tsubasa_tmp"; err '无法创建 /usr/local/bin。'; }
    install -m 0755 "$tsubasa_extracted" "$TSUBASA_BIN.new" || { rm -rf "$tsubasa_tmp"; err '无法安装 Tsubasa 二进制。'; }
    mv -f "$TSUBASA_BIN.new" "$TSUBASA_BIN" || { rm -rf "$tsubasa_tmp"; err '无法原子替换 Tsubasa 二进制。'; }
    rm -rf "$tsubasa_tmp"
    msg "Tsubasa $TSUBASA_VERSION 已安装（$tsubasa_arch，SHA-256 已验证）。"
}

tsubasa_check_capabilities() {
    python3 - <<'PY_TSUBASA_CAPS' || err '当前 VPS / 容器缺少 Tsubasa 所需的 NET_ADMIN 或 NET_RAW 能力。'
from pathlib import Path
status = Path("/proc/self/status").read_text(encoding="ascii")
values = {}
for line in status.splitlines():
    if line.startswith("CapBnd:"):
        values["CapBnd"] = int(line.split()[1], 16)
required = (1 << 12) | (1 << 13)  # CAP_NET_ADMIN | CAP_NET_RAW
if values.get("CapBnd", 0) & required != required:
    raise SystemExit(1)
PY_TSUBASA_CAPS
}

tsubasa_port_available() {
    tsubasa_test_port=$1
    command -v ss >/dev/null 2>&1 || err '缺少 ss，无法检查 Tsubasa 端口冲突。'
    tsubasa_socket_output=$(ss -H -lntu 2>/dev/null) || err 'ss 端口检查失败；拒绝在无法确认端口空闲时安装 Tsubasa。'
    if printf '%s\n' "$tsubasa_socket_output" | awk -v suffix=":$tsubasa_test_port" '$5 ~ (suffix "$") { found=1 } END { exit found ? 0 : 1 }'; then return 1; fi
    return 0
}

tsubasa_check_singbox_port() {
    tsubasa_check_port=$1
    [ -f /etc/sing-box/config.json ] || return 0
    jq -e . /etc/sing-box/config.json >/dev/null 2>&1 || err '现有 sing-box config.json 不是有效 JSON，无法检查 Tsubasa 端口冲突。'
    jq -e '(.inbounds == null) or (.inbounds | type == "array")' /etc/sing-box/config.json >/dev/null 2>&1 || err '现有 sing-box config.json 的 inbounds 结构异常，无法安全检查 Tsubasa 端口冲突。'
    if jq -e --argjson port "$tsubasa_check_port" '[.inbounds[]? | select((.listen_port? == $port) or ((.listen_port? | tonumber?) == $port))] | length > 0' /etc/sing-box/config.json >/dev/null 2>&1; then
        err "Tsubasa TCP+UDP 端口 $tsubasa_check_port 与现有 sing-box 入站端口冲突；请选择其他端口。"
    fi
}

tsubasa_write_service() {
    if [ "$TSUBASA_SERVICE_KIND" = systemd ]; then
        cat > "$TSUBASA_ENV" <<'TSUBASA_ENV_EOF'
TSUBASA_FLAGS=-config /etc/tsubasa/exit.toml
TSUBASA_ENV_EOF
        chmod 0600 "$TSUBASA_ENV"
        cat > "$TSUBASA_SYSTEMD_UNIT" <<'TSUBASA_UNIT_EOF'
[Unit]
Description=Tsubasa TUN VPN (full-IP over resilient transport)
Documentation=https://github.com/AFK-in-RL/tsubasa
After=network-online.target
Wants=network-online.target

[Service]
Type=exec
EnvironmentFile=/etc/tsubasa/tun.env
ExecStartPre=/usr/local/bin/tsubasa-tun -config /etc/tsubasa/exit.toml -check
ExecStart=/usr/local/bin/tsubasa-tun $TSUBASA_FLAGS
ExecReload=/bin/kill -HUP $MAINPID
Restart=on-failure
RestartSec=5s
KillSignal=SIGTERM
TimeoutStopSec=20s
LimitNOFILE=1048576
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_RAW CAP_NET_BIND_SERVICE
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_RAW CAP_NET_BIND_SERVICE CAP_CHOWN
DeviceAllow=/dev/net/tun rw
NoNewPrivileges=yes
ProtectHome=yes
ProtectControlGroups=yes
RestrictNamespaces=yes
LockPersonality=yes

[Install]
WantedBy=multi-user.target
TSUBASA_UNIT_EOF
        chmod 0644 "$TSUBASA_SYSTEMD_UNIT"
        systemctl daemon-reload || err 'systemd daemon-reload 失败。'
        systemctl enable tsubasa-tun >/dev/null || err '无法启用 Tsubasa 开机启动。'
    else
        cat > "$TSUBASA_OPENRC_UNIT" <<'TSUBASA_OPENRC_EOF'
#!/sbin/openrc-run
name="Tsubasa TUN VPN"
description="Full-IP VPN over the Tsubasa transport"
command="/usr/local/bin/tsubasa-tun"
command_args="-config /etc/tsubasa/exit.toml"
command_background=true
pidfile="/run/tsubasa-tun.pid"
output_log="/var/log/tsubasa-tun.log"
error_log="/var/log/tsubasa-tun.log"
depend() { need net; }
start_pre() {
    ebegin "Checking Tsubasa configuration"
    "$command" -config /etc/tsubasa/exit.toml -check
    eend $?
}
reload() {
    ebegin "Reloading Tsubasa peer list"
    start-stop-daemon --signal HUP --pidfile "$pidfile"
    eend $?
}
TSUBASA_OPENRC_EOF
        chmod 0755 "$TSUBASA_OPENRC_UNIT"
        rc-update add tsubasa-tun default >/dev/null 2>&1 || err '无法将 Tsubasa 加入 OpenRC 默认启动级别。'
    fi
}

tsubasa_service_start() {
    if [ "$TSUBASA_SERVICE_KIND" = systemd ]; then
        systemctl restart tsubasa-tun || return 1
        systemctl is-active --quiet tsubasa-tun
    else
        if rc-service tsubasa-tun status >/dev/null 2>&1; then rc-service tsubasa-tun restart || return 1
        else rc-service tsubasa-tun start || return 1; fi
        rc-service tsubasa-tun status >/dev/null 2>&1
    fi
}

tsubasa_service_is_active() {
    if [ "$TSUBASA_SERVICE_KIND" = systemd ]; then systemctl is-active --quiet tsubasa-tun 2>/dev/null
    else rc-service tsubasa-tun status >/dev/null 2>&1; fi
}

tsubasa_service_reload() {
    if [ "$TSUBASA_SERVICE_KIND" = systemd ]; then systemctl reload tsubasa-tun
    else rc-service tsubasa-tun reload; fi
}

tsubasa_service_status() {
    if [ "$TSUBASA_SERVICE_KIND" = systemd ]; then systemctl --no-pager --full status tsubasa-tun
    else rc-service tsubasa-tun status; fi
}

tsubasa_preflight() {
    tsubasa_host=${1:-}; tsubasa_port=${2:-15300}; tsubasa_network=${3:-10.9.0.0/24}
    case "$tsubasa_host" in *[!A-Za-z0-9.-]*|'') err 'Tsubasa 连接地址只能是域名或 IPv4。' ;; esac
    case "$tsubasa_port" in *[!0-9]*|'') err 'Tsubasa 端口必须为数字。' ;; 0[0-9]*) err 'Tsubasa 端口不能包含前导零。' ;; esac
    [ "$tsubasa_port" -ge 1024 ] && [ "$tsubasa_port" -le 65535 ] || err 'Tsubasa 端口范围为 1024–65535。'
    [ -c /dev/net/tun ] || err '当前 VPS 没有可用的 /dev/net/tun；请在服务商面板启用 TUN/TAP 或 NET_ADMIN 后重试。'
    tsubasa_detect_service_kind
    tsubasa_install_dependencies
    tsubasa_check_capabilities
    install_tsubasa_peers_helper
    install -d -m 0700 "$TSUBASA_DIR" || err '无法创建 Tsubasa 配置目录。'
    [ ! -L "$TSUBASA_PEERS" ] || err 'Tsubasa peers.toml 不允许是符号链接。'
    if [ ! -e "$TSUBASA_PEERS" ]; then
        (umask 077; : > "$TSUBASA_PEERS") || err '无法创建 Tsubasa 设备凭据文件。'
    fi
    [ ! -L "$TSUBASA_PEERS" ] || err 'Tsubasa peers.toml 不允许是符号链接。'
    [ -f "$TSUBASA_PEERS" ] || err 'Tsubasa peers.toml 必须是普通文件。'
    chown root:root "$TSUBASA_PEERS" && chmod 0600 "$TSUBASA_PEERS" || err '无法将 Tsubasa 设备凭据文件保护为 root:root / 0600。'
    python3 "$TSUBASA_HELPER" list --file "$TSUBASA_PEERS" --network "$tsubasa_network" --host "$tsubasa_host" --port "$tsubasa_port" >/dev/null || err 'Tsubasa 域名、端口或设备网段校验失败。'
    tsubasa_old_port=$(sed -n 's/^listen = ":\([0-9][0-9]*\)".*/\1/p' "$TSUBASA_CONFIG" 2>/dev/null | head -n 1)
    tsubasa_same_service_active=0
    if [ "$tsubasa_old_port" = "$tsubasa_port" ]; then
        if [ "$TSUBASA_SERVICE_KIND" = systemd ] && systemctl is-active --quiet tsubasa-tun 2>/dev/null; then tsubasa_same_service_active=1
        elif [ "$TSUBASA_SERVICE_KIND" = openrc ] && rc-service tsubasa-tun status >/dev/null 2>&1; then tsubasa_same_service_active=1; fi
    fi
    if [ "$tsubasa_same_service_active" = 0 ]; then
        tsubasa_port_available "$tsubasa_port" || err "Tsubasa TCP/UDP 端口 $tsubasa_port 已被占用。"
    fi
    tsubasa_check_singbox_port "$tsubasa_port"
    tsubasa_ensure_binary
}

tsubasa_install() {
    tsubasa_host=${1:-}; tsubasa_port=${2:-15300}; tsubasa_network=${3:-10.9.0.0/24}
    [ -n "$tsubasa_host" ] || { ask_value 'Tsubasa 客户端连接域名或 IPv4' ''; tsubasa_host=$REPLY; }
    case "$tsubasa_host" in *[!A-Za-z0-9.-]*|'') err 'Tsubasa 连接地址只能是域名或 IPv4。' ;; esac
    case "$tsubasa_port" in *[!0-9]*|'') err 'Tsubasa 端口必须为数字。' ;; 0[0-9]*) err 'Tsubasa 端口不能包含前导零。' ;; esac
    [ "$tsubasa_port" -ge 1024 ] && [ "$tsubasa_port" -le 65535 ] || err 'Tsubasa 端口范围为 1024–65535。'
    [ -c /dev/net/tun ] || err '当前 VPS 没有可用的 /dev/net/tun；请在服务商面板启用 TUN/TAP 或 NET_ADMIN 后重试。'
    tsubasa_detect_service_kind
    tsubasa_install_dependencies
    tsubasa_check_capabilities
    tsubasa_server_cidr=$(python3 - "$tsubasa_network" <<'PY_TSUBASA_NET'
import ipaddress,sys
try:
 n=ipaddress.ip_network(sys.argv[1], strict=True)
 rfc1918=(ipaddress.ip_network("10.0.0.0/8"),ipaddress.ip_network("172.16.0.0/12"),ipaddress.ip_network("192.168.0.0/16"))
 if not isinstance(n, ipaddress.IPv4Network) or not any(n.subnet_of(x) for x in rfc1918) or not 16 <= n.prefixlen <= 30: raise ValueError()
 print(f"{n.network_address+1}/{n.prefixlen}")
except Exception:
 raise SystemExit("Tsubasa 网络必须是 RFC1918 私有 IPv4 CIDR（/16 至 /30），例如 10.9.0.0/24")
PY_TSUBASA_NET
    ) || err 'Tsubasa 隧道网段无效。'
    tsubasa_ensure_binary
    install_tsubasa_peers_helper
    install -d -m 0700 "$TSUBASA_DIR" || err '无法创建 /etc/tsubasa。'
    tsubasa_backup_root=/var/backups/sb-manager
    tsubasa_backup_stamp=$(date -u +%Y%m%dT%H%M%SZ 2>/dev/null || printf unknown)
    tsubasa_backup="$tsubasa_backup_root/tsubasa-preconfigure-$tsubasa_backup_stamp-$$"
    if [ -s "$TSUBASA_CONFIG" ] || [ -s "$TSUBASA_PEERS" ]; then
        install -d -m 0700 "$tsubasa_backup_root" || err '无法创建 Tsubasa 备份目录。'
        install -d -m 0700 "$tsubasa_backup" || err '无法创建 Tsubasa 备份。'
        cp -a "$TSUBASA_DIR" "$tsubasa_backup/tsubasa" || err '无法备份原 Tsubasa 配置。'
        [ ! -f "$TSUBASA_SYSTEMD_UNIT" ] || cp -p "$TSUBASA_SYSTEMD_UNIT" "$tsubasa_backup/tsubasa-tun.service"
        [ ! -f "$TSUBASA_OPENRC_UNIT" ] || cp -p "$TSUBASA_OPENRC_UNIT" "$tsubasa_backup/openrc-tsubasa-tun"
        msg "已备份原 Tsubasa 配置：$tsubasa_backup"
    fi
    if [ -s "$TSUBASA_PEERS" ]; then
        python3 "$TSUBASA_HELPER" validate --file "$TSUBASA_PEERS" --network "$tsubasa_network" >/dev/null || err '现有 Tsubasa 设备地址与新网段不兼容；请先移除设备或恢复原网段。'
    else
        : > "$TSUBASA_PEERS"; chmod 0600 "$TSUBASA_PEERS"
    fi
    if ! grep -q '^\[device1\]$' "$TSUBASA_PEERS"; then
        if ! grep -q '^\[' "$TSUBASA_PEERS"; then
            python3 "$TSUBASA_HELPER" add --file "$TSUBASA_PEERS" --network "$tsubasa_network" --host "$tsubasa_host" --port "$tsubasa_port" --name device1 >/dev/null || err '无法创建首个 Tsubasa 设备。'
        fi
    fi
    python3 "$TSUBASA_HELPER" list --file "$TSUBASA_PEERS" --network "$tsubasa_network" --host "$tsubasa_host" --port "$tsubasa_port" >/dev/null || err 'Tsubasa 域名、端口或设备网段校验失败。'
    tsubasa_old_port=$(sed -n 's/^listen = ":\([0-9][0-9]*\)".*/\1/p' "$TSUBASA_CONFIG" 2>/dev/null | head -n 1)
    tsubasa_same_service_active=0
    if [ "$tsubasa_old_port" = "$tsubasa_port" ]; then
        if [ "$TSUBASA_SERVICE_KIND" = systemd ] && systemctl is-active --quiet tsubasa-tun 2>/dev/null; then tsubasa_same_service_active=1
        elif [ "$TSUBASA_SERVICE_KIND" = openrc ] && rc-service tsubasa-tun status >/dev/null 2>&1; then tsubasa_same_service_active=1; fi
    fi
    if [ "$tsubasa_same_service_active" = 0 ]; then
        tsubasa_port_available "$tsubasa_port" || err "Tsubasa TCP/UDP 端口 $tsubasa_port 已被占用。"
    fi
    tsubasa_check_singbox_port "$tsubasa_port"
    tsubasa_helper_count=$(python3 "$TSUBASA_HELPER" validate --file "$TSUBASA_PEERS" --network "$tsubasa_network" | awk '{print $2}')
    [ "${tsubasa_helper_count:-0}" -gt 0 ] || err '至少需要一个有效的 Tsubasa 设备。'
    tsubasa_config_tmp="$TSUBASA_CONFIG.tmp.$$"
    cat > "$tsubasa_config_tmp" <<TSUBASA_CONFIG_EOF
# Managed by Jiedian Manager. See https://github.com/AFK-in-RL/tsubasa
mode = "server"
listen = ":$tsubasa_port"
tun-addr = "$tsubasa_server_cidr"
gateway = true
streams = true
fec = true
multi = true
transport = "auto"
firewall = true
peers = "$TSUBASA_PEERS"
TSUBASA_CONFIG_EOF
    chmod 0600 "$tsubasa_config_tmp" && mv -f "$tsubasa_config_tmp" "$TSUBASA_CONFIG" || err '无法安全写入 Tsubasa 服务配置。'
    if ! "$TSUBASA_BIN" -config "$TSUBASA_CONFIG" -check; then
        warn "Tsubasa 配置预检失败；请检查 $TSUBASA_CONFIG。原配置备份：${tsubasa_backup:-无}"
        return 1
    fi
    tsubasa_installed_version=$(tsubasa_get_installed_version 2>/dev/null || printf '%s' "$TSUBASA_VERSION")
    printf '{"host":"%s","port":%s,"network":"%s","version":"%s","license_accepted":true}\n' "$tsubasa_host" "$tsubasa_port" "$tsubasa_network" "$tsubasa_installed_version" > "$TSUBASA_META.tmp"
    chmod 0600 "$TSUBASA_META.tmp" && mv -f "$TSUBASA_META.tmp" "$TSUBASA_META" || err '无法保存 Tsubasa 管理元数据。'
    tsubasa_write_service
    if ! tsubasa_service_start; then
        warn "Tsubasa 服务启动失败。配置和日志已保留；如需恢复旧配置，请查看备份 ${tsubasa_backup:-无}。运行 sb-manager tsubasa logs 检查。"
        return 1
    fi
    msg "Tsubasa VPN 已启动：$tsubasa_host:$tsubasa_port（TCP + UDP），隧道网段 $tsubasa_network。"
    msg '客户端链接：运行 sb-manager tsubasa links。每台设备使用独立密码和固定隧道 IP。'
    msg '请同时在 VPS 服务商的云防火墙 / 安全组中放行该端口的 TCP 和 UDP。'
}

tsubasa_diagnose() {
    [ -x "$TSUBASA_BIN" ] || err 'Tsubasa 尚未安装：缺少 tsubasa-tun。'
    [ -s "$TSUBASA_CONFIG" ] || err 'Tsubasa 尚未安装：缺少 exit.toml。'
    printf '\n========== Tsubasa VPS 诊断 ==========\n'

    if "$TSUBASA_BIN" -config "$TSUBASA_CONFIG" -check >/dev/null 2>&1; then
        msg '配置检查：通过。'
    else
        warn '配置检查失败：运行 sb-manager tsubasa logs 查看详情。'
    fi

    tsubasa_detect_service_kind
    if tsubasa_service_is_active; then msg '服务状态：运行中。'
    else warn '服务状态：未运行。'; fi

    tsubasa_diag_port=$(sed -n 's/^listen = ":\([0-9][0-9]*\)".*/\1/p' "$TSUBASA_CONFIG" 2>/dev/null | head -n 1)
    if [ -n "$tsubasa_diag_port" ] && command -v ss >/dev/null 2>&1; then
        tsubasa_diag_tcp=$(ss -H -lnt 2>/dev/null | awk -v suffix=":$tsubasa_diag_port" '$4 ~ (suffix "$") { found=1 } END { exit found ? 0 : 1 }' && printf yes || printf no)
        tsubasa_diag_udp=$(ss -H -lnu 2>/dev/null | awk -v suffix=":$tsubasa_diag_port" '$4 ~ (suffix "$") { found=1 } END { exit found ? 0 : 1 }' && printf yes || printf no)
        if [ "$tsubasa_diag_tcp" = yes ] && [ "$tsubasa_diag_udp" = yes ]; then
            msg "监听端口：TCP + UDP $tsubasa_diag_port 均在监听；仍需确认云安全组放行两种协议。"
        else
            warn "监听端口：TCP=$tsubasa_diag_tcp、UDP=$tsubasa_diag_udp（期望两者均为 yes）。"
        fi
    else
        warn '监听端口：无法读取配置端口或缺少 ss。'
    fi

    if [ -r /proc/sys/net/ipv4/ip_forward ]; then
        tsubasa_diag_forward=$(cat /proc/sys/net/ipv4/ip_forward 2>/dev/null || printf 0)
        if [ "$tsubasa_diag_forward" = 1 ]; then msg 'IPv4 转发：已启用。'
        else warn 'IPv4 转发：当前为关闭状态；检查 gateway=true 与系统转发设置。'; fi
    else
        warn 'IPv4 转发：无法读取 /proc/sys/net/ipv4/ip_forward。'
    fi

    if command -v ip >/dev/null 2>&1; then
        if ip -4 route get 1.1.1.1 >/dev/null 2>&1; then msg 'VPS IPv4 默认出站路由：存在。'
        else warn 'VPS IPv4 默认出站路由：不存在。'; fi
    fi

    for tsubasa_diag_domain in google.com youtube.com; do
        if command -v getent >/dev/null 2>&1; then
            if getent ahostsv4 "$tsubasa_diag_domain" >/dev/null 2>&1; then
                msg "VPS DNS：$tsubasa_diag_domain 解析成功。"
            else
                warn "VPS DNS：$tsubasa_diag_domain 解析失败。"
            fi
        else
            if python3 - "$tsubasa_diag_domain" <<'PY_TSUBASA_DNS' >/dev/null 2>&1
import socket,sys
socket.getaddrinfo(sys.argv[1], 443, socket.AF_INET, socket.SOCK_STREAM)
PY_TSUBASA_DNS
            then msg "VPS DNS：$tsubasa_diag_domain 解析成功。"
            else warn "VPS DNS：$tsubasa_diag_domain 解析失败。"; fi
        fi
        if command -v curl >/dev/null 2>&1; then
            tsubasa_diag_code=$(curl -4 -L -sS --connect-timeout 5 --max-time 15 -o /dev/null -w '%{http_code}' "https://$tsubasa_diag_domain/" 2>/dev/null || true)
        else
            tsubasa_diag_code=$(python3 - "$tsubasa_diag_domain" <<'PY_TSUBASA_HTTP'
import sys,urllib.error,urllib.request
try:
 r=urllib.request.urlopen('https://'+sys.argv[1]+'/',timeout=12)
 print(getattr(r,'status',200))
except urllib.error.HTTPError as e:
 print(e.code)
except Exception:
 print('000')
PY_TSUBASA_HTTP
)
        fi
        case "$tsubasa_diag_code" in
            [1-5][0-9][0-9]) msg "VPS HTTPS：$tsubasa_diag_domain 可建立 HTTPS（HTTP $tsubasa_diag_code）。" ;;
            *) warn "VPS HTTPS：$tsubasa_diag_domain 连接失败或超时（HTTP ${tsubasa_diag_code:-000}）。" ;;
        esac
    done

    if command -v nft >/dev/null 2>&1; then
        tsubasa_diag_nat=$(nft list ruleset 2>/dev/null | grep -Ei 'tsubasa|masquerade|snat' | head -n 8 || true)
    elif command -v iptables >/dev/null 2>&1; then
        tsubasa_diag_nat=$(iptables -t nat -S 2>/dev/null | grep -Ei 'tsubasa|MASQUERADE|SNAT' | head -n 8 || true)
    else
        tsubasa_diag_nat=''
    fi
    if [ -n "$tsubasa_diag_nat" ]; then
        printf '\nNAT / 防火墙相关规则（节选）：\n%s\n' "$tsubasa_diag_nat"
    else
        msg 'NAT 规则：未能从 nftables / iptables 输出中匹配到 Tsubasa 标记；这不单独代表 NAT 失败。'
    fi

    if command -v journalctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then
        tsubasa_diag_log=$(journalctl -u tsubasa-tun -n 80 --no-pager 2>/dev/null | grep -Ei 'error|warn|fail|stream|gateway|route|firewall|tun|listen' | tail -n 16 || true)
    elif [ -s /var/log/tsubasa-tun.log ]; then
        tsubasa_diag_log=$(grep -Ei 'error|warn|fail|stream|gateway|route|firewall|tun|listen' /var/log/tsubasa-tun.log | tail -n 16 || true)
    else
        tsubasa_diag_log=''
    fi
    if [ -n "$tsubasa_diag_log" ]; then
        printf '\n日志摘要（最近相关行）：\n%s\n' "$tsubasa_diag_log"
    else
        msg '日志摘要：没有匹配到明显的错误 / 警告行。'
    fi

    printf '\n说明：以上仅检查 VPS 本机出站与服务状态，不能替代客户端隧道内测试。若 VPS 可访问 Google / YouTube 而客户端不行，请检查 Yamabiko 的 Names / Connections 页面、客户端 DNS 和路由。\n'
}

tsubasa_show_ip_subscription_link() {
    [ -s "$TSUBASA_CONFIG" ] || return 0
    if [ ! -s "$APP_DIR/subscription.json" ] || [ ! -x "$SUBSCRIPTION_BIN" ]; then
        msg 'Tsubasa IP 订阅尚未启用。执行：sb-manager subscription setup [公网IPv4]'
        return 0
    fi
    tsubasa_subscription_output=$("$SUBSCRIPTION_BIN" urls 2>/dev/null || true)
    tsubasa_subscription_url=$(printf '%s\n' "$tsubasa_subscription_output" | awk '
        /Yamabiko \/ Tsubasa/ { if (getline > 0) { print; found=1; exit } }
        END { if (!found) exit 1 }
    ' 2>/dev/null || true)
    if [ -n "$tsubasa_subscription_url" ]; then
        printf '\nYamabiko / Tsubasa IP 订阅链接：\n%s\n' "$tsubasa_subscription_url"
    else
        warn '订阅服务尚未包含 Tsubasa feed。请运行 sb-manager subscription update；若尚未配置，则运行 sb-manager subscription setup [公网IPv4]。'
    fi
}

tsubasa_command() {
    tsubasa_action=${1:-help}; [ "$#" -eq 0 ] || shift
    case "$tsubasa_action" in
        install)
            [ "$#" -le 3 ] || err '用法：sb-manager tsubasa install [域名或IPv4] [端口] [私有IPv4网段]'
            printf 'Tsubasa / Yamabiko 使用 PolyForm Noncommercial 1.0.0；商业用途需单独授权。输入 yes 确认已阅读并符合许可：'
            IFS= read -r tsubasa_license_confirm || tsubasa_license_confirm=
            [ "$tsubasa_license_confirm" = yes ] || { msg '未确认许可，已取消安装。'; return 0; }
            tsubasa_install "${1:-}" "${2:-15300}" "${3:-10.9.0.0/24}"
            tsubasa_command links
            ;;
        links|list)
            [ -s "$TSUBASA_META" ] && [ -s "$TSUBASA_PEERS" ] || err 'Tsubasa 尚未安装。'
            tsubasa_host=$(sed -n 's/.*"host":"\([^"]*\)".*/\1/p' "$TSUBASA_META")
            tsubasa_port=$(sed -n 's/.*"port":\([0-9][0-9]*\).*/\1/p' "$TSUBASA_META")
            tsubasa_network=$(sed -n 's/.*"network":"\([^"]*\)".*/\1/p' "$TSUBASA_META")
            [ -x "$TSUBASA_BIN" ] || err 'Tsubasa 官方服务端程序不存在。'
            "$TSUBASA_BIN" -config "$TSUBASA_CONFIG" -link "$tsubasa_host"
            tsubasa_show_ip_subscription_link
            ;;
        subscription)
            [ -s "$TSUBASA_CONFIG" ] || err 'Tsubasa 尚未安装。'
            tsubasa_show_ip_subscription_link
            ;;
        profile)
            [ "$#" -ge 1 ] && [ "$#" -le 2 ] || err '用法：sb-manager tsubasa profile <设备名> [udp|faketcp-auto]'
            tsubasa_device=$1
            tsubasa_transport=${2:-udp}
            case "$tsubasa_device" in ''|*[!A-Za-z0-9_-]*) err '设备名只能包含 1-32 位字母、数字、_ 或 -。' ;; esac
            [ "${#tsubasa_device}" -le 32 ] || err '设备名长度不能超过 32 个字符。'
            case "$tsubasa_transport" in udp|faketcp-auto) ;; *) err '客户端传输只能选择 udp 或 faketcp-auto。' ;; esac
            [ -s "$TSUBASA_META" ] && [ -s "$TSUBASA_PEERS" ] || err 'Tsubasa 尚未安装。'
            tsubasa_host=$(sed -n 's/.*"host":"\([^"]*\)".*/\1/p' "$TSUBASA_META")
            tsubasa_port=$(sed -n 's/.*"port":\([0-9][0-9]*\).*/\1/p' "$TSUBASA_META")
            tsubasa_network=$(sed -n 's/.*"network":"\([^"]*\)".*/\1/p' "$TSUBASA_META")
            [ -n "$tsubasa_host" ] && [ -n "$tsubasa_port" ] && [ -n "$tsubasa_network" ] || err 'Tsubasa 管理元数据不完整；请运行 sb-manager tsubasa install 修复配置。'
            tsubasa_profile_dir=/root/tsubasa-client-profiles
            [ ! -L "$tsubasa_profile_dir" ] || err '客户端配置目录不能是符号链接。'
            install -d -m 0700 "$tsubasa_profile_dir" || err '无法创建客户端配置目录。'
            chown root:root "$tsubasa_profile_dir" && chmod 0700 "$tsubasa_profile_dir" || err '无法保护客户端配置目录权限。'
            tsubasa_profile_path="$tsubasa_profile_dir/yamabiko-$tsubasa_device-$tsubasa_transport.toml"
            [ ! -L "$tsubasa_profile_path" ] || err '客户端配置目标不能是符号链接。'
            [ ! -d "$tsubasa_profile_path" ] || err '客户端配置目标已是目录。'
            tsubasa_profile_tmp=$(mktemp "$tsubasa_profile_dir/.${tsubasa_device}.XXXXXX") || err '无法创建临时客户端配置。'
            if ! python3 "$TSUBASA_HELPER" profile --file "$TSUBASA_PEERS" --network "$tsubasa_network" --host "$tsubasa_host" --port "$tsubasa_port" --name "$tsubasa_device" --transport "$tsubasa_transport" > "$tsubasa_profile_tmp"; then
                rm -f "$tsubasa_profile_tmp"
                err '无法生成 Yamabiko 客户端配置；请检查设备名和 peers.toml。'
            fi
            chown root:root "$tsubasa_profile_tmp" && chmod 0600 "$tsubasa_profile_tmp" && mv -f "$tsubasa_profile_tmp" "$tsubasa_profile_path" || { rm -f "$tsubasa_profile_tmp"; err '无法安全保存 Yamabiko 客户端配置。'; }
            msg "已生成 Yamabiko 客户端配置：$tsubasa_profile_path（权限 0600）。"
            msg '配置包含全隧道路由、DNS、FEC、4 paths、包重排和 TLS-prefix obfuscation；文件内含设备密钥，请勿公开。'
            if [ "$tsubasa_transport" = faketcp-auto ]; then
                warn 'faketcp-auto 需要客户端系统支持 fake-TCP；Windows 需按 Yamabiko 官方说明放置 WinDivert 组件。未安装 WinDivert 时请使用 udp 配置。'
            else
                msg '当前配置使用 UDP；若客户端网络限制 UDP，可另生成 faketcp-auto 版本测试。'
            fi
            msg '客户端需以管理员身份启动 Yamabiko 并加载该 TOML；启动日志应出现 “the exit takes streams”。'
            ;;
        diagnose|doctor)
            tsubasa_diagnose
            ;;
        add)
            [ "$#" -eq 1 ] || err '用法：sb-manager tsubasa add <设备名>'
            [ -s "$TSUBASA_META" ] && [ -s "$TSUBASA_PEERS" ] || err 'Tsubasa 尚未安装。'
            tsubasa_host=$(sed -n 's/.*"host":"\([^"]*\)".*/\1/p' "$TSUBASA_META"); tsubasa_port=$(sed -n 's/.*"port":\([0-9][0-9]*\).*/\1/p' "$TSUBASA_META"); tsubasa_network=$(sed -n 's/.*"network":"\([^"]*\)".*/\1/p' "$TSUBASA_META")
            cp -p "$TSUBASA_PEERS" "$TSUBASA_PEERS.backup" || err '无法备份设备列表。'
            if ! python3 "$TSUBASA_HELPER" add --file "$TSUBASA_PEERS" --network "$tsubasa_network" --host "$tsubasa_host" --port "$tsubasa_port" --name "$1" >/dev/null; then rm -f "$TSUBASA_PEERS.backup"; return 1; fi
            tsubasa_detect_service_kind
            if tsubasa_service_is_active; then
                if ! tsubasa_service_reload; then mv -f "$TSUBASA_PEERS.backup" "$TSUBASA_PEERS"; tsubasa_service_reload || true; err '服务重载失败，已恢复原设备列表。'; fi
            else
                msg 'Tsubasa 当前未运行；新设备将在下次启动时生效。'
            fi
            rm -f "$TSUBASA_PEERS.backup"
            msg "已添加 Tsubasa 设备：$1。"
            tsubasa_command links
            ;;
        remove)
            [ "$#" -eq 1 ] || err '用法：sb-manager tsubasa remove <设备名>'
            [ -s "$TSUBASA_META" ] && [ -s "$TSUBASA_PEERS" ] || err 'Tsubasa 尚未安装。'
            tsubasa_host=$(sed -n 's/.*"host":"\([^"]*\)".*/\1/p' "$TSUBASA_META"); tsubasa_port=$(sed -n 's/.*"port":\([0-9][0-9]*\).*/\1/p' "$TSUBASA_META"); tsubasa_network=$(sed -n 's/.*"network":"\([^"]*\)".*/\1/p' "$TSUBASA_META")
            cp -p "$TSUBASA_PEERS" "$TSUBASA_PEERS.backup" || err '无法备份设备列表。'
            if ! python3 "$TSUBASA_HELPER" remove --file "$TSUBASA_PEERS" --network "$tsubasa_network" --host "$tsubasa_host" --port "$tsubasa_port" --name "$1" >/dev/null; then rm -f "$TSUBASA_PEERS.backup"; return 1; fi
            tsubasa_detect_service_kind
            if tsubasa_service_is_active; then
                if ! tsubasa_service_reload; then mv -f "$TSUBASA_PEERS.backup" "$TSUBASA_PEERS"; tsubasa_service_reload || true; err '服务重载失败，已恢复原设备列表。'; fi
            else
                msg 'Tsubasa 当前未运行；设备撤销将在下次启动时生效。'
            fi
            rm -f "$TSUBASA_PEERS.backup"
            rm -f "/root/tsubasa-client-profiles/yamabiko-$1-udp.toml" "/root/tsubasa-client-profiles/yamabiko-$1-faketcp-auto.toml"
            msg "已从 Tsubasa 设备列表撤销：$1，并清理该设备在 VPS 上生成的客户端配置。"
            ;;
        status)
            [ -x "$TSUBASA_BIN" ] || err 'Tsubasa 尚未安装。'
            tsubasa_detect_service_kind
            "$TSUBASA_BIN" -version
            tsubasa_service_status || true
            ;;
        logs)
            if command -v journalctl >/dev/null 2>&1 && [ -d /run/systemd/system ]; then journalctl -u tsubasa-tun -n 100 --no-pager
            elif [ -s /var/log/tsubasa-tun.log ]; then tail -n 100 /var/log/tsubasa-tun.log
            else err '没有找到 Tsubasa 日志。'; fi
            ;;
        start|stop|restart)
            [ -s "$TSUBASA_CONFIG" ] || err 'Tsubasa 尚未安装。'
            tsubasa_detect_service_kind
            case "$tsubasa_action" in
                start) if [ "$TSUBASA_SERVICE_KIND" = systemd ]; then systemctl start tsubasa-tun; else rc-service tsubasa-tun start; fi ;;
                stop) if [ "$TSUBASA_SERVICE_KIND" = systemd ]; then systemctl stop tsubasa-tun; else rc-service tsubasa-tun stop; fi ;;
                restart) if [ "$TSUBASA_SERVICE_KIND" = systemd ]; then systemctl restart tsubasa-tun; else rc-service tsubasa-tun restart; fi ;;
            esac
            ;;
        update)
            [ -x "$TSUBASA_BIN" ] || err 'Tsubasa 尚未安装。'
            tsubasa_detect_service_kind
            "$TSUBASA_BIN" -update || err 'Tsubasa 官方签名更新失败。'
            if tsubasa_service_is_active; then
                tsubasa_service_reload || err 'Tsubasa 已更新，但服务重载失败；请运行 sb-manager tsubasa restart。'
            else
                msg 'Tsubasa 服务当前已停止；更新后的程序将在下次启动时运行。'
            fi
            msg 'Tsubasa 官方签名更新完成。'
            ;;
        uninstall)
            [ -s "$TSUBASA_CONFIG" ] || err 'Tsubasa 尚未安装。'
            printf '这将停止并移除 Tsubasa VPN、设备密钥和配置，不会卸载 sing-box。输入 yes 确认：'
            IFS= read -r tsubasa_confirm || tsubasa_confirm=
            [ "$tsubasa_confirm" = yes ] || { msg '已取消。'; return 0; }
            tsubasa_detect_service_kind
            if [ "$TSUBASA_SERVICE_KIND" = systemd ]; then
                systemctl disable --now tsubasa-tun >/dev/null 2>&1 || err '无法安全停止 Tsubasa；未删除程序和配置。'
                rm -f "$TSUBASA_SYSTEMD_UNIT"; systemctl daemon-reload || warn 'systemd daemon-reload 失败。'
            else
                if rc-service tsubasa-tun status >/dev/null 2>&1; then rc-service tsubasa-tun stop || err '无法安全停止 Tsubasa；未删除程序和配置。'; fi
                rc-update del tsubasa-tun default >/dev/null 2>&1 || true; rm -f "$TSUBASA_OPENRC_UNIT"
            fi
            rm -f "$TSUBASA_BIN" "$TSUBASA_ENV" "$TSUBASA_CONFIG" "$TSUBASA_PEERS" "$TSUBASA_META" "$TSUBASA_HELPER" /var/log/tsubasa-tun.log
            rm -rf /usr/share/doc/tsubasa /root/tsubasa-client-profiles
            rm -f /usr/local/libexec/sb-manager/__pycache__/tsubasa_peers.*.pyc
            rmdir "$TSUBASA_DIR" 2>/dev/null || true
            msg 'Tsubasa 已移除。'
            ;;
        help|--help|-h)
            cat <<'TSUBASA_HELP'
Tsubasa VPN 管理命令：
  sb-manager tsubasa install [域名或IPv4] [端口] [私有IPv4网段]
  sb-manager tsubasa links
  sb-manager tsubasa subscription
  sb-manager tsubasa profile <设备名> [udp|faketcp-auto]
  sb-manager tsubasa diagnose
  sb-manager tsubasa add <设备名>
  sb-manager tsubasa remove <设备名>
  sb-manager tsubasa status | logs | start | stop | restart | update | uninstall
每台设备有独立密码和固定隧道 IPv4；最多 64 台。Tsubasa 与 sing-box 独立运行。
TSUBASA_HELP
            ;;
        *) err '未知 Tsubasa 命令。运行 sb-manager tsubasa help 查看用法。' ;;
    esac
}
# ---------------------------- End Tsubasa VPN ----------------------------

tsubasa_menu() {
    while :; do
        printf '\n========== Tsubasa VPN / Yamabiko =========='
        if [ -s "$TSUBASA_CONFIG" ]; then
            printf '\n配置：%s | 设备数：' "$TSUBASA_CONFIG"
            if [ -s "$TSUBASA_PEERS" ]; then grep -c '^\[' "$TSUBASA_PEERS" || printf '0'; else printf '0'; fi
        else
            printf '\n尚未安装 Tsubasa。'
        fi
        printf '\n1. 安装 / 更新配置 Tsubasa'
        printf '\n2. 查看全部设备分享链接'
        printf '\n3. 添加设备'
        printf '\n4. 撤销设备'
        printf '\n5. 查看服务状态'
        printf '\n6. 查看最近日志'
        printf '\n7. 启动服务'
        printf '\n8. 停止服务'
        printf '\n9. 重启服务'
        printf '\n10. 官方签名更新'
        printf '\n11. 卸载 Tsubasa（不影响 sing-box）'
        printf '\n12. VPS 连通性诊断（Google / YouTube）'
        printf '\n13. 生成 Yamabiko 完整客户端配置'
        printf '\n14. 显示 Tsubasa IP 订阅链接'
        printf '\n0. 返回主菜单\n请选择：'
        IFS= read -r tsubasa_choice || tsubasa_choice=0
        case "$tsubasa_choice" in
            1) tsubasa_command install || true ;;
            2) tsubasa_command links || true ;;
            3)
                printf '设备名称（1-32 位字母、数字、_ 或 -）：'
                IFS= read -r tsubasa_device || tsubasa_device=
                [ -n "$tsubasa_device" ] && tsubasa_command add "$tsubasa_device" || true
                ;;
            4)
                printf '要撤销的设备名称：'
                IFS= read -r tsubasa_device || tsubasa_device=
                [ -n "$tsubasa_device" ] && tsubasa_command remove "$tsubasa_device" || true
                ;;
            5) tsubasa_command status || true ;;
            6) tsubasa_command logs || true ;;
            7) tsubasa_command start || true ;;
            8) tsubasa_command stop || true ;;
            9) tsubasa_command restart || true ;;
            10) tsubasa_command update || true ;;
            11) tsubasa_command uninstall || true ;;
            12) tsubasa_command diagnose || true ;;
            13)
                printf '设备名称：'
                IFS= read -r tsubasa_device || tsubasa_device=
                printf '客户端传输（udp / faketcp-auto，默认 udp）：'
                IFS= read -r tsubasa_transport || tsubasa_transport=
                [ -n "$tsubasa_transport" ] || tsubasa_transport=udp
                [ -n "$tsubasa_device" ] && tsubasa_command profile "$tsubasa_device" "$tsubasa_transport" || true
                ;;
            14) tsubasa_command subscription || true ;;
            0) return 0 ;;
            *) warn '无效选项。' ;;
        esac
    done
}

manager_command_path() {
    existing=$(command -v sb-manager 2>/dev/null || true)
    case "$existing" in
        /*|*/*) readlink -f "$existing" ;;
        *)
            if [ -L /usr/local/sbin/sb-manager ]; then readlink -f /usr/local/sbin/sb-manager
            else printf '%s\n' /usr/local/sbin/sb-manager; fi
            ;;
    esac
}

guard_existing_manager_install() {
    [ ! -e "$STATE_FILE" ] && [ ! -L "$STATE_FILE" ] || return 0
    manager_target=$(manager_command_path) || err '无法解析现有 sb-manager 命令路径。'
    if [ -e "$manager_target" ] || [ -L /usr/local/sbin/sb-manager ]; then
        backup_existing_install
        err '已检测到 sb-manager，但缺少现有 manager.json。请先恢复管理状态，再执行覆盖安装。'
    fi
}

is_downloaded_manager() {
    case "$0" in /dev/*|/proc/*|sh|/bin/sh|/usr/bin/sh) return 1 ;; esac
    [ -f "$0" ] && [ "$(readlink -f "$0")" != "$(manager_command_path)" ]
}

run_manager_install() (
    guard_existing_manager_install
    manager_action=$1
    shift
    manager_target=$(manager_command_path) || err '无法解析现有 sb-manager 命令路径。'
    manager_source=$(readlink -f "$0") || err '请将管理器脚本下载到文件后执行安装。'
    [ -f "$manager_source" ] || err '请将管理器脚本下载到文件后执行安装。'
    if [ "$manager_source" = "$manager_target" ]; then
        "$manager_action" "$@"
        return
    fi

    [ ! -e "$manager_target" ] || [ -f "$manager_target" ] || err "管理器路径不可覆盖：$manager_target"
    manager_target_dir=${manager_target%/*}
    [ -d "$manager_target_dir" ] || install -d -m 0755 "$manager_target_dir"
    manager_stage=$(mktemp "${manager_target}.new.XXXXXX") || err '无法创建管理器安装文件。'
    manager_backup=''
    manager_replaced=0
    manager_complete=0
    cleanup_manager_install() {
        rm -f "$manager_stage"
        if [ "$manager_replaced" = 1 ] && [ "$manager_complete" = 0 ]; then
            if [ -n "$manager_backup" ]; then
                if ! mv -f "$manager_backup" "$manager_target"; then
                    warn "严重警告：旧管理器恢复失败；备份已保留在 $manager_backup"
                fi
            else
                rm -f "$manager_target"
            fi
        elif [ -n "$manager_backup" ]; then
            rm -f "$manager_backup"
        fi
    }
    trap cleanup_manager_install 0
    trap 'exit 130' INT
    trap 'exit 143' TERM
    install -m 0700 "$manager_source" "$manager_stage" || err '无法准备管理器安装文件。'
    sh -n "$manager_stage" || err '管理器 Shell 语法检查失败。'
    if [ -f "$manager_target" ]; then
        manager_backup=$(mktemp "${manager_target}.restore.XXXXXX") || err '无法创建旧管理器备份。'
        cp -p "$manager_target" "$manager_backup" || err '无法备份旧管理器。'
    fi
    manager_replaced=1
    mv -f "$manager_stage" "$manager_target" || err '无法原子替换 sb-manager。'
    "$manager_action" "$@"
    manager_complete=1
)

main() {
    need_root
    if [ "${1:-}" = lock-status ]; then
        show_manager_lock_status
        return 0
    fi
    if [ "${1:-}" = version ] || [ "${1:-}" = --version ]; then
        manager_show_version
        return 0
    fi
    if [ "${1:-}" = network ]; then
        shift
        network_tools_command "$@"
        return $?
    fi
    if [ -z "${1:-}" ]; then
        acquire_manager_lock wait
    else
        acquire_manager_lock
    fi
    if [ "${1:-}" = tsubasa ]; then
        shift
        tsubasa_command "$@"
        return $?
    fi
    if [ "${1:-}" = update ]; then
        shift
        if [ "$#" -eq 1 ] && [ "$1" = --apply ]; then
            update_and_apply
            return $?
        fi
        manager_update "$@"
        return 0
    fi
    if [ "${1:-}" = core ]; then
        [ "${2:-}" = update ] && [ "$#" -le 3 ] || err '用法：
sb-manager core update [--check]'
        core_update "${3:-}"
        return 0
    fi
    if [ "${1:-}" = bbr ] || [ "${1:-}" = bbr-status ]; then
        if [ -f /etc/alpine-release ]; then
            OS_FAMILY=alpine
            apk add --no-cache kmod >/dev/null
        elif [ -f /etc/debian_version ]; then
            OS_FAMILY=debian
            DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l apt-get install -y procps kmod >/dev/null
        else
            err '仅支持 Debian 和 Alpine Linux。'
        fi
        install -d -m 0750 "$APP_DIR"
        if [ "${1:-}" = bbr ]; then
            enable_bbr
        fi
        show_bbr_status
        return 0
    fi
    if [ "${1:-}" = tcp-tune ]; then
        if [ -f /etc/alpine-release ]; then OS_FAMILY=alpine
        elif [ -f /etc/debian_version ]; then OS_FAMILY=debian
        else err 'TCP 调优仅支持 Debian/Ubuntu 和 Alpine Linux。'; fi
        shift
        tcp_tune_command "$@"
        return 0
    fi
    if [ "${1:-}" = uninstall ] || [ "${1:-}" = remove ]; then
        if confirm_uninstall; then uninstall_manager; fi
        return 0
    fi
    if [ "${1:-}" = install-web-config ]; then
        [ "$#" -eq 2 ] || err '用法：
sb-manager install-web-config /path/to/config.json'
        run_manager_install install_web_config "$2"
        return 0
    fi
    if [ "${1:-}" = nodes ]; then
        case "${2:-}" in
            '') [ "$#" -eq 1 ] || err '用法：sb-manager nodes'; load_state; show_nodes with-subscriptions with-copy; return $? ;;
            copy)
                [ "$#" -eq 2 ] || err '用法：sb-manager nodes copy'
                copy_nodes
                return $?
                ;;
            naive-copy)
                [ "$#" -eq 2 ] || err '用法：sb-manager nodes naive-copy'
                copy_naive_nodes
                return $?
                ;;
            tuic-copy)
                [ "$#" -eq 2 ] || err '用法：sb-manager nodes tuic-copy'
                copy_tuic_nodes
                return $?
                ;;
            ip)
                shift 2
                change_node_ip_mode "$@"
                return $?
                ;;
            add|create|wizard) shift 2; set -- add-nodes "$@" ;;
            remove) shift 2; set -- remove-nodes "$@" ;;
            regenerate) shift 2; set -- regenerate-nodes "$@" ;;
            refresh) [ "$#" -eq 2 ] || err '用法：sb-manager nodes refresh'; set -- refresh-argo-nodes ;;
            check) [ "$#" -eq 2 ] || err '用法：sb-manager nodes check'; set -- check-installed-nodes ;;
            *) err '用法：sb-manager nodes [copy|naive-copy|tuic-copy|ip|add|wizard|remove|regenerate|refresh|check]' ;;
        esac
    fi
    if [ "${1:-}" = ws-check ] || [ "${1:-}" = ws-diagnose ]; then
        [ "$#" -eq 1 ] || err '用法：sb-manager ws-check'
        ws_diagnose
        return 0
    fi
    if [ "${1:-}" = subscription ]; then
        [ "$#" -ge 2 ] && [ "$#" -le 3 ] || err '用法：
sb-manager subscription {setup|update|rotate}
sb-manager subscription setup [公网IPv4]'
        case "$2" in setup|update|rotate) ;; *) err '用法：
sb-manager subscription {setup|update|rotate}
sb-manager subscription setup [公网IPv4]' ;; esac
        [ "$2" = setup ] || [ "$#" -eq 2 ] || err 'update / rotate 不接受额外参数。'
        [ -s "$STATE_FILE" ] || [ -s "$TSUBASA_CONFIG" ] || err '请先安装 sing-box 节点或 Tsubasa VPN，再启用订阅。'
        if [ -s "$STATE_FILE" ]; then
            load_state
        else
            NODE_IP_MODE=ipv4
            ORIGIN_ADDR=$(jq -r '.host // ""' "$TSUBASA_META" 2>/dev/null || true)
            ORIGIN_IPV6=
        fi
        if [ -f /etc/alpine-release ]; then OS_FAMILY=alpine
        elif [ -f /etc/debian_version ]; then OS_FAMILY=debian
        else err '仅支持 Debian 和 Alpine Linux。'; fi
        detect_service_manager || err '订阅需要运行中的 systemd 或 OpenRC。'
        case "$2" in
            setup)
                if [ "$#" -eq 3 ]; then SB_SUBSCRIPTION_IP=$3; export SB_SUBSCRIPTION_IP; fi
                setup_ip_subscriptions || err '订阅未能启用。请检查公网 IP、证书验证端口和服务日志；Tsubasa-only 可指定：sb-manager subscription setup <公网IPv4>。'
                ;;
            update) subscription_update ;;
            rotate) rotate_subscription_address confirmed; return $? ;;
        esac
        if [ -s "$STATE_FILE" ]; then show_nodes with-subscriptions
        else tsubasa_show_ip_subscription_link; fi
        return 0
    fi
    if [ "${1:-}" = warp ] || [ "${1:-}" = domain ] || [ "${1:-}" = cf ]; then
        [ -s "$STATE_FILE" ] || err '请先完成 sing-box 首次安装，再使用 WARP 或域名分流命令。'
        manager_state_is_valid || err 'manager.json 格式损坏；为保护现有凭据，已停止操作。'
        load_state
        derive_runtime_needs
        if [ -f /etc/alpine-release ]; then OS_FAMILY=alpine
        elif [ -f /etc/debian_version ]; then OS_FAMILY=debian
        else err '仅支持 Debian 和 Alpine Linux。'; fi
        detect_service_manager || err '未检测到正在运行的 systemd 或可用的 OpenRC 服务管理器。'
        SB_BIN="$(resolve_sing_box_binary 2>/dev/null || printf /usr/bin/sing-box)"
        case "${1:-}" in
            warp) shift; warp_command "$@" ;;
            domain) shift; domain_suffix_command "$@" ;;
            cf) shift; cf_command "$@" ;;
        esac
        return 0
    fi
    if [ -z "${1:-}" ] && [ -s "$TSUBASA_CONFIG" ] && [ ! -s "$STATE_FILE" ]; then
        tsubasa_menu
        return 0
    fi
    guard_existing_manager_install
    if [ -e "$STATE_FILE" ] || [ -L "$STATE_FILE" ]; then
        if ! manager_state_is_valid; then
            backup_existing_install
            err "检测到现有 manager.json 为空或格式损坏。原数据已备份；为避免丢失节点凭据，未自动重置。请先检查备份后再决定如何恢复。"
        fi
        load_state
        derive_runtime_needs
        if [ -f /etc/alpine-release ]; then OS_FAMILY=alpine
        elif [ -f /etc/debian_version ]; then OS_FAMILY=debian
        else err '仅支持 Debian 和 Alpine Linux。'; fi
        detect_service_manager || err '未检测到正在运行的 systemd 或可用的 OpenRC 服务管理器。'
        SB_BIN="$(resolve_sing_box_binary 2>/dev/null || printf /usr/bin/sing-box)"
        case "${1:-}" in
            install|--install)
                [ "$#" -eq 1 ] || err '用法：sb-manager install'
                run_manager_install overlay_install
                ;;
            add|add-node|add-nodes) shift; add_missing_protocols "$@" ;;
            remove-nodes) shift; remove_protocol "$@" ;;
            regenerate-nodes) [ "$#" -eq 1 ] || err '用法：sb-manager nodes regenerate'; regenerate_installed_nodes ;;
            refresh-argo-nodes) [ "$#" -eq 1 ] || err '用法：sb-manager nodes refresh'; refresh_argo_nodes ;;
            check-installed-nodes) [ "$#" -eq 1 ] || err '用法：sb-manager nodes check'; check_installed_nodes ;;
            '') if is_downloaded_manager; then run_manager_install overlay_install; else menu; fi ;;
            *) err "未知管理器命令：$1" ;;
        esac
    else
        case "${1:-}" in
            add|add-node|add-nodes|remove-nodes|regenerate-nodes|refresh-argo-nodes|check-installed-nodes) err '请先完成 sing-box 首次安装。' ;;
            install|--install)
                [ "$#" -eq 1 ] || err '用法：sb-manager install'
                run_manager_install install_wizard
                ;;
            '') run_manager_install install_wizard ;;
            *) err "未知管理器命令：$1" ;;
        esac
    fi
}

main "$@"
