<script>
/* ===== Fase 83 — 🐕 BRANCHI, 🧟 GRUPPI, 🪺 NIDI (migrazione 069) =====
   Ogni zombie del mondo è un incontro deciso dal server (world_zombie_vicini: inc, n, lista, fatti):
   singolo, 🐕 branco di cani (2–3), 🧟 gruppo in strada (2–4), 🪺 nido (4–6, l'ultimo è il capo).
   1) individuazione: numero sui segnaposti (Lente .zmobj, mappa .lm-zm, mappa del Gioco) con data-incn;
   2) raggiungimento: come prima (di persona, superstite, superstite guidato);
   3) presentazione: riquadro .incbox in cima alla scheda dello zombie (arnCard avvolta) con chi c'è, in ordine;
   4) combattimento: uno alla volta (in arena "2/5" accanto allo zombie, arnApri avvolta);
   5) risultato: fra uno e l'altro .incnext con ❤️, ⚔️ Continua (world_scontro_inizia) e 🏃 Fuggi (world_incontro_fuggi,
      1 energia; i premi restano); ripulito tutto → .incrip col premio dell'incontro (arnFine avvolta).
   I risultati del server arrivano da SB.rpc avvolta (INC.info, INC.fine). */
const INC={info:{},fine:null,inizia:null};
const INC_K={singolo:['🧟','Zombie'],branco:['🐕','Branco di cani'],gruppo:['🧟','Gruppo in strada'],nido:['🪺','Nido di zombie']};
function incIc(t){return(typeof ZM_T!=='undefined'&&(ZM_T[t]||[])[0])||'🧟';}
function incNome(t){return(typeof ZM_N!=='undefined'&&ZM_N[t])||'Zombie';}
function incTesto(inc,n){return inc==='branco'?`${n} cani zombie`:inc==='nido'?`${n} zombie, l’ultimo è il capo`:`${n} zombie`;}
zEvery(()=>{try{if(typeof SB==='undefined'||!SB||SB.__inc83||!SB.rpc)return;const o=SB.rpc.bind(SB);
  SB.rpc=async function(fn,a){const r=await o.apply(this,arguments);try{const d=r&&r.data;
    if(fn==='world_scontro_info'&&d&&d.ok&&a)INC.info[a.p_zid]=d;
    if(fn==='world_scontro_fine'&&d)INC.fine=d;if(fn==='world_scontro_inizia'&&d&&d.ok)INC.inizia=d;
    if(fn==='world_zombie_vicini'&&d&&d.L)setTimeout(incSegna,50);}catch(e){}return r;};SB.__inc83=1;}catch(e){}},1000,'incontri');
/* 1) quanti sono: sui segnaposti */
function incResto(z){return Math.max(1,(+z.n||1)-(+z.fatti||0));}
function incSegna(){try{(ZM.L||[]).forEach(z=>{if(z.k!=='zombie'||!(z.n>1))return;const t=(z.inc==='nido'?'🪺':'×')+incResto(z);
    const a=ZM.els&&ZM.els.get(z.id);if(a&&a.dataset.incn!==t){a.dataset.incn=t;a.classList.add('incz',z.inc);}
    const m=ZM.mk&&ZM.mk.get(z.id);const e=m&&m.getElement&&m.getElement();if(e&&e.dataset.incn!==t){e.dataset.incn=t;e.classList.add('incz',z.inc);}});}catch(e){}}
const _zmRender83=zmRender;zmRender=function(){const r=_zmRender83.apply(this,arguments);incSegna();return r;};
const _zmMarks83=zmMarks;zmMarks=function(){const r=_zmMarks83.apply(this,arguments);incSegna();return r;};
const _gmDraw83=gmDraw;gmDraw=function(s){const r=_gmDraw83.apply(this,arguments);try{const x=GM.ctx;if(!x||!GM.map)return r;const dp=GM.dp||1;x.setTransform(dp,0,0,dp,0,0);
    (ZM.L||[]).forEach(z=>{if(z.preso||z.k!=='zombie'||!(z.n>1))return;const p=gmXY(z.lat,z.lon);const q=gmScr(p[0],p[1]);const t=(z.inc==='nido'?'🪺':'×')+incResto(z);
      x.font='bold 12px system-ui';const w=x.measureText(t).width+10;const X=q[0]+12,Y=q[1]-30;x.fillStyle=z.inc==='nido'?'#7a1f9c':'#b3261e';x.strokeStyle='#111';x.lineWidth=2;
      x.beginPath();x.roundRect?x.roundRect(X-w/2,Y-9,w,18,9):x.rect(X-w/2,Y-9,w,18);x.fill();x.stroke();x.fillStyle='#fff';x.textAlign='center';x.textBaseline='middle';x.fillText(t,X,Y);x.textBaseline='alphabetic';});}catch(e){}return r;};
/* 3) presentazione dell'incontro nella scheda dello zombie */
function incBoxHTML(I){const n=+I.n||1;if(n<2)return'';const k=INC_K[I.inc]||INC_K.gruppo;const sq=+I.seq||1;const L=I.lista||[];
  return`<div class="incbox ${I.inc}"><div class="inct"><b>${k[0]} ${k[1]}</b><small>${incTesto(I.inc,n)} · si affrontano uno alla volta</small></div>
    <div class="incfila">${L.map((t,i)=>`<span class="${i<sq-1?'fatto':i===sq-1?'ora':''} ${I.inc==='nido'&&i===n-1?'capo':''}" title="${esc(incNome(t))}">${i<sq-1?'✅':incIc(t)}${I.inc==='nido'&&i===n-1?'<i>👑</i>':''}</span>`).join('')}</div>
    ${sq>1?`<p class="incrip2">${I.riprendi?'🔁 Riprendi':'⚔️ Tocca'} all’avversario ${sq} di ${n}: quelli già battuti restano battuti.</p>`:''}
    <small class="muted">❤️ Usi i cuori che hai: ogni sconfitta ne costa 1 e poi riparti da lì. Fra uno e l’altro scegli: continuare o fuggire (🔋 1, i premi restano). Ripulito tutto: premio in più.</small></div>`;}
