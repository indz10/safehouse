<script>
/* =========================================================
   🌍 SECONDA PASSATA — LA MAPPA DEL MONDO DOPO L'APOCALISSE (nessun SQL)
   Tutto viene dai dati della mappa (OpenStreetMap via OpenFreeMap), quindi vale uguale in ogni posto del mondo,
   anche mai visitato: niente posti preparati a mano. Gli strati p2-* si aggiungono alla mappa del Mondo
   (window.__mf) e si rimettono dopo ogni cambio di stile (giorno/notte):
   - 🏚️ edifici: uno su 9 col tetto crollato o bruciato (sempre gli stessi: dipende dall'ID dell'edificio), in 2D e in 3D;
     macerie in strada; ❤️ la tua casa abitata: tetto caldo, luce accesa e 🪵 assi alle finestre (p2Rifugio).
   - 🛣️ strade: asfalto crepato, erba sui bordi, auto abbandonate lungo le vie (mai sugli incroci: si piazzano a metà via).
   - 🏪 negozi: nome e posto veri; dalla vista strada alcuni hanno la serranda piegata e l'insegna al neon che va e viene.
   - 🎭 scenografia: cartelloni con marchi INVENTATI nella lingua del posto (p2Lingua: paese dal centro della mappa),
     disegnati come manifesti senza puntina, diversi dai posti veri; si nascondono con 👁️ Mostra → 🎭 Scenografia.
   - 🔢 segnaposti affollati raggruppati (p2Gruppi): uno solo col numero, un tocco avvicina.
   - 📡 copertura: se OpenStreetMap qui ha pochi dati compare l'avviso .p2cov (niente edifici o strade da mostrare).
   - 📐 vista d'insieme: dal mondo (dritta) alla città e al quartiere (inclinata, tetti e facciate insieme).
   ========================================================= */
const P2={map:null,lang:'it',langT:0,tick:0,grp:new Map(),covT:0,lastZ:null};
const P2_DANNO=['==',['%',['to-number',['id'],1],9],0];      /* tetto crollato */
const P2_BRUC=['==',['%',['to-number',['id'],1],13],0];      /* bruciato */
const P2_FRASI={
  it:['ZOMBI-MART · CHIUSO PER SEMPRE','RESISTETE!','ACQUA? FINITA','ZONA INFETTA','BRAINZ BURGER · 2×1','NON APRITE QUELLA PORTA'],
  en:['ZOMBI-MART · CLOSED FOREVER','STAY INSIDE!','NO WATER LEFT','INFECTED ZONE','BRAINZ BURGER · 2 FOR 1','DON’T OPEN THE DOOR'],
  ja:['ゾンビマート · 閉店','外に出るな!','水はもうない','感染区域','ブレインズ・バーガー','扉を開けるな'],
  de:['ZOMBI-MARKT · FÜR IMMER ZU','BLEIBT DRINNEN!','KEIN WASSER MEHR','INFIZIERTE ZONE','HIRN-BURGER · 2 FÜR 1','TÜR NICHT ÖFFNEN'],
  fr:['ZOMBI-MARCHÉ · FERMÉ','RESTEZ CHEZ VOUS !','PLUS D’EAU','ZONE INFECTÉE','BRAINZ BURGER · 2 POUR 1','N’OUVREZ PAS LA PORTE'],
  es:['ZOMBI-MART · CERRADO','¡QUEDAOS DENTRO!','SIN AGUA','ZONA INFECTADA','BRAINZ BURGER · 2×1','NO ABRÁIS LA PUERTA']};
