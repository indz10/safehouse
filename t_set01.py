import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# SET-01 (migrazione 071): 🏢 condominio con la tua unità → griglia + "La tua unità qui"; edifici vicini non confusi;
# 🏚️ ⚔️ Entra senza comprare (anche con 0 mattoni); 🎒 Raccogli da Missioni resta nella pagina; 🥫 → 🔋 in Bottega e Mezzi
# senza tetto giornaliero; avviso "Ricarica col cibo" quando manca energia; "Sei salito di grado" una volta sola.
# Ogni controllo è un assert: se qualcosa non va la prova si ferma (Traceback).
import asyncio,sys
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
def ok(c,t):
    assert c,'FALLITA: '+t
    print('ok:',t)
async def main():
    async with async_playwright() as p:
        b=await p.chromium.launch();ctx=await b.new_context(**p.devices['iPhone 13']);pg=await ctx.new_page()
        E=[];pg.on('pageerror',lambda e:E.append(str(e)[:160]));pg.on('dialog',lambda d:asyncio.ensure_future(d.accept()))
        await pg.route('**/*',t_terr.route);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1;window.__arnVeloce=1')
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(800)
        await pg.evaluate("async()=>{SB=__mockSB;S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);G.tourAsked=1;G.tourDone=1;G.howSeen=1;await wMine(true);closeSheet();}")
        await pg.wait_for_timeout(2000)
        # ===== BUG-014: il mio appartamento (palazzo comprato per primo) → griglia + "La tua unità qui"
        await pg.evaluate("async()=>{__W.b['way/77']={owner:'me',lat:45.3260,lon:10.6590,level:2,paid:200};await wMine(true);window.__QAPP={status:'mine',appart:false,can:false,appart_mio:true,appart_n:2,base:'way/77',level:2,celle:[{t:'abita',nick:null,mio:false},{t:'comprato',nick:'ale',mio:true},{t:'comprato',nick:'tony',mio:false}]};await wSheet('way/77',45.3260,10.6590)}")
        await pg.wait_for_timeout(4500)
        r=await pg.evaluate("()=>{const c=document.querySelector('#sheet.open .sheet-b');return c&&{grid:!!c.querySelector('.cgrid'),mio:!!c.querySelector('.cg.mio'),celle:c.querySelectorAll('.cg').length,mie:!!c.querySelector('.s1mie [data-s1u]'),casa:!!c.querySelector('.hshead')}}")
        ok(r and r['grid'] and r['mio'] and r['celle']==8,'appartamento mio: griglia di tutto il palazzo con la mia casella')
        ok(r['mie'] and not r['casa'],'"La tua unità qui" invece di aprire la casa al posto del palazzo')
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-s1u]').click()");await pg.wait_for_timeout(2500)
        ok(await pg.evaluate("()=>window.SHEET_BACK&&/Condominio/.test(window.SHEET_BACK.t)"),'la mia unità si apre con "‹ Condominio"')
        # dopo il potenziamento la griglia resta (il server risponde ancora condo)
        await pg.evaluate("async()=>{closeSheet();__W.b['way/77'].level=3;window.__QAPP.level=3;await wSheet('way/77',45.3260,10.6590)}");await pg.wait_for_timeout(4500)
        ok(await pg.evaluate("()=>!!document.querySelector('#sheet.open .cgrid')"),'dopo il potenziamento la griglia c’è ancora')
        # abito nel condominio (myhome) → griglia
        await pg.evaluate("async()=>{closeSheet();window.__QAPP={status:'myhome',appart:false,can:false,appart_mio:false,base:'way/79',celle:[{t:'abita',nick:'ale',mio:true}]};await wSheet('way/79',45.3270,10.6600)}");await pg.wait_for_timeout(4500)
        ok(await pg.evaluate("()=>!!document.querySelector('#sheet.open .cgrid .cg.mio')"),'casa vera in un condominio: griglia con la mia casella')
        # edificio diverso a 10 m dalla mia casa: si apre il suo, non la mia casa
        await pg.evaluate("async()=>{closeSheet();delete window.__QAPP;await wSheet('way/78',45.32605,10.65905)}");await pg.wait_for_timeout(4500)
        r=await pg.evaluate("()=>{const c=document.querySelector('#sheet.open .sheet-b');return c&&{bzc:!!c.querySelector('.bzc'),casa:!!c.querySelector('.hshead')}}")
        ok(r and r['bzc'] and not r['casa'],'edificio vicino ma diverso: non si confonde con la mia casa')
        # ===== BUG-001: ⚔️ Entra con 0 mattoni, senza comprare
        await pg.evaluate("async()=>{closeSheet();__W.wallet.mattoni=0;window.__INF={};window.__GUARD={};await wSheet('way/88',45.3258,10.6586)}");await pg.wait_for_timeout(4500)
        r=await pg.evaluate("()=>{const c=document.querySelector('#sheet.open .sheet-b');return c&&{entra:!!c.querySelector('.infbox [data-infentra]'),notice:(c.querySelector('.notice')||{}).textContent||''}}")
        ok(r and r['entra'],'⚔️ Entra c’è anche senza mattoni ('+r['notice']+')')
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-infentra]').click()");await pg.wait_for_timeout(1500)
        r=await pg.evaluate("()=>({entra:window.__ENTRA&&window.__ENTRA.p_bid,grd:!!document.querySelector('#sheet.open .grdbox')&&!!document.querySelector('#sheet.open [data-gvai]'),comprata:!!(__W.b['way/88']&&__W.b['way/88'].owner)})")
        ok(r['entra']=='way/88' and r['grd'] and not r['comprata'],'Entra apre il guardiano e non compra')
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-gvai]').click()");await pg.wait_for_timeout(2500)
        ok(await pg.evaluate("()=>!!document.getElementById('arena')&&window.__GA&&window.__GA.p_target==='b:way/88'"),'si combatte sul posto mostrato')
        await pg.evaluate("async()=>{ARN.g.colpi=99;await arnFine('vinto')}");await pg.wait_for_timeout(1500)
        ok(await pg.evaluate("()=>!!document.querySelector('.arnres .infnext [data-grdok]')&&!(__W.b['way/88']&&__W.b['way/88'].owner)"),'vinto: comprare resta un passo a parte')
        await pg.evaluate("()=>{try{arnChiudi()}catch(e){}}");await pg.wait_for_timeout(600)
        # casa vuota: Entra non combatte e non compra
        await pg.evaluate("async()=>{closeSheet();window.__GUARD=null;window.__INF={};await wSheet('way/87',45.3257,10.6585)}");await pg.wait_for_timeout(4500)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-infentra]').click()");await pg.wait_for_timeout(1500)
        ok(await pg.evaluate("()=>!document.querySelector('#sheet.open .grdbox')&&!(__W.b['way/87']&&__W.b['way/87'].owner)"),'casa vuota: niente combattimento, niente acquisto')
        # ===== BUG-013: Raccogli da Missioni
        await pg.evaluate("async()=>{closeSheet();__W.wallet.mattoni=1000;const U=window.__SUP=window.__SUP||{xp:260,abil:{esploratore:1},equip:{},energia:6,serie:2,serie_oggi:false,share_oggi:false,sp:[]};U.sp=[{id:4,kind:'cibo',nome:'Super',lat:45.33,lon:10.66,km:1.2,start_at:new Date(Date.now()-900e3).toISOString(),end_at:new Date(Date.now()-5e3).toISOString(),rischio:10,stato:'via'}];window.__RACC=[];await misSheet()}")
        await pg.wait_for_timeout(1500)
        ok(await pg.evaluate("()=>!!document.querySelector('#sheet.open [data-misgo][data-mistipo=spedizione]')"),'in Missioni c’è 📦 Raccogli')
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-misgo][data-mistipo=spedizione]').click()");await pg.wait_for_timeout(2500)
        r=await pg.evaluate("()=>({racc:window.__RACC,mis:!!document.querySelector('#sheet.open .misrow'),sped:!!document.querySelector('#sheet.open [data-mistipo=spedizione]'),sup:(SUP.d&&SUP.d.spedizioni||[]).find(x=>x.id===4)})")
        ok(r['racc']==[4],'Raccogli chiama world_sped_raccogli')
        ok(r['mis'] and not r['sped'],'resta in Missioni, la spedizione non c’è più')
        ok(r['sup'] and r['sup']['stato']=='raccolta','anche il superstite sa che è raccolta')
        # "Sei salito di grado" una volta sola
        await pg.evaluate("()=>{closeSheet();supSalito(7)}");await pg.wait_for_timeout(500)
        uno=await pg.evaluate("()=>!!document.querySelector('#sheet.open .supup')")
        await pg.evaluate("()=>{closeSheet();supSalito(7)}");await pg.wait_for_timeout(500)
        ok(uno and await pg.evaluate("()=>!document.querySelector('#sheet.open .supup')"),'salita di grado mostrata una volta')
        # ===== 🥫 → 🔋
        await pg.evaluate("()=>{closeSheet();window.__SUP.energia=2;(window.__mkRes=window.__mkRes||{legno:60,cibo:45,carb:25,left:100}).cibo=200;shopSheet()}");await pg.wait_for_timeout(1500)
        r=await pg.evaluate("()=>{const e=document.querySelector('#sheet.open .enconv');return e&&{t:e.textContent,b:[...e.querySelectorAll('[data-enn]')].map(x=>+x.dataset.enn)}}")
        ok(r and 'giorno' not in r['t'] and '8' in r['t'],'Bottega: sezione cibo → energia, niente limite giornaliero ('+str(r['b'])+')')
        ok(r['b']==[1,5,8],'tasti rapidi 1, 5, tutto (8)')
        for n in ['5','1']:
            await pg.evaluate("n=>document.querySelector('#sheet.open [data-enn=\"'+n+'\"]').click()",n);await pg.wait_for_timeout(1200)
        ok(await pg.evaluate("()=>window.__SUP.energia===8&&window.__mkRes.cibo===140"),'due conversioni di fila: energia 8, cibo 140')
        await pg.evaluate("()=>{closeSheet();supSheet('mezzi')}");await pg.wait_for_timeout(2500)
        r=await pg.evaluate("()=>{const c=document.querySelector('#sheet.open .sheet-b');return c&&{en:!!c.querySelector('.enconv'),t:c.textContent}}")
        ok(r and r['en'] and 'max 10 al giorno' not in r['t'],'Mezzi: stessa sezione, niente "max 10 al giorno"')
        # avviso quando manca energia (l'attività non riparte da sola)
        await pg.evaluate("async()=>{closeSheet();await SB.rpc('world_prova_energia',{})}");await pg.wait_for_timeout(500)
        ok(await pg.evaluate("()=>!!document.querySelector('.enpop [data-enpop]')"),'manca energia: avviso "Ricarica col cibo"')
        await pg.evaluate("()=>document.querySelector('.enpop [data-enpop]').click()");await pg.wait_for_timeout(1500)
        ok(await pg.evaluate("()=>!!document.querySelector('#sheet.open .enconv')"),'l’avviso apre la ricarica')
        ok(not E,'nessun errore della pagina: '+str(E))
        print('SET-01 OK');await b.close()
asyncio.run(main())
