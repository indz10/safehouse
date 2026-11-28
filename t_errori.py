import os;D=os.path.dirname(os.path.abspath(__file__))  # cartella del repository
# 🐞 RACCOGLITORE DEGLI ERRORI (Fase 76, migrazione 060): un errore e una promessa rifiutata arrivano a world_errore
# con pagina, versione e punto del codice; lo stesso errore una volta sola; niente rumore (ResizeObserver).
import asyncio,sys
sys.path.insert(0,D)
from playwright.async_api import async_playwright
import t_terr
async def main():
    async with async_playwright() as p:
        b=await p.chromium.launch();pg=await (await b.new_context(**p.devices['iPhone 13'])).new_page();E=[];pg.on('pageerror',lambda e:E.append(str(e)[:200]))
        await pg.route('**/*',t_terr.route);await pg.add_init_script(path=D+'/sb_mock.js');await pg.add_init_script(path=D+'/ml_stub.js');await pg.add_init_script('window.__noHello=1;window.__errProva=1')
        await pg.goto('file://'+D+'/app.html');await pg.wait_for_timeout(1500)
        await pg.evaluate("""()=>{SB=__mockSB;window.__ERRS=[];const lancia=m=>{let er;try{if(m)throw new Error(m);null.x}catch(e){er=e}window.dispatchEvent(new ErrorEvent('error',{message:er.message,error:er}))};
          lancia();lancia();lancia('ResizeObserver loop limit exceeded');Promise.reject(new Error('rifiutata'))}""")
        await pg.wait_for_timeout(1500);await pg.evaluate("()=>errInvia()");await pg.wait_for_timeout(500)
        R=await pg.evaluate("()=>(window.__ERRS||[]).map(x=>[x.p_msg.slice(0,40),x.p_dove,x.p_pagina,!!x.p_ver&&x.p_ver!=='__BUILD__'])")
        print('errori mandati:',R)
        print('una volta sola e senza rumore:',len(R)==2)
        print('ERR',[e for e in E if 'provaRotta' not in e and 'null' not in e and 'rifiutata' not in e and 'ResizeObserver' not in e]);await b.close()
asyncio.run(main())