const P2_PAESE={it:'it',sm:'it',va:'it',ch:'de',de:'de',at:'de',li:'de',fr:'fr',be:'fr',lu:'fr',mc:'fr',es:'es',mx:'es',ar:'es',co:'es',cl:'es',pe:'es',jp:'ja'};
/* ---------- icone disegnate col canvas (si rimettono dopo ogni stile) ---------- */
function p2Icona(w,h,draw){const c=document.createElement('canvas');c.width=w;c.height=h;const x=c.getContext('2d');draw(x,w,h);return x.getImageData(0,0,w,h);}
function p2Immagini(m){const add=(id,img)=>{try{if(!m.hasImage(id))m.addImage(id,img,{pixelRatio:2});}catch(e){}};
  const auto=(col)=>(x,w,h)=>{x.fillStyle='rgba(0,0,0,.35)';x.fillRect(4,6,w-6,h-8);x.fillStyle=col;x.strokeStyle='#140f1f';x.lineWidth=3;x.beginPath();x.roundRect(2,3,w-8,h-8,6);x.fill();x.stroke();
    x.fillStyle='#2b3a44';x.fillRect(12,7,10,h-16);x.fillRect(w-24,7,8,h-16);x.strokeStyle='#d9e4ea';x.lineWidth=1.5;x.beginPath();x.moveTo(13,9);x.lineTo(20,h-11);x.moveTo(15,h-10);x.lineTo(21,10);x.stroke();
    x.fillStyle='#7a3b1c';x.beginPath();x.arc(w-14,h/2-2,4,0,7);x.fill();};
  add('p2-auto',p2Icona(64,34,auto('#8a8f96')));add('p2-auto2',p2Icona(64,34,auto('#a6402e')));add('p2-auto3',p2Icona(64,34,auto('#3e5a7a')));
  if (muTavola) add('p2-macerie',p2Icona(62,44,x=>{
    // Inchiostro, muri spezzati, mattoni e tegole.
    x.lineJoin='round';
    x.strokeStyle='#160f22';
    x.lineWidth=2;
    const piece=(points,color)=>{
      x.beginPath();
      for(const [a,b] of points)x.lineTo(a,b);
      x.closePath();
      x.fillStyle=color;
      x.fill();
      x.stroke();
    };
    piece([[2,34],[12,21],[48,19],[60,33],[33,41]],'#32243d');
    piece([[8,31],[12,9],[18,11],[19,4],[32,9],[26,33]],'#bb8655');
    piece([[29,29],[33,9],[52,19],[48,34]],'#72576c');
    piece([[5,30],[9,25],[51,33],[50,38]],'#ffda3e');
    for(let i=0;i<5;i++){
      const left=10+i*8,top=26-i%2*6;
      piece([[left,top],[left+6,top-2],[left+8,top+3],[left+2,top+5]],'#cb6945');
    }
  }));
  else add('p2-macerie',p2Icona(46,34,(x)=>{[['#6b5d52',6,20,16,12],['#8a7a6a',18,14,18,16],['#4e443d',30,22,12,9],['#a08f7c',12,8,10,8]].forEach(([c,a,b,w,h])=>{x.fillStyle=c;x.strokeStyle='#140f1f';x.lineWidth=2;x.beginPath();x.moveTo(a,b+h);x.lineTo(a+w*.3,b);x.lineTo(a+w,b+h*.4);x.lineTo(a+w*.9,b+h);x.closePath();x.fill();x.stroke();});}));
  add('p2-erba',p2Icona(24,20,(x)=>{x.strokeStyle='#5f9d3a';x.lineWidth=2.4;x.lineCap='round';[[4,18,2,6],[9,18,9,3],[14,18,17,5],[19,18,22,9]].forEach(([a,b,c,d])=>{x.beginPath();x.moveTo(a,b);x.quadraticCurveTo(a,d+4,c,d);x.stroke();});}));
  if(muTavola) add('p2-serr',p2Icona(52,26,(x)=>{
    x.fillStyle='#160f22';x.fillRect(2,1,48,24);
    x.fillStyle='#67556c';x.fillRect(5,5,42,16);
    for(let i=8;i<22;i+=4){x.fillStyle='#34293c';x.fillRect(5,i,42,2);}
    for(let i=0;i<8;i++){x.fillStyle=i%2?'#aa4537':'#efd39c';x.fillRect(2+6*i,1,6,6+i%2);}
    x.translate(26,16);x.rotate(-.21);
    x.fillStyle='#221629';x.fillRect(-21,-4,42,8);
    x.fillStyle='#d88e50';x.fillRect(-20,-2,40,4);
    x.fillStyle='#332039';for(const p of [-17,16])x.fillRect(p,-1,2,2);
  }));
  else add('p2-serr',p2Icona(52,26,(x,w,h)=>{x.fillStyle='#8d949b';x.strokeStyle='#140f1f';x.lineWidth=2.5;x.beginPath();x.moveTo(2,2);x.lineTo(w-2,2);x.lineTo(w-2,h-8);x.quadraticCurveTo(w*.6,h+2,w*.35,h-9);x.lineTo(2,h-5);x.closePath();x.fill();x.stroke();
    x.strokeStyle='#5b6168';x.lineWidth=1.4;for(let i=6;i<h-6;i+=4){x.beginPath();x.moveTo(4,i);x.lineTo(w-4,i+(i>h/2?3:0));x.stroke();}}));
  add('p2-cart',p2Icona(40,24,(x,w,h)=>{x.fillStyle='#efe2c6';x.strokeStyle='#5b4a3a';x.lineWidth=3;x.setLineDash([5,3]);x.fillRect(2,2,w-4,h-4);x.strokeRect(2,2,w-4,h-4);}));
  add('p2-assi',p2Icona(40,40,(x)=>{x.strokeStyle='#140f1f';x.lineWidth=9;x.lineCap='round';x.beginPath();x.moveTo(7,9);x.lineTo(33,31);x.moveTo(33,9);x.lineTo(7,31);x.stroke();
    x.strokeStyle='#b07a43';x.lineWidth=5;x.beginPath();x.moveTo(7,9);x.lineTo(33,31);x.moveTo(33,9);x.lineTo(7,31);x.stroke();}));}
