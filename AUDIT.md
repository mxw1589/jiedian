# 1.5.0 Verification / Audit

## Scope

This release extends Jiedian Manager 1.4.9. It adds explicit node address-family selection (`node_ip_mode`), upgrades the web configuration to schema 11, and retains the existing protocol policy, Snell v6, and NaiveProxy features.

## Snell v6 implementation

- Official sing-box documentation identifies Snell inbound and outbound as available since sing-box 1.14.0. The installer therefore checks for 1.14.0+ when Snell v6 is selected and keeps the existing 1.13.0+ baseline for other current protocols.
- The server inbound uses `type: snell`, `version: 6`, `psk`, and `mode`; the port participates in validation and port history.
- A 32-byte random PSK is generated on the server. Only `default` and `unshaped` are offered; `unsafe-raw` is intentionally excluded.
- sing-box client JSON is generated with the configured server address, port, version, PSK, and mode. The files are written with mode 0600. No undocumented share URI is emitted.
- The client JSON uses a local mixed inbound at `127.0.0.1:2080` and routes its final outbound through Snell v6. Existing client profiles should be merged rather than overwritten.
- Snell v6 is treated as a TCP listener. IPv6-only hosts remain reachable only from client networks with IPv6 connectivity unless a separate IPv4 gateway/NAT path is provided.

## Web UI and configuration

- This release upgrades to Schema 11 with `node_ip_mode` (`dual`, `ipv4`, or `ipv6`), while retaining Schema 10 `protocol_policy` (`preserve` or `replace`) and backward compatibility with schemas 5–10.
- Schema 9 originally added `protocols.snell_v6`, `ports.snell_v6`, and `snell_v6_mode`; this release retains that feature.
- The preserve / replace choice is rendered as two accessible button controls, defaulting to preserve.
- Each protocol checkbox/name and its port field share one row. The page remains light-themed and collapses to a single-column layout on narrow screens.
- The installer requires the `WEB_CONFIG_SCHEMA=11`, `WEB_PROTOCOL_POLICY=1`, and `WEB_NODE_IP_MODE=1` markers, the Snell v6 marker, exact project version, valid POSIX shell syntax, and a pinned SHA-256 before replacing the manager.

## Verification performed

The automated suite is intended to cover:
- POSIX `sh`, dash, BusyBox ash, and inline JavaScript syntax.
- HTML IDs and JavaScript DOM references.
- Existing project regressions for NaiveProxy, HTTP-01, NAT64 diagnostics, credentials, rollback, Cron ownership, locking, and service manager detection.
- Snell v6 version gate (1.13.x rejected; 1.14.0+ accepted).
- Snell v6 client JSON fields, IPv6 literal handling, PSK length, and file mode 0600.
- Schema 9 Snell port assignment and cross-protocol duplicate rejection; Schema 10 policy validation and preserve / replace behavior.
- Node IPv4/IPv6 mode filtering, independent address detection, and Snell / AnyTLS+Reality client profile generation.
- OpenSSL 3.x `-checkhost` output verification for certificate hostname matching across `check_cert_pair`, ACME reload hook, DNS-01 reuse, and Naive diagnostics.
- Non-interactive `apt-get` (`DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l`) to avoid unexpected service restarts on Ubuntu/Debian.
- Web installer exact Shell SHA-256 and version pin.

## Verification boundary

Automated local tests do not establish live connectivity from the user's VPS, client-app compatibility on every platform, real throughput, or external firewall/NAT reachability. Before production use, run the installed sing-box `check` command and test a client from an independent IPv6-capable network. A VPS with IPv6-only service cannot directly accept connections from IPv4-only clients.

## Existing protocol policy

- The web UI defaults to `preserve`. Existing enabled protocols not selected in the new web form remain enabled; selected protocols can be added or updated.
- `replace` retains the previous synchronization behavior: only selected protocols remain enabled.
- The policy is validated in the server-side shell manager, not trusted solely to the browser.
- Existing ports and credentials are loaded from protected manager state and reused for preserved protocols.
- Shared TLS domain/certificate mode and shared Reality SNI are retained when an unselected old protocol depends on them. Incompatible user changes fail closed rather than silently modifying preserved nodes.
- Older schema 5–9 configurations continue to follow their previous behavior; schema 10 requires an explicit `preserve` or `replace` value.

The test suite verifies policy selection, server-side union behavior, preservation of shared settings, replace-mode behavior, and the browser installer version/SHA pin.

## Node address-family selection

- Schema 11 requires `node_ip_mode` to be exactly `dual`, `ipv4`, or `ipv6`; Schema 5–10 remains accepted and defaults to `dual`.
- The selected mode is stored in manager.json and reused when nodes are regenerated.
- Explicit IP literal node endpoints are filtered by address family. Domain endpoints remain domains because DNS and TLS/SNI semantics cannot be reliably forced by a generic share URI.
- Dual-stack mode requires both source address families for protocols that emit direct IP nodes; IPv4-only and IPv6-only require the corresponding address.
- Missing source address families are detected independently, so a user-supplied IPv4 does not prevent automatic IPv6 detection and vice versa.
- The setting does not change inbound listen addresses, listener ports, routing, firewall rules, or the VPS network stack.
- Snell v6 and AnyTLS + Reality client JSON profiles follow the selected mode; dual-stack creates a primary profile plus a separate IPv6 profile when applicable.


## WARP split-routing outage fix (1.5.0 hotfix)

The previous WARP installer ignored failures from `warp-cli mode proxy` and `warp-cli proxy port`, then continued to `warp-cli connect`. If Local Proxy mode was not successfully selected, that could connect WARP in its full-device tunnel mode and alter the VPS default route. The previous generated sing-box rule also routed UDP/QUIC to the local SOCKS proxy, despite Local Proxy being intended for app-level HTTP/SOCKS proxy traffic.

The hotfix now:
- Disconnects any prior WARP session before changing modes.
- Requires MASQUE, verifies `WarpProxy` mode and the exact local proxy port, and only then connects.
- Performs a real SOCKS5 trace health check before enabling split routing.
- Routes TCP only; leaves UDP/QUIC, DNS, and unmatched domains on the direct path.
- Uses current sing-box route action syntax and explicitly sets `route.final` to `direct`.
- Omits WARP routes during config regeneration when the local proxy health check fails.
- Adds automatic route disabling after failed reconnect and `sb-manager warp recover` for emergency restoration.


## Web installer SHA-256 and SSH-disconnect fix (1.5.0 installer hotfix)

The generated command previously compared the downloaded Shell file against the JavaScript constant, but its failure diagnostic also expanded `$EXPECTED_SHA256` as a Shell variable. Because the generated runner uses `set -u` and had not initialized that Shell variable, a genuine SHA mismatch was followed by `EXPECTED_SHA256: parameter not set`, obscuring the actual expected and downloaded hashes.

The installer generator now:
- Assigns the web-pinned version, SHA-256 and raw URL to explicit Shell variables before the preflight.
- Prints both complete SHA-256 values on mismatch and exits before replacing `/usr/local/sbin/sb-manager`.
- Uses a cache-busting raw URL token; the matching `index.html` and `sb-manager-debian-alpine.sh` still must both be published to GitHub `main`.
- Writes a temporary installer runner, starts it with `nohup`, redirects all streams, and records a log plus exit status in `/var/log/sb-manager-installer/`. The detached runner ignores SIGHUP so an SSH disconnect does not terminate the install.
- Preserves the old manager backup if restoration itself fails; successful restoration or successful installation cleans up the backup.
- Tests the rendered outer and inner shell scripts and simulates a stale GitHub file to verify that both hashes are shown and the manager replacement is not reached.
