import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# FASE 78 — Indietro tra le schede e dopo Gioco/Assedio/Lente, pulsanti in attesa (niente doppi invii),
# zombie dal GPS di adesso con avviso "Apri la Lente" una volta sola e stato in "Zombie qui intorno".
import asyncio,sys
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
async def main():
    async with async_playwright() as p:
        b=await p.chromium.launch();pg=await (await b.new_context(**p.devices['iPhone 13'])).new_page();E=[];pg.on('pageerror',lambda e:E.append(str(e)[:200]))
        await pg.route('**/*',t_terr.route);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1')
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(800)
        await pg.evaluate("async()=>{SB=__mockSB;localStorage.setItem('zsh_sup_intro','1');S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;G.tourAsked=1;G.tourDone=1;G.howSeen=1;"
                          "S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);"
                          "__W.b['B1']={owner:'me',lat:45.3262,lon:10.6600,level:2,paid:320};await wMine(true);go('mappa');}")
        await pg.wait_for_timeout(2500)
        # 1) Indietro tra due schede
        await pg.evaluate("()=>{casasSheet();openSheet('📖 Prova','<p>dentro</p>',()=>{})}");await pg.wait_for_timeout(500)
        print('indietro compare:',await pg.evaluate("()=>(document.querySelector('#sheet.open [data-sback]')||{}).textContent"))
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-sback]').click()");await pg.wait_for_timeout(600)
        print('torna alla scheda di prima:',await pg.evaluate("()=>(document.querySelector('#sheet.open h3')||{}).textContent"))
        # anche con chiudi + apri subito
        await pg.evaluate("()=>{closeSheet();openSheet('🧪 Altra','<p>x</p>',()=>{})}");await pg.wait_for_timeout(500)
        print('dopo chiudi e apri:',await pg.evaluate("()=>(document.querySelector('#sheet.open [data-sback]')||{}).textContent"))
        # Assedio aperto da una scheda: chiudendolo si torna alla scheda
        await pg.evaluate("()=>{closeSheet();casasSheet();}");await pg.wait_for_timeout(400)
        await pg.evaluate("async()=>{await assOpen();}");await pg.wait_for_timeout(800)
        await pg.evaluate("()=>assClose()");await pg.wait_for_timeout(800)
        print('dopo Assedio si torna:',await pg.evaluate("()=>(document.querySelector('#sheet.open h3')||{}).textContent"))
        await pg.evaluate("()=>closeSheet()")
        # 2) pulsante in attesa
        await pg.evaluate("()=>{openSheet('⏳ Lento','<button id=lb>Vai</button>',c=>{c.querySelector('#lb').onclick=()=>SB.rpc('world_lento')})}");await pg.wait_for_timeout(300)
        await pg.click('#lb');await pg.wait_for_timeout(100)
        st=await pg.evaluate("()=>document.getElementById('lb').classList.contains('f78busy')")
        await pg.evaluate("()=>document.getElementById('lb').click()");await pg.wait_for_timeout(1200)
        print('pulsante in attesa e un solo invio:',[st,await pg.evaluate("()=>window.__LENTO"),await pg.evaluate("()=>document.getElementById('lb').classList.contains('f78busy')")])
        await pg.evaluate("()=>closeSheet()");await pg.wait_for_timeout(300)
        # 3) GPS e avviso
        await pg.evaluate("()=>{F78.gps={lat:45.40,lon:10.70,acc:15,t:Date.now()};ZM.L=[{id:'zz1',k:'zombie',tipo:'vagante',lat:45.4005,lon:10.7002}];}")
        print('zmPos dal GPS:',await pg.evaluate("()=>{const p=zmPos();return [p.lat,p.lon]}"))
        await pg.evaluate("()=>f78Avviso()");await pg.wait_for_timeout(200)
        print('avviso:',await pg.evaluate("()=>[(document.querySelector('.f78zm b')||{}).textContent,!!document.querySelector('.f78zm [data-f78l]')]"))
        await pg.evaluate("()=>{document.querySelector('.f78zm').remove();f78Avviso()}");await pg.wait_for_timeout(200)
        print('una volta sola:',await pg.evaluate("()=>!document.querySelector('.f78zm')"))
        await pg.evaluate("()=>zmRadarSheet()");await pg.wait_for_timeout(400)
        print('stato nel radar:',await pg.evaluate("()=>(document.querySelector('.f78stato')||{}).textContent"))
        print('ERR',E);await b.close()
asyncio.run(main())
