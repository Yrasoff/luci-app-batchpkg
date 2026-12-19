const assert=require('node:assert/strict');
class Element {
 constructor(tag){this.tag=tag;this.children=[]}
 append(...nodes){this.children.push(...nodes)}
 replaceChildren(...nodes){this.children=nodes}
 all(){return [this,...this.children.flatMap(n=>n instanceof Element?n.all():[])]}
 setAttribute(k,v){this[k]=v}
 addEventListener(k,v){this[k]=v}
}
const main=new Element('main'), dialog=new Element('aside');
global.document={createTextNode:s=>s,createElement:t=>new Element(t),querySelector:t=>t==='aside'?dialog:main};
global.window=global;
(async()=>{
const code=require('fs').readFileSync('htdocs/luci-static/resources/view/batchpkg.js','utf8');
 const E=(tag,attrs={},children=[])=>{
 const el=document.createElement(tag);
 for(const [k,v] of Object.entries(attrs)) typeof v==='function'?el.addEventListener(k,v):el.setAttribute(k,v);
 el.append(...[children].flat()); return el};
 const modal=document.querySelector('aside');
 const ui={showModal:(t,c)=>modal.replaceChildren(t,...c),hideModal:()=>modal.replaceChildren()};
 const arr=Array.from({length:58},(_,i)=>({name:['kmod-usb','dnsmasq','hostapd-common','luci-app-acme'][i]||'test'+i,version:'2'}));
 window.calls=[];
 const fs={exec_direct:async(path,args)=>{calls.push(args);return ({info:'disk',preview:'(1/1) Upgrading netifd (1 -> 2)\nBATCHPKG_STATUS=0\n',versions:arr,installed:[...arr.map(x=>({...x,version:'1'})),...Array.from({length:5},(_,i)=>({name:'extra'+i,version:'1'}))],updates:arr,catalog:[...arr,{name:'newpkg',version:'4',description:'<img src=x>'}]})[args[0]]||'ok\nBATCHPKG_STATUS=0\n'}};
 document.querySelector('main').append(new Function('view','E','fs','ui','L',code)({extend:x=>x},E,fs,ui,{hasViewPermission:()=>true}).render());
const tick=()=>new Promise(resolve=>setImmediate(resolve));
async function click(label){
 const b=[...main.all(),...dialog.all()].find(n=>n.tag==='button'&&n.children[0]===label);
 assert(b&&!b.disabled,label);b.click();await tick()
}
await tick()
 await click('Старая версия вне индекса (58)');
 await click('Без совпадения и обновлений (5)');
 await click('Выбрать найденные без ⚠');await click('→');await click('Проверить выбранные');assert(dialog.all().some(n=>n.children.some(v=>typeof v==='string'&&v.includes('Проверьте отдельно netifd'))));
 const targets=calls.find(a=>a[0]==='preview');
 assert(targets.includes('luci-app-acme')&&!targets.includes('dnsmasq')&&!targets.includes('hostapd-common'));
 await click('Отмена');
 await click('Обновить все (58)');await click('Обновить');
 await click('Доступны к установке');const cb=main.all().find(n=>n.type==='checkbox');cb.checked=true;cb.onchange();await click('Проверить выбранные');await click('Установить');
 const c=calls.filter(x=>['preview','apply'].includes(x[0])).map(x=>[x[0],x[1],x.length-2,x.includes('kmod-usb')]);
 console.log(c); require('assert').deepStrictEqual(c,[['preview','upgrade',55,false],['preview','upgrade',58,true],['apply','upgrade',58,true],['preview','add',1,false],['apply','add',1,false]]);
})();
