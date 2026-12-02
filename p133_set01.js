<script>
/* ===== SET-01 — correzioni prioritarie (migrazione 071) =====
   • 🏢 BUG-014: nella scheda di un condominio dove hai la tua unità (comprata o dove abiti) resta la griglia di tutto il
     palazzo (p21/p65/071); sotto la griglia "❤️ La tua unità qui" apre la sua pagina (houseSheet, con "‹ Condominio").
   • 🏚️ BUG-001: nel riquadro della casa abbandonata (.infbox di p128) c'è "⚔️ Entra" → world_casa_entra: si combatte
     anche senza mattoni, con il massimo di case o senza voler comprare; comprare resta un passo a parte (🔑 Compra ora).
   • 🎒 BUG-013: "📦 Raccogli" in ⏳ Missioni raccoglie davvero (world_sped_raccogli) e resta nella pagina; la stessa
     raccolta del superstite (supRaccogli riscritta) aggiorna superstite, missioni e numeri; il "Sei salito di grado"
     compare una volta sola (supSalito avvolta).
   • 🥫 → 🔋: sezione enFill (Bottega, 🚗 Mezzi, enSheet) con cibo, energia, costo e quanto puoi ricaricare
     (world_energia_info / world_energia_compra, senza tetto giornaliero); quando un'azione rifiuta per l'energia
     compare l'avviso .enpop "Ricarica col cibo" (SB.rpc avvolta): l'attività non riparte da sola. */
const S1={gr:0};
/* ---------- 🏢 la tua unità nel condominio ---------- */
function s1MieUnita(q,bid){const base=String((q&&q.base)||bid||'').split('~')[0];
  return myHouses().filter(x=>(x.bid&&String(x.bid).split('#')[0].split('~')[0]===base)||(x.home&&q&&['myhome','mypending'].includes(q.status)));}
function s1Unita(c,q,bid,lat,lon){if(!c||!q||!q.condo||!q.griglia||c.querySelector('.s1mie'))return;const L=s1MieUnita(q,bid);if(!L.length)return;
  const anc=c.querySelector('.wapp');const html=`<div class="s1mie"><b>❤️ ${L.length>1?'Le tue unità':'La tua unità'} qui</b>${L.map((h,i)=>`<button class="btn small" data-s1u="${i}">${h.home?'❤️ Casa tua':'🔑 '+(/~a\d+$/.test(h.bid)?'Appartamento '+h.bid.split('~a')[1]:'Il tuo appartamento')} · livello ${h.level||1} →</button>`).join('')}
    <small>Potenzia, fortifica e difendi solo la tua unità: il resto del palazzo resta degli altri.</small></div>`;
  if(anc)anc.insertAdjacentHTML('afterend',html);else c.insertAdjacentHTML('beforeend',html);
  c.querySelectorAll('[data-s1u]').forEach(b=>b.onclick=()=>{const h=L[+b.dataset.s1u];window.SHEET_BACK={t:'‹ Condominio',fn:()=>wSheet(bid,lat,lon)};houseSheet(h);});}
const _wSheetS1=wSheet;wSheet=async function(bid,lat,lon){const r=await _wSheetS1.apply(this,arguments);
  try{const c=document.querySelector('#sheet.open .sheet-b');const Q=typeof F79!=='undefined'&&F79.q&&F79.q.r;if(c&&Q)s1Unita(c,Q,bid,lat,lon);
    s1Ctx(bid,lat,lon);}catch(e){}return r;};
/* BUG-019: il riquadro .infbox si rifà (dopo 🔦 Esplora, dopo Entra su una casa vuota): ogni volta che infBox lo crea
   gli si scrive quale casa è, così ⚔️ Entra chiama sempre il server */
function s1Ctx(bid,lat,lon){const box=document.querySelector('#sheet.open .infbox');if(box&&bid){box.dataset.bid=bid;box.dataset.lat=lat;box.dataset.lon=lon;}}
const _infBoxS1=infBox;infBox=async function(bid,lat,lon){const r=await _infBoxS1.apply(this,arguments);try{s1Ctx(bid,lat,lon);}catch(e){}return r;};
/* ---------- 🏚️ ⚔️ Entra: combattere senza comprare ---------- */
const _infBoxHTMLs1=infBoxHTML;infBoxHTML=function(d){let h=_infBoxHTMLs1.apply(this,arguments);if(!d||d.liberata)return h;
  const E=d.esplorata;if(E&&E.sorpresa==='vuota')return h;
  h=h.replace('Toccando Compra li affronti','Tocca ⚔️ Entra per affrontarli').replace('lo scopri toccando Compra, oppure mandando il superstite a guardare','lo scopri entrando (⚔️ Entra, non compri niente) oppure mandando il superstite a guardare');
  return h.replace(/<\/div>\s*$/,`<button class="btn" data-infentra>⚔️ Entra${E?'':' e guarda'}</button><small class="s1nota">Entrare non compra la casa: liberarla, prendere le provviste e comprarla sono tre passi diversi.</small></div>`);};
