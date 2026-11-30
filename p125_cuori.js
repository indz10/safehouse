<script>
/* ===== Fase 81 — ❤️ CUORI, 🏃 FUGA, 🩹 ZOMBIE FERITI (migrazione 066) =====
   Cuori del superstite (world_cuori_info): 3 + 1 ogni 5 gradi (max 6), uno torna ogni 30 min; perdere uno scontro = −1,
   scappare = 1 energia (senza energia −1 cuore). Senza cuori non si combatte: world_scontro_inizia rifiuta e qui si apre
   cuoriSheet (attesa o 💎 world_cuori_ricarica). Nella scheda dello zombie (arnCard avvolta) la riga .arncuori; nell'arena
   (arnApri avvolta) i cuori accanto al nome e "🩹 ferito" sullo zombie che ha ancora la vita lasciata l'altra volta
   (world_zombie_feriti). Nel risultato (arnFine avvolta) i cuori rimasti. */
const CU={d:null,t:0};
function cuHTML(c){if(!c)return'';const n=+c.cuori||0,m=+c.max||n;return`<span class="cuh" aria-label="${n} cuori su ${m}">${'❤️'.repeat(n)}${'🖤'.repeat(Math.max(0,m-n))}</span>`;}
function cuMin(c){return Math.max(1,Math.ceil((+c.prossimo_s||0)/60));}
async function cuLoad(forza){if(!forza&&CU.d&&Date.now()-CU.t<15000)return CU.d;try{const{data,error}=await SB.rpc('world_cuori_info');if(error)throw error;if(data&&data.ok){CU.d=data;CU.t=Date.now();}}catch(e){}return CU.d;}
async function cuoriSheet(dopo){const c=await cuLoad(true);if(!c){toast('I cuori arrivano dopo l’aggiornamento del server (blocco SQL 066)');return;}
  const pieni=c.cuori>=c.max;
  openSheet('❤️ I tuoi cuori',`<div class="cubox">${cuHTML(c)}<b>${c.cuori}/${c.max} cuori</b><small>${pieni?'Sono tutti pieni: puoi combattere':`Il prossimo torna fra ${cuMin(c)} min · uno ogni ${c.ricarica_min} min`}</small></div>
    <p class="muted" style="font-size:13px">Ogni scontro perso costa 1 ❤️. Scappare costa 1 energia (se non ne hai, 1 ❤️). Senza cuori non puoi combattere finché non tornano. Ogni 5 gradi del superstite hai un cuore in più (massimo 6).</p>
    ${pieni?'':`<button class="btn wide" data-curic>💎 Riempili adesso · 💎 ${c.costo}</button>`}`,box=>{
    const b=box.querySelector('[data-curic]');if(b)b.onclick=async()=>{b.disabled=true;try{const{data,error}=await SB.rpc('world_cuori_ricarica');if(error)throw error;toast(data.msg);
      if(data.ok){CU.t=0;try{if(typeof gemLoad==='function')gemLoad();}catch(e){}closeSheet();if(typeof dopo==='function')dopo();else cuoriSheet();}
      else if(data.gemme_poche&&typeof gemSheet==='function'){closeSheet();gemSheet();}else b.disabled=false;}catch(e){toast('Non riuscito');b.disabled=false;}};});}
/* scheda dello zombie: cuori in cima; senza cuori i tasti per combattere sono spenti */
const _arnCard81=arnCard;arnCard=async function(z){const r=await _arnCard81.apply(this,arguments);try{const box=document.querySelector('#sheet.open .sheet-b');if(!box||box.querySelector('.arncuori'))return r;
    const c=await cuLoad(true);if(!c||!box.isConnected)return r;const zero=c.cuori<=0;
    box.insertAdjacentHTML('afterbegin',`<button class="arncuori ${zero?'zero':''}" data-cuopen>${cuHTML(c)}<small>${zero?`Niente cuori: il prossimo fra ${cuMin(c)} min · tocca per ricaricare`:c.cuori<c.max?`il prossimo fra ${cuMin(c)} min`:'pronto a combattere'}</small></button>`);
    box.querySelector('[data-cuopen]').onclick=()=>{window.SHEET_BACK={t:'‹ Zombie',fn:()=>arnCard(z)};cuoriSheet(()=>arnCard(z));};
    if(zero)box.querySelectorAll('[data-arnp],[data-arns],[data-arne],[data-arnvai]').forEach(b=>{b.disabled=true;b.title='Niente cuori';});}catch(e){}return r;};
/* senza cuori il server rifiuta l'inizio: si apre la scheda dei cuori */
zEvery(()=>{try{if(typeof SB==='undefined'||!SB||SB.__cu81||!SB.rpc)return;const o=SB.rpc.bind(SB);
  SB.rpc=async function(fn){const r=await o.apply(this,arguments);try{if(fn==='world_scontro_inizia'&&r&&r.data&&!r.data.ok&&r.data.cuori){CU.d=Object.assign({},CU.d||{},r.data.cuori);setTimeout(()=>cuoriSheet(),400);}
    if((fn==='world_scontro_fine'||fn==='world_scontro_inizia')&&r&&r.data&&r.data.cuori){CU.d=Object.assign({},CU.d||{},r.data.cuori);CU.t=Date.now();}}catch(e){}return r;};SB.__cu81=1;}catch(e){}},1000,'cuori');
/* arena: cuori accanto al nome, zombie ferito */
const _arnApri81=arnApri;arnApri=function(d){const r=_arnApri81.apply(this,arguments);try{const A=document.getElementById('arena');if(!A)return r;
    const me=A.querySelector('.arnhp.me b');if(me&&d.cuori&&!A.querySelector('.arncu'))me.insertAdjacentHTML('afterend',`<span class="arncu">${cuHTML(d.cuori)}</span>`);
    const zs=A.querySelector('.arnhp.z small');if(zs&&d.zombie&&d.zombie.vita0&&!A.querySelector('.arnfer'))zs.insertAdjacentHTML('afterbegin',`<span class="arnfer">🩹 ferito ${Math.round(d.zombie.vita/d.zombie.vita0*100)}% · </span>`);}catch(e){}return r;};
/* risultato: cuori rimasti */
const _arnFine81=arnFine;arnFine=async function(esito){const r=await _arnFine81.apply(this,arguments);try{const rc=document.querySelector('#arena .arnres .arnrc');if(rc&&CU.d&&!rc.querySelector('.arnrescu')){
    const c=CU.d;rc.querySelector('.disp').insertAdjacentHTML('afterend',`<p class="arnrescu">${cuHTML(c)} ${c.cuori<=0?`<small>Niente cuori: il prossimo fra ${cuMin(c)} min</small>`:''}</p>`);}}catch(e){}return r;};
</script>
