<script>
/* =========================================================
   ⛰️ MODELLI 3D ALLA QUOTA DEL TERRENO (nessun SQL)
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
const _m3SyncQT=m3Sync;m3Sync=function(Lr,c0,m){const r=_m3SyncQT.apply(this,arguments);
  try{qtPrepara(m);if(!QT.on)return r;
    /* zombie e casse: la loro y viene rimessa a ogni giro dal codice di prima (0 o il saltello), si aggiunge la quota */
    const L=((typeof ZM!=='undefined'&&ZM.L)||[]);const byId={};L.forEach(z=>{byId[z.id]=z;});
    Object.entries(Lr.obj||{}).forEach(([id,g])=>{const z=byId[id];if(!z)return;g.position.y+=qtQuota(m,z.lon,z.lat);});
    /* scenografia (p138) e auto della prova (p139): stanno a y=0, prendono la quota del loro punto */
    const fissa=grp=>{if(!grp)return;grp.children.forEach(o=>{const u=o.userData;if(!u.qll)u.qll=qtLL(c0,o.position.x,o.position.z);o.position.y=qtQuota(m,u.qll[0],u.qll[1]);});};
    if(typeof S3!=='undefined')fissa(S3.g);if(typeof PQ!=='undefined')fissa(PQ.auto);}catch(e){}
  return r;};
</script>
