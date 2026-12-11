<script>
/* =========================================================
   🎒 PARTENZE DELLE SPEDIZIONI — correzioni SET-02c (migrazione 077: BUG-026…030)
   - Una sola scheda "🎒 Chi parte?" (sp3Parti) per ogni partenza: scheda Spedizioni, posti (p94), Lente (p92), casse (p90).
     SB.rpc avvolta (zEvery 'partenze'): world_sped_parti e world_cassa_manda chiamati dall'app passano di qui.
   - 🏠 Prima la casa di partenza (tutte le tue case; di partenza la casa vera, o quella già scelta: mai la più vicina in
     automatico), poi chi parte: il superstite principale o gli 🎒 Esploratori che dormono IN QUELLA casa (gli altri no).
     Distanza, durata, energia, cibo, carburante, rischio e bottino calcolati da quella casa (sp3Costo = supCalc).
   - Il server riceve la casa (p_casa) e la controlla: world_sped_parti_da / world_cassa_manda2 (prenotazione della cassa,
     annullata se la partenza fallisce). Se le unità non si caricano: messaggio d'errore, mai il vecchio sistema in silenzio.
   - Stati: sp3Stato(posto) dalle spedizioni del server → "🎒 In spedizione: chi, da quale casa, quanto manca" col
     pulsante grigio, "📦 Raccogli" quando è tornato, "Già visitato" dopo (12 ore). Usati in p82, p90, p92, p94.
   - Mappa: supMe/supMarks riscritte: ogni percorso parte dalla casa registrata nella spedizione; il "Tu" si muove solo
     con una spedizione personale; ogni Esploratore in viaggio ha il suo segnaposto; più spedizioni insieme.
   ========================================================= */
const SP3={casa:null,cmk:new Map()};
const SP3_ST={libero:['✅','pronto'],in_sped:['🎒','in spedizione'],ferito:['🩹','ferito: parte solo al 100%'],fuori:['⚔️','fuori in missione'],senza_letto:['🛏️','senza letto']};
function sp3Case(){return supPlaces().filter(h=>h.bid);}
function sp3CasaNome(bid,nome){const h=supPlaces().find(x=>x.bid&&x.bid===bid);if(h)return(h.home?'❤️ ':'🔑 ')+(h.label||(h.home?'Casa tua':'Casa comprata'));
  return nome?nome+' (non è più tua)':'casa di partenza non registrata';}
function sp3Km(h,lat,lon){if(!h||lat==null)return null;return Math.max(0.2,Math.round(trM(h.lat,h.lon,lat,lon)/10)/100);}
function sp3Costo(km){const c=supCalc(km);const mz=c.mz||'piedi';const carb=Math.ceil(km*2*((typeof MZS!=='undefined'&&MZS[mz]&&MZS[mz].carb)||0));
  return Object.assign({},c,{cibo:2+Math.ceil(km),carb});}
/* stato di un posto o di una cassa rispetto alle tue spedizioni (dati del server, quindi anche dopo aver riaperto l'app) */
function sp3Stato(q){const L=(SUP.d&&SUP.d.spedizioni)||[];if(!q)return null;
  const m=x=>(q.cassa&&x.cassa===q.cassa)||(!q.cassa&&q.lat!=null&&Math.abs(x.lat-q.lat)<0.0003&&Math.abs(x.lon-q.lon)<0.0004);
  const via=L.find(x=>x.stato==='via'&&m(x));if(via)return{via,ok:new Date(via.end_at)<=Date.now()};
  const gia=L.find(x=>x.stato!=='via'&&m(x)&&Date.now()-new Date(x.start_at)<12*3600e3);return gia?{gia}:null;}
