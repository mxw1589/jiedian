#!/usr/bin/env python3
"""Serve private client subscriptions from sb-manager's installed state."""

import argparse
import base64
from contextlib import contextmanager
from http.client import HTTPException, HTTPResponse
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from ipaddress import ip_address
import json
import os
from pathlib import Path
import re
import secrets
from shutil import which
import socket
import ssl
from stat import S_IMODE
import subprocess
import sys
from tempfile import NamedTemporaryFile
from threading import BoundedSemaphore
from time import monotonic, sleep
from urllib.parse import quote, urlencode, urlsplit


APP_DIR = Path("/etc/sing-box")
SERVICE_CONFIG = APP_DIR / "subscription.json"
SERVICE_NAME = "sb-manager-subscription"
SERVICE_EXEC = Path("/usr/local/sbin/sb-subscription")
SERVICE_FIELDS = ("ip", "port", "public_port", "listen", "state", "token_file", "cert", "key", "tsubasa_host")
QUICK_DIR = Path("/run/cloudflared-sb-tunnel")
TSUBASA_CONFIG = Path("/etc/tsubasa/exit.toml")
TSUBASA_PEERS = Path("/etc/tsubasa/peers.toml")
TSUBASA_META = Path("/etc/tsubasa/manager.json")
TSUBASA_BIN = Path("/usr/local/bin/tsubasa-tun")
TSUBASA_FILENAME = "tsubasa.txt"
TSUBASA_FORMAT = ("Yamabiko / Tsubasa", "text/plain; charset=utf-8")
TSUBASA_DOMAIN_PATTERN = re.compile(r"(?=.{1,253}$)(?:[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?\.)+[A-Za-z]{2,63}")
SS2022_METHOD = "2022-blake3-aes-128-gcm"
TOKEN_PATTERN = re.compile(r"[A-Za-z0-9_-]{43}")
SUB_PATH = re.compile(r"/sub/([A-Za-z0-9_-]{43})/([a-z0-9.\-]+)")
HOST_PATTERN = re.compile(r"[A-Za-z0-9](?:[A-Za-z0-9.-]{0,251}[A-Za-z0-9])?")
UUID_PATTERN = re.compile(r"[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}")

def valid_tuic_uuid(value):
    return isinstance(value, str) and UUID_PATTERN.fullmatch(value) is not None

def numeric_port(value):
    # Older manager.json versions may serialize ports as decimal strings.
    if isinstance(value, bool) or not isinstance(value, (int, str)):
        return None
    if isinstance(value, str) and not re.fullmatch(r"[0-9]{1,5}", value):
        return None
    try:
        port = int(value)
    except (TypeError, ValueError):
        return None
    return port if 1 <= port <= 65535 else None
NO_COMPATIBLE_NODES = "No installed nodes compatible with this client"


def address_ip(host):
    try:
        return ip_address(host)
    except ValueError:
        return None


def uri_host(host):
    return f"[{host}]" if ":" in host else host


def allowed_host(host, ip_mode):
    if not isinstance(host, str) or not host:
        return False
    address = address_ip(host)
    if address is not None:
        return "%" not in host and ip_mode != ("ipv6" if address.version == 4 else "ipv4")
    return HOST_PATTERN.fullmatch(host) is not None


def read_state(path):
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError("manager.json 应为 JSON 对象。")
    return data


def quick_hostname(port):
    try:
        pid = (QUICK_DIR / "quick.pid").read_text(encoding="ascii").strip()
        if not re.fullmatch(r"[1-9][0-9]*", pid):
            return ""
        command = (Path("/proc") / pid / "cmdline").read_bytes().split(b"\0")
        if f"http://127.0.0.1:{port}".encode("ascii") not in command:
            return ""
        host = ""
        with (QUICK_DIR / "quick.log").open(encoding="utf-8", errors="replace") as log:
            for line in log:
                if not host:
                    match = re.search(r'https://([a-z0-9-]+\.trycloudflare\.com)(?=[\s|"]|$)', line)
                    if match:
                        host = match[1]
                if host and "Registered tunnel connection" in line:
                    return host
    except (OSError, UnicodeError):
        pass
    return ""


def tls_settings(sni, public_key="", short_id=""):
    settings = {"enabled": True, "server_name": sni}
    if public_key:
        settings["utls"] = {"enabled": True, "fingerprint": "chrome"}
        settings["reality"] = {"enabled": True, "public_key": public_key, "short_id": short_id}
    return settings


