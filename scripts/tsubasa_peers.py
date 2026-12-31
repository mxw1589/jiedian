#!/usr/bin/env python3
"""Manage per-device Tsubasa peer credentials and Yamabiko share links.

Only the small TOML subset written by this tool is accepted. This keeps the
manager independent of third-party TOML packages on Debian and Alpine.
"""
from __future__ import annotations
import argparse
import ipaddress
import os
from pathlib import Path
import re
import secrets
import sys
import tempfile

NAME_RE = re.compile(r"^[A-Za-z0-9_-]{1,32}$")
DOMAIN_RE = re.compile(r"^(?=.{1,253}$)(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}$")
SECTION_RE = re.compile(r"^\[([A-Za-z0-9_-]{1,32})\]$")
PASSWORD_RE = re.compile(r'^password\s*=\s*"([0-9a-f]{32,128})"\s*$')
IPS_RE = re.compile(r'^ips\s*=\s*\[\s*"((?:\d{1,3}\.){3}\d{1,3})"\s*\]\s*$')


def network_value(value: str) -> ipaddress.IPv4Network:
    try:
        net = ipaddress.ip_network(value, strict=True)
    except ValueError as exc:
        raise ValueError(f"invalid network: {exc}") from exc
    rfc1918 = (ipaddress.ip_network("10.0.0.0/8"), ipaddress.ip_network("172.16.0.0/12"), ipaddress.ip_network("192.168.0.0/16"))
    if not isinstance(net, ipaddress.IPv4Network) or not any(net.subnet_of(block) for block in rfc1918) or not 16 <= net.prefixlen <= 30:
        raise ValueError("network must be an RFC1918 private IPv4 CIDR between /16 and /30")
    return net


def validate_host(host: str) -> str:
    host = host.strip()
    try:
        ip = ipaddress.ip_address(host)
        if not isinstance(ip, ipaddress.IPv4Address) or not ip.is_global:
            raise ValueError("Tsubasa share links require a public IPv4 address or DNS hostname")
        return str(ip)
    except ValueError as exc:
        if "require an IPv4" in str(exc):
            raise
    if not DOMAIN_RE.fullmatch(host):
        raise ValueError("host must be a public IPv4 address or DNS hostname")
    return host.lower()


def read_peers(path: Path):
    peers = []
    current = None
    if not path.exists():
        return peers
    for lineno, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        match = SECTION_RE.fullmatch(line)
        if match:
            if current is not None:
                if not current.get("password") or not current.get("ip"):
                    raise ValueError(f"incomplete peer section before line {lineno}")
                peers.append(current)
            current = {"name": match.group(1)}
            continue
        if current is None:
            raise ValueError(f"unexpected content at line {lineno}")
        pm = PASSWORD_RE.fullmatch(line)
        im = IPS_RE.fullmatch(line)
        if pm:
            current["password"] = pm.group(1)
        elif im:
            ip = ipaddress.ip_address(im.group(1))
            if not isinstance(ip, ipaddress.IPv4Address):
                raise ValueError(f"invalid peer IPv4 at line {lineno}")
            current["ip"] = str(ip)
        else:
            raise ValueError(f"unsupported TOML entry at line {lineno}: {line}")
    if current is not None:
        if not current.get("password") or not current.get("ip"):
            raise ValueError("incomplete final peer section")
        peers.append(current)
    names = [p["name"] for p in peers]
    ips = [p["ip"] for p in peers]
    if len(names) != len(set(names)) or len(ips) != len(set(ips)):
        raise ValueError("duplicate peer name or IP in peers file")
    return peers


def write_peers(path: Path, peers):
    path.parent.mkdir(parents=True, exist_ok=True)
    lines = ["# Managed by Jiedian Manager. Keep this file root-only (0600).", ""]
    for peer in peers:
        lines.extend((f'[{peer["name"]}]', f'password = "{peer["password"]}"', f'ips = ["{peer["ip"]}"]', ""))
    fd, temp_name = tempfile.mkstemp(prefix=path.name + ".", suffix=".tmp", dir=str(path.parent))
    try:
        os.fchmod(fd, 0o600)
        with os.fdopen(fd, "w", encoding="utf-8") as stream:
            stream.write("\n".join(lines))
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temp_name, path)
        os.chmod(path, 0o600)
    except Exception:
        try:
            os.unlink(temp_name)
        except OSError:
            pass
        raise


