import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# SET-02a (migrazione 073): nella scheda del superstite livelli 0–20, benefici attuali e del prossimo livello dalle tabelle del server,
# tempo e 🪵 del prossimo livello, conferma "punto definitivo" prima di spendere il punto, grado fino a 101 con l'avviso oltre il 50,
# stime delle spedizioni (bottino, tesoro, rischio) uguali alle formule della 073. Senza la 073 restano livelli e testi di prima.
# Ogni controllo è un assert.
import asyncio,sys,json
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
def ok(c,t):
    assert c,'FALLITA: '+t
    print('ok:',t)
PROG={'abil_max':20,'grado_benefici':50,
  'abil_secs':[90,600,1800,7200,21600,43200,72000,86400,129600,172800,216000,259200,345600,432000,518400,604800,691200,777600,864000,1036800],
  'abil_legno':[10,20,30,40,50,70,90,120,150,180,220,260,300,350,400,460,520,600,700,800],
  'esp_bottino':[0,10,20,30,40,50,52,54,56,58,60,62,64,66,68,70,72,74,76,78,80],'esp_km':list(range(21)),'esp_reclut':list(range(21)),
  'res_energia':[10,11,12,13,14,15,15,15,16,16,16,16,17,17,18,18,18,19,19,20,20],'res_ric_min':[120,110,100,90,80,70,68,66,64,62,60,58,56,54,52,50,48,46,44,42,40],
  'comb_pct':[0,5,10,15,20,25,30,35,40,45,46,47,48,49,50,51,52,53,54,55,56],'cerc_pct':[5,8,11,14,17,20,21,22,23,24,25,26,27,28,29,30,31,32,33,34,35],
  'merc_comm':[30,26,22,18,14,10,10,9,9,9,8,8,8,7,7,7,6,6,6,5,5]}
INIT="async()=>{SB=__mockSB;S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);G.tourAsked=1;G.tourDone=1;G.howSeen=1;await wMine(true);closeSheet();try{localStorage.setItem('zsh_sup_intro','1')}catch(e){}}"
async def main():
    async with async_playwright() as p:
        b=await p.chromium.launch();ctx=await b.new_context(**p.devices['iPhone 13']);pg=await ctx.new_page()
        E=[];pg.on('pageerror',lambda e:E.append(str(e)[:160]))
        D_={'risposta':True,'testo':''}
        async def dlg(d):
            D_['testo']=d.message
            await (d.accept() if D_['risposta'] else d.dismiss())
        pg.on('dialog',lambda d:asyncio.ensure_future(dlg(d)))
        await pg.route('**/*',t_terr.route);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js')
        await pg.add_init_script('window.__noHello=1;window.__PROG='+json.dumps(PROG))
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(800)
        await pg.evaluate(INIT);await pg.wait_for_timeout(1500)
        # grado 64 (XP 200.000), Esploratore 6, Combattente 12, Cercatore 0
        await pg.evaluate("async()=>{window.__SUP={xp:200000,abil:{esploratore:6,combattente:12},equip:{torcia:1},energia:6,serie:2,serie_oggi:true,share_oggi:true,sp:[]};SUP.d=null;await supSheet('io')}");await pg.wait_for_timeout(1500)
        r=await pg.evaluate("()=>{const c=document.querySelector('#sheet.open .supbox');return{t:c.textContent,liv:[...c.querySelectorAll('.supab .supliv')].map(x=>x.textContent),btn:[...c.querySelectorAll('[data-spab]')].map(x=>x.disabled)}}")
        ok(r['liv']==['6/20','0/20','12/20','0/20','0/20'],'livelli fino a 20: '+str(r['liv']))
        ok('Grado 64/101' in r['t'],'grado vero fino a 101')
        ok('Oltre il grado 50' in r['t'],'avviso: oltre il 50 il grado dà solo punti')
        ok('bottino +52% · raggio +6 km · 6 esploratori' in r['t'] and '→ bottino +54% · raggio +7 km · 7 esploratori' in r['t'],'Esploratore: benefici attuali e del prossimo livello')
        ok('+48% attacco e difesa' in r['t'] and '+49% attacco e difesa' in r['t'],'Combattente 12 → 13: +48% → +49%')
        ok('Prossimo livello: ⏳ 20 ore · 🪵 90' in r['t'],'Esploratore 6 → 7: 20 ore e 🪵 90')
        ok('Il punto è definitivo' in r['t'] and not any(r['btn']),'testo "punto definitivo", +1 attivo con punti liberi')
        # conferma: annullata non spende, accettata spende
        D_['risposta']=False
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-spab=cercatore]').click()");await pg.wait_for_timeout(800)
        ok(not await pg.evaluate("()=>(window.__SUPAB||[]).length") and 'definitivo' in D_['testo'] and 'livello 1' in D_['testo'] and '🪵 10' in D_['testo'],'conferma annullata: nessun punto speso ('+D_['testo'].replace('\n',' / ')+')')
        D_['risposta']=True
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-spab=cercatore]').click()");await pg.wait_for_timeout(1200)
        ok(await pg.evaluate("()=>JSON.stringify(window.__SUPAB)")=='["cercatore"]','conferma accettata: una richiesta al server')
        # stime delle spedizioni uguali alla 073
        r=await pg.evaluate("async()=>{window.__SUP.abil={esploratore:20,cercatore:20,combattente:20};await supLoad(true);MZU=null;return [supCalc(2),supCalc(10)]}")
        ok(r[0]["bottino"]==40 and r[1]["bottino"]==45,'bottino a piedi: 2 km → 40, 10 km → 45 (tetto e poi +80%; il mezzo poi moltiplica come prima)')
        ok(r[0]['tesoro']==37,'tesoro: Cercatore 20 + Torcia 1 = 37%')
        r2=await pg.evaluate("async()=>{window.__SUP.abil={combattente:9};await supLoad(true);const a=supCalc(5).rischio;window.__SUP.abil={combattente:20};await supLoad(true);return[a,supCalc(5).rischio]}")
        ok(r2[0]==r2[1],'rischio: Combattente conta fino a 9 come sul server')
        # grado massimo
        await pg.evaluate("async()=>{closeSheet();window.__SUP.xp=600000;await supSheet('io')}");await pg.wait_for_timeout(1500)
        ok(await pg.evaluate("()=>/salito di grado/.test((document.querySelector('#sheet.open h3')||{}).textContent||'')"),'"Sei salito di grado" anche oltre il 50')
        await pg.evaluate("async()=>{closeSheet();await supSheet('io')}");await pg.wait_for_timeout(1500)
        ok(await pg.evaluate("()=>/Grado 101\\/101/.test(document.querySelector('#sheet.open .supbox').textContent)&&/grado massimo raggiunto/.test(document.querySelector('#sheet.open .supbox').textContent)"),'grado 101: "grado massimo raggiunto"')
        ok(not E,'nessun errore della pagina: '+str(E))
        # senza la 073 sul server: come prima
        await pg.evaluate("async()=>{closeSheet();window.__PROG=null;window.__SUP={xp:260,abil:{esploratore:1},equip:{},energia:6,serie:2,serie_oggi:true,share_oggi:true,sp:[]};await supSheet('io')}");await pg.wait_for_timeout(1500)
        r=await pg.evaluate("()=>[...document.querySelectorAll('#sheet.open .supab .supliv')].map(x=>x.textContent)")
        ok(r==['1/5','0/5','0/9','0/5','0/5'],'senza la 073: massimi di prima ('+str(r)+')')
        ok(not E,'nessun errore della pagina: '+str(E))
        print('SET-02a OK');await b.close()
asyncio.run(main())
