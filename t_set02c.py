import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# 🎒 SET-02c (migrazione 075): chi parte in spedizione (superstite o Esploratore), stato delle unità, cura di un
# Esploratore ferito dalla scelta, Radio che accorcia la durata, "Tutti fuori", chi è in viaggio, Esploratore in
# spedizione nella scheda della squadra. Senza Esploratori (o col server di prima) si parte come prima.
import asyncio,sys,json,datetime
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
def fra(m): return (datetime.datetime.now(datetime.timezone.utc)+datetime.timedelta(minutes=m)).strftime('%Y-%m-%dT%H:%M:%SZ')
UN=[{'tipo':'io','nome':'Ale','libero':True,'end_at':None},
    {'tipo':'compagno','id':11,'nome':'Lia','bid':'home','vera':True,'salute':100,'cura':0,'stato':'libero','end_at':None,'lat':45.3255,'lon':10.6582},
    {'tipo':'compagno','id':12,'nome':'Teo','bid':'home','salute':75,'cura':25,'stato':'ferito','end_at':None,'lat':45.3255,'lon':10.6582},
    {'tipo':'compagno','id':13,'nome':'Ugo','bid':'home','salute':100,'cura':0,'stato':'in_sped','end_at':fra(30),'lat':45.3255,'lon':10.6582}]
