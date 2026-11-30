<script>
/* ===== Fase 79 — 🏢 CONDOMINIO A GRIGLIA (migrazione 062) =====
   Nella scheda di un condominio (wSheetBase di p21 → wAppHTML, qui riscritta) il palazzo è una griglia di appartamenti
   da 100 m² (q.griglia.n = superficie × piani ÷ 100, dal server): 🏠 abitati (nome solo se lo puoi vedere), 🔑 comprati,
   ❤️ i tuoi, ➕ liberi (tocco = "🏢 Compra un appartamento"). Se il server non conosce ancora la forma del palazzo
   (griglia.stima) la chiede a OpenStreetMap (bGeom) e la salva per tutti: dalla volta dopo il numero è quello vero.
   I vicini di condominio non sono più alleati per forza: solo chi vive nella stessa casa. */
wAppHTML=function(q){const g=q.griglia||{n:q.appart_max||6,piani:3,area:0,stima:true};const C=(q.celle||[]).slice();
  const n=Math.max(g.n||0,C.length);const celle=[];for(let i=0;i<n;i++){const c=C[i];
    if(!c)celle.push(`<button type="button" class="cg libero" ${(q.appart||q.status==='free'||q.status==='npc')&&q.can?'data-cgbuy':'disabled'} aria-label="Appartamento libero"><span>➕</span><small>libero</small></button>`);
    else celle.push(`<div class="cg ${c.mio?'mio':c.t}"><span>${c.mio?'❤️':c.t==='abita'?'🏠':'🔑'}</span><small>${c.mio?'tuo':c.nick?'@'+esc(c.nick):c.t==='abita'?'abitato':'comprato'}</small></div>`);}
  const liberi=Math.max(0,n-C.length);
  /* 82: tipo di edificio e da dove viene il numero */
  const tp=g.tipo||'condominio',un=tp==='condominio'?'appartament':'cas',U=k=>un+(un==='cas'?(k===1?'a':'e'):(k===1?'o':'i'));
  const tit={complesso:'🏘️ Complesso',villette:'🏘️ Villette a schiera',bifamiliare:'🏘️ Bifamiliare'}[tp]||'🏢 Condominio';
  const da=g.fonte==='mappa'?(tp==='complesso'?'Case contate dalla mappa: civici e casette dello stesso complesso. ':'Contate dalla mappa (civici e ingressi). '):g.fonte==='abitante'?'Numero detto da chi ci abita. ':null;
  return`<div class="wapp"><b>${tit} · ${n} ${U(n)}</b><small>${da!=null?da:g.stima?'Misura stimata: la forma del palazzo arriva dalla mappa la prossima volta. ':`${g.area} m² × ${g.piani} piani ÷ ${tp==='villette'?120:100} m² (stima: chi ci abita può correggerla). `}${q.abitanti||0} abitati · ${q.appart_n||0} comprati · ${liberi} liberi</small>
    <div class="cgrid">${celle.join('')}</div></div>
    ${q.appart_mio?'<p style="font-weight:400">Qui hai già un appartamento.</p>':(q.appart||q.status==='free'||q.status==='npc')?`<div class="wbuy"><div><b>Prezzo</b><span>🧱 ${wNum(q.price)}</span></div><div><b>I tuoi Mattoni</b><span>🧱 ${wNum(q.mattoni)}</span></div><div><b>Case</b><span>${q.owned}/${q.max}</span></div></div>
    ${q.can?`<button class="btn wide" data-wbuy>${tp==='condominio'?'🏢':'🏘️'} Compra 1 ${U(1)} su ${n} · 🧱 ${wNum(q.price)}</button><p class="muted" style="font-size:12px;margin:4px 0 0">Compri solo ${un==='cas'?'una casa':'un appartamento'}: le altre restano a chi ci abita o a chi le compra.</p>`:`<p class="notice">${esc(q.why)}</p>`}`:''}
    <p class="muted" style="font-size:12.5px;margin-top:8px">Ogni appartamento si gioca come una villetta: difese, livello e attacchi sono suoi. I vicini non sono alleati per forza: si possono attaccare.</p>`;};
