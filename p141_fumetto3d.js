<script>
/* =========================================================
   🎨 STILE A FUMETTO PER IL 3D (solo nella prova grafica ?prova=q, nessun SQL)
   Un misto tra The Last of Us e Resident Evil disegnato a fumetto: colori spenti, ombre a bande, contorno nero.
   - Ombre a 3 bande (MeshToonMaterial) e contorno nero (un "guscio" rovesciato appena più grande, che segue anche
     le animazioni) su zombie, auto, casse e scenografia: tutto quello che sta nello strato 3D del Mondo (zw3) e nella Lente.
   - Texture desaturate con una tinta per categoria.
   - 12 categorie di zombie riconoscibili (FM_TIPI): modello magro o grosso, grandezza, andatura, tinta e accessori
     attaccati alle ossa (casco giallo, elmetto, camice e mascherina, corona, cappello, naso rosso, capelli lunghi, pustole).
   - 🧟 Vetrina nella barra della prova: tutte le categorie, un'auto, una cassa, un barile e una barricata.
   ?fumetto=0 spegne lo stile (per confrontare).
   ========================================================= */
const FM={grad:null,mc:new Map(),lin:null,tpl:{},orig:null,on:!/[?&]fumetto=0/.test(location.search),t:0,err:null,raf:0};
const FM_TIPI={vagante:{m:0,t:0xa7b294,d:.5},corridore:{m:0,s:.96,sx:.86,v:1.8,t:0x93a9b8,d:.5},urlatrice:{m:0,t:0xd2cbc0,d:.55,acc:'capelli'},
  bruto:{m:1,s:1.28,t:0xa3ad86,d:.9},sputatore:{m:1,s:1.02,t:0xc9d274,d:.7,acc:'pustole'},operaio:{m:0,s:1.03,t:0xaaa38c,d:.5,acc:'casco'},
  soldato:{m:0,s:1.06,t:0x8f9873,d:.55,acc:'elmetto'},dottore:{m:0,t:0xbdbdb5,d:.6,acc:'camice'},clown:{m:0,t:0xd4c2ba,d:.3,acc:'clown'},
  re:{m:1,s:1.16,t:0xc9b48e,d:.95,acc:'corona'},strega:{m:0,t:0x96919f,d:.6,acc:'cappello'}};
/* zombie di scena (non si combattono): un po' di tutto */
const FM_SCENA=['vagante','corridore','operaio','vagante','soldato','urlatrice','bruto','dottore'];
const FM_NOMI={vagante:'Vagante',corridore:'Corridore',urlatrice:'Urlatrice',bruto:'Bruto',sputatore:'Sputatore',cane:'Cane',operaio:'Operaio',
  soldato:'Soldato',dottore:'Dottore',clown:'Clown',re:'Re',strega:'Strega'};
/* ombre a 3 bande */
function fmGrad(){if(FM.grad)return FM.grad;const d=new Uint8Array([72,72,72,255,150,150,150,255,255,255,255,255]);
  const t=new THREE.DataTexture(d,3,1,THREE.RGBAFormat);t.minFilter=THREE.NearestFilter;t.magFilter=THREE.NearestFilter;t.generateMipmaps=false;t.needsUpdate=true;FM.grad=t;return t;}
/* colori della texture spenti (verso il grigio) prima della tinta */
function fmDesat(mt,k){const K=k.toFixed(2);mt.onBeforeCompile=sh=>{sh.fragmentShader=sh.fragmentShader.replace('#include <map_fragment>',
  '#ifdef USE_MAP\n vec4 sampledDiffuseColor=texture2D(map,vMapUv);\n float fmL=dot(sampledDiffuseColor.rgb,vec3(.299,.587,.114));\n sampledDiffuseColor.rgb=mix(sampledDiffuseColor.rgb,vec3(fmL),'+K+');\n diffuseColor*=sampledDiffuseColor;\n#endif');};
  mt.customProgramCacheKey=()=>'fmd'+K;}
