<script>
/* =========================================================
   🧪 PROVA GRAFICA QUATERNIUS (solo anteprima, nessun SQL)
   Si accende SOLO aprendo il sito con ?prova=q (resta acceso in questo telefono, zsh_provaq; ?prova=0 lo spegne).
   Senza la prova l'app è identica a prima.
   - 🧟 zombie veri del mondo (ZM.L) disegnati con i modelli animati Quaternius (CC0, pwa/modelli/zombie1-2.glb):
     fermi (Idle) o che camminano in tondo (Walk); al tocco cerchio rosso + "colpito" (HitReact) e poi la scheda di
     sempre (stesso tocco del segnaposto .lm-zm → arnCard/Lente). Si toccano anche sul corpo, non solo ai piedi.
   - 🚗 due auto abbandonate (Quaternius NormalCar1 e SUV, arrugginite e storte) e un barile in fiamme sull'incrocio.
   - 📍 barra in alto: incrocio di Volta Mantovana (Piazza Italia) e paese estero (Riquewihr, Francia):
     la mappa ci va in 3D inclinata e gli zombie si caricano intorno a quel punto (zmPos).
   - 📷 nella Lente gli zombie hanno lo stesso modello animato al posto dell'emoji.
   Caricatore GLB: pwa/three-gltf.js (GLTFLoader + SkeletonUtils di three r160 per window.THREE).
   ========================================================= */
const PQ={on:false,dove:null,M:null,P:null,err:null,sel:null,selT:0,t:0,auto:null,autoC:null,ln:null};
const PQ_POSTI={
  volta:{n:'Volta Mantovana · Piazza Italia',lat:45.32176,lon:10.65818,b:-25,auto:[[7,4,.7],[-9,-5,2.3]]},
  estero:{n:'Riquewihr (Francia)',lat:48.16673,lon:7.29792,b:20,auto:[[5,3,.4],[-6,-4,1.9]]},
  lamon:{n:'Lamon (BL) · pendio',lat:46.04745,lon:11.75055,b:160,z:16.6,auto:[[8,5,.9],[-10,-6,2.4]]},
  garda:{n:'Malcesine · riva del Garda',lat:45.76345,lon:10.80935,b:-70,z:16.4,auto:[[10,4,.5],[-12,-3,2.2]]},
  costa:{n:'Cassis (Francia) · costa',lat:43.21410,lon:5.53780,b:200,z:16.4,auto:[[9,3,.6],[-9,-5,2.0]]}};
const PQ_TASTI=[['volta','📍 Volta'],['estero','🇫🇷 Riquewihr'],['lamon','⛰️ Lamon'],['garda','🌊 Garda'],['costa','🏖️ Cassis']];
(function(){try{const q=new URLSearchParams(location.search).get('prova');if(q==='q')localStorage.setItem('zsh_provaq','1');if(q==='0')localStorage.removeItem('zsh_provaq');
  PQ.on=localStorage.getItem('zsh_provaq')==='1';}catch(e){}if(PQ.on)document.body&&document.body.classList.add('pqon');})();
function pqScript(src){return new Promise((ok,ko)=>{const s=document.createElement('script');s.src=src;s.onload=ok;s.onerror=ko;document.head.appendChild(s);});}
/* carica Three.js, il caricatore e i 4 modelli una volta sola */
function pqLoad(){if(PQ.P)return PQ.P;PQ.P=(async()=>{await g3Load();if(!window.THREE)throw new Error('three');
  if(!window.THREE_GLTF)await pqScript('three-gltf.js');const ld=new THREE_GLTF.GLTFLoader();
  const uno=u=>new Promise((ok,ko)=>ld.load(u,ok,undefined,ko));
  const[z1,z2,a1,a2]=await Promise.all(['modelli/zombie1.glb','modelli/zombie2.glb','modelli/auto1.glb','modelli/auto2.glb'].map(uno));
  const M={z:[z1,z2].map(pqPrepZ),a:[a1,a2].map(g=>g.scene)};PQ.M=M;return M;})().catch(e=>{PQ.err=String(e&&e.message||e);PQ.P=null;throw e;});return PQ.P;}
