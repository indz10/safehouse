<script>
/* =========================================================
   🧪 PRIMA PASSATA (migrazione 078) — correzioni da provare su iPhone
   2) 🔋 Energia sempre visibile: nella barra delle scorte della mappa e in cima a ogni scheda (.zrbar), stessa fonte
      del server (world_sup_info: energia, energia_max, prossima_s); si aggiorna dopo ogni azione e al ritorno dai giochi.
   3) ⚔️ Rientro dall'arena: arnApri salva centro/zoom/inclinazione/direzione delle mappe; arnChiudi aspetta che lo
      schermo abbia le misure definitive, fa resize() e rimette la vista UNA volta (mvRipristina); il GPS non la sposta.
   4) 📍 Vista: la mappa ordinaria parte da dove sei (GPS, col tuo consenso); "🗺️ Portami lì" da Le mie case apre la
      vista visita (barra .mvvis "↩ Torna da me"); le notifiche delle case aprono il dettaglio senza spostare la mappa.
      🏷️ Nomi delle case (world_case_nomi): myHouses avvolta mette label = nome (o "Casa tua"/"Casa N") e loc = località
      (trovata una volta da OpenStreetMap e salvata sul server); ✏️ Rinomina in Le mie case e dopo l'acquisto.
   5) 🔎 Cerca: 📍 Geolocalizzami (con i motivi se non va), attività per nome (Photon, anche in parte) e per categoria
      (OpenStreetMap/Overpass), distanza da te o dal centro della mappa, segnaposto .lm-cerca sul risultato.
   6) 🛡️ Tenuta: "Cosa conta nella %" nella pagina della casa (solo voci calcolate dal server), Le mie case distingue
      la % della prossima orda dall'esito dell'ultima; la minaccia si ricarica quando finisce un cantiere.
   7) 🔴 Numeri rossi: dopo ogni azione riuscita si ricaricano insieme missioni, superstite, richieste e messaggi;
      il tasto Superstite non conta due volte la stessa spedizione tornata.
   8) 🚨 Eventi: evtSheet con world_evento_info (📷 Lente se sei sul posto, 🎒 Invia superstite dalla casa scelta che
      lo copre → world_evento_azione_da); posizione per gli avvisi (world_posizione_set, solo se precisa);
      notifica "vicino a te" → Lente aperta su quell'evento (?lente=1&evt=); 🗑️ togli una notifica / le vecchie.
   ========================================================= */
const VMP={mode:'ord',vis:null,vista:null,map:null,mosso:false,asked:false,neg:false,err:null,ripr:0,arena:null,posP:null,posT:0,posNo:false,gmap:null};
const ZRB={sig:''};
const CN={m:{},t:0,loc:{},busy:false};
const rpcNome=a=>String(a&&a[0]||'');
/* Nominatim chiede al massimo una richiesta al secondo: tutte le chiamate dell'app vanno in fila (anche quelle dei moduli di prima) */
(()=>{if(!window.fetch||window.fetch.__nom)return;const of=window.fetch.bind(window);let coda=Promise.resolve(),ult=0;
  const f=function(u){const url=typeof u==='string'?u:(u&&u.url)||'';if(!/nominatim\.openstreetmap\.org/.test(url))return of.apply(window,arguments);const a=arguments;
    const p=coda.then(()=>new Promise(r=>setTimeout(r,Math.max(0,1100-(Date.now()-ult))))).then(()=>{ult=Date.now();return of.apply(window,a);});coda=p.catch(()=>{});return p;};
  f.__nom=1;window.fetch=f;})();

/* ---------- 🔋 2) energia nella barra ---------- */
function zrEn(){const d=(typeof SUP!=='undefined'&&SUP.d)||null;if(!d||d.energia==null)return null;
  const max=+d.energia_max||0,en=+d.energia||0;const s=Math.max(0,(+d.prossima_s||0)-Math.round((Date.now()-(SUP.t||Date.now()))/1000));return{en,max,s};}
function zrEnHTML(){const e=zrEn();if(!e)return'';const pieno=e.en>=e.max;
  return`<span class="zren ${e.en<=0?'zero':''}" title="Energia">🔋 ${e.en}/${e.max}${!pieno&&e.s>0?`<small>+1 ${e.s>=60?Math.ceil(e.s/60)+'′':e.s+'″'}</small>`:''}</span>`;}
function zrHTML(){if(!S.user||typeof RES==='undefined'||!RES.d)return'';const d=RES.d;
  return`<div class="zrbar" aria-label="Le tue scorte">${zrEnHTML()}<span>🧱 ${wNum(typeof trrMat==='function'?trrMat():(d.mattoni||0))}</span><span>🪵 ${wNum(d.legno||0)}</span><span>🥫 ${wNum(d.cibo||0)}</span><span>⛽ ${wNum(d.carb||0)}</span></div>`;}
const _trrScorteP1=trrScorteHTML;trrScorteHTML=function(){const h=_trrScorteP1.apply(this,arguments);if(!h)return h;
  return h.replace('<button class="mwres" data-trres aria-label="Le tue scorte">','<button class="mwres" data-trres aria-label="Le tue scorte">'+zrEnHTML());};
/* in cima a ogni scheda (resta visibile scorrendo: .sheet-h è "sticky") */
function zrSheet(){const sh=document.querySelector('#sheet.open .sheet-h');if(!sh)return;const h=zrHTML();let b=sh.querySelector('.zrbar');
  if(!h){if(b)b.remove();return;}if(!b){sh.insertAdjacentHTML('beforeend',h);return;}if(b.outerHTML!==h)b.outerHTML=h;}
const _openSheetP1=openSheet;openSheet=function(){const r=_openSheetP1.apply(this,arguments);try{zrSheet();}catch(e){}return r;};
function zrPaint(){try{zrSheet();}catch(e){}
  try{document.querySelectorAll('.mwres').forEach(b=>{const v=b.querySelector('.zren');const h=zrEnHTML();if(!h){if(v)v.remove();return;}if(!v)b.insertAdjacentHTML('afterbegin',h);else if(v.outerHTML!==h)v.outerHTML=h;});}catch(e){}}
zEvery(()=>{if(document.hidden||!S.user)return;const e=zrEn();
  /* ricarica quando arriva la prossima energia (stessa fonte del server) */
  if(e&&e.en<e.max&&e.s<=0&&Date.now()-(SUP.t||0)>8000){try{p1Sup().then(zrPaint);}catch(x){}}
  zrPaint();},1000,'energia-barra');

/* ---------- 🔴 7) numeri rossi: tutto insieme dopo un'azione ---------- */
const P1_LETTURE=/(_info|_list|_lista|_miei|_mie|_vicini|_vicino|_qui$|_get|_stato|_dove|_cfg|threads|world_missioni|world_mine|world_threats|world_eventi_|feed_list|_nomi$|world_find|_view$|_info2|_cerca|_profilo|world_quote|world_shape|world_posizione_set|_rank|_classifica|world_raid_status|_pending|world_resources|_extra$|world_sup_extra|world_zombipedia|_tick$)/;
/* FLUIDITÀ: le letture fatte dal ricaricamento stesso non lo fanno ripartire (prima world_ally_pending e world_resources,
   scambiate per azioni, lo facevano ripartire all'infinito: 12 chiamate al secondo e tasti che restavano "in attesa") */
let P1IN=0;
let P1RT=0;
function p1Sup(){SUP.t=0;return supLoad(true);}
function p1Aggiorna(){clearTimeout(P1RT);P1RT=setTimeout(async()=>{if(!S.user)return;const nc=(MIS.L||[]).filter(m=>m.tipo==='cantiere').length;
  P1IN=Date.now();try{MIS.t=0;REQ.t=0;RES.t=0;await Promise.all([misLoad(true),p1Sup(),reqLoad(true),resLoad(true)].map(p=>Promise.resolve(p).catch(()=>{})));}catch(e){}
  setTimeout(()=>{P1IN=0;},300);
  /* un cantiere finito (restauro o potenziamento): la % della casa cambia → minaccia ricaricata */
  try{if((MIS.L||[]).filter(m=>m.tipo==='cantiere').length<nc&&typeof thrLoad==='function'){THR.t=0;thrLoad(true);}}catch(e){}
  try{sbPaint();}catch(e){}try{muPaint();}catch(e){}zrPaint();},500);}
