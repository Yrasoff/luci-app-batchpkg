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
   if held "$pkg"; then echo "Зависимость исключена: $pkg"; return 1; fi
 done < "$state/names"
 free=$(free_kb /)
 need=$(awk '/additional disk space will be used/ {
   for(i=1;i<=NF;i++) if($i=="of") {
     v=$(i-2); u=$(i-1)
     if(u=="MiB") v*=1024; else if(u=="GiB") v*=1048576; else if(u=="B") v/=1024; else if(u!="KiB") exit 1
     print int(v)+1; exit
   }
 } /disk space will be freed/ {print 0;exit}' "$state/simulation")
 echo "Свободно на /: $free КиБ. Дополнительно по APK: ${need:-неизвестно} КиБ."
 case "$free:$need" in *[!0-9:]*|:*|*:) echo 'Не удалось оценить место'; return 1;; esac
 [ "$free" -ge "$((need+4096))" ] || { echo 'Не хватает места с резервом 4 МиБ'; return 1; }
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
 echo "LAN активна: $lan · маршрут IPv4: $route · точек AP с каналом: $wifi · процесс SSH: $ssh"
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
 check_plan && kernel_guard || return 1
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
  hold|unhold) toggle "$action" "$@" ;;
  refresh) stage 'Обновление репозиториев'; apk update ;;
  preview|apply) transaction "$@" ;;
 esac
}
case "$1" in
 versions) exec apk query --fields name,version --format json --from repositories --available '*' ;;
 health) health; exit 0 ;;
 installed) exec apk query --fields name,version --format json --installed --from system '*' ;;
 updates) exec apk query --fields name,version --format json --upgradable --available '*' ;;
 catalog) exec apk query --fields name,version,description --format json --available '*' ;;
 info) echo "Свободно на /: $(free_kb /) КиБ · /tmp: $(free_kb /tmp) КиБ · Linux $(uname -r)"
       [ ! -f "$holds" ] || cat "$holds"; exit 0 ;;
 history|progress) [ ! -f "$state/$1" ] || cat "$state/$1"; exit 0 ;;
 refresh|preview|apply|hold|unhold) action=$1; shift ;;
 *) exit 2 ;;