/* materiale a fumetto da uno qualsiasi (una copia per materiale e tinta) */
function fmToon(mt,o){o=o||{};if(!mt||(mt.userData&&mt.userData.fm))return mt;
  if(mt.isMeshBasicMaterial||mt.isShaderMaterial||mt.isPointsMaterial||mt.isSpriteMaterial||mt.isLineBasicMaterial||mt.transparent)return mt;
  const key=mt.uuid+'|'+(o.tint||0)+'|'+(o.desat==null?'-':o.desat);if(FM.mc.has(key))return FM.mc.get(key);
  const n=new THREE.MeshToonMaterial({color:mt.color?mt.color.clone():new THREE.Color(0xffffff),map:mt.map||null,gradientMap:fmGrad(),vertexColors:!!mt.vertexColors,side:mt.side});
  if(o.tint)n.color.multiply(new THREE.Color(o.tint));
  const em=mt.emissive&&mt.emissive.getHex()&&(mt.emissiveIntensity||0)>0&&!mt.map;
  if(em){n.emissive.copy(mt.emissive);n.emissiveIntensity=mt.emissiveIntensity;}  /* occhi, fari, fuoco: restano accesi */
  else if(n.map){n.emissiveMap=n.map;n.emissive.set(0x262626);}else n.emissive.copy(n.color).multiplyScalar(.1);
  if(n.map&&o.desat!==0)fmDesat(n,o.desat==null?.4:o.desat);
  n.name=mt.name;n.userData.fm=1;FM.mc.set(key,n);return n;}
/* contorno nero: guscio rovesciato spinto lungo le normali (spessore come uniforme: un programma solo per tutti) */
function fmLinea(t){const m=new THREE.MeshBasicMaterial({color:muTavola?0x160f22:0x0c0a09,side:THREE.BackSide});
  m.onBeforeCompile=sh=>{sh.uniforms.fmT={value:t};sh.vertexShader='uniform float fmT;\n'+sh.vertexShader.replace('#include <begin_vertex>','#include <begin_vertex>\n transformed+=normalize(normal)*fmT;');};
  m.customProgramCacheKey=()=>'fmlinea';m.userData.fm=1;m.userData.linea=1;return m;}
function fmLineaMat(t){const k=Math.pow(2,Math.round(Math.log2(Math.max(1e-5,t))*3)/3);FM.lm=FM.lm||{};const K=k.toPrecision(3);return FM.lm[K]||(FM.lm[K]=fmLinea(k));}
function fmContorno(m,t){if(m.userData.fmLin||m.userData.linea)return;const g=m.geometry;if(!g||!g.attributes||!g.attributes.normal)return;let o;
  if(m.isSkinnedMesh){o=new THREE.SkinnedMesh(g,fmLineaMat(t));o.bind(m.skeleton,m.bindMatrix);o.bindMode=m.bindMode;}else o=new THREE.Mesh(g,fmLineaMat(t));
  o.userData.linea=1;o.raycast=()=>{};o.frustumCulled=m.frustumCulled;o.renderOrder=m.renderOrder;m.add(o);m.userData.fmLin=1;}
/* tutto un oggetto a fumetto. spes = spessore del contorno nelle misure di root (metri prima dell'ingrandimento) */
function fmFumetto(root,o){o=o||{};if(!window.THREE||!root||!FM.on)return;root.updateMatrixWorld(true);const rs=new THREE.Vector3(),ws=new THREE.Vector3();root.getWorldScale(rs);const L=[];
  root.traverse(m=>{if(m.isMesh&&!m.userData.linea&&!m.userData.fmOk)L.push(m);});
  L.forEach(m=>{m.userData.fmOk=1;const arr=Array.isArray(m.material)?m.material:[m.material];
    if(arr.some(x=>!x||x.isMeshBasicMaterial||x.transparent||x.isShaderMaterial))return; /* ombre, anelli, fuoco, fumo, segni: come prima */
    const nm=arr.map(x=>fmToon(x,o));m.material=Array.isArray(m.material)?nm:nm[0];if(o.linea===false)return;
    const g=m.geometry;if(!g.boundingSphere)g.computeBoundingSphere();m.getWorldScale(ws);const sc=Math.max(1e-6,Math.abs(ws.x/(rs.x||1)));
    if(g.boundingSphere.radius*sc<(o.min||.05))return; /* pezzetti piccoli senza contorno */
    fmContorno(m,(o.spes||.035)/sc);});}
