#!/usr/bin/env python3
"""Regression guard for acme.sh 3.1.8+ ECDSA P-384 compatibility."""
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
source = (ROOT / "sb-manager-debian-alpine.sh").read_text(encoding="utf-8")
assert "# PROJECT_VERSION=1.5.41" in source
assert "ACME_EC384_KEY_POLICY=1" in source
assert "--keylength ec-256" not in source
assert source.count("--keylength ec-384") == 3

# Pin each issuance path, not merely the presence of one correct flag.
for fn, next_fn in [
    ("issue_cloudflare_cert", "http01_failure_hint"),
    ("issue_http_cert", "check_cert_pair"),
]:
    start = source.index(f"{fn}() {{")
    end = source.index(f"{next_fn}() {{", start)
    body = source[start:end]
    assert "--keylength ec-384" in body, f"{fn} must request ECDSA P-384"

# The subscription IP certificate path also uses the supported curve.
assert re.search(r"--keylength ec-384 -d \"\$subscription_ip\"", source)
print("PASS: all ACME certificate issuance paths use ECDSA P-384 (acme.sh 3.1.8+)")
