import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# 🧑‍🤝‍🧑 SET-02b (migrazione 074): scheda Squadra con specializzazioni, salute, cure, letti, superstite salvato da
# reclutare (specializzazione + casa, conferma), compagni di prima da specializzare, scelta di chi tenere, Combattenti
# in attacco, avviso dopo un salvataggio. Con il server di prima (senza v:2) resta la scheda vecchia (t_squadra.py).
import asyncio,sys,json
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
SQ={'v':2,'forza':5,'cibo':40,'cfg':{'letti':4,'cibo_giorno':3,'recluta_ore':24},'capienza':8,'occupati':6,'senza_letto':0,'esploratori':{'n':1,'max':1},'persi':[{'nome':'Gino','motivo':'fame'}],
  'reclute':[],'compagni':[
    {'id':1,'nome':'Rita','bid':'home','spec':'difensore','salute':75,'forza':3.75,'cura':25,'in_attacco':False,'sfollato':False},
    {'id':2,'nome':'Teo','bid':'home','spec':'combattente','salute':100,'forza':5,'cura':0,'in_attacco':False,'sfollato':False},
    {'id':3,'nome':'Ugo','bid':'home','spec':'combattente','salute':90,'forza':4.5,'cura':10,'in_attacco':True,'sfollato':False},
    {'id':4,'nome':'Lia','bid':'home','spec':'esploratore','salute':100,'forza':0,'cura':0,'in_attacco':False,'sfollato':False},
    {'id':5,'nome':'Ada','bid':'w9','spec':None,'salute':100,'forza':0,'cura':0,'in_attacco':False,'sfollato':False},
    {'id':6,'nome':'Bice','bid':'w9','spec':'combattente','salute':60,'forza':3,'cura':40,'in_attacco':False,'sfollato':False}],
  'case':[{'bid':'home','vera':True,'letti':4,'dormono':4,'difesa':4},{'bid':'w9','vera':False,'letti':4,'dormono':2,'difesa':0}]}
