#!/usr/bin/env python3
"""Static and shell-syntax checks for the update-only domain split hotfix helper."""
from pathlib import Path
import re
import subprocess
import hashlib

ROOT = Path(__file__).resolve().parents[1]
updater = ROOT / "scripts" / "update-domain-split-hotfix.sh"
text = updater.read_text(encoding="utf-8")
pin = re.search(r"EXPECTED_SHA256='([0-9a-f]{64})'", text)
manager_sha = hashlib.sha256((ROOT / "sb-manager-debian-alpine.sh").read_bytes()).hexdigest()
assert pin and pin.group(1) == manager_sha
raw = re.search(r"RAW_URL='([^']+)'", text)
assert raw and raw.group(1) == (
    "https://raw.githubusercontent.com/mxw1589/jiedian/main/"
    "sb-manager-debian-alpine.sh?v=1.5.51-hotfix4"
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
