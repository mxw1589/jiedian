#!/usr/bin/env python3
"""Offline tests for the Karing/sing-box Naive legacy-field sanitizer."""
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = ROOT / "scripts/sanitize-naive-config.py"

with tempfile.TemporaryDirectory(prefix="jiedian-naive-sanitize-") as td:
    root = Path(td)
    source = root / "karing-export.json"
    output = root / "karing-export.sanitized.json"
    original = {
        "outbounds": [
            {
                "type": "naive",
                "tag": "naive-a",
                "server": "203.0.113.10",
                "insecure": True,
                "tls": {"enabled": True, "server_name": "naive.example.test", "insecure": True},
            },
            {
                "type": "vless",
                "tag": "vless-a",
                "tls": {"enabled": True, "insecure": "leave-this-non-naive-field-alone"},
            },
            {
                "type": "naive",
                "tag": "naive-b",
                "tls": {"enabled": True, "server_name": "other.example.test"},
            },
        ],
        "route": {"final": "proxy"},
        "metadata": {"keep": True},
    }
    source.write_text(json.dumps(original), encoding="utf-8")

    result = subprocess.run(
        [sys.executable, str(SCRIPT), str(source)],
        text=True, capture_output=True, check=True,
    )
    cleaned = json.loads(output.read_text(encoding="utf-8"))
    assert cleaned["route"] == original["route"]
    assert cleaned["metadata"] == original["metadata"]
    naive_a, vless, naive_b = cleaned["outbounds"]
    assert "insecure" not in naive_a
    assert "insecure" not in naive_a["tls"]
    assert vless["tls"]["insecure"] == "leave-this-non-naive-field-alone"
    assert "insecure" not in naive_b["tls"]
    assert source.read_text(encoding="utf-8") == json.dumps(original)
    assert stat.S_IMODE(output.stat().st_mode) == 0o600
    assert "Naive outbound 数量：2" in result.stdout
    assert "删除 outbound.insecure：1" in result.stdout
    assert "删除 tls.insecure：1" in result.stdout

    refused = subprocess.run(
        [sys.executable, str(SCRIPT), str(source), str(output)],
        text=True, capture_output=True,
    )
    assert refused.returncode != 0 and "输出文件已存在" in refused.stderr

    forced = subprocess.run(
        [sys.executable, str(SCRIPT), str(source), str(output), "--force"],
        text=True, capture_output=True, check=True,
    )
    assert json.loads(output.read_text(encoding="utf-8"))["outbounds"][1] == vless

    invalid = root / "invalid.json"
    invalid.write_text("{not-json", encoding="utf-8")
    rejected = subprocess.run(
        [sys.executable, str(SCRIPT), str(invalid)],
        text=True, capture_output=True,
    )
    assert rejected.returncode != 0
    assert not (root / "invalid.sanitized.json").exists()

print("PASS: Naive-only insecure removal, non-Naive preservation, source immutability, private output permissions and safe overwrite guard")
