#!/usr/bin/env python3
"""Static and shell-syntax checks for the update-only domain split hotfix helper."""
from pathlib import Path
import re
import subprocess

ROOT = Path(__file__).resolve().parents[1]
updater = ROOT / "scripts" / "update-domain-split-hotfix.sh"
text = updater.read_text(encoding="utf-8")
pin = re.search(r"EXPECTED_SHA256='([0-9a-f]{64})'", text)
assert pin and pin.group(1) == "101384834ef9a9583c9b6014fee028d6ca4e9e883b5fb968e213b4ca7be1594c"
raw = re.search(r"RAW_URL='([^']+)'", text)
assert raw and raw.group(1) == (
    "https://raw.githubusercontent.com/mxw1589/jiedian/"
    "bd8d4f0500fb8c2ebd72acc0fc100422476655c0/sb-manager-debian-alpine.sh"
)
assert "warp recover" in text
assert text.index('"$MANAGER_PATH" warp recover') < text.index("curl -fsSL")
assert "WARP_WAS_ENABLED" in text
assert '"$MANAGER_PATH" warp enable' in text
assert "install -m 0700" in text and 'mv -f "$MANAGER_TMP" "$MANAGER_PATH"' in text
assert "warp-routing.json" in text
assert "不修改" in text or "not rewritten" in text
subprocess.run(["sh", "-n", str(updater)], check=True)
print("PASS: update helper syntax, pinned SHA-256, direct recovery before download, atomic manager replacement, and conditional WARP re-enable")
