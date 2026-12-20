#!/bin/sh
set -eu
[ "$(id -u)" = 0 ] && [ -f /etc/openwrt_release ] && [ -d /www/luci-static/resources ] || { echo 'Нужны OpenWrt, LuCI и права root'; exit 1; }
case "${1:-install}" in
remove)
 rm -f /usr/libexec/batchpkg
 rm -f /usr/share/luci/menu.d/luci-app-batchpkg.json
 rm -f /usr/share/rpcd/acl.d/luci-app-batchpkg.json
 rm -f /www/luci-static/resources/view/batchpkg.js

 ;;
install)
 for util in flock jsonfilter sysupgrade tar; do command -v "$util" >/dev/null || { echo "Не найден $util"; exit 1; }; done
 [ -x /usr/bin/apk ] || exit 1
 apk query --fields name,version --format json --upgradable --available '*' >/dev/null
 mkdir -p /usr/libexec
 cat >/usr/libexec/batchpkg <<'END_BATCHPKG'
#!/bin/sh
export LC_ALL=C
umask 077
state=/tmp/luci-batchpkg
holds=/etc/batchpkg.excludes
mkdir -p "$state" || exit 1
version=0.4.0
prefs=/etc/batchpkg.settings
reserve=4
channel=stable
valid_settings() {
 case "$1" in ''|0*|*[!0-9]*) return 1;; esac
 [ "$1" -ge 4 ] && [ "$1" -le 4096 ] || return 1
 case "$2" in stable|development) return 0;; *) return 1;; esac
}
if [ -f "$prefs" ] && read -r mb track < "$prefs" && valid_settings "$mb" "$track"; then
 reserve=$mb
 channel=$track