/* ---------- categorie ---------- */
/* riquadro dei vertici che seguono soprattutto certe ossa (posa di partenza con le ossa applicate: è quella che si vede) */
function fmOssoBox(s,nomi){s.updateMatrixWorld(true);const B=new THREE.Box3(),v=new THREE.Vector3();
  s.traverse(m=>{if(!m.isSkinnedMesh||m.userData.linea)return;const bi=new Set();m.skeleton.bones.forEach((b,i)=>{if(nomi.includes(b.name))bi.add(i);});if(!bi.size)return;
    const P=m.geometry.attributes.position,SI=m.geometry.attributes.skinIndex,SW=m.geometry.attributes.skinWeight;if(!SI||!SW)return;
    for(let i=0;i<P.count;i++){const w=[SW.getX(i),SW.getY(i),SW.getZ(i),SW.getW(i)],ix=[SI.getX(i),SI.getY(i),SI.getZ(i),SI.getW(i)];let j=0;for(let k=1;k<4;k++)if(w[k]>w[j])j=k;
      if(!bi.has(ix[j]))continue;v.fromBufferAttribute(P,i);m.applyBoneTransform(i,v);m.localToWorld(v);B.expandByPoint(v);}});return B;}
/* attacca un pezzo a un osso, dritto nella posa di partenza: poi segue l'osso nelle animazioni */
function fmSuOsso(s,osso,obj,pos){s.updateMatrixWorld(true);const b=s.getObjectByName(osso)||s;obj.position.copy(b.worldToLocal(pos.clone()));
  const q=new THREE.Quaternion();b.getWorldQuaternion(q);obj.quaternion.copy(q.invert());const sc=new THREE.Vector3();b.getWorldScale(sc);obj.scale.set(1/sc.x,1/sc.y,1/sc.z);b.add(obj);}
