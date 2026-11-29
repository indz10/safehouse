<script>
/* ===== Fase 78 — NAVIGAZIONE, PULSANTI, ZOMBIE DA DOVE SEI (nessun SQL) =====
   1) "‹ Indietro" ovunque: openSheet avvolta tiene una pila delle schede (F78.pila). Se si apre una scheda nuova
      mentre un'altra è aperta (o appena chiusa per aprirla), compare "‹ <scheda di prima>" che la riapre com'era.
      Gioco, Assedio e Lente aperti da una scheda, quando si chiudono riaprono quella scheda (f78Ovl).
   2) Pulsanti: un tocco seguito da una chiamata al server mette il pulsante in attesa (.f78busy: spento con la
      rotellina) finché il server non risponde; tocchi ripetuti nel frattempo vengono ignorati.
   3) Zombie da dove sei: con la posizione già permessa l'app segue il GPS (F78.gps, watchPosition) e zmPos lo usa
      (prima: indirizzo della valutazione); la Lente e il Gioco restano come prima. Avviso .f78zm "🧟 … a N m da te ·
      📷 Apri la Lente" una volta per zombie (zsh_zmav, si azzera ogni giorno); in "Zombie qui intorno" la riga
      .f78stato dice da dove guardiamo (GPS, casa) o che la posizione non c'è / sta caricando. */
const F78={pila:[],cur:null,chiusa:null,ovl:null,btn:null,bt:0,gps:null,watch:null};
/* ---------- 1) Indietro ---------- */
const _openSheet78=openSheet;
openSheet=function(title){const args=[...arguments];const aperta=document.querySelector('#sheet.open');
  if(!F78.ripristino){const prima=aperta?F78.cur:(F78.chiusa&&Date.now()-F78.chiusa.t<500?F78.chiusa.s:null);
    if(prima&&prima.title!==title&&!window.SHEET_BACK){F78.pila.push(prima);if(F78.pila.length>8)F78.pila.shift();}
    else if(!prima&&!aperta)F78.pila=[];
    if(!window.SHEET_BACK&&F78.pila.length&&prima&&prima.title!==title){const p=F78.pila[F78.pila.length-1];
      window.SHEET_BACK={t:'‹ '+String(p.title||'Indietro').replace(/^[^\wÀ-ÿ‹]+/u,'').slice(0,28),fn:f78Torna};}}
  F78.ripristino=false;F78.cur={title,args};F78.chiusa=null;return _openSheet78.apply(this,args);};
function f78Torna(){const p=F78.pila.pop();if(!p)return closeSheet();F78.ripristino=true;
  if(F78.pila.length){const q=F78.pila[F78.pila.length-1];window.SHEET_BACK={t:'‹ '+String(q.title||'Indietro').replace(/^[^\wÀ-ÿ‹]+/u,'').slice(0,28),fn:f78Torna};}
  openSheet.apply(window,p.args);}
const _closeSheet78=closeSheet;
closeSheet=function(){if(F78.cur&&document.querySelector('#sheet.open'))F78.chiusa={s:F78.cur,t:Date.now()};
  const r=_closeSheet78.apply(this,arguments);F78.cur=null;setTimeout(()=>{if(!document.querySelector('#sheet.open')&&!(F78.chiusa&&Date.now()-F78.chiusa.t<500))F78.pila=[];},600);return r;};
/* Gioco, Assedio, Lente aperti da una scheda: alla chiusura si torna lì */
function f78Ovl(){return document.querySelector('#sheet.open')&&F78.cur?{s:F78.cur,pila:F78.pila.slice()}:(F78.chiusa&&Date.now()-F78.chiusa.t<500?{s:F78.chiusa.s,pila:F78.pila.slice()}:null);}
function f78Rientra(){const o=F78.ovl;F78.ovl=null;if(!o||document.querySelector('#sheet.open'))return;setTimeout(()=>{if(document.querySelector('#sheet.open,#gmap,#lente,#assedio,#arena')||(typeof LENTE!=='undefined'&&LENTE.on))return;F78.pila=o.pila;F78.ripristino=true;
  if(o.pila.length){const q=o.pila[o.pila.length-1];window.SHEET_BACK={t:'‹ '+String(q.title||'Indietro').replace(/^[^\wÀ-ÿ‹]+/u,'').slice(0,28),fn:f78Torna};}openSheet.apply(window,o.s.args);},250);}
[['gmOpen','gmClose'],['assOpen','assClose'],['lenteOpen','lenteClose']].forEach(([a,c])=>{try{const A=window[a],C=window[c];if(typeof A!=='function'||typeof C!=='function')return;
  window[a]=function(){F78.ovl=f78Ovl();return A.apply(this,arguments);};
  window[c]=function(){const r=C.apply(this,arguments);try{f78Rientra();}catch(e){}return r;};}catch(e){}});
/* ---------- 2) pulsanti in attesa ---------- */
document.addEventListener('click',e=>{const b=e.target.closest&&e.target.closest('button');if(!b)return;
  if(b.classList.contains('f78busy')){e.preventDefault();e.stopImmediatePropagation();return;}F78.btn=b;F78.bt=Date.now();},true);
