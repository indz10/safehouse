<script>
/* ===== Fase 88 — 🏙️ LA MAPPA UNICA IN 3D (nessun SQL) =====
   La Mappa del Mondo parte in 3D (m3Auto, zEvery 'mappa-3d'): tocca da sola il tasto .lm-3d di p19 (palazzi alti, finestre,
   luce, colline, strati w3-* di p111, fortificazioni fzw di p115) una volta per mappa, se il telefono regge (m3Puo: g3Puo
   di p110 + scelta zsh_mu3d, salvata quando il giocatore tocca 🏙️ 3D a mano). Zombie e casse diventano modelli 3D
   (strato zw3, m3Strato: g3Zombie di p110 sui punti di ZM.L, gambe che si muovono); i loro segnaposti restano come
   bersaglio del tocco, trasparenti (body.mu3d .lm-zm). Si tocca tutto: palazzi alzati (bld3d, p65), attività e servizi
   (poi-* di p19) e ora anche i posti coi nomi del 3D (w3-posti / w3-posti-pt → lmPoi). Senza 3D (telefono debole o
   spento a mano) tutto torna come prima. */
const M3={auto:false,err:null};
function m3Puo(){try{const v=localStorage.getItem('zsh_mu3d');if(v==='0')return false;}catch(e){}
  if(window.__noHello&&!window.__mu3d)return false;return typeof g3Puo==='function'?g3Puo():true;}
function m3On(m){try{return !!(m&&m.getLayer&&m.getLayer('bld3d')&&m.getLayoutProperty('bld3d','visibility')==='visible');}catch(e){return false;}}
/* il giocatore che tocca 🏙️ 3D a mano decide per le volte dopo */
document.addEventListener('click',e=>{const b=e.target&&e.target.closest&&e.target.closest('.lm-3d');if(!b||M3.auto)return;
  setTimeout(()=>{try{localStorage.setItem('zsh_mu3d',b.classList.contains('on')?'1':'0');}catch(x){}},60);},true);
function m3Auto(){const lm=window.__mf;if(S.tab!=='mappa'||!lm||!lm.map)return;const m=lm.map;
  document.body.classList.toggle('mu3d',m3On(m));
  if(m._m3a||!m3Puo())return;if(m.isStyleLoaded&&!m.isStyleLoaded())return;const b=m.getContainer().closest('.lmap');const t=b&&b.querySelector('.lm-3d');if(!t)return;
  m._m3a=1;if(!t.classList.contains('on')){M3.auto=true;try{t.click();}finally{setTimeout(()=>{M3.auto=false;},120);}}m3Posti(m);}
/* posti coi nomi del 3D: toccabili come le attività */
function m3Posti(m){if(m._m3p)return;m._m3p=1;const tap=e=>{const f=e.features&&e.features[0];if(!f)return;
    if(m.queryRenderedFeatures(e.point,{layers:['poi-biz','poi-pub','poi-cand','poi-hid'].filter(id=>m.getLayer(id))}).some(x=>x&&x.layer&&/^poi-/.test(x.layer.id)))return;  // l'icona dell'attività ha già la sua scheda
    const p=f.properties||{};const c=f.geometry.coordinates;const sub=p.subclass||p.class||'';const nm=p['name:it']||p.name||'Posto';
    const lmm=(window.__mf&&window.__mf.m)||{};const d=lmm.lat!=null?lmDist(lmm.lat,lmm.lon,c[1],c[0]):null;
    lmPoi(nm,(typeof POI_N!=='undefined'&&POI_N[sub])||'Posto',d,[c[1],c[0]],false);};
  M3.tap=tap;
  ['w3-posti','w3-posti-pt'].forEach(id=>{try{m.on('click',id,tap);m.on('mouseenter',id,()=>{m.getCanvas().style.cursor='pointer';});m.on('mouseleave',id,()=>{m.getCanvas().style.cursor='';});}catch(e){}});}
