<script>
/* ===== Fase 82 — 🏘️ COMPLESSI DI CASE (migrazione 067) =====
   Quante case ci sono in un edificio, con un sistema misto:
   1) dalla mappa (cxCalc): civici e ingressi di OpenStreetMap dentro l'edificio (bGeomFetch di p42, v:2) e le casette
      dello stesso complesso (attaccate all'edificio o con lo stesso civico); bifamiliare = 2, schiera senza civici =
      superficie ÷ 70 m². Prima di aprire la scheda di un edificio (wSheet avvolta) cxCheck manda il conto al server
      (world_unita_osm) con i punti delle casette: le casette separate diventano UNA griglia (stesso edificio base);
   2) chi ci abita lo dice o lo corregge (riquadro .cxbox nella pagina della sua casa → world_unita_set, 1 = casa singola);
   3) se la mappa non sa niente: stima del server con la superficie.
   La griglia (wAppHTML di p123) dice da dove viene il numero e il pulsante "Compra 1 … su N". */
const CX={fatti:{}};
const CX_CASA=['yes','house','detached','semidetached_house','terrace','residential','bungalow',''];
function cxArea(p){let a=0;for(let i=0,j=p.length-1;i<p.length;j=i++)a+=p[j][0]*p[i][1]-p[i][0]*p[j][1];return Math.abs(a)/2;}
function cxCen(p){let A=0,cx=0,cy=0;for(let i=0;i<p.length;i++){const[x1,y1]=p[i],[x2,y2]=p[(i+1)%p.length];const c=x1*y2-x2*y1;A+=c;cx+=(x1+x2)*c;cy+=(y1+y2)*c;}
  if(Math.abs(A)<1e-9)return[p.reduce((s,q)=>s+q[0],0)/p.length,p.reduce((s,q)=>s+q[1],0)/p.length];return[cx/(3*A),cy/(3*A)];}
function cxTocca(a,b){for(const[x,y]of a.p)if(bEdgeM(b.p,x,y)<1.2)return true;for(const[x,y]of b.p)if(bEdgeM(a.p,x,y)<1.2)return true;return false;}
function cxCasetta(b){return CX_CASA.includes(b.b||'')&&(b.lv||1)<=3&&cxArea(b.p)<=260;}
/* g = forma salvata (v:2), lat/lon = punto da cui sono misurati i metri */
function cxCalc(g,lat,lon){if(!g||!g.main)return null;const M=g.main;const casa=CX_CASA.includes(M.b||'')&&(M.lv||1)<=3;
  let gruppo=[M];
  if(casa){const altri=(g.near||[]).filter(cxCasetta);let nuovi=true;
    while(nuovi&&gruppo.length<12){nuovi=false;for(const b of altri){if(gruppo.includes(b))continue;
      const stesso=M.hn&&b.hn&&M.hn===b.hn&&(M.st||'')===(b.st||'');if(stesso||gruppo.some(x=>cxTocca(x,b))){gruppo.push(b);nuovi=true;}}}
    if(cxArea(M.p)>260&&M.b!=='terrace')gruppo=[M];}  // un palazzo grande non si unisce alle casette
  const u=b=>{const c=b.civ||0;if(b.b==='semidetached_house')return Math.max(2,c);if(b.b==='terrace'&&c<2)return Math.max(2,Math.round(cxArea(b.p)/70));return Math.max(1,c);};
  const n=gruppo.reduce((s,b)=>s+u(b),0);
  const tipo=gruppo.length>1?'complesso':M.b==='terrace'?'villette':M.b==='semidetached_house'?'bifamiliare':'condominio';
  // condominio grande con un solo portone: decide la superficie (server), non i civici
  if(gruppo.length<2&&!casa)return null;if(n<2)return null;
  const kx=111320*Math.cos(lat*Math.PI/180),ky=110540;
  const membri=gruppo.filter(b=>b!==M).map(b=>{const[x,y]=cxCen(b.p);return{lat:+(lat+y/ky).toFixed(5),lon:+(lon+x/kx).toFixed(5)};});
  return{n,tipo,membri};}
async function cxCheck(bid,lat,lon){try{if(!S.user||lat==null||typeof bGeom!=='function')return;const k=lat.toFixed(5)+'_'+lon.toFixed(5);if(CX.fatti[k])return;
    let mem=null;try{mem=JSON.parse(localStorage.getItem('zsh_cx_'+k)||'null');}catch(e){}if(mem&&Date.now()-mem<7*864e5){CX.fatti[k]=1;return;}
    let g=await bGeom(lat,lon);if(!g||!g.v)g=await bGeomFetch(lat,lon,'zsh_bg2_'+k,true);if(!g)return;CX.fatti[k]=1;try{localStorage.setItem('zsh_cx_'+k,String(Date.now()));}catch(e){}
    const c=cxCalc(g,lat,lon);if(!c)return;
    await SB.rpc('world_unita_osm',{p_bid:bid,p_lat:lat,p_lon:lon,p_n:c.n,p_tipo:c.tipo,p_membri:c.membri});}catch(e){}}
/* prima di aprire un edificio: si conta quante case ci sono (al massimo 4 s) */
const _wSheet82=wSheet;wSheet=async function(bid,lat,lon){try{if(S.user&&lat!=null){const k=(+lat).toFixed(5)+'_'+(+lon).toFixed(5);
    if(!CX.fatti[k]){openSheet('🌍 Edificio del mondo','<p><span class="spin"></span> Controllo l’edificio…</p>',()=>{});await Promise.race([cxCheck(bid,+lat,+lon),new Promise(r=>setTimeout(r,4000))]);}}}catch(e){}
  return _wSheet82.apply(this,arguments);};
