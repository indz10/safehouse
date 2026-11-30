import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# ❤️ CUORI, 🏃 FUGA E ZOMBIE FERITI (Fase 81, migrazione 066): cuori nella scheda dello zombie, tasti spenti senza cuori,
# scheda dei cuori con ricarica 💎, rifiuto dell'inizio senza cuori, cuori e "ferito" nell'arena, vita residua mandata
# al server alla fuga, sequenze di tasti più lente, misure dell'arena non a ogni fotogramma.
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
        Z="{id:'z9_9_1',tipo:'bruto',lat:45.3256,lon:10.6583,k:'zombie'}"
        await pg.evaluate("async()=>{window.__CU={cuori:0,max:4,prossimo_s:1200};await arnCard("+Z+")}");await pg.wait_for_timeout(1500)
        print('senza cuori:',await pg.evaluate("()=>[!!document.querySelector('#sheet.open .arncuori.zero'),[...document.querySelectorAll('#sheet.open [data-arnp],#sheet.open [data-arns]')].every(b=>b.disabled),document.querySelector('#sheet.open .arncuori small').textContent]"))
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-cuopen]').click()");await pg.wait_for_timeout(1000)
        print('scheda cuori:',await pg.evaluate("()=>[!!document.querySelector('#sheet.open .cubox'),(document.querySelector('#sheet.open [data-curic]')||{}).textContent]"))
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-curic]').click()");await pg.wait_for_timeout(2000)
        print('dopo la ricarica:',await pg.evaluate("()=>[window.__CU.cuori,!!document.querySelector('#sheet.open .arncuori:not(.zero)'),[...document.querySelectorAll('#sheet.open [data-arnp]')].some(b=>!b.disabled)]"))
        # il server rifiuta l'inizio senza cuori → scheda dei cuori
        await pg.evaluate("async()=>{closeSheet();window.__CU={cuori:0,max:4,prossimo_s:600};await arnVai(1,'💪')}");await pg.wait_for_timeout(1200)
        print('inizio rifiutato:',await pg.evaluate("()=>!!document.querySelector('#sheet.open .cubox')"))
        # arena con zombie ferito
        await pg.evaluate("async()=>{closeSheet();window.__CU={cuori:3,max:4,prossimo_s:900};window.__ZFER=1;await arnCard("+Z+")}");await pg.wait_for_timeout(1200)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-arnp]').click()");await pg.wait_for_timeout(2500)
        print('arena:',await pg.evaluate("()=>[!!document.querySelector('#arena .arncu'),(document.querySelector('#arena .arnfer')||{}).textContent]"))
        await pg.evaluate("()=>{const r=document.querySelector('#arena [data-arnrotok]');if(r)r.click()}");await pg.set_viewport_size({'width':844,'height':390});await pg.wait_for_timeout(800)
        print('misure non a ogni fotogramma:',await pg.evaluate("()=>{let n=0;const o=Element.prototype.getBoundingClientRect;Element.prototype.getBoundingClientRect=function(){n++;return o.apply(this,arguments)};return new Promise(r=>setTimeout(()=>{Element.prototype.getBoundingClientRect=o;r(n<20)},1000))}"))
        await pg.evaluate("()=>{arnQte('difesa');}");await pg.wait_for_timeout(100)
        print('sequenza più lenta:',await pg.evaluate("()=>ARN.g.qte&&ARN.g.qte.dur>3.5"))
        await pg.evaluate("()=>{ARN.g.qte=null;ARN.g.z.hp=33;document.querySelector('#arena [data-arnx]').click()}");await pg.wait_for_timeout(1500)
        print('fuga con vita residua:',await pg.evaluate("()=>[window.__ARNF&&window.__ARNF.p_esito,window.__ARNF&&window.__ARNF.p_zvita,!!document.querySelector('#arena .arnrescu')]"))
        print('ERR',E);await b.close()
asyncio.run(main())
