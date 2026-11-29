#!/bin/sh
# Update only the Jiedian manager Shell file and safely rebuild WARP split routing.
# Existing sing-box protocol credentials and ports are not rewritten.
set -eu
umask 077

EXPECTED_SHA256='1a2b22b19c6ab230023b324b8938bb4189da0ed974db1ec29ca18c096b6e7695'
RAW_URL='https://raw.githubusercontent.com/mxw1589/jiedian/main/sb-manager-debian-alpine.sh?v=1.5.3-wireproxy-warp-cli-update-20261130'
MANAGER_PATH=/usr/local/sbin/sb-manager
STATE_FILE=/etc/sing-box/warp-routing.json

[ "$(id -u)" -eq 0 ] || {
    echo '请以 root 用户执行：sudo sh update-domain-split-hotfix.sh' >&2
    exit 1
}
command -v jq >/dev/null 2>&1 || {
    echo '缺少 jq；请先安装 jq，再运行更新脚本。' >&2
    exit 1
}
if ! command -v curl >/dev/null 2>&1 && ! command -v wget >/dev/null 2>&1; then
    echo '缺少 curl 或 wget；请先安装其中一个工具。' >&2
    exit 1
fi
if ! command -v sha256sum >/dev/null 2>&1 && ! command -v busybox >/dev/null 2>&1; then
    echo '缺少 SHA-256 校验工具；拒绝安装未校验的脚本。' >&2
    exit 1
fi

WARP_WAS_ENABLED=false
if [ -s "$STATE_FILE" ]; then
    WARP_WAS_ENABLED=$(jq -r '.enabled // false' "$STATE_FILE" 2>/dev/null) || {
        echo 'WARP 状态文件无法读取；为保护现有配置，停止更新。' >&2
        exit 1
    }
fi

# First restore direct routing using the currently installed manager. This
# prevents an old/full-tunnel WARP session from blocking the download below.
if [ -x "$MANAGER_PATH" ]; then
    echo '[1/5] 正在先恢复 VPS 直连网络……'
    "$MANAGER_PATH" warp recover || {
        echo '旧管理器恢复失败；未替换管理器。请检查 sing-box/WARP 状态后重试。' >&2
        exit 1
    }
else
    echo '[1/5] 未发现旧管理器，跳过旧版本恢复。'
fi

TMP=$(mktemp)
MANAGER_TMP="$MANAGER_PATH.new.$$"
STAMP=$(date -u +%Y%m%dT%H%M%SZ)
MANAGER_BACKUP=""
HAD_OLD=0
NEW_INSTALLED=0
UPDATE_OK=0
cleanup() {
    rc=$?
    trap - EXIT
    rm -f "$TMP" "$MANAGER_TMP"
    if [ "$NEW_INSTALLED" -eq 1 ] && [ "$UPDATE_OK" -eq 0 ]; then
        if [ "$HAD_OLD" -eq 1 ] && [ -f "$MANAGER_BACKUP" ]; then
            mv -f "$MANAGER_BACKUP" "$MANAGER_PATH" ||
                echo "警告：旧管理器恢复失败，备份保留在 $MANAGER_BACKUP" >&2
        else
            rm -f "$MANAGER_PATH"
        fi
    elif [ "$HAD_OLD" -eq 1 ] && [ "$NEW_INSTALLED" -eq 0 ]; then
        rm -f "$MANAGER_BACKUP"
    fi
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

echo '[2/5] 正在下载修复版管理器……'
if command -v curl >/dev/null 2>&1; then
    curl -fsSL --retry 3 --retry-delay 2 --connect-timeout 10 --max-time 180 "$RAW_URL" -o "$TMP"
else
    wget -q -T 180 -O "$TMP" "$RAW_URL"
fi
[ -s "$TMP" ] || {
    echo '下载文件为空；未替换管理器。' >&2
    exit 1
}
head -n 1 "$TMP" | grep -qx '#!/bin/sh' || {
    echo '下载内容不是 Shell 脚本；可能是 GitHub 错误页面。' >&2
    exit 1
}

echo '[3/5] 正在校验 SHA-256 和 Shell 语法……'
if command -v sha256sum >/dev/null 2>&1; then
    ACTUAL_SHA256=$(sha256sum "$TMP" | awk '{print $1}')
else
    ACTUAL_SHA256=$(busybox sha256sum "$TMP" | awk '{print $1}')
fi
if [ "$ACTUAL_SHA256" != "$EXPECTED_SHA256" ]; then
    echo '[更新失败] SHA-256 不匹配。' >&2
    echo "网页/ZIP 期望：$EXPECTED_SHA256" >&2
    echo "GitHub 下载实际：$ACTUAL_SHA256" >&2
    echo '请确认已将本 ZIP 中的 sb-manager-debian-alpine.sh 上传到 GitHub main。' >&2
    exit 1
fi
sh -n "$TMP"

echo '[4/5] 正在备份并原子替换管理器……'
if [ -f "$MANAGER_PATH" ]; then
    MANAGER_BACKUP="$MANAGER_PATH.backup.$STAMP"
    cp -p "$MANAGER_PATH" "$MANAGER_BACKUP"
    HAD_OLD=1
fi
install -m 0700 "$TMP" "$MANAGER_TMP"
sh -n "$MANAGER_TMP"
mv -f "$MANAGER_TMP" "$MANAGER_PATH"
NEW_INSTALLED=1

# Ensure the new code also leaves the server on direct routing before trying
# to reconnect WARP. If re-enable fails, the new manager keeps split routing off.
"$MANAGER_PATH" warp recover || {
    echo '新管理器已安装，但 direct 恢复检查失败；尝试保留旧管理器。' >&2
    exit 1
}
UPDATE_OK=1

if [ "$WARP_WAS_ENABLED" = true ]; then
    echo '[5/5] 检测到更新前 WARP 分流已启用，正在用修复后的规则重新连接……'
    if "$MANAGER_PATH" warp enable; then
        echo '修复版已安装，原域名后缀已保留，WARP 分流重新启用成功。'
    else
        echo '修复版已安装，但 WARP 重新启用失败。分流保持关闭，VPS 使用 direct。' >&2
        echo '可检查：sb-manager warp status；修复网络后再执行：sb-manager warp enable' >&2
        exit 1
    fi
else
    echo '[5/5] 更新前 WARP 分流未启用；保持关闭状态，不改变现有域名后缀。'
fi

echo "旧管理器备份：${MANAGER_BACKUP:-无}"
echo '协议端口、UUID、密码、证书及 manager.json 未由本脚本重建。'