function fmM(geo,col,em){return new THREE.Mesh(geo,new THREE.MeshLambertMaterial({color:col,emissive:em||0}));}
const FM_ACC={
  casco:(s,H,T)=>{const r=H.d*.5;const g=new THREE.Group();g.add(fmM(new THREE.SphereGeometry(r,14,8,0,Math.PI*2,0,Math.PI/2),0xf2c21b));
    const f=fmM(new THREE.CylinderGeometry(r*1.16,r*1.16,r*.1,16),0xf2c21b);f.position.y=r*.02;g.add(f);fmSuOsso(s,'Head',g,new THREE.Vector3(H.cx,H.top-r*.75,H.cz));
    const v=fmM(new THREE.BoxGeometry(T.w*1.3,T.h*1.05,T.d*1.25),0xe0731c);const fa=fmM(new THREE.BoxGeometry(T.w*1.32,T.h*.12,T.d*1.27),0xd8dccf,0x222222);fa.position.y=-T.h*.1;v.add(fa);
    fmSuOsso(s,'Torso',v,new THREE.Vector3(T.cx,T.cy,T.cz));},
  elmetto:(s,H,T)=>{const r=H.d*.53;const g=new THREE.Group();g.add(fmM(new THREE.SphereGeometry(r,14,8,0,Math.PI*2,0,Math.PI*.55),0x6b6a3e));const fa=fmM(new THREE.CylinderGeometry(r*1.02,r*1.02,r*.16,16,1,true),0x2b2a1c);fa.position.y=r*.12;g.add(fa);
    fmSuOsso(s,'Head',g,new THREE.Vector3(H.cx,H.top-r*.82,H.cz));const v=fmM(new THREE.BoxGeometry(T.w*1.4,T.h*1.15,T.d*1.4),0x7a6a48);fmSuOsso(s,'Torso',v,new THREE.Vector3(T.cx,T.cy,T.cz));},
  camice:(s,H,T)=>{const v=fmM(new THREE.BoxGeometry(T.w*1.55,T.h*1.7,T.d*1.5),0xe9e6dc);const m=fmM(new THREE.BoxGeometry(T.w*.22,T.h*.6,T.d*.02),0x9a1a1a);m.position.set(T.w*.3,0,T.d*.65);v.add(m);
    fmSuOsso(s,'Torso',v,new THREE.Vector3(T.cx,T.cy-T.h*.2,T.cz));const ma=fmM(new THREE.BoxGeometry(H.w*.42,H.h*.2,H.d*.12),0x9fd3e8);fmSuOsso(s,'Head',ma,new THREE.Vector3(H.cx,H.cy-H.h*.18,H.cz+H.d*.46));},
  corona:(s,H)=>{const r=H.d*.32;const g=new THREE.Group();g.add(fmM(new THREE.CylinderGeometry(r,r,r*.5,10,1,true),0xffc21f,0x3a2a00));
    for(let i=0;i<5;i++){const c=fmM(new THREE.ConeGeometry(r*.2,r*.55,6),0xffc21f,0x3a2a00);const a=i/5*Math.PI*2;c.position.set(Math.cos(a)*r*.85,r*.5,Math.sin(a)*r*.85);g.add(c);}
    fmSuOsso(s,'Head',g,new THREE.Vector3(H.cx,H.top-r*.2,H.cz));},
  cappello:(s,H)=>{const r=H.d*.4;const g=new THREE.Group();const c=fmM(new THREE.ConeGeometry(r*.7,r*2.4,10),0x1c1a26);c.position.y=r*1.2;c.rotation.z=.18;g.add(c);
    g.add(fmM(new THREE.CylinderGeometry(r*1.5,r*1.5,r*.08,16),0x1c1a26));fmSuOsso(s,'Head',g,new THREE.Vector3(H.cx,H.top-r*.35,H.cz));},
  clown:(s,H)=>{const n=fmM(new THREE.SphereGeometry(H.d*.1,10,8),0xe01b1b,0x400000);fmSuOsso(s,'Head',n,new THREE.Vector3(H.cx,H.cy-H.h*.05,H.cz+H.d*.5));
    [-1,1].forEach(k=>{const c=fmM(new THREE.SphereGeometry(H.d*.2,10,8),0x24c8e0);fmSuOsso(s,'Head',c,new THREE.Vector3(H.cx+k*H.w*.36,H.top-H.h*.3,H.cz-H.d*.08));});},
  capelli:(s,H)=>{const c=fmM(new THREE.CapsuleGeometry(H.d*.3,H.h*.9,4,8),0xb9a77c);c.scale.x=1.5;fmSuOsso(s,'Head',c,new THREE.Vector3(H.cx,H.top-H.h*.75,H.cz-H.d*.36));
    const t=fmM(new THREE.SphereGeometry(H.d*.5,12,8,0,Math.PI*2,0,Math.PI*.5),0xb9a77c);t.scale.x=1.12;fmSuOsso(s,'Head',t,new THREE.Vector3(H.cx,H.top-H.d*.42,H.cz-H.d*.04));},
  pustole:(s,H,T)=>{[[.35,.2,.55],[-.3,.05,.58],[.1,-.25,.6],[.52,-.1,.1],[-.5,.25,0]].forEach(([x,y,z],i)=>{const p=fmM(new THREE.SphereGeometry(T.w*(.1+(i%2)*.04),8,6),0x9be23a,0x2c5a00);
    fmSuOsso(s,'Torso',p,new THREE.Vector3(T.cx+x*T.w,T.cy+y*T.h,T.cz+z*T.d));});}};
