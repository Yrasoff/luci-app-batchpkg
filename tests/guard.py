"""Run an independent guard with a fake clock and isolated router services."""
import os
from pathlib import Path
import tempfile
import subprocess as sp
import time
import re
import shutil

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)
    state = root/'state'
    config = root/'config'
    init = root/'init'
    config.mkdir()
    init.mkdir()
    clock = root/'clock'
    clock.write_text('1000\n')
    # Model the standard OpenWrt PATH, with flock but without timeout.
    for command in ('awk cat chmod cp cut date df flock grep gzip gunzip touch id ls mkdir mktemp mv '
                    'python3 rm rmdir sha256sum sort tail tar uname wc').split():
        (root/command).symlink_to(shutil.which(command))
    env = dict(os.environ, PATH=tmp, R=tmp)
    assert not shutil.which('timeout',path=tmp)
    def script(name, body):
        path = root/name
        path.write_text('#!/bin/sh\n'+body+'\n')
        path.chmod(0o700)
    code = Path('root/usr/libexec/batchpkg').read_text()
    for key, value in dict(state=state,config_dir=config,init_dir=init,holds=root/'holds',
                           prefs=root/'prefs',destination=root/'destination').items():
        code=re.sub('^'+key+'=.*',key+'='+str(value),code,flags=re.M)
    code=re.sub('^uptime_s.*', 'uptime_s() { cat "$R/clock"; }',code,flags=re.M)
    script('helper',code)
    script('ubus',"""[ "$2" = service ] || exit 1
[ -z "$NO_WORKER" ] || exit 1
python3 -c 'import json,sys,subprocess as sp
cmd=next(iter(json.loads(sys.argv[1])["instances"].values()))["command"]
sp.Popen(cmd,start_new_session=True,stdin=sp.DEVNULL,stdout=sp.DEVNULL,stderr=open(sys.argv[2],"a"))' "$4" "$R/errors" """)
    script('uci','echo "$CHANGES"')
    script('jsonfilter','echo app')
    script('sysupgrade','tar -czf - -C "$R/config" network')
    script('sleep','/bin/sleep 0.05')
    for cmd in ('pidof','iw','nslookup','ip'):
        script(cmd,'exit 0')
    script('apk',"""case "$1" in
      query) echo '[{"name":"app","version":"1"}]' ;;
      --simulate) echo 'After this operation, 0 B of additional disk space will be used.'
        echo '(1/1) Upgrading app (1 -> 2)' ;;
      upgrade) test -s "$R/state/pending" || exit 4
        echo changed > "$R/config/network"
        echo custom > "$R/config/unrelated"
        echo changed > "$R/config/wireless"
        echo committed >> "$R/commits"
        if [ -n "$SLOW" ]; then touch "$R/slow"; /bin/sleep .6; fi
        exit "${APK_FAIL:-0}" ;;
    esac""")
    script('init/network','echo "$1" >> "$R/reloads"')
    (config/'network').write_text('original\n')
    (config/'wireless').write_text('wifi\n')
    def run(*args, rc=0, **extra):
        out=sp.check_output([root/'helper',*args],env={**env,**extra},text=True,timeout=6)
        if args[0]!='protection':
            assert f'BATCHPKG_STATUS={rc}\n' in out,out
        return out
    def wait(phase):
        for _ in range(80):
            out=run('protection')
            if out.startswith(phase+' '):
                return out.splitlines()[0].split()
            time.sleep(.04)
        raise AssertionError((out,(root/'errors').read_text()))
    def apply(rc=0,**extra):
        run('preview','upgrade','app')
        return run('apply','guarded','120','upgrade','app',rc=rc,**extra)
    assert 'procd' in run('guardtest',rc=1,NO_WORKER='1')
    assert 'Защита готова' in run('guardtest')
    assert run('protection').startswith('idle ')
    assert not list(state.glob('guard.*'))
    assert not (state/'config.tar.gz').exists()
    failed=apply(1,NO_WORKER='1')
    assert 'procd' in failed and 'Upgrading' not in failed,failed
    apply(1,CHANGES='network.pending=1')
    run('apply','guarded','1','upgrade','app',rc=2)
    assert not (root/'commits').exists()
    apply()
    _,gid,left=wait('pending')
    assert left=='120'
    run('confirm','guard.wrong1',rc=1)
    run('preview','upgrade','app',rc=1)
    run('confirm',gid)
    wait('idle')
    assert (config/'network').read_text()=='changed\n'
    assert not (root/'reloads').exists()
    (config/'network').write_text('saved\n')
    (config/'wireless').write_text('wifi\n')
    apply(7,APK_FAIL='7')
    _,second,_=wait('pending')
    run('confirm',gid,rc=1)
    clock.write_text('1121\n')
    run('confirm',second,rc=1)
    wait('idle')
    assert (config/'network').read_text()=='saved\n'
    assert (config/'wireless').read_text()=='wifi\n'
    assert (config/'unrelated').read_text()=='custom\n'
    assert (root/'reloads').read_text()=='reload\n'
    assert 'восстановлены' in run('protection')
    # Lose the client-side helper while APK still holds the descriptor.
    run('preview','upgrade','app')
    client=sp.Popen([root/'helper','apply','guarded','120','upgrade','app'],
                    env={**env,'SLOW':'1'},stdout=sp.DEVNULL)
    for _ in range(100):
        if (root/'slow').exists(): break
        time.sleep(.025)
    assert (root/'slow').exists()
    client.terminate()
    client.wait(timeout=2)
    assert run('protection').startswith('applying ')
    wait('pending')
    clock.write_text('1242\n')
    wait('idle')
    assert (config/'network').read_text()=='saved\n'
    assert (root/'reloads').read_text()=='reload\nreload\n'
    assert not list(state.glob('guard.*')),list(state.glob('guard.*/*'))
    assert not (root/'errors').read_text()
    # The fallback terminates a stuck service instead of waiting indefinitely.
    script('init/network','exec /bin/sleep 30')
    apply()
    wait('pending')
    clock.write_text('1363\n')
    wait('idle')
    assert 'Восстановление неполное' in run('protection')
    print('Independent worker, lock, confirmation and timeout OK')