def installed_nodes(state):
    prefix = state.get("node_prefix") or state.get("node_label") or ""
    ip_mode = state.get("node_ip_mode", "dual")
    origin = state.get("origin_addr")
    origin6 = state.get("origin_ipv6")
    origin_candidates = {"ipv4": (origin,), "ipv6": (origin6,)}.get(ip_mode, (origin, origin6))
    origins = [host for host in dict.fromkeys(origin_candidates) if allowed_host(host, ip_mode)]
    snell_origins = {"ipv4": [origin], "ipv6": [origin6]}.get(ip_mode, origins)
    snell_psk = state.get("snell_v6_psk")
    snell_mode = state.get("snell_v6_mode") or "default"
    tls_domain = state.get("tls_domain")
    reality_sni = state.get("reality_sni") or "www.bing.com"
    nodes = []

    def add(label, protocol, host, port, *, host_mode=ip_mode, **settings):
        port = numeric_port(port)
        if not allowed_host(host, host_mode) or port is None:
            return
        address = address_ip(host)
        family = f"ipv{address.version}" if address else "domain"
        tag = "-".join(part for part in (prefix, family, host, label) if part)
        nodes.append({"type": protocol, "tag": tag, "server": host, "server_port": port, **settings})

    def add_ws(label, host, port, uuid, path, sni, ws_host):
        if uuid and path and sni and ws_host:
            tls = tls_settings(sni)
            tls["alpn"] = ["http/1.1"]
            add(label, "vless", host, port, host_mode="dual", uuid=uuid, tls=tls,
                transport={"type": "ws", "path": path, "headers": {"Host": ws_host}})

    for host in origins:
        if state.get("enabled_ss2022") and state.get("ss2022_password"):
            add("ss2022", "shadowsocks", host, state.get("ss2022_port"),
                method=SS2022_METHOD, password=state["ss2022_password"])
        if state.get("enabled_trojan") is True and state.get("trojan_password") and tls_domain:
            add("trojan", "trojan", host, state.get("trojan_port"), password=state["trojan_password"],
                tls=tls_settings(tls_domain))
        if (state.get("enabled_tuic") is True and valid_tuic_uuid(state.get("tuic_uuid"))
                and isinstance(state.get("tuic_password"), str) and state.get("tuic_password")
                and isinstance(tls_domain, str) and HOST_PATTERN.fullmatch(tls_domain)
                and state.get("tuic_congestion_control", "bbr") in ("bbr", "cubic", "new_reno")):
            tuic_tls = tls_settings(tls_domain)
            tuic_tls["alpn"] = ["h3"]
            add("tuic", "tuic", host, state.get("tuic_port"), uuid=state["tuic_uuid"],
                password=state["tuic_password"], congestion_control=state.get("tuic_congestion_control", "bbr"),
                udp_relay_mode="native", zero_rtt_handshake=False,
                heartbeat="10s", tls=tuic_tls)
        if state.get("enabled_anytls", True) and state.get("anytls_password") and tls_domain:
            add("anytls", "anytls", host, state.get("anytls_port"),
                password=state["anytls_password"], tls=tls_settings(tls_domain))
        if state.get("enabled_vless_reality", True) and state.get("reality_uuid") and state.get("reality_public"):
            add("vless+reality", "vless", host, state.get("reality_port"), uuid=state["reality_uuid"],
                flow="xtls-rprx-vision",
                tls=tls_settings(reality_sni, state["reality_public"], state.get("reality_sid") or ""))
        if state.get("enabled_anytls_reality", True) and state.get("anyreality_password") and state.get("anyreality_public"):
            add("anytls+reality", "anytls", host, state.get("anyreality_port"),
                password=state["anyreality_password"],
                tls=tls_settings(reality_sni, state["anyreality_public"], state.get("anyreality_sid") or ""))
        if (host in snell_origins and state.get("enabled_snell_v6") is True
                and isinstance(snell_psk, str) and 12 <= len(snell_psk.encode("utf-8")) <= 255
                and snell_mode in ("default", "unshaped")):
            add("snell-v6", "snell", host, state.get("snell_v6_port"),
                version=6, psk=snell_psk, mode=snell_mode)

    if state.get("enabled_naive", True) and state.get("naive_username") and state.get("naive_password") and tls_domain:
        for host in origins:
            if address_ip(host):
                add(f"{state.get('naive_port')}-naiveproxy", "naive", host, state.get("naive_port"), username=state["naive_username"],
                    password=state["naive_password"], tls=tls_settings(tls_domain))

    preferred = state.get("ws_server") or state.get("preferred_ip") or state.get("preferred_ipv6")
    legacy_argo = "enabled_ws_argo" not in state and state.get("ws_mode") == "argo"
    if legacy_argo and state.get("enabled_ws_tls", True):
        host = state.get("argo_host")
        add_ws("vless+ws+tls-argo", preferred or host, 443, state.get("ws_uuid"), state.get("ws_path"), host, host)
    elif state.get("enabled_ws_tls", True):
        edge = preferred or tls_domain
        endpoints = [edge]
        if state.get("ws_use_origins") is True:
            endpoints = [*origins, edge] if allowed_host(edge, ip_mode) else origins
        for host in dict.fromkeys(endpoints):
            add_ws("vless+ws+tls", host, state.get("ws_port"),
                   state.get("ws_uuid"), state.get("ws_path"), tls_domain, state.get("ws_host") or tls_domain)
    if state.get("enabled_ws_argo"):
        if state.get("argo_mode") == "quick":
            host = server = quick_hostname(state.get("argo_port"))
        else:
            host = state.get("argo_host")
            server = state.get("argo_server")
        add_ws("vless+ws+tls-argo", server or host, 443, state.get("argo_uuid"), state.get("argo_path"), host, host)
    return nodes