function sp3Chi(x){return x.chi||(x.unita==='vecchia'?'Spedizione di prima':'Il tuo superstite');}
function sp3StatoHTML(st){if(!st)return'';if(st.via){const x=st.via;const da=x.casa?' da '+esc(sp3CasaNome(x.casa,x.casa_nome)):'';
    return`<div class="sp3st"><small>🎒 <b>${esc(sp3Chi(x))}</b>${da} · ${st.ok?'✅ è tornato':'torna fra <i data-sp3t="'+esc(x.end_at)+'">'+supLeft(x.end_at)+'</i>'}</small>${st.ok?`<button class="btn small" data-sp3rac="${x.id}">📦 Raccogli</button>`:'<button class="btn small" disabled>🎒 In spedizione</button>'}</div>`;}
  const h=Math.max(1,Math.ceil((12*3600e3-(Date.now()-new Date(st.gia.start_at)))/3600e3));
  return`<div class="sp3st"><small>✅ Già visitato: si riempie di nuovo fra ${h} ${h===1?'ora':'ore'}</small><button class="btn small" disabled>Già visitato</button></div>`;}
document.addEventListener('click',e=>{const b=e.target.closest&&e.target.closest('[data-sp3rac]');if(!b)return;e.preventDefault();e.stopPropagation();supRaccogli(b.dataset.sp3rac,b);},true);
zEvery(()=>{try{document.querySelectorAll('[data-sp3t]').forEach(s=>{s.textContent=supLeft(s.dataset.sp3t);});}catch(e){}},1000,'partenze-tempo');
/* casa suggerita: quella della scheda Spedizioni o di "Da quale casa parti", altrimenti l'ultima usata, altrimenti la casa vera */
function sp3Hint(){try{if(document.querySelector('#sheet.open .suppoi')){const h=supPlaces()[Math.min(SUP.h||0,supPlaces().length-1)];if(h&&h.bid)return h.bid;}}catch(e){}
  try{if(typeof partOk==='function'&&partOk()&&PART.bid)return PART.bid;}catch(e){}return SP3.casa;}
