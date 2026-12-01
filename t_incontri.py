import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# 🐕 BRANCHI, 🧟 GRUPPI E 🪺 NIDI (Fase 83, migrazione 069): numero sui segnaposti, presentazione dell'incontro nella
# scheda dello zombie, avversario "2/3" nell'arena, fra uno e l'altro Continua / Fuggi, premio dell'incontro ripulito.
import asyncio,sys
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
async def main():
    async with async_playwright() as p:
        b=await p.chromium.launch()
        ctx=await b.new_context(**p.devices['iPhone 13'],permissions=['geolocation'],geolocation={'latitude':45.3255,'longitude':10.6582,'accuracy':10});pg=await ctx.new_page()
        E=[];pg.on('pageerror',lambda e:E.append(str(e)[:200]));pg.on('dialog',lambda d:asyncio.ensure_future(d.accept()))
        await pg.route('**/*',t_terr.route);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1;window.__arnVeloce=1')
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(800)
        await pg.evaluate("async()=>{SB=__mockSB;localStorage.setItem('zsh_kit_me','1');localStorage.setItem('zsh_sup_intro','1');localStorage.setItem('zsh_mondo30','1');S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;G.tourAsked=1;G.tourDone=1;G.howSeen=1;"
                          "S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);await wMine(true);closeSheet();await supLoad(true);}")
        await pg.wait_for_timeout(1500)
        # un nido di 3 vicino: numero sui segnaposti della mappa
        await pg.evaluate("()=>{window.__INC={inc:'nido',lista:['vagante','corridore','soldato']};window.__CU={cuori:3,max:4,prossimo_s:900};"
                          "window.__ZMP=[{k:'zombie',id:'z7_7_1',tipo:'vagante',lat:45.3256,lon:10.6583,preso:false,inc:'nido',n:3,lista:__INC.lista,fatti:0},{k:'zombie',id:'z1_1_1',tipo:'bruto',lat:45.3258,lon:10.6582,preso:false,inc:'singolo',n:1,lista:['bruto'],fatti:0}];go('mappa')}")
        await pg.wait_for_timeout(2500)
        await pg.evaluate("async()=>{await zmLoad(true);zmMarks()}");await pg.wait_for_timeout(800)
        print('segnaposto del nido:',await pg.evaluate("()=>[...document.querySelectorAll('.lm-zm[data-incn]')].map(e=>e.dataset.incn+(e.classList.contains('nido')?' nido':''))"))
        # presentazione
        Z="{id:'z7_7_1',tipo:'vagante',lat:45.3256,lon:10.6583,k:'zombie',inc:'nido',n:3}"
        await pg.evaluate("async()=>{await arnCard("+Z+")}");await pg.wait_for_timeout(1200)
        print('presentazione:',await pg.evaluate("()=>{const b=document.querySelector('#sheet.open .incbox');return b&&[b.querySelector('.inct b').textContent,b.querySelectorAll('.incfila span').length,!!b.querySelector('.incfila .capo'),!!b.querySelector('.incfila .ora')]}"))
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-arnp]').click()");await pg.wait_for_timeout(2500)
        print('arena 1/3:',await pg.evaluate("()=>(document.querySelector('#arena .incseq')||{}).textContent"))
        await pg.evaluate("async()=>{ARN.g.colpi=99;await arnFine('vinto')}");await pg.wait_for_timeout(800)
        print('fra uno e l’altro:',await pg.evaluate("()=>{const n=document.querySelector('#arena .incnext');return n&&[n.querySelector('b').textContent,!!n.querySelector('[data-incgo]'),(n.querySelector('[data-incvia]')||{}).textContent,(n.querySelector('[data-incen]')||{}).textContent.slice(0,22)]}"))
        await pg.evaluate("()=>document.querySelector('#arena [data-incgo]').click()");await pg.wait_for_timeout(2500)
        print('continua → arena 2/3:',await pg.evaluate("()=>(document.querySelector('#arena .incseq')||{}).textContent"))
        await pg.evaluate("async()=>{ARN.g.colpi=99;await arnFine('vinto')}");await pg.wait_for_timeout(800)
        print('prossimo il capo:',await pg.evaluate("()=>(document.querySelector('#arena .incnext .incprox b')||{}).textContent"))
        await pg.evaluate("()=>document.querySelector('#arena [data-incvia]').click()");await pg.wait_for_timeout(1000)
        print('fuga:',await pg.evaluate("()=>[window.__FUGA&&window.__FUGA.p_id,(document.querySelector('#arena .incnext b')||{}).textContent,(document.querySelector('#arena [data-arnchiudi]')||{}).textContent]"))
        # branco di 2: ripulito
        await pg.evaluate("async()=>{arnChiudi();window.__INC={inc:'branco',lista:['cane','cane']};await arnCard({id:'z7_8_1',tipo:'cane',lat:45.3256,lon:10.6583,k:'zombie'})}");await pg.wait_for_timeout(1200)
        print('branco:',await pg.evaluate("()=>(document.querySelector('#sheet.open .incbox .inct')||{}).textContent"))
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-arnp]').click()");await pg.wait_for_timeout(2500)
        await pg.evaluate("async()=>{ARN.g.colpi=99;await arnFine('vinto')}");await pg.wait_for_timeout(600)
        await pg.evaluate("()=>document.querySelector('#arena [data-incgo]').click()");await pg.wait_for_timeout(2500)
        await pg.evaluate("async()=>{ARN.g.colpi=99;await arnFine('vinto')}");await pg.wait_for_timeout(800)
        print('ripulito:',await pg.evaluate("()=>{const r=document.querySelector('#arena .incrip');return r&&[r.querySelector('b').textContent,r.querySelectorAll('.arnpremi span').length,!document.querySelector('#arena .incnext')]}"))
        # senza cuori il tasto Continua è spento
        await pg.evaluate("async()=>{arnChiudi();window.__INC={inc:'gruppo',lista:['vagante','bruto']};window.__CU={cuori:3,max:4,prossimo_s:900};await arnCard({id:'z7_9_1',tipo:'vagante',lat:45.3256,lon:10.6583,k:'zombie'})}");await pg.wait_for_timeout(1200)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-arnp]').click()");await pg.wait_for_timeout(2500)
        await pg.evaluate("async()=>{ARN.g.colpi=99;CU.d={cuori:0,max:4,prossimo_s:900};window.__CU={cuori:0,max:4,prossimo_s:900};await arnFine('vinto')}");await pg.wait_for_timeout(800)
        print('senza cuori:',await pg.evaluate("()=>{const g=document.querySelector('#arena [data-incgo]');return g&&g.disabled}"))
        print('ERR',E);await b.close()
asyncio.run(main())
