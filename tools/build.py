from pathlib import Path
import json
base=Path(__file__).resolve().parents[1]
files={('/www/'+str(p.relative_to(base/'htdocs')) if 'htdocs' in p.parts else '/'+str(p.relative_to(base/'root'))):p for part in ['root','htdocs'] for p in sorted((base/part).rglob('*')) if p.name!='Makefile' and p.is_file() and p.suffix in ('.js','.json','')}
assert len(files)==4
script="""#!/bin/sh
set -eu
[ "$(id -u)" = 0 ] && [ -f /etc/openwrt_release ] && [ -d /www/luci-static/resources ] || { echo 'Нужны OpenWrt, LuCI и права root'; exit 1; }
case "${1:-install}" in
remove)
"""
for name in files: script+=f' rm -f {name}\n'
script+="""
 ;;
install)
 for util in flock jsonfilter sysupgrade tar; do command -v "$util" >/dev/null || { echo "Не найден $util"; exit 1; }; done
 [ -x /usr/bin/apk ] || exit 1
 apk query --fields name,version --format json --upgradable --available '*' >/dev/null
"""
for name,p in files.items():
 if p.suffix=='.json':json.loads(p.read_text())
 script+=f" mkdir -p {Path(name).parent}\n cat >{name}.new <<'END_BATCHPKG'\n{p.read_text()}END_BATCHPKG\n chmod {755 if not p.suffix else 644} {name}.new\n mv -f {name}.new {name}\n"
script+="""
 ;;
*) exit 2 ;;
esac
rm -f /tmp/luci-indexcache*
/etc/init.d/rpcd restart
echo 'Готово. Войдите в LuCI заново и обновите страницу.'
"""
(base/'batchpkg-0.5.0.sh').write_text(script, encoding='utf-8')
from hashlib import sha256
channels=base/'channels'
channels.mkdir(exist_ok=True)
installer=base/'batchpkg-0.5.0.sh'
installer.chmod(0o755)
for name in ['stable','development']:
 (channels/(name+'.txt')).write_text('0.5.0 '+sha256(installer.read_bytes()).hexdigest()+'\n')
