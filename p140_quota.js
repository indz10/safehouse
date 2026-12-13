<script>
/* =========================================================
   ⛰️ MODELLI 3D ALLA QUOTA DEL TERRENO e ⚡ FLUIDITÀ DELLA MAPPA (nessun SQL)
   Con il 3D acceso la mappa del Mondo alza il terreno (p19: sorgente dem3, quote AWS "terrarium", ×1,4),
   ma i modelli dello strato zw3 (zombie e casse p132, scenografia p138, prova p139) stavano a quota 0:
   in pianura finivano sotto il terreno, in collina sospesi o sepolti. Qui, dopo tutti gli altri m3Sync,
   ogni modello prende la quota del suo punto (map.queryTerrainElevation, già moltiplicata per l'esagerazione).
   Le quote si leggono una volta per punto e si tengono in memoria; si rileggono quando arrivano nuove
   mattonelle del terreno (evento 'data' della sorgente dem3) o quando il terreno si accende/spegne.
   ========================================================= */
const QT={c:new Map(),on:null,gen:0,lettureUltime:0,map:null};
function qtChiave(lon,lat){return lon.toFixed(5)+','+lat.toFixed(5);}
function qtQuota(m,lon,lat){if(!m.getTerrain||!m.getTerrain())return 0;const k=qtChiave(lon,lat);let v=QT.c.get(k);
  if(v==null||v.g!==QT.gen){let e=null;try{e=m.queryTerrainElevation([lon,lat]);}catch(x){}QT.lettureUltime++;v={e:e==null?0:e,g:QT.gen,ok:e!=null};QT.c.set(k,v);if(QT.c.size>4000)QT.c.clear();}
  return v.e;}
function qtPrepara(m){if(QT.map!==m){QT.map=m;QT.c.clear();QT.gen++;
    try{m.on('data',e=>{if(e&&e.sourceId&&/^dem/.test(e.sourceId)&&e.tile){clearTimeout(QT.t);QT.t=setTimeout(()=>{QT.gen++;try{m.triggerRepaint();}catch(x){}},300);}});}catch(x){}}
  const on=!!(m.getTerrain&&m.getTerrain());if(on!==QT.on){QT.on=on;QT.gen++;}}
/* dalla posizione nella scena (metri da c0) al punto geografico */
function qtLL(c0,x,z){const kx=111320*Math.cos(c0.lat*Math.PI/180),ky=110540;return[c0.lon+x/kx,c0.lat-z/ky];}
/* ---------- ⚡ fluidità (misurata: vedi docs/piano/PROVA_146.md) ---------- */
/* mappa coperta da arena, Lente o Gioco a schermo intero: niente animazioni sotto */
/* dalla Fluidità (#147) la regola è una sola: zCoperta di p1z_orologio (anche schede aperte, Assedio, boss, fumetto) */
function qtCoperta(){return zCoperta();}
/* 1) modifiche di stile con lo stesso valore: saltate (prima ognuna faceva ricalcolare lo stile e ridisegnare) */
function qtNoDoppi(m){if(!m||m._qtnd)return;m._qtnd=1;const eq=(a,b)=>{try{return JSON.stringify(a)===JSON.stringify(b);}catch(e){return false;}};
  const sl=m.setLayoutProperty.bind(m),sp=m.setPaintProperty.bind(m),li=m.setLight&&m.setLight.bind(m);
  m.setLayoutProperty=function(id,k,v,o){try{if(m.getLayer(id)&&eq(m.getLayoutProperty(id,k),v)){QT.saltati++;return m;}}catch(e){}return sl(id,k,v,o);};
  m.setPaintProperty=function(id,k,v,o){try{if(m.getLayer(id)&&eq(m.getPaintProperty(id,k),v)){QT.saltati++;return m;}}catch(e){}return sp(id,k,v,o);};
  if(li)m.setLight=function(v,o){try{if(eq(m._qtLuce,v)){QT.saltati++;return m;}}catch(e){}m._qtLuce=JSON.parse(JSON.stringify(v));return li(v,o);};}
QT.saltati=0;
/* 6) col terreno acceso gli strati 3D (Three.js: zombie, scenografia, fortezze) stanno in cima: MapLibre disegna a gruppi gli strati
   stesi sul rilievo (fondo, aree, strade, rilievo, edifici) e uno strato personalizzato in mezzo spezzava i gruppi (strade ed edifici
   sparivano o uscivano stirati). Verificato: con lo strato in cima il terreno si disegna giusto. Si sposta solo se serve. */
const QT_STESI={background:1,fill:1,line:1,raster:1,hillshade:1,'fill-extrusion':1};
function qtCima(m){try{if(!m.getTerrain||!m.getTerrain())return;
  /* getStyle() non elenca gli strati personalizzati: si usa l'ordine interno della mappa */
  const ids=(m.style&&m.style._order)||[];const tipo=id=>{const l=m.getLayer(id);return l&&l.type;};let primo=-1;
  for(let i=0;i<ids.length;i++){if(tipo(ids[i])==='custom'){primo=i;break;}}if(primo<0)return;
  if(!ids.slice(primo+1).some(id=>QT_STESI[tipo(id)]))return;ids.filter(id=>tipo(id)==='custom').forEach(id=>{try{m.moveLayer(id);QT.spostati=(QT.spostati||0)+1;}catch(e){}});}catch(e){}}
