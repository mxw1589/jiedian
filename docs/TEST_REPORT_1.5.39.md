# Jiedian Manager 1.5.39 — Final ZIP QA Report

## 1. Package integrity

- ZIP archive structure check: passed (`unzip -t` / Python `ZipFile.testzip`).
- ZIP contents match the release directory; no missing or content-mismatched files.
- `SHA256SUMS.txt` covers every packaged file except itself; every listed digest verifies.
- `release.json` version is `1.5.39`; its manager SHA-256 matches `sb-manager-debian-alpine.sh`.
- `SUBSCRIPTION_SHA256` embedded in the manager matches `scripts/sb-subscription.py`.
- The 1.5.39 preset installer version, manager digest and feature markers match the manager.

## 2. Static validation

- All 13 `.sh` files pass POSIX `sh -n` and `dash -n`; the main manager also passes BusyBox `ash -n`.
- Inline JavaScript in `index.html` passes `node --check`.
- All 9 JSON files parse successfully.
- All 42 Python files compile successfully.
- WireProxy systemd unit structure passes `systemd-analyze verify`.
- The local updater `--check` path passes without modifying the host.

## 3. Regression tests

- All 40 `tests/test_*.py` regression scripts passed across two batches: the first 23 passed in the aggregate run, and the remaining 17 passed individually.
- `tests/test-node-export.sh` passed.
- The aggregate `tests/run-tests.sh` did not complete as one process within the execution environment's 600-second time limit. The report therefore records the individual/split-batch results rather than claiming an aggregate exit code of zero.
- The tests cover protocol state policies, node export, TLS/ACME rollback, Argo, subscriptions, TUIC, Snell v6, NaiveProxy, WARP routing, WireProxy endpoint-family selection, local in-place update safety and the Naive configuration sanitizer.

## 4. Additional 1.5.39 safety review

- The preserve-mode updater now calls `sb-manager warp repair` only when both WireProxy and WGCF executables, the WGCF account and profile, and the existing systemd unit are present.
- If any prerequisite is missing, the updater skips WARP repair instead of allowing `warp repair` to fall through into first-time WGCF registration or a new installation.
- The updater does not run the replace-mode installer and does not rebuild `manager.json`, `config.json`, node ports, UUIDs, passwords, PSKs or certificates.
- Naive sanitizer removes `insecure` only from `type: naive` outbounds; it preserves non-Naive objects and the source file, refuses accidental overwrite by default, and keeps TLS certificate verification enabled.

## 5. Runtime evidence and limits

- The operator's VPS output after adding `AF_NETLINK` to the v1.5.38 systemd drop-in showed `sing-box-warp-wireproxy.service` active, a WireGuard `Received handshake response`, SOCKS5 listening on `127.0.0.1:40000`, and Cloudflare Trace `warp=on`.
- This is runtime evidence for the AF_NETLINK fix on that VPS, but it is not a deployment test of this final ZIP. The final ZIP has not been applied to the VPS in this session.
- Local tests cannot replace a live UDP handshake, SOCKS5 trace, client import, or end-to-end Google/Gemini/YouTube test on the target network.
- Domain-suffix routing remains TCP-only. UDP/QUIC, ordinary DNS, bare-IP traffic and traffic whose domain cannot be sniffed are not guaranteed to use WARP and follow the configured Direct fallback.

## 6. Publication status

- No GitHub push or release publication was performed.
- No remote VPS files or services were modified during this package QA.
