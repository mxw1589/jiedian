#!/usr/bin/env python3
from pathlib import Path
import hashlib, json, re, subprocess
ROOT=Path(__file__).resolve().parents[1]
shell=(ROOT/'sb-manager-debian-alpine.sh').read_text(encoding='utf-8')
release=json.loads((ROOT/'release.json').read_text(encoding='utf-8'))
actual=hashlib.sha256((ROOT/'sb-manager-debian-alpine.sh').read_bytes()).hexdigest()
assert re.fullmatch(r'\d+\.\d+\.\d+', release['version'])
assert release['sha256']==actual
assert release['manager_url']=='https://raw.githubusercontent.com/mxw1589/jiedian/main/sb-manager-debian-alpine.sh'
assert re.search(r'^# PROJECT_VERSION=(\S+)$', shell, re.M).group(1)==release['version']
assert 'manager_show_version()' in shell
assert 'manager_update()' in shell
assert 'if [ "${1:-}" = update ]; then' in shell
assert 'if [ "${1:-}" = version ]' in shell
assert 'sb-manager update --check' in (ROOT/'README.md').read_text(encoding='utf-8')
assert 'sb-manager subscription update' in (ROOT/'README.md').read_text(encoding='utf-8')
assert 'sb-manager subscription rotate' in (ROOT/'README.md').read_text(encoding='utf-8')
assert "25) manager_update install && subscription_update ;;" in shell
assert "26) rotate_subscription_address ;;" in shell
assert 'subscription_update() (' in shell and 'rotate_subscription_address() {' in shell
push_script = (ROOT/'一键push到github.bat').read_text(encoding='utf-8')
assert 'git merge --no-edit --no-overwrite-ignore FETCH_HEAD' in push_script
assert 'git merge --no-edit --no-overwrite-ignore -X ours FETCH_HEAD' in push_script
assert 'git merge --abort' in push_script
assert 'no force push was attempted' in push_script
assert 'Non-conflicting GitHub changes were retained' in push_script
subprocess.run(['sh','-n',str(ROOT/'sb-manager-debian-alpine.sh')],check=True)
print('PASS: CLI version/update command, release manifest version and SHA-256, and shell syntax')
