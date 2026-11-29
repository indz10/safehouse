<script>
/* ===== Fase 80 — 🧑‍🤝‍🧑 LA SQUADRA DI COMPAGNI (migrazione 065) =====
   Ogni superstite salvato in un evento 🚑 entra nella squadra (server: trigger su world_eventi_azioni → w_compagno_nuovo).
   squadraSheet (riquadro "🧑‍🤝‍🧑 Squadra" nella sezione 🧑 Superstite, voce ☰ 'squadra') → world_squadra_info: forza di ognuno
   (2 + 1 ogni 5 gradi), case con i letti (4 per casa) e la difesa che danno, chi ha fame (vale metà), chi è ferito, chi è
   fuori con un attacco; "Sposta" → world_squadra_sposta. Nella scheda d'attacco (pvpSheet avvolta) la riga .sqporta sceglie
   quanti portare (world_squadra_porta: 🥫 1 a testa, la forza si aggiunge all'attacco). Dopo un salvataggio riuscito
   (SB.rpc avvolta) l'avviso "<nome> entra nella tua squadra". */
const SQ={d:null,t:0};
async function sqLoad(forza){if(!forza&&SQ.d&&Date.now()-SQ.t<20000)return SQ.d;try{const{data,error}=await SB.rpc('world_squadra_info');if(error)throw error;if(data&&data.ok){SQ.d=data;SQ.t=Date.now();}}catch(e){}return SQ.d;}
function sqCasa(c){try{const H=myHouses();const h=c.vera?H.find(x=>x.home):H.find(x=>x.bid===c.bid);if(c.vera)return'❤️ Casa tua';return'🔑 '+((h&&h.label)||'Casa comprata');}catch(e){return c.vera?'❤️ Casa tua':'🔑 Casa comprata';}}
function sqStato(c){if(c.in_attacco)return['⚔️','fuori con un attacco','att'];
  if(c.ferito_fino){const h=Math.max(1,Math.round((new Date(c.ferito_fino)-Date.now())/3600000));return['🩹',`ferito · torna fra ${h} h`,'fer'];}
  if(!c.bid)return['🛏️','senza letto: non conta','let'];if(c.fame>0)return['🍽️',`ha fame da ${c.fame} ${c.fame===1?'giorno':'giorni'} · vale metà`,'fam'];return['✅','pronto','ok'];}
async function squadraSheet(){if(!S.user){toast('Accedi per avere una squadra');return;}
  openSheet('🧑‍🤝‍🧑 La mia squadra','<p><span class="spin"></span> Chiamo i compagni…</p>',()=>{});
  const d=await sqLoad(true);if(!document.querySelector('#sheet.open'))return;
  if(!d){openSheet('🧑‍🤝‍🧑 La mia squadra','<p class="notice">La squadra arriva dopo l’aggiornamento del server (blocco SQL 065).</p>');return;}
  const L=d.compagni||[],k=d.cfg||{},n=L.length,serve=n*(+k.cibo_giorno||1);
  const intro=`<div class="sqhead"><b>⚔️🛡️ +${d.forza} a compagno</b><small>2 + 1 ogni 5 gradi (sei al grado ${d.grado}) · ${n} ${n===1?'compagno':'compagni'}</small>
    <small>🥫 Mangiano ${serve} al giorno · ne hai ${d.cibo}${n&&d.cibo<serve?' · <b class="sqwarn">non basta per tutti</b>':''}</small></div>
    ${(d.andati||[]).length?`<p class="notice">😢 Se n’è andato per la fame: ${d.andati.map(esc).join(', ')}</p>`:''}`;
  const vuota=`<div class="sqvuota"><span>🚑</span><p>Non hai ancora compagni. Salva un superstite in un evento 🚨: entra nella tua squadra e difende le tue case.</p><button class="btn" data-sqevt>🚨 Cerca un evento</button></div>`;
  const C=d.case||[];const riga=c=>{const s=sqStato(c);const altre=C.filter(x=>x.bid!==c.bid&&x.dormono<x.letti);
    return`<div class="sqrow ${s[2]}"><span class="sqav">${esc(c.nome[0])}</span><div><b>${esc(c.nome)}</b><small>${s[0]} ${s[1]}${s[2]==='ok'||s[2]==='fam'?` · +${Math.round(c.forza*10)/10}`:''}</small></div>
      ${altre.length&&!c.in_attacco?`<select data-sqmv="${c.id}" aria-label="Sposta ${esc(c.nome)}"><option value="">🛏️ Sposta…</option>${altre.map(x=>`<option value="${esc(x.bid)}">${esc(sqCasa(x))}</option>`).join('')}</select>`:''}</div>`;};
  const blocchi=C.map(c=>{const qui=L.filter(x=>x.bid===c.bid);return`<div class="sqcasa"><div class="sqct"><b>${esc(sqCasa(c))}</b><small>🛏️ ${c.dormono}/${c.letti} letti · 🛡️ +${c.difesa} alla difesa</small></div>${qui.length?qui.map(riga).join(''):'<small class="muted">Nessuno dorme qui</small>'}</div>`;}).join('');
  const senza=L.filter(x=>!x.bid);
  const regole=`<p class="muted" style="font-size:12.5px;margin-top:10px">In difesa contano tutti quelli che dormono in quella casa (contro l’orda e gli attacchi). In attacco scegli quanti portarne nella scheda ⚔️: 🥫 1 a testa per il viaggio. Se perdi un attacco o l’orda sfonda, 1 su 10 resta ferito per 24 ore: nessuno muore. Chi resta senza mangiare vale metà e dopo 3 giorni di fame se ne va. Ogni casa o appartamento ha 4 letti: per una squadra più grande compra altre case.</p>`;
  openSheet('🧑‍🤝‍🧑 La mia squadra',intro+(n?blocchi+(senza.length?`<div class="sqcasa"><div class="sqct"><b>🛏️ Senza letto</b><small>compra un’altra casa per farli dormire</small></div>${senza.map(riga).join('')}</div>`:''):vuota)+regole,c=>{
    const e=c.querySelector('[data-sqevt]');if(e)e.onclick=()=>{window.SHEET_BACK={t:'‹ Squadra',fn:squadraSheet};evtSheet();};
    c.querySelectorAll('[data-sqmv]').forEach(s=>s.onchange=async()=>{if(!s.value)return;s.disabled=true;try{const{data,error}=await SB.rpc('world_squadra_sposta',{p_id:+s.dataset.sqmv,p_bid:s.value});if(error)throw error;toast(data.msg);}catch(x){toast('Non riuscito');}squadraSheet();});});}