/* ---------- strati ---------- */
function p2Frasi(){const F=P2_FRASI[P2.lang]||P2_FRASI.en;return['match',['%',['length',['coalesce',['get','name'],'x']],6],0,F[0],1,F[1],2,F[2],3,F[3],4,F[4],F[5]];}
function p2Strati(m){if(!m||!m.getSource||!m.getSource('omt'))return;p2Immagini(m);const R=['interpolate',['exponential',1.6],['zoom']];
  const sotto=m.getLayer('poi-biz')?'poi-biz':undefined;const MINOR=['in',['get','class'],['literal',['minor','service','tertiary','secondary']]];
  const L=[
   {id:'p2-crepe',type:'line',source:'omt','source-layer':'transportation',minzoom:15.5,filter:['in',['get','class'],['literal',['minor','service','tertiary','secondary','primary']]],
     paint:{'line-color':'#a89cb8','line-opacity':.6,'line-width':[...R,15.5,.8,19,2.2],'line-dasharray':[.3,2.6,1.4,4.2],'line-offset':[...R,15.5,1,19,4]}},
   {id:'p2-erba',type:'symbol',source:'omt','source-layer':'transportation',minzoom:16.5,filter:MINOR,
     layout:{'symbol-placement':'line','symbol-spacing':70,'icon-image':'p2-erba','icon-size':[...R,16.5,.45,19,.9],'icon-offset':[0,16],'icon-allow-overlap':true,'icon-ignore-placement':true}},
   {id:'p2-auto',type:'symbol',source:'omt','source-layer':'transportation_name',minzoom:15.5,filter:['in',['get','class'],['literal',['minor','tertiary','secondary','primary','service']]],
     layout:{'symbol-placement':'line-center','icon-image':['match',['%',['length',['coalesce',['get','name'],'xx']],4],0,'p2-auto',1,'p2-auto2',2,'p2-macerie','p2-auto3'],
       'icon-rotation-alignment':'map','icon-size':[...R,15.5,.6,19,1.7],'icon-offset':[0,10],'icon-padding':6,'icon-ignore-placement':true}},
   {id:'p2-cart',type:'symbol',source:'omt','source-layer':'transportation_name',minzoom:16,filter:['in',['get','class'],['literal',['primary','secondary','tertiary','minor']]],
     layout:{'symbol-placement':'line','symbol-spacing':520,'icon-image':'p2-cart','text-ignore-placement':true,'icon-ignore-placement':true,'icon-text-fit':'both','icon-text-fit-padding':[3,6,3,6],'text-field':p2Frasi(),
       'text-font':['Noto Sans Bold'],'text-size':10,'text-offset':[0,-2.2],'text-keep-upright':true,'icon-padding':10},
     paint:{'text-color':'#5b2a1a','icon-opacity':.95}},
   {id:'p2-serr',type:'symbol',source:'omt','source-layer':'poi',minzoom:17,filter:['all',['has','name'],['==',['%',['to-number',['id'],1],3],0],
       ['in',['get','class'],['literal',['shop','grocery','bakery','cafe','bar','restaurant','fast_food','fuel','clothing_store','pharmacy','bank','hairdresser','alcohol_shop','ice_cream','furniture']]]],
     layout:{'icon-image':'p2-serr','icon-size':.8,'icon-offset':[0,30],'icon-allow-overlap':true,'icon-ignore-placement':true}},
   {id:'p2-neon',type:'symbol',source:'omt','source-layer':'poi',minzoom:17,filter:['all',['has','name'],['==',['%',['to-number',['id'],1],4],1],
       ['in',['get','class'],['literal',['shop','grocery','bakery','cafe','bar','restaurant','fast_food','clothing_store','pharmacy','alcohol_shop','ice_cream']]]],
     layout:{'text-field':['get','name'],'text-font':['Noto Sans Bold'],'text-size':13,'text-anchor':'bottom','text-offset':[0,-1.6],'text-max-width':9,'text-allow-overlap':true,'text-ignore-placement':true},
     paint:{'text-color':muTavola?'#aff45a':'#ff4fd8','text-halo-color':muTavola?'#160f22':'#2a0b2a','text-halo-width':2,'text-halo-blur':1}}];
  if(m.getLayer('bld3d'))L.push({id:'p2-rovina',type:'fill-extrusion',source:'omt','source-layer':'building',minzoom:14,filter:['any',P2_DANNO,P2_BRUC],
     layout:{visibility:m.getLayoutProperty('bld3d','visibility')||'visible'},paint:{'fill-extrusion-color':['case',P2_BRUC,muTavola?'#271839':'#33252a',muTavola?'#89604d':'#7a6658'],'fill-extrusion-opacity':1,
       'fill-extrusion-height':['+',['case',P2_DANNO,['*',W3_H,.55],['*',W3_H,.8]],.3],'fill-extrusion-base':0}});
  L.forEach(l=>{try{if(!m.getLayer(l.id))m.addLayer(l,l.id==='p2-neon'||l.id==='p2-serr'||l.id==='p2-rovina'?undefined:sotto);}catch(e){}});
  try{m.setLayoutProperty('p2-cart','text-field',p2Frasi());}catch(e){}
  p2Edifici(m);p2Rifugio(m);p2Filtro(m);}