/* tasto Superstite: le spedizioni tornate sono già in misPronte (world_missioni): non contarle due volte */
const _sbBadgesP1=sbBadges;sbBadges=function(){const b=_sbBadgesP1.apply(this,arguments);
  try{if(b&&b.sup!=null&&typeof supReady==='function'){const mp=(MIS.L||[]).filter(m=>m.tipo==='spedizione'&&(m.pronto||m.fineMs<=Date.now())).length;b.sup=Math.max(0,b.sup-Math.min(supReady(),mp));}}catch(e){}return b;};
/* il tempo che passa rende pronta una missione: la lista si ricarica per tenere numero ed elenco uguali */
zEvery(()=>{if(document.hidden||!S.user)return;try{if((MIS.L||[]).some(m=>m.tipo!=='arrivo'&&!m.pronto&&m.fineMs&&m.fineMs<=Date.now())&&Date.now()-(MIS.t||0)>5000){MIS.t=0;misLoad(true).then(()=>{try{sbPaint();muPaint();}catch(e){}});}}catch(e){}},2000,'numeri-rossi');

/* ---------- SB.rpc avvolta: dopo le azioni, contatori ed energia; vista dopo una vendita ---------- */
zEvery(()=>{try{if(typeof SB==='undefined'||!SB||SB.__p1||!SB.rpc)return;const o=SB.rpc.bind(SB);
  SB.rpc=function(){const n=rpcNome(arguments);const p=o.apply(SB,arguments);
    if(/^world_/.test(n)&&!P1_LETTURE.test(n)&&!(P1IN&&Date.now()-P1IN<15000))Promise.resolve(p).then(r=>{if(r&&!r.error&&r.data&&(r.data.ok===true||r.data.ok===undefined))p1Aggiorna();}).catch(()=>{});
    return p;};SB.__p1=1;}catch(e){}},500,'prima-passata');

/* ---------- 🏷️ 4) nomi delle case ---------- */
async function cnLoad(force){if(!S.user||typeof SB==='undefined'||!SB||CN.busy)return CN.m;if(!force&&Date.now()-CN.t<120000)return CN.m;CN.busy=true;
  try{const{data,error}=await SB.rpc('world_case_nomi');if(!error&&Array.isArray(data)){CN.m={};data.forEach(r=>{CN.m[r.bid]=r;});CN.t=Date.now();}}catch(e){}CN.busy=false;return CN.m;}
function cnDi(bid){if(!bid)return null;const r=CN.m[bid];if(r)return r;try{const m=W.m||{};if(m.home&&m.home.building_id===bid&&(m.home.nome||m.home.localita))return{nome:m.home.nome,localita:m.home.localita};
  const h=(m.houses||[]).find(x=>x.building_id===bid);if(h&&(h.nome||h.localita))return{nome:h.nome,localita:h.localita};}catch(e){}return null;}
const _myHousesP1=myHouses;myHouses=function(){const L=_myHousesP1.apply(this,arguments);let n=0;
  L.forEach(h=>{if(!h.home)n++;const r=cnDi(h.bid);h.nome=r&&r.nome||'';h.loc=r&&r.localita||CN.loc[h.bid]||'';
    h.label=h.nome||(h.home?'Casa tua':'Casa '+n);});return L;};
function casaEtichetta(h){if(!h)return'';return(h.home?'❤️ ':'🔑 ')+h.label+(h.loc?' · '+h.loc:'');}
/* località (comune o quartiere) una volta per casa: OpenStreetMap, poi salvata sul server per tutte le notifiche */
async function cnLocalita(){if(!S.user||typeof SB==='undefined'||!SB||CN.lb)return;const h=myHouses().find(x=>x.bid&&!x.loc&&x.lat!=null&&!CN.loc['_'+x.bid]);if(!h)return;
  CN.lb=true;CN.loc['_'+h.bid]=1;try{const r=await fetch(`https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=${h.lat}&lon=${h.lon}&zoom=14&addressdetails=1&accept-language=it`,{signal:trSig(8000)});
    const d=await r.json();const a=(d&&d.address)||{};const l=a.city||a.town||a.village||a.municipality||a.suburb||a.county||'';
    if(l){CN.loc[h.bid]=l;try{await SB.rpc('world_casa_localita_set',{p_bid:h.bid,p_loc:l});}catch(e){}}}catch(e){}CN.lb=false;}
zEvery(()=>{if(document.hidden||!S.user||location.protocol==='file:'&&!window.__cnProva)return;cnLoad();cnLocalita();},5000,'nomi-case');
function cnRinomina(h,dopo){const v=h.nome||'';
  openSheet('🏷️ Nome della casa',`<p style="font-weight:400;margin:0 0 8px">Dai un nome a <b>${esc(casaEtichetta(h))}</b>: lo vedi nelle notifiche, nelle spedizioni e quando scegli da dove partire. La casa resta la stessa.</p>
    <input class="field" data-cnin maxlength="32" placeholder="es. Rifugio Shibuya" value="${esc(v)}" aria-label="Nome della casa">
    <div class="row" style="gap:8px;margin-top:10px;flex-wrap:wrap"><button class="btn" data-cnok>💾 Salva</button>${v?'<button class="btn ghost small" data-cnno>Togli il nome</button>':''}</div>`,c=>{
    const inp=c.querySelector('[data-cnin]');setTimeout(()=>{try{inp.focus();}catch(e){}},250);
    const salva=async t=>{c.querySelectorAll('button').forEach(b=>b.disabled=true);let r=null;
      try{const{data,error}=await SB.rpc('world_casa_nome_set',{p_bid:h.bid,p_nome:t});if(error)throw error;r=data;}catch(e){toast('Non riuscito: controlla la connessione e riprova');}
      if(r&&r.ok){CN.m[h.bid]=Object.assign({},CN.m[h.bid]||{bid:h.bid},{nome:r.nome});toast(r.msg);try{mhBar();}catch(e){}closeSheet();if(dopo)dopo();}
      else{if(r)toast(r.msg||'Non riuscito');c.querySelectorAll('button').forEach(b=>b.disabled=false);}};
    c.querySelector('[data-cnok]').onclick=()=>salva(inp.value);inp.onkeydown=e=>{if(e.key==='Enter')salva(inp.value);};
    const no=c.querySelector('[data-cnno]');if(no)no.onclick=()=>salva('');});}
/* Le mie case: ✏️ Rinomina e 🗺️ Portami lì sotto ogni casa; la % è della PROSSIMA orda, l'esito è dell'ULTIMA */
const _casasSheetP1=casasSheet;casasSheet=function(){const r=_casasSheetP1.apply(this,arguments);try{cnLoad();
  const card=document.querySelector('#sheet.open');const L=myHouses();
  card&&card.querySelectorAll('[data-cs]').forEach(b=>{const h=L[+b.dataset.cs];if(!h||b.nextElementSibling&&b.nextElementSibling.classList.contains('cnact'))return;
    b.querySelectorAll('small').forEach(sm=>sm.innerHTML=sm.innerHTML.replace(' · tiene ',' · prossima orda: tiene ').replace(' · 🛡️ ha tenuto',' · ultima orda: 🛡️ ha tenuto').replace(' · 💥 sfondata',' · ultima orda: 💥 sfondata'));
    b.insertAdjacentHTML('afterend',`<div class="cnact"><button class="btn small ghost" data-cnren="${+b.dataset.cs}">✏️ ${h.nome?'Rinomina':'Dai un nome'}</button><button class="btn small ghost" data-mvgo="${+b.dataset.cs}">🗺️ Portami lì</button></div>`);});
  card&&card.querySelectorAll('[data-cnren]').forEach(x=>x.onclick=()=>{const h=myHouses()[+x.dataset.cnren];if(h){window.SHEET_BACK={t:'‹ Le mie case',fn:casasSheet};cnRinomina(h,casasSheet);}});
  card&&card.querySelectorAll('[data-mvgo]').forEach(x=>x.onclick=()=>{const h=myHouses()[+x.dataset.mvgo];if(h)mvPortami(h);});}catch(e){}return r;};
