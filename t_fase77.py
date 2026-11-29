import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# FASE 77 — correzioni: "Le mie case" (tasto in basso e pagina con l'elenco delle case), "Home page" nel menu,
# casa venduta tolta subito dall'elenco, punti abilità che si ricaricano dopo l'avvio.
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
        await pg.wait_for_timeout(3000)
        print('tasto in basso:',await pg.evaluate("()=>(document.querySelector('.sbar [data-sb=io]')||{}).textContent"))
        await pg.evaluate("()=>document.querySelector('.sbar [data-sb=io]').click()");await pg.wait_for_timeout(2500)
        print('pagina Le mie case:',await pg.evaluate("()=>[(document.querySelector('.iotop h2')||{}).textContent,document.querySelectorAll('.iotop [data-iocasa]').length]"))
        await pg.evaluate("()=>document.querySelectorAll('.iotop [data-iocasa]')[1].click()");await pg.wait_for_timeout(3500)
        print('casa aperta con Indietro:',await pg.evaluate("()=>[!!document.querySelector('#sheet.open'),(document.querySelector('#sheet.open [data-sback]')||{}).textContent]"))
        await pg.evaluate("()=>closeSheet()")
        print('menu:',await pg.evaluate("()=>{zmOpen();const t=document.getElementById('zmenu').textContent;zmClose();return /Home page/.test(t)}"))
        n0=await pg.evaluate("()=>myHouses().length")
        await pg.evaluate("async()=>{W.busy=true;setTimeout(()=>{W.busy=false},600);await wRpc('world_sell',{p_bid:'B1'});}");await pg.wait_for_timeout(2500)
        print('venduta tolta subito:',await pg.evaluate("n=>[n,myHouses().length,document.querySelectorAll('.iotop [data-iocasa]').length]",n0))
        print('ERR',E);await b.close()
asyncio.run(main())