fi
preferences() {
 [ "$#" = 2 ] && valid_settings "$@" || return 2
 printf '%s %s\n' "$1" "$2" > "$prefs.new" && mv "$prefs.new" "$prefs"
}
is_newer() {
 awk -v nextver="$1" -v now="$version" 'BEGIN{
  split(nextver,a,"[.]"); split(now,b,"[.]")
  for(i=1;i<=3;i++) if(a[i]+0!=b[i]+0) exit !(a[i]+0>b[i]+0)
  exit 1
 }'
}
fetch_release() {
 base=https://raw.githubusercontent.com/Yrasoff/luci-app-batchpkg/main
 wget -q -T 15 -O "$state/channel" "$base/channels/$channel.txt" || { echo 'Не удалось получить сведения с GitHub'; return 1; }
 read -r latest digest rest < "$state/channel" || return 1
 echo "$latest" | grep -Eq '^[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}$' && echo "$digest" | grep -Eq '^[0-9a-f]{64}$' && [ -z "$rest" ] || return 1
}
self_update() {
 [ "$#" = 2 ] || return 2
 fetch_release || return 1
 [ "$1" = "$latest" ] && [ "$2" = "$digest" ] && is_newer "$latest" || { echo 'Версия или SHA-256 не совпадает. Проверьте обновления заново.'; return 1; }
 if apk info --installed luci-app-batchpkg >/dev/null 2>&1; then echo 'Используйте APK для пакетной установки'; return 1; fi
 file="$state/update.sh"
 stage 'Загрузка установщика'
 wget -q -T 30 -O "$file" "$base/batchpkg-$latest.sh" || return 1
 actual=$(sha256sum "$file") || return 1
 [ "${actual%% *}" = "$digest" ] && sh -n "$file" || { echo 'Повреждён установщик'; return 1; }
 if [ -f /etc/batchpkg.pub ]; then
   wget -q -T 15 -O "$file.sig" "$base/batchpkg-$latest.sh.sig" && usign -V -p /etc/batchpkg.pub -m "$file" -x "$file.sig" || { echo 'Не подтверждена подпись'; return 1; }
 fi
 backup || return 1
 stage 'Обновление приложения'
 (umask 022; exec sh "$file" 9>&-)
}
free_kb() { df -Pk "$1" | awk 'END{print $4}'; }
stage() { echo "$*" > "$state/progress"; }
history() {
 echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$state/history"
 tail -n 40 "$state/history" > "$state/recent" && mv "$state/recent" "$state/history"
}
valid() {
 case "$1" in ''|[!a-zA-Z0-9]*|*[!a-zA-Z0-9+._-]*) return 1;; esac
}
held() { [ -f "$holds" ] && grep -Fxq "$1" "$holds"; }
toggle() {
 [ "$#" = 2 ] && valid "$2" || return 2
 [ ! -f "$holds" ] || awk -v n="$2" '$0!=n' "$holds" > "$holds.new" || return 1
 [ -f "$holds" ] || : > "$holds.new" || return 1
 [ "$1" != hold ] || echo "$2" >> "$holds.new" || return 1
 mv "$holds.new" "$holds"
}
check_plan() {
 awk '
 /^\( *[0-9]+\/[0-9]+\)/ {
   sub(/^\( *[0-9]+\/[0-9]+\) /,"")
   if ($1 !~ /^(Installing|Upgrading|Replacing|Reinstalling)$/) exit 1
   sub(/@.*/,"",$2)
   print $2
   n++
 }
 END { if (!n) exit 1 }' "$state/simulation" > "$state/names" || {
   echo 'Нет изменений или план содержит удаление, понижение версии либо неизвестную операцию.'; return 1;
 }
 while read -r pkg; do
   valid "$pkg" || return 2
   case "$pkg" in
    kmod-*|*firmware*|base-files|libc|libgcc*|busybox|procd*|apk*|libubus*|libubox*|libuci|libuci[0-9]*|libustream*|libopenssl*|libmbedtls*|ucode|ubus|ubusd|ubox)
     case " $* " in *" $pkg "*) ;; *) echo "Критическая зависимость $pkg требует ручного выбора"; return 1;; esac ;;
   esac
   if held "$pkg"; then echo "Зависимость исключена: $pkg"; return 1; fi
 done < "$state/names"
 free=$(free_kb /)
 need=$(awk '/additional disk space will be used/ {
   for(i=1;i<=NF;i++) if($i=="of") {
     v=$(i-2); u=$(i-1)
     if(u=="MiB") v*=1024; else if(u=="GiB") v*=1048576; else if(u=="B") v/=1024; else if(u!="KiB") exit 1
     print int(v)+(v>int(v)); exit
   }
 } /disk space will be freed/ {print 0;exit}' "$state/simulation")
 echo "Свободно на /: $free КиБ. Дополнительно по APK: ${need:-неизвестно} КиБ."
 case "$free:$need" in *[!0-9:]*|:*|*:) echo 'Не удалось оценить место'; return 1;; esac
 [ "$free" -ge "$((need+reserve*1024))" ] || { echo "Не хватает места с резервом $reserve МиБ"; return 1; }
}
kernel_guard() {
 if grep -Fxq kernel "$state/names"; then
   echo 'Замена ядра заблокирована. Используйте обновление прошивки.'
   return 1
 fi
 grep -q '^kmod-' "$state/names" || return 0
 running=$(uname -r)
 abi=$(apk query --installed --fields version --format json kernel | jsonfilter -e '@[0].version') || return 1
 case "$abi" in "$running"|"${running}~"*|"${running}-"*) ;; *) echo "Ядро $running не соответствует пакету $abi"; return 1;; esac
 echo "Ядро $running, пакет $abi. Зависимости модулей проверены решателем APK."
}
backup() {
 stage 'Сохранение конфигурации'
 archive="$state/config.new.tar.gz"
 rm -f "$archive" || return 1
 if sysupgrade -b "$archive" && [ -s "$archive" ] && tar -tzf "$archive" >"$state/contents" && [ -s "$state/contents" ]; then
   chmod 600 "$archive" && mv "$archive" "$state/config.tar.gz" || return 1
   echo "Конфигурация сохранена в $state/config.tar.gz"
 else
   rm -f "$archive"
   echo 'Нет проверенной копии конфигурации. Установка отменена.'
   return 1
 fi
}
health() {
 lan=нет; route=нет; wifi=0; ssh=нет
 if ubus call network.interface.lan status 2>/dev/null | jsonfilter -e '@.up' 2>/dev/null | grep -qx true; then lan=да; fi
 if ip route show default 2>/dev/null | grep -q '^default'; then route=да; fi
 if command -v iw >/dev/null; then
   wifi=$(iw dev 2>/dev/null | awk '$1=="type"{ap=($2=="AP")} ap && $1=="channel"{n++;ap=0} END{print n+0}')
 else
   wifi='нет iw'
 fi
 if pidof dropbear >/dev/null || pidof sshd >/dev/null; then ssh=да; fi
 gateway=$(ip route show default 2>/dev/null | awk '$2=="via"{print $3;exit}')
 gw='нет адреса'; dns='нет ответа'
 if [ -n "$gateway" ]; then
  gw='нет ответа'
  if ping -c 1 -W 2 "$gateway" >/dev/null 2>&1; then gw=да; fi
 fi
 if ! command -v nslookup >/dev/null; then dns='нет nslookup'
 elif command -v timeout >/dev/null; then
  if timeout 5 nslookup openwrt.org >/dev/null 2>&1; then dns=да; fi
 elif nslookup openwrt.org >/dev/null 2>&1; then dns=да; fi
 echo "LAN активна: $lan · маршрут IPv4: $route · точек AP с каналом: $wifi · процесс SSH: $ssh · ответ шлюза: $gw · DNS openwrt.org: $dns"
}
transaction() {
 case "$1" in add|upgrade) op=$1; shift ;; *) return 2;; esac
 [ "$#" -gt 0 ] || return 2
 for name do
   valid "$name" || return 2
   if held "$name"; then echo "Пакет исключён: $name"; return 1; fi
 done
 stage 'Проверка зависимостей и места'
 apk --simulate -vv "$op" "$@" > "$state/simulation" 2>&1
 rc=$?
 cat "$state/simulation"
 [ "$rc" = 0 ] || return "$rc"
 check_plan "$@" && kernel_guard || return 1
 { printf '%s\n' "$op" "$@"; cat "$state/simulation"; } > "$state/request" || return 1
 if [ "$action" = preview ]; then
   mv "$state/request" "$state/confirmed"
   return $?
 fi
 [ -s "$state/confirmed" ] && [ "$(cat "$state/request")" = "$(cat "$state/confirmed")" ] || { echo 'План изменился. Откройте его заново.'; return 1; }
 rm -f "$state/confirmed" || return 1
 history "Начало $op ($#)"
 backup || return 1
 before=$(health)
 stage 'Установка пакетов'
 apk "$op" "$@"
 result=$?
 stage 'Проверка сети, Wi-Fi и SSH'
 sleep 2
 after=$(health)
 echo "До: $before"
 echo "После: $after"
 history "До: $before"
 history "После: $after"
 if [ "$before" != "$after" ]; then echo '⚠ Состояние изменилось. Проверьте соединение.'; fi
 return "$result"
}
run() {
 case "$action" in
  settings) preferences "$@" ;;
  snapshot) backup ;;
  check) fetch_release && echo "$latest $digest" ;;
  selfupdate) self_update "$@" ;;
  hold|unhold) toggle "$action" "$@" ;;
  refresh) stage 'Обновление репозиториев'; apk update ;;
  preview|apply) transaction "$@" ;;
 esac
}
case "$1" in
 download) [ -s "$state/config.tar.gz" ] || exit 1; exec cat "$state/config.tar.gz" ;;
 stats)
   bytes=0
   if [ -s "$state/config.tar.gz" ]; then bytes=$(wc -c < "$state/config.tar.gz"); fi
   echo "$(free_kb /) $(free_kb /tmp) $(uname -r) $reserve $channel $bytes"
   exit 0 ;;
 versions) exec apk query --fields name,version --format json --from repositories --available '*' ;;
 health) health; exit 0 ;;
 installed) exec apk query --fields name,version,installed-size,description --format json --installed --from system '*' ;;
 updates) exec apk query --fields name,version,file-size,description --format json --upgradable --available '*' ;;
 catalog) exec apk query --fields name,version,description,file-size --format json --available '*' ;;
 info) echo "Свободно на /: $(free_kb /) КиБ · /tmp: $(free_kb /tmp) КиБ · Linux $(uname -r)"
       [ ! -f "$holds" ] || cat "$holds"; exit 0 ;;
 history|progress) [ ! -f "$state/$1" ] || cat "$state/$1"; exit 0 ;;
 refresh|preview|apply|hold|unhold|snapshot|settings|check|selfupdate) action=$1; shift ;;
 *) exit 2 ;;
