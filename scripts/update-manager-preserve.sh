#!/bin/sh
# Install the manager/helper shipped in this ZIP without re-running the
# protocol installer or rewriting /etc/sing-box/manager.json / config.json.
set -eu
umask 077

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" 2>/dev/null && pwd)
ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/.." 2>/dev/null && pwd)
MANAGER_SOURCE="$ROOT/sb-manager-debian-alpine.sh"
SUBSCRIPTION_SOURCE="$ROOT/scripts/sb-subscription.py"
RELEASE_FILE="$ROOT/release.json"
MANAGER_STATE=/etc/sing-box/manager.json
SUBSCRIPTION_STATE=/etc/sing-box/subscription.json
SUBSCRIPTION_TARGET=/usr/local/sbin/sb-subscription

CHECK_ONLY=0
SKIP_SUBSCRIPTION=0
REPAIR_WARP=0
for option in "$@"; do
    case "$option" in
        --check) CHECK_ONLY=1 ;;
        --skip-subscription) SKIP_SUBSCRIPTION=1 ;;
        --repair-warp) REPAIR_WARP=1 ;;
        *) echo "用法：sh scripts/update-manager-preserve.sh [--check] [--skip-subscription] [--repair-warp]" >&2; exit 2 ;;
    esac
done

fail() { echo "[更新失败] $1" >&2; exit 1; }

[ -s "$MANAGER_SOURCE" ] || fail 'ZIP 中缺少 sb-manager-debian-alpine.sh。'
[ -s "$SUBSCRIPTION_SOURCE" ] || fail 'ZIP 中缺少 scripts/sb-subscription.py。'
[ -s "$RELEASE_FILE" ] || fail 'ZIP 中缺少 release.json。'
command -v python3 >/dev/null 2>&1 || fail '缺少 Python 3。'
command -v sh >/dev/null 2>&1 || fail '缺少 POSIX sh。'

set -- $(python3 - "$RELEASE_FILE" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as f:
    data = json.load(f)
version = data.get("version", "")
digest = data.get("sha256", "")
if not isinstance(version, str) or not isinstance(digest, str):
    raise SystemExit("release.json 字段无效")
if len(digest) != 64 or any(c not in "0123456789abcdef" for c in digest):
    raise SystemExit("release.json SHA-256 无效")
print(version, digest)
PY
) || fail '无法解析 release.json。'
RELEASE_VERSION=$1
EXPECTED_MANAGER_SHA=$2

ACTUAL_MANAGER_SHA=$(python3 - "$MANAGER_SOURCE" <<'PY'
import hashlib, sys
h = hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest()
print(h)
PY
) || fail '无法计算管理器 SHA-256。'
[ "$ACTUAL_MANAGER_SHA" = "$EXPECTED_MANAGER_SHA" ] || fail '管理器 SHA-256 与 release.json 不一致。'

SOURCE_VERSION=$(sed -n 's/^# PROJECT_VERSION=//p' "$MANAGER_SOURCE" | head -n 1)
[ "$SOURCE_VERSION" = "$RELEASE_VERSION" ] || fail 'release.json 与管理器脚本版本不一致。'
sh -n "$MANAGER_SOURCE" || fail '管理器 Shell 语法检查失败。'
python3 - "$SUBSCRIPTION_SOURCE" <<'PY' || fail '订阅程序 Python 语法检查失败。'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
compile(p.read_text(encoding="utf-8"), str(p), "exec")
PY

