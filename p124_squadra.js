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
  if(d&&d.v===2)return sq2Sheet(d);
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
    const n=SQ.d?(SQ.d.compagni||[]).length:null;tiles=tiles.slice();tiles.splice(1,0,sbTile('squadra','🧑‍🤝‍🧑','Squadra',n==null?'i superstiti che hai salvato':sq2Avviso(SQ.d)||(n?`${n} ${n===1?'compagno':'compagni'}`+(SQ.d.v===2?` · 🛏️ ${SQ.d.occupati}/${SQ.d.capienza}`:` · +${SQ.d.forza} a testa`):'salva superstiti negli eventi')));acts=Object.assign({},acts,{squadra:()=>squadraSheet()});}
  return _sbSheet80.call(this,title,intro,tiles,acts);};
/* ⚔️ scheda d'attacco: quanti compagni portare */
const _pvpSheet80=pvpSheet;pvpSheet=async function(){const r=await _pvpSheet80.apply(this,arguments);try{const b=document.querySelector('#sheet.open [data-pvgo]');if(!b||document.querySelector('#sheet.open .sqporta'))return r;
    const d=await sqLoad(true);if(!d||!b.isConnected)return r;const lib=(d.compagni||[]).filter(c=>d.v===2?c.spec==='combattente'&&c.bid&&!c.in_attacco&&!c.sfollato:c.bid&&!c.in_attacco&&!c.ferito_fino);
    if(!lib.length){b.insertAdjacentHTML('beforebegin',`<p class="sqporta muted">${d.v===2?'⚔️ Nessun Combattente da portare'+((d.compagni||[]).length?' adesso: in attacco partono solo i Combattenti':': salvali negli eventi 🚑'):'🧑‍🤝‍🧑 Nessun compagno da portare'+((d.compagni||[]).length?' adesso':': salvali negli eventi 🚑')}</p>`);return r;}
    let n=Math.min(d.porta||0,lib.length);const forzaDi=k=>lib.slice(0,k).reduce((s,c)=>s+(+c.forza||0),0);
    b.insertAdjacentHTML('beforebegin',`<div class="sqporta"><span>${d.v===2?'⚔️ Porta Combattenti':'🧑‍🤝‍🧑 Porta compagni'}</span><button class="btn small ghost" data-sqm aria-label="Uno in meno">−</button><b data-sqn>${n}</b><button class="btn small ghost" data-sqp aria-label="Uno in più">+</button><small data-sqi></small></div>`);
    const box=b.previousElementSibling;const paint=()=>{box.querySelector('[data-sqn]').textContent=n;box.querySelector('[data-sqi]').textContent=n?`⚔️ +${Math.round(forzaDi(n))} · 🥫 ${n}`:`ne hai ${lib.length} pronti`;};paint();
    let tm=0;const salva=()=>{clearTimeout(tm);tm=setTimeout(async()=>{try{await SB.rpc('world_squadra_porta',{p_n:n});}catch(e){}},250);};
    box.querySelector('[data-sqm]').onclick=()=>{if(n>0){n--;paint();salva();}};box.querySelector('[data-sqp]').onclick=()=>{if(n<lib.length){n++;paint();salva();}};}catch(e){}return r;};
/* 🚑 superstite salvato → entra in squadra */
zEvery(()=>{try{if(typeof SB==='undefined'||!SB||SB.__sq80||!SB.rpc)return;const o=SB.rpc.bind(SB);
  SB.rpc=async function(fn){const r=await o.apply(this,arguments);try{if((fn==='world_evento_azione'||fn==='world_evento_qui')&&r&&r.data&&r.data.ok&&r.data.kind==='salva')
    setTimeout(async()=>{const d=await sqLoad(true);if(d&&d.v===2){sq2DopoSalvato(d);return;}const L=(d&&d.compagni)||[];const c=L[L.length-1];if(c)toast(`🧑‍🤝‍🧑 ${c.nome} entra nella tua squadra${c.bid?'':' (ma non ha un letto: compra un’altra casa)'}`);},700);}catch(e){}return r;};SB.__sq80=1;}catch(e){}},1000,'squadra');