/* casa appena comprata: subito il nome (si può saltare) */
zEvery(()=>{try{if(typeof SB==='undefined'||!SB||SB.__p1b||!SB.rpc)return;const o=SB.rpc.bind(SB);
  SB.rpc=function(){const n=rpcNome(arguments),a=arguments[1]||{};const p=o.apply(SB,arguments);
    if(n==='world_buy')Promise.resolve(p).then(async r=>{if(!(r&&r.data&&r.data.ok)||window.__noHello)return;const bid=r.data.bid||a.p_bid;
      setTimeout(async()=>{try{await wMine(true);}catch(e){}const h=myHouses().find(x=>x.bid===bid)||myHouses().filter(x=>!x.home).pop();if(h&&!h.nome)cnRinomina(h);},1600);}).catch(()=>{});
    return p;};SB.__p1b=1;}catch(e){}},500,'nome-casa-nuova');

/* ---------- 📍 4) posizione e vista della mappa ---------- */
const mvGps=()=>{try{return typeof f78Gps==='function'?f78Gps():null;}catch(e){return null;}};
async function mvPerm(){try{if(!navigator.permissions||!navigator.permissions.query)return'prompt';return(await navigator.permissions.query({name:'geolocation'})).state;}catch(e){return'prompt';}}
/* chiede la posizione: col permesso già dato sempre; altrimenti una volta per apertura (la richiesta del telefono È il consenso) */
async function mvChiedi(forza){if(!navigator.geolocation){VMP.err='nosupp';return null;}const st=await mvPerm();
  if(st==='denied'){VMP.neg=true;VMP.err='negato';mvPosStop();return null;}if(st!=='granted'&&!forza&&VMP.asked)return mvGps();VMP.asked=true;
  return new Promise(res=>{try{navigator.geolocation.getCurrentPosition(p=>{const g={lat:p.coords.latitude,lon:p.coords.longitude,acc:p.coords.accuracy,t:Date.now()};
      try{F78.gps=g;}catch(e){}VMP.neg=false;VMP.err=null;try{f78GpsAvvia();}catch(e){}mvPosInvia(g,true);res(g);},
    e=>{VMP.err=e&&e.code===1?'negato':e&&e.code===3?'tempo':'segnale';if(e&&e.code===1){VMP.neg=true;mvPosStop();}res(null);},{enableHighAccuracy:true,timeout:12000,maximumAge:30000});}catch(e){res(null);}});}
/* 📡 posizione per gli avvisi "vicino a te" (solo precisa: il server rifiuta oltre 100 m) */
async function mvPosInvia(g,forza){if(!g||!S.user||typeof SB==='undefined'||!SB||!SB.rpc||(g.acc||9999)>100)return;
  const mosso=!VMP.posP||trM(VMP.posP.lat,VMP.posP.lon,g.lat,g.lon)>100;if(!forza&&!mosso&&Date.now()-VMP.posT<4*60000)return;
  if(Date.now()-VMP.posT<20000&&!mosso)return;VMP.posT=Date.now();VMP.posP={lat:g.lat,lon:g.lon};VMP.posNo=false;
  try{const{data}=await SB.rpc('world_posizione_set',{p_lat:g.lat,p_lon:g.lon,p_acc:Math.round(g.acc||0)});if(data&&data.avvisi>0)try{EVT.t=0;evtLoad(true);}catch(e){}}catch(e){}}
async function mvPosStop(){if(VMP.posNo||!S.user||typeof SB==='undefined'||!SB||!SB.rpc)return;VMP.posNo=true;try{await SB.rpc('world_posizione_cancella');}catch(e){}}
zEvery(()=>{if(document.hidden||!S.user)return;let g=mvGps();
  try{if(typeof LENTE!=='undefined'&&LENTE.on&&LENTE.gps&&LENTE.pos)g={lat:LENTE.pos.lat,lon:LENTE.pos.lon,acc:LENTE.acc||30};}catch(e){}
  if(g)mvPosInvia(g);},30000,'posizione-avvisi');
document.addEventListener('visibilitychange',()=>{if(document.hidden||!S.user)return;mvPerm().then(st=>{if(st==='granted')mvChiedi(true);});});
function mvVista(m){try{const c=m.getCenter();return{c:[c.lng,c.lat],z:m.getZoom(),p:m.getPitch(),b:m.getBearing()};}catch(e){return null;}}
function mvVai(m,v,anim){if(!m||!v)return;m._zshFermo=true;try{(anim?m.easeTo:m.jumpTo).call(m,{center:v.c,zoom:v.z,pitch:v.p!=null?v.p:m.getPitch(),bearing:v.b!=null?v.b:m.getBearing()});}catch(e){}}
function mvSuMe(anim){const lm=window.__mf;if(!lm||!lm.map)return false;const g=mvGps();if(!g)return false;mvVai(lm.map,{c:[g.lon,g.lat],z:Math.max(15,lm.map.getZoom()<12?16:lm.map.getZoom())},anim);return true;}
/* la mappa del Mondo: alla nascita parte da dove sei (o dalla vista ordinaria di prima, o dalla casa che stai visitando) */
zEvery(()=>{const lm=window.__mf;if(!lm||!lm.map||!S.user)return;const m=lm.map;
  if(VMP.map===m){mvBar();return;}VMP.map=m;VMP.mosso=false;
  try{m.on('dragstart',()=>{VMP.mosso=true;});m.on('zoomstart',e=>{if(e&&e.originalEvent)VMP.mosso=true;});
    m.on('moveend',()=>{if(VMP.mode==='ord'&&!VMP.ripr&&!(typeof ARN!=='undefined'&&ARN.g)&&VMP.map===m)VMP.vista=mvVista(m);});}catch(e){}
  if(VMP.mode==='vis'&&VMP.vis)mvVai(m,{c:[VMP.vis.lon,VMP.vis.lat],z:17});
  else if(VMP.vista)mvVai(m,VMP.vista);
  else{const g=mvGps();if(g)mvVai(m,{c:[g.lon,g.lat],z:16});
    else mvChiedi(false).then(g=>{if(g&&VMP.map===m&&!VMP.mosso&&VMP.mode==='ord'&&!VMP.ripr)mvVai(m,{c:[g.lon,g.lat],z:16},true);});}
  mvBar();},400,'vista-mappa');
/* trrFit (le tue case) solo se non sappiamo dove sei; in visita resta sulla casa */
const _trrFitP1=trrFit;trrFit=function(){if(VMP.mode==='vis'&&VMP.vis){const lm=window.__mf;if(lm&&lm.map)mvVai(lm.map,{c:[VMP.vis.lon,VMP.vis.lat],z:17},true);return;}
  if(VMP.vista){const lm=window.__mf;if(lm&&lm.map)mvVai(lm.map,VMP.vista);return;}if(mvSuMe(true))return;return _trrFitP1.apply(this,arguments);};
function mvPortami(h){if(!h||h.lat==null)return;const lm=window.__mf;if(VMP.mode==='ord'&&lm&&lm.map)VMP.vista=mvVista(lm.map);
  VMP.mode='vis';VMP.vis={lat:h.lat,lon:h.lon,bid:h.bid,nome:casaEtichetta(h)};closeSheet();
  if(S.tab!=='mappa'){S.zv='mondo';go('mappa');}else if(lm&&lm.map)mvVai(lm.map,{c:[h.lon,h.lat],z:17},true);mvBar();}
function mvTorna(){VMP.mode='ord';VMP.vis=null;const lm=window.__mf;if(lm&&lm.map){if(!mvSuMe(true)&&VMP.vista)mvVai(lm.map,VMP.vista,true);}mvBar();
  if(!mvGps())mvChiedi(true).then(g=>{if(g&&VMP.mode==='ord')mvSuMe(true);});}