EXPECTED_SUBSCRIPTION_SHA=$(sed -n "s/^SUBSCRIPTION_SHA256='\([0-9a-f]*\)'$/\1/p" "$MANAGER_SOURCE" | head -n 1)
[ "${#EXPECTED_SUBSCRIPTION_SHA}" -eq 64 ] || fail '管理器中订阅程序 SHA-256 无效。'
ACTUAL_SUBSCRIPTION_SHA=$(python3 - "$SUBSCRIPTION_SOURCE" <<'PY'
import hashlib, sys
print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())
PY
) || fail '无法计算订阅程序 SHA-256。'
[ "$ACTUAL_SUBSCRIPTION_SHA" = "$EXPECTED_SUBSCRIPTION_SHA" ] || fail '订阅程序 SHA-256 与管理器要求不一致。'
grep -Fq 'RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX AF_NETLINK' "$MANAGER_SOURCE" || fail '管理器缺少 AF_NETLINK 服务配置。'
grep -Fq 'ACME_EC384_KEY_POLICY=1' "$MANAGER_SOURCE" || fail '管理器缺少 ACME ECDSA P-384 兼容策略。'
grep -Fq 'def sanitize_naive_outbound(node):' "$SUBSCRIPTION_SOURCE" || fail '订阅程序缺少 Naive insecure 兼容清理。'

if [ "$CHECK_ONLY" -eq 1 ]; then
    echo "[检查通过] Jiedian Manager $RELEASE_VERSION"
    echo "管理器 SHA-256：$ACTUAL_MANAGER_SHA"
    echo "订阅程序 SHA-256：$ACTUAL_SUBSCRIPTION_SHA"
    echo '检查模式未修改系统。'
    exit 0
fi

[ "$(id -u)" -eq 0 ] || fail '请以 root 用户执行。'
[ -s "$MANAGER_STATE" ] || fail '未找到 /etc/sing-box/manager.json；本脚本只用于已有安装的原地升级，不用于首次安装。'

MANAGER_COMMAND=$(command -v sb-manager 2>/dev/null || true)
case "$MANAGER_COMMAND" in
    /*|*/*) MANAGER_TARGET=$(readlink -f "$MANAGER_COMMAND" 2>/dev/null || printf '%s\n' "$MANAGER_COMMAND") ;;
    *) MANAGER_TARGET=/usr/local/sbin/sb-manager ;;
esac
[ -f "$MANAGER_TARGET" ] || fail "找不到现有管理器：$MANAGER_TARGET"
CURRENT_VERSION=$(sed -n 's/^# PROJECT_VERSION=//p' "$MANAGER_TARGET" | head -n 1)
[ -n "$CURRENT_VERSION" ] || fail '无法识别当前管理器版本；拒绝覆盖未知文件。'

python3 - "$CURRENT_VERSION" "$RELEASE_VERSION" <<'PY' || fail '当前版本高于 ZIP 版本；拒绝降级。'
import re, sys
pattern = re.compile(r"^\d+\.\d+\.\d+$")
if not all(pattern.fullmatch(v) for v in sys.argv[1:]):
    raise SystemExit(1)
current = tuple(map(int, sys.argv[1].split(".")))
release = tuple(map(int, sys.argv[2].split(".")))
if release < current:
    raise SystemExit(1)
PY