/* ===== SET-02b (migrazione 074): 🛡️ Difensori · ⚔️ Combattenti · 🎒 Esploratori, ❤️ salute, 🩹 cure, 🛏️ letti =====
   sq2Sheet (scheda nuova quando world_squadra_info risponde v:2): case con i letti, ogni compagno con specializzazione,
   salute e forza (5 × salute), 🩹 Cura (world_squadra_cura: 🥫 1 a punto), 🛏️ Sposta (world_squadra_sposta);
   superstiti salvati in attesa → sq2Recluta (specializzazione + casa, conferma "definitiva") → world_squadra_recluta
   o world_squadra_rifiuta; compagni di prima senza specializzazione → sq2Spec → world_squadra_specializza;
   troppi compagni per i letti → sq2Tieni (scegli chi tenere, conferma con i nomi di chi si perde) → world_squadra_tieni. */
const SQ_SPEC={difensore:['🛡️','Difensore','difende la casa dove dorme: +5 a piena salute'],combattente:['⚔️','Combattente','parte con i tuoi attacchi: +5 a piena salute'],
  esploratore:['🎒','Esploratore','fa le spedizioni da solo, partendo dalla sua casa: niente attacco né difesa']};
const SQ_MOT={fame:'se n’è andato per la fame',senza_letto:'perso: nessun letto libero',scelta:'lasciato andare'};
function sq2N(x){return String(Math.round((+x||0)*100)/100).replace('.',',');}
function sq2Avviso(d){if(!d||d.v!==2)return'';const r=(d.reclute||[]).length,z=(d.compagni||[]).filter(c=>!c.spec).length;
  if(d.senza_letto)return`🛏️ ${d.senza_letto} senza letto: scegli chi tenere`;if(r)return`🚑 ${r===1?'un superstite vuole':r+' superstiti vogliono'} unirsi`;if(z)return`🎖️ ${z} da specializzare (gratis)`;return'';}
function sq2Liberi(d){return(d.case||[]).filter(c=>c.dormono<c.letti);}
function sq2Riga(c,d){const sp=SQ_SPEC[c.spec],C=d.case||[];const altre=C.filter(x=>x.bid!==c.bid&&x.dormono<x.letti);const fuori=c.in_attacco||c.in_sped||c.sfollato;
  const st=c.sfollato?'⚔️ fuori in missione · senza letto: torna solo se se ne libera uno':c.in_sped?'🎒 in spedizione: torna libero dopo il 📦 Raccogli':c.in_attacco?'⚔️ fuori con un attacco':!c.spec?'🎖️ scegli la specializzazione':'';
  const sal=Math.round(+c.salute||0),cls=sal>=100?'ok':sal>=50?'mez':'bas';
  return`<div class="sqrow sq2r ${fuori?'att':''} ${c.spec?'':'let'}" data-sqid="${c.id}"><span class="sqav">${sp?sp[0]:esc(c.nome[0])}</span><div><b>${esc(c.nome)}</b>
    <small>${sp?sp[1]:'Senza specializzazione'}${c.spec&&c.spec!=='esploratore'?` · ${c.spec==='difensore'?'🛡️':'⚔️'} +${sq2N(c.forza)}`:''}</small>
    <span class="sqsal ${cls}" aria-label="Salute ${sal}%"><i style="width:${Math.max(2,sal)}%"></i><em>❤️ ${sal}%</em></span>${st?`<small>${st}</small>`:''}</div>
    <div class="sqacts">${!c.spec?`<button class="btn small" data-sqspec="${c.id}">🎖️ Scegli</button>`:''}${sal<100&&!fuori?`<button class="btn small ghost" data-sqcura="${c.id}">🩹 Cura · 🥫 ${c.cura}</button>`:''}
    ${altre.length&&!fuori?`<select data-sqmv="${c.id}" aria-label="Sposta ${esc(c.nome)}"><option value="">🛏️ Sposta…</option>${altre.map(x=>`<option value="${esc(x.bid)}">${esc(sqCasa(x))}</option>`).join('')}</select>`:''}</div></div>`;}
