<script>
/* =========================================================
   🏚️ SCENOGRAFIA 3D SULLA MAPPA DEL MONDO (nessun SQL)
   Con il 3D acceso e da zoom 15 in su, lungo le strade VERE (dai dati della mappa, quindi in ogni posto del mondo)
   compaiono modelli 3D come nel Gioco (p116): auto bruciate, macerie, barili in fiamme col fumo, barricate e zombie
   di scena che barcollano (non si combattono). Posti decisi da apoHash delle coordinate della strada: sempre gli
   stessi tornando sul posto; a metà via, mai sugli incroci. Stesso strato Three.js degli zombie del Mondo (zw3, p132):
   m3Sync avvolta. Si spengono con 👁️ Mostra → 🎭 Scenografia (p137). Con i modelli accesi le auto disegnate (p2-auto)
   si nascondono, per non averle doppie.
   ========================================================= */
const S3={g:null,c:null,z:0,fuochi:[],zombie:[],n:0,err:null};
const S3_MAX=40,S3_R=380;
function s3Strade(m,c0,cx,cy){let F=[];try{F=m.querySourceFeatures('omt',{sourceLayer:'transportation'});}catch(e){return[];}
  const kx=111320*Math.cos(c0.lat*Math.PI/180),ky=110540;const out=[];const visti=new Set();
  F.forEach(f=>{const cl=f.properties&&f.properties.class;if(!/^(primary|secondary|tertiary|minor|service)$/.test(cl||''))return;
    const G=f.geometry;const L=G.type==='LineString'?[G.coordinates]:G.type==='MultiLineString'?G.coordinates:[];
    L.forEach(line=>{for(let i=1;i<line.length;i++){const a=line[i-1],b=line[i];
      const ax=(a[0]-c0.lon)*kx,ay=-(a[1]-c0.lat)*ky,bx=(b[0]-c0.lon)*kx,by=-(b[1]-c0.lat)*ky;
      if(Math.hypot((ax+bx)/2-cx,(ay+by)/2-cy)>S3_R)continue;const k=ax.toFixed(1)+','+ay.toFixed(1)+','+bx.toFixed(1)+','+by.toFixed(1);if(visti.has(k))continue;visti.add(k);
      out.push([ax,ay,bx,by,a[0],a[1],b[0],b[1],cl]);}});});return out;}
/* libera la memoria grafica di un gruppo tolto (geometrie e materiali sono creati nuovi per ogni modello) */
function s3Libera(g){if(!g)return;S3.fuochi=[];S3.zombie=[];try{if(g.parent)g.parent.remove(g);}catch(e){}
  g.traverse(o=>{try{if(o.geometry)o.geometry.dispose();const M=o.material;(Array.isArray(M)?M:M?[M]:[]).forEach(x=>x.dispose());}catch(e){}});}
function s3Rifai(Lr,c0,m,cx,cy){s3Libera(S3.g);const g=S3.g=new THREE.Group();S3.fuochi=[];S3.zombie=[];Lr.sc.add(g);let n=0;
  const segs=s3Strade(m,c0,cx,cy).sort((p,q)=>Math.hypot((p[0]+p[2])/2-cx,(p[1]+p[3])/2-cy)-Math.hypot((q[0]+q[2])/2-cx,(q[1]+q[3])/2-cy));
  for(const s of segs){if(n>=S3_MAX)break;const[ax,ay,bx,by,la,oa,lb,ob,cl]=s;const L=Math.hypot(bx-ax,by-ay);if(L<10)continue;
    const h=apoHash(la*1e4,oa*1e4,lb*1e4,ob*1e4);if(h%3)continue;
    const ux=(bx-ax)/L,uy=(by-ay)/L,lato=h&8?1:-1,off=cl==='primary'?7:cl==='secondary'?6:4.6;const k=.3+((h>>5)%40)/100;
    const px=ax+(bx-ax)*k-uy*off*lato,py=ay+(by-ay)*k+ux*off*lato,ang=-Math.atan2(uy,ux);const tipo=(h>>8)%6;let o;
    try{if(tipo===0||tipo===5)o=apoAuto(h);else if(tipo===1)o=apoMacerie(h);else if(tipo===2){o=apoBarile();const f=apoFumo();o.add(f);S3.fuochi.push(o);}
      else if(tipo===3)o=apoBarricata(h);else{o=apoZombie(h);S3.zombie.push(o);}}catch(e){S3.err=String(e&&e.message||e);continue;}
    o.position.set(px,0,py);o.rotation.y=ang+(tipo===0?(h%5-2)*.15:0);o.userData.base=o.scale.x;g.add(o);n++;}
  S3.n=n;return n;}
