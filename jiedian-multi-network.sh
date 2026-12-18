#!/bin/sh
set -eu
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PY="$SCRIPT_DIR/jiedian-multi-network.py"
[ -s "$PY" ] || { echo '[错误] 缺少 jiedian-multi-network.py' >&2; exit 1; }
exec python3 "$PY" "${@:-menu}"
