import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# 🧪 Prima passata (migrazione 078): selettore della casa di partenza (lista lunga, nomi lunghi, ultima voce, id),
# energia nella barra, rientro dall'arena (vista uguale, una volta), mappa da dove sei / Portami lì / Torna da me,
# nomi delle case, Cerca (Geolocalizzami, nome, categoria, distanza, segnaposto, errori), "Cosa conta nella %",
# numeri rossi, scheda evento (Lente / Invia superstite dalla casa scelta), notifica → Lente sull'evento, bacheca.
import asyncio,sys,json,urllib.parse
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
LUNGO='Rifugio Sotterraneo Della Vecchia Stazione Ferroviaria Abbandonata Di Shibuya'
CASE="(n)=>{W.m.home=Object.assign({},W.m.home||{},{lat:45.3255,lon:10.6582,building_id:'home',status:'home',nome:'Rifugio Volta',localita:'Volta Mantovana'});W.m.houses=[];for(let i=0;i<n;i++)W.m.houses.push({building_id:'w'+i,lat:45.33+i*0.002,lon:10.66,level:1,nome:i===n-1?'"+LUNGO+"':'',localita:i%2?'Tokyo':'Volta Mantovana'})}"
UN=[{'tipo':'io','nome':'Ale','libero':True,'end_at':None}]
PHOTON={'features':[{'geometry':{'coordinates':[10.6600,45.3270]},'properties':{'name':'Farmacia Comunale','osm_key':'amenity','osm_value':'pharmacy','street':'Via Roma','housenumber':'3','city':'Volta Mantovana','osm_type':'N','osm_id':1}},
  {'geometry':{'coordinates':[10.6600,45.3270]},'properties':{'name':'Farmacia Comunale','osm_key':'amenity','osm_value':'pharmacy','city':'Volta Mantovana','osm_type':'N','osm_id':1}},
  {'geometry':{'coordinates':[10.7000,45.4000]},'properties':{'name':'Farmacia Comunale','osm_key':'amenity','osm_value':'pharmacy','city':'Monzambano','osm_type':'N','osm_id':2}}]}