/* edifici danneggiati in 2D (colore) e in 3D (altezza e tetto): sempre gli stessi */
function p2Edifici(m){try{if(m.getLayer('bld')){const c=m.getPaintProperty('bld','fill-color');if(JSON.stringify(c).includes('#4a3a36'))throw 0;m._p2bld=c;
    m.setPaintProperty('bld','fill-color',['case',P2_BRUC,'#4a3a36',P2_DANNO,'#8b7d6e',m._p2bld]);}}catch(e){}
  try{if(m.getLayer('bld3d')&&m.getLayoutProperty('bld3d','visibility')!=='none'){const H=m.getPaintProperty('bld3d','fill-extrusion-height');
    if(H&&JSON.stringify(H).includes('"p2"'))return;m._p2H=H;const base=H;if(base){const HH=['let','p2',1,['case',P2_DANNO,['*',base,.55],P2_BRUC,['*',base,.8],base]];
      m.setPaintProperty('bld3d','fill-extrusion-height',HH);
      if(m.getLayer('w3-tetto')){m.setPaintProperty('w3-tetto','fill-extrusion-base',HH);m.setPaintProperty('w3-tetto','fill-extrusion-height',['+',HH,.6]);
        const tc=m._p2T||(m._p2T=m.getPaintProperty('w3-tetto','fill-extrusion-color'));
        m.setPaintProperty('w3-tetto','fill-extrusion-color',['case',['boolean',['feature-state','rif'],false],'#ffd23f',P2_BRUC,'#2e2626',P2_DANNO,'#6d5a4c',tc]);}}}}catch(e){}}