esac
exec 9>"$state/lock"
flock -n 9 || { echo 'Менеджер занят'; exit 1; }
run "$@" </dev/null 2>&1
rc=$?
stage 'Завершено'
case "$action" in
 apply|refresh|hold|unhold) history "$action код=$rc $(printf '%s' "$*" | cut -c1-240)" ;;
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
const sensitive = /^(kernel$|kmod-|.*firmware|base-files|libc$|libgcc|busybox|procd|ubus|ubox|rpcd|apk|netifd|wpad|hostapd|wifi-|wireless-|firewall|nftables|dnsmasq|odhcp|dropbear|uhttpd|luci$|luci-base|luci-mod-|libiwinfo|libubus|libubox|libuci|libustream|ppp|ucode|.*mt76|.*mt79|.*rtw88)/;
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
return view.extend({
 handleSave:null, handleSaveApply:null, handleReset:null,
 render:function() {
  const panel = E('div'), log = E('pre',{style:'white-space:pre-wrap;max-height:22em;overflow:auto'});
  const root = E('div',{},[E('h2',{},'Пакеты группой · 0.3.1'),E('p',{},'Обновите списки репозиториев, выберите пакеты и проверьте план. ⚠ отмечает системные и сетевые пакеты. Проверяйте зависимости в плане APK.'),log,panel]);
  const readonly = !L.hasViewPermission();
  const read=key=>fs.exec_direct(helper,[key],'text');
  let missing=[], outdated=[], held=new Set(), storage='';
  async function settings() {
   const lines=(await read('info')).trim().split('\n');
   storage=lines.shift();
   held=new Set(lines.filter(Boolean));
  }
  function toggle(name,add) {
   return task('Сохранение исключений',async()=>{
    await execute([held.has(name)?'unhold':'hold',name]);
    await settings(); draw(add);
   });
  }
  let current, updates, catalog, busy=false;
  async function reload() {
   await settings();
   const installed = await query('installed');
   const newer = await query('updates');
   const versions=await query('versions');
   if (!versions.length && installed.length) throw Error('Нет версий в индексах. Нажмите «Обновить списки».');
   const known=new Set(versions.map(p=>p.name+'='+p.version));
   current = new Map(installed.map(p=>[p.name,p.version]));
   updates = newer;
   const candidates=new Set(newer.map(p=>p.name));
   missing=[]; outdated=[];
   for (const [name,version] of current) {
    if (known.has(name+'='+version)) continue;
    (candidates.has(name)?outdated:missing).push(name);
   }
   catalog = null;
  }
  async function task(message, fn) {
   if (busy) return;
   busy=true;
   const status=E('p',{'class':'spinning'},'Дождитесь завершения операции…');
   ui.showModal(message,[status]);
   const timer=setInterval(()=>read('progress').then(v=>{if(v) status.textContent=v;}).catch(()=>{}),1200);
   let next;
   try { next=await fn(); }
   catch(err) { log.textContent = message + ' — ' + err.message + '\n' + log.textContent; }
   finally { clearInterval(timer); busy=false; ui.hideModal(); }
   if (typeof next === 'function') next();
  }
  function refresh(sync) {
   task('Загрузка пакетов',async()=>{
    if (sync) log.textContent = await execute(['refresh']);
    await reload();
    draw(false);
   });
  }
  function preview(add,names) {
   if (!names.length || readonly) return;
   const args=[add?'add':'upgrade',...names];
   task('Проверка зависимостей',async()=>{
    const plan=await execute(['preview',...args]);
    const planned=plan.split('\n').map(line=>/^\( *\d+\/\d+\) \S+ ([^\s@]+)/.exec(line)).filter(Boolean).map(m=>m[1]);
    const special=[...new Set([...names,...planned])].filter(n=>sensitive.test(n));
    return ()=>ui.showModal('План изменений · ' + names.length,[
     E('p',{},[txt('Выбраны ' + names.join(', '))]),
     E('p',{},[txt('APK может изменить зависимости. Перед установкой будет создана копия настроек в /tmp/luci-batchpkg/config.tar.gz до перезагрузки. Скачайте важные настройки заранее. Возможна потеря доступа к роутеру. Автоотката нет.')]),
     E('strong',{},[txt(special.length?'⚠ Проверьте отдельно ' + special.join(', '):'')]),
     E('pre',{style:'white-space:pre-wrap;max-height:40vh;overflow:auto'},[txt(plan || 'APK не сообщил об изменениях')]),
     bar(button('Отмена',()=>ui.hideModal()),button(add?'Установить':'Обновить',()=>{
      ui.hideModal();
      task('Применение пакетов',async()=>{
       log.textContent='При разрыве связи проверьте состояние пакетов перед повтором.';
       try { log.textContent=await execute(['apply',...args]); }
       finally { await reload(); draw(false); }
      });
     },true))
    ]);
   });
  }
  function draw(add) {
   panel.replaceChildren();
   const sync=button('Обновить списки',()=>refresh(true));
   sync.disabled=readonly;
   panel.append(bar(sync,button('Перечитать',()=>refresh(false)),
    button('Обновления',()=>draw(false),!add),
    button('Доступны к установке',()=>task('Загрузка каталога',async()=>{
     if (!catalog) catalog=await query('catalog');
     draw(true);
    }),add)));
   panel.append(bar(E('strong',{},[txt(storage)]),button('История',()=>task('История',async()=>{
    log.textContent=(await read('history'))||'Операций пока нет';
   }))));
   if (held.size) {
    const list=bar(txt('Исключены'));
    held.forEach(n=>list.append(readonly?txt(n):button(n+' ×',()=>toggle(n,add))));
    panel.append(list);
   }
   if (!current) return;
   panel.append(bar(button('Проверить сеть',()=>task('Диагностика',async()=>{log.textContent=await read('health');})),
    button('Старая версия вне индекса ('+outdated.length+')',()=>{
     log.textContent='APK предлагает обновление. Установленной версии уже нет в индексе.\n'+outdated.sort().map(n=>n+' '+current.get(n)).join('\n');
    }),
    button('Без совпадения и обновлений ('+missing.length+')',()=>{
     log.textContent='Проверьте источники. Возможны локальные сборки, неполные индексы или более новые установленные версии.\n'+missing.sort().map(n=>n+' '+current.get(n)).join('\n');
    })));
   const rows=new Map();
   for (const p of (add?catalog:updates)) {
    if (current.has(p.name)===add) continue;
    if (!rows.has(p.name)) rows.set(p.name,{versions:new Set(),description:p.description||''});
    rows.get(p.name).versions.add(p.version);
   }
   const all=Array.from(rows.keys()).sort(), selected=new Set();
   const search=E('input',{type:'search',placeholder:'Название или описание'});
   const info=E('strong'), grid=E('div',{style:'overflow:auto'});
   const review=button('Проверить выбранные',()=>preview(add,[...selected]),true);
   const allowed=all.filter(n=>!held.has(n));
   const every=button('Обновить все ('+allowed.length+')',()=>preview(false,allowed));
   every.disabled=readonly||!allowed.length;
   let page=0, filtered=all;
   const prev=button('←',()=>{page--; renderPage();});
   const next=button('→',()=>{page++; renderPage();});
   function count() {
    info.textContent='Найдено '+filtered.length+' из '+all.length+' · Выбрано '+selected.size+' · Стр. '+(page+1)+'/'+Math.max(1,Math.ceil(filtered.length/50));
    review.disabled=readonly||!selected.size;
   }
   function renderPage() {
    count();
    prev.disabled=!page;
    next.disabled=(page+1)*50>=filtered.length;
    const table=E('table',{'class':'table'},[E('tr',{'class':'tr'},['Выбор','Пакет',add?'Описание':'Установлено','Доступно','Исключения'].map(v=>E('th',{'class':'th'},[txt(v)])))]);
    for (const name of filtered.slice(page*50,page*50+50)) {
     const item=rows.get(name);
     const cb=E('input',{type:'checkbox','aria-label':name});
     cb.disabled=held.has(name)||readonly;
     cb.checked=selected.has(name);
     cb.onchange=()=>{if(cb.checked) selected.add(name); else selected.delete(name); count();};
     table.append(E('tr',{'class':'tr'},[cb,txt((sensitive.test(name)?'⚠ ':'')+name),txt(add?item.description:current.get(name)),txt([...item.versions].join(', ')),readonly?txt(''):button(held.has(name)?'Вернуть':'Исключить',()=>toggle(name,add))].map(v=>E('td',{'class':'td'},[v]))));
    }
    grid.replaceChildren(filtered.length?table:E('p',{},'Список пуст. Проверьте фильтр и обновите списки репозиториев.'));
   }
   search.oninput=()=>{
    const q=search.value.toLowerCase().trim();
    filtered=all.filter(n=>(n+' '+rows.get(n).description).toLowerCase().includes(q));
    page=0; every.disabled=readonly||!!q||!allowed.length; renderPage();
   };
   const actions=bar(search,button('Очистить выбор',()=>{selected.clear();renderPage();}),review);
   if (!add) actions.append(button('Выбрать найденные без ⚠',()=>{selected.clear();filtered.forEach(n=>{if(!held.has(n)&&!sensitive.test(n)) selected.add(n);});renderPage();}),every);
   panel.append(actions,bar(prev,info,next),grid);
   renderPage();
  }
  draw(false);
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
