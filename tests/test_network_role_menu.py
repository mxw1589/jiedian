from pathlib import Path
import subprocess
ROOT=Path(__file__).resolve().parents[1]
manager=(ROOT/'sb-manager-debian-alpine.sh').read_text()
required=['network_tools_menu()','network_tools_command()','network_run_tool()','network_ensure_tools()','JIEDIAN_NETWORK_TOOLS_B64','network_tools_menu ;;','31. 中转 / 落地部署中心','network_tools_command "$@"','xray-relay.sh','xray-relay-multi.sh','xray-info','xray-delete','xray-uninstall','multi-network','WEB_MULTI_RELAY_PROFILES=1','13. 多中转 / 多落地管理','1.5.48']
for token in required: assert token in manager, token
scripts=['deploy_nat_relay.sh','deploy_nat_landing.sh','deploy_ss2022_landing.sh','deploy_landing.sh','deploy_relay.sh','xray-relay.sh','xray-relay-multi.sh','jiedian-multi-network.sh']
for name in scripts:
 p=ROOT/name
 assert p.is_file(), name
 subprocess.run(['sh','-n',str(p)],check=True)
 subprocess.run(['dash','-n',str(p)],check=True)
 subprocess.run(['sh',str(p),'--help'],check=True,stdout=subprocess.DEVNULL)
for name in ('deploy_nat_relay.sh','deploy_nat_landing.sh','deploy_ss2022_landing.sh'):
 subprocess.run(['sh',str(ROOT/name),'--self-test'],check=True,stdout=subprocess.DEVNULL)
ss=(ROOT/'deploy_ss2022_landing.sh').read_text()
for token in ['2022-blake3-aes-128-gcm','listen_port']:
 assert token in ss
for name in ('xray-relay.sh','xray-relay-multi.sh'):
 text=(ROOT/name).read_text()
 assert "XRAY_VERSION='v26.10.31'" in text
 assert "CONFIG_FILE=\"$CONFIG_DIR/config.json\"" in text
assert 'install -m 0700 "$ROOT/$tool" "$NETWORK_TARGET_DIR/$tool"' in (ROOT/'scripts/update-manager-preserve.sh').read_text()
assert 'xray-relay.sh xray-relay-multi.sh jiedian-multi-network.sh' in (ROOT/'scripts/update-manager-preserve.sh').read_text()
assert (ROOT/'jiedian-multi-network.py').is_file()
subprocess.run(['python3','-m','py_compile',str(ROOT/'jiedian-multi-network.py')],check=True)
subprocess.run(['sh',str(ROOT/'jiedian-multi-network.sh'),'self-test'],check=True,stdout=subprocess.DEVNULL)
installer=(ROOT/'install_jiedian_1.5.48.sh').read_text()
assert "VERSION='1.5.48'" in installer
assert 'network_tools_menu()' in installer
assert 'xray-relay.sh xray-relay-multi.sh jiedian-multi-network.sh' in installer
assert (ROOT/'install-config/jiedian-1.5.48-preserve.json').is_file()
assert (ROOT/'install-config/jiedian-1.5.48-replace.json').is_file()
print('PASS: integrated network-role menu, Xray single/multi relay CLI routes, helper deployment and versioned installer')