function sq2Sheet(d){const L=d.compagni||[],k=d.cfg||{},n=L.length,serve=n*(+k.cibo_giorno||3),E=d.esploratori||{n:0,max:0};
  const persi=(d.persi||[]).map(p=>`${esc(p.nome)} (${SQ_MOT[p.motivo]||p.motivo})`);
  const intro=`<div class="sqhead"><b>🧑‍🤝‍🧑 ${n} ${n===1?'compagno':'compagni'} · 🛏️ ${d.occupati}/${d.capienza} letti</b>
    <small>🥫 Mangiano ${serve} al giorno (3 a testa) · ne hai ${d.cibo}${n&&d.cibo<serve?' · <b class="sqwarn">non basta per tutti</b>':''}</small>
    <small>🎒 Esploratori ${E.n}/${E.max} (uno per livello dell’abilità Esploratore)</small></div>
    ${persi.length?`<p class="notice">😢 ${persi.join(' · ')}</p>`:''}
    ${d.senza_letto?`<div class="sqbox warn"><b>🛏️ Hai ${n} compagni e ${d.capienza} letti</b><small>Chi non ha un letto non conta e non può fare niente. Scegli chi tenere: gli altri se ne andranno.</small><button class="btn" data-sqtieni>🛏️ Scegli chi tenere</button></div>`:''}
    ${(d.reclute||[]).map(r=>`<div class="sqbox new"><b>🚑 ${esc(r.nome)} vuole unirsi alla tua squadra</b><small>Scegli la specializzazione e la casa dove dormirà.</small><button class="btn" data-sqrec="${r.id}">✅ Scegli</button></div>`).join('')}`;
  const vuota=`<div class="sqvuota"><span>🚑</span><p>Non hai ancora compagni. Salva un superstite in un evento 🚨: se hai un letto libero puoi farlo entrare nella tua squadra.</p><button class="btn" data-sqevt>🚨 Cerca un evento</button></div>`;
  const C=d.case||[];const blocchi=C.map(c=>{const qui=L.filter(x=>x.bid===c.bid);return`<div class="sqcasa"><div class="sqct"><b>${esc(sqCasa(c))}</b><small>🛏️ ${c.dormono}/${c.letti} letti · 🛡️ +${c.difesa} alla difesa</small></div>${qui.length?qui.map(x=>sq2Riga(x,d)).join(''):'<small class="muted">Nessuno dorme qui</small>'}</div>`;}).join('');
  const senza=L.filter(x=>!x.bid);
  const regole=`<p class="muted sqreg">🛡️ I Difensori difendono la casa dove dormono (contro l’orda e gli attacchi), ⚔️ i Combattenti partono con i tuoi attacchi (li scegli nella scheda ⚔️, 🥫 1 a testa per il viaggio), 🎒 gli Esploratori fanno le spedizioni da soli, partendo dalla casa dove dormono (solo in piena salute). Forza = 5 × salute: al 75% vale 3,75. La specializzazione si sceglie una volta sola. Chi perde un attacco o una casa sfondata dall’orda ha dei feriti (1 su 10, almeno uno: −10, −17 o −25% di salute, mai sotto l’1%). 🩹 La cura è subito: 🥫 1 a punto di salute. Ogni compagno mangia 🥫 3 al giorno: dopo 3 giorni senza mangiare se ne va. 4 letti per casa: se perdi una casa, prima trovano posto quelli fuori in missione, poi gli altri; chi resta senza letto se ne va.</p>`;
  openSheet('🧑‍🤝‍🧑 La mia squadra',intro+(n?blocchi+(senza.length?`<div class="sqcasa"><div class="sqct"><b>🛏️ Senza letto</b><small>non contano finché non hanno un letto</small></div>${senza.map(x=>sq2Riga(x,d)).join('')}</div>`:''):vuota)+regole,c=>{
    const body=c.querySelector('.sheet-body')||c;
    const e=body.querySelector('[data-sqevt]');if(e)e.onclick=()=>{window.SHEET_BACK={t:'‹ Squadra',fn:squadraSheet};evtSheet();};
    const t=body.querySelector('[data-sqtieni]');if(t)t.onclick=()=>sq2Tieni(d);
    body.querySelectorAll('[data-sqrec]').forEach(b=>b.onclick=()=>sq2Recluta(d,+b.dataset.sqrec));
    body.querySelectorAll('[data-sqspec]').forEach(b=>b.onclick=()=>sq2Spec(d,+b.dataset.sqspec));
    body.querySelectorAll('[data-sqcura]').forEach(b=>b.onclick=()=>sq2Cura(d,+b.dataset.sqcura,b));
    body.querySelectorAll('[data-sqmv]').forEach(s=>s.onchange=async()=>{if(!s.value)return;s.disabled=true;try{const{data,error}=await SB.rpc('world_squadra_sposta',{p_id:+s.dataset.sqmv,p_bid:s.value});if(error)throw error;toast(data.msg);}catch(x){toast('Non riuscito');}squadraSheet();});});}
