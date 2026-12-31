#!/usr/bin/env python3
from pathlib import Path
import hashlib, json, re, shutil, subprocess, tempfile
ROOT=Path(__file__).resolve().parents[1]
shell=(ROOT/'sb-manager-debian-alpine.sh').read_text(encoding='utf-8')
release=json.loads((ROOT/'release.json').read_text(encoding='utf-8'))
actual=hashlib.sha256((ROOT/'sb-manager-debian-alpine.sh').read_bytes()).hexdigest()
assert re.fullmatch(r'\d+\.\d+\.\d+', release['version'])
assert release['sha256']==actual
assert release['manager_url']=='https://raw.githubusercontent.com/mxw1589/jiedian/main/sb-manager-debian-alpine.sh'
assert re.search(r'^# PROJECT_VERSION=(\S+)$', shell, re.M).group(1)==release['version']
assert 'manager_show_version()' in shell
assert 'manager_update() (' in shell
assert 'if [ "${1:-}" = update ]; then' in shell
assert 'if [ "${1:-}" = version ]' in shell
assert 'sb-manager update --check' in (ROOT/'README.md').read_text(encoding='utf-8')
assert 'sb-manager subscription update' in (ROOT/'README.md').read_text(encoding='utf-8')
assert 'sb-manager subscription rotate' in (ROOT/'README.md').read_text(encoding='utf-8')
assert "28) update_and_apply || true ;;" in shell
assert "27) manager_update --check || true ;;" in shell
assert "5) rotate_subscription_address || true ;;" in shell
assert 'subscription_update() (' in shell and 'rotate_subscription_address() {' in shell
push_script = (ROOT/'一键push到github.bat').read_text(encoding='utf-8')
assert 'git clone --branch main --single-branch' in push_script
assert 'git pull --rebase origin main' in push_script
assert 'git push -u origin main' in push_script
assert 'No force-push was used' in push_script
subprocess.run(['sh','-n',str(ROOT/'sb-manager-debian-alpine.sh')],check=True)

