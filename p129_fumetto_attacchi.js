<script>
/* ===== Fase 85 — 📖 FUMETTO DEGLI ATTACCHI TRA SUPERSTITI (nessun SQL) =====
   Come il fumetto dell'orda (p30, stesse classi .fpan/.fsfx/.fcap in #fumetto), ma per un attacco risolto (storico di
   world_attacchi_miei, PVP.d.storico): 1) la partenza (chi attacca, squadra d'alleanza), 2) la difesa (forza della casa,
   🛡️ rinforzi arrivati in tempo), 3) l'impatto (⚔️ attacco contro 🛡️ difesa, il rapporto e il caso del server),
   4) il risultato dal punto di vista di chi guarda (bottino o scorte perse, danni, casa conquistata o crollata).
   Tutti i numeri vengono dall'esito vero (x.esito), nessuno è inventato. Esiti nuovi: pvpNuovi (riscritta) mostra prima il
   fumetto e poi il riepilogo di sempre (pvpRiepilogo); nel riepilogo il tasto 📖 Guarda il fumetto (pvpRiepilogo avvolta). */
function pfNum(n){return Math.round(+n||0).toLocaleString('it-IT');}
function pfMe(){try{if(typeof svAvatar==='function'&&typeof SV!=='undefined'&&SV.d&&SV.d.avatar)return svAvatar(SV.d.avatar,false);}catch(e){}return'<span class="pfic">🧑</span>';}
function pfLoot(l){try{return pvpLoot(l);}catch(e){return'';}}
function pfHTML(x){const e=x.esito||{};const k=+e.esito||0;const io=x.io==='att';const vinto=io?k>0:k<=0;const alt='@'+esc(x.altro||'superstite');
  const sq=Array.isArray(e.squadra)&&e.squadra.length>1?e.squadra:null;
  const chiAtt=io?(sq?`La squadra ${esc(x.alleanza||'')}`:'Tu'):alt;const chiDif=io?alt:'la tua casa';
  const fig=n=>Array.from({length:Math.min(5,n)},(_,i)=>`<span class="pfic" style="--d:${i*.12}s">${['🧔','👩','🧑‍🦰','👨','🧑'][i]}</span>`).join('');
  const p1=`<div class="fpan pf1"><svg viewBox="0 0 300 200" preserveAspectRatio="xMidYMid slice" class="fsvg"><rect width="300" height="200" fill="#2a2150"/>${speedLines(260,100,30,300,200)}</svg>
    <div class="pfgrp">${io?pfMe():'<span class="pfic">🥷</span>'}${sq?fig(sq.length-1):''}</div>
    <div class="fcap">⚔️ ${io&&!sq?'Parti':chiAtt+' parte'} all’attacco${sq?` · ${sq.length} superstiti`:''}</div><div class="fsfx s1">VIA!</div></div>`;
  const ri=+e.rinf_n||0;
  const p2=`<div class="fpan pf2"><svg viewBox="0 0 300 300" preserveAspectRatio="xMidYMid slice" class="fsvg"><rect width="300" height="300" fill="#1c3a4a"/>${speedLines(150,150,26,300,300)}</svg>
    <div class="pfgrp"><span class="pfic big">🏠</span>${ri?fig(ri):''}</div>
    <div class="fcap">🛡️ ${io?alt+' si difende':'La tua casa si difende'}</div>${ri?`<div class="fcap b">${ri} ${ri==1?'squadra':'squadre'} di rinforzo · +${pfNum(e.rinf)}</div>`:'<div class="fcap b">Nessun rinforzo</div>'}</div>`;
  const p3=`<div class="fpan pf3"><svg viewBox="0 0 300 300" class="fsvg"><rect width="300" height="300" fill="#3b2f6e"/>${speedLines(150,150,40,300,300)}<g class="fbam">${burst(150,140,70,k>0?'CRASH!':'STOP!',k>0?'#d7263d':'#7cf0ff',-8,34)}</g></svg>
    <div class="fcap">⚔️ ${pfNum(e.att)} contro 🛡️ ${pfNum(e.dif)}</div><div class="fcap b">Rapporto ${String(e.r||0).replace('.',',')}${e.caso?` · caso ${(e.caso>0?'+':'')+Math.round(e.caso*100)}%`:''}</div></div>`;
  const righe=[];
  if(k>0){if(io&&x.mia)righe.push(`🎒 La tua parte: ${pfLoot(x.mia)}`);else if(e.loot)righe.push(`${io?'🎒 Bottino':'📦 Scorte perse'}: ${pfLoot(e.loot)}`);
    if(e.danno)righe.push(`🔨 Difese ${io?'nemiche':'tue'} danneggiate: −${e.danno}`);
    if(e.conquistata)righe.push(`🏴 ${io?'Casa conquistata':'Ti hanno conquistato la casa'}: ora è di @${esc(e.nuovo_nick||'')}`);
    else if(e.crollata)righe.push(`💥 ${io?'La sua casa è crollata':'La tua casa è crollata'}`);}
  else righe.push(io?'Le difese hanno retto: niente bottino':'Le tue difese hanno retto!');
  const titolo=io?PVP_ESITO[k]:PVP_PERSO[k];
  const p4=`<div class="fpan p4 ${vinto?'ok':'ko'} pf4"><svg viewBox="0 0 400 220" preserveAspectRatio="xMidYMid slice" class="fsvg"><rect width="400" height="220" fill="${vinto?'#1f5538':'#5a1620'}"/>${speedLines(200,110,30,400,220)}</svg>
    <div class="fsfx ${vinto?'win':'lose'}">${vinto?'VITTORIA!':'SCONFITTA!'}</div><div class="fcap">${esc(titolo||'')}</div><div class="fcap b pfris">${righe.map(r=>`<span>${r}</span>`).join('')}</div></div>`;
  return{html:`<div class="fpage">${p1}<div class="frow">${p2}${p3}</div>${p4}</div>`,vinto};}
