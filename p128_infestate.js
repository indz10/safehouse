<script>
/* ===== Fase 84 — 🏚️ CASE INFESTATE (migrazione 070) =====
   Niente più superstiti simulati: wDrawNpc non disegna più i 🤖 (e il server non dà più lo stato 'npc').
   Ogni casa libera (e ogni appartamento, a sé) è una sorpresa: vuota, 🧟 guardiano o 🪺 nidiata. Sulla mappa non si vede.
   Scheda dell'edificio (wSheet avvolta) → world_casa_info: riquadro .infbox con "Casa abbandonata", 🔦 Esplora
   (world_esplora_casa, 1 energia), liberata da te → 🎒 Prendi le provviste (world_casa_provviste), liberata da un altro →
   la sua precedenza. Compra su una casa infestata → world_buy risponde {guardiano, nidiata, target} → guardSheet (riscritta qui:
   anche la nidiata, uno alla volta come la Fase 83) → world_guardiano → arena. Vinto l'ultimo: nel risultato guardBottone
   (riscritta) con 🎒 Prendi le provviste e 🔑 Compra ora, due passi separati. Presidi come prima. */
const INF={prov:null};
wDrawNpc=function(lm){try{(lm._npc||[]).forEach(x=>x.remove());lm._npc=[];}catch(e){}};
function infProvTxt(p){return p?`🥫 ${p.cibo||0} · 🪵 ${p.legno||0} · ⛽ ${p.carb||0}`:'';}
function infOra(t){try{return new Date(t).toLocaleTimeString('it-IT',{hour:'2-digit',minute:'2-digit'});}catch(e){return'';}}
function infIc(t){return(typeof ZM_T!=='undefined'&&(ZM_T[t]||[])[0])||'🧟';}
function infNome(t){return(typeof ZM_N!=='undefined'&&ZM_N[t])||'Zombie';}
function infFila(L){return`<div class="incfila">${(L||[]).map((t,i)=>`<span class="${i===L.length-1&&L.length>1?'capo':''}" title="${esc(infNome(t))}">${infIc(t)}${i===L.length-1&&L.length>1?'<i>👑</i>':''}</span>`).join('')}</div>`;}
async function infPrendi(posto,btn,dopo){if(btn)btn.disabled=true;let r=null;try{const x=await SB.rpc('world_casa_provviste',{p_posto:posto});if(x.error)throw x.error;r=x.data;}catch(e){toast('Non riuscito: riprova');if(btn)btn.disabled=false;return;}
  toast(r.msg);if(r.ok){try{if(typeof resLoad==='function')resLoad(true);}catch(e){}if(btn)btn.outerHTML='<span class="infok">🎒 Provviste prese</span>';if(typeof dopo==='function')dopo();}else if(btn)btn.disabled=false;}
/* scheda dell'edificio: cosa si sa di questa casa */
function infBoxHTML(d){const cosa=d.appart?'Appartamento abbandonato':'Casa abbandonata';const L=d.liberata;
  if(L&&d.mia)return`<div class="infbox lib"><b>✅ L’hai liberata tu</b><small>Hai la precedenza per comprarla fino alle ${infOra(d.fino)}. Provviste e acquisto sono due passi separati.</small>
    ${d.prese?'<span class="infok">🎒 Provviste già prese</span>':`<button class="btn" data-infprov>🎒 Prendi le provviste · ${infProvTxt(d.provviste)}</button>`}</div>`;
  if(L)return`<div class="infbox"><b>🔒 Liberata da @${esc(d.da_nick||'un superstite')}</b><small>Ha la precedenza fino alle ${infOra(d.fino)}: dopo potrai comprarla anche tu, senza combattere.</small></div>`;
  const E=d.esplorata;
  if(E)return`<div class="infbox ${E.sorpresa}"><b>🔦 ${E.sorpresa==='vuota'?'Dentro non c’è nessuno':E.sorpresa==='nidiata'?`Dentro c’è una nidiata di ${E.n} zombie`:'Dentro c’è un guardiano'}</b>
    ${E.sorpresa==='vuota'?'<small>La compri senza combattere.</small>':`${infFila(E.lista)}<small>Toccando Compra li affronti${E.n>1?' uno alla volta':''}. Liberata la casa, trovi le provviste: ${infProvTxt(E.provviste)}.</small>`}</div>`;
  return`<div class="infbox"><b>🏚️ ${cosa}</b><small>Potrebbe esserci qualcuno dentro: lo scopri toccando Compra, oppure mandando il superstite a guardare.</small>
    <button class="btn ghost" data-infespl>🔦 Esplora · 🔋 ${d.esplora_energia||1}</button></div>`;}
async function infBox(bid,lat,lon){if(!S.user||lat==null)return;const c=document.querySelector('#sheet.open .sheet-b');if(!c||c.querySelector('.infbox'))return;
  let d=null;try{const x=await SB.rpc('world_casa_info',{p_bid:bid,p_lat:+lat,p_lon:+lon});if(x.error)throw x.error;d=x.data;}catch(e){return;}
  if(!d||!d.ok||!d.conta||!c.isConnected||c.querySelector('.infbox'))return;
  const anc=c.querySelector('.cgrid')||c.querySelector('.wbuy')||c.querySelector('button[data-wbuy]');
  if(anc)anc.insertAdjacentHTML('beforebegin',infBoxHTML(d));else c.insertAdjacentHTML('beforeend',infBoxHTML(d));
  const box=c.querySelector('.infbox');const rifai=()=>{box.remove();infBox(bid,lat,lon);};
  const es=box.querySelector('[data-infespl]');if(es)es.onclick=async()=>{es.disabled=true;let r=null;try{const x=await SB.rpc('world_esplora_casa',{p_bid:bid,p_lat:+lat,p_lon:+lon});if(x.error)throw x.error;r=x.data;}catch(e){toast('Non riuscito: riprova');es.disabled=false;return;}
    toast(r.msg);if(r.ok){try{if(typeof supLoad==='function')supLoad(true);}catch(e){}rifai();}else es.disabled=false;};
  const pv=box.querySelector('[data-infprov]');if(pv)pv.onclick=()=>infPrendi(d.posto,pv);}
