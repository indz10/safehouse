import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# 🎒 Correzioni SET-02c (migrazione 077): scheda "Chi parte?" con la casa di partenza (BUG-027), casse con chi parte e
# da dove (BUG-026), stato vero dei pulsanti dopo la partenza e al ritorno (BUG-029), chi e da dove nelle spedizioni in
# corso (BUG-028), percorsi sulla mappa dalla casa registrata (BUG-030), errore senza tornare al vecchio sistema.
import asyncio,sys,json,datetime
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
UN=[{'tipo':'io','nome':'Ale','libero':True,'end_at':None},
    {'tipo':'compagno','id':11,'nome':'Lia','bid':'home','vera':True,'salute':100,'cura':0,'stato':'libero','end_at':None},
    {'tipo':'compagno','id':13,'nome':'Teo','bid':'w9','vera':False,'salute':100,'cura':0,'stato':'libero','end_at':None}]
CASE="()=>{W.m.home=Object.assign({},W.m.home||{},{lat:45.3255,lon:10.6582,building_id:'home',status:'home'});W.m.houses=[{building_id:'w9',lat:45.34,lon:10.69,level:1}]}"
async def main():
    async with async_playwright() as p:
        b=await p.chromium.launch();pg=await (await b.new_context(**p.devices['iPhone 13'])).new_page();E=[];pg.on('pageerror',lambda e:E.append(str(e)[:200]))
        await pg.route('**/*',t_terr.route);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1')
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(800)
        await pg.evaluate("async()=>{SB=__mockSB;localStorage.setItem('zsh_kit_me','1');localStorage.setItem('zsh_sup_intro','1');localStorage.setItem('zsh_mondo30','1');S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;G.tourAsked=1;G.tourDone=1;G.howSeen=1;"
                          "S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);await wMine(true);closeSheet();}")
        await pg.wait_for_timeout(1500)
        await pg.evaluate(CASE)
        ok=[]
        def chk(c,t): ok.append((bool(c),t)); print(('ok: ' if c else 'FALLITA: ')+t)
        RIGHE="()=>{const s=document.querySelector('#sheet.open');return{case:[...s.querySelectorAll('[data-sp3c]')].map(b=>b.dataset.sp3c+(b.classList.contains('on')?'*':'')),righe:[...s.querySelectorAll('.sp2u')].map(x=>x.textContent.replace(/\\s+/g,' ')),costo:(s.querySelector('.sp3cost')||{}).textContent||'',nota:s.textContent}}"
        # BUG-027: casa di partenza, poi chi parte da lì
        await pg.evaluate("async(u)=>{window.__UNITA=u;await supLoad(true);window.__SUP.sp=[];await supLoad(true);window.__R1=null;SB.rpc('world_sped_parti',{p_kind:'legno',p_nome:'Bosco',p_lat:45.329,p_lon:10.662}).then(r=>window.__R1=r)}",UN)
        await pg.wait_for_timeout(1200)
        r=await pg.evaluate(RIGHE)
        chk(r['case']==['home*','w9'],'scelta della casa: casa vera (scelta) e casa comprata, mai la più vicina in automatico: '+str(r['case']))
        chk(len(r['righe'])==2 and 'Il tuo superstite' in r['righe'][0] and 'Lia' in r['righe'][1] and 'Teo' not in r['nota'].split('Chi parte da qui')[1].split('Esploratore dorme')[0],'dalla casa vera: il superstite e Lia (Teo dorme altrove)')
        chk('1 Esploratore dorme in un’altra casa' in r['nota'],'avviso: un Esploratore dorme in un’altra casa')
        c1=r['costo']
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-sp3c=\"w9\"]').click()");await pg.wait_for_timeout(400)
        r=await pg.evaluate(RIGHE)
        chk(r['case']==['home','w9*'] and len(r['righe'])==2 and 'Teo' in r['righe'][1] and 'Lia' not in ' '.join(r['righe']),'da w9: il superstite e Teo, non Lia')
        chk(r['costo']!=c1 and 'Casa 1' in r['costo'],'distanza, durata e costi ricalcolati dalla casa scelta: '+c1+' → '+r['costo'])
        await pg.evaluate("()=>document.querySelectorAll('#sheet.open [data-sp2go]')[1].click()");await pg.wait_for_timeout(800)
        last=await pg.evaluate("()=>window.__SPD[window.__SPD.length-1]")
        chk(last['fn']=='world_sped_parti_da' and last['p_compagno']==13 and last['p_casa']=='w9' and await pg.evaluate("()=>window.__R1&&window.__R1.data.ok"),'Teo parte da w9: world_sped_parti_da(…, 13, "w9")')
        # BUG-029: subito dopo, il posto dice chi è partito, da dove e quanto manca, col pulsante grigio
        await pg.evaluate("()=>{closeSheet();pvSheet({k:'legno',name:'Bosco',cat:'bosco',lat:45.329,lon:10.662})}");await pg.wait_for_timeout(700)
        r=await pg.evaluate("()=>{const s=document.querySelector('#sheet.open .sp3st');return s?[s.textContent.replace(/\\s+/g,' '),s.querySelector('button').disabled,!!document.querySelector('#sheet.open [data-pvs]')]:null}")
        chk(r and 'Teo' in r[0] and 'Casa 1' in r[0] and 'torna fra' in r[0] and r[1] and not r[2],'posto: "🎒 Teo da 🔑 Casa 1 · torna fra …", pulsante grigio, niente "Mandalo"')
        # rientrato: Raccogli
        await pg.evaluate("()=>{window.__SUP.sp[0].end_at=new Date(Date.now()-1000).toISOString();SUP.t=0;return supLoad(true)}")
        await pg.evaluate("()=>{closeSheet();pvSheet({k:'legno',name:'Bosco',cat:'bosco',lat:45.329,lon:10.662})}");await pg.wait_for_timeout(700)
        chk(await pg.evaluate("()=>!!document.querySelector('#sheet.open [data-sp3rac]')"),'tornato: sul posto compare "📦 Raccogli"')
        # BUG-028: le spedizioni in corso dicono chi e da dove
        await pg.evaluate("()=>{closeSheet();window.__SUP.sp[0].end_at=new Date(Date.now()+15*60e3).toISOString();SUP.t=0;supSheet('sped')}");await pg.wait_for_timeout(2500)
        chk('da 🔑 Casa 1' in await pg.evaluate("()=>document.querySelector('#sheet.open .suprun')?.textContent||''"),'Spedizioni in viaggio: "🎒 Teo · da 🔑 Casa 1 · …"')
        # BUG-026: la cassa sceglie chi parte e da dove, passando da world_cassa_manda2
        await pg.evaluate("()=>{closeSheet();ZM.L=[{id:'cx1',k:'cassa',lat:45.327,lon:10.66}];window.__R3=null;SB.rpc('world_cassa_manda',{p_id:'cx1'}).then(r=>window.__R3=r)}");await pg.wait_for_timeout(1200)
        r=await pg.evaluate(RIGHE)
        chk('Cassa di rifornimenti' in r['nota'] and len(r['righe'])>=1,'cassa: si apre "Chi parte?"')
        await pg.evaluate("()=>{document.querySelector('#sheet.open [data-sp3c=\"home\"]').click()}");await pg.wait_for_timeout(300)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-sp2go]').click()");await pg.wait_for_timeout(800)
        last=await pg.evaluate("()=>window.__SPD[window.__SPD.length-1]")
        chk(last['fn']=='world_cassa_manda2' and last['p_id']=='cx1' and last['p_compagno'] is None and last['p_casa']=='home','cassa → world_cassa_manda2("cx1", superstite, "home")')
        chk('In spedizione' in await pg.evaluate("()=>zmCassaSped({id:'cx1',lat:45.327,lon:10.66})"),'cassa partita: pulsante "In spedizione"')
        # BUG-030: percorsi dalla casa registrata, il Tu si muove solo con la sua spedizione, un segnaposto per Esploratore
        await pg.evaluate("async()=>{closeSheet();go('mappa');}");await pg.wait_for_timeout(2500)
        r=await pg.evaluate("""()=>{const lm=window.__mf;if(!lm)return null;window.__SUP.sp.forEach(x=>x.start_at=new Date(Date.now()-5*60e3).toISOString());
          const io=window.__SUP.sp.find(x=>x.unita==='io');const sv=io.end_at;io.end_at=new Date(Date.now()+60*60e3).toISOString();
          SUP.me=null;SP3.cmk.forEach(m=>m.remove());SP3.cmk.clear();supMe(lm);const conIo=SUP.me.getLngLat();const linee=lm.map.getSource('supl')._data||lm.map.getSource('supl').data;
          SUP.d.spedizioni=SUP.d.spedizioni.filter(x=>x.unita!=='io');SUP.me=null;SP3.cmk.forEach(m=>m.remove());SP3.cmk.clear();supMe(lm);const senzaIo=SUP.me.getLngLat();
          return{conIo,senzaIo,esp:SP3.cmk.size,esptxt:[...document.querySelectorAll('.lm-esp')].map(e=>e.textContent),linee:linee&&linee.features?linee.features.map(f=>[f.properties.io,f.geometry.coordinates[0]]):null}}""")
        chk(r and abs(r['senzaIo']['lat']-45.3255)<1e-6 and abs(r['senzaIo']['lng']-10.6582)<1e-6,'solo un Esploratore fuori: il "Tu" resta a casa')
        chk(r and (abs(r['conIo']['lat']-45.3255)>1e-6 or abs(r['conIo']['lng']-10.6582)>1e-6),'spedizione personale: il "Tu" cammina verso la meta')
        chk(r and r['esp']==1 and any('Teo' in t for t in r['esptxt']),'segnaposto a parte per Teo in viaggio')
        chk(r and r['linee'] and any(l[0] is False and abs(l[1][0]-10.69)<1e-6 for l in r['linee']) and any(l[0] is True and abs(l[1][0]-10.6582)<1e-6 for l in r['linee']),'percorsi: Teo parte da w9, il superstite dalla casa vera: '+str(r and r['linee']))
        # errore nel caricare chi può partire: nessuna partenza col vecchio sistema
        await pg.evaluate("async()=>{closeSheet();SUP.d=null;SUP.t=0;window.__SUP_ERR=1;window.__N0=window.__SPD.length;window.__SP0=window.__SUP.sp.length;window.__TOASTS=[];const t0=toast;toast=function(m){window.__TOASTS.push(String(m));return t0.apply(this,arguments)};window.__R4=await SB.rpc('world_sped_parti',{p_kind:'cibo',p_nome:'Orto',p_lat:45.33,p_lon:10.66});window.__SUP_ERR=0}")
        await pg.wait_for_timeout(400)
        r=await pg.evaluate("()=>[window.__R4.data.ok,window.__SPD.length===window.__N0,window.__SUP.sp.length===window.__SP0,window.__TOASTS.some(t=>t.includes('Non riesco'))]")
        chk(r==[False,True,True,True],'unità non caricate: messaggio d’errore e nessuna partenza col vecchio sistema')
        print('ERR',E)
        bad=[t for c,t in ok if not c]
        print('PARTENZE OK' if not bad and not E else 'PARTENZE FALLITA: '+'; '.join(bad))
        await b.close()
if __name__=='__main__': asyncio.run(main())