function fmMisure(B){const c=new THREE.Vector3();B.getCenter(c);const z=new THREE.Vector3();B.getSize(z);return{cx:c.x,cy:c.y,cz:c.z,w:z.x,h:z.y,d:z.z,top:B.max.y};}
/* stampo di una categoria: copia del modello, colori propri, accessori, poi stile a fumetto */
function fmTpl(tipo){const key=FM_TIPI[tipo]?tipo:'vagante';if(FM.tpl[key])return FM.tpl[key];const T=FM_TIPI[key];const Z=(FM.orig||PQ.M.z)[T.m];
  const s=THREE_GLTF.SkeletonUtils.clone(Z.scene);
  /* misura vera: con le ossa applicate (prima si misurava il modello senza ossa: 0,57 invece di 1,19, zombie di 3,8–6 m) */
  s.updateMatrixWorld(true);const vera=new THREE.Box3().setFromObject(s,true);const hv=(vera.max.y-vera.min.y)||1;const k=1.8/hv,y0=-vera.min.y;
  const u=1/k; /* misure dello stampo: 1 metro = u */
  fmFumetto(s,{tint:T.t,desat:T.d,spes:.032*u,min:.04*u});
  if(T.acc){try{const tutto=new THREE.Box3().setFromObject(s);const bx=n=>{const B=fmOssoBox(s,n);return B.isEmpty()?tutto:B;};
      const H=fmMisure(bx(['Head'])),TT=fmMisure(bx(['Torso','Abdomen']));const prima=new Set();s.traverse(o=>prima.add(o));
      FM_ACC[T.acc](s,H,TT);const pezzi=[];s.traverse(o=>{if(!prima.has(o)&&o.parent&&o.parent.isBone)pezzi.push(o);});
      pezzi.forEach(o=>fmFumetto(o,{desat:0,spes:.028*u,min:.02*u}));}
    catch(e){FM.err='accessori '+key+': '+String(e&&e.message||e);}}
  const tp={scene:s,anim:Z.anim,k:k*(T.s||1),y0,sx:T.sx||1,v:T.v||1,s:T.s||1,Z:{scene:s,anim:Z.anim,k,y0},tipo:key};FM.tpl[key]=tp;return tp;}
/* i modelli caricati: gli stampi di base diventano a fumetto (così anche la Lente), le auto si preparano a parte */
const _pqLoadFM=pqLoad;pqLoad=function(){return _pqLoadFM.apply(this,arguments).then(M=>{try{if(FM.on&&!FM.orig){FM.orig=M.z;
  M.z=[fmTpl('vagante'),fmTpl('bruto')].map(t=>({scene:t.scene,anim:t.anim,k:t.k/t.s,y0:t.y0}));}}catch(e){FM.err=String(e&&e.message||e);}return M;});};
/* zombie del mondo: modello della sua categoria */
const _pqZombieFM=pqZombie;pqZombie=function(z,i){if(!FM.on||!PQ.M||!FM.orig)return _pqZombieFM.apply(this,arguments);
  const tipo=z&&FM_TIPI[z.tipo]?z.tipo:(z&&String(z.id||'').charAt(0)==='s'?FM_SCENA[(i||0)%FM_SCENA.length]:'vagante');const T=fmTpl(tipo);
  const o=THREE_GLTF.SkeletonUtils.clone(T.scene);o.scale.set(T.k*T.sx,T.k,T.k*T.sx);o.position.y=T.y0*T.k;
  const inner=new THREE.Group();inner.add(o,pqOmbra(1.1*T.s,1.1*T.s));const g=new THREE.Group();g.add(inner);
  const mix=new THREE.AnimationMixer(o);const cam=((i||0)%2===0)||T.v>1.3;const a=mix.clipAction(pqClip(T.Z,cam?'Walk':'Idle'));a.timeScale=cam?T.v:1;a.time=((i||0)*.37)%1;a.play();
  g.userData={pq:1,inner,mix,cam,base:a,Z:T.Z,ph:(i||0)*1.3,fmTipo:tipo};return g;};