/* ❤️ case abitate: luce accesa e assi alle finestre (le tue e quelle degli alleati disegnate sulla mappa) */
function p2Rifugio(m){try{const H=(typeof myHouses==='function'?myHouses():[]).filter(h=>h.lat!=null);
    const fc={type:'FeatureCollection',features:H.map(h=>({type:'Feature',properties:{home:h.home?1:0},geometry:{type:'Point',coordinates:[h.lon,h.lat]}}))};
    if(!m.getSource('p2-rif'))m.addSource('p2-rif',{type:'geojson',data:fc});else m.getSource('p2-rif').setData(fc);
    if(!m.getLayer('p2-luce'))m.addLayer({id:'p2-luce',type:'circle',source:'p2-rif',minzoom:14.5,paint:{'circle-radius':['interpolate',['linear'],['zoom'],14.5,10,19,46],'circle-color':muTavola?'#aff45a':'#ffd23f','circle-opacity':.35,'circle-blur':.9}},m.getLayer('poi-biz')?'poi-biz':undefined);
    if(!m.getLayer('p2-assi'))m.addLayer({id:'p2-assi',type:'symbol',source:'p2-rif',minzoom:16.5,layout:{'icon-image':'p2-assi','icon-size':['interpolate',['linear'],['zoom'],16.5,.45,19,.8],'icon-offset':[-30,-18],'icon-allow-overlap':true,'icon-ignore-placement':true}});
    /* tetto caldo sull'edificio della casa (feature-state, dall'ID del palazzo sotto il punto) */
    if(m.getLayer('w3-tetto')&&m.getZoom()>=15)H.forEach(h=>{try{const p=m.project([h.lon,h.lat]);const f=m.queryRenderedFeatures([p.x,p.y],{layers:['bld3d','bld'].filter(l=>m.getLayer(l))}).find(x=>x.id!=null);
      if(f)m.setFeatureState({source:'omt',sourceLayer:'building',id:f.id},{rif:true});}catch(e){}});}catch(e){}}
/* 👁️ Mostra → 🎭 Scenografia (strati p2-* da guardare, non da toccare) */
const P2_SCENA=['p2-rovina','p2-crepe','p2-erba','p2-auto','p2-cart','p2-serr','p2-neon'];
function p2SenzaScena(){try{return localStorage.getItem('zsh_p2scena')==='0';}catch(e){return false;}}
function p2Filtro(m){P2_SCENA.forEach(id=>{try{if(m.getLayer(id))m.setLayoutProperty(id,'visibility',p2SenzaScena()?'none':'visible');}catch(e){}});}
/* 🌐 lingua delle scritte: paese del centro della mappa (OpenStreetMap, una volta per zona di ~1°, poi in memoria) */
async function p2Lingua(m){if(!m||m.getZoom()<14||Date.now()-P2.langT<20000)return;P2.langT=Date.now();const c=m.getCenter();const k='zsh_p2l_'+Math.round(c.lat)+'_'+Math.round(c.lng);
  let cc=null;try{cc=localStorage.getItem(k);}catch(e){}
  if(!cc){try{const r=await fetch(`https://nominatim.openstreetmap.org/reverse?format=jsonv2&lat=${c.lat}&lon=${c.lng}&zoom=3&addressdetails=1`,{signal:trSig(6000)});const d=await r.json();
      cc=(d&&d.address&&d.address.country_code)||'';if(cc)try{localStorage.setItem(k,cc);}catch(e){}}catch(e){}}
  const l=P2_PAESE[cc]||(cc?'en':P2.lang);if(l!==P2.lang){P2.lang=l;try{m.setLayoutProperty('p2-cart','text-field',p2Frasi());}catch(e){}}}