async function s1Entra(btn){const box=btn.closest('.infbox');const bid=box&&box.dataset.bid,lat=box&&+box.dataset.lat,lon=box&&+box.dataset.lon;if(!bid){toast('Riapri la scheda della casa e tocca di nuovo ⚔️ Entra');return;}
  btn.disabled=true;let r=null;try{const x=await SB.rpc('world_casa_entra',{p_bid:bid,p_lat:lat,p_lon:lon});if(x.error)throw x.error;r=x.data;}catch(e){toast('Non riuscito: riprova');btn.disabled=false;return;}
  if(!r||!r.ok){toast((r&&r.msg)||'Non riuscito');btn.disabled=false;return;}
  /* BUG-020: l'intento è "entra", non "compra": guardSheet usa world_buy solo per il tasto 🔑 Compra ora dopo la vittoria */
  if(r.guardiano){guardSheet(r,'world_buy',{p_bid:bid,p_lat:lat,p_lon:lon});if(GRD.last)GRD.last.intento='entra';return;}
  toast(r.msg);box.remove();try{await infBox(bid,lat,lon);}catch(e){}}
document.addEventListener('click',e=>{const b=e.target.closest&&e.target.closest('#sheet.open [data-infentra]');if(!b)return;e.stopPropagation();s1Entra(b);},true);
/* il posto non è più quello mostrato: si riapre la scheda */
zEvery(()=>{try{if(typeof SB==='undefined'||!SB||SB.__s1g||!SB.rpc)return;const o=SB.rpc.bind(SB);
  SB.rpc=async function(fn,a){const r=await o.apply(this,arguments);try{const d=r&&r.data;
    /* follow-up: vinto ma la casa nel frattempo non era più libera (o l'ha liberata un altro un attimo prima) */
    if(fn==='world_scontro_fine'&&d&&d.liberata_no)setTimeout(()=>toast('🔒 '+d.liberata_no),900);
    if(fn==='world_guardiano'&&d&&d.riapri){const L=typeof GRD!=='undefined'&&GRD.last;setTimeout(()=>{if(L&&L.a&&L.a.p_bid){closeSheet();wSheet(L.a.p_bid,L.a.p_lat,L.a.p_lon);}},900);}
    if(fn!=='world_energia_compra'&&fn!=='world_energia_info'&&d&&d.ok===false&&(d.energia===true||d.energia_poca||/^Serv\w*\b[^.]*\b(energia|⚡)/i.test(d.msg||'')))enPop(d.msg);}catch(e){}return r;};SB.__s1g=1;}catch(e){}},1000,'set01');
/* ---------- 🎒 raccogliere le spedizioni da Missioni e dal superstite ---------- */
const _supSalitoS1=supSalito;supSalito=function(g){if(+g&&+g<=S1.gr)return;S1.gr=Math.max(S1.gr,+g||0);return _supSalitoS1.apply(this,arguments);};
async function s1Raccogli(id,b){if(b)b.disabled=true;let r=null;try{const{data,error}=await SB.rpc('world_sped_raccogli',{p_id:+id});if(error)throw error;r=data;}catch(e){toast('Non riuscito: riprova');if(b)b.disabled=false;return null;}
  if(r&&!r.ok){toast(r.msg);if(b)b.disabled=false;}
  if(r&&r.ok){const g=[r.legno?'🪵 +'+r.legno:'',r.cibo?'🥫 +'+r.cibo:'',r.carb?'⛽ +'+r.carb:'',r.energia?'🔋 +'+r.energia:'',r.xp?'⭐ +'+r.xp:''].filter(Boolean).join(' ');
    toast(`${r.ko?'🧟 ':'🎒 '}${r.msg}: ${g}${r.mattoni?' · 💰 tesoro 🧱 +'+r.mattoni:''}`);RES.t=0;try{resLoad(true);}catch(e){}try{wMine(true);}catch(e){}}
  /* superstite, missioni e numeri della mappa (muNum) insieme */
  try{await Promise.all([supLoad(true),typeof misLoad==='function'?misLoad(true):null]);}catch(e){}
  try{if(typeof muPaint==='function')muPaint();}catch(e){}
  if(r&&r.ok&&r.salito)setTimeout(()=>supSalito(r.grado),300);
  return r;}