zEvery(()=>{try{const lm=window.__mf;if(lm&&lm.map){qtNoDoppi(lm.map);qtCima(lm.map);}}catch(e){}},1000,'mappa-no-doppi');
/* 2) 3D del Mondo: applicato una volta, non a ogni 'styledata' (prima: styledata → w3Apply → nuovo styledata → …, e p2Edifici
   rimetteva le sue altezze: un giro continuo). Si riapplica solo se gli strati 3D mancano (stile ricaricato) o si spegne/riaccende */
const _w3ApplyQT=w3Apply;w3Apply=function(m,on){try{if(on&&m&&m._qtw3&&m.getLayer&&m.getLayer('w3-tetto')&&m.getLayoutProperty('w3-tetto','visibility')!=='none')return;}catch(e){}
  const r=_w3ApplyQT.apply(this,arguments);try{m._qtw3=!!on&&!!(m.getLayer&&m.getLayer('w3-tetto'));}catch(e){}return r;};
/* 3) animazioni dello strato zw3: al massimo 30 ridisegni al secondo (prima uno a ogni fotogramma, per sempre), fermi sotto arena/Lente/Gioco */
/* ora passa da zRipeti (p1z_orologio): stessa cadenza, e quando la mappa torna scoperta riparte da sola */
function qtRipeti(m){zRipeti(m,33);}
/* 4) zombie del fronte (p96): 20 aggiornamenti al secondo invece di ogni fotogramma, solo quelli inquadrati, fermi sotto arena/Lente */
mfoLoop=function(){cancelAnimationFrame(MFO.raf);clearTimeout(MFO.qt);MFO.last=performance.now();MFO.raf=0;let wf=1,wfT=0;
  const step=()=>{MFO.qt=setTimeout(step,50);const t=performance.now();
    if(!MFO.map||!document.body.contains(MFO.map.getContainer())){clearTimeout(MFO.qt);mfoClear();MFO.map=null;MFO.key='';return;}
    if(S.tab!=='mappa'||qtCoperta()){MFO.last=t;return;}const dt=Math.min(.2,(t-MFO.last)/1000);MFO.last=t;
    if(t-wfT>1000){wfT=t;try{wf=frWf(frWx());}catch(e){wf=1;}}
    let B=null;try{B=MFO.map.getBounds();}catch(e){}
    MFO.zs.forEach(z=>{const P=z.P;let g=0;if(z.x>=0){const sg=P.seg.find(s=>z.x>=s.s&&z.x<s.s+s.d)||P.seg[P.seg.length-1];g=sg?sg.g:0;}
      const f=z.k==='scavatore'?1:Math.max(.45,Math.min(1.45,1-g*(z.k==='runner'?6:3)));z.x+=z.v*f*wf*dt;if(z.x>=P.L)z.x=-40-Math.random()*120;
      const d=Math.max(0,z.x);const sg=P.seg.find(s=>d>=s.s&&d<=s.s+s.d)||P.seg[P.seg.length-1];const u=sg?Math.min(1,(d-sg.s)/sg.d):0;
      const la=sg.a[0]+(sg.b[0]-sg.a[0])*u,lo=sg.a[1]+(sg.b[1]-sg.a[1])*u;
      if(B&&!B.contains([lo,la])){if(z.el.style.opacity!=='0')z.el.style.opacity=0;return;}
      try{z.mk.setLngLat([lo,la]);}catch(e){}const op=z.x<0?'0':'1';if(z.el.style.opacity!==op)z.el.style.opacity=op;});};
  MFO.raf=1;step();};
const _mfoClearQT=mfoClear;mfoClear=function(){clearTimeout(MFO.qt);return _mfoClearQT.apply(this,arguments);};
const _m3SyncQT=m3Sync;m3Sync=function(Lr,c0,m){let r=_m3SyncQT.apply(this,arguments);
  /* il ridisegno lo chiede qtRipeti (30 al secondo); a p132 si risponde 0 così non lo chiede a ogni fotogramma */
  try{if(r)qtRipeti(m);}catch(e){}const n=r;r=0;
  try{qtPrepara(m);if(!QT.on)return r;
    /* zombie e casse: la loro y viene rimessa a ogni giro dal codice di prima (0 o il saltello), si aggiunge la quota */
    const L=((typeof ZM!=='undefined'&&ZM.L)||[]);const byId={};L.forEach(z=>{byId[z.id]=z;});
    Object.entries(Lr.obj||{}).forEach(([id,g])=>{const z=byId[id];if(!z)return;g.position.y+=qtQuota(m,z.lon,z.lat);});
    /* scenografia (p138) e auto della prova (p139): stanno a y=0, prendono la quota del loro punto */
    const fissa=grp=>{if(!grp)return;grp.children.forEach(o=>{const u=o.userData;if(!u.qll)u.qll=qtLL(c0,o.position.x,o.position.z);o.position.y=qtQuota(m,u.qll[0],u.qll[1]);});};
    if(typeof S3!=='undefined')fissa(S3.g);if(typeof PQ!=='undefined')fissa(PQ.auto);}catch(e){}
  return r;};
