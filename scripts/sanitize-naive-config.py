#!/usr/bin/env python3
"""Remove unsupported legacy `insecure` keys from sing-box Naive outbounds.

This is an offline client-profile helper. It does not change certificate
verification settings, non-Naive outbounds, subscriptions, or server files.
"""

from __future__ import annotations

import argparse
import json
import os
from pathlib import Path
import stat
import tempfile
from typing import Any


def sanitize(value: Any, counts: dict[str, int]) -> Any:
    if isinstance(value, list):
        return [sanitize(item, counts) for item in value]
    if not isinstance(value, dict):
        return value

    result = {key: sanitize(item, counts) for key, item in value.items()}
    if result.get("type") == "naive":
        counts["naive_outbounds"] += 1
        if "insecure" in result:
            del result["insecure"]
            counts["removed_outbound"] += 1
        tls = result.get("tls")
        if isinstance(tls, dict) and "insecure" in tls:
            tls.pop("insecure", None)
            counts["removed_tls"] += 1
    return result


def write_private_json(destination: Path, data: Any, force: bool) -> None:
    destination = destination.expanduser()
    parent = destination.parent
    if not parent.is_dir():
        raise FileNotFoundError(f"输出目录不存在：{parent}")
    if destination.exists() and not force:
        raise FileExistsError(f"输出文件已存在；如需覆盖请添加 --force：{destination}")

    fd, temporary_name = tempfile.mkstemp(prefix=f".{destination.name}.", suffix=".tmp", dir=parent)
    temporary = Path(temporary_name)
    try:
        if os.name == "posix" and hasattr(os, "fchmod"):
            os.fchmod(fd, stat.S_IRUSR | stat.S_IWUSR)
        with os.fdopen(fd, "w", encoding="utf-8", newline="\n") as stream:
            json.dump(data, stream, ensure_ascii=False, indent=2)
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        if destination.exists() and not force:
            raise FileExistsError(f"输出文件已存在；如需覆盖请添加 --force：{destination}")
        os.replace(temporary, destination)
        if os.name == "posix":
            os.chmod(destination, stat.S_IRUSR | stat.S_IWUSR)
    finally:
        temporary.unlink(missing_ok=True)


def main() -> int:
    parser = argparse.ArgumentParser(
        description="只清理 sing-box NaiveProxy outbound 中不受支持的 insecure 字段；保持证书验证开启。"
    )
    parser.add_argument("input", type=Path, help="从 Karing 导出的 sing-box JSON 配置")
    parser.add_argument("output", nargs="?", type=Path, help="输出文件；默认在原文件名后添加 .sanitized")
    parser.add_argument("--force", action="store_true", help="允许覆盖已存在的输出文件（不会覆盖输入文件）")
    args = parser.parse_args()

    source = args.input.expanduser()
    if not source.is_file():
        parser.error(f"输入文件不存在：{source}")
    destination = args.output.expanduser() if args.output else source.with_name(f"{source.stem}.sanitized{source.suffix}")
    try:
        if source.resolve() == destination.resolve():
            parser.error("输入和输出必须是不同文件；原始配置不会被原地覆盖。")
        original = json.loads(source.read_text(encoding="utf-8"))
        counts = {"naive_outbounds": 0, "removed_outbound": 0, "removed_tls": 0}
        cleaned = sanitize(original, counts)
        if not isinstance(cleaned, dict):
            parser.error("sing-box 配置顶层必须是 JSON object。")
        write_private_json(destination, cleaned, args.force)
    except (OSError, UnicodeError, json.JSONDecodeError, TypeError, ValueError) as error:
        parser.error(str(error))

    print(f"Naive outbound 数量：{counts['naive_outbounds']}")
    print(f"删除 outbound.insecure：{counts['removed_outbound']}")
    print(f"删除 tls.insecure：{counts['removed_tls']}")
    print(f"输出文件：{destination}")
    print("证书验证保持开启；非 Naive outbound 未修改。")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
