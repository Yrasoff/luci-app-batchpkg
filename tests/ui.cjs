const assert=require('node:assert/strict');
class Element {
 constructor(tag){this.tag=tag;this.value='';this.children=[]}
 append(...nodes){this.children.push(...nodes)}
 replaceChildren(...nodes){this.children=nodes}
 all(){return [this,...this.children.flatMap(n=>n instanceof Element?n.all():[])]}
 setAttribute(k,v){this[k]=v}
 addEventListener(k,v){this[k]=v}
}
let downloaded=false;Element.prototype.click=function(){if(this.tag==='a')downloaded=true;};
const main=new Element('main'), dialog=new Element('aside');
global.document={createElementNS:(ns,t)=>new Element(t),createTextNode:s=>s,createElement:t=>new Element(t),querySelector:t=>t==='aside'?dialog:main};
global.window=global;
const screenQuery={matches:false,addEventListener(k,fn){this[k]=fn;}};
window.matchMedia=()=>screenQuery;
let reloads=0;
window.location={reload:()=>{reloads++;}};
const storage=new Map();
global.localStorage={getItem:k=>storage.get(k)??null,setItem:(k,v)=>storage.set(k,v),removeItem:k=>storage.delete(k)};

(async()=>{
const code=require('fs').readFileSync('htdocs/luci-static/resources/view/batchpkg.js','utf8');
 const E=(tag,attrs={},children=[])=>{
 const el=document.createElement(tag);
 for(const [k,v] of Object.entries(attrs)) typeof v==='function'?el.addEventListener(k,v):el.setAttribute(k,v);
 el.append(...[children].flat()); return el};
 const modal=document.querySelector('aside');
 const ui={showModal:(t,c)=>modal.replaceChildren(t,...c),hideModal:()=>modal.replaceChildren()};
 const names=['kmod-usb','dnsmasq','luci-app-acme','luci-i18n-acme-ru','luci-i18n-openvpn-ru',...Array.from({length:53},(_,i)=>'test'+i)];
 const arr=names.map(name=>({name,version:'2','file-size':1024}));
 const data={policy:'off 3 0 65536\nconfig-20261220-050000-abc123.tar.gz managed\nconfig-20261219-050000-abc123.tar.gz managed\n',info:'disk',storage:'ram yes \n'+'a'.repeat(64)+' /mnt/Disk One\n',stats:'26661716 1998416 6.12.112 4 stable 4081 1700000000 1700000123',versions:arr,
 installed:[...arr.map(x=>({...x,version:'1'})),...Array.from({length:5},(_,i)=>({name:'extra'+i,version:'1'}))],
 updates:arr,catalog:[...arr,{name:'newpkg',version:'4',description:'<img src=x>'}],
 history:'ok',check:'0.7.0 '+'a'.repeat(64)+' stable https',health:'SSH',download:new Blob([new Uint8Array([31,139])])};
 const calls=[];
 const fs={exec_direct:async(path,args)=>{
  const [cmd,op,...pack]=args;
  if(cmd==='info') return 'batchpkg='+(data.live||'0.7.0')+' '+data.info;
  calls.push(args);
  if(cmd==='suggest') data.info='disk\n'+args.slice(1).join('\n');
  if(cmd==='destination') data.storage=op+' yes batchpkg-123456\n'+op+' /mnt/Disk One\n';
  if(cmd==='hold')data.info='disk\n'+op;
  if(cmd==='unhold')data.info='disk';
  if(cmd==='localmeta')return {protected:op==='dnsmasq',packages:[{name:op,version:'1','installed-size':4096,depends:['liba'],'reverse-depends':['client']}]};
  if(cmd==='repometa')return [{name:op,version:'1',repositories:['https://example.test/feed'],depends:['libb']}];
  if(cmd==='preview'&&['fix','del'].includes(op))return '(1/1) '+(op==='fix'?'Reinstalling ':'Purging ')+pack[0]+' (1)\nBATCHPKG_STATUS=0\n';
  if(cmd==='manifest') return JSON.stringify([{name:'app',version:op.includes('1220')?'2':'1'}])+'\n---FILES---\netc/config/network\nBATCHPKG_STATUS=0\n';
  if(['verify','retention','schedule'].includes(cmd))return 'OK\nBATCHPKG_STATUS=0\n';
  if(cmd==='download')return data.download;
  if(cmd==='preview')return 'Need to download 11 KiB of packages.\nAfter this operation, 0 B of additional disk space will be used.\n'+pack.map((n,i)=>'('+ (i+1)+'/'+pack.length+') '+(op==='add'?'Installing ':'Upgrading ')+n+' (1 -> 2)').join('\n')+'\nBATCHPKG_STATUS=0\n';
  if(['suggest','destination','check','selfupdate','apply','snapshot','refresh','hold','unhold','settings'].includes(cmd))return (data[cmd]||'ok')+'\nBATCHPKG_STATUS=0\n';
  assert(cmd in data,cmd);return data[cmd];
 }};
 const view=new Function('view','E','fs','ui','L',code)({extend:x=>x},E,fs,ui,{hasViewPermission:()=>true});
 main.append(view.render());
 const tick=()=>new Promise(resolve=>setImmediate(resolve));
 const elements=()=>[...dialog.all(),...main.all()];
 function find(label){return elements().find(n=>n.tag==='button'&&n.children[0]===label);}
 function checkbox(label){return elements().find(n=>n['aria-label']===label);}
 function contains(text){return elements().some(n=>n.children.some(s=>typeof s==='string'&&s.includes(text)));}
 async function click(label){
  const b=find(label);assert(b&&!b.disabled,label);b.click();await tick();
 }
 await tick();
 await click('Обзор');assert(contains('Старая версия вне индекса (58)'));assert(contains('Без совпадения и обновлений (5)'));
 assert(contains('Проверка сети ещё не выполнялась.'));
 await click('Проверить сеть');assert(!contains('Проверка сети ещё не выполнялась.'));
 assert(elements().some(n=>n.tag==='pre'&&n.children.includes('SSH')));
 data.health='new status';await click('Проверить сеть');assert(contains('new status')&&!contains('SSH'));
 await click('Выбрать для исключения');await click('Отмена');assert(!calls.some(a=>a[0]==='suggest'));
 await click('Выбрать для исключения');assert(find('Добавить в исключения').disabled);
 const one=checkbox('extra0');one.checked=true;one.onchange();await click('Добавить в исключения');
 assert(contains('Без совпадения и обновлений (4)'));
 await click('Выбрать для исключения');await click('Выбрать все');await click('Добавить в исключения');
 assert.equal(calls.filter(a=>a[0]==='suggest').at(-1).length,5);
 await click('Обновления');
 const tip=elements().find(n=>n.role==='tooltip'),icon=checkbox('Описание категорий');
 const svg=icon.children[0];
 assert.equal(svg.tag,'svg');assert.equal(svg.width,svg.height);
 assert.equal(svg.viewBox,'0 0 24 24');assert.equal(svg.children[0].tag,'circle');
 assert.equal(svg.preserveAspectRatio,'xMidYMid meet');
 assert(tip.hidden);icon.onfocus();assert(!tip.hidden&&tip.children.length===4);
 icon.onkeydown({key:'Escape'});assert(tip.hidden);
 const wrap=elements().find(n=>n.children.includes(icon));wrap.onmouseenter();assert(!tip.hidden);wrap.onmouseleave();assert(tip.hidden);
 await click('Выбрать обычные');await click('→');await click('Проверить выбранные');
 const targets=calls.find(a=>a[0]==='preview');
 assert.equal(targets.length-2,55);
 assert(!targets.includes('luci-app-acme')&&!targets.includes('dnsmasq')&&!targets.includes('kmod-usb'));
 assert(contains('11 KiB')&&contains('0 B'));
 await click('Отмена');assert(!calls.some(a=>a[0]==='apply'));
 await click('Обновить все (57)');await click('Отмена');
 await click('Очистить выбор');
 const q=checkbox('Поиск пакетов');q.value='luci-i18n';q.oninput();
 const head=checkbox('Выбрать найденные без критических');head.checked=true;head.onchange();
 await click('Проверить выбранные');await click('Обновить');
 assert.deepEqual(calls.find(a=>a[0]==='apply'),['apply','upgrade','luci-i18n-acme-ru','luci-i18n-openvpn-ru']);
 await click('Установленные');await click('Исключить');await click('Исключения');await click('Вернуть');
 await click('Доступные');const cb=checkbox('newpkg');cb.checked=true;cb.onchange();await click('Проверить выбранные');await click('Установить');
 assert(calls.some(a=>a.join(' ')==='apply add newpkg'));
 await click('Резервные копии');assert(contains('/tmp/luci-batchpkg/config.tar.gz'));
 const dest=elements().find(n=>n.tag==='select');dest.value='a'.repeat(64);
 await click('Сохранить место');assert(contains('/mnt/Disk One/batchpkg-123456'));
 assert(contains('свободно 64 МиБ'));
 checkbox('Периодичность').value='daily';await click('Сохранить расписание');
 assert(calls.some(args=>args.join(' ')==='schedule daily 3'));
 checkbox('Оставлять копий').value='7';await click('Сохранить лимит');
 assert(calls.some(args=>args.join(' ')==='retention 7'));
 await click('Проверить целостность');assert(contains('OK'));
 await click('Сравнить');assert(contains('app 1 → 2'));await click('Закрыть');
 await click('Создать копию');assert(!find('Скачать архив').disabled);
 const original=global.setTimeout;
 global.setTimeout=f=>{f();};
 await click('Скачать архив');assert(downloaded);
 global.setTimeout=original;
 await click('История');await click('Настройки');await click('Проверить обновления');
 assert(contains('Новых версий нет.'));
 data.check='0.7.1 '+'b'.repeat(64)+' stable https';
 await click('Проверить обновления');
 assert(!elements().some(n=>n.tag==='input'&&n.type==='text'));
 assert(contains('Проверка подписи не настроена'));
 await click('Обновить приложение');await click('Отмена');
 assert(!calls.some(x=>x[0]==='selfupdate'));
 await click('Обновить приложение');await click('Установить версию 0.7.1');
 assert.equal(reloads,0);assert(contains('Ожидалась версия'));
 await click('Настройки');await click('Проверить обновления');
 data.live='0.7.1';
 await click('Обновить приложение');await click('Установить версию 0.7.1');
 assert.equal(reloads,1);delete data.live;await click('Настройки');
 assert.deepEqual(calls.find(x=>x[0]==='selfupdate'),['selfupdate','0.7.1','b'.repeat(64),'stable','https']);
 data.check='0.7.2 '+'c'.repeat(64)+' stable usign';
 await click('Проверить обновления');assert(contains('подпись usign'));
 data.check='0.7.2 bad stable https';await click('Проверить обновления');
 assert(!find('Обновить приложение'));
 assert.equal(storage.size,0);
 await click('Обновления');
 const type=value=>{const el=checkbox('Поиск пакетов');el.value=value;el.oninput();};
 type('test1, DNSMASQ;test1 test2');
 assert(checkbox('dnsmasq')&&checkbox('test1')&&checkbox('test2')&&!checkbox('test10'));
 type('=test1');assert(checkbox('test1')&&!checkbox('test10'));
 const input=checkbox('Поиск пакетов');input.setRangeText=v=>{input.value=v;};
 input.onpaste({preventDefault(){},clipboardData:{getData:()=> 'test1\r\ndnsmasq'}});
 const bulk=checkbox('Выбрать найденные без критических');bulk.checked=true;bulk.onchange();
 assert(contains('Выбрано 2')&&contains('≈ 2 КиБ')&&contains('Обычные 1 · Сеть 1'));
 type('=test1');assert(contains('Скрыто фильтром 1'));
 await click('Проверить выбранные');assert(contains('Включены скрытые фильтром пакеты: 1'));
 await click('Отмена');
 await click('Только выбранные');assert(checkbox('test1')&&checkbox('dnsmasq')&&!checkbox('test2'));
 await click('Доступные');assert(!checkbox('newpkg').checked);
 const pkg=checkbox('newpkg');pkg.checked=true;pkg.onchange();
 assert.equal(storage.size,2);
 main.replaceChildren(view.render());await tick();
 assert(checkbox('test1').checked&&checkbox('dnsmasq').checked);
 await click('Доступные');assert(checkbox('newpkg').checked);
 await click('Очистить выбор');
 await click('Обновления');await click('Перечитать');assert(checkbox('test1').checked);
 arr.find(p=>p.name==='test1').version='3';await click('Перечитать');
 assert(!checkbox('test1').checked&&checkbox('dnsmasq').checked);
 assert(contains('Сняты отметки'));
 type('=dnsmasq');await click('Исключить');assert(!checkbox('dnsmasq'));assert.equal(storage.size,0);
 await click('Исключения');await click('Вернуть');
 const orig=window.localStorage;window.localStorage=null;
 await click('Обновления');const a=checkbox('test2');a.checked=true;a.onchange();
 assert(contains('Хранилище браузера недоступно'));
 await click('Обзор');await click('Обновления');assert(checkbox('test2').checked);
 window.localStorage=orig;
 const resize=mobile=>{screenQuery.matches=mobile;screenQuery.change();};
 const cards=()=>main.all().filter(n=>n.class==='bp53-item');
 const pick=async (label,v)=>{const el=checkbox(label);el.value=String(v);el.onchange();await tick();};
 type('=test2');resize(true);
 assert.equal(cards().length,1);assert(checkbox('test2').checked);
 assert(!main.all().some(n=>n.tag==='table'));
 assert(contains('Установлено')&&contains('Доступно')&&contains('Загрузка'));
 await click('Проверить выбранные');assert(contains('Было')&&contains('Будет'));await click('Отмена');
 type('');await pick('Строк на странице',25);
 assert.equal(cards().length,25);
 await click('→');assert(contains('Страница 2 из 3'));
 resize(false);assert(main.all().some(n=>n.tag==='table'&&n.children.length===26));
 resize(true);assert(contains('Страница 2 из 3'));
 await pick('Сортировка пакетов',1);await click('↑');assert(find('↓'));
 type('=test2 =test3');
 const master=checkbox('Выбрать найденные без критических');master.checked=true;master.onchange();
 assert(checkbox('test2').checked&&checkbox('test3').checked);
 resize(false);assert(find('Категория ↓')&&checkbox('test3').checked);
 resize(true);await pick('Раздел приложения',2);assert(cards().length&&contains('На диске'));
 await pick('Раздел приложения',3);assert(checkbox('newpkg')&&cards().length);
 main.replaceChildren(view.render());await tick();await pick('Раздел приложения',1);
 assert.equal(cards().length,25);
 const tap=async label=>{const el=checkbox(label);assert(el,label);el.click();await tick();};
 await pick('Раздел приложения',0);
 assert(contains('58 КиБ')&&contains('Индексы обновлены')&&contains('Последняя копия'));
 await tap('Открыть · Сеть');assert.equal(checkbox('Категория').value,'2');
 assert(checkbox('dnsmasq')&&!checkbox('test1'));
 await tap('Подробнее · dnsmasq');assert(!find('План удаления')&&contains('заблокированы'));await click('Закрыть');
 await tap('Открыть · Установлено');
 await tap('Подробнее · test1');
 assert(contains('liba')&&contains('libb')&&contains('client')&&contains('https://example.test/feed'));
 await click('План удаления');assert(contains('Удалён'));await click('Отмена');
 assert(!calls.some(x=>x[0]==='apply'&&x[1]==='del'));
 resize(false);await tap('Подробнее · test1');await click('План переустановки');await click('Переустановить');
 assert(calls.some(x=>x.join(' ')==='apply fix test1'));
 await tap('Подробнее · test1');await click('План удаления');await click('Удалить');
 assert(calls.some(x=>x.join(' ')==='apply del test1'));
 console.log('UI OK');
})();