function sp3CassaDest(id){const z=((typeof ZM!=='undefined'&&ZM.L)||[]).find(x=>x.id===id);return{cassa:id,kind:'misto',nome:'📦 Cassa di rifornimenti',lat:z?z.lat:null,lon:z?z.lon:null};}
/* 🎒 la scheda: casa di partenza, costi da lì, chi può partire da lì */
async function sp3Parti(dest,orig){let d=null;SUP.t=0;try{d=await supLoad(true);}catch(e){}
  /* caricamento non riuscito: niente partenza (mai il vecchio sistema in silenzio) */
  if(!d||!SUP.t){toast('⚠️ Non riesco a sapere chi può partire: controlla la connessione e riprova');return{data:{ok:false,msg:'Non riesco a caricare chi può partire: riprova'},error:null};}
  /* server di prima della 075 (nessuna unità): l'unico modo di partire è quello di prima */
  if(!Array.isArray(d.unita))return dest.cassa?orig('world_cassa_manda',{p_id:dest.cassa}):orig('world_sped_parti',{p_kind:dest.kind,p_nome:dest.nome,p_lat:dest.lat,p_lon:dest.lon});
  const H=sp3Case();if(!H.length)return{data:{ok:false,msg:'Ti serve una casa nel mondo: le spedizioni partono da lì'},error:null};
  let casa=dest.casa||sp3Hint();if(!H.find(h=>h.bid===casa))casa=(H.find(h=>h.home)||H[0]).bid;
  return new Promise(res=>{let fatto=false;const fine=r=>{if(fatto)return;fatto=true;res(r);};
    openSheet('🎒 Chi parte?','<div class="sp3box"><p><span class="spin"></span></p></div>',()=>{});const box=document.querySelector('#sheet.open .sp3box');
    const paint=()=>{if(!box||!box.isConnected)return;const d=SUP.d||{},U=d.unita||[],R=+d.raggio_km||0;const h=H.find(x=>x.bid===casa)||H[0];
      const km=sp3Km(h,dest.lat,dest.lon);const c=km!=null?sp3Costo(km):null;const lont=km!=null&&R&&km>R;
      const qui=U.filter(u=>u.tipo==='io'||u.bid===h.bid);const altrove=U.filter(u=>u.tipo==='compagno'&&u.bid!==h.bid).length;
      const riga=u=>{const i=U.indexOf(u);const st=u.tipo==='io'?(u.libero?SP3_ST.libero:['🎒','già fuori in spedizione']):(SP3_ST[u.stato]||['•',u.stato]);
        const ok=(u.tipo==='io'?u.libero:u.stato==='libero')&&!lont&&km!=null;
        const torna=u.end_at&&new Date(u.end_at)>Date.now()?' · torna fra '+supLeft(u.end_at):u.end_at?' · è tornato: 📦 Raccogli':'';
        return`<div class="sp2u ${ok?'':'no'}"><span class="sqav">${u.tipo==='io'?'🧑':'🎒'}</span><div><b>${esc(u.nome)}</b>
          <small>${u.tipo==='io'?'Il tuo superstite':'Esploratore · dorme qui'}</small>
          <small>${st[0]} ${st[1]}${torna}${u.salute!=null?` · ❤️ ${Math.round(u.salute)}%`:''}</small></div>
          ${ok?`<button class="btn small" data-sp2go="${i}">Parte</button>`:u.stato==='ferito'?`<button class="btn small ghost" data-sp2cura="${i}">🩹 Cura · 🥫 ${u.cura}</button>`:`<button class="btn small" disabled>${u.tipo==='io'||u.stato==='in_sped'?'Fuori':'Non può'}</button>`}</div>`;};
      box.innerHTML=`<p>Destinazione: <b>${esc(dest.nome||'posto')}</b>. Ogni spedizione la fa una persona sola.</p>
        ${H.length>1?`<b class="sp3l">🏠 Da quale casa parte <small class="muted">(${H.length})</small></b><div class="sp3case" role="radiogroup">${H.map(x=>{const k=sp3Km(x,dest.lat,dest.lon);const on=x.bid===h.bid;
          return`<button type="button" role="radio" aria-checked="${on}" data-sp3c="${esc(x.bid)}" class="sp3casa ${on?'on':''}"><i>${on?'●':'○'}</i><span><b>${esc(sp3CasaNome(x.bid))}</b>${x.loc?`<small>${esc(x.loc)}</small>`:''}</span>${k!=null?`<em>${kmTxt(k)}</em>`:''}</button>`;}).join('')}</div>`:`<p class="sp3uno">🏠 Parte da <b>${esc(sp3CasaNome(h.bid))}</b>${h.loc?' · '+esc(h.loc):''}</p>`}
        ${c?`<div class="sp3cost">📏 ${kmTxt(km)} da ${esc(sp3CasaNome(h.bid))} · ⏱ ${c.min} min · 🔋 ${c.energia} · 🥫 ${c.cibo}${c.carb?' · ⛽ '+c.carb:''} · ⚠️ ${c.rischio}% · bottino ~${c.bottino}${lont?`<br><b class="sqwarn">Troppo lontano da questa casa: il raggio è ${String(R).replace('.',',')} km</b>`:''}</div>`:'<p class="muted">Distanza non disponibile: la calcola il server alla partenza.</p>'}
        <b class="sp3l">🎒 Chi parte da qui</b>${qui.map(riga).join('')}
        ${altrove?`<p class="muted sp2r">🎒 ${altrove} ${altrove===1?'Esploratore dorme':'Esploratori dormono'} in un’altra casa: scegli quella casa per mandarli.</p>`:''}
        ${d.radio?`<p class="muted sp2r">📻 Radio livello ${d.radio}: durata −${d.radio*(d.radio_pct||5)}%</p>`:''}`;
      box.querySelectorAll('[data-sp3c]').forEach(x=>x.onclick=()=>{const sc=box.querySelector('.sp3case');const top=sc?sc.scrollTop:0;casa=x.dataset.sp3c;SP3.casa=casa;paint();const sc2=box.querySelector('.sp3case');if(sc2)sc2.scrollTop=top;});
      box.querySelectorAll('[data-sp2go]').forEach(x=>x.onclick=async()=>{const u=U[+x.dataset.sp2go];box.querySelectorAll('[data-sp2go]').forEach(y=>y.disabled=true);
        const comp=u.tipo==='io'?null:u.id;SP3.casa=h.bid;let r;
        try{r=dest.cassa?await orig('world_cassa_manda2',{p_id:dest.cassa,p_compagno:comp,p_casa:h.bid})
                    :await orig('world_sped_parti_da',{p_kind:dest.kind,p_nome:dest.nome,p_lat:dest.lat,p_lon:dest.lon,p_compagno:comp,p_casa:h.bid});}
        catch(er){r={data:{ok:false,msg:'Non riuscito: riprova'},error:null};}
        if(r&&r.data&&r.data.ok){SUP.t=0;SQ.t=0;try{await supLoad(true);}catch(er){}try{supMarks();}catch(er){}}
        fine(r);});
      box.querySelectorAll('[data-sp2cura]').forEach(x=>x.onclick=async()=>{const u=U[+x.dataset.sp2cura];x.disabled=true;
        try{const{data}=await orig('world_squadra_cura',{p_id:u.id,p_punti:null});toast(data&&data.msg||'Non riuscito');}catch(e){toast('Non riuscito');}
        await supLoad(true);paint();});};
    paint();
    const t=setInterval(()=>{if(fatto){clearInterval(t);return;}if(!box.isConnected||!box.closest('#sheet.open')){clearInterval(t);fine({data:{ok:false,msg:'Spedizione annullata'},error:null});}},400);});}
