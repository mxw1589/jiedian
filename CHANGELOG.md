# Changelog

## 1.5.1 — TCP BBR intelligent tuning integration
- Adapt bandwidth/region-based TCP buffer sizing, RAM/32 per-socket cap, page-size-aware TCP global-memory calculation, and safe `tcp_max_tw_buckets` calculation (ehash-derived or current-value fallback, minimum 5000) from `Eric86777/vps-tcp-tune` v5.4.22 under its MIT license; add a third-party notice.
- Add `sb-manager tcp-tune status|apply|restore` and menu item 23, with explicit Mbps/region input, per-key kernel support checks, read-back verification, and a first-apply original-value snapshot.
- Persist settings in an isolated sysctl.d file on Debian/Ubuntu or a managed block in `/etc/sysctl.conf` on Alpine; preserve user-owned content and warn about external overrides without editing them.
- Keep BBR under the existing Jiedian BBR manager; do not install XanMod or upgrade the kernel, replace active tc qdiscs, add firewall rules, or change Swap/VM/RPS/RFS settings.
- Restore only TCP Tune-managed sysctls on request and during manager uninstall; retain a timestamped restored snapshot.
- Add integration tests for bandwidth profiles, memory caps, unsupported parameters, idempotent backups, Debian/Alpine persistence, safe restore, and refusal to overwrite unknown configurations.


## 1.5.0 — Domain split routing and batch suffix hotfix
- Add an explicit TCP `action: sniff` rule before WARP domain routing so TLS SNI / HTTP Host metadata is available when clients connect to a resolved IP address.
- Keep the WARP route TCP-only with `route.final: direct`; unmatched domains, UDP/QUIC and ordinary DNS traffic retain the direct path.
- Support batch suffix add/remove via multiple CLI arguments or one delimited argument (spaces, commas, semicolons, tabs, newlines).
- Normalize suffixes to lowercase, remove optional `*.` / `.` prefixes and trailing dots, deduplicate, validate all labels and reject an invalid batch atomically.
- Automatically disable split routing when the final suffix is removed or the list is cleared.
- Verify both sniff and WARP route rules after enabling/applying batch additions; rollback the saved suffix state on failed application.
- Add regression coverage for exact/apex/subdomain matching, suffix label boundaries, TCP vs UDP/DNS behavior, unhealthy-proxy direct fallback, and batch add/remove/clear.
- Add an update-only VPS helper that restores direct first, verifies the pinned Shell hash, atomically replaces the manager, and re-enables WARP only if it was enabled before the update.


## 1.5.0 — Web installer SHA-256 / SSH-disconnect hotfix
- Initialize the expected SHA-256 value inside the generated POSIX shell runner before `set -u` reads it; report both expected and actual digests on mismatch.
- Keep SHA-256 enforcement strict and explain that the matching shell file must be published to GitHub `main` with the matching page.
- Add a cache-busting raw URL version token.
- Launch the installation runner with `nohup`, redirect stdin/stdout/stderr, and persist a log and exit-status file under `/var/log/sb-manager-installer/`; the install continues after SSH SIGHUP/disconnect.
- Ignore SIGHUP in the detached installer process; retain INT/TERM rollback behavior.
- Fix rollback cleanup so a backup that could not be restored is preserved rather than subsequently deleted.
- Add tests for both nested shell-script syntax, rendered command contents, mismatch diagnostics, and detached execution.


## 1.5.0 — WARP split-routing outage hotfix
- Never ignore failures when setting Cloudflare WARP Local Proxy mode or proxy port; never run `connect` unless MASQUE, WarpProxy mode and the configured port are verified.
- Disconnect any pre-existing WARP session before switching modes, preventing an old full-tunnel session from replacing the VPS default route.
- Require a real SOCKS5 health check through `127.0.0.1:40000` and Cloudflare trace (`warp=on/plus`) before enabling split routing.
- Route only TCP traffic for explicit domain suffixes; leave UDP/QUIC, DNS and unmatched domains on the original direct route.
- Use current sing-box route action syntax (`action: route`, `outbound: warp-proxy`) and explicitly set `route.final: direct`.
- Add exact-domain plus dot-boundary suffix matching, preventing suffix false positives such as `notexample.com`.
- Fail open to direct routing when the WARP local proxy health check fails; add `sb-manager warp recover` to disconnect a possible full tunnel and restore direct routing.
- Make WARP state updates transactional with sing-box config validation/restart rollback; add regression tests for TCP-only routing, direct fallback, proxy-mode enforcement and recovery.


