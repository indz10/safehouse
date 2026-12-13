<script>
/* ===== Fase 87 — 🗺️ MAPPA UNICA: tutto per giocare ai lati, stile ZombieSafeHouse (nessun SQL) =====
   Una mappa sola: il tasto 🎮 Gioco in basso sparisce (sbHTML avvolta); la vista 3D del Gioco si apre dalla mappa (🎮 Esplora).
   Sulla Mappa (con la barra semplice, sbOk) due colonne di tasti tondi (muPaint, zEvery 'mappa-unica'):
   ⚔️ a sinistra Gioca (MU_L: Lente, Zombie, Eventi, Boss, Casse, Esplora 3D) e 🏠 a destra Casa e amici (MU_R: Attacchi,
   Missioni, Presidi, Alleati, Messaggi, Cerca), con i numeri di quello che c'è (muNum) e il rosso che lampeggia se urge.
   Via i tasti sparsi di prima (.iobtns, .mlfab, .mfochips nascosti con body.mu). Stile più dettagliato a fumetto (zStyle
   avvolta, MU_PAL): edifici color carta col contorno nero, asfalto scuro con la riga gialla (mu-mid), nomi delle vie come
   cartelli (mu-nomi), numeri civici da vicino (mu-civici), acqua verde tossica. */
// Anteprima esplicita, senza modificare le preferenze salvate dal gioco.
const muTavola = new URLSearchParams(location.search).get('tavola') === '1';
const MU_PAL={day:{bg:'#d6cfbf',res:'#cbc2ad',park:'#b7c08a',wood:'#9aab73',farm:'#d9c98e',water:'#86c9a2',bld:'#f3ead3',bldl:'#140f1f',road:'#57545e',main:'#47444f',cas:'#140f1f',rail:'#6b6478'},
  night:{bg:'#15111f',res:'#1d1730',park:'#1f3522',wood:'#18301d',farm:'#2e2a1c',water:'#1f5a45',bld:'#2e2742',bldl:'#05040a',road:'#3a3747',main:'#45414f',cas:'#05040a',rail:'#7a72a0'}};