async def main():
    async with async_playwright() as p:
        b=await p.chromium.launch();pg=await (await b.new_context(**p.devices['iPhone 13'])).new_page();E=[];pg.on('pageerror',lambda e:E.append(str(e)[:200]))
        DLG=[];pg.on('dialog',lambda d:(DLG.append(d.message),asyncio.ensure_future(d.accept())))
        await pg.route('**/*',t_terr.route);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1')
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(800)
        await pg.evaluate("async()=>{SB=__mockSB;localStorage.setItem('zsh_kit_me','1');localStorage.setItem('zsh_sup_intro','1');localStorage.setItem('zsh_mondo30','1');S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;G.tourAsked=1;G.tourDone=1;G.howSeen=1;"
                          "S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);await wMine(true);closeSheet();}")
        await pg.wait_for_timeout(1500)
        ok=[]
        def chk(c,t): ok.append((bool(c),t)); print(('ok: ' if c else 'FALLITA: ')+t)
        await pg.evaluate("async(q)=>{window.__SQ=q;await squadraSheet()}",SQ);await pg.wait_for_timeout(800)
        r=await pg.evaluate("""()=>{const s=document.querySelector('#sheet.open');return{head:s.querySelector('.sqhead').textContent,righe:[...s.querySelectorAll('.sqrow.sq2r')].map(x=>x.textContent.replace(/\\s+/g,' ')),
          cure:[...s.querySelectorAll('[data-sqcura]')].map(b=>b.dataset.sqcura+':'+b.textContent.trim()),spec:[...s.querySelectorAll('[data-sqspec]')].map(b=>b.dataset.sqspec),
          sposta:[...s.querySelectorAll('[data-sqmv]')].map(x=>x.dataset.sqmv),persi:(s.querySelector('.notice')||{}).textContent||'',barre:[...s.querySelectorAll('.sqsal')].map(x=>x.className.split(' ')[1]+':'+x.querySelector('i').style.width)}}""")
        chk('6 compagni' in r['head'] and '6/8 letti' in r['head'] and 'Mangiano 18' in r['head'] and 'Esploratori 1/1' in r['head'],'testata: compagni, letti 6/8, 🥫 18 al giorno (3 a testa), Esploratori 1/1')
        chk('Gino' in r['persi'] and 'fame' in r['persi'],'chi se n’è andato per la fame è mostrato')
        chk(any('Rita' in x and 'Difensore' in x and '+3,75' in x and '75%' in x for x in r['righe']),'Rita: Difensore, salute 75%, forza 3,75')
        chk(any('Lia' in x and 'Esploratore' in x and '+' not in x.split('Esploratore')[1][:3] for x in r['righe']),'Lia: Esploratore senza punti di attacco o difesa')
        chk(r['cure']==['1:🩹 Cura · 🥫 25','6:🩹 Cura · 🥫 40'],'🩹 Cura solo per i feriti non in missione, con il costo (🥫 1 a punto): '+str(r['cure']))
        chk(r['spec']==['5'],'🎖️ Scegli solo per chi non ha la specializzazione')
        chk('3' not in r['sposta'] and '1' in r['sposta'] and '6' not in r['sposta'],'Sposta: non per chi è in missione, solo verso case con letti liberi')
        chk('mez:75%' in r['barre'] and 'mez:60%' in r['barre'] and 'ok:100%' in r['barre'],'barre della salute colorate')
        # cura con cibo sufficiente
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-sqcura=\"1\"]').click()");await pg.wait_for_timeout(600)
        chk(await pg.evaluate("()=>JSON.stringify(window.__SQC)")=='[{"p_id":1,"p_punti":null}]','cura completa → world_squadra_cura(1)')
        # cura con poco cibo: conferma e cura parziale
        q=json.loads(json.dumps(SQ));q['cibo']=12
        await pg.evaluate("async(q)=>{window.__SQ=q;window.__SQC=[];await squadraSheet()}",q);await pg.wait_for_timeout(700)
        DLG.clear();await pg.evaluate("()=>document.querySelector('#sheet.open [data-sqcura=\"6\"]').click()");await pg.wait_for_timeout(600)
        chk(DLG and 'servono 🥫 40' in DLG[0] and await pg.evaluate("()=>JSON.stringify(window.__SQC)")=='[{"p_id":6,"p_punti":12}]','poco cibo: chiede conferma e cura di 12 punti')
        # specializzazione dei compagni di prima: Esploratore pieno disattivato, conferma definitiva
        await pg.evaluate("async(q)=>{window.__SQ=q;await squadraSheet()}",SQ);await pg.wait_for_timeout(600)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-sqspec=\"5\"]').click()");await pg.wait_for_timeout(500)
        r=await pg.evaluate("()=>({esp:document.querySelector('#sheet.open input[value=esploratore]').disabled,dif:document.querySelector('#sheet.open input[value=difensore]').disabled,back:document.querySelector('#sheet.open')?.textContent.includes('‹ Squadra')})")
        chk(r['esp'] and not r['dif'],'Esploratori pieni: la scelta Esploratore è spenta')
        DLG.clear();await pg.evaluate("()=>{document.querySelector('#sheet.open input[value=difensore]').click();document.querySelector('#sheet.open [data-sqok]').click()}");await pg.wait_for_timeout(600)
        chk(DLG and 'definitiva' in DLG[0] and await pg.evaluate("()=>JSON.stringify(window.__SQS)")=='[{"p_id":5,"p_spec":"difensore"}]','specializzazione con conferma "definitiva" → world_squadra_specializza')
        # superstite salvato da reclutare
        q=json.loads(json.dumps(SQ));q['reclute']=[{'id':77,'nome':'Zoe','scade_at':'2099-01-01T00:00:00Z'}];q['esploratori']={'n':1,'max':3}
        await pg.evaluate("async(q)=>{window.__SQ=q;await squadraSheet()}",q);await pg.wait_for_timeout(600)
        chk(await pg.evaluate("()=>!!document.querySelector('#sheet.open [data-sqrec=\"77\"]')"),'riquadro "Zoe vuole unirsi"')
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-sqrec=\"77\"]').click()");await pg.wait_for_timeout(500)
        r=await pg.evaluate("()=>({case:[...document.querySelectorAll('#sheet.open [data-sqcasa] option')].map(o=>o.value),esp:document.querySelector('#sheet.open input[value=esploratore]').disabled})")
        chk(r['case']==['w9'] and not r['esp'],'reclutamento: solo case con letti liberi, Esploratore possibile (1/3)')
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-sqok]').click()");await pg.wait_for_timeout(400)
        chk(not await pg.evaluate("()=>window.__SQR"),'senza specializzazione non parte niente')
        DLG.clear();await pg.evaluate("()=>{document.querySelector('#sheet.open input[value=esploratore]').click();document.querySelector('#sheet.open [data-sqok]').click()}");await pg.wait_for_timeout(600)
        chk(DLG and 'definitiva' in DLG[0] and await pg.evaluate("()=>JSON.stringify(window.__SQR)")=='[{"p_offerta":77,"p_bid":"w9","p_spec":"esploratore"}]','recluta con conferma → world_squadra_recluta(77, w9, esploratore)')
        # no grazie
        await pg.evaluate("async(q)=>{window.__SQ=q;window.__SQR=[];await squadraSheet()}",q);await pg.wait_for_timeout(500)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-sqrec=\"77\"]').click()");await pg.wait_for_timeout(400)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-sqno]').click()");await pg.wait_for_timeout(500)
        chk(await pg.evaluate("()=>JSON.stringify(window.__SQR)")=='[{"rifiuta":77}]','❌ No, grazie → world_squadra_rifiuta')
        # troppi compagni per i letti: scegli chi tenere
        q=json.loads(json.dumps(SQ));q['capienza']=4;q['senza_letto']=2;q['case']=[{'bid':'home','vera':True,'letti':4,'dormono':4,'difesa':4}]
        for c in q['compagni']:
            if c['bid']=='w9': c['bid']=None
        await pg.evaluate("async(q)=>{window.__SQ=q;await squadraSheet()}",q);await pg.wait_for_timeout(600)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-sqtieni]').click()");await pg.wait_for_timeout(500)
        r=await pg.evaluate("()=>({fissi:[...document.querySelectorAll('#sheet.open .sqtieni input:disabled')].map(i=>i.value),btn:document.querySelector('#sheet.open [data-sqok]').disabled})")
        chk(r['fissi']==['3'] and r['btn'],'chi tenere: chi è in missione resta per forza, Conferma spenta finché non sono 4')
        await pg.evaluate("()=>{for(const v of ['1','2','4']){const i=document.querySelector(`#sheet.open .sqtieni input[value=\"${v}\"]`);i.checked=true;i.dispatchEvent(new Event('change'))}}")
        DLG.clear();await pg.evaluate("()=>document.querySelector('#sheet.open [data-sqok]').click()");await pg.wait_for_timeout(600)
        chk(DLG and 'Ada' in DLG[0] and 'Bice' in DLG[0] and await pg.evaluate("()=>JSON.stringify(window.__SQT)")=='{"p_tieni":[1,2,3,4]}','conferma con i nomi di chi se ne va → world_squadra_tieni')
        # attacco: solo i Combattenti liberi
        await pg.evaluate("async(q)=>{closeSheet();window.__SQ=q;window.__SQP=null;await pvpSheet({user:'u3'})}",SQ);await pg.wait_for_timeout(1500)
        await pg.evaluate("()=>{for(let i=0;i<4;i++)document.querySelector('#sheet.open [data-sqp]').click()}");await pg.wait_for_timeout(700)
        r=await pg.evaluate("()=>[document.querySelector('#sheet.open .sqporta span').textContent,document.querySelector('#sheet.open [data-sqn]').textContent,document.querySelector('#sheet.open [data-sqi]').textContent]")
        chk('Combattenti' in r[0] and r[1]=='2' and '+8' in r[2],'attacco: si portano solo i 2 Combattenti liberi (Teo 5 + Bice 3): '+str(r))
        # dopo un salvataggio: si apre la scelta; senza letto, solo un avviso
        q=json.loads(json.dumps(SQ));import datetime;q['reclute']=[{'id':88,'nome':'Oscar','scade_at':(datetime.datetime.now(datetime.timezone.utc)+datetime.timedelta(hours=24)).strftime('%Y-%m-%dT%H:%M:%SZ')}]
        await pg.evaluate("async(q)=>{closeSheet();window.__SQ=q;window.__EVT=[{id:5,kind:'salva',hp:6,hp_max:6,gente:0}];await SB.rpc('world_evento_azione',{p_id:5})}",q);await pg.wait_for_timeout(1800)
        chk(await pg.evaluate("()=>(document.querySelector('#sheet.open')?.textContent||'').includes('Oscar vuole unirsi')"),'superstite salvato: si apre subito la scelta')
        q['reclute']=[]
        await pg.evaluate("async(q)=>{closeSheet();window.__SQ=q;window.__TOASTS=[];const t0=toast;toast=function(m){window.__TOASTS.push(String(m));return t0.apply(this,arguments)};await SB.rpc('world_evento_azione',{p_id:5})}",q);await pg.wait_for_timeout(1800)
        chk(await pg.evaluate("()=>window.__TOASTS.some(t=>t.includes('Non hai letti liberi'))"),'salvato senza letti: solo l’avviso')
        # riquadro nel Superstite con l'avviso
        q=json.loads(json.dumps(SQ));q['compagni'][4]['spec']=None
        await pg.evaluate("async(q)=>{closeSheet();window.__SQ=q;await sqLoad(true);sbGo('sup')}",q);await pg.wait_for_timeout(800)
        chk('da specializzare' in await pg.evaluate("()=>document.querySelector('#sheet.open [data-sbt=\"squadra\"]')?.textContent||''"),'riquadro Squadra: "1 da specializzare (gratis)"')
        print('ERR',E)
        bad=[t for c,t in ok if not c]
        print('SET-02b OK' if not bad and not E else 'SET-02b FALLITA: '+'; '.join(bad))
        await b.close()
asyncio.run(main())
