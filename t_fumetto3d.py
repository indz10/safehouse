import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# 🎨 Stile a fumetto del 3D (solo con ?prova=q): sito servito in locale da dist/ (servono i modelli veri e Three.js)
# - 11 categorie di zombie con stampo proprio (materiali a bande MeshToon, contorno nero, accessori sulle ossa)
# - misure vere con le ossa applicate: zombie normale 1,8 m, bruto più grande
# - vetrina 🧟 Categorie: 16 figure, ◀ ▶, 🔲 Tutti, la mappa sotto è coperta, si chiude senza resti
import asyncio,sys,subprocess,time,socket
sys.path.insert(0,D)
from playwright.async_api import async_playwright
def porta():
    s=socket.socket();s.bind(('127.0.0.1',0));p=s.getsockname()[1];s.close();return p
async def main():
    P=porta();srv=subprocess.Popen([sys.executable,'-m','http.server',str(P),'--bind','127.0.0.1','-d',D+'/dist'],stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL);time.sleep(1.5)
    ok=[]
    def chk(c,t): ok.append(bool(c));print(('ok: ' if c else 'FALLITA: ')+t)
    try:
        async with async_playwright() as p:
            b=await p.chromium.launch(args=['--use-angle=swiftshader','--enable-unsafe-swiftshader']);ctx=await b.new_context(**p.devices['iPhone 13']);pg=await ctx.new_page()
            E=[];pg.on('pageerror',lambda e:E.append(str(e)[:200]))
            async def rt(r):
                if r.request.url.startswith('http://127.0.0.1:'+str(P)): return await r.continue_()
                return await r.abort()
            await pg.route('**/*',rt);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script('window.__noHello=1')
            await pg.goto('http://127.0.0.1:%d/index.html?prova=q'%P);await pg.wait_for_timeout(1500)
            await pg.evaluate("async()=>{try{await g3Load()}catch(e){};await pqLoad();}")
            r=await pg.evaluate("""()=>{const T=['vagante','corridore','urlatrice','bruto','sputatore','operaio','soldato','dottore','clown','re','strega'];const o={};
              T.forEach(t=>{const tp=fmTpl(t);let toon=0,lin=0,acc=0;tp.scene.traverse(m=>{if(m.isMesh&&m.material&&m.material.isMeshToonMaterial)toon++;if(m.userData.linea)lin++;if(m.parent&&m.parent.isBone&&!m.isBone)acc++;});
                const g=pqZombie({id:'x',tipo:t},0);g.updateMatrixWorld(true);const bb=new THREE.Box3().setFromObject(g,true);o[t]=[toon,lin,acc,+(bb.max.y-bb.min.y).toFixed(2)];});return o}""")
            chk(all(v[0]>0 and v[1]>0 for v in r.values()),'ogni categoria a fumetto (materiali a bande e contorno): '+str({k:v[:2] for k,v in r.items()}))
            con=['urlatrice','sputatore','operaio','soldato','dottore','clown','re','strega']
            chk(all(r[k][2]>0 for k in con) and r['vagante'][2]==0,'accessori sulle ossa: '+str({k:r[k][2] for k in con}))
            chk(1.6<r['vagante'][3]<2.0 and r['bruto'][3]>r['vagante'][3]*1.15,'misure vere: vagante %s m, bruto %s m'%(r['vagante'][3],r['bruto'][3]))
            await pg.evaluate("()=>fmVetrina()");await pg.wait_for_timeout(1500)
            v=await pg.evaluate("()=>[document.querySelectorAll('.fmvnomi span').length,(document.querySelector('.fmvcap b')||{}).textContent,zCoperta()]")
            chk(v[0]==16 and v[1]=='Vagante' and v[2],'vetrina: 16 figure, prima Vagante, mappa coperta: '+str(v))
            await pg.evaluate("()=>{document.querySelector('[data-fmvn]').click();document.querySelector('[data-fmvn]').click()}");await pg.wait_for_timeout(300)
            chk(await pg.evaluate("()=>document.querySelector('.fmvcap b').textContent")=='Urlatrice','▶ due volte: Urlatrice')
            await pg.evaluate("()=>document.querySelector('[data-fmvg]').click()");await pg.wait_for_timeout(300)
            chk(await pg.evaluate("()=>document.querySelector('.fmvet').classList.contains('tutti')&&document.querySelector('[data-fmvg]').textContent.includes('Uno')"),'🔲 Tutti: griglia con i nomi')
            await pg.evaluate("()=>document.querySelector('[data-fmvx]').click()");await pg.wait_for_timeout(300)
            chk(await pg.evaluate("()=>!document.querySelector('.fmvet')&&!zCoperta()"),'chiusa senza resti, mappa non più coperta')
            chk(await pg.evaluate("()=>!FM.err&&!PQ.err"),'nessun errore dello stile: '+str(await pg.evaluate("()=>[FM.err,PQ.err]")))
            print('ERR',E);await b.close()
    finally: srv.terminate()
    print('TUTTO OK' if all(ok) and not E else 'QUALCOSA NON VA')
asyncio.run(main())
