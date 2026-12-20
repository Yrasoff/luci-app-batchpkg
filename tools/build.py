from pathlib import Path
import json, os, subprocess
base=Path(__file__).resolve().parents[1]
files={('/www/'+str(p.relative_to(base/'htdocs')) if 'htdocs' in p.parts else '/'+str(p.relative_to(base/'root'))):p for part in ['root','htdocs'] for p in sorted((base/part).rglob('*')) if p.name!='Makefile' and p.is_file() and p.suffix in ('.js','.json','')}
assert len(files)==4
view='/www/luci-static/resources/view/batchpkg.js'
menu='/usr/share/luci/menu.d/luci-app-batchpkg.json'
version=(base/'Makefile').read_text().split('PKG_VERSION:=')[1].splitlines()[0]
release=(base/'Makefile').read_text().split('APP_RELEASE:=')[1].splitlines()[0]
catalog='/usr/lib/lua/luci/i18n/batchpkg.ru.lmo'
module='batchpkg_v'+version.replace('.','_')
assert json.loads(files[menu].read_text())['admin/system/batchpkg']['action']['path']==module
assert "const VERSION='"+version+"';" in files[view].read_text()
assert "const RELEASE='"+release+"';" in files[view].read_text()
assert 'version='+version+'\n' in files['/usr/libexec/batchpkg'].read_text()
alias=str(Path(view).with_name(module+'.js'))
files[menu]=files.pop(menu)

pub=base/'root/usr/share/batchpkg/release.pub'
secret=os.environ.get('BATCHPKG_SIGN_KEY')
if pub.exists() or secret:
 if not (pub.is_file() and secret):
  raise SystemExit('Provide both root/usr/share/batchpkg/release.pub and BATCHPKG_SIGN_KEY')
 key=Path(secret).resolve()
 if base in key.parents or not key.is_file():
  raise SystemExit('Keep the signing key outside the source tree')
 files['/usr/share/batchpkg/release.pub']=pub
script="""#!/bin/sh
set -eu
[ "$(id -u)" = 0 ] && [ -f /etc/openwrt_release ] && [ -d /www/luci-static/resources ] || { echo 'Нужны OpenWrt, LuCI и права root'; exit 1; }
[ ! -s /tmp/luci-batchpkg/pending ] || { echo 'Сначала подтвердите доступ / Confirm access first'; exit 1; }
. /etc/openwrt_release
case "${DISTRIB_RELEASE:-}" in
 24.10|24.10.*)
  [ -x /bin/opkg ] || exit 1
  if /bin/opkg status luci-app-batchpkg 2>/dev/null | grep -q '^Status: .* installed'; then echo 'Используйте OPKG / Use OPKG instead'; exit 1; fi
  manager=opkg ;;
 25.12|25.12.*)
  if apk info --installed luci-app-batchpkg >/dev/null 2>&1; then echo 'Используйте APK / Use APK instead'; exit 1; fi
  manager=apk ;;
 *) echo 'Нужна OpenWrt 24.10 или 25.12 / Unsupported release'; exit 1 ;;
esac
case "${1:-install}" in
remove)
 if [ -x /usr/libexec/batchpkg ] && [ "$manager" = apk ]; then
   for job in autoscan schedule; do
     /usr/libexec/batchpkg "$job" off 3 | grep -qx 'BATCHPKG_STATUS=0' || exit 1
   done
   /usr/libexec/batchpkg botclear | grep -qx 'BATCHPKG_STATUS=0' || exit 1
 fi
"""
script+=f' rm -f {catalog}\n rm -f {alias}\n'
for name in files: script+=f' rm -f {name}\n'
script+="""
 ;;
install)
 for util in flock sysupgrade tar gunzip sha256sum; do command -v "$util" >/dev/null || { echo "Не найден $util"; exit 1; }; done
 if [ "$manager" = apk ]; then
 command -v jsonfilter >/dev/null || exit 1
 [ -x /usr/bin/apk ] || exit 1
 apk query --fields name,version --format json --upgradable --available '*' >/dev/null
 fi
"""
script+=f" mkdir -p {Path(catalog).parent}\n "+(base/'tools/menu.sh').read_text().splitlines()[-1]+f" >{catalog}.new\n chmod 644 {catalog}.new\n mv -f {catalog}.new {catalog}\n"
for name,p in files.items():
 if p.suffix=='.json':json.loads(p.read_text())
 script+=f" mkdir -p {Path(name).parent}\n cat >{name}.new <<'END_BATCHPKG'\n{p.read_text()}END_BATCHPKG\n chmod {755 if not p.suffix else 644} {name}.new\n mv -f {name}.new {name}\n"
 if name==view:
  script+=f" ln -sf batchpkg.js {alias}\n test -s {alias}\n"
script+="""
 ;;
*) exit 2 ;;
esac
rm -f /tmp/luci-indexcache*
/etc/init.d/rpcd restart
echo 'Готово. Войдите в LuCI заново и обновите страницу.'
"""
from hashlib import sha256
channels=base/'channels'
channels.mkdir(exist_ok=True)
preview='-' in release
directory=base/'versions' if preview else base
directory.mkdir(exist_ok=True)
installer=directory/f'batchpkg-{version}.sh'
installer.write_text(script, encoding='utf-8')
installer.chmod(0o755)
if secret:
 sig=str(installer)+'.sig'
 subprocess.run(['usign','-S','-m',str(installer),'-s',str(key),'-x',sig],check=True)
 subprocess.run(['usign','-V','-m',str(installer),'-p',str(pub),'-x',sig],check=True)
elif Path(str(installer)+'.sig').exists():
 raise SystemExit('Stale signature for unsigned release')
for name in ([] if preview else ['stable','development']):
 (channels/(name+'.txt')).write_text(version+' '+sha256(installer.read_bytes()).hexdigest()+'\n')

# Keep the copy-and-paste command tied to this exact installer.
readme=base/'README.md'
version,digest=(channels/'stable.txt').read_text().split()
installer=base/f'batchpkg-{version}.sh'
assert digest==sha256(installer.read_bytes()).hexdigest()
before,rest=readme.read_text().split('<!-- wget:start -->')
_,after=rest.split('<!-- wget:end -->')
digest=sha256(installer.read_bytes()).hexdigest()
url='https://raw.githubusercontent.com/Yrasoff/luci-app-batchpkg/main/'+installer.name
command="""(f=$(mktemp /tmp/batchpkg.XXXXXX) || exit 1; trap 'rm -f "$f"' EXIT; wget -O "$f" %s && sum=$(sha256sum "$f") && { [ "${sum%%%% *}" = %s ] || { echo 'Ошибка SHA-256'; exit 1; }; } && sh "$f")""" % (url,digest)
english=base/"README.en.md"
start,end=english.read_text().split("<!-- wget:start -->")
end=end.split("<!-- wget:end -->")[1]
english.write_text(start+"<!-- wget:start -->\n```sh\n"+command.replace("Ошибка SHA-256","SHA-256 mismatch")+"\n```\n<!-- wget:end -->"+end)
readme.write_text(before+'<!-- wget:start -->\n```sh\n'+command+'\n```\n<!-- wget:end -->'+after)
