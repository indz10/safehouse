<script>
/* =========================================================
   🏢 IL CONDOMINIO CON PIÙ GIOCATORI (migrazione 013, scelte di Alessandro 14/11)
   - difese comuni: il bonus vale solo per chi ha versato negli ultimi 30 giorni (avviso se non hai versato)
   - 🏅 Amministratore: chi ha versato di più nel mese; elenco di chi ha versato
   - vicini di altri appartamenti: alleati per forza (dalla migrazione 059 non si rompe più)
   Chiamata: cdExtra(box) da abitMount (p55) dopo il riquadro delle difese.
   ========================================================= */
const CDI={d:null,t:0};
async function cdLoad(force){if(!S.user||typeof SB==='undefined'||!SB)return null;if(!force&&CDI.d&&Date.now()-CDI.t<30000)return CDI.d;
  try{const{data,error}=await SB.rpc('world_condo_info');if(error)throw error;CDI.d=data;CDI.t=Date.now();}catch(e){CDI.d=null;}return CDI.d;}
function cdVicinoHTML(v){return`<div class="cdv ${v.rotto?'rotto':''}"><span class="sav">${esc((v.nick||'?')[0].toUpperCase())}</span><div><b>@${esc(v.nick||'')}</b><small>${v.unit?'interno '+esc(v.unit)+' · ':''}${v.rotto?(v.rotto_da_me?'😈 hai rotto tu: siete rivali':'😈 ha rotto con te: siete rivali'):'🤝 alleati per forza'}${v.pace_chiesta?' · 🕊️ pace proposta':''}</small></div>
</div>`;}
async function cdExtra(b,redo){const p=b&&b.querySelector('.cdpan');if(!p)return;const d=await cdLoad(true);if(!d||!d.ok)return;
  const ad=d.admin;const vers=d.versati||[];
  p.insertAdjacentHTML('afterbegin',`<div class="cdadm">${ad?`<span>🏅</span><div><b>Amministratore: @${esc(ad.nick||'')}</b><small>ha versato 🧱 ${wNum(ad.tot)} negli ultimi 30 giorni${ad.user_id===S.user.id?' · sei tu!':''}<br>L’amministratore ha le difese comuni <b>doppie</b> sulla sua casa e riceve il <b>10%</b> di ogni versamento degli altri.</small></div>`:'<span>🏅</span><div><b>Nessun amministratore</b><small>Chi versa di più nel mese diventa amministratore del palazzo: difese comuni doppie sulla sua casa e il 10% di ogni versamento degli altri.</small></div>'}</div>
    ${d.me_tot>0?`<p class="cdok">✅ Hai versato 🧱 ${wNum(d.me_tot)} nel mese: le difese comuni proteggono la tua casa (+${d.bonus}).</p>`:'<p class="cdko">⚠️ Non hai versato nel mese: le difese del palazzo <b>non proteggono</b> la tua casa. Basta versare almeno 🧱 10.</p>'}`);
  if(vers.length>1)p.insertAdjacentHTML('beforeend',`<small class="muted">Classifica del mese: ${vers.map((v,i)=>`${i===0?'🏅':''}@${esc(v.nick||'')} ${wNum(v.tot)}`).join(' · ')}</small>`);
  if((d.vicini||[]).length){p.insertAdjacentHTML('beforeend',`<h4 class="hh" style="margin-top:10px">🚪 I vicini del palazzo</h4><div class="cdvs">${d.vicini.map(cdVicinoHTML).join('')}</div>`);}}
</script>
