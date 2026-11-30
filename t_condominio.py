import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# CONDOMINIO CON PIÙ GIOCATORI (migrazione 013): 🏅 amministratore, avviso "non hai versato" (difese comuni solo a chi
# versa), vicini con 😈 Rompi / 🕊️ Fai pace (non chi vive nello stesso appartamento), anche dalla scheda del giocatore.
import asyncio,sys
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
async def main():
    async with async_playwright() as p:
        b=await p.chromium.launch();pg=await (await b.new_context(**p.devices['iPhone 13'])).new_page();E=[];pg.on('pageerror',lambda e:E.append(str(e)[:200]))
        await pg.route('**/*',t_terr.route);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1')
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(800)
        await pg.evaluate("async()=>{SB=__mockSB;localStorage.setItem('zsh_kit_me','1');S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;G.tourAsked=1;G.tourDone=1;G.howSeen=1;"
                          "S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);"
                          "__W.hk={kind:'condominio',unit:'A 1',kind_set:true,req:false,mem:[]};await wMine(true);closeSheet();await houseSheet(myHouses().find(x=>x.home));}")
        await pg.wait_for_timeout(4500)
        print('amministratore:',await pg.evaluate("()=>(document.querySelector('.cdadm b')||{}).textContent"))
        print('avviso non versato:',await pg.evaluate("()=>!!document.querySelector('.cdko')"))
        print('vicini:',await pg.evaluate("()=>[...document.querySelectorAll('.cdv')].map(v=>v.textContent.replace(/\\s+/g,' ').trim().slice(0,60))"))
        print('niente Rompi tra vicini:',await pg.evaluate("()=>!document.querySelector('[data-cdrompi],[data-cdpace]')"))
        await pg.evaluate("async()=>{closeSheet();CDI.t=0;await playerSheet('u9')}");await pg.wait_for_timeout(2500)
        print('scheda del vicino senza Rompi:',await pg.evaluate("()=>[!document.querySelector('#sheet.open [data-cdpr]'),!document.querySelector('#sheet.open [data-arompi]')]"))
        await pg.evaluate("async()=>{closeSheet();await playerSheet('u7')}");await pg.wait_for_timeout(2500)
        print('scheda di chi vive con me (niente Rompi):',await pg.evaluate("()=>!document.querySelector('#sheet.open [data-cdpr]')"))
        await pg.evaluate("async()=>{closeSheet();__mkCd.me=50;await houseSheet(myHouses().find(x=>x.home));}");await pg.wait_for_timeout(4500)
        print('dopo aver versato:',await pg.evaluate("()=>[!!document.querySelector('.cdok'),!document.querySelector('.cdko')]"))
        await pg.evaluate("async()=>{closeSheet();window.__QAPP={};await wSheetBase('w55',45.1,9.1)}");await pg.wait_for_timeout(1500)
        print('appartamento:',await pg.evaluate("()=>{const b=document.querySelector('#sheet.open button.btn[data-wbuy]');return [!!document.querySelector('#sheet.open .wapp'),b&&b.textContent.trim()]}"))
        print('griglia:',await pg.evaluate("()=>[document.querySelectorAll('#sheet.open .cgrid .cg').length,document.querySelectorAll('#sheet.open .cg.abita').length,document.querySelectorAll('#sheet.open .cg.comprato').length,document.querySelectorAll('#sheet.open .cg.libero').length]"))
        await pg.evaluate("()=>document.querySelector('#sheet.open .cg.libero').click()");await pg.wait_for_timeout(1500)
        print('comprato:',await pg.evaluate("()=>!!window.__QBUY"))
        await pg.evaluate("async()=>{closeSheet();window.__QAPP={status:'free',appart:false,celle:[],abitanti:0,appart_n:0,griglia:{n:15,piani:5,area:300,stima:false}};await wSheetBase('w77',45.12,9.12)}");await pg.wait_for_timeout(4500)
        print('griglia su condominio libero:',await pg.evaluate("()=>[document.querySelectorAll('#sheet.open .cg.libero').length,!!document.querySelector('#sheet.open button.btn[data-wbuy]')]"));await pg.evaluate("()=>{window.__QAPP=null}")
        # 79c: casa abitata da un altro in un condominio → griglia sotto gli abitanti; palazzo non riconosciuto → "È un condominio?"
        await pg.evaluate("async()=>{closeSheet();window.__QAPP={status:'home',residents:[{user_id:'u5',nick:'alereme',status:'home',ally:true}],appart:true,can:true};await wSheet('w88',45.13,9.13)}");await pg.wait_for_timeout(5000)
        print('griglia nella casa abitata:',await pg.evaluate("()=>[!!document.querySelector('#sheet.open .abhero'),document.querySelectorAll('#sheet.open .cg').length,!!document.querySelector('#sheet.open button[data-wbuy]')]"))
        await pg.evaluate("async()=>{closeSheet();window.__QAPP={status:'free',condo:false,appart:false,griglia:null,celle:[]};await wSheet('w99',45.14,9.14)}");await pg.wait_for_timeout(5000)
        await pg.evaluate("()=>{window.confirm=()=>true;document.querySelector('#sheet.open [data-cvsegn]').click()}");await pg.wait_for_timeout(1200)
        print('segnala condominio:',await pg.evaluate("()=>!!window.__SEGN&&window.__SEGN.p_bid"));await pg.evaluate("()=>{window.__QAPP=null}")
        # Fase 82: complessi di case (civici e casette dalla mappa, correzione di chi ci abita)
        R=await pg.evaluate("""()=>{const q=(x,y,w,h)=>[[x,y],[x+w,y],[x+w,y+h],[x,y+h]];
          const tre={v:2,main:{p:q(-4,-4,8,9),b:'house',lv:2,civ:1},near:[{p:q(4,-4,8,9),b:'house',lv:2,civ:1},{p:q(12,-4,8,9),b:'house',lv:2,civ:1},{p:q(60,60,8,8),b:'house',lv:2,civ:1}]};
          const pal={v:2,main:{p:q(-15,-10,30,20),b:'apartments',lv:5,civ:1},near:[]};
          const bif={v:2,main:{p:q(-6,-5,12,10),b:'semidetached_house',lv:2,civ:0},near:[]};
          const villa={v:2,main:{p:q(-6,-5,12,10),b:'house',lv:2,civ:1},near:[]};
          const c=cxCalc(tre,45.1,9.1);return [c&&c.n,c&&c.tipo,c&&c.membri.length,cxCalc(pal,45.1,9.1),(cxCalc(bif,45.1,9.1)||{}).n,cxCalc(villa,45.1,9.1)]}""")
        print('complesso, palazzo, bifamiliare, villa:',R)
        await pg.evaluate("""async()=>{closeSheet();window.__CXO=[];const g0=bGeom;bGeom=async()=>({v:2,main:{p:[[-4,-4],[4,-4],[4,5],[-4,5]],b:'house',lv:2,civ:1},near:[{p:[[4,-4],[12,-4],[12,5],[4,5]],b:'house',lv:2,civ:1}]});
          window.__QAPP={status:'free',condo:true,appart:false,griglia:{n:2,tipo:'complesso',fonte:'mappa',stima:false},celle:[],abitanti:0,appart_n:0};await wSheet('w66',45.13,9.13);bGeom=g0}""");await pg.wait_for_timeout(5000)
        print('conto mandato al server:',await pg.evaluate("()=>(window.__CXO||[]).map(x=>[x.p_n,x.p_tipo,x.p_membri.length])"))
        print('griglia del complesso:',await pg.evaluate("()=>[(document.querySelector('#sheet.open .wapp b')||{}).textContent,(document.querySelector('#sheet.open button[data-wbuy]')||{}).textContent]"));await pg.evaluate("()=>{window.__QAPP=null}")
        await pg.evaluate("async()=>{closeSheet();await houseSheet(myHouses().find(x=>x.home));}");await pg.wait_for_timeout(9000)
        await pg.evaluate("()=>{const b=document.querySelector('#sheet.open .cxbox [data-cxp]');b.click();document.querySelector('#sheet.open .cxbox [data-cxs]').click()}");await pg.wait_for_timeout(800)
        print('chi ci abita corregge:',await pg.evaluate("()=>[!!document.querySelector('#sheet.open .cxbox'),window.__CXU&&window.__CXU.n,window.__CXU&&window.__CXU.fonte]"))
        # 82b: forma presa subito dalla mappa e prezzo secondo la grandezza
        await pg.evaluate("""async()=>{closeSheet();window.__SPUT=[];const o=SB.rpc;SB.rpc=async function(n,a){if(n==='world_shape_put')window.__SPUT.push(a);return o.apply(this,arguments)};
          const f={geometry:{type:'Polygon',coordinates:[[[9.2,45.2],[9.2004,45.2],[9.2004,45.2003],[9.2,45.2003],[9.2,45.2]]]},properties:{render_height:12}};
          const g=wFromTile([f],45.20015,9.2002);window.__QAPP={status:'free',condo:false,appart:false,molt:2.4,price:480,can:true};await wSheet(g.bid,g.lat,g.lon);SB.rpc=o}""");await pg.wait_for_timeout(5000)
        print('forma dalla mappa e prezzo grande:',await pg.evaluate("()=>[(window.__SPUT.find(x=>x.p_val&&x.p_val.tile)||{p_val:{main:{}}}).p_val.main.lv,(document.querySelector('#sheet.open .cxmolt')||{}).textContent]"));await pg.evaluate("()=>{window.__QAPP=null}")
        await pg.evaluate("()=>{closeSheet();go('valuta');S.step=2;S.chapter=CHAPTERS.findIndex(c=>c.id==='str');S.answers.tipo='apt_12';renderValuta();vDomande()}");await pg.wait_for_timeout(1200)
        print('campo interno nella valutazione:',await pg.evaluate("()=>!!document.querySelector('#vv .cvbox #cvU')"))
        await pg.fill('#cvU','B 7');await pg.evaluate("async()=>{localStorage.removeItem('zsh_cv_'+S.user.id);__W.hk={kind:'casa',kind_set:false};await cvSync()}")
        print('condominio salvato dalla valutazione:',await pg.evaluate("()=>[__W.hk.kind,__W.hk.unit]"))
        print('ERR',E);await b.close()
asyncio.run(main())