/* 🏠 chi ci abita dice quante case ci sono nel suo edificio */
async function cxBox(c){if(!c||c.querySelector('.cxbox'))return;let d=null;try{const{data,error}=await SB.rpc('world_unita_set',{p_n:null});if(error)throw error;d=data;}catch(e){return;}if(!d||!d.ok||!c.isConnected)return;
  let n=+d.n||1;const occ=(d.abitanti||0)+(d.comprati||0);const fonte={mappa:'contate dalla mappa',abitante:'detto da chi ci abita',stima:'stima dalla superficie'}[d.fonte]||'';
  c.insertAdjacentHTML('beforeend',`<div class="cxbox"><b>🏘️ Quante case ci sono nel tuo edificio?</b><small>Adesso: ${d.condo?n:1} (${d.condo?fonte:'casa singola'}) · occupate ${occ}. Se non è giusto, correggilo: vale per tutti.</small>
    <div class="cxrow"><button class="btn small ghost" data-cxm aria-label="Una in meno">−</button><b data-cxn>${d.condo?n:1}</b><button class="btn small ghost" data-cxp aria-label="Una in più">+</button><button class="btn small" data-cxs>Salva</button></div><small data-cxi class="muted"></small></div>`);
  const box=c.querySelector('.cxbox');let v=d.condo?n:1;const paint=()=>{box.querySelector('[data-cxn]').textContent=v;box.querySelector('[data-cxi]').textContent=v===1?'1 = casa singola: niente appartamenti da comprare':`${v} case: ognuno può comprarne una libera`;};paint();
  box.querySelector('[data-cxm]').onclick=()=>{if(v>Math.max(1,occ)){v--;paint();}};box.querySelector('[data-cxp]').onclick=()=>{if(v<60){v++;paint();}};
  box.querySelector('[data-cxs]').onclick=async e=>{const b=e.currentTarget;b.disabled=true;try{const{data,error}=await SB.rpc('world_unita_set',{p_n:v});if(error)throw error;toast(data.msg);}catch(x){toast('Non riuscito');}b.disabled=false;};}
const _houseSheet82=houseSheet;houseSheet=async function(h){const r=await _houseSheet82.apply(this,arguments);try{if(h&&h.home&&S.user){const c=document.querySelector('#sheet.open .sheet-b');if(c)await cxBox(c);}}catch(e){}return r;};
/* 82b: la forma del palazzo presa subito dalla mappa (disegno e altezza del riquadro toccato): se OpenStreetMap è lenta
   o non risponde, il server sa lo stesso quanto è grande (world_shape_put senza 'v': quella di OpenStreetMap la sostituisce dopo) */
const _wFromTile82=wFromTile;wFromTile=function(feats,lat,lon){const r=_wFromTile82.apply(this,arguments);try{if(r)for(const f of feats||[]){const g=f.geometry;const polys=g.type==='Polygon'?[g.coordinates]:g.type==='MultiPolygon'?g.coordinates:[];
    const hit=polys.find(pl=>pl[0]&&wInRing(pl[0],lon,lat));if(hit){CX.tile={lat:r.lat,lon:r.lon,ring:hit[0],h:+((f.properties||{}).render_height)||0,t:Date.now()};break;}}}catch(e){}return r;};
async function cxTileShape(lat,lon){try{const T=CX.tile;if(!T||Date.now()-T.t>20000||Math.abs(T.lat-lat)>2e-5||Math.abs(T.lon-lon)>2e-5)return;
    const k=lat.toFixed(5)+'_'+lon.toFixed(5);try{if(localStorage.getItem('zsh_bg2_'+k))return;}catch(e){}
    const kx=111320*Math.cos(lat*Math.PI/180),ky=110540;let R=T.ring.slice(0,-1);if(R.length>40){const st=Math.ceil(R.length/40);R=R.filter((_,i)=>i%st===0);}
    const p=R.map(([x,y])=>[Math.round((x-lon)*kx*10)/10,Math.round((y-lat)*ky*10)/10]);if(p.length<3)return;
    await SB.rpc('world_shape_put',{p_k:k,p_kind:'geo',p_val:{tile:1,main:{p,lv:T.h>0?Math.max(1,Math.round(T.h/3)):0,b:'',civ:0},near:[],pools:[]}});}catch(e){}}
const _cxCheck82=cxCheck;cxCheck=async function(bid,lat,lon){await cxTileShape(lat,lon);return _cxCheck82.apply(this,arguments);};
/* 82b: edificio grande → prezzo più alto, detto chiaramente */
const _wSheet82b=wSheet;wSheet=async function(){const r=await _wSheet82b.apply(this,arguments);try{const Q=typeof F79!=='undefined'&&F79.q&&F79.q.r;const c=document.querySelector('#sheet.open .sheet-b');
    if(Q&&+Q.molt>1&&c&&!c.querySelector('.cxmolt')){const b=c.querySelector('button[data-wbuy]');if(b)b.insertAdjacentHTML('beforebegin',`<p class="cxmolt">🏗️ Edificio grande: prezzo ×${String(Q.molt).replace('.',',')} (si compra tutto intero; più è grande, più costa)</p>`);}}catch(e){}return r;};
</script>
