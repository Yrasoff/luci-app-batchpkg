"""Run a previous helper against the new installer in a disposable OpenWrt fixture."""
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile

base = Path(__file__).resolve().parents[1]
version = (base / 'Makefile').read_text().split('PKG_VERSION:=')[1].splitlines()[0]

def script(root, v):
    path = base / f'batchpkg-{v}.sh'
    source = (path if path.exists() else base/'versions'/path.name).read_text()
    source = source.replace('[ "$(id -u)" = 0 ]', 'true')
    for prefix in ('/tmp/', '/www/', '/etc/', '/usr/'):
        source = source.replace(prefix, str(root) + prefix)
    return source

def mock(root, name, body):
    path = root / name
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text('#!/bin/sh\n' + body + '\n')
    path.chmod(0o755)

def upgrade(old, channel='development'):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        for directory in ('tmp','www/luci-static/resources','etc/init.d'):
            (root / directory).mkdir(parents=True)
        (root / 'etc/openwrt_release').write_text("DISTRIB_RELEASE='25.12.6'\n")
        (root / 'etc/batchpkg.excludes').write_text('keep-me\n')
        mock(root, 'usr/bin/apk', '''test "$1" != info || exit 1
echo '[{"name":"busybox","version":"1"}]' ''')
        mock(root, 'usr/bin/jsonfilter', 'grep -q busybox "$2" && echo busybox')
        mock(root, 'etc/init.d/rpcd', 'exit 0')
        mock(root, 'usr/bin/sysupgrade', 'tar -czf - -C "$ROOT/etc" openwrt_release')
        mock(root, 'usr/bin/wget', '''
case "$6" in
    */channels/"$TRACK".txt) cp "$ROOT/channel" "$5";;
    */batchpkg-*.sh) cp "$ROOT/release" "$5";;
    *) exit 1;;
esac''')
        env = dict(os.environ, ROOT=tmp, TRACK=channel, PATH=str(root / 'usr/bin') + ':' + os.environ['PATH'])
        (root / 'old').write_text(script(root,old))
        subprocess.run(['sh',root / 'old'], check=True, env=env)
        payload = script(root,version).encode()
        (root / 'release').write_bytes(payload)
        digest = hashlib.sha256(payload).hexdigest()
        (root / 'channel').write_text(f'{version} {digest}\n')
        helper = root / 'usr/libexec/batchpkg'
        view = root / 'www/luci-static/resources/view'
        cached = (view / 'batchpkg.js').read_text()
        assert f"const VERSION='{old}'" in cached
        (root/'etc/batchpkg.settings').write_text(f'4 {channel}\n')
        args = [helper,'selfupdate',version,digest]
        if old in ('0.5.1','0.5.2','0.5.3','0.6.0','0.7.0','0.8.0','0.9.0','0.9.1','0.99.1','0.99.2','0.99.3','1.0.0','1.0.101','1.0.102','1.0.103'):
            args.extend([channel,'https'])
        result = subprocess.check_output(args, env=env, text=True)
        assert 'BATCHPKG_STATUS=0' in result, result
        assert f'version={version}\n' in helper.read_text()
        if old in ('0.7.0','0.8.0','0.9.0','0.9.1','0.99.1','0.99.2','0.99.3','1.0.0','1.0.101','1.0.102','1.0.103'):
            assert json.loads((root / 'tmp/luci-batchpkg/config.tar.gz.json').read_text())[0]['name']=='busybox'
        menu = json.loads((root / 'usr/share/luci/menu.d/luci-app-batchpkg.json').read_text())
        module = menu['admin/system/batchpkg']['action']['path']
        assert module == 'batchpkg_v'+version.replace('.','_')
        assert f"const VERSION='{version}'" in (view / (module+'.js')).read_text()
        assert (root / 'etc/batchpkg.excludes').read_text() == 'keep-me\n'
        print(old,'->',version,channel,'OK')

for v in ('0.4.1','0.5.0','0.5.1','0.5.2','0.5.3','0.6.0','0.7.0','0.8.0','0.9.0','0.9.1','0.99.1','0.99.2','0.99.3','1.0.0','1.0.101','1.0.102','1.0.103'):
    upgrade(v)

if (base/'channels/stable.txt').read_text().split()[0] == version:
    for v in ('0.9.1','0.99.1','0.99.2','0.99.3','1.0.0','1.0.101','1.0.102','1.0.103'):
        upgrade(v,'stable')
