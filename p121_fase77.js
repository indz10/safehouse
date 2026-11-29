<script>
/* ===== Fase 77 — CORREZIONI (migrazione 061 per orda e punti abilità) =====
   1) Nomi: tasto in basso "🏠 Le mie case" (la pagina che si apre mostra per prima l'elenco delle tue case, .iocase),
      menu ☰ "🏠 Home page".
   2) Vendita: dopo world_sell (wRpc avvolto) si aggiornano insieme case, mappa, minaccia, stato delle case e saldo
      (f77DopoVendita); wMine aspetta un aggiornamento già in corso invece di saltare (prima, se W.busy, la casa venduta
      restava in "Le mie case" fino alla riapertura).
   3) Assedio: il tocco su una casella non compra più subito. Primo tocco = anteprima (.asscell.pend) con costo; si può
      toccare un'altra casella o cambiare difesa; "✅ Conferma" piazza e spende le provviste, "✖" annulla (.assok).
   4) Punti abilità: dopo l'avvio di un'abilità si ricaricano subito i dati del superstite (il server, dalla 061, conta
      il punto come usato già all'avvio). */
/* ---------- 1) nomi ---------- */
const _sbHTML77=sbHTML;sbHTML=function(){return _sbHTML77.apply(this,arguments).replace('<b>Casa</b>','<b>Le mie case</b>');};
const _ioHead77=ioHead;ioHead=function(){const h=_ioHead77.apply(this,arguments).replace('<h2 class="disp">🧑 Io</h2>','<h2 class="disp">🏠 Le mie case</h2>'+f77CaseHTML());return h;};
function f77CaseHTML(){let L=[];try{L=myHouses();}catch(e){}if(!L.length)return'';
  return`<div class="iocase">${L.map((h,i)=>{let c=null;try{c=frChanceOf(h);}catch(e){}
    return`<button class="strow csrow" data-iocasa="${i}"><span class="splogo">${h.home?'❤️':'🔑'}</span><div><b>${h.home?'Casa tua · dove abiti':esc(h.label)}</b><small>livello ${h.level||1}${h.home?'':' · '+kmTxt(h.km)+' da casa tua'}${c!=null?` · ${c}% di tenere`:''}</small></div><span class="srarr">›</span></button>`;}).join('')}</div>`;}
const _ioPage77=ioPage;ioPage=function(){const r=_ioPage77.apply(this,arguments);try{const pg=app.querySelector('.page.orda1 .iotop');
  if(pg)pg.querySelectorAll('[data-iocasa]').forEach(b=>{if(b._b)return;b._b=1;b.onclick=()=>{const h=myHouses()[+b.dataset.iocasa];if(!h)return;window.SHEET_BACK={t:'‹ Le mie case',fn:()=>sbGo('io')};houseSheet(h);};});}catch(e){}return r;};
/* ---------- 2) vendita sincronizzata ---------- */
const _wMine77=wMine;wMine=async function(){let n=0;while(typeof W!=='undefined'&&W.busy&&n++<80)await new Promise(r=>setTimeout(r,100));return _wMine77.apply(this,arguments);};
const _wRpc77=wRpc;wRpc=async function(fn){const r=await _wRpc77.apply(this,arguments);if(fn==='world_sell'&&r&&r.ok)setTimeout(f77DopoVendita,0);return r;};
async function f77DopoVendita(){try{if(typeof HQW!=='undefined')HQW.t=0;}catch(e){}try{THR.t=0;}catch(e){}try{if(typeof CS!=='undefined')CS.t=0;}catch(e){}
  try{await wMine(true);}catch(e){}try{mhBar();}catch(e){}try{if(typeof thrLoad==='function')thrLoad(true);}catch(e){}try{orLoad(true);}catch(e){}
  try{if(typeof TRR!=='undefined')TRR.mkSig='';}catch(e){}try{wAfterChange();}catch(e){}try{if(S.tab==='orda'&&typeof ioPage==='function'){const t=app.querySelector('.page.orda1 .iotop');if(t)t.dataset.h='';ioPage();}}catch(e){}}
/* ---------- 3) Assedio: seleziona, poi conferma ---------- */
const _assPlace77=assPlace;
assPlace=function(i){if(!ASS.on)return;const col=i%ASS_C,row=Math.floor(i/ASS_C);if(ASS.D.some(x=>x.col===col&&x.row===row)){toast('Casella già occupata');return;}ASS.pend=i;f77AssPend();};
function f77AssPend(){const r=document.getElementById('assedio');if(!r)return;r.querySelectorAll('.asscell.pend').forEach(c=>{c.classList.remove('pend');if(!ASS.D.some(x=>x.col===+c.dataset.c%ASS_C&&x.row===Math.floor(+c.dataset.c/ASS_C)))c.innerHTML='';});
  let bar=r.querySelector('.assok');if(ASS.pend==null||!ASS.on){if(bar)bar.remove();return;}
  const v=ASS_D[ASS.sel];const c=r.querySelector(`.asscell[data-c="${ASS.pend}"]`);if(c){c.classList.add('pend');c.innerHTML=`<span>${v[0]}</span>`;}
  const poco=ASS.prov<v[2];const html=`<div class="assok"><span>${v[0]} <b>${esc(v[1])}</b> · costa 🧰 ${v[2]} (hai ${ASS.prov})</span><button class="btn small" data-assok ${poco?'disabled':''}>✅ Conferma</button><button class="btn small ghost" data-assann aria-label="Annulla">✖</button>${poco?'<small>Provviste insufficienti: abbatti zombie per averne altre</small>':''}</div>`;
  if(bar)bar.outerHTML=html;else(r.querySelector('.asstray')||r).insertAdjacentHTML('beforebegin',html);bar=r.querySelector('.assok');
  bar.querySelector('[data-assok]').onclick=e=>{if(ASS.pend==null)return;e.target.disabled=true;const i=ASS.pend;ASS.pend=null;_assPlace77(i);f77AssPend();};
  bar.querySelector('[data-assann]').onclick=()=>{ASS.pend=null;f77AssPend();};}
const _assPaint77=assPaint;assPaint=function(){const r=_assPaint77.apply(this,arguments);try{if(ASS.pend!=null)f77AssPend();}catch(e){}return r;};
document.addEventListener('click',e=>{const b=e.target.closest&&e.target.closest('#assedio [data-assd]');if(b&&ASS.pend!=null)setTimeout(f77AssPend,0);});
const _assStart77=assStart;assStart=function(){ASS.pend=null;return _assStart77.apply(this,arguments);};
/* ---------- 4) punti abilità: saldo subito aggiornato ---------- */
zEvery(()=>{try{if(typeof SB==='undefined'||!SB||SB.__f77||!SB.rpc)return;const o=SB.rpc.bind(SB);
  SB.rpc=async function(n){const r=await o.apply(this,arguments);try{if((n==='world_sup_abilita'||n==='world_sup_potenzia'||n==='world_sup_equip')&&r&&r.data&&r.data.ok&&typeof supLoad==='function')setTimeout(()=>{try{supLoad(true);}catch(e){}},50);}catch(e){}return r;};SB.__f77=1;}catch(e){}},1000,'fase77');
</script>