/* auto abbandonate: a fumetto, colori arrugginiti un po' più vivi */
const _pqAutoFM=pqAuto;pqAuto=function(){const g=_pqAutoFM.apply(this,arguments);try{if(FM.on)fmFumetto(g,{desat:0,spes:.045,min:.12});}catch(e){FM.err=String(e&&e.message||e);}return g;};
/* tutto il resto dello strato 3D (casse, cane, scenografia, barili, barricate): a fumetto appena compare; luci da fumetto */
const _m3SyncFM=m3Sync;m3Sync=function(Lr,c0,m){const r=_m3SyncFM.apply(this,arguments);if(!FM.on||!PQ.on||!window.THREE)return r;
  try{const now=performance.now();if(!Lr._fmLuci){Lr._fmLuci=1;Lr.sc.children.forEach(o=>{if(o.isAmbientLight)o.intensity=.45;else if(o.isDirectionalLight)o.intensity=1.5;else if(o.isHemisphereLight)o.intensity=.6;});}
    if(now-FM.t>700){FM.t=now;const gruppi=[];if(typeof S3!=='undefined'&&S3.g)gruppi.push(S3.g);if(PQ.auto)gruppi.push(PQ.auto);
      const radici=[];Lr.sc.children.forEach(o=>{if(gruppi.includes(o))o.children.forEach(c=>radici.push(c));else if(!o.isLight)radici.push(o);});
      radici.forEach(o=>{if(o.userData.fmTop)return;o.userData.fmTop=1;fmFumetto(o,{desat:.2,spes:.04,min:.05});});}}catch(e){FM.err=String(e&&e.message||e);}return r;};
/* ---------- 🧟 vetrina delle categorie ---------- */
const FM_DESC={vagante:'Il più comune: lento, a gruppi',corridore:'Magro e velocissimo',urlatrice:'Urla e chiama gli altri',bruto:'Grosso, colpi pesanti',
  sputatore:'Pustole acide, sputa da lontano',cane:'In branco, morde e scappa',operaio:'Casco giallo: resiste in testa',soldato:'Elmetto e giubbotto: corazzato',
  dottore:'Camice e mascherina',clown:'Imprevedibile',re:'Raro: guida i nidi',strega:'Rarissima',Auto:'Abbandonata, arrugginita',Cassa:'Provviste da aprire',Barile:'Fuoco nella notte',Barricata:'Strada chiusa'};
