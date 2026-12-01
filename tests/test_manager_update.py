#!/usr/bin/env python3
from pathlib import Path
import hashlib, json, re, subprocess
ROOT=Path(__file__).resolve().parents[1]
shell=(ROOT/'sb-manager-debian-alpine.sh').read_text(encoding='utf-8')
html=(ROOT/'index.html').read_text(encoding='utf-8')
release=json.loads((ROOT/'release.json').read_text(encoding='utf-8'))
actual=hashlib.sha256((ROOT/'sb-manager-debian-alpine.sh').read_bytes()).hexdigest()
assert release['version']=='1.5.7'
assert release['sha256']==actual
assert release['manager_url']=='https://raw.githubusercontent.com/mxw1589/jiedian/main/sb-manager-debian-alpine.sh'
assert '# PROJECT_VERSION=1.5.7' in shell
assert 'manager_show_version()' in shell
assert 'manager_update()' in shell
assert 'if [ "${1:-}" = update ]; then' in shell
assert 'if [ "${1:-}" = version ]' in shell
assert 'sb-manager update --check' in (ROOT/'README.md').read_text(encoding='utf-8')
assert f'const EXPECTED_VERSION="1.5.7";' in html
assert f'const EXPECTED_SHA256="{actual}";' in html
subprocess.run(['sh','-n',str(ROOT/'sb-manager-debian-alpine.sh')],check=True)
print('PASS: CLI version/update command, release manifest SHA-256, version pin and shell syntax')
