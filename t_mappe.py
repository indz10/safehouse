import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# 🗺️ MAPPE (Fase 86): rotazione a 360° accesa su Mondo e Gioco, bussola che riporta il nord, filtri
# Case/Superstiti/Risorse/Nemici sulla mappa del Mondo (salvati), mezzo disegnato girato con la mappa.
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
        await pg.wait_for_timeout(3000)
        print('mondo ruota:',await pg.evaluate("()=>{const m=window.__mf&&window.__mf.map;return !!(m&&m.dragRotate.isEnabled()&&window.__mlRot)}"))
        print('bussola e filtri:',await pg.evaluate("()=>[!!document.querySelector('.mpbuss.mondo'),document.querySelectorAll('.mpfil [data-mpf]').length]"))
        await pg.evaluate("()=>{const m=window.__mf.map;m.setBearing(90)}");await pg.wait_for_timeout(900)
        print('bussola girata:',await pg.evaluate("()=>{const b=document.querySelector('.mpbuss');return [b.classList.contains('girata'),b.querySelector('i').style.transform]}"))
        await pg.evaluate("()=>document.querySelector('.mpbuss').click()");await pg.wait_for_timeout(300)
        print('nord in alto:',await pg.evaluate("()=>window.__mf.map.getBearing()"))
        await pg.evaluate("()=>{const d=document.createElement('div');d.className='lm lm-zm r2';d.id='zt';document.body.appendChild(d);document.querySelector('[data-mpfo]').click();document.querySelector('[data-mpf=nem]').click()}");await pg.wait_for_timeout(900)
        if len(sys.argv)>1:await pg.screenshot(path=sys.argv[1]+'/mappe.png')
        print('nemici nascosti:',await pg.evaluate("()=>[getComputedStyle(document.getElementById('zt')).display,document.body.classList.contains('mpf-nem'),JSON.parse(localStorage.getItem('zsh_mpf'))]"))
        await pg.evaluate("()=>document.querySelector('[data-mpf=nem]').click()");await pg.wait_for_timeout(900)
        print('di nuovo visibili:',await pg.evaluate("()=>getComputedStyle(document.getElementById('zt')).display!=='none'"))
        await pg.evaluate("()=>{closeSheet();gmOpen()}");await pg.wait_for_timeout(3000)
        print('gioco ruota e bussola:',await pg.evaluate("()=>[GM.map.dragRotate.isEnabled(),!!document.querySelector('#gmap .mpbuss')]"))
        print('mezzo girato con la mappa:',await pg.evaluate("()=>{GM.map.setBearing(90);let got=null;const o=CanvasRenderingContext2D.prototype.rotate;CanvasRenderingContext2D.prototype.rotate=function(r){got=r;return o.call(this,r)};gmVeicolo(GM.ctx,10,10,0,'auto',false,0);CanvasRenderingContext2D.prototype.rotate=o;return Math.abs(got+Math.PI/2)<1e-6}"))
        print('ERR',E);await b.close()
asyncio.run(main())
