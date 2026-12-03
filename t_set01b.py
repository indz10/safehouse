import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# SET-01 follow-up: BUG-019 (⚔️ Entra dopo 🔦 Esplora: il riquadro rifatto deve sapere quale casa è) e
# BUG-020 (Entra non compra mai: se il posto risulta già liberato si riapre la scheda; si compra solo col tasto 🔑 Compra ora).
# Ogni controllo è un assert.
import asyncio,sys
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
def ok(c,t):
    assert c,'FALLITA: '+t
    print('ok:',t)
INIT="async()=>{SB=__mockSB;S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);G.tourAsked=1;G.tourDone=1;G.howSeen=1;await wMine(true);closeSheet();}"
async def main():
    async with async_playwright() as p:
        b=await p.chromium.launch();ctx=await b.new_context(**p.devices['iPhone 13']);pg=await ctx.new_page()
        E=[];pg.on('pageerror',lambda e:E.append(str(e)[:160]));pg.on('dialog',lambda d:asyncio.ensure_future(d.accept()))
        await pg.route('**/*',t_terr.route);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1;window.__arnVeloce=1')
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(800)
        await pg.evaluate(INIT);await pg.wait_for_timeout(1500)
        for sorp,bid in [('guardiano','way/91'),('nidiata','way/92')]:
            # ===== BUG-019: Esplora → Entra → Combatti, con 0 mattoni e senza acquisto
            await pg.evaluate("async a=>{closeSheet();try{arnChiudi()}catch(e){};__W.wallet.mattoni=0;window.__ESPS=a[0];window.__INF={};window.__GUARD=a[0]==='nidiata'?{nid:{n:3,lista:['vagante','bruto','soldato']}}:{};window.__ENTRA=null;window.__GA=null;window.__BUYN=0;await wSheet(a[1],45.3258,10.6586)}",[sorp,bid])
            await pg.wait_for_timeout(4500)
            await pg.evaluate("()=>document.querySelector('#sheet.open .infbox [data-infespl]').click()");await pg.wait_for_timeout(1500)
            r=await pg.evaluate("()=>{const b=document.querySelector('#sheet.open .infbox');return b&&{entra:!!b.querySelector('[data-infentra]'),bid:b.dataset.bid||'',t:b.textContent}}")
            ok(r and r['entra'] and r['bid'],sorp+': dopo Esplora il riquadro nuovo ha ⚔️ Entra e sa quale casa è ('+(r and r['bid'])+')')
            await pg.evaluate("()=>document.querySelector('#sheet.open [data-infentra]').click()");await pg.wait_for_timeout(1500)
            r=await pg.evaluate("()=>({entra:window.__ENTRA&&window.__ENTRA.p_bid,grd:!!document.querySelector('#sheet.open [data-gvai]')})")
            ok(r['entra']==bid and r['grd'],sorp+': Entra chiama il server e apre il combattimento')
            await pg.evaluate("()=>document.querySelector('#sheet.open [data-gvai]').click()");await pg.wait_for_timeout(2500)
            r=await pg.evaluate("a=>({ga:window.__GA&&window.__GA.p_target,arena:!!document.getElementById('arena'),buy:window.__BUYN||0,mia:!!(__W.b[a]&&__W.b[a].owner)})",bid)
            ok(r['ga']=='b:'+bid and r['arena'] and r['buy']==0 and not r['mia'],sorp+': si combatte sulla casa mostrata, niente acquisto')
            await pg.evaluate("()=>{try{arnChiudi()}catch(e){}}");await pg.wait_for_timeout(600)
        # ===== BUG-020: il posto risulta già liberato quando si tocca Combatti → niente acquisto, scheda aggiornata
        for caso,mat in [('liberata, con mattoni',100000),('liberata, senza mattoni',0)]:
            await pg.evaluate("async m=>{closeSheet();__W.wallet.mattoni=m;window.__INF={};window.__GUARD={};window.__GLIB=0;window.__BUYN=0;window.__INFQ=null;await wSheet('way/93',45.3259,10.6587)}",mat)
            await pg.wait_for_timeout(4500)
            await pg.evaluate("()=>document.querySelector('#sheet.open [data-infentra]').click()");await pg.wait_for_timeout(1500)
            await pg.evaluate("()=>{window.__GLIB=1;window.__INFQ=null;document.querySelector('#sheet.open [data-gvai]').click()}");await pg.wait_for_timeout(5000)
            r=await pg.evaluate("()=>({buy:window.__BUYN||0,mia:!!(__W.b['way/93']&&__W.b['way/93'].owner),riaperta:!!(window.__INFQ&&window.__INFQ.p_bid==='way/93'),arena:!!document.getElementById('arena')})")
            ok(r['buy']==0 and not r['mia'] and not r['arena'],'BUG-020 '+caso+': nessun acquisto automatico')
            ok(r['riaperta'],'BUG-020 '+caso+': si riapre la scheda aggiornata della casa')
        await pg.evaluate("()=>{window.__GLIB=0}")
        # casa vuota: Entra non compra
        await pg.evaluate("async()=>{closeSheet();__W.wallet.mattoni=100000;window.__INF={};window.__GUARD=null;window.__BUYN=0;await wSheet('way/94',45.3260,10.6588)}");await pg.wait_for_timeout(4500)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-infentra]').click()");await pg.wait_for_timeout(1500)
        ok(await pg.evaluate("()=>(window.__BUYN||0)===0&&!(__W.b['way/94']&&__W.b['way/94'].owner)"),'casa vuota: Entra non compra')
        # vincitore concorrente: il server non conferma la liberazione → niente "Compra ora"
        await pg.evaluate("async()=>{closeSheet();window.__INF={};window.__GUARD={};window.__BUYN=0;await wSheet('way/95',45.3261,10.6589)}");await pg.wait_for_timeout(4500)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-infentra]').click()");await pg.wait_for_timeout(1500)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-gvai]').click()");await pg.wait_for_timeout(2500)
        await pg.evaluate("async()=>{window.__NOLIB=1;ARN.g.colpi=99;await arnFine('vinto')}");await pg.wait_for_timeout(1500)
        ok(await pg.evaluate("()=>!document.querySelector('.arnres [data-grdok]')&&(window.__BUYN||0)===0"),'vincitore concorrente: niente “Compra ora” e niente acquisto')
        ok(await pg.evaluate("()=>[...document.querySelectorAll('.toast')].some(x=>/prima di te/.test(x.textContent))"),'vincitore concorrente: avviso “l’ha liberata un altro”')
        await pg.evaluate("()=>{window.__NOLIB=0;try{arnChiudi()}catch(e){}}");await pg.wait_for_timeout(600)
        # acquisto volontario: vinto → 🔑 Compra ora compra (con i mattoni), le provviste restano un passo a parte
        await pg.evaluate("async()=>{closeSheet();window.__INF={};window.__GUARD={};window.__BUYN=0;await wSheet('way/96',45.3262,10.6590)}");await pg.wait_for_timeout(4500)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-infentra]').click()");await pg.wait_for_timeout(1500)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-gvai]').click()");await pg.wait_for_timeout(2500)
        await pg.evaluate("async()=>{ARN.g.colpi=99;await arnFine('vinto')}");await pg.wait_for_timeout(1500)
        r=await pg.evaluate("()=>({ok:!!document.querySelector('.arnres [data-grdok]'),prov:!!document.querySelector('.arnres [data-infprov]'),buy:window.__BUYN||0})")
        ok(r['ok'] and r['prov'] and r['buy']==0,'vinto: “Compra ora” e “Prendi le provviste” separati, ancora nessun acquisto')
        await pg.evaluate("()=>{window.__GUARD={lib:1};document.querySelector('.arnres [data-grdok]').click()}");await pg.wait_for_timeout(2500)
        ok(await pg.evaluate("()=>window.__BUYN===1&&!!(__W.b['way/96']&&__W.b['way/96'].owner)"),'acquisto volontario: un tocco su Compra compra la casa')
        ok(not E,'nessun errore della pagina: '+str(E))
        print('SET-01b OK');await b.close()
asyncio.run(main())
