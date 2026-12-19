'use strict';
'require view';
'require fs';
'require ui';

const helper = '/usr/libexec/batchpkg';
const compact=window.matchMedia?.('(max-width: 900px)')||{matches:false};
function mobileCard(name,check,category,fields,control) {
 const caption=E('strong',{class:'bp53-name'},[typeof name==='string'?txt(name):name]);
 const title=check?E('label',{class:'bp53-title'},[check,caption]):E('div',{class:'bp53-title'},[caption]);
 const header=E('div',{class:'bp53-line'},[title]);
 const body=E('div',{class:'bp53-fields'},fields.flatMap(([label,val])=>[
  E('span',{},[txt(label)]),E('bdi',{},[txt(val)])
 ]));
 const parts=[header,body];
 if(category||control) parts.push(E('div',{class:'bp53-line bp53-foot'},[category,control].filter(Boolean)));
 return E('div',{class:'bp53-item'},parts);
}
function mobileDialog(rows,checklist) {
 return E('div',{class:'bp53-dialog'},rows.map(r=>checklist?
  mobileCard(r[1],r[0],null,[['Версия',r[2]]]):
  mobileCard(r[0],null,r[3],[['Было',r[1]],['Будет',r[2]]])));
}
const phoneStyle=`
.bp53-item,.bp53-item * {box-sizing:border-box;min-width:0}
.bp53-item {border:1px solid rgba(135,144,153,.34);border-radius:12px;padding:8px 13px 6px;margin:0 0 10px;background:rgba(127,136,145,.055);overflow-wrap:anywhere;line-height:1.35}
.bp53-item:has(input:checked){border-color:currentColor;background:rgba(127,136,145,.13)}
.bp53-line,.bp53-item .bp53-title,.bp53-root .bp53-master {display:flex!important;align-items:center;gap:10px;justify-content:space-between}
.bp53-item .bp53-title,.bp53-root .bp53-master {margin:0!important;padding:0!important;min-height:44px;width:100%;justify-content:flex-start;white-space:normal!important;text-align:left;cursor:pointer}
.bp53-name {font-size:15px;font-weight:650;word-break:normal;overflow-wrap:anywhere;white-space:normal}
.bp53-item input[type=checkbox],.bp53-master input[type=checkbox]{flex:none;width:21px!important;height:21px!important;margin:0!important}
.bp53-fields {display:grid;grid-template-columns:auto minmax(0,1fr);align-items:baseline;gap:5px 10px;font-size:13px;margin:2px 0 8px}
.bp53-fields span{opacity:.78}
.bp53-fields bdi{text-align:right;font-variant-numeric:tabular-nums;overflow-wrap:anywhere}
.bp53-foot {flex-wrap:wrap;border-top:1px solid rgba(135,144,153,.23);min-height:42px;padding-top:5px;font-size:13px}
.bp53-foot .btn{width:auto!important;min-height:40px!important;font-size:13px!important;padding:6px 12px!important;margin:0!important}
.bp53-dialog {max-width:100%;min-width:0;max-height:42vh;overflow:auto}
@media (max-width:900px){
 .bp53-root{min-width:0;max-width:100%;padding-bottom:calc(90px + env(safe-area-inset-bottom,0px));overflow-wrap:anywhere}
 .bp53-root *,.bp53-bar *{box-sizing:border-box;min-width:0}
 .bp53-root select,.bp53-root input[type=search],.bp53-root input[type=number]{max-width:100%!important;font-size:16px!important;min-height:44px!important}
 .bp53-bar>.btn,.bp53-controls>.btn,.bp53-pages>.btn{min-height:44px!important;height:auto!important;white-space:normal!important;line-height:1.25!important;margin:0!important;padding:7px 9px!important;max-width:100%;overflow-wrap:anywhere}
 .bp53-bar>.btn{flex:1 1 8rem}
 .bp53-metrics{grid-template-columns:repeat(2,minmax(0,1fr))!important;gap:7px!important}
 .bp53-metrics>div,.bp53-metrics>button{padding:10px!important;font-size:13px;overflow-wrap:anywhere}
 .bp53-root .bp53-controls,.bp53-root .bp53-pages{display:grid;gap:8px;align-items:center;margin:10px 0;grid-template-columns:repeat(2,minmax(0,1fr))}
 .bp53-controls>.btn,.bp53-controls>select,.bp53-controls>input,.bp53-wide>input[type=search],.bp53-wide>.btn,.bp53-nav>select {width:100%!important}
 .bp53-controls .bp53-wide {grid-column:1/-1}
 .bp53-controls.bp53-filters{grid-template-columns:minmax(0,1fr) 32px minmax(78px,27%)}
 .bp53-controls.bp53-order {grid-template-columns:minmax(0,1fr) 48px}
 .bp53-root .bp53-pages{grid-template-columns:44px minmax(0,1fr) 44px;text-align:center;font-size:13px;scroll-margin-top:85px}
 .bp53-root .bp53-pages strong{line-height:1.45;overflow-wrap:anywhere}
 .bp53-root .bp53-master{font-size:14px}
 .bp53-root details summary{cursor:pointer;padding:9px 0}
 .bp53-root pre,.bp53-bar{max-width:100%;overflow-wrap:anywhere}
}
`;