## 1.5.0 maintenance update
- Ignore SIGHUP after acquiring the manager lock so an active operation is not killed solely because the SSH transport closes.
- Add Debian/Ubuntu Cloudflare WARP installation and SOCKS proxy-mode management commands.
- Add persistent custom domain-suffix routing commands (`sb-manager domain add|remove|list|clear`).
- Add sing-box `warp-proxy` SOCKS outbound and route only configured suffixes through it.
- Add regression coverage for WARP route generation and SSH HUP handling.

# CHANGELOG

## 1.5.0 — Node address-family selection
- Add three mutually exclusive web choices: IPv4 + IPv6 dual-stack (default), IPv4-only, and IPv6-only.
- Carry `node_ip_mode` in Schema 11 and persist it in manager.json; older configurations default to dual-stack.
- Filter explicit IPv4 / IPv6 node links and client profiles without changing server listeners or protocol inbounds.
- Enforce required source-address families for IP-based protocols; independently auto-detect missing addresses and fail closed when the requested family is unavailable.
- Keep domain-based TLS endpoints as domain names and explain that client DNS decides A / AAAA resolution.
- Add regression tests for mode filtering, validation, and Snell / AnyTLS+Reality client profiles.


## 1.4.9 — Existing protocol preservation / replacement policy
- Add two explicit web UI choices: preserve previously installed, unselected protocols (default), or replace the installed protocol set with only the current selection.
- Carry the policy in Schema 10 configuration and validate it server-side; older schemas retain their previous replacement-sync behavior.
- Preserve old ports, credentials, origin addresses, Argo tunnel settings, TLS certificate identity and Reality SNI where required.
- Refuse unsafe changes to shared TLS domain or Reality SNI when an unselected old protocol must remain active.
- Add policy regression tests and update the pinned web installer version/SHA-256.


## 1.4.8 — Snell v6 and compact protocol/port layout
- Add Snell v6 inbound support using sing-box 1.14.0+; enforce the minimum core version only when Snell v6 is selected.
- Generate a random 32-byte PSK, support `default` and `unshaped` modes, persist Snell port/mode/PSK safely, and include the protocol in add/remove/edit/port-history flows.
- Generate protected sing-box client JSON profiles for the primary server address and optional IPv6 address; files are mode 0600 and no non-standard `snell://` link is fabricated.
- Upgrade web configuration to Schema 9 while retaining Schema 5–8 compatibility.
- Place each protocol checkbox, name, and port input on one compact row; refresh the static UI with a light, responsive layout and Snell mode selection.
- Add Snell v6 minimum-version, client-profile, port-collision, HTML layout, and installer-integrity regression tests.
- Document ZIP extraction/testing commands, GitHub Pages publishing steps, client import, required fields, PSK handling, and IPv6-only limitations.


## 1.4.7 — NaiveProxy URI, TLS and client compatibility
- Generate standard `naive+https://` links with the certificate domain as the URI host; remove the unsupported `?sni=` query from Naive links.
- Emit one domain-based Naive node instead of duplicate IP-literal links for IPv4 and IPv6.
- Set the Naive inbound TLS server name and explicitly advertise HTTP/2 ALPN (`h2`) over TCP.
- Generate separate sing-box client profiles: TCP-only and UDP-over-TCP v2; both use the certificate domain for dialing and TLS verification.
- Expand Naive diagnostics to validate certificate hostname/expiry/key pairing, TCP listener, local TLS + HTTP/2 ALPN, and A/AAAA resolution against configured origin addresses.
- Add regression tests for Naive URI generation, client JSON profiles, TLS/ALPN configuration, and IPv6/DNS diagnostics.
- Keep IPv6-only behavior explicit: NAT64 egress does not provide IPv4 inbound reachability.


## 1.4.6 — NAT64 egress and HTTP-01 521 diagnostics
- Add IPv6-forced NAT64 outbound checks against IPv4-only endpoints; report the translated IPv4 egress address separately and never treat it as an inbound origin address.
- Stream ACME HTTP-01 output while recording its exit status and preserving a private diagnostic log on failure.
- Detect Cloudflare HTTP 521 / 522 responses and print targeted DNS AAAA, origin IPv6, TCP/80, firewall, proxy-mode, and DNS-01 guidance.
- Explain that NAT64 egress does not provide public IPv4 ingress and cannot repair an HTTP-01 521.
- Install Debian Cron, socat, and acme.sh without optional recommendations to avoid unnecessary mail transport packages.
- Add regression coverage and synchronize web version, feature markers, and SHA-256 pin.

## 1.4.5 — installer preflight diagnostics
- Replace silent `grep`-based preflight exits with explicit, step-specific diagnostics.
- Report the expected web version and actual GitHub Shell version when they differ.
- Report expected and actual SHA-256 values on integrity mismatch.
- Add a cache-busting version query to the raw Shell download URL.
- Require a dedicated installer-diagnostics feature marker before manager replacement.
- Add regression checks for the diagnostics and generated POSIX install command.