/* zombie: misura e porta a 1,8 m, piedi a terra */
/* più luce propria: sulla mappa scura i colori del modello restano leggibili */
function pqLuce(s,k){s.traverse(m=>{if(!m.isMesh)return;const arr=Array.isArray(m.material)?m.material:[m.material];arr.forEach(mt=>{if(!mt.emissive)return;
  if(mt.map){mt.emissiveMap=mt.map;mt.emissive.set(0xffffff);}else if(mt.vertexColors)mt.emissive.set(0x555555);else if(mt.color)mt.emissive.copy(mt.color);mt.emissiveIntensity=k;});});}
/* colori della texture copiati sui vertici: sulla tela condivisa con la mappa le texture non si vedono (escono viola) */
function pqCuoci(s){const fatti=new Set();const pix=new Map();
  s.traverse(m=>{if(!m.isMesh)return;const mt=m.material,img=mt&&mt.map&&mt.map.image,uv=m.geometry.attributes.uv;if(!img||!uv)return;
    let P=pix.get(img);if(!P){const W=img.width,H=img.height;const c=document.createElement('canvas');c.width=W;c.height=H;const x=c.getContext('2d');x.drawImage(img,0,0);P={W,H,d:x.getImageData(0,0,W,H).data};pix.set(img,P);}
    const{W,H,d}=P;const n=uv.count,col=new Float32Array(n*3);for(let i=0;i<n;i++){let u=uv.getX(i)%1,v=uv.getY(i)%1;if(u<0)u+=1;if(v<0)v+=1;
      const X=Math.min(W-1,Math.floor(u*W)),Y=Math.min(H-1,Math.floor((mt.map.flipY?1-v:v)*H));const k=(Y*W+X)*4;
      col[i*3]=Math.pow(d[k]/255,2.2);col[i*3+1]=Math.pow(d[k+1]/255,2.2);col[i*3+2]=Math.pow(d[k+2]/255,2.2);}
    m.geometry.setAttribute('color',new THREE.BufferAttribute(col,3));fatti.add(mt);});
  /* solo dopo aver letto tutte le parti: più parti usano lo stesso materiale */
  /* materiale semplice come gli altri modelli della mappa (MeshStandard sulla tela della mappa esce viola) */
  const nuovo=new Map();fatti.forEach(mt=>nuovo.set(mt,new THREE.MeshLambertMaterial({vertexColors:true,emissive:0x1a1a1a})));
  s.traverse(m=>{if(m.isMesh&&nuovo.has(m.material))m.material=nuovo.get(m.material);});}
/* texture originali: l'atlante Quaternius è fatto di quadratini di colore pieno, quindi si legge senza sfumare
   (Nearest, niente mipmap: sfumando i quadratini vicini si mescolano e i colori "sporcano"). Colori sui vertici solo con ?vc=1 */
function pqTex(s){s.traverse(m=>{if(!m.isMesh)return;(Array.isArray(m.material)?m.material:[m.material]).forEach(mt=>{const t=mt.map;
  if(t){t.magFilter=THREE.NearestFilter;t.minFilter=THREE.NearestFilter;t.generateMipmaps=false;t.colorSpace=THREE.SRGBColorSpace;t.needsUpdate=true;}
  if('roughness' in mt)mt.roughness=.92;if('metalness' in mt)mt.metalness=0;mt.needsUpdate=true;});});}
PQ.vc=/[?&]vc=1/.test(location.search);
/* ombra di contatto: macchia morbida sotto i piedi (una texture sola per tutti) */
function pqOmbraTex(){if(PQ.ot)return PQ.ot;const c=document.createElement('canvas');c.width=c.height=64;const x=c.getContext('2d');const g=x.createRadialGradient(32,32,2,32,32,31);
  g.addColorStop(0,'rgba(0,0,0,.55)');g.addColorStop(.6,'rgba(0,0,0,.25)');g.addColorStop(1,'rgba(0,0,0,0)');x.fillStyle=g;x.fillRect(0,0,64,64);PQ.ot=new THREE.CanvasTexture(c);return PQ.ot;}