async function sq2Cura(d,id,b){const c=(d.compagni||[]).find(x=>x.id===id);if(!c)return;const tutto=+c.cura||0;let punti=null;
  if(d.cibo<tutto){if(d.cibo<=0){toast(`Serve 🥫 ${tutto}: non hai cibo`);return;}if(!confirm(`Per curarlo del tutto servono 🥫 ${tutto}, ne hai ${d.cibo}.\nVuoi curarlo di ${d.cibo} punti adesso?`))return;punti=d.cibo;}
  if(b)b.disabled=true;try{const{data,error}=await SB.rpc('world_squadra_cura',{p_id:id,p_punti:punti});if(error)throw error;toast(data.msg);}catch(e){toast('Non riuscito');}squadraSheet();}
function sq2SceltaHTML(d,conCasa){const E=d.esploratori||{n:0,max:0},pieno=E.n>=E.max;
  return`<div class="sqspecs">${Object.keys(SQ_SPEC).map(k=>{const s=SQ_SPEC[k],no=k==='esploratore'&&pieno;return`<label class="sqspec ${no?'no':''}"><input type="radio" name="sqsp" value="${k}" ${no?'disabled':''}><span>${s[0]}</span><b>${s[1]}</b><small>${no?`Ne hai già ${E.n} su ${E.max}: alza l’abilità Esploratore per averne altri`:s[2]}</small></label>`;}).join('')}</div>
   ${conCasa?`<label class="sqlab">🛏️ Dove dorme<select data-sqcasa>${sq2Liberi(d).map(c=>`<option value="${esc(c.bid)}">${esc(sqCasa(c))} · ${c.letti-c.dormono} ${c.letti-c.dormono===1?'letto libero':'letti liberi'}</option>`).join('')}</select></label>`:''}`;}
function sq2Recluta(d,id){const r=(d.reclute||[]).find(x=>x.id===id);if(!r)return;window.SHEET_BACK={t:'‹ Squadra',fn:squadraSheet};
  const liberi=sq2Liberi(d);
  openSheet(`🚑 ${r.nome}`,`<p>${esc(r.nome)} vuole unirsi alla tua squadra. Il reclutamento è gratis.</p>
    ${liberi.length?sq2SceltaHTML(d,true)+`<p class="notice">⚠️ La scelta è definitiva: la specializzazione non si potrà cambiare.</p><button class="btn" data-sqok>✅ Recluta ${esc(r.nome)}</button>`:'<p class="notice">🛏️ Nessun letto libero: compra un’altra casa o sposta un compagno.</p>'}
    <button class="btn ghost" data-sqno>❌ No, grazie</button>`,c=>{const body=c.querySelector('.sheet-body')||c;
    const ok=body.querySelector('[data-sqok]');if(ok)ok.onclick=async()=>{const sp=(body.querySelector('[name=sqsp]:checked')||{}).value;const bid=(body.querySelector('[data-sqcasa]')||{}).value;
      if(!sp){toast('Scegli la specializzazione');return;}
      if(!confirm(`${r.nome} diventa ${SQ_SPEC[sp][1]} e dorme in «${sqCasa(liberi.find(x=>x.bid===bid)||{})}».\n\nLa specializzazione è definitiva. Confermi?`))return;
      ok.disabled=true;try{const{data,error}=await SB.rpc('world_squadra_recluta',{p_offerta:id,p_bid:bid,p_spec:sp});if(error)throw error;toast(data.msg);}catch(e){toast('Non riuscito');}squadraSheet();};
    body.querySelector('[data-sqno]').onclick=async()=>{if(!confirm(`${r.nome} non entrerà nella squadra. Confermi?`))return;try{await SB.rpc('world_squadra_rifiuta',{p_offerta:id});}catch(e){}squadraSheet();};});}