esac
exec 9>"$state/lock"
flock -n 9 || { echo 'Менеджер занят'; exit 1; }
run "$@" </dev/null 2>&1
rc=$?
stage 'Завершено'
case "$action" in
 apply|refresh|hold|unhold|snapshot|settings|selfupdate) history "$action код=$rc $(printf '%s' "$*" | cut -c1-240)" ;;
esac
printf '\nBATCHPKG_STATUS=%s\n' "$rc"
END_BATCHPKG
 chmod 755 /usr/libexec/batchpkg
 mkdir -p /usr/share/luci/menu.d
 cat >/usr/share/luci/menu.d/luci-app-batchpkg.json <<'END_BATCHPKG'
{
 "admin/system/batchpkg": {
  "title": "Пакеты группой",
  "order": 12,
  "action": {"type":"view","path":"batchpkg"},
  "depends": {"acl":["luci-app-batchpkg"],"fs":{"/usr/bin/apk":"executable"}}
 }
}
END_BATCHPKG
 chmod 644 /usr/share/luci/menu.d/luci-app-batchpkg.json
 mkdir -p /usr/share/rpcd/acl.d
 cat >/usr/share/rpcd/acl.d/luci-app-batchpkg.json <<'END_BATCHPKG'
{
  "luci-app-batchpkg": {
    "description": "View and manage APK packages in batches",
    "read": {
      "cgi-io": [
        "exec"
      ],
      "file": {
        "/usr/libexec/batchpkg installed": [
          "exec"
        ],
        "/usr/libexec/batchpkg updates": [
          "exec"
        ],
        "/usr/libexec/batchpkg catalog": [
          "exec"
        ],
        "/usr/libexec/batchpkg info": [
          "exec"
        ],
        "/usr/libexec/batchpkg history": [
          "exec"
        ],
        "/usr/libexec/batchpkg progress": [
          "exec"
        ],
        "/usr/libexec/batchpkg versions": [
          "exec"
        ],
        "/usr/libexec/batchpkg health": [
          "exec"
        ],
        "/usr/libexec/batchpkg stats": [
          "exec"
        ]
      }
    },
    "write": {
      "file": {
        "/usr/libexec/batchpkg refresh": [
          "exec"
        ],
        "/usr/libexec/batchpkg preview *": [
          "exec"
        ],
        "/usr/libexec/batchpkg apply *": [
          "exec"
        ],
        "/usr/libexec/batchpkg hold *": [
          "exec"
        ],
        "/usr/libexec/batchpkg unhold *": [
          "exec"
        ],
        "/usr/libexec/batchpkg snapshot": [
          "exec"
        ],
        "/usr/libexec/batchpkg download": [
          "exec"
        ],
        "/usr/libexec/batchpkg settings *": [
          "exec"
        ],
        "/usr/libexec/batchpkg check": [
          "exec"
        ],
        "/usr/libexec/batchpkg selfupdate *": [
          "exec"
        ]
      }
    }
  }
}
END_BATCHPKG
 chmod 644 /usr/share/rpcd/acl.d/luci-app-batchpkg.json
 mkdir -p /www/luci-static/resources/view
 cat >/www/luci-static/resources/view/batchpkg.js <<'END_BATCHPKG'