/* 🧑 Superstite: riquadro Squadra subito dopo "Statistiche e sviluppi" */
const _sbSheet80=sbSheet;sbSheet=function(title,intro,tiles,acts){if(title==='🧑 Superstite'&&Array.isArray(tiles)&&!tiles.some(t=>/data-sbt="squadra"/.test(t))){
    const n=SQ.d?(SQ.d.compagni||[]).length:null;tiles=tiles.slice();tiles.splice(1,0,sbTile('squadra','🧑‍🤝‍🧑','Squadra',n==null?'i superstiti che hai salvato':n?`${n} ${n===1?'compagno':'compagni'} · +${SQ.d.forza} a testa`:'salva superstiti negli eventi'));acts=Object.assign({},acts,{squadra:()=>squadraSheet()});}
  return _sbSheet80.call(this,title,intro,tiles,acts);};
/* ⚔️ scheda d'attacco: quanti compagni portare */
const _pvpSheet80=pvpSheet;pvpSheet=async function(){const r=await _pvpSheet80.apply(this,arguments);try{const b=document.querySelector('#sheet.open [data-pvgo]');if(!b||document.querySelector('#sheet.open .sqporta'))return r;
    const d=await sqLoad(true);if(!d||!b.isConnected)return r;const lib=(d.compagni||[]).filter(c=>c.bid&&!c.in_attacco&&!c.ferito_fino);
    if(!lib.length){b.insertAdjacentHTML('beforebegin',`<p class="sqporta muted">🧑‍🤝‍🧑 Nessun compagno da portare${(d.compagni||[]).length?' adesso':': salvali negli eventi 🚑'}</p>`);return r;}
    let n=Math.min(d.porta||0,lib.length);const forzaDi=k=>lib.slice(0,k).reduce((s,c)=>s+(+c.forza||0),0);
    b.insertAdjacentHTML('beforebegin',`<div class="sqporta"><span>🧑‍🤝‍🧑 Porta compagni</span><button class="btn small ghost" data-sqm aria-label="Uno in meno">−</button><b data-sqn>${n}</b><button class="btn small ghost" data-sqp aria-label="Uno in più">+</button><small data-sqi></small></div>`);
    const box=b.previousElementSibling;const paint=()=>{box.querySelector('[data-sqn]').textContent=n;box.querySelector('[data-sqi]').textContent=n?`⚔️ +${Math.round(forzaDi(n))} · 🥫 ${n}`:`ne hai ${lib.length} pronti`;};paint();
    let tm=0;const salva=()=>{clearTimeout(tm);tm=setTimeout(async()=>{try{await SB.rpc('world_squadra_porta',{p_n:n});}catch(e){}},250);};
    box.querySelector('[data-sqm]').onclick=()=>{if(n>0){n--;paint();salva();}};box.querySelector('[data-sqp]').onclick=()=>{if(n<lib.length){n++;paint();salva();}};}catch(e){}return r;};
/* 🚑 superstite salvato → entra in squadra */
zEvery(()=>{try{if(typeof SB==='undefined'||!SB||SB.__sq80||!SB.rpc)return;const o=SB.rpc.bind(SB);
  SB.rpc=async function(fn){const r=await o.apply(this,arguments);try{if((fn==='world_evento_azione'||fn==='world_evento_qui')&&r&&r.data&&r.data.ok&&r.data.kind==='salva')
    setTimeout(async()=>{const d=await sqLoad(true);const L=(d&&d.compagni)||[];const c=L[L.length-1];if(c)toast(`🧑‍🤝‍🧑 ${c.nome} entra nella tua squadra${c.bid?'':' (ma non ha un letto: compra un’altra casa)'}`);},700);}catch(e){}return r;};SB.__sq80=1;}catch(e){}},1000,'squadra');
</script>