function s3Aggiorna(Lr,c0,m){if(typeof apoAuto!=='function'||typeof apoHash!=='function')return 0;
  const on=m.getZoom()>=15&&!(typeof p2SenzaScena==='function'&&p2SenzaScena());if(!on){if(S3.g){s3Libera(S3.g);S3.g=null;S3.c=null;}return 0;}
  const c=m.getCenter();const kx=111320*Math.cos(c0.lat*Math.PI/180),ky=110540;const x=(c.lng-c0.lon)*kx,y=-(c.lat-c0.lat)*ky;
  /* strade non ancora caricate (salto in un posto nuovo): si riprova ogni 2,5 s finché i pezzi sono pochi */
  if(!S3.g||!S3.c||S3.c0!==c0||Math.hypot(x-S3.c.x,y-S3.c.y)>120||(S3.n<8&&Date.now()-(S3.t||0)>2500)){S3.c={x,y};S3.c0=c0;S3.t=Date.now();try{s3Rifai(Lr,c0,m,x,y);}catch(e){S3.err=String(e&&e.message||e);}}
  /* grandi abbastanza da vedersi dall'alto, ma non giganti da vicino */
  const sc=Math.max(2.2,Math.min(7,2.4*Math.pow(2,(17.6-m.getZoom())*.8)));S3.g.children.forEach(o=>o.scale.setScalar((o.userData.base||1)*sc));
  const t=performance.now()/1000;
  S3.fuochi.forEach((o,i)=>{const f=o.userData.fuoco;if(f){const s=1+Math.sin(t*14+i)*.18;f[0].scale.set(s,1+Math.sin(t*11+i)*.25,s);f[1].scale.setScalar(1+Math.sin(t*17+i)*.2);}
    o.children.forEach(cc=>{if(cc.userData.fumo)cc.children.forEach((s2,j)=>{s2.position.y=2.6+j*1.6+((t*.8+j*.4)%1.6);});});});
  S3.zombie.forEach(z=>{const u=z.userData;try{g3Cammina(z,t+(u.ph||0),true);}catch(e){}z.rotation.y+=Math.sin(t*.5+(u.ph||0))*.004;});
  return S3.n;}
const _m3SyncS3=m3Sync;m3Sync=function(Lr,c0,m){
  /* origine dei modelli vicina a quello che guardi (lontano, i numeri grandi farebbero tremare i modelli) */
  try{const c=m.getCenter();if(trM(c.lat,c.lng,c0.lat,c0.lon)>4000){m._m3c={lat:c.lat,lon:c.lng};m.triggerRepaint();return 1;}}catch(e){}const n=_m3SyncS3.apply(this,arguments);let k=0;try{k=s3Aggiorna(Lr,c0,m);}catch(e){S3.err=String(e&&e.message||e);}
  /* con i modelli 3D accesi le auto disegnate si nascondono */
  try{const v=k>0?'none':(typeof p2SenzaScena==='function'&&p2SenzaScena()?'none':'visible');if(m.getLayer('p2-auto')&&m.getLayoutProperty('p2-auto','visibility')!==v)m.setLayoutProperty('p2-auto','visibility',v);}catch(e){}
  return n+k;};
/* 3D spento: lo strato zw3 sparisce e m3Sync non gira più → modelli liberati e auto disegnate rimesse */
function s3Auto2d(m,v){try{if(m.getLayer('p2-auto')&&m.getLayoutProperty('p2-auto','visibility')!==v)m.setLayoutProperty('p2-auto','visibility',v);}catch(e){}}
const _m3ModelliS3=m3Modelli;m3Modelli=async function(){const r=await _m3ModelliS3.apply(this,arguments);
  try{const lm=window.__mf,m=lm&&lm.map;if(m&&m.getLayer&&!m.getLayer('zw3')){if(S3.g){s3Libera(S3.g);S3.g=null;S3.c=null;S3.n=0;}
    s3Auto2d(m,typeof p2SenzaScena==='function'&&p2SenzaScena()?'none':'visible');}}catch(e){}return r;};
</script>
