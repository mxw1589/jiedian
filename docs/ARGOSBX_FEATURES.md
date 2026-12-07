# ArgosBX feature reference and Jiedian implementation scope

Date: 2026-12-07
Jiedian release: 1.5.34

## Upstream reference

- Project: https://github.com/yonggekkk/argosbx
- Script: https://raw.githubusercontent.com/yonggekkk/argosbx/main/argosbx.sh
- Upstream license: GPL-3.0 (see https://github.com/yonggekkk/argosbx/blob/main/LICENSE)

This release uses the upstream project as a feature and configuration reference. It does not bundle or execute `argosbx.sh`, and does not copy its installer implementation. Jiedian's own manager, state model, configuration builder, subscription exporter, and rollback flow remain the implementation base. Protocol and routing configuration is implemented against the sing-box configuration model.

## Feature mapping

| Requested feature | Jiedian 1.5.34 implementation |
|---|---|
| NaiveProxy | Existing NaiveProxy inbound retained. `naive+https://` links and Naive-only subscription retained. IP+SNI sing-box JSON remains available as a separate mode. |
| TUIC | New TUIC v5 inbound over QUIC/UDP, shared TLS certificate, generated UUID/password, BBR/CUBIC/New Reno selection, 0-RTT disabled. Exported as `tuic://`, `tuic.txt`, `tuic.json`, full sing-box JSON, and Mihomo YAML. |
| WARP IP outbound | New sing-box WireGuard Endpoint generated from the manager's WGCF profile. Enabling it sets `route.final` to `warp-out` and uses Cloudflare DoT via the same WARP endpoint. It affects traffic entering sing-box, not the VPS host's own SSH/system traffic. |

## Operational constraints

- TUIC requires UDP reachability at the configured VPS port. Open both the host firewall and provider security-group UDP rule. Ordinary Cloudflare orange-cloud HTTP proxying does not proxy arbitrary TUIC UDP/QUIC traffic; use a direct VPS address/domain for TUIC.
- The WARP Endpoint installer currently requires Debian/Ubuntu with systemd because it reuses the existing WGCF/WireProxy installation path.
- WARP global outbound and the existing WARP domain-suffix SOCKS routing are mutually exclusive. The manager refuses to build a mixed configuration.
- The WARP private key is stored in a root-only state file and copied into the sing-box configuration needed by the daemon. Do not publish either file or the generated server state.
- The WARP endpoint configuration is syntax-tested and exercised through the manager's `build_config` test harness. A real WARP handshake and public-IP check still require deployment on the user's VPS.

## Useful commands

```sh
# Add TUIC through the manager's add-protocol selection, then view its URI:
sb-manager nodes tuic-copy

# WARP global exit:
sb-manager warp outbound enable
sb-manager warp outbound status
sb-manager warp outbound disable
```

After connecting a client through the WARP-enabled server, verify the actual egress using `https://www.cloudflare.com/cdn-cgi/trace`; look for `warp=on`.

## Jiedian 1.5.34 share-export reliability fix

NaiveProxy and TUIC share-link display no longer depends exclusively on an installed subscription helper being at the exact manager hash. If the bundled or installed helper is missing or stale, the manager has a small local fallback exporter that reads the protected manager state and validates credentials, ports, TLS domain, and numeric origin addresses before emitting URIs. Naive dual-stack nodes emit one DNS-domain URI (`naive+https://`) because the URI hostname is also the TLS identity; TUIC emits per-address-family `tuic://` links. This fallback does not alter server configuration or subscription-service state.