zEvery(()=>{try{if(typeof SB==='undefined'||!SB||SB.__sp3||!SB.rpc)return;const o=SB.rpc.bind(SB);
  SB.rpc=async function(fn,a){
    if((fn==='world_sped_parti'||fn==='world_cassa_manda')&&a&&!a.__diretto){
      const dest=fn==='world_cassa_manda'?sp3CassaDest(a.p_id):{kind:a.p_kind,nome:a.p_nome,lat:a.p_lat,lon:a.p_lon};
      return await sp3Parti(dest,o);}
    const r=await o.apply(this,arguments);
    try{if((fn==='world_sped_raccogli')&&r&&r.data&&r.data.ok){SQ.t=0;SUP.t=0;supLoad(true).then(()=>{try{supMarks();}catch(e){}});}}catch(e){}
    return r;};SB.__sp3=1;}catch(e){}},1000,'partenze');
/* 🗺️ percorsi: ognuno dalla casa registrata nella spedizione; il "Tu" si muove solo con una spedizione personale */
function sp3Pos(x){if(x.casa_lat==null)return null;const t0=new Date(x.start_at),t1=new Date(x.end_at);const f=Math.min(1,Math.max(0,(Date.now()-t0)/Math.max(1,t1-t0)));
  const k=f<.5?f*2:2-f*2;return[x.casa_lat+(x.lat-x.casa_lat)*k,x.casa_lon+(x.lon-x.casa_lon)*k];}