function pqOmbra(w,l){const m=new THREE.Mesh(new THREE.PlaneGeometry(w,l),new THREE.MeshBasicMaterial({map:pqOmbraTex(),transparent:true,depthWrite:false}));m.rotation.x=-Math.PI/2;m.position.y=.03;m.renderOrder=1;return m;}
function pqPrepZ(g){const s=g.scene;if(PQ.vc)pqCuoci(s);else pqTex(s);const b=new THREE.Box3().setFromObject(s);const h=(b.max.y-b.min.y)||1;
  return{scene:s,anim:g.animations,k:1.8/h,y0:-b.min.y};}
function pqClip(Z,n){return(Z.anim||[]).find(a=>a.name===n);}
/* un modello zombie con le sue animazioni */
function pqZombie(z,i){const Z=PQ.M.z[i%3===1?1:0];const o=THREE_GLTF.SkeletonUtils.clone(Z.scene);
  const inner=new THREE.Group();o.scale.setScalar(Z.k);o.position.y=Z.y0*Z.k;inner.add(o,pqOmbra(1.1,1.1));const g=new THREE.Group();g.add(inner);
  const mix=new THREE.AnimationMixer(o);const cam=(i%2===0);const a=mix.clipAction(pqClip(Z,cam?'Walk':'Idle'));a.time=(i*.37)%1;a.play();
  g.userData={pq:1,inner,mix,cam,base:a,Z,ph:i*1.3};return g;}
function pqColpito(g){const u=g.userData;if(!u||!u.mix)return;const c=pqClip(u.Z,'HitReact');if(!c)return;const a=u.mix.clipAction(c);a.reset();a.setLoop(THREE.LoopOnce,1);a.clampWhenFinished=false;
  a.fadeIn(.05).play();u.base.fadeOut(.05);clearTimeout(u.tt);u.tt=setTimeout(()=>{try{a.fadeOut(.2);u.base.reset().fadeIn(.2).play();}catch(e){}},Math.max(500,c.duration*1000-150));}
function pqAnello(g,on){const u=g.userData;if(on&&!u.ring){const r=new THREE.Mesh(new THREE.RingGeometry(.55,.78,32),new THREE.MeshBasicMaterial({color:0xff2a2a,transparent:true,opacity:.9,side:THREE.DoubleSide,depthTest:false}));
    r.rotation.x=-Math.PI/2;r.position.y=.05;r.renderOrder=5;u.inner.add(r);u.ring=r;}if(!on&&u.ring){u.inner.remove(u.ring);u.ring=null;}}
/* auto abbandonata: colori spenti verso la ruggine, finestrini scuri, storta (gomma a terra) */
function pqAuto(i,h){const o=PQ.M.a[i%2].clone(true);const rug=new THREE.Color(0x5a3a26);
  o.traverse(m=>{if(!m.isMesh)return;const arr=Array.isArray(m.material)?m.material:[m.material];m.material=arr.map(mt=>{const n=new THREE.MeshStandardMaterial({color:mt.color?mt.color.clone():0x888888,roughness:.95,metalness:.15});n.name=mt.name;const nm=(mt.name||'').toLowerCase();
    if(n.color){if(/window|glass/.test(nm))n.color.set(0x1b2024);else if(/light/.test(nm))n.color.set(0x3a3020);else n.color.lerp(rug,.55).multiplyScalar(.8);}
    if('roughness' in n)n.roughness=1;if('metalness' in n)n.metalness=.1;if(n.emissive)n.emissive.set(0);return n;});if(m.material.length===1)m.material=m.material[0];});
  const g=new THREE.Group();g.add(o,pqOmbra(2.6,5.2));o.scale.setScalar(1.3);o.rotation.z=(h&1?1:-1)*.09;o.rotation.x=.05;o.position.y=-.05;return g;}