supRaccogli=async function(id,b){const r=await s1Raccogli(id,b);if(r&&r.ok&&r.salito)return;supSheet('sped');};
const _misRigaS1=misRiga;misRiga=function(m,i){return _misRigaS1.apply(this,arguments).replace(`data-misgo="${i}"`,`data-misgo="${i}" data-mistipo="${esc(m.tipo||'')}" data-misid="${esc(String(m.id==null?'':m.id))}"`);};
document.addEventListener('click',async e=>{const b=e.target.closest&&e.target.closest('#sheet.open [data-misgo][data-mistipo="spedizione"]');if(!b||!b.dataset.misid)return;
  e.stopPropagation();e.preventDefault();const r=await s1Raccogli(b.dataset.misid,b);if(r&&r.ok&&r.salito)return;if(document.querySelector('#sheet.open .mislist,#sheet.open .misrow')||r)misSheet();},true);
/* ---------- 🥫 → 🔋 cibo in energia ---------- */
const EN={d:null};
async function enLoad(){try{const{data,error}=await SB.rpc('world_energia_info');if(!error&&data&&data.ok)EN.d=data;}catch(e){}return EN.d;}
function enHTML(d){if(!d)return'<p class="muted">Non riesco a leggere il cibo adesso.</p>';const k=d.cibo_per_energia||10,p=d.possibili||0;
  const Q=[...new Set([1,5,p].filter(n=>n>=1&&n<=p))].sort((a,b)=>a-b);
  const why=d.energia>=d.energia_max?'🔋 Energia già al massimo.':(d.cibo<k?`Servono almeno 🥫 ${k}.`:'');
  return`<div class="enconv"><b>🥫 → 🔋 Cibo in energia</b><small>🥫 ${k} = 🔋 1 · quando vuoi, fino al pieno</small>
    <div class="enrow"><span>🥫 <b>${wNum(d.cibo)}</b> cibo</span><span>🔋 <b>${d.energia}/${d.energia_max}</b> energia</span><span>puoi ricaricare <b>🔋 ${p}</b></span></div>
    ${Q.length?`<div class="enbtns">${Q.map(n=>`<button class="btn small ${n===p?'':'ghost'}" data-enn="${n}">${n===p&&n>1?'Tutto: ':''}🔋 +${n} · 🥫 ${wNum(n*k)}</button>`).join('')}</div>`:`<p class="notice">${why||'Niente da ricaricare.'}</p>`}</div>`;}
async function enFill(c,dopo){const box=c&&c.querySelector('.enbox');if(!box)return;if(!S.user){box.innerHTML='';return;}
  box.innerHTML='<p><span class="spin"></span></p>';const d=await enLoad();if(!box.isConnected)return;box.innerHTML=enHTML(d);
  box.querySelectorAll('[data-enn]').forEach(b=>b.onclick=async()=>{box.querySelectorAll('[data-enn]').forEach(x=>x.disabled=true);let r=null;
    try{const x=await SB.rpc('world_energia_compra',{p_n:+b.dataset.enn});r=x.data;toast((r&&r.msg)||'Non riuscito');}catch(e){toast('Non riuscito');}
    RES.t=0;try{resLoad(true);}catch(e){}try{await supLoad(true);}catch(e){}if(typeof dopo==='function')dopo(r);else enFill(c);});}
function enSheet(motivo){openSheet('🔋 Ricarica l’energia',`${motivo?`<p class="notice">${esc(motivo)}</p>`:''}<div class="enbox"></div>
  <p class="muted" style="font-size:12.5px">L’energia si ricarica anche da sola. Dopo la ricarica torna all’attività e riprova: non riparte da sola.</p>`,c=>enFill(c));}
function enPop(msg){if(!S.user||document.querySelector('.enpop'))return;
  document.body.insertAdjacentHTML('beforeend',`<div class="enpop" role="status"><span>🔋 Ti manca energia</span><button class="btn small" data-enpop>🥫 Ricarica col cibo</button><button class="enx" aria-label="Chiudi" data-enpx>✕</button></div>`);
  const p=document.querySelector('.enpop');const via=()=>{clearTimeout(p._t);p.remove();};p._t=setTimeout(via,9000);
  p.querySelector('[data-enpx]').onclick=via;p.querySelector('[data-enpop]').onclick=()=>{via();if(document.getElementById('lente')&&typeof lnSheet==='function')lnSheet(()=>enSheet(msg));else enSheet(msg);};}
</script>
