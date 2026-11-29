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
  return`<div class="wapp"><b>🏢 Condominio · ${n} appartamenti</b><small>${g.stima?'Misura stimata: la forma del palazzo arriva dalla mappa la prossima volta. ':`${g.area} m² × ${g.piani} piani ÷ 100 m² ad appartamento. `}${q.abitanti||0} abitati · ${q.appart_n||0} comprati · ${liberi} liberi</small>
    <div class="cgrid">${celle.join('')}</div></div>
    ${q.appart_mio?'<p style="font-weight:400">Qui hai già un appartamento.</p>':(q.appart||q.status==='free'||q.status==='npc')?`<div class="wbuy"><div><b>Prezzo</b><span>🧱 ${wNum(q.price)}</span></div><div><b>I tuoi Mattoni</b><span>🧱 ${wNum(q.mattoni)}</span></div><div><b>Case</b><span>${q.owned}/${q.max}</span></div></div>
    ${q.can?`<button class="btn wide" data-wbuy>🏢 Compra un appartamento · 🧱 ${wNum(q.price)}</button>`:`<p class="notice">${esc(q.why)}</p>`}`:''}
    <p class="muted" style="font-size:12.5px;margin-top:8px">Ogni appartamento si gioca come una villetta: difese, livello e attacchi sono suoi. I vicini non sono alleati per forza: si possono attaccare.</p>`;};
/* la forma del palazzo, se manca, arriva da OpenStreetMap e resta salvata per tutti */
/* 79b: la prima volta aspetta fino a 3,5 s la forma (così il server sa subito che è un condominio e quanti appartamenti ha) */
const _wSheetBase79=wSheetBase;wSheetBase=async function(bid,lat,lon){try{if(S.user&&lat!=null&&typeof bGeom==='function'){openSheet('🌍 Edificio del mondo','<p><span class="spin"></span> Controllo l’edificio…</p>',()=>{});const g=bGeom(lat,lon).catch(()=>null);await Promise.race([g,new Promise(r=>setTimeout(r,3500))]);}}catch(e){}return _wSheetBase79.apply(this,arguments);};
/* una casella libera fa come il pulsante "🏢 Compra un appartamento" (il solo legato da p21) */
document.addEventListener('click',e=>{const c=e.target.closest&&e.target.closest('#sheet.open [data-cgbuy]');if(!c)return;e.stopPropagation();const b=document.querySelector('#sheet.open [data-wbuy]');if(b)b.click();},true);
</script>