OVP={'elements':[{'type':'node','id':5,'lat':45.3262,'lon':10.6590,'tags':{'name':'Ferramenta Rossi','shop':'hardware'}},{'type':'node','id':6,'lat':45.3400,'lon':10.6700,'tags':{'shop':'hardware'}}]}
async def main():
    async with async_playwright() as p:
        br=await p.chromium.launch();ctx=await br.new_context(**p.devices['iPhone 13'],geolocation={'latitude':45.3210,'longitude':10.6590,'accuracy':15},permissions=['geolocation'])
        pg=await ctx.new_page();E=[];pg.on('pageerror',lambda e:E.append(str(e)[:200]))
        stato={'photon':'ok','ovp':'ok','nom':'ok'}
        async def rete(route):
            u=route.request.url
            if 'photon.komoot.io' in u:
                if stato['photon']=='giu': return await route.abort()
                return await route.fulfill(status=200,content_type='application/json',body=json.dumps(PHOTON if 'Farmac' in u or 'farm' in u else {'features':[]}))
            if 'interpreter' in u:
                if stato['ovp']=='giu': return await route.abort()
                q=urllib.parse.unquote_plus(route.request.post_data or '')
                return await route.fulfill(status=200,content_type='application/json',body=json.dumps(OVP if 'shop' in q else {'elements':[]}))
            if 'nominatim' in u:
                if stato['nom']=='giu': return await route.abort()
                return await route.fulfill(status=200,content_type='application/json',body='[]')
            return await t_terr.route(route)
        await pg.route('**/*',rete);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1')
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(800)
        await pg.evaluate("async()=>{SB=__mockSB;localStorage.setItem('zsh_kit_me','1');localStorage.setItem('zsh_sup_intro','1');localStorage.setItem('zsh_mondo30','1');S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;G.tourAsked=1;G.tourDone=1;G.howSeen=1;"
                          "S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);await wMine(true);closeSheet();}")
        await pg.wait_for_timeout(1500)
        ok=[]
        def chk(c,t): ok.append((bool(c),t)); print(('ok: ' if c else 'FALLITA: ')+t)

        # ===== 1. selettore della casa di partenza
        await pg.evaluate(CASE,12)
        await pg.evaluate("async(u)=>{window.__UNITA=u;await supLoad(true);window.__SUP.sp=[];await supLoad(true);SB.rpc('world_sped_parti',{p_kind:'legno',p_nome:'Bosco',p_lat:45.329,p_lon:10.662})}",UN)
        await pg.wait_for_timeout(1200)
        r=await pg.evaluate("""()=>{const s=document.querySelector('#sheet.open');const L=s.querySelector('.sp3case');const B=[...L.querySelectorAll('[data-sp3c]')];const last=B[B.length-1];
          const cs=getComputedStyle(L);return{n:B.length,scroll:L.scrollHeight>L.clientHeight,oy:cs.overflowY,on:B.filter(b=>b.classList.contains('on')).map(b=>b.dataset.sp3c),
          lungo:last.textContent.includes('Shibuya'),wrap:last.scrollWidth<=last.clientWidth+1,loc:B.some(b=>b.textContent.includes('Tokyo')),h:Math.round(L.getBoundingClientRect().height),vh:innerHeight}}""")
        chk(r['n']==13 and r['on']==['home'],'13 case nell’elenco, scelta la casa vera: '+str(r['on']))
        chk(r['scroll'] and r['oy']=='auto' and r['h']<r['vh']*0.5,'lista più alta dello schermo: scorre dentro un riquadro alto %d px (schermo %d)'%(r['h'],r['vh']))
        chk(r['lungo'] and r['wrap'],'nome lungo leggibile, a capo, senza uscire dal bottone')
        chk(r['loc'],'nome e località nel selettore (es. «· Tokyo»)')
        await pg.evaluate("()=>{const L=document.querySelector('#sheet.open .sp3case');L.scrollTop=L.scrollHeight;}");await pg.wait_for_timeout(200)
        vis=await pg.evaluate("()=>{const L=document.querySelector('#sheet.open .sp3case');const B=[...L.querySelectorAll('[data-sp3c]')];const b=B[B.length-1].getBoundingClientRect(),l=L.getBoundingClientRect();return b.bottom<=l.bottom+1&&b.top>=l.top-1}")
        chk(vis,'l’ultima casa si raggiunge scorrendo')
        await pg.locator('#sheet.open [data-sp3c="w11"]').click();await pg.wait_for_timeout(300)
        r=await pg.evaluate("()=>{const s=document.querySelector('#sheet.open');const L=s.querySelector('.sp3case');return{on:[...s.querySelectorAll('[data-sp3c].on')].map(b=>b.dataset.sp3c),top:L.scrollTop,ck:s.querySelector('[data-sp3c=\"w11\"]').getAttribute('aria-checked'),cost:(s.querySelector('.sp3cost')||{}).textContent||''}}")
        chk(r['on']==['w11'] and r['ck']=='true' and r['top']>0,'un tocco seleziona l’ultima casa (evidenziata) e la lista resta dov’era')
        chk('Shibuya' in r['cost'],'i costi dicono da quale casa: '+r['cost'][:80])
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-sp2go]').click()");await pg.wait_for_timeout(800)
        last=await pg.evaluate("()=>window.__SPD[window.__SPD.length-1]")
        chk(last['fn']=='world_sped_parti_da' and last['p_casa']=='w11','la spedizione parte con l’ID della casa scelta (w11)')
        await pg.evaluate(CASE,0)
        await pg.evaluate("async()=>{closeSheet();window.__SUP.sp=[];SUP.t=0;await supLoad(true);SB.rpc('world_sped_parti',{p_kind:'legno',p_nome:'Bosco',p_lat:45.329,p_lon:10.662})}");await pg.wait_for_timeout(1200)
        chk(await pg.evaluate("()=>{const s=document.querySelector('#sheet.open');return !s.querySelector('.sp3case')&&s.querySelector('.sp3uno').textContent.includes('Rifugio Volta')}"),'una casa sola: niente lista, «Parte da Rifugio Volta»')
        await pg.evaluate("()=>closeSheet()")

        # ===== 2. energia sempre visibile
        await pg.evaluate("async()=>{window.__SUP.energia=4;SUP.t=0;await supLoad(true);await resLoad(true);casasSheet()}");await pg.wait_for_timeout(700)
        t=await pg.evaluate("()=>document.querySelector('#sheet.open .sheet-h .zrbar')?.textContent||''")
        chk('🔋 4/' in t and '🧱' in t and '🥫' in t,'Le mie case: barra con 🔋 4/max e le scorte: '+t)
        await pg.evaluate("()=>{closeSheet();cercaLuogo()}");await pg.wait_for_timeout(500)
        chk('🔋' in await pg.evaluate("()=>document.querySelector('#sheet.open .zrbar')?.textContent||''"),'Cerca: energia visibile')
        await pg.evaluate("async()=>{closeSheet();window.__SUP.energia=0;SUP.t=0;await supLoad(true);msgHub()}");await pg.wait_for_timeout(900)
        r=await pg.evaluate("()=>{const z=document.querySelector('#sheet.open .zren');return z?[z.textContent,z.classList.contains('zero')]:null}")
        chk(r and '🔋 0/' in r[0] and r[1],'chat a energia zero: «🔋 0/…» in rosso con la ricarica: '+str(r and r[0]))
        await pg.set_viewport_size({'width':320,'height':640});await pg.wait_for_timeout(300)
        r=await pg.evaluate("()=>{const z=document.querySelector('#sheet.open .zrbar');return z.scrollWidth<=z.clientWidth+2&&document.documentElement.scrollWidth<=322}")
        chk(r,'schermo stretto (320 px): la barra non esce dallo schermo')
        await pg.set_viewport_size({'width':390,'height':664})
        await pg.evaluate("()=>{closeSheet();S.zv='mondo';go('mappa')}");await pg.wait_for_timeout(2500)
        chk('🔋 0/' in await pg.evaluate("()=>document.querySelector('.mwres')?.textContent||''"),'mappa: 🔋 nella barra delle scorte')

        # ===== 4. la mappa parte da dove sei (GPS 45.3210, 10.6590)
        c=await pg.evaluate("()=>{const c=window.__mf.map.getCenter();return[c.lat,c.lng]}")
        chk(abs(c[0]-45.3210)<0.0005 and abs(c[1]-10.6590)<0.0005,'mappa ordinaria centrata sul GPS: '+str(c))
        chk(len(await pg.evaluate("()=>window.__POS||[]"))>=1,'posizione precisa mandata al server per gli avvisi (world_posizione_set)')

        # ===== 3. rientro dall'arena: stessa vista, una volta, mappa e segnaposti vivi
        for giro in range(3):
            await pg.evaluate("()=>{const m=window.__mf.map;m.jumpTo({center:[10.6611,45.3233],zoom:17.2,pitch:30,bearing:15})}");await pg.wait_for_timeout(300)
            await pg.evaluate("async()=>{window.__CU=null;arnApri({id:1,diff:'equilibrato',io:{vita:50,forza:5,difesa:5,agilita:5},zombie:{tipo:'bruto',vita:40,forza:5,difesa:3,agilita:3,nome:'Bruto',ic:'🧟'},avatar:{}})}");await pg.wait_for_timeout(800)
            aperta=await pg.evaluate("()=>!!document.getElementById('arena')")
            await pg.set_viewport_size({'width':664,'height':390});await pg.wait_for_timeout(300)
            await pg.evaluate("()=>{const m=window.__mf.map;m.jumpTo({center:[10.5,45.1],zoom:12})}")  # qualcuno la sposta mentre si combatte
            await pg.set_viewport_size({'width':390,'height':664})
            await pg.evaluate("()=>arnChiudi()");await pg.wait_for_timeout(2200)
            v=await pg.evaluate("()=>{const m=window.__mf.map;const c=m.getCenter();return[c.lat,c.lng,m.getZoom(),m.getPitch(),m.getBearing()]}")
            chk(aperta and abs(v[0]-45.3233)<1e-6 and abs(v[1]-10.6611)<1e-6 and abs(v[2]-17.2)<1e-6 and v[3]==30 and v[4]==15,'giro %d: arena aperta e chiusa, la mappa torna nello stesso punto, zoom, inclinazione e direzione: %s'%(giro+1,v))
        chk(await pg.evaluate("()=>!document.getElementById('arena')&&!document.querySelector('.arnrot')"),'niente resti dell’arena sopra la mappa')

        # ===== 4. Portami lì / Torna da me + nomi
        await pg.evaluate(CASE,2)
        await pg.evaluate("()=>casasSheet()");await pg.wait_for_timeout(1500)
        r=await pg.evaluate("()=>{const s=document.querySelector('#sheet.open');return{t:s.textContent,b:s.querySelectorAll('[data-mvgo]').length,n:s.querySelectorAll('[data-cnren]').length}}")
        chk('Rifugio Volta' in r['t'] and 'Volta Mantovana' in r['t'] and r['b']==3 and r['n']==3,'Le mie case: nome e località, ✏️ e 🗺️ Portami lì per ogni casa')
        chk('prossima orda' in r['t'] or 'tiene' not in r['t'],'la % è detta «prossima orda»: '+r['t'][:300])
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-mvgo=\"1\"]').click()");await pg.wait_for_timeout(1200)
        r=await pg.evaluate("()=>{const c=window.__mf.map.getCenter();return{c:[c.lat,c.lng],bar:document.querySelector('.mvvis')?.textContent||''}}")
        chk(abs(r['c'][0]-45.33)<1e-6 and 'Stai visitando' in r['bar'],'Portami lì: la mappa va sulla casa e dice «Stai visitando»: '+r['bar'][:60])
        await pg.evaluate("()=>{lenteOpen&&0;}")
        chk(abs(await pg.evaluate("()=>zmPos().lat")-45.3210)<0.001,'in visita il gioco usa ancora la tua posizione vera (zmPos)')
        await pg.evaluate("()=>document.querySelector('[data-mvback]').click()");await pg.wait_for_timeout(800)
        r=await pg.evaluate("()=>{const c=window.__mf.map.getCenter();return{c:[c.lat,c.lng],bar:!!document.querySelector('.mvvis')}}")
        chk(abs(r['c'][0]-45.3210)<0.0005 and not r['bar'],'↩ Torna da me: di nuovo sulla tua posizione, barra tolta')
        # rinomina
        await pg.evaluate("()=>{casasSheet()}");await pg.wait_for_timeout(900)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-cnren=\"1\"]').click()");await pg.wait_for_timeout(400)
        await pg.fill('#sheet.open [data-cnin]','Covo Hachiko');await pg.evaluate("()=>document.querySelector('#sheet.open [data-cnok]').click()");await pg.wait_for_timeout(1500)
        chk(await pg.evaluate("()=>myHouses()[1].label==='Covo Hachiko'&&myHouses()[1].bid==='w0'"),'rinominata: nome nuovo, stesso ID (w0)')
        chk('Covo Hachiko' in await pg.evaluate("()=>document.querySelector('#sheet.open')?.textContent||''"),'Le mie case si riapre col nome nuovo')
        await pg.evaluate("()=>closeSheet()")

        # ===== 5. Cerca
        await pg.evaluate("()=>cercaLuogo()");await pg.wait_for_timeout(400)
        await pg.fill('#cercaIn','Farmac');await pg.evaluate("()=>document.querySelector('[data-cercavai]').click()");await pg.wait_for_timeout(4000)
        r=await pg.evaluate("()=>[...document.querySelectorAll('#sheet.open [data-cercar]')].map(b=>b.textContent.replace(/\\s+/g,' '))")
        chk(len(r)==2 and 'Farmacia' in r[0] and 'da te' in r[0],'nome parziale «Farmac»: 2 farmacie (omonimo doppio tolto), categoria e distanza «da te»: '+str(r)[:160])
        chk('Monzambano' in r[1] and 'Volta' in r[0],'omonimi distinti dalla città e ordinati per distanza')
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-cercar=\"0\"]').click()");await pg.wait_for_timeout(900)
        r=await pg.evaluate("()=>{const c=window.__mf.map.getCenter();const m=document.querySelector('.lm-cerca');return{c:[c.lat,c.lng],m:m?m.textContent:''}}")
        chk(abs(r['c'][0]-45.327)<1e-6 and 'Farmacia Comunale' in r['m'],'toccando il risultato la mappa va lì e mette il segnaposto giusto')
        await pg.evaluate("()=>document.querySelector('.lm-cerca').click()");await pg.wait_for_timeout(500)
        chk('Farmacia Comunale' in await pg.evaluate("()=>document.querySelector('#sheet.open')?.textContent||''"),'il segnaposto apre la scheda dell’attività')
        await pg.evaluate("()=>{closeSheet();cercaLuogo()}");await pg.wait_for_timeout(400)
        await pg.evaluate("()=>document.querySelector('[data-crcat=\"ferramenta\"]').click()");await pg.wait_for_timeout(1200)
        r=await pg.evaluate("()=>[...document.querySelectorAll('#sheet.open [data-cercar]')].map(b=>b.textContent.replace(/\\s+/g,' '))")
        chk(len(r)==2 and 'Ferramenta Rossi' in r[0] and 'senza nome' in r[1],'categoria Ferramenta: attività vere intorno, con distanza: '+str(r)[:120])
        await pg.fill('#cercaIn','zzzz');await pg.evaluate("()=>document.querySelector('[data-cercavai]').click()");await pg.wait_for_timeout(4000)
        t0=await pg.evaluate("()=>document.querySelector('#sheet.open [data-cercares]').textContent");chk('Nessun risultato' in t0,'nessun risultato: messaggio chiaro: '+t0[:120])
        stato['photon']='giu';stato['ovp']='giu';stato['nom']='giu'
        await pg.fill('#cercaIn','Farmacia Comunale');await pg.evaluate("()=>document.querySelector('[data-cercavai]').click()");await pg.wait_for_timeout(5000)
        chk('non disponibile' in await pg.evaluate("()=>document.querySelector('#sheet.open [data-cercares]').textContent"),'servizio giù: «Ricerca non disponibile»')
        stato['photon']='ok';stato['ovp']='ok';stato['nom']='ok'
        await ctx.clear_permissions()
        await pg.evaluate("()=>{F78.gps=null;navigator.geolocation.getCurrentPosition=(ok,ko)=>ko({code:1});navigator.permissions.query=async()=>({state:'denied'});}")
        await pg.evaluate("()=>document.querySelector('[data-crgeo]').click()");await pg.wait_for_timeout(600)
        r=await pg.evaluate("()=>document.querySelector('#sheet.open [data-crgeot]').textContent")
        chk('negata' in r and 'Impostazioni' in r and await pg.evaluate("()=>!!document.querySelector('#cercaIn')"),'GPS negato: spiega come riattivarlo e la ricerca resta disponibile')
        chk(await pg.evaluate("()=>window.__POSDEL>=1"),'GPS negato: la posizione per gli avvisi viene tolta dal server')
        await pg.evaluate("()=>closeSheet()")

        # ===== 6. cosa conta nella %
        await pg.evaluate("async()=>{window.SHEET_BACK=null;await houseSheet(myHouses()[0])}");await pg.wait_for_timeout(2500)
        t=await pg.evaluate("()=>document.querySelector('#sheet.open .tnbox')?.textContent||''")
        ha=await pg.evaluate("()=>{const T=thrOf(myHouses()[0]);return !!(T&&T.atk_max!=null)}")
        chk(('prossima' in t and 'Livello della casa' in t and 'Attacco previsto' in t) if ha else t=='','pagina della casa: «Cosa conta nella %» solo con i valori dati dal server (qui ci sono: '+str(ha)+')')
        t=await pg.evaluate("()=>{const d=document.createElement('div');d.innerHTML=tnHTML({bid:'home',home:true,level:2,def:69,bonus:0,pres:0,extra:0,condo:0,atk_min:60,atk_max:102,specials:[{k:'bruto',p:9.5},{k:'capo',p:10.3}],danni:{barricate:90,fossato:30},chance:24});return d.textContent}")
        chk('Livello della casa (2 × 12)' in t and '+24' in t and 'difese danneggiate' in t and 'barricate −90%' in t and 'Presidi' not in t,'limite spiegato (difese danneggiate) e solo le voci che contano')
        await pg.evaluate("()=>closeSheet()")

        # ===== 7. numeri rossi: 2 → 1 → 0 insieme alla lista
        await pg.evaluate("""async()=>{const f=new Date(Date.now()-1000).toISOString();MIS.L=[{tipo:'spedizione',id:1,pronto:true,fineMs:Date.now()-1000},{tipo:'cantiere',id:2,pronto:true,fineMs:Date.now()-1000}];MIS.t=Date.now();
          window.__SUP.sp=[{id:1,kind:'legno',nome:'Bosco',lat:45.32,lon:10.66,km:1,start_at:f,end_at:f,stato:'via',rischio:5}];window.__SUP.serie_oggi=true;SUP.t=0;await supLoad(true);sbPaint()}""")
        b=await pg.evaluate("()=>[sbBadges().sup,(SUP.d.punti||0)]")
        chk(b[0]==b[1]+2,'due cose pronte (una spedizione tornata e un cantiere) + %d punti → il numero è %d (la spedizione non conta due volte): %s'%(b[1],b[1]+2,b[0]))
        await pg.evaluate("async()=>{MIS.L=MIS.L.filter(m=>m.tipo!=='spedizione');window.__SUP.sp=[];SUP.t=0;await supLoad(true)}")
        b2=await pg.evaluate("()=>sbBadges().sup")
        chk(b2==b[0]-1,'raccolta la spedizione: il numero scende di uno (%s → %s)'%(b[0],b2))

        # ===== 8. scheda evento: Lente / dalle case
        await pg.evaluate("async()=>{window.__EVT=[{id:11,kind:'cassa',nome:'📦 Rifornimento caduto',lat:45.3262,lon:10.6592,end_at:new Date(Date.now()+20*60e3).toISOString(),hp:0,hp_max:0,posti:3,gente:0}];F78.gps={lat:45.3210,lon:10.6590,acc:15,t:Date.now()};await evtSheet(11)}");await pg.wait_for_timeout(800)
        r=await pg.evaluate("()=>{const s=document.querySelector('#sheet.open');return{t:s.textContent,case:[...s.querySelectorAll('[data-evcasa]')].map(b=>b.dataset.evcasa),inv:!!s.querySelector('[data-evinvia]'),len:!!s.querySelector('[data-evlente]')}}")
        chk(r['case']==['me-home','b9'] and r['inv'] and r['len'],'scheda evento: case che lo coprono (non quella di Tokyo), «Invia superstite» e «Apri la Lente»')
        chk('Sei a' in r['t'] and 'per agire di persona servono' in r['t'],'lontano: dice quanto manca per agire di persona')
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-evcasa=\"b9\"]').click()");await pg.wait_for_timeout(200)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-evinvia]').click()");await pg.wait_for_timeout(900)
        chk(await pg.evaluate("()=>JSON.stringify(window.__EVDA)")=='[{"p_id":11,"p_casa":"b9"}]','Invia superstite dalla casa scelta: world_evento_azione_da(11, "b9")')
        c0=await pg.evaluate("()=>{const c=window.__mf.map.getCenter();return[c.lat,c.lng]}")
        await pg.evaluate("()=>{closeSheet();zGoUrl('/?go=mappa&evt=11')}");await pg.wait_for_timeout(2500)
        c1=await pg.evaluate("()=>{const c=window.__mf.map.getCenter();return[c.lat,c.lng]}")
        chk(c0==c1 and await pg.evaluate("()=>!!document.querySelector('#sheet.open [data-evinvia]')"),'notifica di una casa: apre il dettaglio e la mappa non si sposta')
        await pg.evaluate("()=>{closeSheet();window.__lenteEvt=[];const o=lnEvtCard;lnEvtCard=function(e){window.__lenteEvt.push(e.id);return o.apply(this,arguments)};zGoUrl('/?go=mappa&lente=1&evt=11')}");await pg.wait_for_timeout(11000)
        r=await pg.evaluate("()=>({on:typeof LENTE!=='undefined'&&LENTE.on,ev:window.__lenteEvt,sheet:!!document.querySelector('#sheet.open [data-evinvia]')})")
        chk(r['on'] and 11 in r['ev'] and not r['sheet'],'notifica «vicino a te»: si apre la Lente direttamente su quella cassa: '+str(r))
        await pg.evaluate("()=>{try{lenteClose()}catch(e){}}");await pg.wait_for_timeout(500)

        # ===== 8. bacheca: togli una / elimina vecchie
        h=await pg.evaluate("()=>socLine({id:77,kind:'evento',target:'me',info:'cassa|11',created_at:new Date().toISOString()})")
        chk('data-fdel="77"' in h,'ogni notifica per te ha 🗑️')
        await pg.evaluate("()=>{const d=document.createElement('div');d.innerHTML=socLine({id:77,kind:'evento',target:'me',info:'cassa|11',created_at:new Date().toISOString()});document.body.appendChild(d);d.querySelector('[data-fdel]').click()}");await pg.wait_for_timeout(500)
        chk(await pg.evaluate("()=>JSON.stringify(window.__FDEL)")=='[77]','🗑️ toglie quella notifica (world_feed_nascondi)')
        await pg.evaluate("()=>fdPulisci()");await pg.wait_for_timeout(300)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-fdok]').click()");await pg.wait_for_timeout(600)
        chk(await pg.evaluate("()=>JSON.stringify(window.__FPUL)")=='{"p_giorni":3,"p_tieni":20}','Elimina notifiche vecchie: periodo e numero scelti')

        print('errori pagina:',E)
        await ctx.close()
        n=sum(1 for x in ok if not x[0])
        print('PRIMA PASSATA OK' if n==0 and not E else 'FALLITE: %d'%n)
        await br.close()
asyncio.run(main())