function fmVetrina(){if(document.querySelector('.fmvet'))return;if(!PQ.M||!FM.orig){toast('Carico i modelli…');pqLoad().then(()=>setTimeout(fmVetrina,50)).catch(()=>toast('Modelli non caricati'));return;}
  const el=document.createElement('div');el.className='fmvet';
  el.innerHTML='<canvas></canvas><div class="fmvnomi"></div><b class="fmvt">🧟 Categorie · stile a fumetto</b><button type="button" class="btn small" data-fmvx>✖ Chiudi</button>'+
    '<div class="fmvbar"><button type="button" class="btn small ghost" data-fmvp aria-label="Prima">◀</button><div class="fmvcap"><b></b><small></small></div><button type="button" class="btn small ghost" data-fmvn aria-label="Dopo">▶</button><button type="button" class="btn small" data-fmvg>🔲 Tutti</button></div>';
  document.body.appendChild(el);
  const cv=el.querySelector('canvas');const W=el.clientWidth||innerWidth,H=el.clientHeight||innerHeight;const r=new THREE.WebGLRenderer({canvas:cv,antialias:true});
  r.setPixelRatio(Math.min(2,devicePixelRatio||1));r.setSize(W,H,false);r.setClearColor(0x1d1714);try{r.outputColorSpace=THREE.SRGBColorSpace;}catch(e){}
  const sc=new THREE.Scene();sc.add(new THREE.HemisphereLight(0xdfe3ea,0x3a2f26,.9));const dl=new THREE.DirectionalLight(0xfff0d2,1.6);dl.position.set(-4,7,6);sc.add(dl);
  const fl=new THREE.Mesh(new THREE.PlaneGeometry(80,80),new THREE.MeshToonMaterial({color:0x3a332d,gradientMap:fmGrad()}));fl.rotation.x=-Math.PI/2;sc.add(fl);
  const tipi=['vagante','corridore','urlatrice','bruto','sputatore','cane','operaio','soldato','dottore','clown','re','strega'];
  const cols=W>H?6:3,dx=2.1,dz=3.3,righe=Math.ceil(tipi.length/cols)+1;const items=[];const pos=(i,j)=>new THREE.Vector3((i-(cols-1)/2)*dx,0,(j-(righe-1)/2)*dz);
  tipi.forEach((t,i)=>{let g;if(t==='cane'){g=g3Cane();fmFumetto(g,{desat:0,spes:.035});g.scale.setScalar(.95);g.rotation.y=-Math.PI/2;}else g=pqZombie({id:'v'+i,tipo:t},0);
    const p=pos(i%cols,Math.floor(i/cols));g.position.copy(p);sc.add(g);items.push({g,t,p});});
  const ogg=[['Auto',()=>{const a=pqAuto(0,3);a.scale.setScalar(.5);a.rotation.y=Math.PI/2.6;return a;}],['Cassa',()=>{const c=g3Zombie({k:'cassa'});fmFumetto(c,{desat:0,spes:.03});c.scale.setScalar(1.3);return c;}],
    ['Barile',()=>{const b=apoBarile();fmFumetto(b,{desat:0,spes:.03});return b;}],['Barricata',()=>{const b=apoBarricata();fmFumetto(b,{desat:0,spes:.03});b.scale.setScalar(.6);return b;}]];
  ogg.forEach(([n,f],i)=>{try{const g=f();const p=pos(i%cols+(cols>4?1:0),righe-1+Math.floor(i/cols));g.position.copy(p);sc.add(g);items.push({g,t:n,p});}catch(e){FM.err='vetrina '+n+': '+String(e&&e.message||e);}});
  const cam=new THREE.PerspectiveCamera(32,W/H,.1,300);
  /* punti da far stare nello schermo: un oggetto solo (vista grande) o tutti (griglia) */
  const punti=L=>{const P=[];L.forEach(it=>{const b=new THREE.Box3().setFromObject(it.g);if(b.isEmpty()||!isFinite(b.max.x))return;
    [b.min.x,b.max.x].forEach(x=>[b.min.y,b.max.y].forEach(y=>[b.min.z,b.max.z+(L.length>1?1.1:0)].forEach(z=>P.push(new THREE.Vector3(x,y,z)))));});return P;};
  const inquadra=(L,alto,basso)=>{const P=punti(L);const C=new THREE.Box3().setFromPoints(P).getCenter(new THREE.Vector3());const uno=L.length===1;C.y=uno?C.y*.85:.6;
    const k=uno?[.35,.95]:[.8,.6];const t=new THREE.PerspectiveCamera(32,W/H,.1,300);let d=2;
    for(;d<160;d+=.25){t.position.set(C.x,C.y+d*k[0],C.z+d*k[1]);t.lookAt(C);t.updateMatrixWorld(true);if(P.every(p=>{const v=p.clone().project(t);return Math.abs(v.x)<.9&&v.y<alto&&v.y>basso;}))break;}
    return{pos:t.position.clone(),look:C};};
  const V={i:0,tutti:false,tgt:null,look:new THREE.Vector3()};const box=el.querySelector('.fmvnomi');
  const vai=()=>{const it=items[V.i];items.forEach((x,i)=>{x.g.visible=V.tutti||i===V.i;});V.tgt=V.tutti?inquadra(items,.78,-.92):inquadra([it],.7,-.62);el.classList.toggle('tutti',V.tutti);
    el.querySelector('.fmvcap b').textContent=V.tutti?'Tutte le categorie':(FM_NOMI[it.t]||it.t);el.querySelector('.fmvcap small').textContent=V.tutti?(tipi.length+' zombie · '+ogg.length+' oggetti'):(FM_DESC[it.t]||'');
    el.querySelector('[data-fmvg]').textContent=V.tutti?'🔍 Uno':'🔲 Tutti';};
  vai();cam.position.copy(V.tgt.pos);V.look.copy(V.tgt.look);cam.lookAt(V.look);
  /* nomi sotto ogni figura nella griglia (calcolati con la vista finale della griglia) */
  {const g=inquadra(items,.78,-.92);const t=cam.clone();t.position.copy(g.pos);t.lookAt(g.look);t.updateMatrixWorld(true);
    items.forEach(it=>{const v=it.p.clone();v.z+=.95;v.project(t);const d=document.createElement('span');d.textContent=FM_NOMI[it.t]||it.t;
      d.style.left=((v.x+1)/2*100).toFixed(1)+'%';d.style.top=((1-v.y)/2*100).toFixed(1)+'%';box.appendChild(d);});}
  el.querySelector('[data-fmvp]').onclick=()=>{V.tutti=false;V.i=(V.i+items.length-1)%items.length;vai();};
  el.querySelector('[data-fmvn]').onclick=()=>{V.tutti=false;V.i=(V.i+1)%items.length;vai();};
  el.querySelector('[data-fmvg]').onclick=()=>{V.tutti=!V.tutti;vai();};
  let x0=null;cv.addEventListener('pointerdown',e=>{x0=e.clientX;});cv.addEventListener('pointerup',e=>{if(x0==null)return;const d=e.clientX-x0;x0=null;if(Math.abs(d)<40||V.tutti)return;
    V.i=(V.i+(d<0?1:items.length-1))%items.length;vai();});
  let last=performance.now();const giro=t=>{if(!document.body.contains(el))return;const dt=Math.min(.1,(t-last)/1000);last=t;
    items.forEach((it,i)=>{const u=it.g.userData;if(u&&u.mix)u.mix.update(dt);if(u&&u.zampe)u.zampe.forEach((z,k)=>{z.rotation.z=Math.sin(t/180+k*Math.PI)*.5;});
      if(!V.tutti&&i===V.i&&it.t!=='cane')it.g.rotation.y+=dt*.5;else if(it.t!=='cane'&&it.t.length>5&&FM_TIPI[it.t])it.g.rotation.y*=.9;});
    const a=1-Math.pow(.004,dt);cam.position.lerp(V.tgt.pos,a);V.look.lerp(V.tgt.look,a);cam.lookAt(V.look);r.render(sc,cam);FM.raf=requestAnimationFrame(giro);};FM.raf=requestAnimationFrame(giro);
  el.querySelector('[data-fmvx]').onclick=()=>{cancelAnimationFrame(FM.raf);try{r.dispose();}catch(e){}el.remove();};}
/* con la vetrina aperta la mappa è coperta: niente animazioni sotto */
const _zCopertaFM=zCoperta;zCoperta=function(){return _zCopertaFM.apply(this,arguments)||!!document.querySelector('.fmvet');};
/* tasto 🧟 Categorie nella barra della prova */
const _pqBarFM=pqBar;pqBar=function(){const r=_pqBarFM.apply(this,arguments);try{const b=document.querySelector('.pqbar');if(b&&!b.querySelector('[data-fmv]')){const sp=b.querySelectorAll('span');const host=sp[sp.length-1]||b;
  host.insertAdjacentHTML('afterbegin','<button type="button" data-fmv>🧟 Categorie</button>');}}catch(e){}return r;};
document.addEventListener('click',e=>{const t=e.target.closest&&e.target.closest('[data-fmv]');if(!t)return;e.stopPropagation();e.preventDefault();fmVetrina();},true);
</script>