def sanitize_naive_outbound(node):
    """Remove legacy insecure flags unsupported by sing-box Naive outbounds.

    Naive always keeps normal certificate-chain and hostname verification.
    Older imported profiles may carry an `insecure` key at the outbound or
    TLS level; never re-export that unsupported compatibility field.
    """
    if not isinstance(node, dict) or node.get("type") != "naive":
        return node
    cleaned = dict(node)
    cleaned.pop("insecure", None)
    tls = cleaned.get("tls")
    if isinstance(tls, dict):
        tls = dict(tls)
        tls.pop("insecure", None)
        cleaned["tls"] = tls
    return cleaned


def sing_box_config(nodes):
    if not nodes:
        return None
    export_nodes = [sanitize_naive_outbound(node) for node in nodes]
    tags = [node["tag"] for node in export_nodes]
    # Do not make an external URL-test group the default route. A probe target
    # can be blocked or unreachable even while the proxy node itself works.
    # Explicitly select a real node so a fresh import has a usable default.
    selector = {"type": "selector", "tag": "proxy", "outbounds": tags, "default": tags[0]}
    return {
        "log": {"level": "warn"},
        "dns": {"servers": [{"type": "local", "tag": "local"}], "final": "local"},
        "inbounds": [
            {"type": "mixed", "tag": "mixed-in", "listen": "127.0.0.1", "listen_port": 2080,
             "set_system_proxy": True},
        ],
        "outbounds": [selector, *export_nodes, {"type": "direct", "tag": "direct"}],
        "route": {"rules": [{"action": "sniff"}, {"protocol": "dns", "action": "hijack-dns"}],
                  "default_domain_resolver": "local", "auto_detect_interface": True, "final": "proxy"},
    }


def mihomo_proxy(node, *, snell_v6=False):
    protocol = node["type"]
    tls = node.get("tls", {})
    reality = tls.get("reality")
    if protocol == "snell":
        if not snell_v6:
            return None
    elif protocol not in ("shadowsocks", "anytls", "vless", "trojan", "tuic") or (protocol == "anytls" and reality):
        return None
    proxy = {"name": node["tag"], "type": protocol, "server": node["server"], "port": node["server_port"],
             "udp": True}
    if protocol == "snell":
        proxy.update(version=node["version"], psk=node["psk"], mode=node["mode"])
    elif protocol == "shadowsocks":
        proxy.update(type="ss", cipher=node["method"], password=node["password"])
    elif protocol in ("anytls", "trojan"):
        proxy.update(password=node["password"], sni=tls["server_name"])
    elif protocol == "tuic":
        if not snell_v6:
            return None
        proxy.update(uuid=node["uuid"], password=node["password"], sni=tls["server_name"],
                     alpn=tls.get("alpn", ["h3"]), **{
                         "congestion-controller": node.get("congestion_control", "bbr"),
                         "udp-relay-mode": node.get("udp_relay_mode", "native"),
                         "reduce-rtt": True,
                         "skip-cert-verify": False,
                     })
    elif protocol == "vless":
        proxy.update(uuid=node["uuid"], tls=True, servername=tls["server_name"])
        if reality:
            proxy.update(flow=node["flow"], network="tcp")
            proxy["client-fingerprint"] = tls["utls"]["fingerprint"]
            proxy["reality-opts"] = {"public-key": reality["public_key"], "short-id": reality["short_id"]}
        else:
            proxy["network"] = "ws"
            proxy["alpn"] = tls["alpn"]
            proxy["ws-opts"] = {"path": node["transport"]["path"], "headers": node["transport"]["headers"]}
    return proxy


def clash_yaml(nodes, *, snell_v6=False):
    proxies = [proxy for node in nodes if (proxy := mihomo_proxy(node, snell_v6=snell_v6))]
    if not proxies:
        return None
    group = {"name": "PROXY", "type": "select", "proxies": [proxy["name"] for proxy in proxies]}
    # YAML flow mappings are JSON-compatible and preserve strings such as numeric passwords.
    lines = ["mixed-port: 7890", "allow-lan: false", "mode: rule", "proxies:"]
    lines.extend(f"  - {json.dumps(proxy, ensure_ascii=False)}" for proxy in proxies)
    lines.extend(("proxy-groups:", f"  - {json.dumps(group, ensure_ascii=False)}", "rules:", "  - MATCH,PROXY"))
    return ("\n".join(lines) + "\n").encode("utf-8")


def mihomo_yaml(nodes):
    return clash_yaml(nodes, snell_v6=True)


