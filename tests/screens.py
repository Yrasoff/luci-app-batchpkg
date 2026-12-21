"""Render the production view with deterministic APK data and a minimal LuCI host."""
from pathlib import Path
from playwright.sync_api import sync_playwright

view = Path('htdocs/luci-static/resources/view/batchpkg.js').read_text()
version = Path('Makefile').read_text().split('PKG_VERSION:=')[1].splitlines()[0]
Path('dist').mkdir(exist_ok=True)
style = """
:root{color-scheme:dark;--edge:#333941;background:#101316;color:#e5e9ef;font:14px/1.5 system-ui}
body{margin:0 auto;padding:24px;max-width:1280px}
h2{font-size:23px;margin:0 0 16px} h3{margin:20px 0 6px}
button,input,select{background:#20252b;color:inherit;font:inherit;border:1px solid var(--edge);
 border-radius:7px;padding:8px 11px}button{font-weight:550;cursor:pointer}
button:disabled{opacity:.55}.cbi-button-action{color:#d1ea67;border-color:#96ab46}
input{accent-color:#c5dd5b}input[type=search]{width:300px}select{min-width:146px}
table{width:100%;border-collapse:collapse;text-align:left}td,th{padding:10px;border-bottom:1px solid var(--edge)}
th{background:#191d21}summary{cursor:pointer}p{color:#bcc4ce}
@media(max-width:900px){body{padding:14px}h2{font-size:19px}select{min-width:0}}
"""
host = r"""([src,version,lang,opkg])=>{
 document.documentElement.lang=lang;
 const E=(tag,attrs={},children=[])=>{
  const el=document.createElement(tag);
  for(const [k,v] of Object.entries(attrs)) typeof v==='function'?el.addEventListener(k,v):el.setAttribute(k,v);
  el.append(...[children].flat());return el;
 };
 const names=['ca-bundle','dnsmasq','libexpat','luci-app-acme','luci-app-openvpn','luci-i18n-acme-ru','luci-theme-bootstrap','netifd','ucode'];
 const installed=names.map((name,i)=>({name,version:['20260816-r2','2.93-r5','2.8.4-r1'][i]||'26.345.78775~a82301f'}));
 const updates=names.map((name,i)=>({name,version:['20261130-r1','2.93-r6','2.11.0-r1'][i]||'26.351.65177~4574ce5','file-size':[105974,156120,56320,9821,13210,5480,15013,73523,27188][i]}));
 const data={health:'LAN активна: да · маршрут IPv4: да · DNS openwrt.org: да',info:'batchpkg='+version+' apk\t25.12.6\taarch64_generic\tFriendlyElec NanoPi R5C',stats:'26661000 1985400 6.12.112 4 development 4000 1797660000 1797665400',
 storage:'a'.repeat(64)+' yes batchpkg-abc123\n'+'a'.repeat(64)+' /mnt/backups',
 policy:'off 3 10 65536 rev\nconfig-20261220-050000-abc123.tar.gz managed 0 1 124567 9 10 0\nconfig-20261219-050000-abc123.tar.gz managed 1 0 123456 8 10 0\nconfig-20261218-050000-abc123.tar.gz legacy 0 0 122345 7 10 0',monitoring:'off 8 no no\n2026-12-19 08:17:00 · APK',protection:'idle - 0',installed,updates,versions:updates};
 if(opkg)Object.assign(data,{
 info:'batchpkg='+version+' opkg\t24.10.4\tmipsel_24kc\tXiaomi Mi Router 3G',
 stats:'32256 123084 6.6.110 0 preview 0 0 0',
 installed:installed.map(p=>p.name+' - '+p.version).join('\n'),
 updates:updates.map((p,i)=>p.name+' - '+installed[i].version+' - '+p.version).join('\n')});
 const ui={showModal(){},hideModal(){}};
 const page=new Function('view','E','fs','ui','L',src)({extend:x=>x},E,{exec_direct:async(_,args)=>data[args[0]]},ui,{hasViewPermission:()=>true});
 document.body.append(page.render());
}"""
with sync_playwright() as pw:
    chrome=pw.chromium.launch(channel='chrome')
    for lang in ('ru','en'):
        for name,width,height in [('desktop',1340,970),('mobile',390,1000)]:
            page=chrome.new_page(viewport={'width':width,'height':height})
            page.set_content('<!doctype html><meta charset="utf-8"><body></body>')
            page.add_style_tag(content=style)
            page.evaluate(host,[view,version,lang])
            page.get_by_text('Обновления по категориям' if lang=='ru' else 'Updates by category',exact=True).wait_for(timeout=8000)
            assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
            assert '2026-12-19 08:17:00' in page.locator('body').inner_text()
            page.screenshot(path=f'dist/overview-{name}-{lang}.png')
            page.get_by_role('button',name='Открыть · Обновления' if lang=='ru' else 'Open · Updates',exact=True).click()
            page.wait_for_selector('table' if name=='desktop' else '.bp53-item',timeout=8000)
            assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
            assert ('Batch packages' if lang=='en' else 'Пакеты группой') in page.locator('h2').inner_text()
            page.screenshot(path=f'dist/{name}-{lang}.png')
            if name=='mobile':
                page.locator('.bp53-nav select').select_option('5')
            else:
                page.get_by_role('button',name='Backups' if lang=='en' else 'Резервные копии',exact=True).click()
            page.wait_for_selector('.bp-archive',timeout=8000)
            assert page.locator('.bp-archive').count()==3
            assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
            page.locator('.bp-archives').scroll_into_view_if_needed()
            page.screenshot(path=f'dist/backups-{name}-{lang}.png')
            page.close()
            page=chrome.new_page(viewport={'width':width,'height':height})
            page.set_content('<!doctype html><meta charset="utf-8"><body></body>')
            page.add_style_tag(content=style)
            page.evaluate(host,[view,version,lang,True])
            page.get_by_text('Обновления по категориям' if lang=='ru' else 'Updates by category',exact=True).wait_for(timeout=8000)
            assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
            page.get_by_role('button',name='Открыть · Обновления' if lang=='ru' else 'Open · Updates',exact=True).click()
            page.wait_for_selector('table' if name=='desktop' else '.bp53-item',timeout=8000)
            assert 'OPKG' in page.locator('body').inner_text()
            assert page.evaluate('document.documentElement.scrollWidth <= innerWidth')
            assert page.locator('input[type=checkbox]:disabled').count()>0
            assert page.locator('input[type=checkbox]:enabled').count()>0
            page.screenshot(path=f'dist/opkg-{name}-{lang}.png')
            page.close()
    chrome.close()