function mvBar(){const w=document.querySelector('.mapfull');let b=document.querySelector('.mvvis');
  if(VMP.mode!=='vis'||!VMP.vis||S.tab!=='mappa'||!w){if(b)b.remove();return;}
  const h=`<span title="Il gioco usa sempre la tua posizione vera">👁️ Stai visitando<b>${esc(VMP.vis.nome||'una tua casa')}</b><small>il gioco usa sempre la tua posizione vera</small></span><button class="btn small" data-mvback aria-label="Torna da me">↩ Torna da me</button>`;
  if(!b){w.insertAdjacentHTML('beforeend',`<div class="mvvis">${h}</div>`);b=w.querySelector('.mvvis');b.addEventListener('click',e=>{if(e.target.closest('[data-mvback]'))mvTorna();});}
  else if(b.dataset.n!==VMP.vis.nome)b.innerHTML=h;b.dataset.n=VMP.vis.nome;}

/* ---------- ⚔️ 3) rientro dall'arena ---------- */
function mvSalvaArena(){const A={};try{const lm=window.__mf;if(lm&&lm.map)A.mf={m:lm.map,v:mvVista(lm.map)};}catch(e){}
  try{if(typeof GM!=='undefined'&&GM.on&&GM.map)A.gm={m:GM.map,v:mvVista(GM.map),follow:GM.follow};}catch(e){}VMP.arena=A;}
async function mvRipristina(){const A=VMP.arena;VMP.arena=null;if(!A)return;VMP.ripr=Date.now();
  /* aspetta misure stabili (rotazione dell'iPhone finita): 3 letture uguali di fila, al massimo 2,5 s */
  const mis=()=>[innerWidth,innerHeight].concat([A.mf,A.gm].filter(Boolean).map(x=>{try{const c=x.m.getContainer();return c.clientWidth+'x'+c.clientHeight;}catch(e){return'';}})).join('|');
  let ult='',ug=0;const t0=Date.now();while(Date.now()-t0<2500){const s=mis();if(s===ult){if(++ug>=3)break;}else{ult=s;ug=0;}await new Promise(r=>setTimeout(r,120));}
  [A.mf,A.gm].filter(Boolean).forEach(x=>{try{x.m.resize();mvVai(x.m,x.v);}catch(e){}});
  try{if(A.gm&&typeof GM!=='undefined'){GM.follow=A.gm.follow;GM.lastFollow=Date.now();}}catch(e){}
  setTimeout(()=>{VMP.ripr=0;},1500);
  RES.t=0;try{await Promise.all([p1Sup(),resLoad(true)]);}catch(e){}zrPaint();p1Aggiorna();}
const _arnApriP1=arnApri;arnApri=function(){try{mvSalvaArena();}catch(e){}return _arnApriP1.apply(this,arguments);};
const _arnChiudiP1=arnChiudi;arnChiudi=function(){const r=_arnChiudiP1.apply(this,arguments);try{mvRipristina();}catch(e){}return r;};

/* ---------- 🔎 5) Cerca: luoghi, attività per nome e per categoria ---------- */
const CR_CAT=[['farmacia','💊','Farmacia','["amenity"="pharmacy"]'],['ferramenta','🔧','Ferramenta','["shop"~"hardware|doityourself"]'],['supermercato','🛒','Supermercato','["shop"~"supermarket|convenience"]'],
  ['bar','☕','Bar','["amenity"~"bar|cafe|pub"]'],['distributore','⛽','Distributore','["amenity"="fuel"]'],['ospedale','🏥','Ospedale','["amenity"~"hospital|clinic"]'],
  ['ristorante','🍝','Ristorante','["amenity"~"restaurant|fast_food"]'],['panetteria','🥖','Panetteria','["shop"~"bakery|pastry"]']];
const CR_TIPO={pharmacy:'Farmacia',hardware:'Ferramenta',doityourself:'Ferramenta',supermarket:'Supermercato',convenience:'Alimentari',bar:'Bar',cafe:'Bar',pub:'Pub',fuel:'Distributore',
  hospital:'Ospedale',clinic:'Clinica',restaurant:'Ristorante',fast_food:'Fast food',bakery:'Panetteria',pastry:'Pasticceria',school:'Scuola',bank:'Banca',post_office:'Posta',
  police:'Polizia',fire_station:'Vigili del fuoco',townhall:'Municipio',parking:'Parcheggio',hotel:'Hotel',clothes:'Abbigliamento',butcher:'Macelleria',mall:'Centro commerciale',
  city:'Città',town:'Città',village:'Paese',hamlet:'Frazione',suburb:'Quartiere',neighbourhood:'Quartiere',street:'Via',residential:'Via',house:'Indirizzo',country:'Stato',state:'Regione',
  attraction:'Attrazione',museum:'Museo',park:'Parco',station:'Stazione',train_station:'Stazione',square:'Piazza',place_of_worship:'Luogo di culto'};
/* punto da cui misurare: tu (GPS recente) o il centro della mappa */
function crRif(){const g=mvGps();if(g)return{lat:g.lat,lon:g.lon,da:'da te'};const lm=window.__mf;try{if(lm&&lm.map){const c=lm.map.getCenter();return{lat:c.lat,lon:c.lng,da:'dal centro della mappa'};}}catch(e){}
  const h=myHouses()[0];return h?{lat:h.lat,lon:h.lon,da:'dalla tua casa'}:null;}
async function crPhoton(q,rif){const u='https://photon.komoot.io/api/?limit=12&q='+encodeURIComponent(q)+(rif?`&lat=${rif.lat}&lon=${rif.lon}&location_bias_scale=0.3`:'');
  const r=await fetch(u,{signal:trSig(9000)});if(!r.ok)throw new Error('HTTP '+r.status);const d=await r.json();
  return((d&&d.features)||[]).map(f=>{const p=f.properties||{},c=(f.geometry&&f.geometry.coordinates)||[];const t=p.osm_value||p.type||'';
    const poi=!!(p.osm_key&&/amenity|shop|tourism|leisure|office|craft|healthcare/.test(p.osm_key));
    return{n:p.name||[p.street,p.housenumber].filter(Boolean).join(' ')||q,cat:CR_TIPO[t]||(poi?'Attività':'Luogo'),d:[p.street&&p.name?p.street+(p.housenumber?' '+p.housenumber:''):'',p.city||p.county,p.country].filter(Boolean).join(', '),
      lat:+c[1],lon:+c[0],poi,id:(p.osm_type||'')+(p.osm_id||''),z:poi||t==='house'||p.housenumber?18:t==='street'||t==='residential'?17:/city|town|village/.test(t)?14:/country|state/.test(t)?6:16};}).filter(r=>isFinite(r.lat)&&isFinite(r.lon));}
async function crCategoria(cat,rif,km){const c=CR_CAT.find(x=>x[0]===cat);if(!c||!rif)return[];const R=Math.round((km||3)*1000);
  const q=`[out:json][timeout:20];nwr${c[3]}(around:${R},${rif.lat},${rif.lon});out center 60;`;const E=await trOverpass(q,20000);
  return(E||[]).map(e=>{const t=e.tags||{};const la=e.lat!=null?e.lat:e.center&&e.center.lat,lo=e.lon!=null?e.lon:e.center&&e.center.lon;
    return{n:t.name||t.brand||c[2]+' senza nome',cat:c[2],d:[t['addr:street']?t['addr:street']+(t['addr:housenumber']?' '+t['addr:housenumber']:''):'',t['addr:city']||''].filter(Boolean).join(', '),lat:+la,lon:+lo,poi:true,id:e.type+e.id,z:18};})
    .filter(r=>isFinite(r.lat)&&isFinite(r.lon));}
