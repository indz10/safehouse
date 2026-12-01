import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# 🗺️ MAPPA UNICA (Fase 87): barra a 4 tasti senza Gioco, colonne di tasti ai lati della Mappa coi numeri, tasti sparsi
# nascosti, attacco in arrivo che lampeggia, stile con riga gialla, nomi delle vie e civici, Esplora apre la vista 3D.
import asyncio,sys
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
async def main():
    async with async_playwright() as p:
        b=await p.chromium.launch();ctx=await b.new_context(**p.devices['iPhone 13']);pg=await ctx.new_page()
        E=[];pg.on('pageerror',lambda e:E.append(str(e)[:160]))
        await pg.route('**/*',t_terr.route);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1')
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(800)
        await pg.evaluate("async()=>{SB=__mockSB;S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);G.tourAsked=1;G.tourDone=1;G.howSeen=1;await wMine(true);closeSheet();go('mappa')}")
        await pg.wait_for_timeout(4000)
        print('barra:',await pg.evaluate("()=>[[...document.querySelectorAll('.sbar [data-sb]')].map(b=>b.dataset.sb),document.querySelector('.sbar').classList.contains('sb4')]"))
        print('colonne:',await pg.evaluate("()=>[[...document.querySelectorAll('.mu-l [data-mu]')].map(b=>b.dataset.mu),[...document.querySelectorAll('.mu-r [data-mu]')].map(b=>b.dataset.mu)]"))
        print('tasti sparsi nascosti:',await pg.evaluate("()=>['.iobtns','.mlfab','.mfochips'].map(s=>{const e=document.querySelector('.mapfull '+s);return e?getComputedStyle(e).display:'-'})"))
        print('numeri:',await pg.evaluate("()=>[...document.querySelectorAll('[data-mu] i')].map(i=>i.parentNode.dataset.mu+':'+i.textContent)"))
        await pg.evaluate("()=>{PVP.d=Object.assign({},PVP.d||{},{in_arrivo:[{id:5,da:'bruto',impatto:new Date(Date.now()+6e5).toISOString()}]});}");await pg.wait_for_timeout(1300)
        print('attacco in arrivo:',await pg.evaluate("()=>{const b=document.querySelector('[data-mu=att]');return [b.classList.contains('urg'),(b.querySelector('i')||{}).textContent]}"))
        await pg.evaluate("()=>document.querySelector('[data-mu=zombie]').click()");await pg.wait_for_timeout(900)
        print('zombie vicini:',await pg.evaluate("()=>!!document.querySelector('#sheet.open')"))
        await pg.evaluate("()=>{closeSheet();document.querySelector('[data-mu=mis]').click()}");await pg.wait_for_timeout(1200)
        print('missioni:',await pg.evaluate("()=>(document.querySelector('#sheet.open')||{}).textContent.slice(0,20)"))
        await pg.evaluate("()=>{closeSheet();document.querySelector('[data-mu=esplora]').click()}");await pg.wait_for_timeout(2500)
        print('esplora 3D:',await pg.evaluate("()=>!!(GM.on&&document.getElementById('gmap'))"))
        print('stile:',await pg.evaluate("()=>{const L=zStyle(false).layers.map(l=>l.id);return ['mu-mid','mu-nomi','mu-civici'].every(x=>L.includes(x))&&L.indexOf('mu-mid')===L.indexOf('road')+1}"))
        print('ERR',E);await b.close()
asyncio.run(main())
