#!/bin/sh
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
js_tmp=""
exec_tmpdir=""
cleanup() {
  [ -z "$js_tmp" ] || rm -f "$js_tmp"
  [ -z "$exec_tmpdir" ] || rm -rf "$exec_tmpdir"
}
trap cleanup EXIT HUP INT TERM
probe_dir="${TMPDIR:-/tmp}"
probe_file="$probe_dir/.jiedian-exec-probe-$$"
if ( printf '%s\n' '#!/bin/sh' 'exit 0' > "$probe_file" && chmod 0700 "$probe_file" && "$probe_file" ) 2>/dev/null; then
  rm -f "$probe_file"
else
  rm -f "$probe_file" 2>/dev/null || true
  exec_tmpdir="$ROOT/.jiedian-test-tmp-$$"
  mkdir -p "$exec_tmpdir"
  chmod 0700 "$exec_tmpdir"
  TMPDIR="$exec_tmpdir"
  export TMPDIR
fi
sh -n "$ROOT/sb-manager-debian-alpine.sh"
echo "PASS: POSIX sh syntax"
if command -v busybox >/dev/null 2>&1; then
  busybox sh -n "$ROOT/sb-manager-debian-alpine.sh"
  echo "PASS: BusyBox ash syntax"
fi
if command -v dash >/dev/null 2>&1; then
  dash -n "$ROOT/sb-manager-debian-alpine.sh"
  echo "PASS: dash syntax"
fi
if command -v node >/dev/null 2>&1; then
  js_tmp="${TMPDIR:-/tmp}/jiedian-index-check-$$.js"
  sed -n '/^<script>$/,/^<\/script>$/p' "$ROOT/index.html" | sed '1d;$d' > "$js_tmp"
  node --check "$js_tmp"
  rm -f "$js_tmp"
  js_tmp=""
  echo "PASS: JavaScript syntax"
else
  echo "SKIP: node not installed; JavaScript syntax test skipped"
fi
sh "$ROOT/tests/test-node-export.sh"
python3 "$ROOT/tests/test_two_hop_deploy.py"
python3 "$ROOT/tests/test_nat_universal_deploy.py"
python3 "$ROOT/tests/test_project.py"
python3 "$ROOT/tests/test_ports.py"
python3 "$ROOT/tests/test_http01.py"
python3 "$ROOT/tests/test_acme_ec384_policy.py"
python3 "$ROOT/tests/test_reload_hook.py"
python3 "$ROOT/tests/test_manual_cert.py"
python3 "$ROOT/tests/test_cf_credentials.py"
python3 "$ROOT/tests/test_acme_conf_rollback.py"
python3 "$ROOT/tests/test_acme_bootstrap.py"
python3 "$ROOT/tests/test_nat64_http01_diagnostics.py"
python3 "$ROOT/tests/test_naive.py"
python3 "$ROOT/tests/test_naive_config_sanitizer.py"
python3 "$ROOT/tests/test_share_uri_fallback.py"
python3 "$ROOT/tests/test_snell_v6.py"
python3 "$ROOT/tests/test_tuic.py"
python3 "$ROOT/tests/test_tsubasa_integration.py"
python3 "$ROOT/tests/test_warp_outbound.py"
python3 "$ROOT/tests/test_protocol_policy.py"
python3 "$ROOT/tests/test_node_batches.py"
python3 "$ROOT/tests/test_node_ip_mode.py"
python3 "$ROOT/tests/test_cron_management.py"
python3 "$ROOT/tests/test_manager_lock.py"
python3 "$ROOT/tests/test_service_manager.py"
python3 "$ROOT/tests/test_web_installer_integrity.py"
python3 "$ROOT/tests/test_install_preset.py"
python3 "$ROOT/tests/test_install_preserve_default.py"
python3 "$ROOT/tests/test_argo_tunnel.py"
python3 "$ROOT/tests/test_cli_nodes_and_argo_recovery.py"
python3 "$ROOT/tests/test_ws_tls_argo_connectivity.py"
python3 "$ROOT/tests/test_ip_subscription.py"
python3 "$ROOT/tests/test_tsubasa_subscription.py"
python3 "$ROOT/tests/test_subscription_update.py"

python3 "$ROOT/tests/test_warp_routing.py"
python3 "$ROOT/tests/test_domain_suffix_batch.py"
python3 "$ROOT/tests/test_domain_split_updater.py"
python3 "$ROOT/tests/test_local_update_preserve.py"
python3 "$ROOT/tests/test_update_lock.py"
python3 "$ROOT/tests/test_tcp_tune.py"

python3 "$ROOT/tests/test_manager_update.py"
python3 "$ROOT/tests/test_core_update.py"
python3 "$ROOT/tests/test_debian_apt.py"

python3 "$ROOT/tests/test_wireproxy_backend.py"
python3 "$ROOT/tests/test_wireproxy_endpoint_family.py"

python3 "$ROOT/tests/test_cf_diagnostics.py"

python3 "$ROOT/tests/test_network_role_menu.py"

python3 "$ROOT/tests/test_network_tools_embedded.py"

python3 "$ROOT/tests/test_relay_protocol_coverage.py"

python3 "$ROOT/tests/test_health_failover_1550.py"

python3 "$ROOT/tests/test_quick_start_two_hop.py"