def v2rayn_uri(node):
    protocol = node["type"]
    host_port = f'{uri_host(node["server"])}:{node["server_port"]}'
    fragment = quote(node["tag"], safe="")
    if protocol == "shadowsocks":
        return f'ss://{quote(node["method"], safe="")}:{quote(node["password"], safe="")}@{host_port}#{fragment}'
    if protocol == "tuic":
        tls = node.get("tls", {})
        query = {
            "congestion_control": node.get("congestion_control", "bbr"),
            "udp_relay_mode": node.get("udp_relay_mode", "native"),
            "alpn": ",".join(tls.get("alpn", ["h3"])),
            "sni": tls.get("server_name", ""),
            "allow_insecure": "0",
        }
        userinfo = f'{quote(node["uuid"], safe="")}:{quote(node["password"], safe="")}'
        return f'tuic://{userinfo}@{host_port}?{urlencode(query, quote_via=quote)}#{fragment}'
    if protocol not in ("vless", "anytls", "trojan"):
        return None
    tls = node["tls"]
    reality = tls.get("reality")
    query = {"sni": tls["server_name"], "security": "tls"}
    userinfo = node["password"] if protocol in ("anytls", "trojan") else node["uuid"]
    if protocol == "vless":
        query["encryption"] = "none"
    if reality:
        query.update(security="reality", type="tcp", fp=tls["utls"]["fingerprint"],
                     pbk=reality["public_key"], sid=reality["short_id"])
        if protocol == "vless":
            query["flow"] = node["flow"]
    elif protocol == "vless":
        ws = node["transport"]
        query.update(type="ws", host=ws["headers"]["Host"], path=ws["path"], alpn=",".join(tls["alpn"]))
    return f'{protocol}://{quote(userinfo, safe="")}@{host_port}?{urlencode(query, quote_via=quote)}#{fragment}'


def v2rayn_subscription(nodes):
    links = [link for link in map(v2rayn_uri, nodes) if link]
    return base64.b64encode(("\n".join(links) + "\n").encode("utf-8")) if links else None


def sing_box_json(nodes):
    config = sing_box_config(nodes)
    return (json.dumps(config, ensure_ascii=False, indent=2) + "\n").encode("utf-8") if config else None


def naive_origin_ips(state):
    """Return only the explicitly configured public origin IPs for Naive.

    For NAT VPS installations, origin_addr/origin_ipv6 must contain the
    provider's public mapped address, not a private interface address.
    """
    mode = state.get("node_ip_mode", "dual")
    candidates = {
        "ipv4": ((state.get("origin_addr"), 4),),
        "ipv6": ((state.get("origin_ipv6"), 6),),
        "dual": ((state.get("origin_addr"), 4), (state.get("origin_ipv6"), 6)),
    }.get(mode)
    if candidates is None:
        return set()
    result = set()
    for candidate, expected_family in candidates:
        if not isinstance(candidate, str) or not candidate or "%" in candidate:
            continue
        address = address_ip(candidate)
        if address is None or address.version != expected_family:
            continue
        result.add(str(address))
    return result


def naive_json(nodes, state):
    """Export Naive JSON with `server` bound to configured VPS origin IPs.

    TLS identity remains independent: `tls.server_name` is the certificate
    domain. A domain or unrelated CDN edge IP can never become the dial target.
    """
    allowed_origins = naive_origin_ips(state)
    selected = []
    for node in nodes:
        if not isinstance(node, dict) or node.get("type") != "naive":
            continue
        server = node.get("server")
        if not isinstance(server, str) or "%" in server:
            continue
        address = address_ip(server)
        if address is None:
            continue
        normalized_server = str(address)
        if normalized_server not in allowed_origins:
            continue
        tls = node.get("tls")
        if not isinstance(tls, dict) or tls.get("enabled") is not True:
            continue
        server_name = tls.get("server_name")
        if not isinstance(server_name, str) or not server_name:
            continue
        selected.append({**node, "server": normalized_server})
    return sing_box_json(selected) if selected else None


def tuic_subscription(nodes):
    links = [link for node in nodes if node.get("type") == "tuic" if (link := v2rayn_uri(node))]
    return ("\n".join(links) + "\n").encode("utf-8") if links else None


def tuic_json(nodes):
    return sing_box_json([node for node in nodes if node.get("type") == "tuic"])


FORMATS = {
    "v2rayn.txt": ("v2rayN", "text/plain; charset=utf-8", v2rayn_subscription),
    "sing-box.json": ("sing-box", "application/json", sing_box_json),
    "naive.json": ("Karing / sing-box（仅 NaiveProxy JSON）", "application/json", naive_json),
    "tuic.txt": ("TUIC v5（tuic:// 分享链接）", "text/plain; charset=utf-8", tuic_subscription),
    "tuic.json": ("sing-box（仅 TUIC v5）", "application/json", tuic_json),
    "clash.yaml": ("Clash/Mihomo（兼容旧内核）", "application/yaml; charset=utf-8", clash_yaml),
    "mihomo.yaml": ("Mihomo（含 TUIC v5 / Snell v6）", "application/yaml; charset=utf-8", mihomo_yaml),
}


def tsubasa_installed():
    return (
        TSUBASA_CONFIG.is_file() and not TSUBASA_CONFIG.is_symlink()
        and TSUBASA_PEERS.is_file() and not TSUBASA_PEERS.is_symlink()
        and TSUBASA_BIN.is_file() and os.access(TSUBASA_BIN, os.X_OK)
    )


def read_subscription_sources(state_file):
    """Allow the HTTPS feed to serve Tsubasa-only hosts without sing-box state."""
    if state_file.is_file():
        return read_state(state_file)
    if tsubasa_installed():
        return {}
    raise ValueError("既没有 sing-box manager.json，也没有可用的 Tsubasa 安装。")