STAMP=$(date -u +%Y%m%dT%H%M%SZ)
MANAGER_BACKUP="$MANAGER_TARGET.backup.$STAMP"
MANAGER_STAGE=$(mktemp "${MANAGER_TARGET}.new.XXXXXX") || fail '无法创建管理器临时文件。'
MANAGER_REPLACED=0
UPDATE_COMMITTED=0
SUBSCRIPTION_BACKUP=
cleanup() {
    rc=$?
    trap - EXIT HUP INT TERM
    rm -f "$MANAGER_STAGE"
    if [ "$MANAGER_REPLACED" -eq 1 ] && [ "$UPDATE_COMMITTED" -eq 0 ]; then
        rollback_stage=$(mktemp "${MANAGER_TARGET}.rollback.XXXXXX") || {
            echo "[严重警告] 管理器回滚临时文件创建失败；备份保留：$MANAGER_BACKUP" >&2
            exit "$rc"
        }
        if cp -p "$MANAGER_BACKUP" "$rollback_stage" && mv -f "$rollback_stage" "$MANAGER_TARGET"; then
            echo "[回滚] 已恢复旧管理器；备份保留：$MANAGER_BACKUP" >&2
        else
            rm -f "$rollback_stage"
            echo "[严重警告] 管理器回滚失败；请手动恢复：$MANAGER_BACKUP" >&2
        fi
    fi
    exit "$rc"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

cp -p "$MANAGER_TARGET" "$MANAGER_BACKUP" || fail '无法备份现有管理器。'
install -m 0700 "$MANAGER_SOURCE" "$MANAGER_STAGE" || fail '无法准备新管理器。'
sh -n "$MANAGER_STAGE" || fail '临时管理器语法检查失败。'
mv -f "$MANAGER_STAGE" "$MANAGER_TARGET" || fail '无法原子替换管理器。'
MANAGER_REPLACED=1

echo "[更新成功] 管理器：$CURRENT_VERSION -> $RELEASE_VERSION"
echo "旧管理器备份：$MANAGER_BACKUP"
echo '未运行 install-web-config；manager.json、config.json、协议端口、UUID、密码和证书不会被本脚本重建。'

if [ -s "$SUBSCRIPTION_STATE" ] && [ "$SKIP_SUBSCRIPTION" -eq 0 ]; then
    echo '[订阅更新] 检测到现有 HTTPS 订阅服务，使用 ZIP 内的本地 helper 更新并执行健康检查……'
    if [ -f "$SUBSCRIPTION_TARGET" ]; then
        SUBSCRIPTION_BACKUP="$SUBSCRIPTION_TARGET.backup.$STAMP"
        cp -p "$SUBSCRIPTION_TARGET" "$SUBSCRIPTION_BACKUP" || fail '无法备份旧订阅程序。'
    fi
    python3 "$SUBSCRIPTION_SOURCE" install --quiet || fail '订阅 helper 更新/健康检查失败；管理器将回滚，订阅程序保留独立备份。'
    [ -z "$SUBSCRIPTION_BACKUP" ] || echo "旧订阅程序备份：$SUBSCRIPTION_BACKUP"
else
    echo '[订阅更新] 未检测到订阅服务或已指定 --skip-subscription；跳过。'
fi

# Commit the manager/helper update before optional WARP repair. A failed WARP
# health check must not roll back the fixed manager; the manager itself uses
# fail-safe Direct routing when an enabled WARP route cannot be recovered.
UPDATE_COMMITTED=1

if [ "$REPAIR_WARP" -eq 1 ]; then
    # Call repair only when this is already a complete WGCF/WireProxy install.
    # warp repair intentionally falls back to installation/registration when
    # prerequisites are missing; the preserve updater must never trigger that.
    if [ -x /usr/local/bin/wireproxy ] && [ -x /usr/local/bin/wgcf ] &&
       [ -s /etc/sing-box/warp-wireproxy/wgcf-account.toml ] &&
       [ -s /etc/sing-box/warp-wireproxy/wgcf-profile.conf ] &&
       [ -f /etc/systemd/system/sing-box-warp-wireproxy.service ]; then
        echo '[WARP 修复] 检测到现有 WireProxy/WGCF，正在重建服务并运行真实健康检查……'
        "$MANAGER_TARGET" warp repair || {
            echo '[警告] 管理器已升级，但 WARP 修复未通过。若原域名分流已启用，管理器会尝试 fail-safe Direct。' >&2
            echo '请检查：journalctl -u sing-box-warp-wireproxy.service -n 100 --no-pager' >&2
            exit 1
        }
    else
        echo '[WARP 修复] 未检测到完整的现有 WireProxy/WGCF 安装；没有触发首次注册或新安装。'
    fi
else
    echo '如需修复现有 WARP 后端，请在确认当前 VPS 网络可用后执行：sb-manager warp repair'
fi

echo '原地升级完成。建议随后执行：sb-manager warp diagnose gemini.google.com'
