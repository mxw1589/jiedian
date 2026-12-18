#!/usr/bin/env python3
"""Offline diagnosis of Karing/sing-box client logs for Jiedian Manager nodes."""
from __future__ import annotations

import argparse
from pathlib import Path
import re
import sys


RULES = [
    (
        "LOCAL_DNS_NO_ROUTE",
        re.compile(r"(?:dial udp .*:53: no route to internet|no route to internet)", re.I),
        "客户端本机到 DNS 服务器没有可用路由。这不是 TUIC 分享链接格式错误，也不能由 VPS 服务端修复。先恢复本机默认网关/网络路由，检查 VPN/TUN、系统代理、杀毒软件防火墙和 Karing 的 DNS 出站策略；网络恢复后再刷新 DNS 并重测。",
    ),
    (
        "NAIVE_LEGACY_INSECURE",
        re.compile(r"insecure is not supported on naive outbound", re.I),
        "客户端导入的 Naive outbound 仍含旧版 insecure 字段。请从当前管理器重新导出 naive.json / naive-client.json，或对本地 sing-box JSON 运行 scripts/sanitize-naive-config.py；在客户端删除旧 Naive 节点后重新导入。不要关闭 TLS 证书验证。",
    ),
    (
        "TUIC_UDP_TIMEOUT",
        re.compile(r"(?:tuic[^\n]*(?:i/o timeout|deadline exceeded)|(?:i/o timeout|deadline exceeded)[^\n]*tuic)", re.I),
        "TUIC UDP/QUIC 连接超时。VPS 上运行 sb-manager nodes check，确认 TUIC UDP 监听；再检查 VPS 系统防火墙、云厂商安全组及 NAT 是否放行配置中的 UDP 端口。TCP 放行不能代替 UDP 放行。",
    ),
    (
        "TUIC_PROBE_EOF",
        re.compile(r"tuic[^\n]*\bEOF\b", re.I),
        "TUIC 节点的连接后探测请求收到 EOF。它可能是节点/QUIC 会话中断，也可能是探测目标不可达；不能仅凭 EOF 判定分享链接错误。先确认 DNS/默认路由正常，再用客户端重新连接，并与 VPS 的 UDP 监听及防火墙状态对照。",
    ),
    (
        "REMOTE_TCP_TIMEOUT",
        re.compile(r"dial tcp .*?(?:i/o timeout|timed out|deadline exceeded)", re.I),
        "目标 TCP 连接超时。检查目标地址、端口、服务器状态及网络路径；这与 TUIC 分享 URI 的参数校验是不同层次的问题。",
    ),
    (
        "REMOTE_CLOSED",
        re.compile(r"forcibly closed by the remote host|connection terminated during handshake", re.I),
        "远端关闭连接或 TLS 握手中断。检查服务端可用性、TLS/SNI/证书与中间网络设备；单凭此日志无法确定是客户端还是服务端故障。",
    ),
]


def diagnose(text: str) -> list[tuple[str, str, int]]:
    findings = []
    for code, pattern, advice in RULES:
        matches = list(pattern.finditer(text))
        if matches:
            findings.append((code, advice, len(matches)))
    return findings


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("log", type=Path, help="Karing / sing-box 客户端日志文件")
    args = parser.parse_args()
    try:
        content = args.log.read_text(encoding="utf-8", errors="replace")
    except OSError as exc:
        print(f"无法读取日志：{exc}", file=sys.stderr)
        return 2

    findings = diagnose(content)
    if not findings:
        print("未识别到内置规则中的问题。请提供完整日志及发生时间。")
        return 0

    print("========== 客户端日志诊断（只读，不修改配置） ==========")
    for code, advice, count in findings:
        print(f"\n[{code}] 命中 {count} 次")
        print(advice)
    print("\n说明：此工具只分类日志，不会更改 DNS、路由、防火墙、节点凭据或服务器配置。")
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
