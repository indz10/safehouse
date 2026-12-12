import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# 🧪 Anteprima #146 con ?prova=q (mappa finta ml_stub.js e server finto sb_mock.js: NON è il disegno WebGL vero)
# - barra della prova con i 5 posti (Volta, Riquewihr, Lamon, Garda, Cassis), 🏷️ Nomi e ✖
# - "Portami" in un posto: centro, zoom e inclinazione del posto, scritta "Vista di anteprima"
# - 3 volte mappa → arena → mappa: stessa vista (centro, zoom, inclinazione, direzione), una volta sola
# - mentre l'arena è aperta la mappa è "coperta" (niente animazioni sotto) e dopo no; nessun compito periodico in più
# - 🏷️ Nomi nasconde le scritte delle vie e le rimette
import asyncio,sys
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
async def main():
    async with async_playwright() as p:
        br=await p.chromium.launch();ctx=await br.new_context(**p.devices['iPhone 13'],geolocation={'latitude':45.3210,'longitude':10.6590,'accuracy':15},permissions=['geolocation'])
        pg=await ctx.new_page();E=[];pg.on('pageerror',lambda e:E.append(str(e)[:200]))
        await pg.route('**/*',t_terr.route);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1')
        await pg.goto('file://'+D+'/app.html?prova=q');await pg.wait_for_timeout(800)
        await pg.evaluate("async()=>{SB=__mockSB;localStorage.setItem('zsh_kit_me','1');localStorage.setItem('zsh_sup_intro','1');localStorage.setItem('zsh_mondo30','1');S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;G.tourAsked=1;G.tourDone=1;G.howSeen=1;"
                          "S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);await wMine(true);closeSheet();S.zv='mondo';go('mappa')}")
        await pg.wait_for_timeout(2500)
        ok=[]
        def chk(c,t): ok.append((bool(c),t)); print(('ok: ' if c else 'FALLITA: ')+t)
        chk(await pg.evaluate("()=>PQ.on&&document.body.classList.contains('pqon')"),'prova accesa con ?prova=q')
        b=await pg.evaluate("()=>{const b=document.querySelector('.pqbar');return b?[...b.querySelectorAll('[data-pq]')].map(x=>x.dataset.pq):[]}")
        chk(b==['volta','estero','lamon','garda','costa','rilievo','nomi','x'],'barra con i 5 posti, ⛰️ Rilievo, 🏷️ Nomi e ✖: '+str(b))
        await pg.evaluate("()=>document.querySelector('[data-pq=lamon]').click()");await pg.wait_for_timeout(600)
        v=await pg.evaluate("()=>{const m=window.__mf.map;const c=m.getCenter();return[c.lat,c.lng,m.getZoom(),m.getPitch(),(document.querySelector('.pqbar')||{}).innerText||'']}")
        chk(abs(v[0]-46.04745)<1e-5 and abs(v[1]-11.75055)<1e-5 and abs(v[2]-16.6)<1e-6 and v[3]==60,'⛰️ Lamon: centro, zoom 16,6 e inclinazione 60: '+str(v[:4]))
        chk('Vista di anteprima' in v[4] and 'Lamon' in v[4],'scritta "Vista di anteprima" e nome del posto nella barra')
        z0=await pg.evaluate("()=>ZCLOCK.t.length")
        for giro in range(3):
            await pg.evaluate("()=>{const m=window.__mf.map;m.jumpTo({center:[10.80935,45.76345],zoom:16.4,pitch:52,bearing:-70})}");await pg.wait_for_timeout(300)
            await pg.evaluate("async()=>{window.__CU=null;arnApri({id:1,diff:'equilibrato',io:{vita:50,forza:5,difesa:5,agilita:5},zombie:{tipo:'bruto',vita:40,forza:5,difesa:3,agilita:3,nome:'Bruto',ic:'🧟'},avatar:{}})}");await pg.wait_for_timeout(800)
            cop=await pg.evaluate("()=>qtCoperta()")
            await pg.set_viewport_size({'width':664,'height':390});await pg.wait_for_timeout(300)
            await pg.evaluate("()=>{const m=window.__mf.map;m.jumpTo({center:[10.5,45.1],zoom:12,pitch:0})}")
            await pg.set_viewport_size({'width':390,'height':664})
            await pg.evaluate("()=>arnChiudi()");await pg.wait_for_timeout(2200)
            v=await pg.evaluate("()=>{const m=window.__mf.map;const c=m.getCenter();return[c.lat,c.lng,m.getZoom(),m.getPitch(),m.getBearing(),qtCoperta()]}")
            chk(cop and not v[5],'giro %d: con l’arena aperta la mappa è ferma, chiusa riparte'%(giro+1))
            chk(abs(v[0]-45.76345)<1e-6 and abs(v[1]-10.80935)<1e-6 and abs(v[2]-16.4)<1e-6 and v[3]==52 and v[4]==-70,'giro %d: stessa vista dopo l’arena (centro, zoom, inclinazione, direzione): %s'%(giro+1,v[:5]))
        chk(await pg.evaluate("()=>ZCLOCK.t.length")==z0,'nessun compito periodico in più dopo 3 arene (%d)'%z0)
        chk(await pg.evaluate("()=>!document.getElementById('arena')&&!document.querySelector('.arnrot')"),'niente resti dell’arena sopra la mappa')
        await pg.evaluate("()=>document.querySelector('[data-pq=nomi]').click()");await pg.wait_for_timeout(300)
        chk(await pg.evaluate("()=>PQ.nomi&&document.body.classList.contains('pqnomi')"),'🏷️ Nomi: nomi delle vie nascosti')
        await pg.evaluate("()=>document.querySelector('[data-pq=nomi]').click()");await pg.wait_for_timeout(300)
        chk(await pg.evaluate("()=>!PQ.nomi&&!document.body.classList.contains('pqnomi')"),'🏷️ Nomi di nuovo: nomi rimessi')
        print('ERR',E)
        print('TUTTO OK' if all(c for c,_ in ok) and not E else 'QUALCOSA NON VA')
        await br.close()
asyncio.run(main())