function sq2Spec(d,id){const c=(d.compagni||[]).find(x=>x.id===id);if(!c)return;window.SHEET_BACK={t:'‹ Squadra',fn:squadraSheet};
  openSheet(`🎖️ ${c.nome}`,`<p>Scegli cosa farà ${esc(c.nome)}. Per i compagni che avevi già è gratis.</p>${sq2SceltaHTML(d,false)}
    <p class="notice">⚠️ La scelta è definitiva. Finché non scegli, ${esc(c.nome)} non difende e non parte.</p><button class="btn" data-sqok>✅ Conferma</button>`,x=>{const body=x.querySelector('.sheet-body')||x;
    body.querySelector('[data-sqok]').onclick=async e=>{const sp=(body.querySelector('[name=sqsp]:checked')||{}).value;if(!sp){toast('Scegli la specializzazione');return;}
      if(!confirm(`${c.nome} diventa ${SQ_SPEC[sp][1]}. La scelta è definitiva. Confermi?`))return;e.target.disabled=true;
      try{const{data,error}=await SB.rpc('world_squadra_specializza',{p_id:id,p_spec:sp});if(error)throw error;toast(data.ok?`🎖️ ${c.nome}: ${SQ_SPEC[sp][1]}`:data.msg);}catch(er){toast('Non riuscito');}squadraSheet();};});}
function sq2Tieni(d){const L=d.compagni||[],need=Math.min(L.length,d.capienza);window.SHEET_BACK={t:'‹ Squadra',fn:squadraSheet};
  const fisso=c=>c.in_attacco||c.sfollato;
  openSheet('🛏️ Chi tenere',`<p>Hai <b>${L.length}</b> compagni e <b>${d.capienza}</b> letti. Scegli i <b>${need}</b> da tenere: gli altri se ne andranno per sempre. Chi è fuori in missione resta per forza.</p>
    <div class="sqtieni">${L.map(c=>`<label><input type="checkbox" value="${c.id}" ${fisso(c)?'checked disabled':''}><span>${SQ_SPEC[c.spec]?SQ_SPEC[c.spec][0]:'🧑'} ${esc(c.nome)} · ❤️ ${Math.round(c.salute)}%${fisso(c)?' · in missione':''}</span></label>`).join('')}</div>
    <p class="sqconta" data-sqconta></p><button class="btn" data-sqok disabled>✅ Conferma</button>`,x=>{const body=x.querySelector('.sheet-body')||x;
    const box=[...body.querySelectorAll('.sqtieni input')],ok=body.querySelector('[data-sqok]'),conta=body.querySelector('[data-sqconta]');
    const paint=()=>{const n=box.filter(b=>b.checked).length;conta.textContent=`Scelti ${n} su ${need}`;ok.disabled=n!==need;};box.forEach(b=>b.onchange=paint);paint();
    ok.onclick=async()=>{const ids=box.filter(b=>b.checked).map(b=>+b.value);const via=L.filter(c=>!ids.includes(c.id)).map(c=>c.nome);
      if(!confirm(`Se ne andranno per sempre: ${via.join(', ')}.\n\nConfermi?`))return;ok.disabled=true;
      try{const{data,error}=await SB.rpc('world_squadra_tieni',{p_tieni:ids});if(error)throw error;toast(data.msg);}catch(e){toast('Non riuscito');}squadraSheet();};});}
function sq2DopoSalvato(d){const R=d.reclute||[];const r=R[R.length-1];
  if(r&&new Date(r.scade_at).getTime()-Date.now()>((d.cfg||{}).recluta_ore||24)*3600000-120000){sq2Recluta(d,r.id);return;}
  toast('🚑 Salvato! Non hai letti liberi: non può entrare nella squadra (4 letti per casa)');}

/* ===== SET-02c (migrazione 075): 🎒 chi parte in spedizione, 📻 Radio sulla durata =====
   world_sup_info.unita = superstite principale + Esploratori (stato libero / in_sped / ferito / fuori / senza_letto, casa,
   salute, cura). Ogni partenza world_sped_parti (scheda Spedizioni, posti, cassa…) con almeno un Esploratore reclutato
   passa da sp2Scegli (SB.rpc avvolta, zEvery 'esplorazioni') → world_sped_parti_unita(…, p_compagno) (null = tu).
   supCalc avvolta: durata × (1 − 5% × Radio). */