'use strict';
'require view';
'require fs';
'require ui';

const helper = '/usr/libexec/batchpkg';
function txt(s) { return document.createTextNode(String(s)); }
function button(label, fn, primary) {
 return E('button', { type:'button', 'class':'btn cbi-button ' + (primary ? 'cbi-button-action' : 'cbi-button-neutral'), click:fn }, [txt(label)]);
}
function bar(...nodes) {
 return E('div',{style:'display:flex;flex-wrap:wrap;gap:.6em;align-items:center;margin:1em 0'},nodes);
}
async function query(key) {
 const result = await fs.exec_direct(helper,[key],'json');
 if (!Array.isArray(result)) throw Error('Нет данных от apk (' + key + ')');
 return result;
}
async function execute(args) {
 const data = await fs.exec_direct(helper,args,'text',false,true);
 const status = /\nBATCHPKG_STATUS=(\d+)\s*$/.exec(data);
 if (!status || status[1] !== '0') throw Error(status ? data.slice(0,status.index) + ' (код ' + status[1] + ')' : data || 'Нет ответа');
 return data.slice(0,status.index);
}
const VERSION='0.4.0';
const groups=['Обычные','Интерфейс','Сеть','Критические'];
const colors=['#22986e','#b29320','#de792e','#d75158'];
const tabs=['Обзор','Обновления','Установленные','Доступные','Исключения','Резервные копии','История','Настройки'];
function group(n) {
 if (/^(kernel$|kmod-|.*firmware|base-files$|libc$|libgcc|busybox$|procd|apk|libubus|libubox|libuci($|[0-9])|libustream|libopenssl|libmbedtls|ucode$|ubus$|ubusd$|ubox$)/.test(n)) return 3;
 if (/^luci-i18n-/.test(n)) return 0;
 if (/^(luci-(proto-|app-(firewall|openvpn|network|wireguard|pbr|sqm|dns|https-dns|banip|adblock|passwall|zapret|podkop))|rpcd|netifd|wpad|hostapd|wifi-|wireless-|firewall|nft|iptables|dnsmasq|odhcp|dropbear|openssh|uhttpd|libiwinfo|ppp|openvpn|wireguard|uclient|libuclient|iproute|ip-full|.*mt76|.*mt79|.*rtw88|tachyon|zapret)/.test(n)) return 2;
 return /^(luci|ucode-|cgi-io)/.test(n)?1:0;
}
function badge(n) {
 const g=group(n);
 return E('span',{style:'white-space:nowrap'},[E('span',{style:'color:'+colors[g]},[txt('● ')]),txt(groups[g])]);
}
function size(value) {
 if (value==null||!Number.isFinite(+value)) return '—';
 let i=0, n=+value;
 while(n>=1024&&i<3){ n/=1024; i++; }
 return n.toLocaleString('ru-RU',{maximumFractionDigits:2})+' '+['Б','КиБ','МиБ','ГиБ'][i];
}
function select(items,value,change) {
 const el=E('select',{class:'cbi-input-select'},items.map(([v,label])=>E('option',{value:String(v)},[txt(label)])));
 el.value=String(value);
 el.onchange=()=>change(el.value);
 return el;
}
function table(headers,rows) {
 const cell=(x,tag)=>E(tag,{class:tag,style:'vertical-align:middle;overflow-wrap:anywhere'},[typeof x==='string'?txt(x):x]);
 return E('div',{style:'overflow:auto;max-height:65vh'},[E('table',{class:'table'},[
  E('tr',{class:'tr'},headers.map(x=>cell(x,'th'))),
  ...rows.map(row=>E('tr',{class:'tr'},row.map(x=>cell(x,'td'))))
 ])]);
}
function block(s) {
 return E('pre',{style:'white-space:pre-wrap;overflow:auto;max-height:30vh'},[txt(s)]);
}
function details(label,s) {
 return E('details',{style:'margin:1em 0'},[E('summary',{style:'cursor:pointer'},[txt(label)]),block(s)]);
}
function cards(items) {
 return E('div',{style:'display:grid;grid-template-columns:repeat(auto-fit,minmax(145px,1fr));gap:.8em;margin:1em 0'},items.map(([label,value])=>
  E('div',{style:'border:1px solid rgba(128,128,128,.32);background:rgba(128,128,128,.055);padding:1em;border-radius:9px'},[
   E('div',{style:'opacity:.8'},[txt(label)]),E('strong',{style:'display:block;font-size:1.45em;margin-top:.25em'},[txt(value)])])));
}
function parsePlan(plan) {
 const rows=[];
 for(const line of plan.split('\n')) {
  const match=/^\( *\d+\/\d+\) (Installing|Upgrading|Replacing|Reinstalling) ([^\s@]+)(?:@\S+)? \(([^)]+)\)/.exec(line);
  if (!match) continue;
  const versions=match[3].split(' -> ');
  rows.push([match[2],versions.length===2?versions[0]:'—',versions[versions.length-1]]);
 }
 const down=/Need to download ([\d.]+ \w+) of packages/.exec(plan);
 const delta=/After this operation, ([\d.]+ \w+) of (additional disk space will be used|disk space will be freed)/.exec(plan);
 return {rows,download:down?down[1]:'нет данных',space:delta?(delta[2].startsWith('disk')?'−':'')+delta[1]:'нет данных'};
}
function newer(v) {
 const a=v.split('.').map(Number), b=VERSION.split('.').map(Number);
 for(let i=0;i<3;i++) if(a[i]!==b[i]) return a[i]>b[i];
 return false;
}
return view.extend({
 handleSave:null,handleSaveApply:null,handleReset:null,
 render:function(){
  const readonly=!L.hasViewPermission();
  const panel=E('div'), notice=E('div',{'aria-live':'polite'}), header=E('div'), nav=E('div');
  const root=E('div',{},[E('h2',{},[txt('Пакеты группой · '+VERSION)]),header,nav,notice,panel]);
  let tab=1,installed=new Map(),updates=new Map(),catalog,held=new Set(),stats=[],busy=false;
  let pageSize=50, missing=[], outdated=[], network='', last='', report='', versionInfo='';
  const read=k=>fs.exec_direct(helper,[k],'text');
  const action=(label,fn,primary=false,off=false)=>{
   const b=button(label,fn,primary); b.disabled=readonly||off; return b;
  };
  function show(text,log='',error=false) {
   notice.replaceChildren(E('p',{style:error?'color:#d75158;white-space:pre-wrap':'white-space:pre-wrap'},[txt(text)]));
   if(log) notice.append(details('Подробности APK',log));
  }
  async function task(message,fn,progress=false) {
   if(busy) return;
   busy=true;
   const line=E('p',{class:'spinning'},[txt(message)]);
   const meter=E('progress',{style:'width:100%'});
   ui.showModal(message,[line,meter]);
   const timer=progress?setInterval(()=>read('progress').then(v=>{
    if(v.trim()&&v.trim()!=='Завершено') line.textContent=v;
   }).catch(()=>{}),1200):null;
   let next;
   try { next=await fn(); }
   catch(err) { show(message+' — '+err.message,'',true); }
   finally { if(timer) clearInterval(timer);busy=false;ui.hideModal(); }
   if(typeof next==='function') {try {next();} catch(err){show(err.message,'',true);}}
  }
  async function settings(){
   const data=(await read('stats')).trim().split(/\s+/);
   if(data.length!==6) throw Error('Проверьте версию серверной части и обновите страницу');
   stats=data;
   held=new Set((await read('info')).trim().split('\n').slice(1).filter(Boolean));
  }
  function indexed(arr) {
   const m=new Map();
   for(const p of arr) {
    if(!m.has(p.name)) m.set(p.name,{...p,versions:new Set()});
    const item=m.get(p.name);item.versions.add(p.version);
    if(item.versions.size>1) item['file-size']=null;
   }
   return m;
  }
  async function reload(){
   await settings();
   const current=indexed(await query('installed'));
   const up=indexed(await query('updates'));
   const versions=await query('versions');
   const known=new Set(versions.map(p=>p.name+'='+p.version));
   installed=current;updates=up;catalog=null;missing=[];outdated=[];
   for(const [name,p] of installed) if(!known.has(name+'='+p.version)) (up.has(name)?outdated:missing).push(name);
   if(!versions.length) show('Индексы пусты. Обновите списки репозиториев.','',true);
  }
  function refresh(sync){
   task('Загрузка пакетов',async()=>{
    if(sync) last=await execute(['refresh']);
    show(sync?'Списки обновлены':'Списки перечитаны',sync?last:'');
    await reload();
    if(tab===3) catalog=indexed(await query('catalog'));
    draw();
   },sync);
  }
  function toggle(n){
   task('Исключения',async()=>{
    await execute([held.has(n)?'unhold':'hold',n]); await settings();draw();
    show(n+(held.has(n)?' добавлен в исключения':' возвращён в список')+'. Выбор сброшен.');
   });
  }
  function diagnose(){
   task('Проверка сети',async()=>{network=await read('health');show(network);});
  }
  async function download(){
   const blob=await fs.exec_direct(helper,['download'],'blob');
   if(!blob.size) throw Error('Нет архива');
   const magic=new Uint8Array(await blob.slice(0,2).arrayBuffer());
   if(magic[0]!==31||magic[1]!==139) throw Error('Получен неверный формат архива');
   const url=URL.createObjectURL(blob);
   const link=document.createElement('a');
   link.href=url;link.download='batchpkg-'+Date.now()+'.tar.gz';link.click();
   setTimeout(()=>URL.revokeObjectURL(url),30000);
  }
  function snapshot(save){
   task('Создание копии',async()=>{
    await execute(['snapshot']);await settings();
    if(save) await download();
    show('Копия создана · '+size(stats[5]));if(tab===5) draw();
   },true);
  }
  function preview(add,names){
   if(!names.length||readonly) return;
   const args=[add?'add':'upgrade',...names];
   task('Проверка зависимостей',async()=>{
    const raw=await execute(['preview',...args]);
    const plan=parsePlan(raw), chosen=new Set(names);
    const extra=plan.rows.filter(([n])=>!chosen.has(n));
    const risk=plan.rows.filter(([n])=>group(n)>=2).map(([n])=>n);
    const count=/^\( *\d+\/(\d+)\)/m.exec(raw);
    if(!count||plan.rows.length!==Number(count[1])) throw Error('План разобран не полностью. Установка остановлена.\n'+raw);
    const skipped=names.filter(n=>!plan.rows.some(r=>r[0]===n));
    function confirm(){
     ui.showModal('План изменений · '+plan.rows.length,[
      cards([['Выбрано',names.length],['Зависимости',extra.length],['Загрузка',plan.download],['Изменение места',plan.space],['Свободно',size(stats[0]*1024)]]),
      E('p',{},[txt('APK проверил зависимости. Настройки сохранятся в /tmp перед установкой. Автоотката нет.')]),
      E('strong',{},[txt(risk.length?'⚠ Возможна потеря доступа. Проверьте '+risk.join(', '):'')]),
      E('p',{},[txt(skipped.length?'Без изменений по плану: '+skipped.join(', '):'')]),
      table(['Пакет','Было','Будет','Категория'],plan.rows.map(([n,a,b])=>[n+(chosen.has(n)?'':' · зависимость'),a,b,badge(n)])),
      details('Технический вывод APK',raw),
      bar(button('Отмена',()=>ui.hideModal()),action('Создать и скачать копию',()=>{
       ui.hideModal();task('Копирование',async()=>{await execute(['snapshot']);await download();return confirm;});
      }),action(add?'Установить':'Обновить',()=>{
       ui.hideModal();
       task('Применение пакетов',async()=>{
        show('Если связь прервётся, проверьте историю перед повтором.');
        try {
         last=await execute(['apply',...args]);
         const checks=last.split('\n').filter(l=>/^(До:|После:|⚠)/.test(l));
         network=checks.find(l=>l.startsWith('После:'))||'';
         show(['APK завершил операцию. Изменений по плану: '+plan.rows.length,...checks].join('\n'),last);
        } finally {tab=1;await reload();draw();}
       },true);
      },true))
     ]);
    }
    return confirm;
   },true);
  }
  function packages(){
   const add=tab===3, list=tab===2||tab===4;
   const source=tab===1?updates:add?catalog:installed;
   const all=(tab===4?[...held]:[...source.keys()]).filter(n=>!add||!installed.has(n));
   const selected=new Set();
   const search=E('input',{type:'search',placeholder:'Название или описание','aria-label':'Поиск пакетов'});
   const info=E('strong'), grid=E('div'), head=E('input',{type:'checkbox','aria-label':'Выбрать найденные без критических'});
   let page=0, category=-1,filtered=[],key=0,asc=true;
   const filter=select([[-1,'Все категории'],...groups.map((g,i)=>[i,g])],-1,v=>{category=+v;find();});
   const per=select([25,50,100,0].map(v=>[v,v||'Все строки']),pageSize,v=>{pageSize=+v;page=0;renderPage();});
   const prev=button('←',()=>{page--;renderPage();}), next=button('→',()=>{page++;renderPage();});
   const review=action('Проверить выбранные',()=>preview(add,[...selected]),true);
   const eligible=n=>!held.has(n)&&group(n)<3&&n!=='kernel';
   const allowed=all.filter(eligible);
   const every=action('Обновить все ('+allowed.length+')',()=>preview(false,allowed));
   const bytes=n=>source.get(n)?.[list?'installed-size':'file-size'];
   const available=n=>(add?catalog:updates).get(n);
   const value=n=>[n,group(n),installed.get(n)?.version||'',available(n)?.version||'',bytes(n)??-1][key];
   const collator=new Intl.Collator('ru',{numeric:true});
   const pageCount=()=>pageSize?Math.max(1,Math.ceil(filtered.length/pageSize)):1;
   function count(){
    info.textContent='Найдено '+filtered.length+' из '+all.length+(list?'':' · Выбрано '+selected.size)+' · Стр. '+(page+1)+'/'+pageCount();
    review.disabled=readonly||!selected.size;
    every.disabled=readonly||!allowed.length||category!==-1||!!search.value.trim();
    const pool=filtered.filter(eligible);
    head.disabled=readonly||!pool.length||(add&&!search.value.trim()&&category===-1);
    head.checked=!!pool.length&&pool.every(n=>selected.has(n));
    head.indeterminate=!head.checked&&pool.some(n=>selected.has(n));
   }
   function choose(items,yes){
    items.forEach(n=>{if(eligible(n)){if(yes) selected.add(n);else selected.delete(n);}});
    renderPage();
   }
   head.onchange=()=>choose(filtered,head.checked);
   function find(){
    const q=search.value.toLowerCase().trim();
    filtered=all.filter(n=>(category<0||group(n)===category)&&(!q||(n+' '+(source.get(n)?.description||'')).toLowerCase().includes(q)));
    filtered.sort((a,b)=>(asc?1:-1)*collator.compare(value(a),value(b)));
    page=0;renderPage();
   }
   function renderPage(){
    count();prev.disabled=page===0;next.disabled=page+1>=pageCount();
    const columns=add?[0,1,3,4]:[0,1,2,3,4];
    const labels=['Пакет','Категория','Установлено','Доступно',list?'На диске':'Загрузка'];
    const headers=columns.map(i=>button(labels[i]+(i===key?(asc?' ↑':' ↓'):''),()=>{
     asc=key===i?!asc:true;key=i;find();
    }));
    if(!list) headers.unshift(head);
    headers.push('Исключения');
    const pageRows=pageSize?filtered.slice(page*pageSize,(page+1)*pageSize):filtered;
    const rows=pageRows.map(n=>{
     const title=E('span',{title:source.get(n)?.description||''},[txt(n)]);
     const cells=[title,badge(n),installed.get(n)?.version||'—',[...(available(n)?.versions||[])].join(', ')||'—',size(bytes(n))];
     const row=columns.map(i=>cells[i]);
     if(!list){
      const cb=E('input',{type:'checkbox','aria-label':n});
      cb.disabled=readonly||held.has(n)||n==='kernel';
      cb.checked=selected.has(n);
      cb.onchange=()=>{if(cb.checked) selected.add(n);else selected.delete(n);count();};
      row.unshift(cb);
     }
     row.push(action(held.has(n)?'Вернуть':'Исключить',()=>toggle(n)));
     return row;
    });
    grid.replaceChildren(rows.length?table(headers,rows):E('p',{},[txt('В этом списке ничего нет. Проверьте фильтр и индексы.')]));
   }
   search.oninput=find;
   panel.append(bar(search,filter,per));
   if(!list){
    const choices=bar(
     action('Очистить выбор',()=>{selected.clear();renderPage();}),review);
    if(!add) choices.append(action('Выбрать обычные',()=>{selected.clear();choose(filtered.filter(n=>group(n)===0),true);}),every);
    panel.append(choices,E('p',{},[txt((add?'Для общего выбора в каталоге задайте фильтр. ':'')+'Галочка в заголовке действует на все страницы фильтра. Критические пакеты выбираются вручную. Исключения и ядро пропускаются. Выбор сохраняется при поиске.'+(add?'':' «Обновить все» включает сетевые пакеты и интерфейс, кроме исключённых.'))]));
   }
   panel.append(bar(prev,info,next),grid);
   find();
  }
  function options(){
   const field=E('input',{type:'number',min:4,max:4096,step:1,value:stats[3],style:'max-width:9em','aria-label':'Резерв МиБ'});
   const track=select([['stable','Stable'],['development','Development']],stats[4],()=>{});
   panel.append(E('h3',{},[txt('Параметры APK')]),
    bar(txt('Оставлять свободно, МиБ'),field,txt('Канал приложения'),track,action('Сохранить',()=>task('Настройки',async()=>{
     await execute(['settings',field.value,track.value]);await settings();versionInfo='';draw();show('Настройки сохранены');
    }),true)),
    E('h3',{},[txt('luci-app-batchpkg · '+VERSION)]),
    bar(E('a',{href:'https://github.com/Yrasoff/luci-app-batchpkg',target:'_blank',rel:'noopener'},[txt('Yrasoff/luci-app-batchpkg')]),
     txt('Сохранённый канал: '+stats[4]),action('Проверить обновления',()=>task('Проверка GitHub',async()=>{
      versionInfo=(await execute(['check'])).trim();draw();
     }))));
   if(!versionInfo) return;
   const [latest,hash]=versionInfo.split(' ');
   if(!newer(latest)){panel.append(E('p',{},[txt('Версия канала '+latest+'. Новых версий нет.')]));return;}
   const digest=E('input',{type:'text',placeholder:'SHA-256 из доверенного источника',style:'width:100%',maxlength:64});
   const update=action('Обновить приложение',()=>{
    ui.showModal('Установить '+latest+'?',[
     E('p',{},[txt('Будет запущен установщик из GitHub с правами root. Сохраните копию настроек. Сеанс LuCI может завершиться.')]),
     bar(button('Отмена',()=>ui.hideModal()),action('Установить версию '+latest,()=>{
      ui.hideModal();task('Обновление приложения',async()=>{
       await execute(['selfupdate',latest,digest.value.trim().toLowerCase()]);
       show('Войдите в LuCI заново и нажмите Ctrl+F5.');
      },true);
     },true))
    ]);
   },true,true);
   digest.oninput=()=>{update.disabled=readonly||digest.value.trim().toLowerCase()!==hash;};
   panel.append(E('p',{},[txt('Доступна '+latest+'. Введите независимо полученную SHA-256 установщика. Контрольная сумма из самого канала не подтверждает авторство файла.')]),digest,bar(update));
  }
  function open(i){
   return task('Загрузка',async()=>{
    if(i===3&&!catalog) catalog=indexed(await query('catalog'));
    if(i===6) report=await read('history');
    if([0,4,5,7].includes(i)) await settings();
    tab=i;notice.replaceChildren();draw();
   });
  }
  function draw(){
   header.replaceChildren(cards([['Обновления',updates.size],['Установлено',installed.size],['Исключения',held.size],['Свободно на /',size(stats[0]*1024)]]),
    bar(action('Обновить списки',()=>refresh(true),true),button('Перечитать',()=>refresh(false)),txt('Linux '+stats[2]+' · /tmp '+size(stats[1]*1024))));
   nav.replaceChildren(bar(...tabs.map((label,i)=>button(label,()=>open(i),tab===i))));
   panel.replaceChildren();
   if(tab===0){
    panel.append(cards(groups.map((g,i)=>[g,[...updates.keys()].filter(n=>group(n)===i).length])),
     bar(button('Проверить сеть',diagnose)),block(network||'Проверка сети ещё не выполнялась.'),
     details('Старая версия вне индекса ('+outdated.length+')',outdated.join('\n')||'Нет'),
     details('Без совпадения и обновлений ('+missing.length+')',missing.join('\n')||'Нет'));
   } else if(tab<=4) packages();
   else if(tab===5) panel.append(E('h3',{},[txt('Последняя копия конфигурации')]),
    E('p',{},[txt('Архив содержит пароли и ключи. Хранится в оперативной памяти до перезагрузки и заменяется при следующем сохранении. Архив не восстанавливает версии пакетов.')]),
    bar(txt(+stats[5]?size(stats[5]):'Пока нет копии'),action('Создать копию',()=>snapshot(false),true),
     action('Скачать архив',()=>task('Скачивание',download),false,!+stats[5])));
   else if(tab===6) panel.append(bar(button('Обновить журнал',()=>open(6)),txt('Последние 40 записей до перезагрузки')),block(report||'Нет записей'),details('Последний вывод APK на странице',last||'Нет данных'));
   else options();
  }
  panel.append(action('Обновить списки',()=>refresh(true)),button('Перечитать',()=>refresh(false)));
  refresh(false);
  return root;
 }
});
END_BATCHPKG
 chmod 644 /www/luci-static/resources/view/batchpkg.js

 ;;
*) exit 2 ;;
esac
rm -f /tmp/luci-indexcache*
/etc/init.d/rpcd restart
echo 'Готово. Войдите в LuCI заново и обновите страницу.'
