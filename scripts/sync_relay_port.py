#!/usr/bin/env python3
"""Safely synchronize a Jiedian multi-network relay WireGuard listen port."""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path

BASE = Path("/etc/jiedian-network")
STATE = BASE / "multi.json"
WG_DIR = Path("/etc/wireguard")
BACKUPS = Path("/var/backups/jiedian-network")


def fail(message):
    raise SystemExit(f"[错误] {message}")


def main():
    if os.geteuid() != 0:
        fail("请使用 root 运行。")
    if len(sys.argv) != 3:
        fail(f"用法：python3 {Path(sys.argv[0]).name} <中转Profile名称> <UDP端口>")
    name, raw_port = sys.argv[1:]
    if not re.fullmatch(r"[a-z][a-z0-9-]{0,9}", name):
        fail("Profile 名称格式无效。")
    try:
        port = int(raw_port)
    except ValueError:
        fail("端口必须是数字。")
    if not 1 <= port <= 65535:
        fail("端口范围必须是 1-65535。")
    if not STATE.is_file():
        fail(f"未找到状态文件：{STATE}")
    data = json.loads(STATE.read_text(encoding="utf-8"))
    profile = data.get("profiles", {}).get(name)
    if not profile or profile.get("role") != "relay":
        fail(f"找不到中转 Profile：{name}")
    for other_name, other in data.get("profiles", {}).items():
        if other_name != name and other.get("role") == "relay" and int(other.get("listen_port", 0)) == port:
            fail(f"端口已被中转 Profile {other_name} 使用。")
    dev = profile.get("iface") or f"jd-{name}"
    conf = WG_DIR / f"{dev}.conf"
    keyfile = WG_DIR / f"{dev}.key"
    if not conf.is_file() or not keyfile.is_file():
        fail(f"缺少 {conf} 或对应私钥文件；未修改任何内容。")
    old_port = int(profile.get("listen_port", 0))
    if old_port == port:
        print(f"[完成] Profile {name} 的管理记录已是 UDP/{port}。")
    stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    backup_dir = BACKUPS / f"{stamp}-sync-port-{name}"
    backup_dir.mkdir(parents=True, mode=0o700)
    shutil.copy2(STATE, backup_dir / "multi.json")
    shutil.copy2(conf, backup_dir / conf.name)

    old_state = STATE.read_bytes()
    old_conf = conf.read_bytes()
    try:
        profile["listen_port"] = port
        fd, tmp_name = tempfile.mkstemp(prefix=".multi-port-", dir=BASE)
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            json.dump(data, stream, ensure_ascii=False, indent=2)
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
        os.chmod(tmp_name, 0o600)
        os.replace(tmp_name, STATE)

        lines = conf.read_text(encoding="utf-8").splitlines()
        found = False
        updated = []
        for line in lines:
            if line.strip().lower().startswith("listenport"):
                updated.append(f"ListenPort = {port}")
                found = True
            else:
                updated.append(line)
        if not found:
            updated.insert(2, f"ListenPort = {port}")
        conf.write_text("\n".join(updated) + "\n", encoding="utf-8")
        os.chmod(conf, 0o600)

        check = subprocess.run(["wg", "show", dev], text=True, capture_output=True)
        if check.returncode == 0:
            subprocess.run(["wg", "set", dev, "listen-port", str(port)], check=True)
            verify = subprocess.run(["wg", "show", dev, "listen-port"], text=True, capture_output=True, check=True)
            if verify.stdout.strip() != str(port):
                raise RuntimeError("WireGuard 运行端口校验不一致。")
        print(f"[完成] {name} 已同步：multi.json + {conf} + 运行接口（若已启动） -> UDP/{port}")
        print(f"[备份] {backup_dir}")
    except Exception as exc:
        STATE.write_bytes(old_state)
        conf.write_bytes(old_conf)
        os.chmod(STATE, 0o600)
        os.chmod(conf, 0o600)
        if old_port and subprocess.run(["wg", "show", dev], capture_output=True).returncode == 0:
            subprocess.run(["wg", "set", dev, "listen-port", str(old_port)], check=False)
        fail(f"同步失败，已回滚文件；原因：{exc}")


if __name__ == "__main__":
    main()