/* Nominatim nella zona (5 km circa), per nome o per tipo di attività */
const CR_NOM={farmacia:'pharmacy',ferramenta:'hardware',supermercato:'supermarket',bar:'bar',distributore:'fuel',ospedale:'hospital',ristorante:'restaurant',panetteria:'bakery'};
async function crNom(par,rif,dd){if(!rif)return[];const d=dd||.05,k=d/Math.max(.2,Math.cos(rif.lat*Math.PI/180));
  const u=`https://nominatim.openstreetmap.org/search?format=jsonv2&limit=20&addressdetails=1&bounded=1&viewbox=${rif.lon-k},${rif.lat+d},${rif.lon+k},${rif.lat-d}&${par}`;
  const r=await fetch(u,{signal:trSig(9000)});if(!r.ok)throw new Error('HTTP '+r.status);const D=await r.json();
  return(D||[]).filter(x=>x.name).map(x=>{const a=x.address||{};const poi=/amenity|shop|tourism|leisure|craft|healthcare/.test(x.category||'');
    return{n:x.name,cat:CR_TIPO[x.type]||(poi?'Attività':'Luogo'),d:[a.road?a.road+(a.house_number?' '+a.house_number:''):'',a.city||a.town||a.village||''].filter(Boolean).join(', '),lat:+x.lat,lon:+x.lon,poi,id:(x.osm_type||'')[0]+(x.osm_id||''),z:poi?18:16};}).filter(r=>isFinite(r.lat));}