if (muTavola) {
  const stileZsh = document.createElement('style');
  stileZsh.textContent = `
  .mapfull .lm.lm-zm.cassa{background:#ffda3e;border-color:#281631}
  .mapfull .lm.lm-zm.cassa>b{filter:drop-shadow(0 0 3px #fff3a2)}
  .mapfull .lm.lm-zm:not(.cassa)>b{filter:drop-shadow(0 0 3px #bb82ff)}
  .mapfull .lm-surv,.mapfull .lm-ally{outline:2px solid #aff45a;outline-offset:1px}
  @media (prefers-reduced-motion:no-preference){
    body:not(.mu3d) .mapfull .lm.lm-zm:not(.cassa)>b:only-child{animation:zshRespiro 3.2s ease-in-out infinite;transform-origin:50% 90%}
    .mapfull .lm.lm-zm.cassa>b:only-child{animation:zshScorta 3.6s ease-in-out infinite}
    @keyframes zshRespiro{0%,100%{transform:rotate(-4deg)}50%{transform:rotate(5deg) translateY(-1px)}}
    @keyframes zshScorta{0%,100%{filter:drop-shadow(0 0 1px #ffda3e)}50%{filter:drop-shadow(0 0 5px #fff7b0)}}
  }`;
  document.head.appendChild(stileZsh);
  Object.assign(MU_PAL.day, {
    bg:'#c5b58c', res:'#b29b77', park:'#839954', wood:'#4e733f', farm:'#c8af60',
    water:'#36796b', bld:'#d89c61', bldl:'#20152f', road:'#51475e', main:'#46364f', cas:'#180f29'
  });
  Object.assign(MU_PAL.night, {
    bg:'#20192f', res:'#31283e', park:'#364d35', wood:'#18372f', farm:'#605632',
    water:'#1e5753', bld:'#594269', bldl:'#100c1b', road:'#342e43', main:'#443853', cas:'#120c20'
  });
}
const _zStyle87=zStyle;zStyle=function(n){const s=_zStyle87.apply(this,arguments);try{const P=n?MU_PAL.night:MU_PAL.day;const L=s.layers;const by=id=>L.find(l=>l.id===id);
    const col={bg:['background-color','bg'],res:['fill-color','res'],farm:['fill-color','farm'],wood:['fill-color','wood'],park:['fill-color','park'],water:['fill-color','water'],waterway:['line-color','water'],
      bld:['fill-color','bld'],'bld-line':['line-color','bldl'],bld3d:['fill-extrusion-color','bld'],'road-cas':['line-color','cas'],path:['line-color','rail'],rail:['line-color','rail']};
    Object.keys(col).forEach(id=>{const l=by(id);if(l&&l.paint)l.paint[col[id][0]]=P[col[id][1]];});
    const r=by('road');if(r&&r.paint)r.paint['line-color']=['match',['get','class'],['motorway','trunk','primary','secondary'],P.main,P.road];
    const bl=by('bld-line');if(bl&&bl.paint){bl.paint['line-width']=['interpolate',['linear'],['zoom'],15,1.2,18,2.6];bl.minzoom=14.5;}
    const w=by('water');if(w&&w.paint)w.paint['fill-outline-color']=P.cas;
    const iR=L.findIndex(l=>l.id==='road');const MJ=['motorway','trunk','primary','secondary','tertiary'];
    if(iR>=0&&!by('mu-mid'))L.splice(iR+1,0,{id:'mu-mid',type:'line',source:'omt','source-layer':'transportation',minzoom:14,filter:['in',['get','class'],['literal',MJ]],layout:{'line-cap':'butt'},
      paint:{'line-color':'#f2c84b','line-width':['interpolate',['linear'],['zoom'],14,.8,18,2.4],'line-dasharray':[3,2.5]}});
    const iP=L.findIndex(l=>/^poi-/.test(l.id));const at=iP>=0?iP:L.length;
    if(!by('mu-nomi'))L.splice(at,0,{id:'mu-nomi',type:'symbol',source:'omt','source-layer':'transportation_name',minzoom:14.5,
      layout:{'symbol-placement':'line','text-field':['coalesce',['get','name:it'],['get','name']],'text-font':['Noto Sans Bold'],'text-size':['interpolate',['linear'],['zoom'],15,11,18,15],'text-letter-spacing':.03},
      paint:{'text-color':'#ffffff','text-halo-color':muTavola?'#20152f':(n?'#0f3d27':'#1f6b45'),'text-halo-width':3}},
      {id:'mu-civici',type:'symbol',source:'omt','source-layer':'housenumber',minzoom:17.3,layout:{'text-field':['get','housenumber'],'text-font':['Noto Sans Bold'],'text-size':11},
      paint:{'text-color':n?'#f3ead3':'#140f1f','text-halo-color':n?'#05040a':'#f3ead3','text-halo-width':1.6}});}catch(e){}return s;};