/* la scenografia (p138) e le auto della prova (p139) prendono le misure vere dopo che il codice di prima le ha ingrandite */
const _m3SyncQT2=m3Sync;m3Sync=function(Lr,c0,m){const r=_m3SyncQT2.apply(this,arguments);
  try{const sc=qtScalaScena(m);[typeof S3!=='undefined'&&S3.g,typeof PQ!=='undefined'&&PQ.auto].forEach(g=>{if(g)g.children.forEach(o=>o.scale.setScalar((o.userData.base||1)*sc));});}catch(e){}return r;};
/* 8) segnaposti: col 3D gli zombie hanno il loro modello e il segnaposto è trasparente (serve solo al tocco): non contano più nei
   gruppi "+N", così casse, eventi e posti non finiscono nascosti sotto uno zombie invisibile; gruppi solo se proprio sovrapposti */
const _p2GruppiQT=p2Gruppi;p2Gruppi=function(){const tre=document.body.classList.contains('mu3d');const L=tre?[...document.querySelectorAll('.lm-zm:not(.cassa)')]:[];
  L.forEach(e=>e.classList.add('qtno'));try{return _p2GruppiQT.apply(this,arguments);}finally{L.forEach(e=>e.classList.remove('qtno'));}};
/* 5) Three.js sulla tela della mappa col terreno acceso: col terreno MapLibre disegna strade ed edifici su una tela nascosta
   (framebuffer) che poi stende sui rilievi. Three.js, dopo resetState, ridisegnava sulla tela principale e lasciava legata
   quella: strade ed edifici sparivano (restavano solo le scritte). Dopo ogni disegno si rimettono tela e misure di prima. */
function qtTela(r){if(!r||r._qtTela)return;r._qtTela=1;const orig=r.render.bind(r);
  r.render=function(sc,cam){const gl=r.getContext();let fb=null,vp=null;try{fb=gl.getParameter(gl.FRAMEBUFFER_BINDING);vp=gl.getParameter(gl.VIEWPORT);}catch(e){}
    const out=orig(sc,cam);try{gl.bindFramebuffer(gl.FRAMEBUFFER,fb);if(vp)gl.viewport(vp[0],vp[1],vp[2],vp[3]);}catch(e){}return out;};}
const _g3LoadQT=g3Load;g3Load=function(){return _g3LoadQT.apply(this,arguments).then(T=>{try{qtTreDentro();}catch(e){}return T;});};
/* ogni renderer creato su una tela che non è sua (opzione context: è uno strato della mappa) viene sistemato */
function qtTreDentro(){if(!window.THREE||THREE.__qtTela)return;const B=THREE.WebGLRenderer;
  const R=function(o){const r=new B(o);if(o&&o.context)qtTela(r);return r;};R.prototype=B.prototype;try{THREE.WebGLRenderer=R;THREE.__qtTela=1;}catch(e){}}
try{qtTreDentro();}catch(e){}
/* 7) 📏 misure vere: prima zombie ×2,2–9 e scenografia ×2,2–7 (zombie di 4–16 m e auto di 10–30 m accanto a case di 10 m).
   Ora da vicino la grandezza vera appena rinforzata (×1,4: uno zombie ≈ 2,5 m, un'auto ≈ 6 m), allontanandosi cresce poco, al massimo ×3 */
function qtScala(m){const z=(m&&m.getZoom&&m.getZoom())||17;return Math.max(1.4,Math.min(3,1.4*Math.pow(2,(17.3-z)*.85)));}
m3K=function(m){return qtScala(m);};
function qtScalaScena(m){const z=(m&&m.getZoom&&m.getZoom())||17;return Math.max(1,Math.min(2.4,Math.pow(2,(17.3-z)*.85)));}
/* misure in anteprima: ?fps=1 mostra tempo per fotogramma (mediana e 95°), scatti oltre 50 ms, cicli e timer attivi */
(function(){if(!/[?&]fps=1/.test(location.search))return;const F=[];let last=performance.now();const el=document.createElement('div');el.className='qtfps';
  const loop=t=>{F.push(t-last);last=t;if(F.length>240)F.shift();requestAnimationFrame(loop);};requestAnimationFrame(loop);
  setInterval(()=>{if(!document.body.contains(el))document.body.appendChild(el);const f=F.slice().sort((a,b)=>a-b);const q=p=>f.length?f[Math.floor(f.length*p)].toFixed(0):'-';
    const m=window.__mf&&window.__mf.map;el.textContent=`⏱ ${q(.5)} ms · 95° ${q(.95)} · >50ms ${F.filter(x=>x>50).length}/${F.length} · stili saltati ${QT.saltati} · quote ${QT.lettureUltime} · spostati ${QT.spostati||0}`+(m?` · terreno ${m.getTerrain()?'sì':'no'}`:'');},1000);})();
</script>
