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