def tsubasa_subscription(public_ip, link_host=None):
    """Generate an official Yamabiko subscription using tsubasa-tun -link.

    The HTTPS feed may be hosted on either IP family. The node address inside
    each tsubasa:// URI comes from the Tsubasa install metadata (or an explicit
    service override), so an IPv6 subscription URL does not turn an IPv4
    Tsubasa server into an invalid IPv6 endpoint.
    """
    if public_ip is None or not tsubasa_installed():
        return None
    address = ip_address(str(public_ip))
    if not address.is_global:
        raise ValueError("Tsubasa IP 订阅 URL 必须使用公网 IP 地址。")

    if not link_host and TSUBASA_META.is_file() and not TSUBASA_META.is_symlink():
        try:
            metadata = json.loads(TSUBASA_META.read_text(encoding="utf-8"))
            link_host = metadata.get("host") if isinstance(metadata, dict) else None
        except (OSError, ValueError, TypeError):
            link_host = None
    link_host = (link_host or str(address)).strip()
    try:
        link_address = ip_address(link_host)
    except ValueError:
        if not TSUBASA_DOMAIN_PATTERN.fullmatch(link_host):
            raise ValueError("Tsubasa 分享链接主机必须是公网 IPv4 或有效域名。")
        normalized_link_host = link_host.lower()
    else:
        if link_address.version != 4 or not link_address.is_global:
            raise ValueError("当前 Tsubasa 服务端入口 IP 必须是公网 IPv4。")
        normalized_link_host = str(link_address)

    if os.name == "posix" and TSUBASA_PEERS.stat().st_mode & 0o077:
        raise ValueError("Tsubasa peers.toml 必须保持 0600 权限。")
    config_text = TSUBASA_CONFIG.read_text(encoding="utf-8")
    listen = re.search(r'(?m)^\s*listen\s*=\s*":([0-9]{1,5})"\s*$', config_text)
    peers_text = TSUBASA_PEERS.read_text(encoding="utf-8")
    peer_names = re.findall(r'(?m)^\s*\[([A-Za-z0-9_-]{1,32})\]\s*$', peers_text)
    if not listen or not peer_names or len(peer_names) > 64 or len(peer_names) != len(set(peer_names)):
        raise ValueError("Tsubasa 配置或设备列表无效。")
    port = int(listen.group(1))
    if not 1024 <= port <= 65535:
        raise ValueError("Tsubasa 监听端口无效。")
    if not re.search(r'(?m)^\s*peers\s*=\s*"/etc/tsubasa/peers\.toml"\s*$', config_text):
        raise ValueError("Tsubasa 服务配置未指向受管设备列表。")

    completed = subprocess.run(
        [str(TSUBASA_BIN), "-config", str(TSUBASA_CONFIG), "-link", normalized_link_host],
        capture_output=True, text=True, timeout=15, check=True,
    )
    links = [line.strip() for line in completed.stdout.splitlines() if line.strip().startswith("tsubasa://")]
    if len(links) != len(peer_names) or len(links) != len(set(links)):
        raise ValueError("Tsubasa 官方链接生成数量与设备列表不一致。")
    link_names = []
    for link in links:
        parsed = urlsplit(link)
        try:
            parsed_port = parsed.port
        except ValueError as error:
            raise ValueError("Tsubasa 官方链接端口无效。") from error
        if (parsed.scheme != "tsubasa" or not parsed.username or parsed.hostname != normalized_link_host
                or parsed_port != port or not parsed.query or parsed.fragment not in peer_names):
            raise ValueError("Tsubasa 官方链接格式、设备名称或入口地址校验失败。")
        link_names.append(parsed.fragment)
    if len(link_names) != len(set(link_names)) or set(link_names) != set(peer_names):
        raise ValueError("Tsubasa 官方链接设备与 peers.toml 不一致。")
    return ("\n".join(links) + "\n").encode("utf-8")


def read_token(path):
    if os.name == "posix" and path.stat().st_mode & 0o077:
        raise ValueError("订阅令牌文件必须仅对所有者可读写，请设置权限为 0600。")
    token = path.read_text(encoding="ascii").strip()
    if not TOKEN_PATTERN.fullmatch(token):
        raise ValueError("订阅令牌文件格式无效。")
    return token


def create_token(path):
    try:
        return read_token(path)
    except FileNotFoundError:
        pass
    token = secrets.token_urlsafe(32)
    try:
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    except FileExistsError:
        return read_token(path)
    with os.fdopen(fd, "w", encoding="ascii") as file:
        file.write(f"{token}\n")
    return token


class SubscriptionHandler(BaseHTTPRequestHandler):
    def log_message(self, *_args):
        # The bearer token is part of the path.
        pass

    def do_GET(self):
        self.respond()

    def do_HEAD(self):
        self.respond(head_only=True)

    def respond(self, head_only=False):
        match = SUB_PATH.fullmatch(self.path.partition("?")[0])
        if match and match[2] == "naive.txt" and secrets.compare_digest(match[1], self.server.token):
            self.send_error(410, "Naive URI export is retired; import the IP + SNI JSON from naive.json.")
            return
        if not match or not secrets.compare_digest(match[1], self.server.token):
            self.send_error(404)
            return

        filename = match[2]
        if filename == TSUBASA_FILENAME:
            try:
                body = tsubasa_subscription(self.server.public_ip, self.server.tsubasa_host)
            except (OSError, TypeError, ValueError, subprocess.SubprocessError):
                body = None
            content_type = TSUBASA_FORMAT[1]
        elif filename in FORMATS:
            _, content_type, renderer = FORMATS[filename]
            try:
                state = read_state(self.server.state_file)
                nodes = installed_nodes(state)
                body = renderer(nodes, state) if filename == "naive.json" else renderer(nodes)
            except (OSError, TypeError, ValueError, KeyError):
                self.send_error(503, "Installed state unavailable")
                return
        else:
            self.send_error(404)
            return
        if not body:
            self.send_error(503, NO_COMPATIBLE_NODES if filename != TSUBASA_FILENAME else "Tsubasa subscription unavailable")
            return
        self.send_response(200)
        self.send_header("Content-Type", content_type)
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "private, no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        if not head_only:
            self.wfile.write(body)