/* scena dell'incrocio (auto + barile in fiamme), ricostruita quando cambia il posto o l'origine dei modelli */
function pqScena(Lr,c0){const P=PQ.dove;if(!P||!PQ.M){if(PQ.auto){Lr.sc.remove(PQ.auto);PQ.auto=null;}return;}
  const key=P.n+'|'+c0.lat.toFixed(5)+','+c0.lon.toFixed(5);if(PQ.auto&&PQ.autoC===key&&PQ.auto.parent===Lr.sc&&(PQ.auto.children.length>1||Date.now()-PQ.autoT<2500))return;PQ.autoT=Date.now();
  if(PQ.auto)Lr.sc.remove(PQ.auto);const g=PQ.auto=new THREE.Group();PQ.autoC=key;Lr.sc.add(g);
  const kx=111320*Math.cos(c0.lat*Math.PI/180),ky=110540;const cx=(P.lon-c0.lon)*kx,cz=-(P.lat-c0.lat)*ky;
  /* ogni auto va sul punto di strada vera più vicino (entro 40 m) e ne prende la direzione: mai in acqua o dentro una casa */
  const strade=pqStrade(c0);P.auto.forEach(([dx,dz,r],i)=>{let x=cx+dx,z=cz+dz,ry=r;const q=pqSuStrada(strade,x,z,40);if(strade.length&&!q)return;if(q){x=q.x;z=q.z;ry=q.a+(i?Math.PI:0)+(i?.25:-.2);}
    const a=pqAuto(i,i+3);a.position.set(x,0,z);a.rotation.y=ry;a.userData.base=1;g.add(a);});
  try{const b=apoBarile();b.add(apoFumo());b.position.set(cx+2,0,cz-7);b.userData.base=1;b.userData.fuoco2=1;g.add(b);}catch(e){}}
function pqStrade(c0){const lm=window.__mf;const m=lm&&lm.map;if(!m)return[];let F=[];try{F=m.querySourceFeatures('omt',{sourceLayer:'transportation'});}catch(e){}
  const kx=111320*Math.cos(c0.lat*Math.PI/180),ky=110540;const out=[];F.forEach(f=>{const cl=f.properties&&f.properties.class;if(!/^(primary|secondary|tertiary|minor|service)$/.test(cl||''))return;
    const G=f.geometry;const L=G.type==='LineString'?[G.coordinates]:G.type==='MultiLineString'?G.coordinates:[];
    L.forEach(l=>{for(let i=1;i<l.length;i++)out.push([(l[i-1][0]-c0.lon)*kx,-(l[i-1][1]-c0.lat)*ky,(l[i][0]-c0.lon)*kx,-(l[i][1]-c0.lat)*ky]);});});return out;}
function pqSuStrada(S2,x,z,max){let b=null;S2.forEach(([ax,az,bx,bz])=>{const dx=bx-ax,dz=bz-az,L2=dx*dx+dz*dz;if(!L2)return;const t=Math.max(0,Math.min(1,((x-ax)*dx+(z-az)*dz)/L2));
  const px=ax+dx*t,pz=az+dz*t,d=Math.hypot(x-px,z-pz);if(d<=max&&(!b||d<b.d))b={x:px,z:pz,d,a:-Math.atan2(dz,dx)+Math.PI/2};});return b;}
/* misure sullo schermo: dove sta uno zombie e quanto è alto in pixel */
function pqMpp(m){const c=m.getCenter();return 40075016.686*Math.cos(c.lat*Math.PI/180)/(512*Math.pow(2,m.getZoom()));}
function pqTrova(m,px,py){const L=((typeof ZM!=='undefined'&&ZM.L)||[]).filter(z=>!z.preso&&z.k!=='cassa');if(!L.length)return null;
  const mpp=pqMpp(m),k=(typeof m3K==='function'?m3K(m):3),pit=(m.getPitch?m.getPitch():0)*Math.PI/180;let best=null;
  L.forEach(z=>{const p=m.project([z.lon,z.lat]);const hp=1.8*k/mpp*Math.max(.25,Math.sin(pit)),rp=Math.max(26,.7*k/mpp);
    /* distanza dal "corpo": segmento verticale dai piedi alla testa */
    const t=Math.max(0,Math.min(1,(p.y-py)/Math.max(1,hp)));const d=Math.hypot(px-p.x,py-(p.y-t*hp));if(d<=rp&&(!best||d<best.d))best={z,d};});return best&&best.z;}