const _wSheet84=wSheet;wSheet=async function(bid,lat,lon){const r=await _wSheet84.apply(this,arguments);try{await infBox(bid,lat,lon);}catch(e){}return r;};
/* Compra su una casa infestata: chi c'è dentro (guardiano o nidiata) */
const _guardSheet84=guardSheet;guardSheet=function(d,n,a){if(n!=='world_buy')return _guardSheet84.apply(this,arguments);
  const g=d.guardiano||{};const nid=d.nidiata;GRD.last={n,a,target:d.target};let diff='equilibrato';try{diff=localStorage.getItem('zsh_arn_diff')||diff;}catch(e){}
  const appart=/~a\d+$/.test(d.target||'');
  openSheet(nid?`🪺 Sorpresa: una nidiata!`:`${g.ic||'🧟'} Sorpresa: casa infestata!`,`<div class="grdbox"><span class="grdic">${nid?'🪺':g.ic||'🧟'}</span><div><b>${nid?`Nidiata di ${nid.n} zombie`:esc(g.nome||'Guardiano')}</b><small>${nid?'Li affronti uno alla volta, con i cuori che hai; l’ultimo è il capo.':`Ha fatto il nido in ${appart?'questo appartamento':'questa casa'}.`}</small></div></div>
    ${nid?infFila(nid.lista):''}
    <p class="muted" style="font-size:13px;margin:6px 0">Batti${nid?'li':'lo'} per liberare ${appart?'l’appartamento':'la casa'}: poi prendi le provviste e la compri, con 24 ore di precedenza su tutti. Il combattimento costa 1 energia e si fa da dove sei. Se non te la senti, chiudi: la casa resta lì.</p>
    <div class="gemris">${[['facile','😌 Facile'],['equilibrato','⚖️ Equilibrato'],['difficile','💀 Difficile']].map(([k,t])=>`<button type="button" data-gdiff="${k}" class="${k===diff?'on':''}">${t}</button>`).join('')}</div>
    <button class="btn wide" data-gvai>⚔️ Combatti</button><button class="btn wide ghost" data-gvia>🏃 Lascia stare</button>`,c=>{
    c.querySelectorAll('[data-gdiff]').forEach(b=>b.onclick=()=>{diff=b.dataset.gdiff;c.querySelectorAll('[data-gdiff]').forEach(x=>x.classList.toggle('on',x===b));});
    c.querySelector('[data-gvia]').onclick=()=>closeSheet();
    c.querySelector('[data-gvai]').onclick=async e=>{e.target.disabled=true;let r=null;
      try{const x=await SB.rpc('world_guardiano',{p_target:d.target,p_diff:diff,p_lat:a.p_lat==null?null:a.p_lat,p_lon:a.p_lon==null?null:a.p_lon});if(x.error)throw x.error;r=x.data;}catch(err){toast('Non riuscito: riprova');e.target.disabled=false;return;}
      if(!r||!r.ok){toast((r&&r.msg)||'Non riuscito');e.target.disabled=false;return;}
      /* SET-01 (BUG-020): già liberata o vuota → niente acquisto automatico: si riapre la scheda aggiornata della casa */
      if(r.liberata){closeSheet();toast(r.msg);if(a&&a.p_bid)setTimeout(()=>wSheet(a.p_bid,a.p_lat,a.p_lon),300);return;}
      closeSheet();try{if(typeof vcOff==='function'&&VC.on)vcOff();}catch(x){}arnVai(r.id,g.ic);};});};
/* nel risultato dell'arena: provviste e acquisto, due passi distinti */
zEvery(()=>{try{if(typeof SB==='undefined'||!SB||SB.__inf84||!SB.rpc)return;const o=SB.rpc.bind(SB);
  SB.rpc=async function(fn){const r=await o.apply(this,arguments);try{if(fn==='world_scontro_fine'&&r&&r.data&&r.data.liberata)INF.prov={posto:r.data.liberata,p:r.data.provviste};}catch(e){}return r;};SB.__inf84=1;}catch(e){}},1000,'case-infestate');
const _guardBottone84=guardBottone;guardBottone=function(){const L=GRD.last;if(!L||L.n!=='world_buy')return _guardBottone84.apply(this,arguments);
  const res=document.querySelector('.arnres');if(!res||res.querySelector('[data-grdok]'))return;const P=INF.prov&&INF.prov.posto===L.target?INF.prov.p:null;
  const rc=res.querySelector('.arnrc')||res;const ch=rc.querySelector('[data-arnchiudi]');
  (ch||rc).insertAdjacentHTML(ch?'beforebegin':'beforeend',`<div class="infnext"><b class="grdlib">✅ Casa liberata!</b><small>Hai la precedenza per 24 ore. Due passi, quando vuoi:</small>
    ${P?`<button class="btn" data-infprov>🎒 Prendi le provviste · ${infProvTxt(P)}</button>`:''}<button class="btn" data-grdok>🔑 Compra ora</button></div>`);
  const pv=rc.querySelector('[data-infprov]');if(pv)pv.onclick=()=>infPrendi(L.target,pv);
  rc.querySelector('[data-grdok]').onclick=async ev=>{ev.target.disabled=true;try{arnChiudi();}catch(e){}await guardRiprova();};};
</script>
