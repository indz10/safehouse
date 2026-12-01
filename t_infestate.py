import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# 🏚️ CASE INFESTATE (Fase 84, migrazione 070): niente 🤖 sulla mappa, riquadro "Casa abbandonata" con 🔦 Esplora,
# Compra → sorpresa (nidiata con la fila), arena, poi provviste e acquisto come due passi distinti; liberata da te / da altri.
import asyncio,sys
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
async def main():
    async with async_playwright() as p:
        b=await p.chromium.launch();ctx=await b.new_context(**p.devices['iPhone 13']);pg=await ctx.new_page()
        E=[];pg.on('pageerror',lambda e:E.append(str(e)[:160]));pg.on('dialog',lambda d:asyncio.ensure_future(d.accept()))
        await pg.route('**/*',t_terr.route);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1;window.__arnVeloce=1')
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(800)
        await pg.evaluate("async()=>{SB=__mockSB;S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);G.tourAsked=1;G.tourDone=1;G.howSeen=1;await wMine(true);closeSheet();}")
        await pg.wait_for_timeout(2000)
        print('niente 🤖:',await pg.evaluate("()=>{const lm={map:{getZoom:()=>17},_npc:[{remove(){window.__RM=1}}]};wDrawNpc(lm);return lm._npc.length===0&&window.__RM===1}"))
        # scheda dell'edificio: casa abbandonata → esplora
        await pg.evaluate("async()=>{window.__INF={};await wSheet('way/88',45.3258,10.6586)}");await pg.wait_for_timeout(1800)
        print('riquadro:',await pg.evaluate("()=>{const b=document.querySelector('#sheet.open .infbox');return b&&[b.querySelector('b').textContent,!!b.querySelector('[data-infespl]')]}"))
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-infespl]').click()");await pg.wait_for_timeout(1500)
        print('esplorata:',await pg.evaluate("()=>{const b=document.querySelector('#sheet.open .infbox');return b&&[b.querySelector('b').textContent,b.querySelectorAll('.incfila span').length,!!b.querySelector('.incfila .capo')]}"))
        # Compra → sorpresa: nidiata
        await pg.evaluate("async()=>{closeSheet();window.__GUARD={nid:{n:3,lista:['vagante','bruto','soldato']}};try{await wRpc('world_buy',{p_bid:'way/88',p_lat:45.3258,p_lon:10.6586})}catch(e){}}");await pg.wait_for_timeout(1000)
        print('sorpresa:',await pg.evaluate("()=>{const s=document.querySelector('#sheet.open');return s&&[(s.querySelector('.sheet-h, h2, .sh-t')||{}).textContent||'',(s.querySelector('.grdbox b')||{}).textContent,s.querySelectorAll('.incfila span').length,!!s.querySelector('[data-gvia]')]}"))
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-gvai]').click()");await pg.wait_for_timeout(2500)
        print('arena:',await pg.evaluate("()=>!!document.getElementById('arena')"))
        await pg.evaluate("async()=>{ARN.g.colpi=99;await arnFine('vinto')}");await pg.wait_for_timeout(1500)
        print('due passi:',await pg.evaluate("()=>{const r=document.querySelector('.arnres .infnext');return r&&[r.querySelector('b').textContent,!!r.querySelector('[data-infprov]'),!!r.querySelector('[data-grdok]')]}"))
        await pg.evaluate("()=>document.querySelector('.arnres [data-infprov]').click()");await pg.wait_for_timeout(800)
        print('provviste:',await pg.evaluate("()=>[window.__PROV,(document.querySelector('.arnres .infok')||{}).textContent]"))
        await pg.evaluate("()=>document.querySelector('.arnres [data-grdok]').click()");await pg.wait_for_timeout(1500)
        print('comprata:',await pg.evaluate("()=>!!(__W.b['way/88']&&__W.b['way/88'].owner==='me')"))
        # liberata da te (provviste ancora da prendere) e da un altro
        await pg.evaluate("async()=>{closeSheet();window.__INF={liberata:true,mia:true};await wSheet('way/89',45.3259,10.6587)}");await pg.wait_for_timeout(1500)
        print('liberata da te:',await pg.evaluate("()=>{const b=document.querySelector('#sheet.open .infbox');return b&&[b.querySelector('b').textContent,!!b.querySelector('[data-infprov]')]}"))
        await pg.evaluate("async()=>{closeSheet();window.__INF={liberata:true,da_nick:'zia_pina'};await wSheet('way/90',45.3260,10.6588)}");await pg.wait_for_timeout(1500)
        print('liberata da altri:',await pg.evaluate("()=>(document.querySelector('#sheet.open .infbox b')||{}).textContent"))
        await pg.evaluate("async()=>{closeSheet();window.__INF={conta:false};await wSheet('way/91',45.3261,10.6589)}");await pg.wait_for_timeout(1500)
        print('casa non libera, niente riquadro:',await pg.evaluate("()=>!document.querySelector('#sheet.open .infbox')"))
        print('ERR',E);await b.close()
asyncio.run(main())