const _supCalcRadio=supCalc;supCalc=function(km){const c=_supCalcRadio.apply(this,arguments);try{const d=SUP.d||{};if(d.radio_pct!=null&&d.radio)c.min=Math.max(1,Math.round(c.min*(1-Math.min(3,d.radio)*d.radio_pct/100)));}catch(e){}return c;};
const SP2_ST={libero:['✅','pronto'],in_sped:['🎒','in spedizione'],ferito:['🩹','ferito: parte solo al 100%'],fuori:['⚔️','fuori in missione'],senza_letto:['🛏️','senza letto']};
function sp2Km(u,a){if(u.tipo==='io'){try{return supKm({lat:a.p_lat,lon:a.p_lon});}catch(e){return null;}}if(u.lat==null)return null;return Math.max(0.2,Math.round(trM(u.lat,u.lon,a.p_lat,a.p_lon)/10)/100);}
function sp2Scegli(a,orig){return new Promise(res=>{let fatto=false;const fine=r=>{if(fatto)return;fatto=true;res(r);};
  const paint=()=>{const d=SUP.d||{},U=d.unita||[],R=+d.raggio_km||0;
    const riga=(u,i)=>{const km=sp2Km(u,a),lont=km!=null&&R&&km>R;const st=u.tipo==='io'?(u.libero?SP2_ST.libero:['🎒','già fuori in spedizione']):(SP2_ST[u.stato]||['•',u.stato]);
      const ok=(u.tipo==='io'?u.libero:u.stato==='libero')&&!lont;const casa=u.tipo==='io'?'parte dalla casa scelta':(u.bid?sqCasa({bid:u.bid,vera:!!u.vera}):'senza casa');
      const torna=u.end_at&&new Date(u.end_at)>Date.now()?' · torna fra '+supLeft(u.end_at):u.end_at?' · tornato: raccogli':'';
      return`<div class="sp2u ${ok?'':'no'}"><span class="sqav">${u.tipo==='io'?'🧑':'🎒'}</span><div><b>${esc(u.nome)}</b>
        <small>${u.tipo==='io'?'Il tuo superstite':'Esploratore'} · ${esc(casa)}${km!=null?` · 📏 ${kmTxt(km)}`:''}</small>
        <small>${st[0]} ${st[1]}${torna}${u.salute!=null?` · ❤️ ${Math.round(u.salute)}%`:''}${lont?' · troppo lontano da qui':''}</small></div>
        ${ok?`<button class="btn small" data-sp2go="${i}">Parte</button>`:u.stato==='ferito'?`<button class="btn small ghost" data-sp2cura="${i}">🩹 Cura · 🥫 ${u.cura}</button>`:''}</div>`;};
    openSheet('🎒 Chi parte?',`<p>Destinazione: <b>${esc(a.p_nome||'posto')}</b>. Ogni spedizione la fa una persona sola: tu, o un 🎒 Esploratore della tua squadra (parte dalla casa dove dorme).</p>
      ${U.map(riga).join('')}${d.radio?`<p class="muted sp2r">📻 Radio livello ${d.radio}: durata −${d.radio*(d.radio_pct||5)}%</p>`:''}`,c=>{const b=c.querySelector('.sheet-body')||c;
      b.querySelectorAll('[data-sp2go]').forEach(x=>x.onclick=async()=>{const u=U[+x.dataset.sp2go];x.disabled=true;
        const r=await orig('world_sped_parti_unita',Object.assign({},a,{p_compagno:u.tipo==='io'?null:u.id}));fine(r);});
      b.querySelectorAll('[data-sp2cura]').forEach(x=>x.onclick=async()=>{const u=U[+x.dataset.sp2cura];x.disabled=true;
        try{const{data}=await orig('world_squadra_cura',{p_id:u.id,p_punti:null});toast(data&&data.msg||'Non riuscito');}catch(e){toast('Non riuscito');}
        await supLoad(true);paint();});});};
  paint();
  const t=setInterval(()=>{if(fatto){clearInterval(t);return;}if(!document.querySelector('#sheet.open')){clearInterval(t);fine({data:{ok:false,msg:'Spedizione annullata'},error:null});}},400);});}
zEvery(()=>{try{if(typeof SB==='undefined'||!SB||SB.__s2c||!SB.rpc)return;const o=SB.rpc.bind(SB);
  SB.rpc=async function(fn,a){if(fn==='world_sped_parti'&&a&&!a.__diretto){try{const d=await supLoad(true);if(d&&Array.isArray(d.unita)&&d.unita.some(u=>u.tipo==='compagno'))return await sp2Scegli(a,o);}catch(e){}}
    const r=await o.apply(this,arguments);try{if((fn==='world_sped_parti_unita'||fn==='world_sped_raccogli')&&r&&r.data&&r.data.ok){SQ.t=0;SUP.t=0;}}catch(e){}return r;};SB.__s2c=1;}catch(e){}},1000,'esplorazioni');
</script>
