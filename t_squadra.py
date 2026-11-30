import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# 🧑‍🤝‍🧑 SQUADRA DI COMPAGNI (Fase 80, migrazione 065): scheda Squadra (vuota e piena, stati, sposta), riquadro nella
# sezione Superstite, voce del menu, scelta dei compagni nella scheda d'attacco, avviso dopo un salvataggio.
import asyncio,sys
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
async def main():
    async with async_playwright() as p:
        b=await p.chromium.launch();pg=await (await b.new_context(**p.devices['iPhone 13'])).new_page();E=[];pg.on('pageerror',lambda e:E.append(str(e)[:200]))
        await pg.route('**/*',t_terr.route);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1')
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(800)
        await pg.evaluate("async()=>{SB=__mockSB;localStorage.setItem('zsh_kit_me','1');localStorage.setItem('zsh_sup_intro','1');localStorage.setItem('zsh_mondo30','1');S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;G.tourAsked=1;G.tourDone=1;G.howSeen=1;"
                          "S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);await wMine(true);closeSheet();}")
        await pg.wait_for_timeout(1500)
        await pg.evaluate("async()=>{window.__SQ={compagni:[]};await squadraSheet()}");await pg.wait_for_timeout(800)
        print('squadra vuota:',await pg.evaluate("()=>[!!document.querySelector('#sheet.open .sqvuota'),!!document.querySelector('#sheet.open [data-sqevt]')]"))
        await pg.evaluate("async()=>{window.__SQ={compagni:[{id:1,nome:'Rita',bid:'home',fame:0,forza:4},{id:2,nome:'Teo',bid:'home',fame:1,forza:2},{id:3,nome:'Ugo',bid:'home',fame:0,ferito_fino:new Date(Date.now()+5*3600e3).toISOString(),forza:4},{id:4,nome:'Lia',bid:null,fame:0,forza:4}],"
                          "case:[{bid:'home',vera:true,letti:4,dormono:3,difesa:6},{bid:'w9',vera:false,letti:4,dormono:0,difesa:0}]};await squadraSheet()}");await pg.wait_for_timeout(800)
        print('stati:',await pg.evaluate("()=>[...document.querySelectorAll('#sheet.open .sqrow')].map(r=>r.className.replace('sqrow ',''))"))
        await pg.evaluate("()=>{const s=document.querySelector('#sheet.open [data-sqmv]');s.value=s.options[1].value;s.dispatchEvent(new Event('change'))}");await pg.wait_for_timeout(600)
        print('sposta:',await pg.evaluate("()=>window.__SQM"))
        await pg.evaluate("()=>{closeSheet();sbGo('sup')}");await pg.wait_for_timeout(800)
        print('riquadro nel Superstite:',await pg.evaluate("()=>!!document.querySelector('#sheet.open [data-sbt=\"squadra\"]')"))
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-sbt=\"squadra\"]').click()");await pg.wait_for_timeout(1000)
        print('si apre:',await pg.evaluate("()=>document.querySelector('#sheet.open h3,#sheet.open .sheet-t')?.textContent.includes('squadra')"))
        await pg.evaluate("()=>{closeSheet();zmOpen()}");await pg.wait_for_timeout(500)
        print('voce del menu:',await pg.evaluate("()=>!!document.querySelector('[data-zm=\"squadra\"],[data-k=\"squadra\"]')||document.body.innerHTML.includes('La mia squadra')"))
        await pg.evaluate("()=>{try{zmClose()}catch(e){}}")
        await pg.evaluate("async()=>{await pvpSheet({user:'u3'})}");await pg.wait_for_timeout(1500)
        await pg.evaluate("()=>{document.querySelector('#sheet.open [data-sqp]').click();document.querySelector('#sheet.open [data-sqp]').click()}");await pg.wait_for_timeout(700)
        print('porta in attacco:',await pg.evaluate("()=>[document.querySelector('#sheet.open [data-sqn]').textContent,document.querySelector('#sheet.open [data-sqi]').textContent,window.__SQP&&window.__SQP.p_n]"))
        await pg.evaluate("async()=>{closeSheet();window.__SQ={compagni:[{id:9,nome:'Nina',bid:'home',fame:0,forza:4}]};window.__EVT=[{id:5,kind:'salva',hp:6,hp_max:6,gente:0}];window.__TOASTS=[];const t0=toast;toast=function(m){window.__TOASTS.push(String(m));return t0.apply(this,arguments)};await SB.rpc('world_evento_azione',{p_id:5})}");await pg.wait_for_timeout(1800)
        print('avviso salvato:',await pg.evaluate("()=>window.__TOASTS.filter(t=>t.includes('Nina'))"))
        print('ERR',E);await b.close()
asyncio.run(main())