/* ✨ insegne al neon che vanno e vengono (sempre le stesse: dipende dall'ID) */
zEvery(()=>{const m=P2.map;if(!m||zCoperta()||S.tab!=='mappa'||!m.getLayer||!m.getLayer('p2-neon')||m.getZoom()<17||(m.isMoving&&m.isMoving())||document.querySelector('#sheet.open'))return;if(muTavola && (document.hidden || matchMedia('(prefers-reduced-motion: reduce)').matches))return;
  P2.tick=(P2.tick+1)%6;
  try{m.setPaintProperty('p2-neon','text-opacity',['case',['==',['%',['+',['to-number',['id'],0],P2.tick],3],0],muTavola?.6:.12,['==',['%',['+',['to-number',['id'],0],P2.tick],5],0],muTavola?.82:.45,1]);}catch(e){}},1800,'p2-neon');
/* 📐 vista d'insieme: dritta dal mondo alla regione, inclinata dal quartiere in giù (solo quando si passa la soglia) */
function p2Inclina(m){const z=m.getZoom(),p=m.getPitch();const prima=P2.lastZ;P2.lastZ=z;if(prima==null)return;
  try{if(z<11&&prima>=11&&p>5)m.easeTo({pitch:0,duration:600});else if(z>=14.5&&prima<14.5&&p<40)m.easeTo({pitch:50,duration:700});}catch(e){}}
/* 📡 copertura dei dati */
function p2Copertura(m){const w=m.getContainer().closest('.mapfull')||m.getContainer();let c=w.querySelector('.p2cov');
  if(m.getZoom()<15.5){if(c)c.remove();return;}let nb=0,nr=0;
  try{nb=m.queryRenderedFeatures({layers:['bld','bld3d'].filter(l=>m.getLayer(l))}).length;nr=m.queryRenderedFeatures({layers:['road'].filter(l=>m.getLayer(l))}).length;}catch(e){return;}
  const poco=nb<3&&nr<3;if(!poco){if(c)c.remove();return;}
  if(!c){w.insertAdjacentHTML('beforeend','<div class="p2cov" role="status">📡 Qui OpenStreetMap ha pochi dati: case, strade e negozi possono mancare. Quello che vedi è vero; i danni e i cartelli sono scenografia.</div>');}}