/* 🎮 il tasto Gioco in basso non c'è più: una mappa sola */
const _sbHTML87=sbHTML;sbHTML=function(){return _sbHTML87.apply(this,arguments).replace(/<button data-sb="gioca"[\s\S]*?<\/button>/,'');};
/* la mappa prima di tutto: il riquadro ADESSO parte abbassato (una riga), finché il giocatore non lo riapre (zsh_mwmin) */
try{if(!window.__noHello&&localStorage.getItem('zsh_mwmin')==null&&typeof MW!=='undefined')MW.min=true;}catch(e){}
const MU_L=[['lente','📷','Lente'],['zombie','🧟','Zombie'],['evt','🚨','Eventi'],['boss','👹','Boss'],['casse','📦','Casse'],['esplora','🎮','Esplora']];
const MU_R=[['att','⚔️','Attacchi'],['mis','⏳','Missioni'],['pres','🚩','Presidi'],['ally','🤝','Alleati'],['msg','💬','Chat'],['cerca','🔎','Cerca']];
function muNum(){const z=(typeof ZM!=='undefined'&&ZM.L)||[];const n={};try{n.zombie=z.filter(x=>!x.preso&&x.k==='zombie').length;n.casse=z.filter(x=>!x.preso&&x.k==='cassa').length;}catch(e){}
  try{n.evt=typeof evtAperti==='function'?evtAperti().filter(e=>(typeof evtFatto!=='function'||!evtFatto(e))&&e.km!=null&&e.km<=e.raggio).length:0;}catch(e){}
  try{n.att=((typeof PVP!=='undefined'&&PVP.d&&PVP.d.in_arrivo)||[]).length;}catch(e){}
  try{n.mis=typeof misPronte==='function'?misPronte():0;}catch(e){}
  try{n.msg=(typeof MSG!=='undefined'?MSG.n||0:0)+(typeof REQ!=='undefined'?REQ.n||0:0);}catch(e){}return n;}
function muBtn(k,ic,t,n,urg){return`<button type="button" data-mu="${k}" class="${urg?'urg':''}" aria-label="${t}${n?' · '+n:''}"><span>${ic}</span><small>${t}</small>${n?`<i>${n>99?'99+':n}</i>`:''}</button>`;}
function muHTML(n){return`<div class="mu-l" role="group" aria-label="Gioca">${MU_L.map(([k,ic,t])=>muBtn(k,ic,t,n[k],false)).join('')}</div>
  <div class="mu-r" role="group" aria-label="Casa e amici">${MU_R.map(([k,ic,t])=>muBtn(k,ic,t,n[k],k==='att'&&n.att>0)).join('')}</div>`;}
function muVai(k){try{if(typeof zmClose==='function')zmClose();}catch(e){}
  const a={lente:()=>lenteOpen(),zombie:()=>zmRadarSheet(),evt:()=>evtSheet(),boss:()=>bossSheet(),casse:()=>zmVicino(),esplora:()=>gmOpen(),
    att:()=>{sbGo('io');setTimeout(()=>{const b=document.querySelector('.pvpbox');if(b)b.scrollIntoView({behavior:'smooth',block:'start'});},900);},
    mis:()=>misSheet(),pres:()=>presList5(window.__mf),ally:()=>{if(typeof alPick==='function')alPick();else sbGo('amici');},msg:()=>msgHub('conv'),cerca:()=>cercaLuogo()}[k];
  if(a){try{a();}catch(e){toast('Non disponibile adesso');}}}
function muPaint(){const ok=S.tab==='mappa'&&typeof sbOk==='function'&&sbOk();document.body.classList.toggle('mu',!!ok);if(!ok)return;
  const w=app.querySelector('.mapfull');if(!w)return;const n=muNum();const sig=JSON.stringify(n);let L=w.querySelector('.mu-l');
  if(!L){w.insertAdjacentHTML('beforeend',muHTML(n));w.dataset.mun=sig;
    w.querySelectorAll('[data-mu]').forEach(b=>b.addEventListener('click',e=>{e.stopPropagation();muVai(b.dataset.mu);}));return;}
  if(w.dataset.mun!==sig){w.dataset.mun=sig;[...w.querySelectorAll('[data-mu]')].forEach(b=>{const k=b.dataset.mu;const v=n[k];let i=b.querySelector('i');
      if(v){if(!i){b.insertAdjacentHTML('beforeend','<i></i>');i=b.querySelector('i');}i.textContent=v>99?'99+':v;}else if(i)i.remove();b.classList.toggle('urg',k==='att'&&v>0);});}}
zEvery(()=>{try{if(document.hidden)return;muPaint();const b=document.querySelector('.sbar');if(b)b.classList.toggle('sb4',b.querySelectorAll('[data-sb]').length===4);}catch(e){}},1000,'mappa-unica');
</script>
