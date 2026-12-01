import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# 📖 FUMETTO DEGLI ATTACCHI (Fase 85): 4 vignette dall'esito vero (vittoria in attacco, sconfitta in difesa con crollo),
# tasto "📖 Guarda il fumetto" nel riepilogo, esiti nuovi: prima il fumetto poi il riepilogo.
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
        await pg.evaluate("async()=>{SB=__mockSB;S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);G.tourAsked=1;G.tourDone=1;G.howSeen=1;await wMine(true);closeSheet();}")
        await pg.wait_for_timeout(1500)
        A="{id:41,io:'att',altro:'mario',stato:'risolto',alleanza:'🐺 Lupi',mia:{legno:19,cibo:19,carb:14,mattoni:23},esito:{r:2.5,caso:0.02,att:156,dif:62,esito:3,rinf_n:2,rinf:18,loot:{legno:84,cibo:84,carb:63,mattoni:100},squadra:[{nick:'ale',c:120},{nick:'gina',c:36}],danno:15,conquistata:true,nuovo_nick:'ale'},quando:new Date().toISOString()}"
        await pg.evaluate("()=>pvpFumetto("+A+")");await pg.wait_for_timeout(300)
        await pg.evaluate("()=>document.querySelector('#fumetto .fpage').click()");await pg.wait_for_timeout(500)
        print('vittoria:',await pg.evaluate("()=>{const F=document.getElementById('fumetto');return F&&[F.querySelectorAll('.fpan.in').length,(F.querySelector('.pf3 .fcap')||{}).textContent,(F.querySelector('.pf2 .fcap.b')||{}).textContent,(F.querySelector('.pf4 .fsfx')||{}).textContent,(F.querySelector('.pfris')||{}).textContent.slice(0,40),/Casa conquistata/.test(F.textContent)]}"))
        if len(sys.argv)>1:await pg.screenshot(path=sys.argv[1]+'/fumetto_att.png')
        await pg.evaluate("()=>document.querySelector('#fumetto [data-fx]').click()")
        X="{id:42,io:'dif',altro:'bruto',stato:'risolto',esito:{r:1.7,caso:0,att:120,dif:70,esito:3,loot:{legno:20,cibo:10,carb:5,mattoni:0},danno:15,crollata:true},quando:new Date().toISOString()}"
        await pg.evaluate("()=>pvpRiepilogo("+X+")");await pg.wait_for_timeout(600)
        print('tasto nel riepilogo:',await pg.evaluate("()=>!!document.querySelector('#sheet.open [data-pfgo]')"))
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-pfgo]').click()");await pg.wait_for_timeout(300)
        await pg.evaluate("()=>document.querySelector('#fumetto .fpage').click()");await pg.wait_for_timeout(400)
        print('sconfitta in difesa:',await pg.evaluate("()=>{const F=document.getElementById('fumetto');return F&&[(F.querySelector('.ftop b')||{}).textContent,(F.querySelector('.pf4 .fsfx')||{}).textContent,/crollata/.test(F.textContent),(F.querySelector('.pf2 .fcap.b')||{}).textContent]}"))
        await pg.evaluate("()=>document.querySelector('#fumetto [data-fx2]').click()");await pg.wait_for_timeout(600)
        print('poi il riepilogo:',await pg.evaluate("()=>!document.getElementById('fumetto')&&!!document.querySelector('#sheet.open .pvpris')"))
        # esito nuovo: prima il fumetto
        await pg.evaluate("()=>{closeSheet();localStorage.removeItem('zsh_pvp_visti');window.__pvpPop=1;PVP.or=[];PVP.d={storico:["+A.replace("id:41","id:77")+"],in_arrivo:[],in_viaggio:[]};pvpNuovi()}");await pg.wait_for_timeout(400)
        print('esito nuovo:',await pg.evaluate("()=>[!!document.getElementById('fumetto'),JSON.parse(localStorage.getItem('zsh_pvp_visti')||'[]').includes(77)]"))
        await pg.evaluate("()=>pvpNuovi()");await pg.wait_for_timeout(200)
        print('una volta sola:',await pg.evaluate("()=>document.querySelectorAll('#fumetto').length===1"))
        print('ERR',E);await b.close()
asyncio.run(main())