/* 🔢 segnaposti affollati: uno solo col numero (un tocco avvicina) */
const P2_GRP='.lm-zm:not(.qtno),.lm-posto,.lm-evt,.lm-sp,.lm-sp2,.lm-pres,.lm-surv,.lm-ally:not(.lm-mine),.lm-esp,.lm-sped';
function p2Gruppi(){const m=P2.map;if(!m||(m.isMoving&&m.isMoving())||document.hidden)return;const box=m.getContainer();const all=[...box.querySelectorAll(P2_GRP)];
  all.forEach(e=>{e.classList.remove('p2-hid');const n=e.querySelector(':scope > .p2n');if(n)n.remove();});
  if(m.getZoom()>=18.5)return;
  const V=all.map(e=>{const r=e.getBoundingClientRect();return{e,x:r.left+r.width/2,y:r.top+r.height/2,ok:r.width>0&&e.offsetParent!==null};}).filter(v=>v.ok);
  /* prima i più importanti: eventi e boss, poi zombie, poi il resto */
  const pri=v=>v.e.matches('.lm-evt,.lm-boss')?0:v.e.matches('.lm-zm')?1:2;V.sort((a,b)=>pri(a)-pri(b));
  const capi=[];V.forEach(v=>{const c=capi.find(k=>Math.hypot(k.x-v.x,k.y-v.y)<22);if(c){c.n++;v.e.classList.add('p2-hid');}else capi.push(Object.assign(v,{n:1}));});
  const br=box.getBoundingClientRect();
  capi.filter(c=>c.n>1).forEach(c=>{const b=document.createElement('button');b.type='button';b.className='p2n';b.textContent='+'+(c.n-1);b.setAttribute('aria-label',`Altri ${c.n-1} qui: avvicina`);
    b.dataset.x=c.x-br.left;b.dataset.y=c.y-br.top;c.e.appendChild(b);});}
document.addEventListener('click',e=>{const b=e.target.closest&&e.target.closest('.p2n');if(!b||!P2.map)return;e.preventDefault();e.stopPropagation();
  try{const ll=P2.map.unproject([+b.dataset.x,+b.dataset.y]);P2.map.easeTo({center:ll,zoom:Math.min(19,P2.map.getZoom()+2),duration:600});}catch(x){}},true);
/* ---------- aggancio alla mappa del Mondo ---------- */
zEvery(()=>{const lm=window.__mf;if(window.__p2off||!lm||!lm.map||S.tab!=='mappa'||document.hidden)return;const m=lm.map;
  if(P2.map!==m){P2.map=m;P2.lastZ=null;try{const su=()=>{try{p2Strati(m);}catch(e){}};if(m.isStyleLoaded&&m.isStyleLoaded())su();m.on('styledata',()=>{if(m._p2st)return;m._p2st=setTimeout(()=>{m._p2st=0;if(!m.getLayer('p2-crepe')||!m.getLayer('p2-luce'))su();},120);});
      m.on('zoomend',()=>p2Inclina(m));m.on('moveend',()=>{p2Gruppi();p2Lingua(m);p2Rifugio(m);});m.on('idle',()=>{if(Date.now()-P2.covT>1500){P2.covT=Date.now();p2Copertura(m);}});}catch(e){}}
  if(Date.now()-(P2.gT||0)>3000){P2.gT=Date.now();p2Gruppi();}},800,'p2-mappa');
/* il tasto 3D (p111 w3Apply) rimette le altezze: dopo, di nuovo i danni */
const _w3ApplyP2=w3Apply;w3Apply=function(m,on){const r=_w3ApplyP2.apply(this,arguments);try{if(m.getLayer('p2-rovina'))m.setLayoutProperty('p2-rovina','visibility',on&&!p2SenzaScena()?'visible':'none');m._p2H=null;m._p2T=null;setTimeout(()=>{p2Edifici(m);p2Rifugio(m);},60);}catch(e){}return r;};
/* 👁️ Mostra: interruttore 🎭 Scenografia (si vede insieme alle 4 categorie di p130) */
zEvery(()=>{const p=document.querySelector('.mpfil');if(!p||p.querySelector('[data-p2scena]'))return;const on=!p2SenzaScena();
  p.insertAdjacentHTML('beforeend',`<button type="button" data-p2scena class="${on?'on':''}">🎭 Scenografia<small>danni, auto, cartelli inventati</small></button>`);
  p.querySelector('[data-p2scena]').onclick=e=>{e.stopPropagation();const v=p2SenzaScena();try{localStorage.setItem('zsh_p2scena',v?'1':'0');}catch(x){}e.currentTarget.classList.toggle('on',v);if(P2.map)p2Filtro(P2.map);};},700,'p2-scena');
</script>