class SubscriptionServer(ThreadingHTTPServer):
    def __init__(self, bind, state_file, token, context, public_ip=None, tsubasa_host=None):
        self.address_family = socket.AF_INET6 if ":" in bind[0] else socket.AF_INET
        self.state_file = state_file
        self.token = token
        self.context = context
        self.public_ip = public_ip
        self.tsubasa_host = tsubasa_host
        self.workers = BoundedSemaphore(16)
        super().__init__(bind, SubscriptionHandler)

    def get_request(self):
        sock, peer = super().get_request()
        sock.settimeout(5)
        return sock, peer

    def process_request(self, request, client_address):
        if not self.workers.acquire(blocking=False):
            self.shutdown_request(request)
            return
        try:
            super().process_request(request, client_address)
        except BaseException:
            self.workers.release()
            raise

    def process_request_thread(self, request, client_address):
        try:
            with self.context.wrap_socket(request, server_side=True) as secure:
                self.finish_request(secure, client_address)
        except OSError:
            pass
        finally:
            self.shutdown_request(request)
            self.workers.release()


def tls_context(cert, key, ip):
    result = subprocess.run(
        ["openssl", "x509", "-in", str(cert), "-noout", "-checkend", "0", "-ext", "subjectAltName"],
        capture_output=True, text=True, check=True,
    )
    cert_ips = [address_ip(item) for item in re.findall(r"IP Address:([^,\s]+)", result.stdout)]
    if ip not in cert_ips:
        raise ValueError(f"证书的 IP SAN 必须包含 {ip}。")
    context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    context.minimum_version = ssl.TLSVersion.TLSv1_2
    context.load_cert_chain(cert, key)
    return context


def print_urls(ip, port, token, include_tsubasa=None, include_standard=True):
    if include_tsubasa is None:
        include_tsubasa = tsubasa_installed()
    entries = ([(filename, (client, content_type, renderer))
                for filename, (client, content_type, renderer) in FORMATS.items()]
               if include_standard else [])
    if include_tsubasa:
        entries.append((TSUBASA_FILENAME, TSUBASA_FORMAT))
    for filename, details in entries:
        client = details[0]
        path = f"/sub/{token}/{filename}"
        url = f"https://{uri_host(str(ip))}:{port}{path}"
        print(f"{client}\n{url}\n", flush=True)


def listen_port(value):
    port = int(value)
    if not 1024 <= port <= 65535:
        raise argparse.ArgumentTypeError("端口必须是 1024–65535 的整数。")
    return port


def listen_address(args):
    if args.listen is not None:
        return str(args.listen)
    return "::" if args.ip.version == 6 else "0.0.0.0"


def service_files():
    if which("systemctl") and Path("/run/systemd/system").is_dir():
        return Path(f"/etc/systemd/system/{SERVICE_NAME}.service"), 0o644, f"""[Unit]
Description=Jiedian HTTPS subscriptions
After=network-online.target
Wants=network-online.target

[Service]
ExecStart={SERVICE_EXEC} run-service
Restart=on-failure
RestartSec=2

[Install]
WantedBy=multi-user.target
""", ["systemctl"], ["systemctl", "enable", SERVICE_NAME]
    if which("rc-service") and which("rc-update") and Path("/run/openrc").is_dir():
        return Path(f"/etc/init.d/{SERVICE_NAME}"), 0o755, f"""#!/sbin/openrc-run
description="Jiedian HTTPS subscriptions"
command="{SERVICE_EXEC}"
command_args="run-service"
supervisor="supervise-daemon"
respawn_delay=2

depend() {{
    need net
}}
""", ["rc-service"], ["rc-update", "add", SERVICE_NAME, "default"]
    raise ValueError("常驻安装需要运行中的 systemd 或 OpenRC。")


def replace_file(path, data, mode):
    with NamedTemporaryFile(dir=path.parent, delete=False) as temporary:
        candidate = Path(temporary.name)
    try:
        with candidate.open("wb") as file:
            os.fchmod(file.fileno(), mode)
            file.write(data)
            file.flush()
            os.fsync(file.fileno())
        candidate.replace(path)
    finally:
        candidate.unlink(missing_ok=True)