supMe=function(lm){try{const H=supPlaces();const home=H.find(h=>h.home)||H[0];if(!home)return;const d=SUP.d;const rk=supRank(d?d.grado:1);const V=supVia();
  const gj={type:'FeatureCollection',features:V.filter(x=>x.casa_lat!=null).map(x=>({type:'Feature',properties:{io:x.unita==='io'},geometry:{type:'LineString',coordinates:[[x.casa_lon,x.casa_lat],[x.lon,x.lat]]}}))};
  const col=['case',['get','io'],'#ffd23f','#7fd3ff'];
  if(!lm.map.getSource('supl')){lm.map.addSource('supl',{type:'geojson',data:gj});lm.map.addLayer({id:'supl',type:'line',source:'supl',paint:{'line-color':col,'line-width':4,'line-dasharray':[1.5,1.5]}});}
  else{lm.map.getSource('supl').setData(gj);try{if(!lm.map._sp3col){lm.map.setPaintProperty('supl','line-color',col);lm.map._sp3col=1;}}catch(e){}}
  const io=V.find(x=>x.unita==='io'&&x.casa_lat!=null);const p=io?sp3Pos(io):null;const la=p?p[0]:home.lat,lo=p?p[1]:home.lon;
  const html=`<b>${rk[1]}</b><span>Tu${d?' · '+d.grado:''}</span>`;
  if(!SUP.me||SUP.meMap!==lm.map){try{SUP.me&&SUP.me.remove();}catch(e){}const el=elDiv('lm-ally lm-me',html);el.style.zIndex='7';el.onclick=e=>{e.stopPropagation();window.SHEET_BACK=null;supSheet();};
    SUP.me=new maplibregl.Marker({element:el,anchor:'bottom',offset:[0,-34]}).setLngLat([lo,la]).addTo(lm.map);SUP.meMap=lm.map;}
  else{SUP.me.setLngLat([lo,la]);const el=SUP.me.getElement();if(el.dataset.h!==html){el.innerHTML=html;el.dataset.h=html;}SUP.me.setOffset(io?[0,0]:[0,-34]);}
  /* gli Esploratori in viaggio, ognuno col suo segnaposto */
  const C=V.filter(x=>x.unita==='compagno'&&x.casa_lat!=null);const vivi=new Set(C.map(x=>x.id));
  SP3.cmk.forEach((m,id)=>{if(!vivi.has(id)||m._map!==lm.map){try{m.remove();}catch(e){}SP3.cmk.delete(id);}});
  C.forEach(x=>{const q=sp3Pos(x);if(!q)return;let m=SP3.cmk.get(x.id);
    if(!m){const el=elDiv('lm-ally lm-esp',`<b>🎒</b><span>${esc(x.chi||'Esploratore')}</span>`);el.onclick=e=>{e.stopPropagation();window.SHEET_BACK=null;supSheet('sped');};
      m=new maplibregl.Marker({element:el,anchor:'bottom'}).setLngLat([q[1],q[0]]).addTo(lm.map);m._map=lm.map;SP3.cmk.set(x.id,m);}
    else m.setLngLat([q[1],q[0]]);});}catch(e){}};
supMarks=function(){try{if(S.tab!=='mappa'||!S.user||typeof maplibregl==='undefined')return;const lm=window.__mf;if(!lm||!lm.map||!document.body.contains(lm.map.getContainer()))return;supMe(lm);
  const V=supVia();const sig=V.map(x=>x.id+(new Date(x.end_at)<=Date.now()?'ok':'')).join('|');if(SUP.mkSig===sig&&SUP.mkMap===lm.map){SUP.mk.forEach(m=>{const s=m.getElement().querySelector('[data-spl]');if(s)s.textContent=supLeft(s.dataset.spl);});return;}
  SUP.mk.forEach(m=>{try{m.remove();}catch(e){}});SUP.mk=[];SUP.mkSig=sig;SUP.mkMap=lm.map;
  V.forEach(x=>{const ok=new Date(x.end_at)<=Date.now();const k=SUP_K[x.kind]||SUP_K.misto;const el=elDiv('lm-ally lm-sped'+(ok?' ok':''),`<b>${x.unita==='io'?'🧑':'🎒'}${k[0]}</b><span>${esc(sp3Chi(x))} · ${esc(x.nome||'')}</span><i ${ok?'':`data-spl="${esc(x.end_at)}"`}>${ok?'tornato!':supLeft(x.end_at)}</i>`);
    el.onclick=e=>{e.stopPropagation();window.SHEET_BACK=null;supSheet('sped');};try{SUP.mk.push(new maplibregl.Marker({element:el,anchor:'bottom'}).setLngLat([x.lon,x.lat]).addTo(lm.map));}catch(e){}});}catch(e){}};
</script>
