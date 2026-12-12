import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# 🌍 Seconda passata (p137, nessun SQL): strati della mappa dopo l'apocalisse (edifici danneggiati sempre uguali,
# crepe, erba, auto, macerie, serrande, neon, cartelloni inventati nella lingua del posto), casa abitata con luce e assi,
# segnaposti affollati raggruppati, avviso di copertura, 🎭 Scenografia spegnibile, vista dritta/inclinata.
import asyncio,sys,json
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
async def main():
    async with async_playwright() as p:
        br=await p.chromium.launch();ctx=await br.new_context(**p.devices['iPhone 13'])
        pg=await ctx.new_page();E=[];pg.on('pageerror',lambda e:E.append(str(e)[:200]))
        paese={'cc':'it'}
        async def rete(route):
            u=route.request.url
            if 'nominatim' in u and 'zoom=3' in u: return await route.fulfill(status=200,content_type='application/json',body=json.dumps({'address':{'country_code':paese['cc']}}))
            return await t_terr.route(route)
        await pg.route('**/*',rete);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1')
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(800)
        await pg.evaluate("async()=>{SB=__mockSB;localStorage.setItem('zsh_kit_me','1');localStorage.setItem('zsh_sup_intro','1');localStorage.setItem('zsh_mondo30','1');S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;G.tourAsked=1;G.tourDone=1;G.howSeen=1;"
                          "S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);await wMine(true);closeSheet();S.zv='mondo';go('mappa')}")
        await pg.wait_for_timeout(3500)
        ok=[]
        def chk(c,t): ok.append((bool(c),t)); print(('ok: ' if c else 'FALLITA: ')+t)
        L=await pg.evaluate("()=>{const m=window.__mf.map;m.src.omt=m.src.omt||{type:'vector'};m.lay['poi-biz']=m.lay['poi-biz']||{id:'poi-biz'};p2Strati(m);return Object.keys(m.lay)}")
        serve=['p2-crepe','p2-erba','p2-auto','p2-cart','p2-serr','p2-neon','p2-luce','p2-assi']
        chk(all(x in L for x in serve),'strati della mappa dopo l’apocalisse: '+', '.join(x for x in serve if x in L))
        await pg.evaluate("()=>{const m=window.__mf.map;m.lay.bld={id:'bld',paint:{'fill-color':'#f3e3a4'}};m.lay.bld3d={id:'bld3d',layout:{visibility:'visible'},paint:{'fill-extrusion-height':['get','render_height']}};m.lay['w3-tetto']={id:'w3-tetto',paint:{'fill-extrusion-color':'#c69ad8'}};p2Edifici(m)}")
        r=await pg.evaluate("()=>{const m=window.__mf.map;return{h:JSON.stringify(m.getPaintProperty('bld3d','fill-extrusion-height')),t:JSON.stringify(m.getPaintProperty('w3-tetto','fill-extrusion-color')),bld:JSON.stringify(m.getPaintProperty('bld','fill-color')),img:['p2-auto','p2-macerie','p2-erba','p2-serr','p2-cart','p2-assi'].every(i=>m.hasImage(i))}}")
        chk('#4a3a36' in r['bld'] and '"%"' in r['bld'] and '["id"]' in r['bld'],'edifici danneggiati e bruciati scelti dall’ID (sempre gli stessi)')
        chk('0.55' in r['h'] and 'render_height' in r['h'],'in 3D i palazzi col tetto crollato sono più bassi')
        chk('feature-state' in r['t'] and '#ffd23f' in r['t'] and '#2e2626' in r['t'],'tetti: bruciati scuri, crollati, e la tua casa col tetto caldo')
        chk(r['img'],'icone disegnate: auto, macerie, erba, serranda, cartellone, assi')
        f=await pg.evaluate("()=>JSON.stringify(window.__mf.map.lay['p2-cart'].layout['text-field'])")
        chk('ZOMBI-MART' in f and 'RESISTETE' in f,'cartelloni con marchi inventati in italiano a Volta')
        # Tokyo: scritte in giapponese
        paese['cc']='jp'
        await pg.evaluate("async()=>{P2.langT=0;const m=window.__mf.map;m.jumpTo({center:[139.7006,35.6595],zoom:16});await p2Lingua(m)}")
        f=await pg.evaluate("()=>JSON.stringify(window.__mf.map.lay['p2-cart'].layout['text-field'])")
        chk('ゾンビマート' in f,'a Tokyo i cartelloni sono in giapponese')
        paese['cc']='at'
        await pg.evaluate("async()=>{P2.langT=0;const m=window.__mf.map;m.jumpTo({center:[13.6493,47.5622],zoom:16});await p2Lingua(m)}")
        chk('ZOMBI-MARKT' in await pg.evaluate("()=>JSON.stringify(window.__mf.map.lay['p2-cart'].layout['text-field'])"),'in un paese austriaco mai configurato: tedesco')
        # casa abitata: luce e assi
        chk(await pg.evaluate("()=>{const s=window.__mf.map.getSource('p2-rif');return !!s}"),'casa abitata: luce accesa e assi (sorgente p2-rif)')
        # raggruppamento dei segnaposti affollati
        await pg.evaluate("""()=>{const c=window.__mf.map.getContainer();for(let i=0;i<4;i++){const d=document.createElement('div');d.className='lm-posto p2prova';d.style.cssText='position:absolute;left:'+(150+i*6)+'px;top:300px;width:30px;height:30px';c.appendChild(d);}
          const d=document.createElement('div');d.className='lm-evt p2prova';d.style.cssText='position:absolute;left:153px;top:302px;width:30px;height:30px';c.appendChild(d);p2Gruppi();}""")
        r=await pg.evaluate("()=>{const D=[...document.querySelectorAll('.p2prova')];return{hid:D.filter(x=>x.classList.contains('p2-hid')).length,badge:(document.querySelector('.p2prova .p2n')||{}).textContent,evt:!document.querySelector('.lm-evt.p2prova').classList.contains('p2-hid')}}")
        chk(r['hid']==4 and r['badge']=='+4' and r['evt'],'5 segnaposti uno sopra l’altro: resta l’evento con «+4», gli altri nascosti')
        await pg.evaluate("()=>{window.__mf.map.jumpTo({zoom:15});window.__mlEase=0;}")
        await pg.evaluate("()=>document.querySelector('.p2prova .p2n').click()");await pg.wait_for_timeout(300)
        chk(await pg.evaluate("()=>window.__mf.map.getZoom()")==17,'un tocco sul numero avvicina la mappa (+2)')
        await pg.evaluate("()=>{document.querySelectorAll('.p2prova').forEach(x=>x.remove())}")
        # copertura dei dati (la mappa finta non ha edifici)
        await pg.evaluate("()=>{const m=window.__mf.map;m.jumpTo({zoom:16.5});p2Copertura(m)}")
        chk('pochi dati' in await pg.evaluate("()=>document.querySelector('.p2cov')?.textContent||''"),'senza dati della mappa: avviso «OpenStreetMap ha pochi dati»')
        # 🎭 scenografia spegnibile
        await pg.evaluate("()=>document.querySelector('[data-mpfo]')&&document.querySelector('[data-mpfo]').click()");await pg.wait_for_timeout(900)
        b=await pg.evaluate("()=>!!document.querySelector('.mpfil [data-p2scena]')")
        if b: await pg.evaluate("()=>document.querySelector('.mpfil [data-p2scena]').click()")
        else: await pg.evaluate("()=>{localStorage.setItem('zsh_p2scena','0');p2Filtro(window.__mf.map)}")
        v=await pg.evaluate("()=>['p2-auto','p2-cart','p2-neon'].map(l=>window.__mf.map.lay[l].layout.visibility)")
        chk(b and v==['none','none','none'],'👁️ Mostra → 🎭 Scenografia spenta: danni, auto e cartelli spariscono (i posti veri restano)')
        # vista d'insieme: dritta dal mondo, inclinata dal quartiere
        await pg.evaluate("()=>{const m=window.__mf.map;P2.lastZ=16;m.jumpTo({zoom:9,pitch:50});p2Inclina(m)}")
        p1=await pg.evaluate("()=>window.__mf.map.getPitch()")
        await pg.evaluate("()=>{const m=window.__mf.map;P2.lastZ=12;m.jumpTo({zoom:15.5,pitch:0});p2Inclina(m)}")
        p2=await pg.evaluate("()=>window.__mf.map.getPitch()")
        chk(p1==0 and p2==50,'zoom mondo: mappa dritta (%s) · zoom quartiere: inclinata (%s)'%(p1,p2))
        # correzioni dopo la prova sull'iPhone
        await pg.evaluate("()=>{const m=window.__mf.map;m.jumpTo({center:[10.658,45.3231],zoom:17,pitch:55});cercaVola(45.33,10.66,17)}");await pg.wait_for_timeout(400)
        chk(await pg.evaluate("()=>window.__mf.map.getPitch()")>=50,'Cerca: la mappa resta inclinata (3D)')
        await pg.evaluate("()=>{VMP.ult={lat:35.68,lon:139.76,acc:40,t:Date.now()};F78.gps=null;}")
        z=await pg.evaluate("()=>zmPos()")
        chk(abs(z['lat']-35.68)<1e-6,'zombie e casse intorno a dove sei anche lontano dalle tue case (zmPos dal GPS)')
        await pg.evaluate("async()=>{window.SHEET_BACK=null;await houseSheet(myHouses()[0])}");await pg.wait_for_timeout(2500)
        chk(await pg.evaluate("()=>!!document.querySelector('#sheet.open [data-mvcasa]')"),'pagina della casa: «🗺️ Portami lì sulla mappa»')
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-mvcasa]').click()");await pg.wait_for_timeout(900)
        chk(await pg.evaluate("()=>VMP.mode==='vis'&&!!document.querySelector('.mvvis')"),'Portami lì dalla casa: «Stai visitando»')
        print('errori pagina:',E)
        n=sum(1 for x in ok if not x[0])
        print('SECONDA PASSATA OK' if n==0 and not E else 'FALLITE: %d'%n)
        await br.close()
asyncio.run(main())