const _arnCard83=arnCard;arnCard=async function(z){const r=await _arnCard83.apply(this,arguments);try{const I=(INC.info[z&&z.id]||{}).incontro;if(!I||!(I.n>1))return r;
    const box=document.querySelector('#sheet.open .sheet-b');const card=box&&box.querySelector('.arncard');if(!card||box.querySelector('.incbox'))return r;
    card.insertAdjacentHTML('beforebegin',incBoxHTML(I));}catch(e){}return r;};
/* 4) in arena: quale avversario */
const _arnApri83=arnApri;arnApri=function(d){const r=_arnApri83.apply(this,arguments);try{const I=d&&d.incontro;if(I&&I.n>1){const A=document.getElementById('arena');const zs=A&&A.querySelector('.arnhp.z small');
    if(zs&&!A.querySelector('.incseq'))zs.insertAdjacentHTML('afterbegin',`<span class="incseq">${(INC_K[I.inc]||INC_K.gruppo)[0]} ${I.seq}/${I.n}${d.zombie&&d.zombie.capo?' 👑':''} · </span>`);}}catch(e){}return r;};
/* 5) fra uno e l'altro: continua o fuggi; alla fine il premio dell'incontro */
function incPremi(p){return`<div class="arnpremi">${p.xp?`<span>⭐ +${p.xp} XP</span>`:''}${p.legno?`<span>🪵 +${p.legno}</span>`:''}${p.cibo?`<span>🥫 +${p.cibo}</span>`:''}${p.carb?`<span>⛽ +${p.carb}</span>`:''}${p.mattoni?`<span>🧱 +${p.mattoni}</span>`:''}${p.gemme?`<span>💎 +${p.gemme}</span>`:''}</div>`;}
const _arnFine83=arnFine;arnFine=async function(esito){const id=ARN.g&&ARN.g.id;INC.fine=null;const r=await _arnFine83.apply(this,arguments);try{const F=INC.fine;
    const rc=document.querySelector('#arena .arnres .arnrc');if(!F||!rc)return r;const ch=rc.querySelector('[data-arnchiudi]');
    if(F.ripulito&&!rc.querySelector('.incrip')){const k=INC_K[F.ripulito.inc]||INC_K.gruppo;
      (ch||rc).insertAdjacentHTML('beforebegin',`<div class="incrip"><b>${k[0]} ${F.ripulito.inc==='nido'?'Nido ripulito!':F.ripulito.inc==='branco'?'Branco abbattuto!':'Gruppo abbattuto!'}</b><small>Hai battuto tutti e ${F.ripulito.n}: premio dell’incontro</small>${incPremi(F.ripulito)}</div>`);}
    const A=F.avanti;if(A&&id&&!rc.querySelector('.incnext')){const c=(typeof CU!=='undefined'&&CU.d)||F.cuori||{};const cu=+c.cuori||0;const fe=+A.fuga_energia||1;const en=+A.energia||0;
      (ch||rc).insertAdjacentHTML('beforebegin',`<div class="incnext"><b>Prossimo: ${A.seq} di ${A.n}</b><div class="incprox"><span>${esc(A.ic||'🧟')}</span><div><b>${A.capo?'👑 Capo: ':''}${esc(A.nome||'')}</b><small>${typeof ZM_RAR!=='undefined'?ZM_RAR[A.rar]||'':''}</small></div></div>
        <small>${typeof cuHTML==='function'?cuHTML(c):''} ${cu<=0?'Niente cuori: per continuare aspetta o ricaricali':`hai ${cu} ${cu===1?'cuore':'cuori'}`}</small>
        <div class="incbtns"><button class="btn" data-incgo ${cu<=0?'disabled':''}>⚔️ Continua</button><button class="btn ghost" data-incvia>🏃 Fuggi · 🔋 ${fe}</button></div>
        <small class="muted" data-incen>Energia: ne hai ${en}${en<fe?' · senza energia la fuga costa 1 ❤️':''}. Fuggendo tieni i premi di chi hai già battuto; il gruppo resta lì fino alla fine dell’ora.</small></div>`);
      if(ch){ch.textContent='Più tardi (resta pronto 15 min)';ch.classList.add('ghost');}
      const go=rc.querySelector('[data-incgo]');go.onclick=()=>{go.disabled=true;arnChiudi();arnVai(id,A.ic);};
      const via=rc.querySelector('[data-incvia]');via.onclick=async()=>{via.disabled=true;go.disabled=true;let d=null;
        try{const{data,error}=await SB.rpc('world_incontro_fuggi',{p_id:id});if(error)throw error;d=data;}catch(e){toast('Non riuscito: riprova');via.disabled=false;go.disabled=false;return;}
        toast(d.msg);if(d.ok){try{if(d.cuori&&typeof CU!=='undefined'){CU.d=Object.assign({},CU.d||{},d.cuori);CU.t=Date.now();}}catch(e){}
          const nx=rc.querySelector('.incnext');nx.innerHTML=`<b>🏃 Sei fuggito</b><small>${esc(d.msg)}</small>`;if(ch)ch.textContent='Chiudi';try{zmLoad(true);}catch(e){}arnMiei(true);}else{via.disabled=false;go.disabled=false;}};}}catch(e){}return r;};
</script>