function pqSeleziona(z){PQ.sel=z.id;PQ.selT=Date.now();const lm=window.__mf;const Lr=lm&&lm.map&&lm.map.getLayer&&lm.map.getLayer('zw3');
  const impl=Lr&&(Lr.implementation||Lr);const g=impl&&impl.obj&&impl.obj[z.id];if(g&&g.userData.pq){Object.values(impl.obj).forEach(o=>o.userData&&o.userData.pq&&pqAnello(o,false));pqAnello(g,true);pqColpito(g);}
  try{lm.map.triggerRepaint();}catch(e){}}
/* tocco sul corpo dello zombie (prima di ogni altro tocco della mappa, così non si apre l'edificio sotto) */
document.addEventListener('click',e=>{try{if(!PQ.on||!PQ.M)return;const lm=window.__mf;if(!lm||!lm.map)return;const m=lm.map;const cv=m.getCanvasContainer();
  const mk=e.target.closest&&e.target.closest('.lm-zm');
  if(mk){if(mk.dataset.pqok)return;const id=[...ZM.mk.entries()].find(([,v])=>v.getElement&&v.getElement()===mk);const z=id&&ZM.L.find(x=>x.id===id[0]);
    if(z&&z.k!=='cassa'){e.stopPropagation();e.preventDefault();pqSeleziona(z);setTimeout(()=>{mk.dataset.pqok=1;mk.click();delete mk.dataset.pqok;},380);}return;}
  if(!cv.contains(e.target))return;const r=cv.getBoundingClientRect();const z=pqTrova(m,e.clientX-r.left,e.clientY-r.top);if(!z)return;
  e.stopPropagation();e.preventDefault();pqSeleziona(z);const el=ZM.mk.get(z.id)&&ZM.mk.get(z.id).getElement();
  setTimeout(()=>{if(el){el.dataset.pqok=1;el.click();delete el.dataset.pqok;}else if(typeof arnCard==='function')arnCard(z);},380);}catch(x){PQ.err=String(x&&x.message||x);}},true);