# Exercise the real command dispatch and atomic replacement with isolated
# paths. Network and service calls are substituted by local fixtures.
with tempfile.TemporaryDirectory(prefix='jiedian-manager-update-') as directory:
    work = Path(directory)
    source = work / 'downloaded-manager.sh'
    installed = work / 'sb-manager'
    state = work / 'manager.json'
    manifest = work / 'fixture-release.json'
    candidate = work / 'fixture-manager.sh'
    old_manager = b'#!/bin/sh\n# PROJECT_VERSION=9.0.0\n'
    new_manager = (
        b'#!/bin/sh\n# PROJECT_VERSION=9.0.1\n'
        b'printf "%s\\n" "Jiedian Manager 9.0.1"\n'
    )
    source.write_bytes((shell.rsplit('\nmain "$@"', 1)[0].replace(
        '/etc/debian_version', './debian_version'
    ) + '''
STATE_FILE="$PWD/manager.json"
PATH="$PWD:$PATH"
export PATH
need_root() { :; }
acquire_manager_lock() {
    [ ! -e "$PWD/busy" ] || err 'test manager lock already held'
    test_locked=1
}
backup_existing_install() { :; }
manager_state_is_valid() { [ "$(cat "$STATE_FILE")" = saved ]; }
load_state() { :; }
derive_runtime_needs() { :; }
detect_service_manager() { :; }
resolve_sing_box_binary() { printf '%s\\n' /usr/bin/sing-box; }
install_wizard() { printf '%s\\n' fresh; }
overlay_install() {
    [ "$test_locked" = 1 ]
    printf '%s\\n' overlay
}
install_web_config() {
    [ "$test_locked" = 1 ]
    cmp "$0" "$PWD/sb-manager"
    [ "$1" != fail ] || err 'test invalid web config'
    [ -f "$STATE_FILE" ] && overlay_install || install_wizard
}
curl() {
    while [ "$#" -gt 0 ]; do
        case "$1" in
            -o) shift; test_output=$1 ;;
            https://*) test_url=$1 ;;
        esac
        shift
    done
    case "$test_url" in
        */release.json) cp fixture-release.json "$test_output" ;;
        */sb-manager-debian-alpine.sh\\?v=*) cp fixture-manager.sh "$test_output" ;;
        *) return 1 ;;
    esac
}
main "$@"
''').encode('utf-8'))
    (work / 'debian_version').touch()
    installed.write_bytes(old_manager)
    installed.chmod(0o700)

    def run(*args):
        return subprocess.run(
            ['sh', source.name, *args], cwd=work, capture_output=True,
            encoding='utf-8',
        )

    # A command without its state must never start a web or interactive
    # first install. Failed validation and lock acquisition leave the old
    # executable in place.
    for args in ((), ('install',), ('install-web-config', 'valid')):
        result = run(*args)
        assert result.returncode != 0 and '缺少现有 manager.json' in result.stderr
        assert 'fresh' not in result.stdout and installed.read_bytes() == old_manager
    state.write_bytes(b'saved\n')
    (work / 'busy').touch()
    result = run('install-web-config', 'valid')
    assert result.returncode != 0 and 'test manager lock already held' in result.stderr
    assert installed.read_bytes() == old_manager
    (work / 'busy').unlink()
    result = run('install-web-config', 'fail')
    assert result.returncode != 0 and 'test invalid web config' in result.stderr
    assert installed.read_bytes() == old_manager
    assert state.read_bytes() == b'saved\n'
    result = run()
    assert result.returncode == 0 and result.stdout.strip() == 'overlay', result.stderr
    assert installed.read_bytes() == source.read_bytes() and state.read_bytes() == b'saved\n'
    installed.write_bytes(old_manager)
    result = run('install-web-config', 'valid')
    assert result.returncode == 0 and result.stdout.strip() == 'overlay', result.stderr
    assert installed.read_bytes() == source.read_bytes() and state.read_bytes() == b'saved\n'
    assert not list(work.glob('sb-manager.new.*')) and not list(work.glob('sb-manager.restore.*'))

    if shutil.which('jq'):
        installed.write_bytes(old_manager)
        candidate.write_bytes(new_manager)
        manifest.write_bytes(json.dumps({
            'version': '9.0.1',
            'sha256': hashlib.sha256(new_manager).hexdigest(),
            'manager_url': release['manager_url'] + '?v=9.0.1-hotfix4',
        }).encode('utf-8'))
        result = run('update', '--check')
        assert result.returncode == 0 and '发现可用更新' in result.stdout, result.stderr
        # A cache-buster is allowed only on the exact pinned raw URL; extra
        # query parameters and alternate hosts remain rejected.
        trusted_manifest = json.loads(manifest.read_text(encoding='utf-8'))
        manifest.write_text(json.dumps({**trusted_manifest, 'manager_url': release['manager_url'] + '?v=ok&redirect=https://evil.invalid'}), encoding='utf-8')
        rejected = run('update', '--check')
        assert rejected.returncode != 0 and ('查询参数无效' in rejected.stderr or '缓存参数无效' in rejected.stderr), (rejected.returncode, rejected.stdout, rejected.stderr)
        assert installed.read_bytes() == old_manager
        manifest.write_text(json.dumps(trusted_manifest), encoding='utf-8')
        assert installed.read_bytes() == old_manager and not list(work.glob('sb-manager.backup.*'))
        candidate.write_bytes(new_manager + b'# storage corruption\n')
        result = run('update')
        assert result.returncode != 0 and 'SHA-256 校验失败' in result.stderr
        assert installed.read_bytes() == old_manager
        candidate.write_bytes(new_manager)
        result = run('update')
        assert result.returncode == 0 and '更新成功' in result.stdout, result.stderr
        assert installed.read_bytes() == new_manager and state.read_bytes() == b'saved\n'
        assert [p.read_bytes() for p in work.glob('sb-manager.backup.*')] == [old_manager]
        result = run('update')
        assert result.returncode == 0 and '当前已经是最新版本' in result.stdout

print('PASS: CLI update integrity and in-place installs preserve existing state and roll back failed web installs')