zEvery(()=>{try{if(typeof SB==='undefined'||!SB||SB.__f78||!SB.rpc)return;const o=SB.rpc.bind(SB);
  SB.rpc=function(){const b=F78.btn&&Date.now()-F78.bt<400&&F78.btn.isConnected?F78.btn:null;if(b){b._f78=(b._f78||0)+1;b.classList.add('f78busy');b.setAttribute('aria-busy','true');}
    const fine=()=>{if(b&&--b._f78<=0){b.classList.remove('f78busy');b.removeAttribute('aria-busy');}};
    let p;try{p=o.apply(SB,arguments);}catch(e){fine();throw e;}return Promise.resolve(p).finally(fine);};SB.__f78=1;}catch(e){}},500,'pulsanti-attesa');
/* ---------- 3) zombie da dove sei ---------- */
async function f78GpsAvvia(){if(F78.watch!=null||!navigator.geolocation)return;
  try{if(!navigator.permissions||!navigator.permissions.query)return;const s=await navigator.permissions.query({name:'geolocation'});if(s.state!=='granted')return;}catch(e){return;}
  try{F78.watch=navigator.geolocation.watchPosition(p=>{F78.gps={lat:p.coords.latitude,lon:p.coords.longitude,acc:p.coords.accuracy,t:Date.now()};},()=>{},{enableHighAccuracy:false,maximumAge:60000,timeout:20000});}catch(e){}}
function f78Gps(){return F78.gps&&Date.now()-F78.gps.t<5*60*1000&&(F78.gps.acc||0)<200?F78.gps:null;}
const _zmPos78=zmPos;zmPos=function(){const g=f78Gps();if(g&&!(typeof GM!=='undefined'&&GM.on)&&!(typeof LENTE!=='undefined'&&LENTE.on&&LENTE.pos))return{lat:g.lat,lon:g.lon};return _zmPos78.apply(this,arguments);};
function f78Avviso(){try{if(!S.user||document.hidden||document.querySelector('#sheet.open,#gmap,#arena,#assedio,.f78zm')||(typeof LENTE!=='undefined'&&LENTE.on))return;
  const g=f78Gps();if(!g||typeof ZM==='undefined'||!ZM.L)return;const oggi=new Date().toDateString();let V={};try{V=JSON.parse(localStorage.getItem('zsh_zmav')||'{}');}catch(e){}if(V.d!==oggi)V={d:oggi,v:[]};
  const z=ZM.L.filter(z=>!z.preso&&z.k==='zombie').map(z=>({z,d:trM(g.lat,g.lon,z.lat,z.lon),k:z.id||(z.lat.toFixed(5)+','+z.lon.toFixed(5))})).filter(x=>x.d<=150&&!V.v.includes(x.k)).sort((a,b)=>a.d-b.d)[0];if(!z)return;
  V.v.push(z.k);V.v=V.v.slice(-60);try{localStorage.setItem('zsh_zmav',JSON.stringify(V));}catch(e){}
  const nome=(typeof ZM_N!=='undefined'&&ZM_N[z.z.tipo])||'Uno zombie',ic=(typeof ZM_T!=='undefined'&&(ZM_T[z.z.tipo]||[])[0])||'🧟';
  document.body.insertAdjacentHTML('beforeend',`<div class="f78zm" role="status"><span>${ic}</span><b>${esc(nome)} a ${Math.round(z.d)} m da te</b><button class="btn small" data-f78l>📷 Apri la Lente</button><button class="f78x" data-f78x aria-label="Chiudi">✕</button></div>`);
  const el=document.querySelector('.f78zm');el.querySelector('[data-f78l]').onclick=()=>{el.remove();lenteOpen();};el.querySelector('[data-f78x]').onclick=()=>el.remove();setTimeout(()=>{if(el.isConnected)el.remove();},20000);}catch(e){}}
zEvery(()=>{try{if(!S.user)return;f78GpsAvvia();if(f78Gps()){zmLoad();f78Avviso();}}catch(e){}},15000,'zombie-gps');
const _zmRadar78=zmRadarSheet;zmRadarSheet=function(){const r=_zmRadar78.apply(this,arguments);try{const c=document.querySelector('#sheet.open .zmlistsheet')||document.querySelector('.zmlist');
  if(c&&!c.querySelector('.f78stato')){const g=f78Gps(),p=zmPos();const t=!p?'📍 Posizione non disponibile: attiva la posizione o apri la 📷 Lente':
    (Date.now()-(ZM.t||0)<3000&&!(ZM.L||[]).length)?'⏳ Cerco gli zombie qui intorno…':g?'📍 Intorno a dove sei adesso (GPS)':(typeof GM!=='undefined'&&GM.on)?'🎮 Intorno al tuo superstite':'🏠 Intorno a casa tua · attiva la posizione per vedere quelli dove sei';
    c.insertAdjacentHTML('afterbegin',`<small class="f78stato">${t}</small>`);}}catch(e){}return r;};
</script>
