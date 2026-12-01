<script>
/* ===== Fase 86 — 🗺️ MAPPE: ROTAZIONE A 360°, BUSSOLA, FILTRI (nessun SQL) =====
   Mappa del Mondo (window.__mf, p19) e mappa del Gioco (GM.map, p109): rotazione con due dita e trascinando col tasto
   destro / Ctrl (dragRotate, touchZoomRotate) accesa da mpRuota (zEvery 'mappe'), tranne nella vista da dietro al mezzo
   (VC.on, p114: lì la direzione la decide la telecamera). Tasto bussola .mpbuss: la freccia segue il nord, un tocco
   riporta il nord in alto. Nel Gioco il mezzo e il superstite disegnati sul canvas tengono conto della rotazione
   (gmVeicolo/gmOmino avvolte: angolo − direzione della mappa).
   Mondo: filtri .mpfil (🏠 Case · 🧑 Superstiti · 🎁 Risorse · 🧟 Nemici) → classi body.mpf-<k> che nascondono quei
   segnaposti (MP_CAT), scelta salvata in zsh_mpf; anello colorato per categoria (classi .lm-*). */
const MP={off:new Set()};
try{(JSON.parse(localStorage.getItem('zsh_mpf')||'[]')||[]).forEach(k=>MP.off.add(k));}catch(e){}
const MP_CAT=[['case','🏠','Case'],['sup','🧑','Superstiti'],['ris','🎁','Risorse'],['nem','🧟','Nemici']];
function mpFiltri(){MP_CAT.forEach(([k])=>document.body.classList.toggle('mpf-'+k,MP.off.has(k)));}
function mpRuota(m){try{if(!m||!m.dragRotate)return;if(typeof VC!=='undefined'&&VC.on)return;
    if(!m.dragRotate.isEnabled())m.dragRotate.enable();if(m.touchZoomRotate&&m.touchZoomRotate.enableRotation)m.touchZoomRotate.enableRotation();
    if(m.keyboard&&m.keyboard.enableRotation)m.keyboard.enableRotation();}catch(e){}}
function mpBuss(m,host,cls){try{if(!m||!host||!document.body.contains(host))return;let b=host.querySelector('.mpbuss');
    if(!b){host.insertAdjacentHTML('beforeend',`<button type="button" class="mpbuss ${cls||''}" aria-label="Nord in alto" title="Nord in alto"><i>▲</i><small>N</small></button>`);b=host.querySelector('.mpbuss');
      b.addEventListener('click',e=>{e.stopPropagation();try{m.easeTo({bearing:0,duration:500});}catch(x){}});}
    const br=Math.round(m.getBearing()||0);const t=`rotate(${-br}deg)`;if(b.dataset.r!==String(br)){b.dataset.r=br;b.querySelector('i').style.transform=t;b.classList.toggle('girata',Math.abs(br)>2);}}catch(e){}}
function mpFilHTML(){return`<button type="button" class="mpfilbtn ${MP.off.size?'filtrata':''}" data-mpfo aria-label="Cosa mostrare sulla mappa">👁️<small>Mostra</small></button><div class="mpfil" role="group" aria-label="Mostra sulla mappa" hidden><b>Mostra sulla mappa</b>${MP_CAT.map(([k,ic,t])=>`<button type="button" data-mpf="${k}" class="c-${k} ${MP.off.has(k)?'off':''}" aria-pressed="${!MP.off.has(k)}">${ic}<small>${t}</small><i>${MP.off.has(k)?'nascosti':'visibili'}</i></button>`).join('')}</div>`;}
function mpFil(host){if(!host||host.querySelector('.mpfil'))return;host.insertAdjacentHTML('beforeend',mpFilHTML());const P=host.querySelector('.mpfil'),O=host.querySelector('[data-mpfo]');O.onclick=e=>{e.stopPropagation();P.hidden=!P.hidden;};
  host.querySelectorAll('[data-mpf]').forEach(b=>b.onclick=e=>{e.stopPropagation();const k=b.dataset.mpf;if(MP.off.has(k))MP.off.delete(k);else MP.off.add(k);
    try{localStorage.setItem('zsh_mpf',JSON.stringify([...MP.off]));}catch(x){}b.classList.toggle('off',MP.off.has(k));b.setAttribute('aria-pressed',String(!MP.off.has(k)));b.querySelector('i').textContent=MP.off.has(k)?'nascosti':'visibili';O.classList.toggle('filtrata',MP.off.size>0);mpFiltri();
    });}
zEvery(()=>{try{if(document.hidden)return;mpFiltri();
    const lm=window.__mf;if(lm&&lm.map&&document.body.contains(lm.map.getContainer())){const m=lm.map;mpRuota(m);const host=m.getContainer().parentNode;if(S.tab==='mappa'&&host){mpBuss(m,host,'mondo');mpFil(host);}}
    if(typeof GM!=='undefined'&&GM.on&&GM.map){mpRuota(GM.map);const g=document.getElementById('gmap');if(g)mpBuss(GM.map,g,'gioco');}}catch(e){}},700,'mappe');
/* Gioco: il mezzo e il superstite sul canvas girano con la mappa */
function mpRad(){try{return(typeof GM!=='undefined'&&GM.map?GM.map.getBearing():0)*Math.PI/180;}catch(e){return 0;}}
const _gmVeicolo86=gmVeicolo;gmVeicolo=function(x,cx,cy,a){const A=[...arguments];A[3]=(a||0)-mpRad();return _gmVeicolo86.apply(this,A);};
const _gmOmino86=gmOmino;gmOmino=function(x,cx,cy,a){const A=[...arguments];A[3]=(a||0)-mpRad();return _gmOmino86.apply(this,A);};
</script>