def wait_for_https(args, token):
    try:
        state = read_subscription_sources(args.state)
        nodes = installed_nodes(state) if state else []
        expected = ({
            filename: 200 if (renderer(nodes, state) if filename == "naive.json" else renderer(nodes)) else 503
            for filename, (_, _, renderer) in FORMATS.items()
        } if state else {})
        if tsubasa_installed():
            if not tsubasa_subscription(args.ip, args.tsubasa_host):
                raise ValueError("Tsubasa 订阅 feed 为空；拒绝启用不可用的订阅服务。")
            expected[TSUBASA_FILENAME] = 200
    except (TypeError, KeyError) as error:
        raise ValueError("无法从当前节点配置生成订阅。") from error
    context = ssl.create_default_context()
    context.load_verify_locations(cafile=str(args.cert))
    address = listen_address(args)
    host = {"0.0.0.0": "127.0.0.1", "::": "::1"}.get(address, address)

    def check_format(filename, status):
        request = (f"HEAD /sub/{token}/{filename} HTTP/1.1\r\n"
                   f"Host: {uri_host(str(args.ip))}\r\nConnection: close\r\n\r\n").encode("ascii")
        with socket.create_connection((host, args.port), timeout=1) as connection:
            with context.wrap_socket(connection, server_hostname=str(args.ip)) as secure:
                secure.sendall(request)
                with HTTPResponse(secure, method="HEAD") as response:
                    response.begin()
                    if response.status == status and (status == 200 or response.reason == NO_COMPATIBLE_NODES):
                        return
                    raise OSError(f"{filename} 返回 HTTP {response.status}，预期 HTTP {status}。")

    deadline = monotonic() + 10
    for filename, status in expected.items():
        while True:
            try:
                check_format(filename, status)
                break
            except ssl.SSLCertVerificationError:
                raise
            except (OSError, HTTPException) as error:
                if monotonic() >= deadline:
                    raise OSError(f"{uri_host(host)}:{args.port} 的 {filename} 订阅未就绪：{error}") from error
                sleep(0.2)


def subscription_service_manager():
    _, _, _, manager, _ = service_files()
    return manager


