import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# 🔄 MOD-031 (migrazione 076): Cambio della Bottega senza limiti giornalieri. Niente quote "oggi ancora", niente
# "tetto di oggi", niente blocco per quota; più cambi di fila; commissione e massimo per singolo cambio come prima.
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
                          "S.geo={lat:45.3255,lon:10.6582,acc:10,addr:'A',src:'gps'};S.zone=await analyzeZone('A');S.answers={...SAMPLE};S.result=computeScore(S.answers,S.zone);await wMine(true);closeSheet();}")
        await pg.wait_for_timeout(1500)
        ok=[]
        def chk(c,t): ok.append((bool(c),t)); print(('ok: ' if c else 'FALLITA: ')+t)
        await pg.evaluate("()=>{__W.wallet.mattoni=50000;window.__mkRes={legno:60,cibo:45,carb:25,left:100};shopSheet(0)}");await pg.wait_for_timeout(1500)
        t=await pg.evaluate("()=>document.querySelector('#sheet.open .mktbox')?.textContent||''")
        chk(t and 'oggi ancora' not in t and 'senza limite' not in t and 'Nessun limite al giorno' in t,'Bottega: niente quote "oggi ancora", scritto "Nessun limite al giorno"')
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-cda=mattoni]').click()");await pg.wait_for_timeout(300)
        r=await pg.evaluate("()=>[...document.querySelectorAll('#sheet.open [data-ca] small')].map(x=>x.textContent)")
        chk(r and all(x.startswith('100 → ') for x in r),'Ricevi mostra quanto rende un cambio (100 → …), non una quota: '+str(r))
        await pg.evaluate("()=>document.querySelector('#sheet.open [data-ca=cibo]').click()");await pg.wait_for_timeout(300)
        await pg.fill('#sheet.open .cmbq input','2000');await pg.wait_for_timeout(300)
        r=await pg.evaluate("()=>[document.querySelector('#sheet.open .mktbox .gemprev').innerHTML,document.querySelector('#sheet.open [data-cgo]').disabled]")
        chk('933' in r[0] and 'tetto' not in r[0] and not r[1],'🧱 2.000 → 🥫 933 (più di 300) senza "tetto di oggi", pulsante attivo')
        for i in range(3):
            await pg.evaluate("()=>document.querySelector('#sheet.open [data-cgo]').click()");await pg.wait_for_timeout(900)
            await pg.fill('#sheet.open .cmbq input','2000');await pg.wait_for_timeout(300)
        r=await pg.evaluate("()=>[window.__mkRes.cibo,document.querySelector('#sheet.open [data-cgo]').disabled]")
        chk(r[0]==45+3*933 and not r[1],'tre cambi di fila nello stesso giorno: 🥫 +2.799, il pulsante resta attivo')
        await pg.fill('#sheet.open .cmbq input','5001');await pg.wait_for_timeout(300)
        tx=await pg.evaluate("()=>document.querySelector('#sheet.open .mktbox .gemprev').textContent");chk(('5.000' in tx or '5000' in tx) and 'massimo' in tx.lower(),'massimo per singolo cambio invariato (5.000): '+tx)
        chk('Nessun limite al giorno' in await pg.evaluate("()=>manualHTML()"),'regole: "Nessun limite al giorno"')
        print('ERR',E)
        bad=[t for c,t in ok if not c]
        print('MOD-031 OK' if not bad and not E else 'MOD-031 FALLITA: '+'; '.join(bad))
        await b.close()
if __name__=='__main__': asyncio.run(main())