/* nello strato 3D degli zombie (p132 + p138): modelli Quaternius al posto di quelli a cubetti */
const _m3SyncPQ=m3Sync;m3Sync=function(Lr,c0,m){
  if(!PQ.on)return _m3SyncPQ.apply(this,arguments);if(!PQ.M){pqLoad().catch(()=>{});return _m3SyncPQ.apply(this,arguments);}
  const L=((typeof ZM!=='undefined'&&ZM.L)||[]).filter(z=>!z.preso).slice(0,40);
  L.forEach((z,i)=>{if(z.k==='cassa'||z.tipo==='cane')return;const g=Lr.obj[z.id];if(g&&g.userData.pq)return;if(g)Lr.sc.remove(g);
    try{const n=pqZombie(z,i);Lr.obj[z.id]=n;Lr.sc.add(n);n.rotation.y=(i*1.7)%6.28;}catch(e){PQ.err=String(e&&e.message||e);}});
  /* luce del cielo e del suolo: i materiali "veri" (MeshStandard) senza ambiente restano scuri e piatti */
  if(!Lr._pqLuce){Lr._pqLuce=new THREE.HemisphereLight(0xd6dbe2,0x3b3329,1.15);Lr.sc.add(Lr._pqLuce);}
  const r=_m3SyncPQ.apply(this,arguments);
  const now=performance.now()/1000,dt=Math.min(.1,PQ.t?now-PQ.t:0);PQ.t=now;
  /* scenografia di p138: auto e zombie a cubetti sostituiti dai modelli Quaternius (stesso posto, stessa grandezza) */
  try{if(typeof S3!=='undefined'&&S3.g){S3.g.children.slice().forEach((o,i)=>{const t=o.userData.t;if(o.userData.pqs||(t!==0&&t!==5&&t!==4))return;
      let n;if(t===4){n=pqZombie({id:'s'+i,tipo:''},i*3);n.userData.scena=1;}else n=pqAuto(i,o.userData.h||i);
      n.position.copy(o.position);n.rotation.y=o.rotation.y+(t===4?0:Math.PI/2);/* auto a cubetti lunghe sull'asse x, quelle Quaternius sull'asse z */n.userData.base=t===4?.9:1;n.userData.pqs=1;n.userData.t=t;S3.g.remove(o);S3.g.add(n);});
    S3.zombie=S3.zombie.filter(z=>z.parent===S3.g);
    S3.g.children.forEach(o=>{const u=o.userData;if(u.scena&&u.mix){u.mix.update(dt);if(u.cam){const a=now*.25+u.ph;u.inner.position.set(Math.cos(a)*2,0,Math.sin(a)*2);u.inner.rotation.y=-a;}}});}}catch(e){PQ.err=String(e&&e.message||e);}
  Object.entries(Lr.obj).forEach(([id,g])=>{const u=g.userData;if(!u||!u.pq)return;g.position.y=0;u.mix.update(dt);
    if(u.cam){const a=now*.35+u.ph,R=3;u.inner.position.set(Math.cos(a)*R,0,Math.sin(a)*R);u.inner.rotation.y=-a;}
    if(PQ.sel===id&&!document.querySelector('#sheet.show,.sheet.show')&&Date.now()-PQ.selT>2500){pqAnello(g,false);PQ.sel=null;}});
  try{pqScena(Lr,c0);if(PQ.auto){const sc=Math.max(2.2,Math.min(7,2.4*Math.pow(2,(17.6-m.getZoom())*.8)));PQ.auto.children.forEach((o,i)=>{o.scale.setScalar(sc);
    const f=o.userData.fuoco2&&o.userData.fuoco;if(f){const s=1+Math.sin(now*14+i)*.18;f[0].scale.set(s,1+Math.sin(now*11+i)*.25,s);}
    o.children.forEach(cc=>{if(cc.userData&&cc.userData.fumo)cc.children.forEach((s2,j)=>{s2.position.y=2.6+j*1.6+((now*.8+j*.4)%1.6);});});});}}catch(e){PQ.err=String(e&&e.message||e);}
  return(r||0)+1;};
/* zombie caricati intorno al posto della prova (non nella Lente e non nel Gioco: lì contano GPS e superstite) */
const _zmPosPQ=zmPos;zmPos=function(){if(PQ.on&&PQ.dove&&!(typeof LENTE!=='undefined'&&LENTE.on)&&!(typeof GM!=='undefined'&&GM.on))return{lat:PQ.dove.lat,lon:PQ.dove.lon};return _zmPosPQ.apply(this,arguments);};
/* vai al posto: 3D acceso, vista inclinata, zombie ricaricati lì */
function pqVai(k){const P=PQ_POSTI[k];const lm=window.__mf;if(!P||!lm||!lm.map){toast('Apri la Mappa');return;}const m=lm.map;PQ.dove=P;
  /* come "Portami lì" (p136): vista di visita, il GPS non la sposta più; "↩ Torna da me" riporta dove sei */
  try{if(typeof VMP!=='undefined'){if(VMP.mode==='ord'&&typeof mvVista==='function')VMP.vista=mvVista(m);VMP.mode='vis';VMP.vis={lat:P.lat,lon:P.lon,bid:null,nome:P.n};if(typeof mvBar==='function')mvBar();}}catch(e){}
  m._zshFermo=1;try{if(!m3On(m)){const b=document.querySelector('.lm-3d');if(b)b.click();}}catch(e){}
  m.jumpTo({center:[P.lon,P.lat],zoom:P.z||17.3,pitch:60,bearing:P.b});
  try{zmLoad(true).then(()=>{try{zmMarks();}catch(e){}});}catch(e){}pqLoad().catch(()=>toast('Modelli non caricati'));pqBar();}