def subscription_service_action(manager, action, check=True):
    if manager == ["systemctl"]:
        command = ["systemctl", action, SERVICE_NAME]
    else:
        command = [*manager, SERVICE_NAME, action]
    return subprocess.run(command, check=check, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def subscription_service_active(manager):
    action = "is-active" if manager == ["systemctl"] else "status"
    return subscription_service_action(manager, action, check=False).returncode == 0


@contextmanager
def subscription_lock():
    import fcntl

    with (APP_DIR / "subscription.install.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def rotate_service_token(args):
    if os.name != "posix" or os.geteuid() != 0:
        raise ValueError("请在 VPS 上以 root 运行订阅地址轮换。")
    with subscription_lock():
        read_subscription_sources(args.state)
        tls_context(args.cert, args.key, args.ip)
        old_token = read_token(args.token_file)
        new_token = secrets.token_urlsafe(32)
        while secrets.compare_digest(new_token, old_token):
            new_token = secrets.token_urlsafe(32)

        manager = subscription_service_manager()
        was_active = subscription_service_active(manager)
        changed = False
        try:
            replace_file(args.token_file, f"{new_token}\n".encode("ascii"), 0o600)
            changed = True
            subscription_service_action(manager, "restart" if was_active else "start")
            wait_for_https(args, new_token)
        except (OSError, ValueError, subprocess.CalledProcessError, KeyboardInterrupt):
            if changed:
                subscription_service_action(manager, "stop", check=False)
                replace_file(args.token_file, f"{old_token}\n".encode("ascii"), 0o600)
                if was_active:
                    subscription_service_action(manager, "start", check=False)
                    try:
                        wait_for_https(args, old_token)
                    except (OSError, ValueError):
                        pass
            raise
    return new_token


def check_service(args):
    read_subscription_sources(args.state)
    tls_context(args.cert, args.key, args.ip)
    token = read_token(args.token_file)
    wait_for_https(args, token)


def install_service(args):
    if os.name != "posix" or os.geteuid() != 0:
        raise ValueError("请在 VPS 上以 root 运行 install。")
    unit, unit_mode, contents, manager, enable = service_files()
    systemd = manager == ["systemctl"]

    def service(action, check=True, quiet=False):
        arguments = [action, SERVICE_NAME] if systemd else [SERVICE_NAME, action]
        output = subprocess.DEVNULL if quiet else None
        return subprocess.run(manager + arguments, check=check, stdout=output, stderr=output)

    def reload_units():
        if systemd:
            subprocess.run(["systemctl", "daemon-reload"], check=True)

    config = {}
    for field in SERVICE_FIELDS:
        value = getattr(args, field)
        if isinstance(value, Path):
            value = str(value.absolute())
        if value is not None:
            config[field] = str(value)

    with subscription_lock():
        read_subscription_sources(args.state)
        tls_context(args.cert, args.key, args.ip)
        token = create_token(args.token_file)
        active = service("is-active" if systemd else "status", check=False, quiet=True).returncode == 0
        files = (
            (SERVICE_EXEC, Path(__file__).read_bytes().replace(b"\r\n", b"\n"), 0o700),
            (SERVICE_CONFIG, json.dumps(config).encode("utf-8") + b"\n", 0o600),
            (unit, contents.encode("utf-8"), unit_mode),
        )
        originals = []
        start_attempted = False
        try:
            for path, data, mode in files:
                try:
                    original = (path, path.read_bytes(), S_IMODE(path.stat().st_mode))
                except FileNotFoundError:
                    original = (path, None, None)
                if original[1:] != (data, mode):
                    replace_file(path, data, mode)
                    originals.append(original)
            reload_units()
            start_attempted = True
            service("restart" if active else "start")
            wait_for_https(args, token)
            subprocess.run(enable, check=True)
        except (OSError, ValueError, subprocess.CalledProcessError, KeyboardInterrupt):
            if start_attempted:
                service("stop", check=False, quiet=True)
            for path, previous, mode in reversed(originals):
                if previous is None:
                    path.unlink(missing_ok=True)
                else:
                    replace_file(path, previous, mode)
            reload_units()
            if active and start_attempted:
                service("start")
            raise
    return token


def configured_args(arguments):
    config = read_state(SERVICE_CONFIG)
    defaults = [f"--{field.replace('_', '-')}={config[field]}" for field in SERVICE_FIELDS if field in config]
    return defaults + arguments


def main(argv=None):
    parser = argparse.ArgumentParser(description="通过 VPS IP 提供 Yamabiko/Tsubasa、Clash/Mihomo、sing-box 和 v2rayN 订阅。")
    parser.add_argument("action", choices=("install", "serve", "urls", "rotate", "check", "run-service", "export"))
    parser.add_argument("--ip", type=ip_address, help="客户端访问的 VPS IPv4 或 IPv6")
    parser.add_argument("--port", type=listen_port, default=8443, help="HTTPS 监听端口")
    parser.add_argument("--public-port", type=listen_port, help="NAT 公网端口，与监听端口相同时可省略")
    parser.add_argument("--listen", type=ip_address, help="监听 IP，默认监听所选地址族的所有接口")
    parser.add_argument("--state", type=Path, default=APP_DIR / "manager.json")
    parser.add_argument("--format", choices=tuple(FORMATS), default="sing-box.json",
                        help="导出格式；默认 sing-box.json；Naive 使用 naive.json，TUIC 可指定 tuic.txt")
    parser.add_argument("--token-file", type=Path, default=APP_DIR / "subscription.token")
    parser.add_argument("--cert", type=Path, help="包含该 IP 的证书链 PEM")
    parser.add_argument("--key", type=Path, help="证书私钥 PEM")
    parser.add_argument("--tsubasa-host", help="Tsubasa 分享链接的服务端入口（默认读取 /etc/tsubasa/manager.json）")
    parser.add_argument("--quiet", action="store_true", help="不打印包含访问令牌的订阅链接")
    argv = sys.argv[1:] if argv is None else argv
    args = parser.parse_args(argv)
    try:
        if args.action == "export":
            state = read_state(args.state)
            nodes = installed_nodes(state)
            renderer = FORMATS[args.format][2]
            profile = renderer(nodes, state) if args.format == "naive.json" else renderer(nodes)
            if profile is None:
                parser.error("没有可导出的兼容节点。")
            sys.stdout.buffer.write(profile)
            return
        if args.action == "run-service" or (args.action in ("urls", "install", "rotate", "check") and args.ip is None):
            if not SERVICE_CONFIG.is_file():
                if args.action == "rotate":
                    parser.error("尚未配置常驻订阅服务；请先执行\nsb-manager subscription setup")
                parser.error("尚未配置常驻订阅服务。首次安装需要 --ip；手动部署可用 urls --ip 查看链接。")
            args = parser.parse_args(configured_args(argv))
        if not args.ip or args.ip.is_unspecified or args.ip.is_multicast or "%" in str(args.ip):
            parser.error("--ip 必须是客户端可连接的 IP。")
        if args.listen is not None and args.listen.version != args.ip.version:
            parser.error("--listen 和 --ip 必须使用相同的地址族。")
        port = args.public_port or args.port
        if args.action == "urls":
            print_urls(args.ip, port, read_token(args.token_file), include_standard=args.state.is_file())
            return
        if not args.cert or not args.key:
            parser.error(f"{args.action} 需要 --cert 和 --key。")
        if args.action == "install":
            token = install_service(args)
            if not args.quiet:
                print_urls(args.ip, port, token, include_standard=args.state.is_file())
            return
        if args.action == "rotate":
            token = rotate_service_token(args)
            if not args.quiet:
                print_urls(args.ip, port, token, include_standard=args.state.is_file())
            return
        if args.action == "check":
            check_service(args)
            if not args.quiet:
                print("订阅服务 HTTPS 健康检查通过。", flush=True)
            return
        read_subscription_sources(args.state)
        context = tls_context(args.cert, args.key, args.ip)
        token = create_token(args.token_file)
        with SubscriptionServer((listen_address(args), args.port), args.state, token, context, args.ip, args.tsubasa_host) as server:
            if args.action == "serve" and not args.quiet:
                print_urls(args.ip, port, token, include_standard=args.state.is_file())
            server.serve_forever()
    except KeyboardInterrupt:
        if args.action in ("serve", "run-service"):
            return
        parser.exit(130, "订阅操作已中断。\n")
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"订阅服务错误：{error}\n")


if __name__ == "__main__":
    main()