/* la forma del palazzo, se manca, arriva da OpenStreetMap e resta salvata per tutti */
/* 79b: la prima volta aspetta fino a 3,5 s la forma (così il server sa subito che è un condominio e quanti appartamenti ha) */
const _wSheetBase79=wSheetBase;wSheetBase=async function(bid,lat,lon){try{if(S.user&&lat!=null&&typeof bGeom==='function'){openSheet('🌍 Edificio del mondo','<p><span class="spin"></span> Controllo l’edificio…</p>',()=>{});const g=bGeom(lat,lon).catch(()=>null);await Promise.race([g,new Promise(r=>setTimeout(r,3500))]);}}catch(e){}return _wSheetBase79.apply(this,arguments);};
/* una casella libera fa come il pulsante "🏢 Compra un appartamento" (il solo legato da p21) */
document.addEventListener('click',e=>{const c=e.target.closest&&e.target.closest('#sheet.open [data-cgbuy]');if(!c)return;e.stopPropagation();const b=document.querySelector('#sheet.open [data-wbuy]');if(b)b.click();},true);
/* ===== 79c (migrazione 064): griglia anche nella casa abitata da un altro, e "🏢 È un condominio?" =====
   wRpc avvolta ricorda l'ultima risposta di world_quote (F79.q). Dopo wSheet: se la casa è abitata (scheda .abhero di p65) ed
   è un condominio, sotto gli abitanti compare la griglia con "🏢 Compra un appartamento"; se il palazzo non è riconosciuto
   come condominio (libero o abitato) compare "🏢 È un condominio? Dividilo in appartamenti" → world_condo_segnala. */
const F79={q:null};
const _wRpc79=wRpc;wRpc=async function(fn,a){const r=await _wRpc79.apply(this,arguments);if(fn==='world_quote')F79.q={r,a:a||{}};return r;};
async function f79Compra(b,bid,lat,lon){b.disabled=true;try{const r=await wRpc('world_buy',{p_bid:bid,p_lat:lat,p_lon:lon});if(!r)return;toast(r.ok?`🔑 ${r.msg}: −🧱 ${wNum(r.price)}`:r.msg);
  if(r.ok){closeSheet();HQW.t=0;await wMine(true);try{THR.t=0;if(typeof thrLoad==='function')thrLoad(true);if(typeof defLoad==='function')defLoad(true);}catch(x){}wAfterChange();}else b.disabled=false;}catch(e){toast(e.message);b.disabled=false;}}
function f79Segnala(c,bid,lat,lon,q){if(!c||c.querySelector('[data-cvsegn]')||!q||q.condo||!S.user||!['free','npc','home'].includes(q.status))return;
  c.insertAdjacentHTML('beforeend',`<button class="bzc-own f79segn" data-cvsegn>🏢 È un condominio? Dividilo in appartamenti →</button>`);
  c.querySelector('[data-cvsegn]').onclick=async e=>{const b=e.currentTarget;if(!confirm('Questo palazzo ha più appartamenti (anche solo 2 o 3 piani)? Diventerà un condominio: ognuno potrà comprare il suo appartamento.'))return;
    b.disabled=true;try{const r=await wRpc('world_condo_segnala',{p_bid:bid,p_lat:lat,p_lon:lon});toast((r&&r.msg)||'Errore');if(r&&r.ok){closeSheet();setTimeout(()=>wSheet(bid,lat,lon),150);}else b.disabled=false;}catch(x){toast(x.message);b.disabled=false;}};}
const _wSheet79=wSheet;wSheet=async function(bid,lat,lon){F79.q=null;const r=await _wSheet79.apply(this,arguments);
  try{const c=document.querySelector('#sheet.open .sheet-b');const Q=F79.q&&F79.q.r;if(!c||!Q)return r;
    if(Q.status==='home'&&c.querySelector('.abhero')){
      if(Q.condo&&Q.griglia&&!c.querySelector('.wapp')){c.querySelector('.abhero').insertAdjacentHTML('afterend',wAppHTML(Q));const b=c.querySelector('[data-wbuy]');if(b)b.onclick=()=>f79Compra(b,bid,lat,lon);}
      f79Segnala(c,bid,lat,lon,Q);}
    else if(['free','npc'].includes(Q.status)&&c.querySelector('[data-wbuy],.notice'))f79Segnala(c,bid,lat,lon,Q);}catch(e){}return r;};
</script>