## 1.4.4 — resilient ACME bootstrap
- Retry the official acme.sh source through both GitHub archive and codeload endpoints.
- Fall back to Debian/Ubuntu APT or Alpine APK packages when official source downloads are unreachable.
- Install distro-packaged acme.sh into the same `/root/.acme.sh/` home with `--nocron`, preserving the manager-owned renewal cron behavior.
- Validate the distro package file tree, including the DNS API directory, before accepting it.
- Add regression tests that simulate blocked GitHub access and successful Debian APT / Alpine APK fallback.
- Update web installer version and exact SHA-256 pin.

## 1.4.3 — concurrency, cron ownership and installer integrity
- Add a manager-wide PID lock to prevent concurrent manager invocations from racing configuration, service, and state updates; recover stale PID locks safely.
- Require an OpenRC runtime directory in addition to `rc-service` / `rc-update` binaries before selecting OpenRC.
- Wrap newly-created ACME renewal cron entries in explicit SB-MANAGER markers; uninstall removes only the marked block.
- Preserve legacy unmarked acme.sh cron entries during uninstall because their ownership cannot be established safely.
- Roll back a newly-created per-domain acme.sh configuration after a failed first-time Cloudflare DNS-01 issuance or certificate installation.
- Pin the exact 1.4.3 Shell artifact SHA-256 in the web generator; verify the version marker and POSIX shell syntax before installation.
- Stage the new manager binary in `/usr/local/sbin`, atomically replace the active file, and restore the prior manager if the web-config installation fails or exits before success.
- Add regression tests for locks, OpenRC runtime detection, ACME credential rollback, Cron ownership, and web installer integrity.

## 1.4.2 — stability, compatibility and rollback hardening
- Treat web Schema 8 like Schema 7 for strict manual-port collision and occupied-port validation.
- Reserve all manually selected ports before random allocation so earlier random choices cannot take later manual ports.
- Back up active certificate/key files before ACME installation and restore them if installation, permissions, or final validation fail.
- Make the ACME reload hook validate the committed hostname, certificate expiry, and certificate/private-key match before restarting sing-box.
- Stage and validate manual certificate imports before replacing the active pair; restore the previous pair on failure.
- Compare extracted public-key PEM values only after both OpenSSL commands succeed; avoid false success from failed pipelines.
- Detect the active systemd/OpenRC manager rather than assuming that an installed `systemctl` binary means systemd is running.
- Start cron under Debian OpenRC as well as Debian systemd and Alpine OpenRC.
- Add bounded network/ACME operations for core downloads, ACME bootstrap, default CA setup, and certificate installation.
- Create config/state/node/client and Cloudflare credential temporary files with restrictive permissions from the start.
- Make a blank Cloudflare Zone ID input retain the current ID as documented; `-` explicitly clears it for automatic lookup.
- Improve browser downloads and expand tests for BusyBox ash, Schema 8 port handling, key mismatch, ACME rollback, and certificate reload decisions.

## 1.4.1 — HTTP-01 existing-certificate reuse fix
- Fix the HTTP-01 installer treating acme.sh's "not due for renewal" result (exit status 2) as a fatal issuance error.
- Accept acme.sh exit status 0 (issued/renewed) and 2 (skipped because renewal is not due); reject all other statuses.
- For exit status 2, require the existing ECC full chain and private key, then validate PEM readability, hostname, expiry, and certificate/private-key match before reuse.
- Install the validated certificate through acme.sh `--install-cert`, set sing-box ownership/modes, and validate the installed pair again.
- Add a 300-second timeout to the ACME issue operation.
- Remove the premature TCP/80 busy-port rejection: if acme.sh skips renewal, no HTTP-01 challenge is required. When renewal is actually due, acme.sh performs the challenge and reports any bind/validation error.
- Add behavioral regression tests for success, no-renewal reuse, genuine ACME failure, missing key, hostname mismatch, and busy TCP/80 during no-renewal reuse.

## 1.4.0 — carried forward
- Remove Cloudflare DNS root zone, DNS API token, Zone ID and account-email fields from the web form.
- Set web TLS certificate issuance to Let's Encrypt HTTP-01. Public TCP/80 must reach the VPS when a challenge is required.
- Rename node identifier to node prefix and change node naming to `prefix-family-address-protocol`.
- Keep backward compatibility for existing `node_label` state values.
- Bump web config schema to 8 and require matching shell marker in generated SSH command.
- Fix Shadowsocks 2022 SIP002 share URI encoding, including URL-safe Base64 userinfo and bracketed IPv6 hosts.
- Snell remains unimplemented in the supplied Shell source; no fake Snell node is emitted.
