#!/bin/sh
# Safely install the 1.5.3 manager-lock hotfix after any current manager exits.
set -eu
umask 077

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
SOURCE="$ROOT/sb-manager-debian-alpine.sh"
TARGET=/usr/local/sbin/sb-manager
LOCK_DIR=/run/lock/sb-manager.lock

[ "$(id -u)" -eq 0 ] || {
    echo '请以 root 用户执行此脚本。' >&2
    exit 1
}
[ -s "$SOURCE" ] || {
    echo "缺少管理器源文件：$SOURCE" >&2
    exit 1
}
sh -n "$SOURCE" || {
    echo '管理器 Shell 语法检查失败；未修改已安装版本。' >&2
    exit 1
}

if [ -d "$LOCK_DIR" ]; then
    PID=$(cat "$LOCK_DIR/pid" 2>/dev/null || true)
    case "$PID" in
        ''|*[!0-9]*) ;;
        *)
            if kill -0 "$PID" 2>/dev/null; then
                CMDLINE=''
                if [ -r "/proc/$PID/cmdline" ]; then
                    CMDLINE=$(tr '\000' ' ' < "/proc/$PID/cmdline" 2>/dev/null || true)
                fi
                case "$CMDLINE" in
                    *sb-manager*|*sb-manager-debian-alpine.sh*)
                        echo "检测到管理器仍在运行，PID=$PID。为避免替换正在执行的程序，停止更新。" >&2
                        echo "先查看安装日志和 .exit 状态文件，待任务结束后重新运行本脚本。" >&2
                        exit 2
                        ;;
                esac
            fi
            ;;
    esac
fi

STAMP=$(date -u +%Y%m%dT%H%M%SZ)
BACKUP="$TARGET.backup.$STAMP"
TMP="$TARGET.new.$$"
cleanup() { rm -f "$TMP"; }
trap cleanup EXIT HUP INT TERM
install -d -m 0755 /usr/local/sbin
if [ -f "$TARGET" ]; then
    cp -p "$TARGET" "$BACKUP"
    echo "旧管理器备份：$BACKUP"
fi
install -m 0700 "$SOURCE" "$TMP"
sh -n "$TMP"
mv -f "$TMP" "$TARGET"
trap - EXIT HUP INT TERM

# Read-only command does not acquire the manager write lock.
"$TARGET" lock-status
printf '\n管理器锁热修复版已安装。原有 sing-box 配置和节点数据未被此脚本修改。\n'
