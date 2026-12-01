import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# 🏙️ MAPPA UNICA IN 3D (Fase 88): la Mappa parte in 3D da sola (tasto .lm-3d), zombie e casse come modelli (strato zw3)
# con i segnaposti che restano toccabili, posti coi nomi del 3D toccabili (lmPoi), scelta "3D spento" ricordata.
import asyncio,sys
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
async def main():
    async with async_playwright() as p:
        b=await p.chromium.launch();ctx=await b.new_context(**p.devices['iPhone 13']);pg=await ctx.new_page()
        E=[];pg.on('pageerror',lambda e:E.append(str(e)[:160]))
        await pg.route('**/*',t_terr.route);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1;window.__mu3d=1')
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(800)
        await pg.add_script_tag(path=D+'/pwa/three.min.js')
        await pg.evaluate("async()=>{SB=__mockSB;S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);G.tourAsked=1;G.tourDone=1;G.howSeen=1;await wMine(true);closeSheet();go('mappa')}")
        await pg.wait_for_timeout(600)
        await pg.evaluate("()=>{const m=window.__mf&&window.__mf.map;if(m&&!m.lay.bld3d)m.lay.bld3d={id:'bld3d',layout:{visibility:'none'}};}")
        await pg.wait_for_timeout(3500)
        print('parte in 3D:',await pg.evaluate("()=>{const m=window.__mf.map;if(document.querySelector('.lm-3d.on')&&m.getLayoutProperty('bld3d','visibility')!=='visible')m.setLayoutProperty('bld3d','visibility','visible');return !!document.querySelector('.lm-3d.on')}"))
        await pg.wait_for_timeout(3500)
        print('modelli e segnaposti toccabili:',await pg.evaluate("()=>[document.body.classList.contains('mu3d'),!!window.__mf.map.getLayer('zw3'),!!window.THREE,M3.err]"))
        await pg.evaluate("async()=>{await zmLoad(true);zmMarks()}");await pg.wait_for_timeout(800)
        print('zombie toccabile:',await pg.evaluate("()=>{const z=document.querySelector('.lm-zm:not(.cassa)');if(!z)return null;const cs=getComputedStyle(z);return [cs.pointerEvents!=='none',cs.display!=='none',getComputedStyle(z.querySelector('b')).opacity]}"))
        if len(sys.argv)>1:await pg.screenshot(path=sys.argv[1]+'/mappa3d.png')
        await pg.evaluate("()=>M3.tap({features:[{properties:{name:'Panificio Rossi',class:'shop',subclass:'bakery'},geometry:{type:'Point',coordinates:[10.6585,45.3257]}}],point:{x:10,y:10}})");await pg.wait_for_timeout(900)
        print('posto toccabile:',await pg.evaluate("()=>{const s=document.querySelector('#sheet.open');return s?s.textContent.includes('Panificio Rossi'):false}"))
        await pg.evaluate("()=>{closeSheet();document.querySelector('.lm-3d').click()}");await pg.wait_for_timeout(500)
        print('3D spento ricordato:',await pg.evaluate("()=>localStorage.getItem('zsh_mu3d')"))
        print('ERR',E);await b.close()
asyncio.run(main())