function pqEsci(){PQ.dove=null;try{if(typeof VMP!=='undefined'&&VMP.mode==='vis')mvTorna();}catch(e){}try{localStorage.removeItem('zsh_provaq');}catch(e){}PQ.on=false;document.body.classList.remove('pqon');const b=document.querySelector('.pqbar');if(b)b.remove();
  toast('Prova grafica spenta');setTimeout(()=>location.replace(location.pathname),500);}
function pqBar(){if(!PQ.on||S.tab!=='mappa')return;const lm=window.__mf;if(!lm||!lm.map)return;const host=lm.map.getContainer().parentNode||document.body;
  let b=host.querySelector('.pqbar');if(!b){b=document.createElement('div');b.className='pqbar';host.appendChild(b);
    b.addEventListener('click',e=>{const t=e.target.closest('[data-pq]');if(!t)return;e.stopPropagation();const v=t.dataset.pq;if(v==='x')pqEsci();else if(v==='nomi'){PQ.nomi=!PQ.nomi;pqNomi(true);pqBar();}else if(v==='rilievo'){pqRilievo();}else pqVai(v);});}
  const st=PQ.err?'⚠️ '+esc(PQ.err).slice(0,40):PQ.M?(PQ.dove?esc(PQ.dove.n):'Scegli un posto'):'Carico i modelli…';
  const h=`<b>🧪 ${st}</b><span class="pqposti">${PQ_TASTI.map(([k,t])=>`<button type="button" data-pq="${k}" class="${PQ.dove===PQ_POSTI[k]?'on':''}">${t}</button>`).join('')}</span><span><button type="button" data-pq="rilievo" class="${pqRilievoOn()?'on':''}">⛰️ Rilievo</button><button type="button" data-pq="nomi" class="${PQ.nomi?'on':''}">${PQ.nomi?'🙈 Nomi':'🏷️ Nomi'}</button><button type="button" data-pq="x" aria-label="Esci dalla prova">✖</button></span>${PQ.dove?'<em>👁️ Vista di anteprima, non la tua posizione GPS</em>':''}`;
  if(b.dataset.h!==h){b.innerHTML=h;b.dataset.h=h;}}
/* ⛰️ rilievo acceso/spento sulla mappa del Mondo (stessa sorgente dem3 di p19), per confrontare sul telefono */
function pqRilievoOn(){const lm=window.__mf;const m=lm&&lm.map;try{return!!(m&&m.getTerrain&&m.getTerrain());}catch(e){return false;}}
function pqRilievo(){const lm=window.__mf;const m=lm&&lm.map;if(!m)return;try{if(pqRilievoOn())m.setTerrain(null);else if(m.getSource('dem3'))m.setTerrain({source:'dem3',exaggeration:1.4});else toast('Accendi prima il 3D');}catch(e){}
  setTimeout(pqBar,300);toast(pqRilievoOn()?'⛰️ Rilievo acceso':'Rilievo spento');}
/* 🏷️ nascondi i nomi delle vie (per provare se l'incrocio si riconosce lo stesso): solo le scritte delle strade */
function pqNomi(forza){document.body.classList.toggle('pqnomi',!!PQ.nomi);const lm=window.__mf;const m=lm&&lm.map;if(!m||!m.getStyle)return;const v=PQ.nomi?'none':'visible';
  try{m.getStyle().layers.forEach(l=>{if(l.type!=='symbol'||/^p2-/.test(l.id))return;const sl=l['source-layer']||'';
    /* scritte delle strade: dai dati delle vie, con un testo (non le icone delle attività) */
    if(!/^transportation/.test(sl)&&!/(nomi|road|street|via)/i.test(l.id))return;if(!m.getLayoutProperty(l.id,'text-field'))return;
    if(forza||m.getLayoutProperty(l.id,'visibility')!==v)m.setLayoutProperty(l.id,'visibility',v);});}catch(e){}}
