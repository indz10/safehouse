import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# ⚡ FLUIDITÀ: niente giro infinito di chiamate al server da fermi (prima 12 al secondo), ridisegni della mappa
# chiesti dalle animazioni al massimo 25 al secondo e fermi quando la mappa è coperta (arena, Lente, Gioco, scheda),
# poi ripartono da soli; il Gioco non si ridisegna sotto l'arena.
# Arena: il resto dell'app nascosto e fermo, compiti dell'orologio in pausa durante lo scontro, tela a 1 pixel per punto,
# contatore dei fotogrammi con ?fps=1 (zsh_fps).
import asyncio,sys
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
async def main():
    async with async_playwright() as p:
        b=await p.chromium.launch();ctx=await b.new_context(**p.devices['iPhone 13']);pg=await ctx.new_page()
        E=[];pg.on('pageerror',lambda e:E.append(str(e)[:160]))
        await pg.route('**/*',t_terr.route);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1;window.__arnVeloce=1')
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(800)
        await pg.evaluate("async()=>{SB=__mockSB;localStorage.setItem('zsh_kit_me','1');localStorage.setItem('zsh_sup_intro','1');localStorage.setItem('zsh_mondo30','1');S.user={id:'me',nick:'ale'};S.pubOk=true;zSyncProfile.asked=1;G.tourAsked=1;G.tourDone=1;G.howSeen=1;"
                          "S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);"
                          "await wMine(true);closeSheet();await resLoad(true);await supLoad(true);go('mappa');}")
        await pg.wait_for_timeout(4000)
        # 1) un'azione fa ricaricare i contatori UNA volta, poi silenzio
        await pg.evaluate("()=>{window.__N={};const r=SB.rpc;SB.rpc=function(n){__N[n]=(__N[n]||0)+1;return r.apply(this,arguments)};p1Aggiorna();}")
        await pg.wait_for_timeout(12000)
        n=await pg.evaluate("()=>__N")
        tot=sum(n.values());print('chiamate al server in 12 s dopo un\'azione:',tot,'| giro infinito:',tot>40, '| ricariche dei contatori:',n.get('world_missioni',0))
        # 2) ridisegni: al massimo 25 al secondo, fermi sotto l'arena, poi ripartono
        r=await pg.evaluate("""async()=>{const m={n:0,triggerRepaint(){this.n++},getCanvas(){return document.body}};
          const t0=performance.now();while(performance.now()-t0<1000){zRipeti(m);await new Promise(r=>setTimeout(r,5));}const libero=m.n;
          ARN.g={finto:1};m.n=0;const t1=performance.now();while(performance.now()-t1<1000){zRipeti(m);await new Promise(r=>setTimeout(r,5));}const arena=m.n;const coperta=zCoperta();
          ARN.g=null;await new Promise(r=>setTimeout(r,2800));return [libero,arena,coperta,m.n]}""")
        print('ridisegni in 1 s: libera',r[0],'(max 26) | sotto l\'arena',r[1],'| coperta',r[2],'| ripartiti dopo',r[3]>0)
        r=await pg.evaluate("""async()=>{openSheet('<p>x</p>');await new Promise(r=>setTimeout(r,300));const a=zCoperta();closeSheet();await new Promise(r=>setTimeout(r,500));return [a,zCoperta()]}""")
        print('con una scheda aperta coperta:',r[0],'| chiusa:',r[1])
        # 3) arena: resto dell'app nascosto, orologio in pausa durante lo scontro, contatore dei fotogrammi
        await pg.evaluate("()=>{localStorage.setItem('zsh_fps','1');const z=[...document.querySelectorAll('.lm-zm:not(.cassa)')][0];z.click();}");await pg.wait_for_timeout(1200)
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-arnp]').click()");await pg.wait_for_timeout(1500)
        await pg.evaluate("()=>{const b=document.querySelector('#arena [data-arnrotok]');b&&b.click()}");await pg.set_viewport_size({'width':844,'height':390});await pg.wait_for_timeout(800)
        await pg.evaluate("()=>{window.__ZN=0;for(const t of ZCLOCK.t){if(t.__w)continue;const f=t.fn;t.__w=1;t.fn=function(){__ZN++;return f.apply(this,arguments)}}}")
        await pg.wait_for_timeout(2500)
        r=await pg.evaluate("""()=>{const c=document.querySelector('#arena canvas'),R=c.getBoundingClientRect();return {arnon:document.body.classList.contains('arnon'),app:getComputedStyle(document.getElementById('app')).visibility,
          arena:getComputedStyle(document.getElementById('arena')).visibility,tela:[c.width,Math.round(R.width)],compiti:__ZN,fps:(document.querySelector('#arena [data-arnfps]')||{}).textContent||'',
          tempo:+(document.querySelector('#arena [data-arntime]')||{}).textContent,lotta:!!(ARN.g&&ARN.g.via&&!ARN.g.fine)}}""")
        print('arena: resto nascosto',r['arnon'] and r['app']=='hidden','| arena visibile',r['arena']=='visible','| tela 1:1',abs(r['tela'][0]-r['tela'][1])<=1,r['tela'],
              '| compiti dell\'orologio durante lo scontro:',r['compiti'],'| contatore',('fps' in r['fps']),'| timer che scende',0<r['tempo']<90,'| in lotta',r['lotta'])
        await pg.evaluate("()=>arnChiudi()");await pg.evaluate("()=>{__ZN=0}");await pg.wait_for_timeout(3000)
        r=await pg.evaluate("()=>[document.body.classList.contains('arnon'),getComputedStyle(document.getElementById('app')).visibility,__ZN]")
        print('dopo l\'arena: resto visibile',(not r[0]) and r[1]=='visible','| compiti ripartiti',r[2]>0)
        print('ERR',E);await b.close()
asyncio.run(main())