function pvpFumetto(x,onEnd){const old=document.getElementById('fumetto');if(old)old.remove();
  try{const v=JSON.parse(localStorage.getItem('zsh_pvp_visti')||'[]');if(!v.includes(x.id)){v.push(x.id);localStorage.setItem('zsh_pvp_visti',JSON.stringify(v.slice(-60)));}}catch(er){}
  const H=pfHTML(x);const io=x.io==='att';
  document.body.insertAdjacentHTML('beforeend',`<div id="fumetto" class="pvpfu ${H.vinto?'held':'fell'}"><div class="ftop"><b>⚔️ ${io?'IL TUO ATTACCO':'ATTACCO A CASA TUA'}</b><span>${io?'contro':'da'} @${esc(x.altro||'')}</span><button data-fx>✕</button></div>${H.html}
    <div class="fbot"><button class="btn" data-fx2>📋 Riepilogo</button></div></div>`);
  const F=document.getElementById('fumetto');const P=[...F.querySelectorAll('.fpan')];let k=0;try{setMusic('battle');}catch(e){}
  const next=()=>{if(k<P.length){P[k].classList.add('in');try{if(k===2&&typeof vibe==='function')vibe();sfx&&sfx(k===3?(H.vinto?'win':'lose'):'hit');}catch(e){}k++;if(k<P.length)F._t=setTimeout(next,k===1?1300:1500);else F.classList.add('done');}};
  F._t=setTimeout(next,200);F.addEventListener('click',e=>{if(e.target.closest('button'))return;clearTimeout(F._t);while(k<P.length){P[k].classList.add('in');k++;}F.classList.add('done');});
  const close=w=>{clearTimeout(F._t);F.remove();try{setMusic('app');}catch(e){}if(onEnd)onEnd(w);};
  F.querySelector('[data-fx]').onclick=()=>close('x');F.querySelector('[data-fx2]').onclick=()=>close('ok');}
/* riepilogo: tasto per (ri)vedere il fumetto */
const _pvpRiep85=pvpRiepilogo;pvpRiepilogo=function(x){const r=_pvpRiep85.apply(this,arguments);try{if(x&&x.stato!=='annullato'&&x.esito){const c=document.querySelector('#sheet.open .sheet-b');
    if(c&&!c.querySelector('[data-pfgo]')){c.insertAdjacentHTML('afterbegin','<button class="btn small ghost pfgo" data-pfgo>📖 Guarda il fumetto</button>');c.querySelector('[data-pfgo]').onclick=()=>{closeSheet();pvpFumetto(x,()=>_pvpRiep85(x));};}}}catch(e){}return r;};
/* esiti nuovi: prima il fumetto, poi il riepilogo */
pvpNuovi=function(){const d=PVP.d;if(window.__noHello&&!window.__pvpPop)return;if(!d||document.querySelector('#sheet.open')||document.getElementById('lente')||document.getElementById('fumetto')||document.getElementById('arena'))return;
  try{const ov=JSON.parse(localStorage.getItem('zsh_orda_visti')||'[]');const no=(PVP.or||[]).find(o=>o.esito>0&&!ov.includes(o.slot)&&Date.now()-new Date(o.quando)<24*3600e3);if(no){ordaRiepilogo(no);return;}}catch(e){}let v=[];try{v=JSON.parse(localStorage.getItem('zsh_pvp_visti')||'[]');}catch(e){}
  const n=(d.storico||[]).find(x=>!v.includes(x.id)&&x.stato==='risolto'&&Date.now()-new Date(x.quando)<48*3600e3);if(n)pvpFumetto(n,()=>pvpRiepilogo(n));};
</script>