async def main():
    async with async_playwright() as p:
        b=await p.chromium.launch();pg=await (await b.new_context(**p.devices['iPhone 13'])).new_page();E=[];pg.on('pageerror',lambda e:E.append(str(e)[:200]))
        pg.on('dialog',lambda d:asyncio.ensure_future(d.accept()))
        await pg.route('**/*',t_terr.route);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1')
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(800)
        await pg.evaluate("async()=>{SB=__mockSB;localStorage.setItem('zsh_kit_me','1');localStorage.setItem('zsh_sup_intro','1');localStorage.setItem('zsh_mondo30','1');S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;G.tourAsked=1;G.tourDone=1;G.howSeen=1;"
                          "S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);await wMine(true);closeSheet();}")
        await pg.wait_for_timeout(1500)
        await pg.evaluate("()=>{W.m.home=Object.assign({},W.m.home||{},{lat:45.3255,lon:10.6582,building_id:'home',status:'home'});W.m.houses=[]}")
        ok=[]
        def chk(c,t): ok.append((bool(c),t)); print(('ok: ' if c else 'FALLITA: ')+t)
        # senza Esploratori: si parte come prima, senza scelta
        await pg.evaluate("async()=>{window.__UNITA=[{tipo:'io',nome:'Ale',libero:true}];await supLoad(true);window.__R0=null;SB.rpc('world_sped_parti',{p_kind:'legno',p_nome:'Bosco',p_lat:45.33,p_lon:10.66}).then(r=>window.__R0=r)}")
        await pg.wait_for_timeout(1000)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-sp2go]').click()")
        await pg.wait_for_timeout(500)
        chk(await pg.evaluate("()=>!!(window.__R0&&window.__R0.data&&window.__R0.data.ok)&&JSON.stringify(window.__SPD).includes('\"p_compagno\":null,\"p_casa\":\"home\"')"),'senza Esploratori: scheda con il solo superstite, parte dalla casa scelta (p_casa)')
        # con Esploratori: scelta di chi parte
        await pg.evaluate("async(u)=>{window.__SUP.sp=[];window.__UNITA=u;window.__SUP.equip={radio:3};await supLoad(true);window.__R1=null;SB.rpc('world_sped_parti',{p_kind:'cibo',p_nome:'Orto',p_lat:45.33,p_lon:10.66}).then(r=>window.__R1=r)}",UN)
        await pg.wait_for_timeout(1200)
        r=await pg.evaluate("""()=>{const s=document.querySelector('#sheet.open');return{t:s&&s.textContent,righe:[...s.querySelectorAll('.sp2u')].map(x=>x.className+'|'+x.textContent.replace(/\\s+/g,' ')),
          go:[...s.querySelectorAll('[data-sp2go]')].map(b=>b.dataset.sp2go),cura:[...s.querySelectorAll('[data-sp2cura]')].map(b=>b.textContent.trim())}}""")
        chk(r['t'] and 'Chi parte?' in r['t'] and len(r['righe'])==4,'si apre "Chi parte?" con le 4 unità')
        chk('Il tuo superstite' in r['righe'][0] and 'pronto' in r['righe'][0],'il superstite principale: pronto')
        chk('Lia' in r['righe'][1] and 'Esploratore' in r['righe'][1] and 'dorme qui' in r['righe'][1] and '100%' in r['righe'][1],'Lia: Esploratore, casa dove dorme, salute 100%: '+r['righe'][1])
        chk('Teo' in r['righe'][2] and 'ferito' in r['righe'][2] and '75%' in r['righe'][2] and r['cura']==['🩹 Cura · 🥫 25'],'Teo ferito: niente Parte, 🩹 Cura con il costo')
        chk('Ugo' in r['righe'][3] and 'in spedizione' in r['righe'][3] and 'torna fra' in r['righe'][3],'Ugo: in spedizione, torna fra …')
        chk(r['go']==['0','1'],'Parte solo per chi è libero')
        chk('Radio livello 3' in r['t'] and '−15%' in r['t'],'Radio 3: durata −15% scritta')
        # cura dalla scelta
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-sp2cura]').click()");await pg.wait_for_timeout(700)
        chk(await pg.evaluate("()=>JSON.stringify((window.__SQC||[]).slice(-1))")=='[{"p_id":12,"p_punti":null}]','🩹 Cura dalla scelta → world_squadra_cura(Teo)')
        # parte Lia
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-sp2go=\"1\"]').click()");await pg.wait_for_timeout(700)
        chk((await pg.evaluate("()=>JSON.stringify(window.__SPD)")).find('"p_compagno":11,"p_casa":"home"')>0 and await pg.evaluate("()=>window.__R1&&window.__R1.data&&window.__R1.data.ok"),'Parte Lia → world_sped_parti_da(…, 11, casa) e il risultato torna a chi aveva chiesto')
        # chiudere la scelta = annullata
        await pg.evaluate("async()=>{window.__R2=null;SB.rpc('world_sped_parti',{p_kind:'cibo',p_nome:'Altro',p_lat:45.331,p_lon:10.661}).then(r=>window.__R2=r)}");await pg.wait_for_timeout(1000)
        await pg.evaluate("()=>closeSheet()");await pg.wait_for_timeout(900)
        chk(await pg.evaluate("()=>window.__R2&&window.__R2.data&&!window.__R2.data.ok&&window.__R2.data.msg.includes('annullata')"),'chiudere la scelta annulla la partenza')
        # Radio: durata accorciata nei conti dell'app
        r=await pg.evaluate("async()=>{window.__SUP.equip={radio:0};await supLoad(true);const a=supCalc(2).min;window.__SUP.equip={radio:3};await supLoad(true);const b=supCalc(2).min;return[a,b]}")
        chk(r[1]==round(r[0]*0.85) if False else r[1]==int(r[0]*0.85+0.5),'supCalc: Radio 3 = durata −15% ('+str(r)+')')
        chk('−5% di durata' in await pg.evaluate("()=>SUP_EQ.find(x=>x[0]==='radio')[3]"),'Radio: "−5% di durata delle spedizioni per livello" (niente più spedizioni in più)')
        # scheda Spedizioni: tutti fuori, chi è in viaggio
        u2=json.loads(json.dumps(UN));u2[0]['libero']=False;u2[1]['stato']='in_sped'
        await pg.evaluate("async(u)=>{window.__UNITA=u;window.__SUP.sp=[{id:7,kind:'legno',nome:'Bosco',lat:45.33,lon:10.66,km:0.6,start_at:new Date(Date.now()-60e3).toISOString(),end_at:new Date(Date.now()+20*60e3).toISOString(),rischio:10,stato:'via',chi:'Lia',unita:'compagno'}];SUP.t=0;await supSheet('sped')}",u2)
        await pg.wait_for_timeout(2500)
        r=await pg.evaluate("()=>({head:document.querySelector('#sheet.open .supsthead')?.textContent||'',run:document.querySelector('#sheet.open .suprun')?.textContent||'',btn:[...document.querySelectorAll('#sheet.open [data-spgo]')].map(b=>b.textContent.trim()).slice(0,2)})")
        chk('3/4 fuori' in r['head'] and '📻 −15%' in r['head'],'scheda Spedizioni: "3/4 fuori" e "📻 −15% di durata": '+r['head'])
        chk('Lia' in r['run'],'in viaggio: si vede chi è partito (Lia)')
        chk(all(x=='Tutti fuori' for x in r['btn']) and r['btn'],'nessuno libero: "Tutti fuori" ('+str(r['btn'])+')')
        # squadra: Esploratore in spedizione
        q={'v':2,'forza':5,'cibo':40,'cfg':{'letti':4,'cibo_giorno':3},'capienza':4,'occupati':1,'senza_letto':0,'esploratori':{'n':1,'max':1},'persi':[],'reclute':[],
           'compagni':[{'id':11,'nome':'Lia','bid':'home','spec':'esploratore','salute':90,'forza':0,'cura':10,'in_attacco':False,'in_sped':True,'sfollato':False}],
           'case':[{'bid':'home','vera':True,'letti':4,'dormono':1,'difesa':0}]}
        await pg.evaluate("async(q)=>{closeSheet();window.__SQ=q;await squadraSheet()}",q);await pg.wait_for_timeout(800)
        r=await pg.evaluate("()=>({t:document.querySelector('#sheet.open .sq2r')?.textContent||'',cura:!!document.querySelector('#sheet.open [data-sqcura]'),mv:!!document.querySelector('#sheet.open [data-sqmv]')})")
        chk('in spedizione' in r['t'] and not r['cura'] and not r['mv'],'squadra: Lia in spedizione, niente Cura né Sposta finché è fuori')
        print('ERR',E)
        bad=[t for c,t in ok if not c]
        print('SET-02c OK' if not bad and not E else 'SET-02c FALLITA: '+'; '.join(bad))
        await b.close()
if __name__=='__main__': asyncio.run(main())