zEvery(()=>{try{if(!document.hidden)m3Auto();}catch(e){}},800,'mappa-3d');
/* 🧟 zombie e 📦 casse come modelli 3D sulla mappa */
function m3K(m){const z=(m&&m.getZoom&&m.getZoom())||17;return Math.max(2.2,Math.min(9,2.4*Math.pow(2,17.6-z)));}
function m3Strato(){const T=THREE;return{id:'zw3',type:'custom',renderingMode:'3d',
  onAdd(map,gl){this.map=map;this.cam=new T.Camera();this.sc=new T.Scene();this.sc.add(new T.AmbientLight(0xffffff,.75));const d=new T.DirectionalLight(0xffffff,1.1);d.position.set(-40,90,-30);this.sc.add(d);
    this.r=new T.WebGLRenderer({canvas:map.getCanvas(),context:gl,antialias:true});this.r.autoClear=false;this.obj={};},
  render(gl,mtx){try{const m=this.map;if(!m3On(m))return;const c0=m._m3c||(m._m3c=(()=>{const c=m.getCenter();return{lat:c.lat,lon:c.lng};})());
    const mc=maplibregl.MercatorCoordinate.fromLngLat([c0.lon,c0.lat],0),s=mc.meterInMercatorCoordinateUnits();
    const l=new T.Matrix4().makeTranslation(mc.x,mc.y,mc.z).scale(new T.Vector3(s,-s,s)).multiply(new T.Matrix4().makeRotationAxis(new T.Vector3(1,0,0),Math.PI/2));
    this.cam.projectionMatrix=new T.Matrix4().fromArray(mtx).multiply(l);const n=m3Sync(this,c0,m);this.r.resetState();this.r.render(this.sc,this.cam);if(n)m.triggerRepaint();}catch(e){M3.err=String(e&&e.message||e);}}};}
function m3Sync(Lr,c0,m){const L=((typeof ZM!=='undefined'&&ZM.L)||[]).filter(z=>!z.preso).slice(0,40);const vivi={};const k=m3K(m);const t=performance.now()/1000;
  const kx=111320*Math.cos(c0.lat*Math.PI/180),ky=110540;
  L.forEach((z,i)=>{vivi[z.id]=1;let g=Lr.obj[z.id];if(!g){try{g=g3Zombie(z);}catch(e){return;}Lr.obj[z.id]=g;Lr.sc.add(g);g.rotation.y=(i*1.7)%6.28;}
    g.position.set((z.lon-c0.lon)*kx,0,-(z.lat-c0.lat)*ky);g.scale.setScalar(k*(z.k==='cassa'?1:((typeof ARN_ZL!=='undefined'&&ARN_ZL[z.tipo]&&ARN_ZL[z.tipo].s)||1)));
    if(z.k!=='cassa'){g.position.y=Math.abs(Math.sin(t*2+i))*.15*k;try{g3Cammina(g,t+i,true);}catch(e){}}});
  Object.keys(Lr.obj).forEach(id=>{if(!vivi[id]){Lr.sc.remove(Lr.obj[id]);delete Lr.obj[id];}});return L.length;}
async function m3Modelli(){const lm=window.__mf;if(S.tab!=='mappa'||!lm||!lm.map)return;const m=lm.map;
  if(!m3On(m)){if(m.getLayer&&m.getLayer('zw3')){try{m.removeLayer('zw3');}catch(e){}m._m3c=null;}return;}
  if(m.getLayer('zw3')||m._m3l)return;m._m3l=1;try{await g3Load();if(!window.THREE||m.getLayer('zw3'))return;m.addLayer(m3Strato());}catch(e){M3.err=String(e&&e.message||e);}finally{m._m3l=0;}}
zEvery(()=>{try{if(!document.hidden)m3Modelli();}catch(e){}},1500,'mappa-3d-modelli');
</script>
