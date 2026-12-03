import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# 💬 Messaggi 2.0 (migrazione 072, p134_messaggi2.js): chat con ⏳/✓/✓✓, oltre 60 messaggi, errore e Riprova, "Piano",
# elimina per tutti, foto (compresse e caricate), tempo reale (canale finto), rubrica, gruppi, profilo, scheda del giocatore,
# numero dei non letti, notifica del gruppo, ritorno alla chat di prima se la 072 non c'è. Ogni controllo è un assert.
import asyncio,sys,base64,tempfile
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
def ok(c,t):
    assert c,'FALLITA: '+t
    print('ok:',t)
PNG=os.path.join(tempfile.mkdtemp(),'prova.png')
open(PNG,'wb').write(base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAgAAAAICAIAAABLbSncAAAAEklEQVR4nGP4z8CAFWEXHbQSACj/P8Fu7N9hAAAAAElFTkSuQmCC'))
INIT="async()=>{SB=__mockSB;S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);G.tourAsked=1;G.tourDone=1;G.howSeen=1;await wMine(true);closeSheet();}"
# canale del tempo reale finto: tiene i gestori per poterli chiamare dalla prova
RT="()=>{window.__CH={};SB.channel=(n)=>{const c={n,h:[],on(t,f,cb){this.h.push([t,f,cb]);return this},subscribe(cb){window.__CH[n]=this;if(cb)cb('SUBSCRIBED');return this},send(m){(window.__TYP=window.__TYP||[]).push(m);return Promise.resolve()}};return c};SB.removeChannel=()=>{};}"
async def main():
    async with async_playwright() as p:
        b=await p.chromium.launch();ctx=await b.new_context(**p.devices['iPhone 13']);pg=await ctx.new_page()
        E=[];pg.on('pageerror',lambda e:E.append(str(e)[:160]));pg.on('dialog',lambda d:asyncio.ensure_future(d.accept('Quartiere nord')))
        await pg.route('**/*',t_terr.route);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1')
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(800)
        await pg.evaluate(INIT);await pg.evaluate(RT);await pg.wait_for_timeout(2500)
        # ===== chat: apertura e invio
        await pg.evaluate("async()=>{await dmSheet('u2','giangy')}");await pg.wait_for_timeout(1200)
        r=await pg.evaluate("()=>{const h=document.querySelector('#sheet.open .m2head');return{chat:!!document.querySelector('#sheet.open .m2chat .dmlist'),h:h&&h.textContent,dot:!!document.querySelector('#sheet.open .m2head .m2on')}}")
        ok(r['chat'] and '@giangy' in r['h'] and r['dot'],'chat nuova: intestazione con @giangy e 🟢 online')
        await pg.fill('#dmT','ciao giangy');await pg.evaluate("()=>document.querySelector('#sheet.open [data-dms]').click()");await pg.wait_for_timeout(800)
        r=await pg.evaluate("()=>{const L=[...document.querySelectorAll('#sheet.open .m2b.mine')];const m=L[L.length-1];return{t:m&&m.textContent,id:m&&m.dataset.mid,n:(window.__M2X.dm.u2||[]).length,inp:document.querySelector('#dmT').value}}")
        ok(r['n']==1 and 'ciao giangy' in r['t'] and '✓' in r['t'] and r['id'] and r['inp']=='','messaggio inviato: ✓ con il suo numero, campo vuoto')
        # ===== tocco doppio sullo stesso messaggio non crea doppioni (stessa chiave)
        n0=await pg.evaluate("()=>window.__M2X.calls")
        await pg.fill('#dmT','due tocchi');await pg.evaluate("()=>{const b=document.querySelector('#sheet.open [data-dms]');b.click();b.click();}");await pg.wait_for_timeout(900)
        ok(await pg.evaluate("()=>(window.__M2X.dm.u2||[]).filter(m=>m.body==='due tocchi').length===1"),'tocco doppio: un messaggio solo')
        # ===== rete assente: resta scritto con ⚠️, un tocco lo rimanda (stessa chiave)
        await pg.evaluate("()=>{window.__M2FAIL=4}");await pg.fill('#dmT','senza rete');await pg.evaluate("()=>document.querySelector('#sheet.open [data-dms]').click()");await pg.wait_for_timeout(1200)
        r=await pg.evaluate("()=>{const e=document.querySelector('#sheet.open .m2b.err');return{err:!!e,t:e&&e.textContent,n:(window.__M2X.dm.u2||[]).filter(m=>m.body==='senza rete').length}}")
        ok(r['err'] and 'riprovare' in r['t'] and r['n']==0,'rete assente: il messaggio resta con ⚠️ "tocca per riprovare"')
        await pg.evaluate("()=>{window.__M2FAIL=0;document.querySelector('#sheet.open .m2b.err').click()}");await pg.wait_for_timeout(1200)
        r=await pg.evaluate("()=>({err:!!document.querySelector('#sheet.open .m2b.err'),n:(window.__M2X.dm.u2||[]).filter(m=>m.body==='senza rete').length})")
        ok(not r['err'] and r['n']==1,'riprova: inviato una volta sola')
        # ===== "Piano": riprova da sola
        await pg.evaluate("()=>{window.__M2PIANO=1}");await pg.fill('#dmT','di corsa');await pg.evaluate("()=>document.querySelector('#sheet.open [data-dms]').click()");await pg.wait_for_timeout(2200)
        ok(await pg.evaluate("()=>(window.__M2X.dm.u2||[]).some(m=>m.body==='di corsa')&&!document.querySelector('#sheet.open .m2b.err')"),'"Piano, un messaggio al secondo": riparte da solo')
        # ===== elimina per tutti
        await pg.evaluate("()=>{const L=[...document.querySelectorAll('#sheet.open .m2b.mine')];L[0].click()}");await pg.wait_for_timeout(900)
        ok(await pg.evaluate("()=>/Messaggio eliminato/.test(document.querySelector('#sheet.open .m2list').textContent)&&window.__M2X.dm.u2[0].cancellato"),'elimina per tutti (entro un’ora)')
        # ===== oltre 60 messaggi: pagine e nuovi in fondo
        await pg.evaluate("()=>{closeSheet();const X=window.__M2X;const L=X.dm.u2;for(let i=0;i<70;i++)L.push({id:++X.seq,mine:i%2===0,body:'vecchio '+i,at:new Date(Date.now()-3600e3+i*1000).toISOString()});L.sort((a,b)=>a.id-b.id);}")
        await pg.evaluate("async()=>{await dmSheet('u2','giangy')}");await pg.wait_for_timeout(1200)
        r=await pg.evaluate("()=>({n:document.querySelectorAll('#sheet.open .m2b').length,prec:!!document.querySelector('#sheet.open [data-m2prec]')})")
        ok(r['n']==40 and r['prec'],'oltre 60 messaggi: ultimi 40 e "Messaggi precedenti"')
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-m2prec]').click()");await pg.wait_for_timeout(1000)
        ok(await pg.evaluate("()=>document.querySelectorAll('#sheet.open .m2b').length===window.__M2X.dm.u2.length"),'messaggi precedenti caricati')
        lc=await pg.evaluate("()=>window.__M2X.lcalls")
        await pg.evaluate("()=>{const X=window.__M2X;X.dm.u2.push({id:++X.seq,mine:false,body:'arrivo io, il 75esimo',at:new Date().toISOString()})}")
        # tempo reale finto: l'evento INSERT fa caricare subito il nuovo
        await pg.evaluate("()=>{const c=Object.values(window.__CH).find(x=>/^zsh-m2-/.test(x.n));const h=c.h.find(x=>x[1].table==='world_dm'&&x[1].event==='INSERT');h[2]({new:{from_u:'u2',to_u:'me'}})}");await pg.wait_for_timeout(800)
        r=await pg.evaluate("()=>{const L=[...document.querySelectorAll('#sheet.open .m2b')];return L[L.length-1].textContent}")
        ok('75esimo' in r,'tempo reale: il messaggio nuovo compare subito in fondo (anche dopo 70 messaggi)')
        # ✓✓ letto
        await pg.evaluate("()=>{const X=window.__M2X;X.rd.u2=X.seq;const c=Object.values(window.__CH).find(x=>/^zsh-m2-/.test(x.n));const h=c.h.find(x=>x[1].event==='UPDATE');h[2]({new:{from_u:'me',to_u:'u2'}})}");await pg.wait_for_timeout(800)
        ok(await pg.evaluate("()=>!!document.querySelector('#sheet.open .m2b.mine .m2letto')"),'✓✓ letto quando l’altro apre la chat')
        # sta scrivendo
        await pg.evaluate("()=>{const c=Object.values(window.__CH).find(x=>/^zsh-typ-/.test(x.n));c.h.find(x=>x[0]==='broadcast')[2]({payload:{u:'u2',n:'giangy'}})}");await pg.wait_for_timeout(300)
        ok(await pg.evaluate("()=>/sta scrivendo/.test(document.querySelector('#sheet.open .m2head').textContent)"),'✍️ "sta scrivendo…"')
        # senza tempo reale: controllo ogni 4 secondi solo dei nuovi
        await pg.evaluate("()=>{M2.rtOk=false;const X=window.__M2X;X.dm.u2.push({id:++X.seq,mine:false,body:'senza tempo reale',at:new Date().toISOString()})}");await pg.wait_for_timeout(6500)
        ok(await pg.evaluate("()=>/senza tempo reale/.test(document.querySelector('#sheet.open .m2list').textContent)"),'senza tempo reale: arriva col controllo ogni 4 s')
        # ===== foto in chat
        async with pg.expect_file_chooser() as fc:
            await pg.evaluate("()=>document.querySelector('#sheet.open [data-m2f]').click()")
        await (await fc.value).set_files(PNG);await pg.wait_for_timeout(2000)
        r=await pg.evaluate("()=>{const u=(window.__UPL||[]).slice(-1)[0];const m=(window.__M2X.dm.u2||[]).slice(-1)[0];return{b:u&&u.b,t:u&&u.type,p:u&&u.p,f:m&&m.foto,img:!!document.querySelector('#sheet.open .m2b.mine img.m2img')}}")
        ok(r['b']=='zsh-chat' and r['t']=='image/jpeg' and r['p'].startswith('me/') and r['f']==r['p'] and r['img'],'📷 foto: compressa in JPEG, caricata in zsh-chat/<utente>/, mandata e mostrata')
        # ===== 💬 Messaggi: schede, rubrica
        await pg.evaluate("async()=>{closeSheet();await msgHub('conv')}");await pg.wait_for_timeout(1200)
        r=await pg.evaluate("()=>({tabs:[...document.querySelectorAll('#sheet.open .m2tabs [data-mst]')].map(b=>b.dataset.mst),row:!!document.querySelector('#sheet.open .msgbox .m2row img.m2av'),me:!!document.querySelector('#sheet.open [data-m2me]')})")
        ok(r['tabs']==['rich','conv','grp','rub'] and r['row'] and r['me'],'Messaggi: Richieste · Chat · Gruppi · Rubrica, foto nelle righe, "Il mio profilo"')
        await pg.evaluate("async()=>{await msgHub('rub')}");await pg.wait_for_timeout(1200)
        r=await pg.evaluate("()=>[...document.querySelectorAll('#sheet.open .m2rub .hh')].map(h=>h.textContent)")
        ok(any('Preferiti' in x for x in r) and any('Alleati' in x for x in r) and any('Alleanza' in x for x in r),'📒 rubrica a sezioni: '+str(r))
        await pg.fill('#msgQ','mar');await pg.wait_for_timeout(200)
        ok(await pg.evaluate("()=>{const v=[...document.querySelectorAll('#sheet.open .m2rub .m2row')].filter(r=>!r.hidden).map(r=>r.dataset.n);return v.length===1&&v[0]==='mario'}"),'rubrica: filtro mentre scrivi')
        # ===== 👥 gruppi
        await pg.evaluate("async()=>{await msgHub('grp')}");await pg.wait_for_timeout(1000)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-m2new]').click()");await pg.wait_for_timeout(1000)
        await pg.fill('#m2gn','Quartiere nord');await pg.evaluate("()=>{document.querySelector('#sheet.open .m2pick input[value=u2]').checked=true;document.querySelector('#sheet.open [data-m2gok]').click()}");await pg.wait_for_timeout(1500)
        r=await pg.evaluate("()=>({h:(document.querySelector('#sheet.open .m2head')||{}).textContent||'',g:window.__M2X.grp.length})")
        ok(r['g']==1 and 'Quartiere nord' in r['h'] and '2 persone' in r['h'],'gruppo creato e aperto: '+r['h'])
        await pg.fill('#dmT','stasera assi alla 3');await pg.evaluate("()=>document.querySelector('#sheet.open [data-dms]').click()");await pg.wait_for_timeout(900)
        ok(await pg.evaluate("()=>window.__M2X.grp[0].msgs.length===1&&/✓/.test(document.querySelector('#sheet.open .m2b.mine').textContent)"),'messaggio nel gruppo inviato')
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-m2opz]').click()");await pg.wait_for_timeout(300)
        ok(await pg.evaluate("()=>!!document.querySelector('#sheet.open .m2opz [data-m2add]')&&!!document.querySelector('#sheet.open .m2opz [data-m2esci]')&&document.querySelectorAll('#sheet.open .m2opz .m2mem .m2row').length===1"),'gruppo: membri, Aggiungi, Rinomina, Esci')
        # notifica del gruppo
        await pg.evaluate("()=>{closeSheet();zGoUrl('/?go=social&grp=7')}");await pg.wait_for_timeout(2500)
        ok(await pg.evaluate("()=>/Quartiere nord/.test((document.querySelector('#sheet.open .m2head')||{}).textContent||'')"),'notifica ?grp= apre il gruppo')
        # ===== numero dei non letti = chat + gruppi
        await pg.evaluate("async()=>{window.__M2X.grp[0].unread=2;window.__M2UN=3;await msgCount()}")
        ok(await pg.evaluate("()=>MSG.n===5"),'non letti: 3 in chat + 2 nei gruppi')
        # ===== 👤 profilo
        await pg.evaluate("async()=>{closeSheet();await profiloSheet()}");await pg.wait_for_timeout(1000)
        async with pg.expect_file_chooser() as fc:
            await pg.evaluate("()=>document.querySelector('#sheet.open [data-m2fc]').click()")
        await (await fc.value).set_files(PNG);await pg.wait_for_timeout(1500)
        await pg.fill('#m2bio','Difendo il quartiere nord');await pg.evaluate("()=>{document.querySelector('#sheet.open [data-m2g=dm] [data-v=contatti]').click();document.querySelector('#sheet.open [data-m2save]').click()}");await pg.wait_for_timeout(800)
        r=await pg.evaluate("()=>({s:window.__PSET,u:(window.__UPL||[]).slice(-1)[0]})")
        ok(r['u']['b']=='zsh-profili' and r['s']['p_foto']==r['u']['p'] and r['s']['p_bio']=='Difendo il quartiere nord' and r['s']['p_dm_da']=='contatti' and r['s']['p_foto_vis']=='tutti','profilo: foto in zsh-profili, presentazione, "chi può scrivermi"')
        # scheda del giocatore
        await pg.evaluate("async()=>{closeSheet();await playerSheet('u2')}");await pg.wait_for_timeout(2500)
        r=await pg.evaluate("()=>{const p=document.querySelector('#sheet.open .m2prof');return p&&{t:p.textContent,seg:!!p.querySelector('[data-m2seg]'),img:!!document.querySelector('#sheet.open .plhead img.m2av')}}")
        ok(r and 'Difendo il quartiere' in r['t'] and 'online' in r['t'] and r['seg'] and r['img'],'scheda del superstite: foto, presentazione, online, Segnala')
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-m2seg]').click()");await pg.wait_for_timeout(600)
        ok(await pg.evaluate("()=>window.__SEGN&&/^u2\\//.test(window.__SEGN.p_path)"),'🚩 segnala la foto')
        ok(await pg.evaluate("()=>zmItems().some(g=>g[1].some(x=>x[2]==='profilo'))"),'menu ☰: "Il mio profilo"')
        ok(not E,'nessun errore della pagina: '+str(E))
        # ===== senza la migrazione 072: torna la chat di prima
        await pg.add_init_script('window.__NOM2=1');await pg.reload();await pg.wait_for_timeout(800);await pg.evaluate(INIT);await pg.wait_for_timeout(1200)
        await pg.evaluate("async()=>{await dmSheet('u2','giangy')}");await pg.wait_for_timeout(1200)
        ok(await pg.evaluate("()=>!!document.querySelector('#sheet.open .dmlist')&&!document.querySelector('#sheet.open .m2chat')"),'senza la 072 sul server: resta la chat di prima')
        ok(not E,'nessun errore della pagina: '+str(E))
        print('MESSAGGI 2.0 OK');await b.close()
asyncio.run(main())