zEvery(()=>{try{if(!PQ.on||document.hidden)return;if(S.tab==='mappa'){pqLoad().catch(()=>{});pqBar();if(PQ.nomi)pqNomi();}pqLente();}catch(e){}},1000,'prova-q');
/* 📷 nella Lente: lo stesso modello animato al posto dell'emoji (un solo disegnatore, copiato in ogni zombie) */
function pqLente(){const L=typeof LENTE!=='undefined'&&LENTE;if(!L||!L.on||!L.root||!PQ.M){if(PQ.ln&&PQ.ln.run)PQ.ln.run=false;return;}
  L.root.classList.add('pq');if(PQ.ln&&PQ.ln.run)return;
  if(!PQ.ln){const cv=document.createElement('canvas');cv.width=120;cv.height=160;const r=new THREE.WebGLRenderer({canvas:cv,alpha:true,antialias:true,preserveDrawingBuffer:true});
    const sc=new THREE.Scene();sc.add(new THREE.AmbientLight(0xffffff,.9));const d=new THREE.DirectionalLight(0xffffff,1.2);d.position.set(1,2,2);sc.add(d);
    const cam=new THREE.PerspectiveCamera(30,120/160,.1,50);cam.position.set(0,1.1,4.6);cam.lookAt(0,.9,0);
    const M=PQ.M.z.map((Z,i)=>{const o=THREE_GLTF.SkeletonUtils.clone(Z.scene);o.scale.setScalar(Z.k);o.position.y=Z.y0*Z.k;const mix=new THREE.AnimationMixer(o);const a=mix.clipAction(pqClip(Z,'Walk'));a.play();
      const g={o,mix,a,Z};return g;});PQ.ln={cv,r,sc,cam,M,run:false,t:0,fr:[]};}
  const S2=PQ.ln;S2.run=true;
  const giro=()=>{if(!S2.run||!LENTE.on){S2.run=false;return;}try{const now=performance.now()/1000,dt=Math.min(.1,S2.t?now-S2.t:0);S2.t=now;
    let lay=LENTE.root.querySelector('.pqlay');if(!lay){lay=document.createElement('div');lay.className='pqlay';const zl=LENTE.root.querySelector('.zmlayer');(zl||LENTE.root).after?(zl||LENTE.root).after(lay):LENTE.root.appendChild(lay);}
    const fr=S2.M.map((g,i)=>{g.mix.update(dt);S2.sc.add(g.o);g.o.rotation.y=Math.sin(now*.6+i)*.4;S2.r.render(S2.sc,S2.cam);S2.sc.remove(g.o);
      const c=S2.fr[i]||(S2.fr[i]=Object.assign(document.createElement('canvas'),{width:120,height:160}));const x=c.getContext('2d');x.clearRect(0,0,120,160);x.drawImage(S2.cv,0,0);return c;});
    const vivi=new Set();let nz=0;ZM.els.forEach((el,id)=>{if(el.classList.contains('cassa'))return;const z=ZM.L.find(x=>x.id===id);if(!z||z.tipo==='cane')return;vivi.add(id);
      let c=lay.querySelector(`canvas[data-id="${CSS.escape(String(id))}"]`);if(!c){c=document.createElement('canvas');c.width=120;c.height=160;c.dataset.id=id;lay.appendChild(c);}
      c.style.transform=el.style.transform;const x=c.getContext('2d');x.clearRect(0,0,120,160);x.drawImage(fr[(nz++)%3===1?1:0],0,0);});
    lay.querySelectorAll('canvas[data-id]').forEach(c=>{if(!vivi.has(c.dataset.id))c.remove();});}catch(e){PQ.err=String(e&&e.message||e);}
    requestAnimationFrame(giro);};requestAnimationFrame(giro);}
</script>