const crNomZona=(q,rif)=>crNom('q='+encodeURIComponent(q),rif);
const crTempo=(p,ms)=>Promise.race([p,new Promise((_,ko)=>setTimeout(()=>ko(new Error('tempo scaduto')),ms))]);
async function crNomCat(k,rif,dd){const t=CR_NOM[k];if(!t)return[];const c=CR_CAT.find(x=>x[0]===k);return(await crNom('amenity='+encodeURIComponent(t),rif,dd)).map(x=>Object.assign(x,{cat:c?c[2]:x.cat,poi:true}));}
/* Overpass: nome scritto anche solo in parte, entro 5 km */
async function crOvpNome(q,rif){if(!rif||q.length<3)return[];const re=q.replace(/[\\^$.*+?()[\]{}|"]/g,' ').trim();if(re.length<3)return[];
  const E=await trOverpass(`[out:json][timeout:15];nwr["name"~"${re}",i](around:5000,${rif.lat},${rif.lon});out center 30;`,15000);
  return(E||[]).map(e=>{const t=e.tags||{};const la=e.lat!=null?e.lat:e.center&&e.center.lat,lo=e.lon!=null?e.lon:e.center&&e.center.lon;const ty=t.amenity||t.shop||t.tourism||t.leisure||'';
    return{n:t.name,cat:CR_TIPO[ty]||(ty?'Attività':'Luogo'),d:[t['addr:street']?t['addr:street']+(t['addr:housenumber']?' '+t['addr:housenumber']:''):'',t['addr:city']||''].filter(Boolean).join(', '),lat:+la,lon:+lo,poi:!!ty,id:e.type[0]+e.id,z:18};}).filter(r=>r.n&&isFinite(r.lat));}
function crOrdina(R,rif){R.forEach(r=>{r.m=rif?trM(rif.lat,rif.lon,r.lat,r.lon):null;});
  /* omonimi: stessa attività due volte (stesso id o stesso nome a meno di 30 m) → una sola */
  const out=[];R.forEach(r=>{if(!out.some(x=>(r.id&&x.id===r.id)||(x.n===r.n&&trM(x.lat,x.lon,r.lat,r.lon)<30)))out.push(r);});
  return out.sort((a,b)=>(a.poi===b.poi?0:a.poi?-1:1)||((a.m==null?1e12:a.m)-(b.m==null?1e12:b.m)));}
function crDist(r,rif){return r.m==null?'':`📏 ${kmTxt(r.m/1000)} ${rif.da}`;}
/* sulla mappa: segnaposto sul risultato; toccandolo si apre la scheda dell'attività */
function crSegna(r){const lm=window.__mf;if(!lm||!lm.map||typeof maplibregl==='undefined')return;try{if(VMP.crMk)VMP.crMk.remove();}catch(e){}
  const el=document.createElement('div');el.className='lm-cerca';el.innerHTML=`<b>${esc(r.n)}</b><small>${esc(r.cat)}</small><i></i>`;
  el.addEventListener('click',e=>{e.stopPropagation();if(r.poi){try{lmPoi(r.n,r.cat,r.m!=null?Math.round(r.m):null,[r.lat,r.lon],false);}catch(x){}}else toast('📍 '+r.n);});
  try{VMP.crMk=new maplibregl.Marker({element:el,anchor:'bottom'}).setLngLat([r.lon,r.lat]).addTo(lm.map);}catch(e){}}
function crGeoTxt(){return VMP.err==='negato'?`<b>📍 Posizione negata.</b> Per riattivarla: iPhone → Impostazioni → Privacy e sicurezza → Localizzazione → Safari (o l’app sulla schermata Home) → “Mentre usi l’app”, poi ricarica. Intanto puoi cercare scrivendo qui sotto.`
  :VMP.err==='tempo'?'<b>📍 Il GPS non ha risposto in tempo.</b> Vai all’aperto e tocca di nuovo «Geolocalizzami», o cerca scrivendo.'
  :VMP.err==='segnale'?'<b>📍 Nessun segnale di posizione.</b> Riprova fra poco o cerca scrivendo.':VMP.err==='nosupp'?'Questo browser non dà la posizione: cerca scrivendo.':'';}
cercaLuogo=function(){let ult=[];try{ult=JSON.parse(localStorage.getItem(CERCA_K)||'[]');}catch(e){}
  const riga=(r,i,k,rif)=>`<button class="strow" data-${k}="${i}"><span class="splogo">${r.poi?((CR_CAT.find(c=>c[2]===r.cat)||[])[1]||'🏪'):'📍'}</span><div><b>${esc(r.n)}</b><small>${esc(r.cat||'')}${r.d?' · '+esc(r.d):''}</small>${rif&&r.m!=null?`<small class="crdist">${crDist(r,rif)}</small>`:''}</div><i>›</i></button>`;
  openSheet('🔎 Cerca',`<button class="btn wide" data-crgeo>📍 Geolocalizzami</button><p class="muted crgeo" data-crgeot style="font-size:12.5px;margin:6px 0">${crGeoTxt()}</p>
    <div class="row" style="gap:8px"><input id="cercaIn" class="field" placeholder="Nome di un negozio, via, città…" aria-label="Cosa cercare" enterkeyhint="search"><button class="btn small" data-cercavai>Cerca</button></div>
    <div class="crcats">${CR_CAT.map(c=>`<button type="button" data-crcat="${c[0]}">${c[1]} ${c[2]}</button>`).join('')}</div>
    <div data-cercares style="margin-top:8px"></div>
    ${ult.length?`<h4 class="hh">Ultime ricerche</h4>${ult.map((r,i)=>riga(r,i,'cercault')).join('')}`:''}
    <p class="muted" style="font-size:11px;margin-top:10px">Dati © OpenStreetMap (ODbL) · ricerca Photon e Overpass. Dove la mappa è incompleta alcune attività possono mancare.</p>`,card=>{
    const inp=card.querySelector('#cercaIn'),box=card.querySelector('[data-cercares]'),gt=card.querySelector('[data-crgeot]');
    const scegli=r=>{try{const L=[r,...ult.filter(x=>x.n!==r.n||x.lat!==r.lat)].slice(0,5).map(x=>({n:x.n,cat:x.cat,d:x.d,lat:x.lat,lon:x.lon,poi:x.poi,id:x.id,z:x.z}));localStorage.setItem(CERCA_K,JSON.stringify(L));}catch(e){}
      closeSheet();if(S.tab!=='mappa'){S.zv='mondo';go('mappa');}setTimeout(()=>{cercaVola(r.lat,r.lon,r.z||18);setTimeout(()=>crSegna(Object.assign({},r,{m:(()=>{const f=crRif();return f?trM(f.lat,f.lon,r.lat,r.lon):null;})()})),400);},S.tab==='mappa'?0:1200);};
    const mostra=(R,rif,vuoto)=>{if(!R.length){box.innerHTML=`<p class="muted">${vuoto}</p>`;return;}
      box.innerHTML=(rif?`<p class="muted" style="font-size:12px;margin:0 0 4px">Distanze ${rif.da}.</p>`:'')+R.map((r,i)=>riga(r,i,'cercar',rif)).join('');
      box.querySelectorAll('[data-cercar]').forEach(b=>b.onclick=()=>scegli(R[+b.dataset.cercar]));};
    const vai=async()=>{const q=inp.value.trim();if(q.length<2){inp.focus();return;}box.innerHTML='<p class="muted"><span class="spin"></span> Cerco…</p>';const rif=crRif();
      /* parola di una categoria (es. "farmacia"): attività di quella categoria intorno */
      const cat=CR_CAT.find(c=>c[0]===q.toLowerCase()||c[2].toLowerCase()===q.toLowerCase());if(cat)return perCat(cat[0]);
      /* tre fonti insieme (stessi dati di OpenStreetMap): Photon (anche in parte, tutto il mondo), Nominatim nella zona, Overpass per nome nella zona */
      let R=[],errs=[];const F=[['Photon',crTempo(crPhoton(q,rif),9000)],['Nominatim',crTempo(crNomZona(q,rif),9000)],['Overpass',crTempo(crOvpNome(q,rif),9000)]];
      (await Promise.allSettled(F.map(f=>f[1]))).forEach((x,i)=>{if(x.status==='fulfilled')R=R.concat(x.value||[]);else errs.push(F[i][0]+': '+((x.reason&&x.reason.message)||x.reason));});
      if(!R.length){try{const N=await cercaNominatim(q);if(N.length)R=N.map(x=>Object.assign(x,{cat:'Luogo'}));}catch(e){errs.push('Nominatim: '+(e.message||e));}}
      if(!R.length&&errs.length>=3){box.innerHTML=`<p class="muted">🔌 Ricerca non disponibile adesso: controlla la connessione e riprova.</p><p class="muted" style="font-size:11.5px">(${esc(errs.join(' · '))})</p>`;return;}
      mostra(crOrdina(R||[],rif),rif,'Nessun risultato: prova con meno lettere, il nome della città o una categoria qui sopra.');};
    const perCat=async k=>{const rif=crRif();const c=CR_CAT.find(x=>x[0]===k);card.querySelectorAll('[data-crcat]').forEach(b=>b.classList.toggle('on',b.dataset.crcat===k));
      if(!rif){box.innerHTML='<p class="muted">Serve un punto di partenza: tocca «Geolocalizzami» o sposta la mappa.</p>';return;}
      box.innerHTML=`<p class="muted"><span class="spin"></span> Cerco ${esc(c[2].toLowerCase())} ${esc(rif.da)}…</p>`;
      try{let R;try{R=await crTempo(crCategoria(k,rif,3),12000);if(R.length<3)R=await crTempo(crCategoria(k,rif,10),12000);}catch(e){R=await crNomCat(k,rif,.015);if(R.length<3)R=R.concat(await crNomCat(k,rif,.05));}mostra(crOrdina(R,rif).slice(0,25),rif,`Nessun${c[2].endsWith('a')?'a':''} ${esc(c[2].toLowerCase())} entro 10 km ${esc(rif.da)} (o la mappa qui è incompleta).`);}
      catch(e){box.innerHTML=`<p class="muted">🔌 Il servizio delle attività non risponde: riprova fra poco o cerca per nome.</p>`;}};
    card.querySelector('[data-cercavai]').onclick=vai;inp.onkeydown=e=>{if(e.key==='Enter')vai();};
    card.querySelectorAll('[data-crcat]').forEach(b=>b.onclick=()=>perCat(b.dataset.crcat));
    card.querySelectorAll('[data-cercault]').forEach(b=>b.onclick=()=>scegli(ult[+b.dataset.cercault]));
    card.querySelector('[data-crgeo]').onclick=async x=>{x.target.disabled=true;x.target.textContent='📍 Cerco la tua posizione…';const g=await mvChiedi(true);x.target.disabled=false;x.target.textContent='📍 Geolocalizzami';
      if(g){VMP.mode='ord';VMP.vis=null;closeSheet();if(S.tab!=='mappa'){S.zv='mondo';go('mappa');setTimeout(()=>mvSuMe(true),1300);}else mvSuMe(true);mvBar();toast(`📍 Sei qui (± ${Math.round(g.acc||0)} m)`);}
      else gt.innerHTML=crGeoTxt();};});};

/* ---------- 🛡️ 6) cosa conta nella % (pagina della casa) ---------- */
function tnHTML(T){if(!T||T.def==null||T.atk_min==null||T.atk_max==null||!isFinite(+T.atk_max))return'';/* niente valori inventati */const lv=Math.max(1,+T.level||1);const base=45,casa=12*lv,vera=T.home?5+(+T.condo||0):0,up=+T.bonus||0,pr=+T.pres||0,ex=+T.extra||0;
  const mn=+T.atk_min,mx=+T.atk_max;const sp=(T.specials||[]).reduce((a,s)=>a+(+s.p||0),0);
  const dan=Object.entries(T.danni||{}).filter(([k,v])=>v>0).sort((a,b)=>b[1]-a[1]);
  const voci=[['Base',base],[`Livello della casa (${lv} × 12)`,casa]].concat(vera?[['Casa vera',vera]]:[]).concat(up?[['Preparazione, scudi, rinforzi, coinquilini',up]]:[]).concat(pr?[['Presidi vicini',pr]]:[]).concat(ex?[['Assi, aiuti, arena, compagni, assalti (prossima orda)',ex]]:[]);
  let lim;if(+T.def>=mx)lim='✅ La difesa supera anche l’orda più forte prevista: tiene al 100%.';
  else if(dan.length&&sp>=8)lim=`🔧 Limita soprattutto le <b>difese danneggiate</b> (${dan.slice(0,3).map(([k,v])=>esc(k)+' −'+v+'%').join(', ')}): fanno passare gli zombie speciali (+${Math.round(sp)} all’attacco). Restaurale.`;
  else lim=`Mancano <b>${mx-(+T.def)}</b> punti di difesa per tenere anche l’orda più forte: alzare il livello della casa (+12), prepararsi (+15) o le assi (+6, solo la prossima orda).`;
  return`<div class="tnbox"><b>🧮 Cosa conta nella % (prossima orda)</b>
    <small>La % è la probabilità di tenere la <b>prossima</b> orda con le difese di <b>adesso</b> (non è la vita della casa e non è l’esito dell’ultima orda).</small>
    <div class="tnrow"><span>🛡️ Difesa</span><b>${T.def}</b></div>${voci.map(([n,v])=>`<div class="tnrow s"><span>${esc(n)}</span><b>${v>0?'+':''}${v}</b></div>`).join('')}
    <div class="tnrow"><span>🧟 Attacco previsto</span><b>${mn}–${mx}</b></div><div class="tnrow s"><span>di cui zombie speciali (dopo le fortificazioni)</span><b>${Math.round(sp*10)/10}</b></div>
    <p class="tnlim">${lim}</p><small>Le fortificazioni contano fino al livello 3 e solo contro il loro tipo di zombie; il danno le indebolisce finché non le restauri.</small></div>`;}
const _houseSheetP1=houseSheet;houseSheet=async function(h){const r=await _houseSheetP1.apply(this,arguments);
  try{const T=typeof thrOf==='function'?thrOf(h):null;const b=document.querySelector('#sheet.open .sheet-b');if(T&&b&&!b.querySelector('.tnbox')){const cs=b.querySelector('.csbox');
    if(cs)cs.insertAdjacentHTML('afterend',tnHTML(T));else b.insertAdjacentHTML('afterbegin',tnHTML(T));}}catch(e){}return r;};

/* ---------- 🚨 8) eventi: dalla casa o con la Lente ---------- */
const _evtSheetP1=evtSheet;
function evtPos(){const g=mvGps();try{if(typeof LENTE!=='undefined'&&LENTE.on&&LENTE.gps&&LENTE.pos)return{lat:LENTE.pos.lat,lon:LENTE.pos.lon,acc:LENTE.acc||30};}catch(e){}return g;}
evtSheet=async function(id){if(typeof SB==='undefined'||!SB)return _evtSheetP1.apply(this,arguments);const g=evtPos();let d=null;
  try{const{data,error}=await SB.rpc('world_evento_info',{p_id:+id,p_lat:g?g.lat:null,p_lon:g?g.lon:null,p_acc:g?Math.round(g.acc||0):null});if(!error)d=data;}catch(e){}
  if(!d||d.ok===undefined)return _evtSheetP1.apply(this,arguments);/* server senza la 078 */
  if(!d.ok||!d.attivo){openSheet('🚨 Evento',`<p class="notice">${d.ok?'Questo evento è già finito.':esc(d.msg||'Evento non trovato')} Ne arrivano di nuovi intorno alle tue case e dove ti trovi: tieni accese le notifiche.</p>`,()=>{});return;}
  const K=EVT_K[d.kind]||EVT_K.cassa;const e=Object.assign({},d);const fatto=evtFatto(e);const st=evtStile(d.kind);
  const C=(d.case||[]).filter(c=>c.copre);let scelta=(C[0]||{}).bid;const az=d.kind==='salva'?'🚑 curarlo':d.kind==='scorta'?'🚐 scortarli':st==='cassa'?'🎒 prendere la tua parte':'💥 colpire';
  const costo=d.kind==='salva'?'🔋 1 + 🥫 5':d.kind==='scorta'?'🔋 1 + ⛽ 5':'🔋 1';
  openSheet(`${K[0]} ${esc(String(d.nome).replace(/^\S+\s/,''))}`,`<div class="evtcard k-${d.kind}"><span>${K[0]}</span><div><b>${esc(K[1])}</b><small>⏱ finisce fra ${evtLeft(d.end_at)} · 👥 ${d.gente} ${d.gente===1?'superstite':'superstiti'}${+d.molt&&+d.molt!==1?' · premi ×'+String(d.molt).replace('.',','):''}</small></div></div>
    <p style="font-weight:400;font-size:14px">${K[2]}</p>
    ${d.hp_max?`<div class="evthp"><span style="width:${Math.max(2,Math.round(d.hp/d.hp_max*100))}%"></span><b>${d.hp}/${d.hp_max}</b></div>`:''}
    ${fatto?'<p class="notice">✅ Hai già fatto la tua parte.</p>':''}
    <h4 class="hh">📍 Di persona, con la Lente</h4>
    ${d.qui_ok?`<p class="muted" style="font-size:13px">Sei a ${d.qui_m} m: puoi ${az} di persona, senza energia.</p><button class="btn wide" data-evlente ${fatto?'disabled':''}>📷 Apri la Lente</button>`
      :`<p class="muted" style="font-size:13px">${d.qui_m!=null?`Sei a ${kmTxt(d.qui_m/1000)}: per agire di persona servono ${Math.round(d.qui_max||60)} m.`:'Posizione non disponibile: permetti il GPS per agire di persona.'}</p>
        <div class="row" style="gap:8px;flex-wrap:wrap"><button class="btn small ghost" data-evlente>📷 Apri la Lente</button><a class="btn small ghost" target="_blank" rel="noopener" href="https://www.google.com/maps/dir/?api=1&destination=${d.lat},${d.lon}&travelmode=walking">🧭 Portami lì</a></div>`}
    <h4 class="hh">🏠 Dalle tue case</h4>
    ${C.length?`<p class="muted" style="font-size:13px">Il tuo superstite parte da una casa che lo copre (raggio ${String(d.raggio).replace('.',',')} km). Scegli quale:</p>
      <div class="sp3case">${C.map((c,i)=>`<button type="button" class="sp3casa ${i===0?'on':''}" data-evcasa="${esc(c.bid)}"><i>${i===0?'●':'○'}</i><span><b>${esc(c.nome)}</b></span><em>${kmTxt(+c.km)}</em></button>`).join('')}</div>
      <p class="sp3uno">🧑 Parte: <b>il tuo superstite</b> · 🔋 ${d.energia} · costo ${costo} · ⏱ subito (è già in zona)</p>
      <button class="btn wide" data-evinvia data-evgo ${fatto||d.energia<1?'disabled':''}>🎒 Invia superstite</button>${d.energia<1?'<p class="muted" style="font-size:12.5px">Senza energia: aspetta la ricarica o prendila in Bottega.</p>':''}
      <p class="muted" style="font-size:12px">Gli Esploratori della squadra fanno solo le spedizioni.</p>`
      :`<p class="muted" style="font-size:13px">Nessuna tua casa lo copre${(d.case||[]).length?` (la più vicina è a ${kmTxt(+d.case[0].km)}, il raggio è ${String(d.raggio).replace('.',',')} km)`:''}. Puoi andarci di persona.</p>`}
    <button class="btn wide ghost" data-evmap>🗺️ Vedi sulla mappa</button>`,c=>{
    c.querySelectorAll('[data-evcasa]').forEach(b=>b.onclick=()=>{scelta=b.dataset.evcasa;c.querySelectorAll('[data-evcasa]').forEach(x=>{const on=x===b;x.classList.toggle('on',on);x.querySelector('i').textContent=on?'●':'○';});});
    const inv=c.querySelector('[data-evinvia]');if(inv)inv.onclick=async()=>{inv.disabled=true;let r=null;
      try{const{data,error}=await SB.rpc('world_evento_azione_da',{p_id:d.id,p_casa:scelta});if(error)throw error;r=data;}catch(err){toast('Non riuscito: riprova');}
      if(r){toast(r.msg||(r.ok?'Fatto':'Non riuscito'));try{sfx&&sfx(r.ok?'win':'lose');}catch(z){}}RES.t=0;try{resLoad(true);supLoad(true);}catch(z){}EVT.t=0;evtSheet(d.id);};
    c.querySelectorAll('[data-evlente]').forEach(b=>b.onclick=()=>{closeSheet();evtLente(d.id,d);});
    c.querySelector('[data-evmap]').onclick=()=>{closeSheet();if(S.tab!=='mappa'){S.zv='mondo';go('mappa');}setTimeout(()=>{try{const lm=window.__mf;lm&&lm.map&&lm.map.flyTo({center:[d.lon,d.lat],zoom:16});}catch(z){}},S.tab==='mappa'?50:1500);};});};
/* 📷 Lente aperta su un evento preciso (anche dalla notifica, ad app chiusa): aspetta il GPS vero, poi il pannello */
async function evtLente(id,info){try{if(typeof LENTE==='undefined'||!LENTE.on)await lenteOpen();}catch(e){}const t0=Date.now();
  const giro=async()=>{if(typeof LENTE==='undefined'||!LENTE.on)return;if(!LENTE.gps&&Date.now()-t0<8000){setTimeout(giro,500);return;}
    try{await leLoad(true);}catch(e){}let e=(LE.L||[]).find(x=>String(x.id)===String(id));
    if(!e){let d=info;try{const p=LENTE.pos||{};const{data}=await SB.rpc('world_evento_info',{p_id:+id,p_lat:p.lat,p_lon:p.lon,p_acc:Math.round(LENTE.acc||0)});if(data&&data.ok)d=data;}catch(x){}
      if(d&&d.attivo!==false){e=Object.assign({},d);LE.L=(LE.L||[]).filter(x=>String(x.id)!==String(id)).concat([e]);}else{toast('🚨 Questo evento è già finito');return;}}
    try{lnEvtCard(e);}catch(x){}};setTimeout(giro,600);}
/* la notifica "vicino a te" (?lente=1&evt=id) apre la Lente su quell'evento, non la scheda */
const _zGoUrlP1=zGoUrl;zGoUrl=function(u){try{const U=new URL(u,location.href),q=U.searchParams;if(q.get('lente')&&q.get('evt')){const id=q.get('evt');q.delete('evt');q.delete('lente');
    _zGoUrlP1(U.pathname+'?'+q.toString());setTimeout(()=>evtLente(id),1500);return;}}catch(e){}return _zGoUrlP1.apply(this,arguments);};
/* con la Lente aperta: chi è sul posto lo dice anche al server (avvisi entro 1 km) */

/* ---------- 🗑️ 8) bacheca: togli una notifica / le vecchie ---------- */
const _socLineP1=socLine;socLine=function(f){let h=_socLineP1.apply(this,arguments);try{if(f&&f.id&&f.target&&S.user&&f.target===S.user.id&&!/data-fdel=/.test(h))
  h=h.replace(/<\/div>\s*$/,`<button class="fdel" data-fdel="${f.id}" aria-label="Togli questa notifica">🗑️</button></div>`);}catch(e){}return h;};
document.addEventListener('click',async e=>{const b=e.target.closest&&e.target.closest('[data-fdel]');if(!b)return;e.preventDefault();e.stopPropagation();b.disabled=true;
  try{const{data}=await SB.rpc('world_feed_nascondi',{p_id:+b.dataset.fdel});toast(data&&data.msg||'Non riuscito');if(data&&data.ok){const r=b.closest('.sitem');if(r)r.remove();SOC.per=(SOC.per||[]).filter(x=>String(x.id)!==b.dataset.fdel);try{socBadge();}catch(x){}}else b.disabled=false;}
  catch(x){toast('Non riuscito: riprova');b.disabled=false;}},true);
function fdPulisci(){openSheet('🗑️ Elimina notifiche vecchie',`<p style="font-weight:400;margin:0 0 8px">Tolgo dalle tue notifiche quelle più vecchie e quelle in più. Le cose ancora da fare (richieste, voti, inviti, attacchi in arrivo) restano.</p>
  <label class="fdl">Più vecchie di <select data-fdg><option value="1">1 giorno</option><option value="3" selected>3 giorni</option><option value="7">7 giorni</option></select></label>
  <label class="fdl">Tieni al massimo <select data-fdn><option value="10">10</option><option value="20" selected>20</option><option value="40">40</option></select> notifiche</label>
  <button class="btn wide" data-fdok>🗑️ Elimina</button>`,c=>{c.querySelector('[data-fdok]').onclick=async x=>{x.target.disabled=true;
    try{const{data}=await SB.rpc('world_feed_pulisci',{p_giorni:+c.querySelector('[data-fdg]').value,p_tieni:+c.querySelector('[data-fdn]').value});toast(data&&data.msg||'Non riuscito');}catch(e){toast('Non riuscito: riprova');}
    closeSheet();try{await socLoad('per');}catch(e){}try{if(S.tab==='social')renderSocial();}catch(e){}};});}
zEvery(()=>{try{if(S.tab!=='social'||!S.user)return;const l=document.querySelector('.fdel');if(!l)return;const box=l.closest('.scard,.card,section')||l.parentElement.parentElement;
  if(!box||box.querySelector('[data-fdclean]'))return;box.insertAdjacentHTML('beforeend','<button class="btn small ghost" data-fdclean style="margin-top:8px">🗑️ Elimina notifiche vecchie</button>');
  box.querySelector('[data-fdclean]').onclick=fdPulisci;}catch(e){}},1500,'bacheca-pulisci');
/* ---------- correzioni dopo la prova sull'iPhone ---------- */
/* 📍 GPS: sull'iPhone la domanda "permesso già dato?" spesso non risponde "granted" anche quando lo è,
   quindi dopo la prima posizione riuscita si segue sempre il GPS (watchPosition) senza chiederlo più;
   la prima posizione può essere poco precisa: per centrare la mappa basta ± 1,5 km, per giocare servono ± 200 m. */
function mvSegui(){if(VMP.watch!=null||!navigator.geolocation)return;
  try{VMP.watch=navigator.geolocation.watchPosition(p=>{const g={lat:p.coords.latitude,lon:p.coords.longitude,acc:p.coords.accuracy||9999,t:Date.now()};VMP.ult=g;
      if(g.acc<200)try{F78.gps=g;}catch(e){}mvPosInvia(g);},e=>{if(e&&e.code===1){VMP.neg=true;VMP.err='negato';mvPosStop();try{navigator.geolocation.clearWatch(VMP.watch);}catch(x){}VMP.watch=null;}},
    {enableHighAccuracy:true,maximumAge:30000,timeout:30000});}catch(e){}}
const _mvChiediP1b=mvChiedi;mvChiedi=async function(forza){const g=await _mvChiediP1b.apply(this,arguments);if(g){VMP.ult=g;mvSegui();}return g;};
const _mvGpsP1b=mvGps;
/* per la vista basta una posizione anche meno precisa (l'ultima del GPS, fresca di 5 minuti) */
function mvGpsVista(){const g=_mvGpsP1b();if(g)return g;const u=VMP.ult;return u&&Date.now()-u.t<5*60e3&&u.acc<1500?u:null;}
mvSuMe=function(anim){const lm=window.__mf;if(!lm||!lm.map)return false;const g=mvGpsVista();if(!g)return false;const z=lm.map.getZoom();mvVai(lm.map,{c:[g.lon,g.lat],z:z<15?16:z},anim);return true;};
/* all'avvio: se il permesso c'è già (o la richiesta va a buon fine) si segue il GPS; zombie e casse intorno a dove sei */
zEvery(()=>{if(!S.user||document.hidden||VMP.watch!=null||VMP.neg||VMP.av)return;VMP.av=1;mvChiedi(false).then(g=>{VMP.av=0;if(!g)VMP.avT=Date.now();});},3000,'gps-segui');
const _zmPosP1b=zmPos;zmPos=function(){const g=mvGps();if(!g){const u=VMP.ult;if(u&&Date.now()-u.t<5*60e3&&u.acc<300&&!(typeof GM!=='undefined'&&GM.on)&&!(typeof LENTE!=='undefined'&&LENTE.on))return{lat:u.lat,lon:u.lon};}return _zmPosP1b.apply(this,arguments);};
/* zombie e casse: ricaricati quando ti sposti di 150 m (anche lontano dalle tue case) */
zEvery(()=>{if(!S.user||document.hidden||typeof zmLoad!=='function')return;const p=zmPos();if(!p)return;const q=VMP.zmP;
  if(!q||trM(q.lat,q.lon,p.lat,p.lon)>150){VMP.zmP={lat:p.lat,lon:p.lon};try{if(typeof ZM!=='undefined')ZM.t=0;zmLoad(true);}catch(e){}}},5000,'zombie-dove-sei');
/* 🔎 la ricerca non toglie più il 3D: tiene inclinazione e direzione, e non "rimpicciolisce" per i posti vicini */
cercaVola=function(lat,lon,zoom){const lm=window.__mf;if(!lm||!lm.map)return;const m=lm.map;try{const c=m.getCenter();const km=trM(c.lat,c.lng,lat,lon)/1000;
  const o={center:[lon,lat],zoom:Math.max(16,zoom||17),pitch:Math.max(m.getPitch(),document.querySelector('.lm-3d.on')?50:0),bearing:m.getBearing()};
  if(km<40)m.easeTo(Object.assign(o,{duration:900}));else m.flyTo(Object.assign(o,{duration:km>300?3500:2200,essential:true}));}catch(e){}};
/* 🗺️ Portami lì anche dentro la pagina della casa */
const _houseSheetP1b=houseSheet;houseSheet=async function(h){const r=await _houseSheetP1b.apply(this,arguments);
  try{const b=document.querySelector('#sheet.open .sheet-b');if(b&&h&&h.lat!=null&&!b.querySelector('[data-mvcasa]')){
    b.insertAdjacentHTML('afterbegin','<button class="btn wide ghost p1portami" data-mvcasa>🗺️ Portami lì sulla mappa</button>');
    b.querySelector('[data-mvcasa]').onclick=()=>mvPortami(myHouses().find(x=>x.bid===h.bid)||h);}}catch(e){}return r;};
</script>