def check_peers_network(peers, net):
    for peer in peers:
        ip = ipaddress.ip_address(peer["ip"])
        if ip not in net or ip in (net.network_address, net.network_address + 1, net.broadcast_address):
            raise ValueError(f"peer {peer['name']} address {ip} is outside the usable client range of {net}; remove devices before changing the subnet")


def server_address(net):
    return f"{net.network_address + 1}/{net.prefixlen}"


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("action", choices=("add", "remove", "list", "server-address", "validate", "profile"))
    parser.add_argument("--file", required=True)
    parser.add_argument("--network", required=True)
    parser.add_argument("--host", default="")
    parser.add_argument("--port", type=int, default=15300)
    parser.add_argument("--name", default="")
    parser.add_argument("--transport", choices=("udp", "faketcp-auto"), default="udp")
    args = parser.parse_args()
    path = Path(args.file)
    net = network_value(args.network)
    peers = read_peers(path)
    check_peers_network(peers, net)
    if args.action == "server-address":
        print(server_address(net))
        return 0
    if args.action == "validate":
        if args.host:
            validate_host(args.host)
        if not 1024 <= args.port <= 65535:
            raise ValueError("port must be 1024-65535")
        print(f"OK: {len(peers)} peer(s), server address {server_address(net)}")
        return 0
    host = validate_host(args.host)
    if not 1024 <= args.port <= 65535:
        raise ValueError("port must be 1024-65535")
    if args.action == "profile":
        if not NAME_RE.fullmatch(args.name):
            raise ValueError("invalid device name")
        peer = next((item for item in peers if item["name"] == args.name), None)
        if peer is None:
            raise ValueError(f"device not found: {args.name}")
        # Emit a complete, conservative Yamabiko adapter profile. The profile
        # keeps every country on the tunnel, enables matching FEC and TLS-prefix
        # obfuscation, and uses four paths. UDP is the portable default;
        # faketcp-auto is an explicit opt-in for networks that impair UDP.
        client_cidr = f"{peer['ip']}/{net.prefixlen}"
        print("# Generated by Jiedian Manager. This file contains a device secret.")
        print("# Keep it private; revoke this device if the file or password leaks.")
        print(f'password = "{peer["password"]}"')
        print(f'exits = ["{args.name}={host}:{args.port}"]')
        print(f'active = "{args.name}"')
        print(f'tun-addr = "{client_cidr}"')
        print(f'transport = "{args.transport}"')
        print("paths = 4")
        print('tun-mtu = 1380')
        print("reorder = true")
        print('dns = ["1.1.1.1", "8.8.8.8"]')
        print()
        print("[route]")
        print('domestic = "none"')
        print()
        print("[fec]")
        print("enabled = true")
        print()
        print("[obfs]")
        print("enabled = true")
        print('prefix = "tls"')
        return 0
    if not 1024 <= args.port <= 65535:
        raise ValueError("port must be 1024-65535")
    if args.action == "add":
        if not NAME_RE.fullmatch(args.name):
            raise ValueError("device name must be 1-32 ASCII letters, digits, _ or -")
        if any(p["name"] == args.name for p in peers):
            raise ValueError(f"device already exists: {args.name}")
        if len(peers) >= 64:
            raise ValueError("Tsubasa peers file supports at most 64 devices")
        used = {ipaddress.ip_address(p["ip"]) for p in peers}
        client_ip = next((ipaddress.IPv4Address(int(net.network_address) + offset)
                          for offset in range(2, net.num_addresses - 1)
                          if ipaddress.IPv4Address(int(net.network_address) + offset) not in used), None)
        if client_ip is None:
            raise ValueError("no free client address remains in the Tsubasa subnet")
        peer = {"name": args.name, "password": secrets.token_hex(32), "ip": str(client_ip)}
        peers.append(peer)
        write_peers(path, peers)
        print(f"Added device {peer['name']} with tunnel IP {peer['ip']}")
        return 0
    if args.action == "remove":
        if not NAME_RE.fullmatch(args.name):
            raise ValueError("invalid device name")
        kept = [p for p in peers if p["name"] != args.name]
        if len(kept) == len(peers):
            raise ValueError(f"device not found: {args.name}")
        write_peers(path, kept)
        print(f"Removed device {args.name}; its credential is no longer accepted after server reload.")
        return 0
    for peer in peers:
        print(f"{peer['name']}\t{peer['ip']}")
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (ValueError, OSError) as exc:
        print(f"tsubasa peers: {exc}", file=sys.stderr)
        raise SystemExit(2)