function txt(s) { return document.createTextNode(String(s)); }
function button(label, fn, primary) {
 return E('button', { type:'button', 'class':'btn cbi-button ' + (primary ? 'cbi-button-action' : 'cbi-button-neutral'), click:fn }, [txt(label)]);
}
function bar(...nodes) {
 return E('div',{class:'bp53-bar',style:'display:flex;flex-wrap:wrap;gap:.6em;align-items:center;margin:1em 0'},nodes);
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
const VERSION='0.9.1';
const groups=['Обычные','Интерфейс','Сеть','Критические'];
const colors=['#22986e','#b29320','#de792e','#d75158'];
const tabs=['Обзор','Обновления','Установленные','Доступные','Исключения','Резервные копии','История','Настройки'];
const categoryRules=[
 [3,/^(kernel$|kmod-|.*firmware|base-files$|libc$|libgcc|busybox$|procd|apk|libubus|libubox|libuci($|[0-9])|libustream|libopenssl|libmbedtls|ucode$|ubus$|ubusd$|ubox$)/],
 [0,/^luci-i18n-/],
 [2,/^(luci-(proto-|app-(firewall|openvpn|network|wireguard|pbr|sqm|dns|https-dns|banip|adblock|passwall|zapret|podkop))|rpcd|netifd|wpad|hostapd|wifi-|wireless-|firewall|nft|iptables|dnsmasq|odhcp|dropbear|openssh|uhttpd|libiwinfo|ppp|openvpn|wireguard|uclient|libuclient|iproute|ip-full|.*mt76|.*mt79|.*rtw88|tachyon|zapret)/],
 [1,/^(luci|ucode-|cgi-io)/],
];
function group(n) {
 return categoryRules.find(([,rule])=>rule.test(n))?.[0]??0;
}
function reason(n){
 const rule=categoryRules.find(([,re])=>re.test(n));
 if(!rule) return 'Имя не совпало с правилами для системных, сетевых и интерфейсных пакетов.';
 if(rule[0]===0) return 'Префикс luci-i18n- обозначает перевод интерфейса.';
 return 'Совпадение по имени «'+rule[1].exec(n)[0]+'». ';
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
 if(compact.matches&&typeof headers[0]==='string') return mobileDialog(rows,headers[0]==='Выбор');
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
 return E('div',{class:'bp53-metrics',style:'display:grid;grid-template-columns:repeat(auto-fit,minmax(145px,1fr));gap:.8em;margin:1em 0'},items.map(([label,value,click,color])=>
  E(click?'button':'div',{...(click?{type:'button',click,'aria-label':'Открыть · '+label}:{}),
   style:'display:block;box-sizing:border-box;min-width:0;width:100%;height:auto;white-space:normal;text-align:left;color:inherit;line-height:1.35;overflow-wrap:anywhere;border:1px solid rgba(128,128,128,.32);background:rgba(128,128,128,.055);padding:1em;border-radius:9px;'+(click?'cursor:pointer;':'')+(color?'border-left:4px solid '+color:'')},[
   E('span',{style:'opacity:.8'},[txt(label+(click?' ›':''))]),E('strong',{style:'display:block;font-size:1.18em;margin-top:.25em'},[txt(value)])])));
}
function parsePlan(plan) {
 const rows=[];
 for(const line of plan.split('\n')) {
  const match=/^\( *\d+\/\d+\) (Installing|Upgrading|Replacing|Reinstalling|Purging) ([^\s@]+)(?:@\S+)? \(([^)]+)\)/.exec(line);
  if (!match) continue;
  const versions=match[3].split(' -> ');
  rows.push([match[2],match[1]==='Installing'?'—':versions[0],match[1]==='Purging'?'Удалён':versions[versions.length-1]]);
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
  const guardBar=E('div',{style:'scroll-margin-top:85px'});
  const root=E('div',{class:'bp53-root'},[E('style',{},[txt(phoneStyle)]),E('h2',{},[txt('Пакеты группой · '+VERSION)]),guardBar,header,nav,notice,panel]);
  let tab=1,installed=new Map(),updates=new Map(),catalog,held=new Set(),stats=[],busy=false;
  let pageSize=compact.matches?25:50, missing=[], outdated=[], network='', networkAt='', last='', report='', versionInfo='';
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
  let storeKey='ram', ready=true, folder='', drives=[];
  function locationText(){
   if(storeKey==='ram') return '/tmp/luci-batchpkg/config.tar.gz';
   const match=drives.find(([key])=>key===storeKey);
   return (match?match[1]:'Диск недоступен')+'/'+folder+(ready?'':' · запись заблокирована');
  }
  function liveVersion(info){
   return /^batchpkg=(\d+\.\d+\.\d+)\s/.exec(info)?.[1];
  }
  async function settings(){
   const data=(await read('stats')).trim().split(/\s+/);
   if(data.length!==8) throw Error('Проверьте версию серверной части и обновите страницу');
   stats=data;
   const lines=(await read('storage')).trimEnd().split('\n');
   const [key,status,dir]=lines.shift().split(' ');
   storeKey=key;ready=status==='yes';folder=dir||'';
   drives=lines.filter(Boolean).map(l=>[l.slice(0,64),l.slice(65)]);
   const info=await read('info');
   if(liveVersion(info)!==VERSION) throw Error('На роутере '+(liveVersion(info)||'другая версия')+', в браузере '+VERSION+'. Заново откройте «Пакеты группой» через меню LuCI.');
   held=new Set(info.trim().split('\n').slice(1).filter(Boolean));
   if(tab===5) await loadPolicy();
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
  // The key is local to this LuCI origin, browser and account. Never store session IDs.
  const keyPrefix='batchpkg.selection.v1.'+(L.env?.username||'default')+'.';
  const fallback=new Map();
  function selectionKey(add){return keyPrefix+(add?'add':'upgrade');}
  function writeSelection(add,records){
   const key=selectionKey(add);
   fallback.set(key,records);
   try {
    if(records.length) window.localStorage.setItem(key,JSON.stringify(records));
    else window.localStorage.removeItem(key);
    return true;
   } catch(e){return false;}
  }
  function readSelection(add){
   const key=selectionKey(add);
   if(fallback.has(key)) return fallback.get(key);
   try {
    const data=JSON.parse(window.localStorage.getItem(key)||'[]');
    return Array.isArray(data)?data.filter(v=>Array.isArray(v)&&typeof v[0]==='string'):[];
   } catch(e){return [];}
  }
  function fingerprint(add,n){
   const p=(add?catalog:updates)?.get(n);
   if(!p||held.has(n)||n==='kernel'||installed.has(n)===add) return null;
   return JSON.stringify([installed.get(n)?.version||'',[...p.versions].sort()]);
  }
  function removeSelection(add,names){
   const drop=new Set(names);
   writeSelection(add,readSelection(add).filter(([n])=>!drop.has(n)));
  }
  function breakdown(names){
   const totals=[0,0,0,0];
   for(const n of names) totals[group(n)]++;
   return groups.map((g,i)=>totals[i]?g+' '+totals[i]:'').filter(Boolean).join(' · ');
  }
  async function reload(){
   await settings();
   const current=indexed(await query('installed'));
   const up=indexed(await query('updates'));
   held.forEach(n=>up.delete(n));
   const versions=await query('versions');
   const known=new Set(versions.map(p=>p.name+'='+p.version));
   installed=current;updates=up;catalog=null;missing=[];outdated=[];
   for(const [name,p] of installed) if(versions.length&&!held.has(name)&&!known.has(name+'='+p.version)) (up.has(name)?outdated:missing).push(name);
   if(!versions.length&&[...current.keys()].some(n=>!held.has(n))) show('Нет данных для сравнения. Обновите списки репозиториев.','',true);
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
    await execute([held.has(n)?'unhold':'hold',n]); await reload();if(tab===3) catalog=indexed(await query('catalog'));draw();
    if(held.has(n)){removeSelection(true,[n]);removeSelection(false,[n]);}
    show(n+(held.has(n)?' добавлен в исключения':' возвращён в список')+'.');
   });
  }
  function diagnose(){
   task('Проверка сети',async()=>{notice.replaceChildren();
    network='';networkAt='';
    try {network=(await read('health')).trim()||'Диагностика не вернула данных';}
    catch(err){network='Ошибка проверки сети: '+err.message;}
    networkAt=new Date().toLocaleTimeString('ru-RU');draw();});
  }
  let policy;
  async function loadPolicy(){
   const lines=(await read('policy')).trim().split('\n');
   const [freq,hour,keep,free]=lines.shift().split(' ');
   policy={freq,hour,keep,free,files:lines.filter(Boolean).map(s=>s.split(' '))};
  }
  function compareBackups(a,b){
   task('Сравнение копий',async()=>{
    if(a===b) throw Error('Выберите два разных архива.');
    async function contents(file){
     const raw=await execute(['manifest',file]);
     const [json,paths]=raw.split('\n---FILES---\n');
     const packages=new Map(JSON.parse(json).map(p=>[p.name,p.version]));
     return {packages,files:new Set(paths.trim().split('\n'))};
    }
    const first=await contents(a), second=await contents(b);
    const changes=[];
    for(const [name,v] of first.packages){
     if(!second.packages.has(name)) changes.push('− '+name+' '+v);
     else if(second.packages.get(name)!==v) changes.push(name+' '+v+' → '+second.packages.get(name));
    }
    for(const [name,v] of second.packages) if(!first.packages.has(name)) changes.push('+ '+name+' '+v);
    const paths=[];
    for(const f of first.files) if(!second.files.has(f)) paths.push('− '+f);
    for(const f of second.files) if(!first.files.has(f)) paths.push('+ '+f);
    return ()=>ui.showModal('Сравнение копий',[
     block(a+' → '+b),E('h4',{},[txt('Изменения пакетов · '+changes.length)]),block(changes.sort().join('\n')||'Версии совпадают'),
     E('h4',{},[txt('Изменения списка файлов · '+paths.length)]),block(paths.sort().join('\n')||'Списки совпадают'),
     E('p',{},[txt('Содержимое одноимённых файлов не сравнивается.')]),bar(button('Закрыть',()=>ui.hideModal()))]);
   });
  }
  function backupOptions(){
   const {freq,hour,keep,free,files}=policy;
   function picker(label,items,v){
    const el=select(items,v,()=>{});
    el.setAttribute('aria-label',label);el.disabled=readonly;
    return el;
   }
   function save(args){
    task('Сохранение параметров',async()=>{
     await execute(args);await loadPolicy();draw();show('Параметры резервных копий сохранены.');
    });
   }
   const period=picker('Периодичность',[['off','Отключено'],['daily','Каждый день'],['weekly','По воскресеньям']],freq);
   const hours=picker('Час запуска',Array.from({length:24},(_,i)=>[i,String(i).padStart(2,'0')+':00']),hour);
   panel.append(E('h3',{},[txt('Расписание по времени роутера')]),
    bar(period,hours,action('Сохранить расписание',()=>save(['schedule',period.value,hours.value]))),
    E('p',{},[txt('Задание cron использует текущее хранилище. Если диск отключён, копия пропускается. Результат виден в истории.')]));
   if(!ready||free==='-') return;
   panel.append(E('h3',{},[txt('Хранилище · свободно '+size(+free*1024))]));
   if(storeKey!=='ram'){
    const limit=picker('Оставлять копий',[[0,'Хранить все'],...[3,5,7,10,14,30,60,90].map(n=>[n,'Оставлять '+n])],keep);
    panel.append(bar(limit,action('Сохранить лимит',()=>save(['retention',limit.value]))),
     E('p',{},[txt('После успешного сохранения удаляются старые комплекты сверх лимита в этой папке, включая ручные. Архивы прежних версий остаются.')]));
   }
   if(!files.length)return;
   const names=files.map(([name,type])=>[name,name.replace(/^config-(\d{4})(\d\d)(\d\d)-(\d\d)(\d\d)(\d\d)-(\w+)\.tar\.gz$/,'$3.$2.$1 $4:$5:$6 · $7')+(type==='legacy'?' · без SHA-256':'')]);
   const file=picker('Архив',names,names[0][0]);
   panel.append(E('h3',{},[txt('Архивы · '+names.length)]),bar(file,
    action('Проверить целостность',()=>task('Проверка архива',async()=>show(file.value+' · '+await execute(['verify',file.value])))),
    action('Скачать выбранный',()=>task('Скачивание',()=>download(file.value)))));
   const pairs=names.filter((_,i)=>files[i][1]==='managed');
   if(pairs.length>1){
    const a=picker('Исходная копия',pairs,pairs[1][0]),b=picker('Конечная копия',pairs,pairs[0][0]);
    panel.append(E('h3',{},[txt('Сравнить пакеты и списки файлов')]),bar(a,txt('→'),b,action('Сравнить',()=>compareBackups(a.value,b.value))));
   }
  }
  async function download(name){
   const blob=await fs.exec_direct(helper,name?['archive',name]:['download'],'blob');
   if(!blob.size) throw Error('Нет архива');
   const magic=new Uint8Array(await blob.slice(0,2).arrayBuffer());
   if(magic[0]!==31||magic[1]!==139) throw Error('Получен неверный формат архива');
   const url=URL.createObjectURL(blob);
   const link=document.createElement('a');
   link.href=url;link.download=name||'batchpkg-'+Date.now()+'.tar.gz';link.click();
   setTimeout(()=>URL.revokeObjectURL(url),30000);
  }
  function snapshot(save){
   task('Создание копии',async()=>{
    const saved=await execute(['snapshot']);await settings();
    if(save) await download();
    show(saved.trim()+' · '+size(stats[5]));if(tab===5) draw();
   },true);
  }
  let pollGuard, guardGeneration=0, guardPhase='', guardId='', guardLabel, connectionReport=[];
  function connectionSummary(){
   if(!connectionReport.length) return E('div');
   const [before,after,decision]=connectionReport;
   const values=line=>new Map((line||'').replace(/^(До|После): /,'').split(' · ').filter(Boolean).map(pair=>pair.split(': ')));
   const old=values(before), current=values(after);
   const rows=[];
   for(const [key,value] of old){
    const next=current.get(key)||'—';
    const changed=next!==value;
    rows.push(E('div',{style:'display:grid;grid-template-columns:minmax(0,1.5fr) repeat(2,minmax(0,1fr));gap:.5em;overflow-wrap:anywhere;padding:.45em 0;border-bottom:1px solid #8884'},[
     E('span',{},[txt((changed?'⚠ ':'')+key)]),E('span',{},[txt(value)]),E(changed?'strong':'span',{},[txt(next)])]));
   }
   return E('details',{open:true},[E('summary',{},[txt('Связь до и после последней операции')]),
    E('div',{style:'display:grid;grid-template-columns:1.5fr 1fr 1fr;gap:.5em'},['Проверка','До','После'].map(t=>E('strong',{},[txt(t)]))),
    ...rows,E('p',{},[txt(decision||'')])]);
  }
  async function checkGuard(retry=false){
   clearTimeout(pollGuard);
   const generation=++guardGeneration;
   try {
    const data=(await read('protection')).trim().split('\n');
    if(generation!==guardGeneration)return;
    const [phase,id,left]=data.shift().split(' ');
    const previous=guardPhase;
    guardPhase=phase;
    connectionReport=data;
    if(phase==='idle'){
     guardLabel=null;guardBar.replaceChildren();
     if(previous&&previous!=='idle'&&data.length) guardBar.append(E('strong',{},[txt(data.at(-1))]));
     if(tab===0&&!busy&&previous!==phase) draw();
     return;
    }
    const label=phase==='pending'?'Подтвердите доступ за '+left+' с. Без подтверждения роутер попробует восстановить настройки связи.':
     phase==='applying'?'Защита включена. Ожидание завершения операции APK.':
     phase==='restoring'?'Идёт восстановление настроек связи.':
     'Таймер не работает. Проверьте доступ и сохранённую копию вручную.';
    if(guardLabel&&previous===phase&&guardId===id&&+left>0){
     guardLabel.textContent=label;
    }else{
     guardBar.replaceChildren();
     guardLabel=E('strong',{},[txt(label)]);
     guardId=id;
     const confirm=action('Доступ подтверждаю',()=>task('Подтверждение доступа',async()=>{
      try {await execute(['confirm',id]);} finally {await checkGuard(true);if(tab===0)draw();}
     }),true,(phase!=='stopped'&&(phase!=='pending'||+left<=0)));
     guardBar.append(E('div',{style:'padding:1em;border:2px solid #de792e;border-radius:10px;overflow-wrap:anywhere'},[
      guardLabel,E('p',{},[txt('Проверьте LuCI, SSH и подключение клиентов. Версии пакетов не откатываются.')]),confirm]));
     if(previous!==phase) guardBar.scrollIntoView?.({block:'start'});
    }
   } catch(e){
    if(generation!==guardGeneration)return;
    guardLabel=null;
    guardBar.replaceChildren(E('p',{},[txt('Не удалось проверить таймер. Переподключитесь к LuCI. '+e.message)]));
    if(!retry)return;
   }
   if(root.isConnected!==false&&generation===guardGeneration)pollGuard=setTimeout(()=>checkGuard(true),1500);
  }
  function preview(add,names,hidden=0,op=add?'add':'upgrade'){
   if(!names.length||readonly) return;
   const args=[op,...names];
   const verb={add:'Установить',upgrade:'Обновить',del:'Удалить',fix:'Переустановить'}[op];
   task('Проверка зависимостей',async()=>{
    const raw=await execute(['preview',...args]);
    const plan=parsePlan(raw), chosen=new Set(names);
    const extra=plan.rows.filter(([n])=>!chosen.has(n));
    const risk=plan.rows.filter(([n])=>group(n)>=2).map(([n])=>n);
    const count=/^\( *\d+\/(\d+)\)/m.exec(raw);
    if(!count||plan.rows.length!==Number(count[1])) throw Error('План разобран не полностью. Установка остановлена.\n'+raw);
    const skipped=names.filter(n=>!plan.rows.some(r=>r[0]===n));
    let timeout=0;
    function confirm(){
     const guardChoice=select([[0,'Без таймера'],[120,'2 минуты'],[180,'3 минуты'],[300,'5 минут'],[600,'10 минут']],timeout,v=>{timeout=+v;});
     guardChoice.setAttribute('aria-label','Таймер восстановления');
     ui.showModal((op==='del'||op==='fix')?verb+' · '+names[0]:'План изменений · '+plan.rows.length,[
      cards([['Выбрано',names.length],['Зависимости',extra.length],['Загрузка',plan.download],['Изменение места',plan.space],['Свободно',size(stats[0]*1024)]]),
      E('p',{},[txt('По плану с зависимостями · '+breakdown(plan.rows.map(r=>r[0])))]),
      E('strong',{},[txt(hidden?'Включены скрытые фильтром пакеты: '+hidden+'.':'')]),
      E('p',{},[txt('APK проверил зависимости. Копия настроек перед изменением: '+locationText()+'. Копия не содержит файлы пакетов.')]),
      bar(txt('Таймер подтверждения доступа'),guardChoice),
      E('small',{},[txt('При включённом таймере подтвердите доступ после операции, даже если APK вернул ошибку. Иначе роутер попробует восстановить прежние настройки сети, Wi-Fi, DHCP, firewall, SSH и LuCI. Пакеты останутся изменёнными. Не перезагружайте роутер и не меняйте настройки до подтверждения.')]),
      E('strong',{},[txt(risk.length?'⚠ Возможна потеря доступа. Проверьте '+risk.join(', '):'')]),
      E('p',{},[txt(skipped.length?'Без изменений по плану: '+skipped.join(', '):'')]),
      table(['Пакет','Было','Будет','Категория'],plan.rows.map(([n,a,b])=>[n+(chosen.has(n)?'':' · зависимость'),a,b,badge(n)])),
      details('Технический вывод APK',raw),
      bar(button('Отмена',()=>ui.hideModal()),action('Создать и скачать копию',()=>{
       ui.hideModal();task('Копирование',async()=>{await execute(['snapshot']);await download();return confirm;});
      }),action(verb,()=>{
       ui.hideModal();
       task('Применение пакетов',async()=>{
        show('Если связь прервётся, проверьте историю перед повтором.');
        try {
         last=await execute(timeout?['apply','guarded',String(timeout),...args]:['apply',...args]);
         removeSelection(add,names);
         const checks=last.split('\n').filter(l=>/^(До:|После:|⚠)/.test(l));
         network=checks.find(l=>l.startsWith('После:'))||'';networkAt=network?new Date().toLocaleTimeString('ru-RU'):'';
         show(['APK завершил операцию. Изменений по плану: '+plan.rows.length,...checks].join('\n'),last);
        } finally {
         tab=op==='del'||op==='fix'?2:1;
         await checkGuard(!!timeout);
         await reload();draw();
        }
       },true);
      },true))
     ]);
    }
    return confirm;
   },true);
  }
  const categoryHelp=[
    'Обычные — переводы и прочие компоненты, для которых не определена особая роль. Риск всё равно зависит от их зависимостей.',
    'Интерфейс — части веб-панели. Обновление может временно нарушить отображение страниц или управление настройками.',
    'Сеть — службы подключения, маршрутизации, беспроводного доступа и удалённого управления. Возможен обрыв связи.',
    'Критические — основа системы, драйверы и ключевые библиотеки. Выбираются вручную, замена ядра заблокирована.'
   ];
  function packageInfo(n){
   task('Сведения о пакете',async()=>{
    const current=installed.get(n);
    const meta=async key=>fs.exec_direct(helper,[key,n],'json');
    const local=current?await meta('localmeta'):null;
    const pkg=local?.packages?.find(p=>p.name===n&&p.version===current.version);
    if(current&&!pkg) throw Error('Установленная версия изменилась. Перечитайте списки.');
    let repos=[], problem='';
    if(!held.has(n)){
     try {repos=(await meta('repometa')).filter(p=>p.name===n);}
     catch(err){problem='Не удалось получить сведения из индексов. Обновите списки.';}
    }
    const parts=[];
    const field=(label,value)=>parts.push(E('div',{style:'margin:.55em 0'},[
     E('strong',{style:'display:block;opacity:.8'},[txt(label)]),txt(value)]));
    const list=value=>Array.isArray(value)?value.join(', ')||'Нет':value||'Нет данных';
    const g=group(n);
    field('Описание',pkg?.description||repos[0]?.description||catalog?.get(n)?.description||'Нет описания');
    parts.push(badge(n));
    field('Почему эта категория',reason(n)+(g?categoryHelp[g]:''));
    field('Установлено',pkg?.version||'Нет');
    if(pkg){
     field('На диске',size(pkg['installed-size']));
     field('Зависимости установленной версии',list(pkg.depends));
     field('От этого пакета зависят',list(pkg['reverse-depends']));
    }
    if(!repos.length) field('В репозиториях',held.has(n)?'Проверка отключена в исключениях':problem||'Нет совпадения в текущих индексах');
    for(const p of repos){
     parts.push(E('hr'));
     field('Доступно',p.version);
     field('Репозитории этой версии',list(p.repositories?.filter(r=>!r.endsWith('/installed'))));
     field('Загрузка',size(p['file-size']));
     field('Размер после установки',size(p['installed-size']));
     field('Зависимости этой версии',list(p.depends));
    }
    const controls=bar(button('Закрыть',()=>ui.hideModal()));
    if(pkg&&!readonly&&!held.has(n)){
     if(local.protected!==false) field('Действия','Удаление и переустановка защищённого пакета заблокированы.');
     else {
      const start=op=>{ui.hideModal();preview(false,[n],0,op);};
      if(repos.some(p=>p.version===pkg.version)) controls.append(action('План переустановки',()=>start('fix')));
      else field('Переустановка','Установленная версия не подтверждена в индексах.');
      controls.append(action('План удаления',()=>start('del')));
     }
    }
    return ()=>ui.showModal('Пакет · '+n,[E('div',{style:'max-height:55vh;overflow:auto;overflow-wrap:anywhere'},parts),controls]);
   });
  }
  function overview(){
   const totals=[0,0,0,0];
   let bytes=0, unknown=0;
   for(const [name,p] of updates){
    totals[group(name)]++;
    if(p['file-size']==null||!Number.isFinite(+p['file-size'])) unknown++;
    else bytes+=Number(p['file-size']);
   }
   const stamp=(v,empty)=>+v>0?new Date(+v*1000).toLocaleString('ru-RU'):empty;
   const healthy=/LAN активна: да/.test(network)&&/маршрут IPv4: да/.test(network)&&/DNS openwrt.org: да/.test(network);
   const net=!network?'Не проверена':healthy?'LAN, IPv4 и DNS в норме':'Требует проверки';
   return E('div',{},[
    E('h3',{},[txt('Обновления по категориям')]),
    cards(groups.map((g,i)=>[g,totals[i],()=>open(1,i),colors[i]])),
    cards([['Загрузка без зависимостей',unknown===updates.size&&unknown?'Нет данных':size(bytes)+(unknown?' + ещё '+unknown+' без размера':''),()=>open(1)],
     ['Индексы обновлены',stamp(stats[7],'Нет данных')],
     ['Последняя копия',ready?stamp(stats[6],+stats[5]?'Дата неизвестна':'Нет копии'):'Диск недоступен',()=>open(5)],
     ['Сеть'+(networkAt?' · '+networkAt:''),net,diagnose]])
   ]);
  }
  function categoryHint(){
   const help=categoryHelp;
   const tip=E('span',{id:'batchpkg-tip',role:'tooltip',style:'position:absolute;z-index:1000;top:calc(100% + 6px);right:0;width:min(24rem,78vw);padding:.9rem 1rem;border-radius:.6rem;background:#202529;color:#f4f6f7;box-shadow:0 6px 22px #0005;font-size:13px;line-height:1.55;white-space:normal;text-align:left'},help.map(s=>E('span',{style:'display:block;margin:.4em 0'},[txt(s)])));
   function shape(tag,attrs){
    const node=document.createElementNS('http://www.w3.org/2000/svg',tag);
    for(const [key,value] of Object.entries(attrs)) node.setAttribute(key,value);
    return node;
   }
   const mark=shape('svg',{viewBox:'0 0 24 24',width:22,height:22,preserveAspectRatio:'xMidYMid meet',
    'aria-hidden':'true',style:'display:block;flex:none;width:22px!important;height:22px!important;pointer-events:none'});
   mark.append(shape('circle',{cx:12,cy:12,r:10,fill:'none',stroke:'currentColor','stroke-width':1.7}),
    shape('circle',{cx:12,cy:7.6,r:1.35,fill:'currentColor'}),
    shape('path',{d:'M12 11v6',fill:'none',stroke:'currentColor','stroke-width':2.2,'stroke-linecap':'round'}));
   const icon=E('button',{type:'button','aria-label':'Описание категорий','aria-describedby':'batchpkg-tip',
    style:'all:unset;display:inline-grid!important;place-items:center;cursor:help;box-sizing:border-box!important;width:32px!important;height:32px!important;min-width:32px!important;min-height:32px!important;padding:0!important;border:none!important;background:transparent!important;outline:revert;color:inherit'},[mark]);
   const wrapper=E('span',{style:'position:relative;display:inline-flex;flex:0 0 32px;align-items:center'},[icon,tip]);
   function visible(on){
    tip.hidden=!on;
    if(on&&icon.getBoundingClientRect){
     const x=icon.getBoundingClientRect().right;
     tip.style.right=Math.min(0,x-tip.offsetWidth-12)+'px';
    }
   }
   visible(false);
   wrapper.onmouseenter=icon.onfocus=()=>visible(true);
   wrapper.onmouseleave=icon.onblur=()=>visible(false);
   icon.onclick=()=>visible(true);
   icon.onkeydown=e=>{if(e.key==='Escape') visible(false);};
   return wrapper;
  }
  function suggest(){
   const names=missing.slice();
   const chosen=new Set();
   const submit=action('Добавить в исключения',()=>{
    if(!chosen.size) return;
    ui.hideModal();
    task('Исключения',async()=>{
     await execute(['suggest',...chosen]);removeSelection(false,chosen);removeSelection(true,chosen);
     await reload();draw();show('Добавлено в исключения: '+chosen.size+'. Вернуть пакеты можно на вкладке «Исключения».');
    });
   },true,true);
   const boxes=names.map(n=>{
    const cb=E('input',{type:'checkbox','aria-label':n});
    cb.onchange=()=>{if(cb.checked) chosen.add(n);else chosen.delete(n);submit.disabled=!chosen.size;};
    return cb;
   });
   ui.showModal('Пакеты без совпадений',[
    E('p',{},[txt('В индексах нет установленной версии, APK не предлагает обновления. Причиной может быть сторонняя сборка или неполный индекс. Выбранные пакеты перестанут проверяться, даже если вновь появятся в репозитории. Установленные файлы сохранятся.')]),
    button('Выбрать все',()=>boxes.forEach(cb=>{cb.checked=true;cb.onchange();})),
    table(['Выбор','Пакет','Версия'],names.map((n,i)=>[boxes[i],n,installed.get(n).version])),
    bar(button('Отмена',()=>ui.hideModal()),submit)
   ]);
  }
  function offer(){
   if(!missing.length||readonly) return;
   panel.append(bar(txt('Без совпадений и обновлений: '+missing.length+'.'),button('Выбрать для исключения',suggest)));
  }
  function storagePicker(){
   const choices=[['ram','Оперативная память · /tmp'],...drives];
   if(!choices.some(([key])=>key===storeKey)) choices.push([storeKey,'Сохранённый диск недоступен']);
   const picker=select(choices,storeKey,()=>{});
   picker.disabled=readonly;
   panel.append(E('h3',{},[txt('Хранилище резервных копий')]),
    bar(picker,action('Сохранить место',()=>task('Выбор хранилища',async()=>{
     await execute(['destination',picker.value]);await settings();draw();show('Место сохранения: '+locationText());
    }),true),button('Обновить диски',()=>open(tab))),
    E('p',{},[txt('Для ручных и автоматических копий: '+locationText())]),
    E('p',{},[txt('Подключите доверенный диск с записью в /mnt или /media. Для архивов нужна закрытая папка владельца root. При отключении диска установка остановится.')]));
  }
  let reflow=null;
  function packages(category){
   const add=tab===3, list=tab===2||tab===4;
   const source=tab===1?updates:add?catalog:installed;
   const all=(tab===4?[...held]:[...source.keys()]).filter(n=>!add||!installed.has(n));
   const saved=list?[]:readSelection(add);
   const selected=new Set(saved.filter(([n,v])=>v!=null&&v===fingerprint(add,n)).map(([n])=>n));
   const stale=saved.length-selected.size;
   const summary=E('div',{'aria-live':'polite'});
   let persistent=true, only=false;
   function save(){
    if(!list&&!readonly) persistent=writeSelection(add,[...selected].map(n=>[n,fingerprint(add,n)]));
   }
   if(stale) save();
   const search=E('input',{type:'search',placeholder:'Имя, список имён или описание','aria-label':'Поиск пакетов'});
   search.onpaste=e=>{
    const v=e.clipboardData?.getData('text');
    if(v&&/[\r\n]/.test(v)){
     e.preventDefault();
     search.setRangeText(v.trim().replace(/[\r\n]+/g,', '),search.selectionStart,search.selectionEnd,'end');
     find();
    }
   };
   const info=E('strong'), grid=E('div'), head=E('input',{type:'checkbox','aria-label':'Выбрать найденные без критических'});
   let page=0, filtered=[],key=0,asc=true;
   const filter=select([[-1,'Все категории'],...groups.map((g,i)=>[i,g])],category,v=>{category=+v;find();});
   const per=select([25,50,100,0].map(v=>[v,v||'Все строки']),pageSize,v=>{pageSize=+v;page=0;renderPage();});
   const top=E('div',{style:'scroll-margin-top:85px'}), bottom=E('div'), filters=E('div'), actions=E('div'), sortBox=E('div');
   function turn(delta){
    page=Math.max(0,Math.min(pageCount()-1,page+delta));renderPage();
    if(compact.matches) top.scrollIntoView?.({block:'start'});
   }
   function pager(status){
    const prev=button('←',()=>turn(-1)), next=button('→',()=>turn(1));
    prev.setAttribute('aria-label','Предыдущая страница');next.setAttribute('aria-label','Следующая страница');
    prev.disabled=page===0;next.disabled=page+1>=pageCount();
    return compact.matches?E('div',{class:'bp53-pages'},[prev,status,next]):bar(prev,status,next);
   }
   const hiddenCount=()=>selected.size-filtered.reduce((sum,n)=>sum+Number(selected.has(n)),0);
   const review=action('Проверить выбранные',()=>preview(add,[...selected],hiddenCount()),true);
   const selectedOnly=button('Только выбранные',()=>{
    only=!only;
    if(only){search.value='';filter.value='-1';category=-1;}
    find();
   });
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
    if(!list){
     selectedOnly.disabled=!only&&!selected.size;
     selectedOnly.textContent=only?'Показать все':'Только выбранные';
     selectedOnly.setAttribute('aria-pressed',String(only));
     const names=[...selected];
     let total=0,unknown=0;
     for(const n of names){const b=bytes(n);if(b==null||!Number.isFinite(+b)) unknown++;else total+=Number(b);}
     const caption=selected.size?'Выбрано '+selected.size+' · Скрыто фильтром '+hiddenCount()+' · Загрузка без зависимостей ≈ '+size(total)+(unknown?' + нет размера для '+unknown:''):'';
     const lines=[];
     if(caption) lines.push(E('strong',{},[txt(caption)]),E('div',{},[txt(breakdown(names))]));
     if(!persistent) lines.push(txt('Хранилище браузера недоступно. Выбор сохранится до перезагрузки страницы.'));
     summary.replaceChildren(...lines);
    }
    every.disabled=readonly||only||!allowed.length||category!==-1||!!search.value.trim();
    const pool=filtered.filter(eligible);
    head.disabled=readonly||!pool.length||(add&&!only&&!search.value.trim()&&category===-1);
    head.checked=!!pool.length&&pool.every(n=>selected.has(n));
    head.indeterminate=!head.checked&&pool.some(n=>selected.has(n));
   }
   function choose(items,yes){
    items.forEach(n=>{if(eligible(n)){if(yes) selected.add(n);else selected.delete(n);}});
    changed();
   }
   function changed(){
    save();
    if(only) find();else renderPage();
   }
   head.onchange=()=>choose(filtered,head.checked);
   function find(initial){
    const q=search.value.toLowerCase().trim();
    const phrase=q.length>1&&q.startsWith('"')&&q.endsWith('"');
    const words=phrase?[q.slice(1,-1)]:[...new Set(q.split(/[\s,;]+/).filter(Boolean))];
    const multi=words.length>1;
    const exact=new Set(), parts=[];
    for(const word of words){
     if(word.startsWith('=')) exact.add(word.slice(1));
     else if(multi&&source.has(word)) exact.add(word);
     else parts.push(word);
    }
    filtered=all.filter(n=>{
     if((only&&!selected.has(n))||(category>=0&&group(n)!==category)) return false;
     const name=n.toLowerCase();
     if(!q||exact.has(name)) return true;
     if(!words.length) return false;
     const haystack=multi?name:name+' '+(source.get(n)?.description||'').toLowerCase();
     return parts.some(part=>haystack.includes(part));
    });
    filtered.sort((a,b)=>(asc?1:-1)*collator.compare(value(a),value(b)));
    page=0;if(initial!==true)renderPage();
   }
   function renderPage(){
    count();
    top.replaceChildren(pager(info));
    bottom.replaceChildren();
    if(compact.matches&&pageCount()>1) bottom.append(pager(E('strong',{},[txt('Страница '+(page+1)+' из '+pageCount())])));
    const columns=add?[0,1,3,4]:[0,1,2,3,4];
    const labels=['Пакет','Категория','Установлено','Доступно',list?'На диске':'Загрузка'];
    sortBox.replaceChildren();
    if(compact.matches){
     const order=select(columns.map(i=>[i,'По полю «'+labels[i]+'»']),key,v=>{key=+v;asc=true;find();});
     order.setAttribute('aria-label','Сортировка пакетов');
     const dir=button(asc?'↑':'↓',()=>{asc=!asc;find();});
     dir.setAttribute('aria-label',asc?'По возрастанию. Изменить порядок':'По убыванию. Изменить порядок');
     sortBox.append(E('div',{class:'bp53-controls bp53-order'},[order,dir]));
     if(!list) sortBox.append(E('label',{class:'bp53-master'},[head,txt('Выбрать найденные без критических')]));
    }
    const headers=columns.map(i=>button(labels[i]+(i===key?(asc?' ↑':' ↓'):''),()=>{
     asc=key===i?!asc:true;key=i;find();
    }));
    if(!list) headers.unshift(head);
    headers.push('Исключения');
    const pageRows=pageSize?filtered.slice(page*pageSize,(page+1)*pageSize):filtered;
    const rows=pageRows.map(n=>{
     const title=E('span',{title:source.get(n)?.description||''},[txt(n)]);
     const more=button('Подробнее',()=>packageInfo(n));
     more.setAttribute('aria-label','Подробнее · '+n);
     const cells=[compact.matches?title:E('div',{style:'display:flex;align-items:center;gap:.6em;flex-wrap:wrap'},[title,more]),badge(n),installed.get(n)?.version||'—',[...(available(n)?.versions||[])].join(', ')||'—',size(bytes(n))];
     const row=columns.map(i=>cells[i]);
     if(!list){
      const cb=E('input',{type:'checkbox','aria-label':n});
      cb.disabled=readonly||held.has(n)||n==='kernel';
      cb.checked=selected.has(n);
      cb.onchange=()=>{if(cb.checked) selected.add(n);else selected.delete(n);save();if(only) find();else count();};
      row.unshift(cb);
     }
     row.push(action(held.has(n)?'Вернуть':'Исключить',()=>toggle(n)));
     if(compact.matches) return mobileCard(title,list?null:row[0],cells[1],
      columns.filter(i=>i>=2).map(i=>[labels[i],cells[i]]),E('div',{style:'display:flex;gap:4px;flex-wrap:wrap;justify-content:flex-end'},[more,row[row.length-1]]));
     return row;
    });
    grid.replaceChildren(rows.length?(compact.matches?E('div',{class:'bp53-list'},rows):table(headers,rows)):E('p',{},[txt('В этом списке ничего нет. Проверьте фильтр и индексы.')]));
   }
   search.oninput=find;
   filter.setAttribute('aria-label','Категория');
   per.setAttribute('aria-label','Строк на странице');
   const help='Список имён через пробел, запятую или новую строку. =имя для точного поиска, двойные кавычки для фразы.';
   const guidance=(add?'Для общего выбора в каталоге задайте фильтр. ':'')+'Галочка действует на все страницы фильтра. Критические пакеты выбираются вручную. Исключения и ядро пропускаются. Отметки сохраняются в этом браузере.'+(add?'':' «Обновить все» включает сетевые пакеты и интерфейс, кроме исключённых.');
   panel.append(filters);
   if(stale) panel.append(E('p',{},[txt('Сняты отметки для пакетов с изменившейся версией или доступностью: '+stale)]));
   if(tab===1) offer();
   panel.append(actions,summary,sortBox,top,grid,bottom);
   reflow=()=>{
    filters.replaceChildren();
    actions.replaceChildren();
    if(compact.matches){
     filters.append(E('div',{class:'bp53-controls bp53-filters'},[
      E('div',{class:'bp53-wide'},[search]),filter,categoryHint(),per]));
     filters.append(E('details',{},[E('summary',{},[txt('Как искать и выбирать')]),E('p',{},[txt(help+(list?'':' '+guidance))])]));
    }else filters.append(bar(search,filter,categoryHint(),per),E('small',{},[txt(help)]));
    if(!list){
     const clear=action('Очистить выбор',()=>{selected.clear();only=false;changed();});
     const ordinary=action('Выбрать обычные',()=>{selected.clear();choose(filtered.filter(n=>group(n)===0),true);});
     if(compact.matches){
      const controls=E('div',{class:'bp53-controls'},[selectedOnly,clear]);
      if(!add) controls.append(ordinary,every);
      controls.append(E('div',{class:'bp53-wide bp53-bar'},[review]));
      actions.append(controls);
     }else{
      const choices=bar(selectedOnly,clear,review);
      if(!add) choices.append(ordinary,every);
      actions.append(choices,E('p',{},[txt(guidance)]));
     }
    }
    renderPage();
   };
   find(true);
   reflow();
  }
  let monitoring={};
  async function loadMonitoring(){
   const [line,lastScan]=(await read('monitoring')).trim().split('\n');
   const [period,hour,bot,transport]=line.split(' ');
   monitoring={period,hour,enabled:bot==='yes',curl:transport==='yes',lastScan};
  }
  function monitorControls(){
   const {period,hour,enabled,curl,lastScan}=monitoring;
   const interval=select([['off','Отключено'],['6','Каждые 6 часов'],['12','Каждые 12 часов'],['daily','Ежедневно'],['weekly','По воскресеньям']],period,updateHour);
   const hours=select(Array.from({length:24},(_,i)=>[i,String(i).padStart(2,'0')+':17']),hour,()=>{});
   interval.setAttribute('aria-label','Период проверки APK');
   hours.setAttribute('aria-label','Время проверки APK');
   interval.disabled=readonly;
   function updateHour(){hours.disabled=readonly||!['daily','weekly'].includes(interval.value);}
   updateHour();
   function run(args,message){
    task(message,async()=>{
     try {
      const result=await execute(args);
      show(result.trim()||message);
     } finally {
      if(args[0]==='monitor') await reload();
      await loadMonitoring();draw();
     }
    },args[0]==='monitor');
   }
   panel.append(E('h3',{},[txt('Проверка обновлений APK')]),
    E('p',{},[txt('Проверка обновляет индексы с учётом исключений. Пакеты не устанавливаются. Время роутера, запуск на 17-й минуте часа. Интервалы отсчитываются от 00:17.')]),
    bar(interval,hours,action('Сохранить проверку',()=>run(['autoscan',interval.value,hours.value],'Расписание проверки сохранено')),
     action('Проверить пакеты сейчас',()=>run(['monitor','now'],'Проверка пакетов'),true)),
    E('p',{},[txt(lastScan||'Проверка по расписанию ещё не выполнялась.')]),
    E('h3',{},[txt('Telegram · '+(enabled?'уведомления включены':'уведомления отключены'))]),
    E('p',{},[txt('Проверки по расписанию и «Проверить пакеты сейчас» отправляют число обновлений, до 15 имён и доступные версии. Повторы пропускаются до перезагрузки. «Обновить списки» сообщений не отправляет.')]));
   if(!curl) panel.append(E('p',{},[txt('Для Telegram установите пакет curl во вкладке «Доступные».')]));
   if(readonly)return;
   if(curl){
    const token=E('input',{type:'password','aria-label':'Токен бота',placeholder:'Токен бота',autocomplete:'new-password',style:'max-width:100%;font-size:16px'});
    const chat=E('input',{type:'text','aria-label':'ID чата',placeholder:'Числовой ID чата',autocomplete:'off',style:'max-width:100%;font-size:16px'});
    const save=action('Сохранить и включить Telegram',()=>task('Настройка Telegram',async()=>{
     const key=token.value.trim(), id=chat.value.trim();
     if(!/^[0-9]{1,20}:[A-Za-z0-9_-]{20,128}$/.test(key)||!/^-?[1-9][0-9]{0,19}$/.test(id))throw Error('Проверьте токен и числовой ID чата.');
     token.value='';
     const path='/tmp/luci-batchpkg/telegram.input';
     try {
      await fs.write(path,key+'\n'+id+'\n',384);
      await execute(['botstore']);
     } finally {await fs.write(path,'',384).catch(()=>{});}
     await loadMonitoring();draw();show('Telegram включён. Для проверки отправьте тестовое сообщение.');
    }));
    panel.append(E('details',{},[E('summary',{},[txt(enabled?'Заменить токен и чат':'Настроить Telegram')]),
     E('p',{},[txt('Создайте бота через @BotFather и напишите ему /start. Используйте HTTPS для LuCI. Токен хранится на роутере и может попасть в резервные копии.')]),
     bar(token,chat,save)]));
   }
   if(enabled) panel.append(bar(action('Отправить тест',()=>run(['bottest'],'Проверка Telegram'),false,!curl),
    action('Отключить и удалить токен',()=>ui.showModal('Удалить настройки Telegram?',[
     E('p',{},[txt('Расписание проверок сохранится. Для повторного включения понадобятся токен и ID чата.')]),
     bar(button('Отмена',()=>ui.hideModal()),action('Удалить токен',()=>{ui.hideModal();run(['botclear'],'Telegram отключён');}))]))));
  }
  function options(){
   monitorControls();
   storagePicker();
   const field=E('input',{type:'number',min:4,max:4096,step:1,value:stats[3],style:'max-width:9em','aria-label':'Резерв МиБ'});
   const track=select([['stable','Stable'],['development','Development']],stats[4],()=>{});
   panel.append(E('h3',{},[txt('Параметры APK')]),
    bar(txt('Оставлять свободно, МиБ'),field,txt('Канал приложения'),track,action('Сохранить',()=>task('Настройки',async()=>{
     await execute(['settings',field.value,track.value]);await settings();versionInfo='';draw();show('Настройки сохранены');
    }),true)),
    E('h3',{},[txt('luci-app-batchpkg · '+VERSION)]),
    bar(E('a',{href:'https://github.com/Yrasoff/luci-app-batchpkg',target:'_blank',rel:'noopener'},[txt('Yrasoff/luci-app-batchpkg')]),
     txt('Сохранённый канал: '+stats[4]),action('Проверить обновления',()=>task('Проверка GitHub',async()=>{
      versionInfo='';draw();
      const info=(await execute(['check'])).trim();
      if(!/^\d+\.\d+\.\d+ [a-f0-9]{64} (stable|development) (https|usign)$/.test(info)) throw Error('Некорректный ответ проверки. Обновите страницу через Ctrl+F5.');
      versionInfo=info;notice.replaceChildren();draw();
     }))));
   if(!versionInfo) return;
   const [latest,hash,channel,mode]=versionInfo.split(' ');
   if(!newer(latest)){panel.append(E('p',{},[txt('Версия канала '+latest+'. Новых версий нет.')]));return;}
   const trust=mode==='usign'?'Роутер проверит SHA-256 и подпись usign по установленному ключу.':
    'Установщик и SHA-256 поступают из одного репозитория GitHub. Проверка подписи не настроена.';
   const update=action('Обновить приложение',()=>{
    ui.showModal('Установить '+latest+'?',[
     E('p',{},[txt('Источник — Yrasoff/luci-app-batchpkg · '+channel+'. '+trust)]),
     E('p',{},[txt('После проверки роутер сохранит копию настроек и запустит установщик с правами root. Сеанс LuCI может завершиться.')]),
     bar(button('Отмена',()=>ui.hideModal()),action('Установить версию '+latest,()=>{
      ui.hideModal();task('Обновление приложения',async()=>{
       await execute(['selfupdate',latest,hash,channel,mode]);
       versionInfo='';
       panel.replaceChildren();
       const live=liveVersion(await read('info'));
       if(live!==latest) throw Error('Ожидалась версия '+latest+', на роутере '+(live||'версия неизвестна')+'. Проверьте состояние по SSH перед повтором.');
       show('Установлена версия '+live+'. Перезагрузка LuCI…');
       window.location.reload();
      },true);
     },true))
    ]);
   },true);
   panel.append(E('p',{},[txt('Доступна версия '+latest+'. '+trust)]),bar(update),details('SHA-256 установщика',hash));
  }
  function open(i,category=-1){
   return task('Загрузка',async()=>{
    if(i===3&&!catalog) catalog=indexed(await query('catalog'));
    if(i===6) report=await read('history');
    if([0,4,5,7].includes(i)) await settings();
    if(i===0||i===7) await loadMonitoring();
    if(i===5&&tab!==5) await loadPolicy();
    tab=i;notice.replaceChildren();draw(category);
   });
  }
  function navigation(){
   if(!compact.matches){nav.replaceChildren(bar(...tabs.map((label,i)=>button(label,()=>open(i),tab===i))));return;}
   const picker=select(tabs.map((name,i)=>[i,name]),tab,value=>{picker.value=String(tab);open(+value);});
   picker.setAttribute('aria-label','Раздел приложения');
   nav.replaceChildren(E('div',{class:'bp53-nav'},[picker]));
  }
  function resize(){
   if(root.isConnected===false){compact.removeEventListener?.('change',resize);return;}
   navigation();if(reflow) reflow();
  }
  compact.addEventListener?.('change',resize);
  function draw(category=-1){
   header.replaceChildren(cards([['Обновления',updates.size,()=>open(1)],['Установлено',installed.size,()=>open(2)],['Исключения',held.size,()=>open(4)],['Свободно на /',size(stats[0]*1024)]]),
    bar(action('Обновить списки',()=>refresh(true),true),button('Перечитать',()=>refresh(false)),txt('Linux '+stats[2]+' · /tmp '+size(stats[1]*1024))));
   navigation();reflow=null;
   panel.replaceChildren();
   if(tab===0){
    panel.append(overview(),connectionSummary(),
     bar(button('Настроить проверку APK',()=>open(7)),txt(monitoring.lastScan||'Нет результатов автоматической проверки')),
     bar(button('Проверить сеть',diagnose),action('Проверить защиту',()=>task('Проверка защиты',async()=>{
      show((await execute(['guardtest'])).trim());
     }))),block(network||'Проверка сети ещё не выполнялась.'),
     details('Старая версия вне индекса ('+outdated.length+')',outdated.join('\n')||'Нет'),
     details('Без совпадения и обновлений ('+missing.length+')',missing.join('\n')||'Нет'));
    offer();
   } else if(tab<=4) packages(category);
   else if(tab===5){
    storagePicker();
    panel.append(E('h3',{},[txt('Последняя копия конфигурации')]),
     E('p',{},[txt('Архив содержит пароли и ключи. '+(storeKey==='ram'?'В памяти остаётся одна копия до перезагрузки.':'На диске создаются отдельные архивы с датой и временем. Лимит хранения настраивается ниже.'))]),
     bar(txt(+stats[5]?size(stats[5]):'Пока нет доступной копии'),action('Создать копию',()=>snapshot(false),true,!ready),
     action('Скачать архив',()=>task('Скачивание',download),false,!ready||!+stats[5])));
    backupOptions();
   }
   else if(tab===6) panel.append(bar(button('Обновить журнал',()=>open(6)),txt('Последние 40 записей до перезагрузки')),block(report||'Нет записей'),details('Последний вывод APK на странице',last||'Нет данных'));
   else options();
  }
  panel.append(action('Обновить списки',()=>refresh(true)),button('Перечитать',()=>refresh(false)));
  refresh(false);
  checkGuard(true);
  return root;
 }
});
