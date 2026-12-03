<script>
/* ===== 💬 MESSAGGI 2.0 (migrazione 072) =====
   • Chat affidabile (m2Apri, al posto di dmSheet di p49 e della chat dei gruppi): messaggi in diretta con Supabase Realtime
     (m2RtStart: un solo canale per utente) e, se il tempo reale non c'è, controllo ogni 4 s solo dei nuovi (p_dopo);
     pagine da 40 con "⬆️ Messaggi precedenti" (prima la chat si fermava a 60 e i nuovi non comparivano); ogni messaggio
     ha una chiave: ⏳ in invio → ✓ inviato → ✓✓ letto; se non parte resta scritto con "⚠️ tocca per riprovare" (stessa
     chiave: mai doppioni); "Piano" del server → riprova da sola; 🗑️ elimina per tutti entro un'ora; ✍️ sta scrivendo.
   • 📷 Foto: compresse sul telefono (max 1280 px, JPEG: niente posizione GPS), caricate nello Storage (zsh-chat privato,
     zsh-profili pubblico), mostrate con link firmato; 🚩 segnala.
   • 💬 Messaggi (msgHub avvolta): 📬 Richieste · 💬 Chat (world_dm_threads2) · 👥 Gruppi (world_gruppi_miei + chat
     d'alleanza) · 📒 Rubrica (world_rubrica: preferiti, alleati, alleanza, gruppi, chi ti ha scritto, ricerca per nome).
   • 👤 Profilo (profiloSheet, voce ☰ 'profilo'): foto, presentazione, chi vede la foto, chi può scrivermi; nella scheda
     del giocatore (playerSheet avvolta) foto, presentazione, online e "Segnala la foto".
   • Numero dei non letti (msgCount) = chat + gruppi; notifiche dei gruppi ?grp=<id> (zGoUrl avvolta).
   Se la migrazione 072 non c'è ancora sul server (world_m2_cfg non risponde) restano dmSheet e msgHub di prima. */
const M2={ok:null,okT:0,rt:null,rtUser:null,rtOk:false,url:{},chat:null,typ:null,lastTyp:0,poll:0,G:[],R:null};
const M2_RAPIDI=['Ciao! 👋','Ti mando rinforzi 🤝','Prepara le case, stasera arriva l’orda! 🧟','Facciamo squadra? 🤝','Grazie! 🙏'];
function m2Uid(){try{if(crypto.randomUUID)return crypto.randomUUID();}catch(e){}return'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g,c=>{const r=Math.random()*16|0;return(c==='x'?r:(r&3|8)).toString(16);});}
async function m2Rpc(fn,a){const{data,error}=await SB.rpc(fn,a||{});if(error)throw error;return data;}
async function m2Pronto(){if(M2.ok===true||(M2.ok===false&&Date.now()-M2.okT<60000))return M2.ok;if(typeof SB==='undefined'||!SB)return false;
  try{const{data,error}=await SB.rpc('world_m2_cfg');M2.ok=!error&&!!data;if(M2.ok)M2.cfg=data;}catch(e){M2.ok=false;}M2.okT=Date.now();return M2.ok;}
function m2Ora(t){try{const d=new Date(t),o=d.toLocaleTimeString('it-IT',{hour:'2-digit',minute:'2-digit'});
  return d.toDateString()===new Date().toDateString()?o:d.toLocaleDateString('it-IT',{day:'numeric',month:'short'})+' '+o;}catch(e){return'';}}
/* ---------- 📷 foto ---------- */
function m2PubUrl(p){try{return SB.storage.from('zsh-profili').getPublicUrl(p).data.publicUrl||'';}catch(e){return'';}}
async function m2ChatUrl(p){const c=M2.url[p];if(c&&c.t>Date.now())return c.u;
  try{const{data}=await SB.storage.from('zsh-chat').createSignedUrl(p,3600);if(data&&data.signedUrl){M2.url[p]={u:data.signedUrl,t:Date.now()+3000e3};return data.signedUrl;}}catch(e){}return'';}
async function m2Comprimi(file,max){let src;
  try{src=await createImageBitmap(file,{imageOrientation:'from-image'});}
  catch(e){src=await new Promise((ok,ko)=>{const i=new Image();i.onload=()=>ok(i);i.onerror=ko;i.src=URL.createObjectURL(file);});}
  const w=src.width,h=src.height,k=Math.min(1,max/Math.max(w,h));const c=document.createElement('canvas');c.width=Math.max(1,Math.round(w*k));c.height=Math.max(1,Math.round(h*k));
  c.getContext('2d').drawImage(src,0,0,c.width,c.height);return await new Promise(ok=>c.toBlob(b=>ok(b),'image/jpeg',.78));}
async function m2Carica(bucket,file,max){if(!SB.storage)throw new Error('Foto non disponibili');const b=await m2Comprimi(file,max);if(!b)throw new Error('Foto non leggibile');
  const path=S.user.id+'/'+m2Uid()+'.jpg';const{error}=await SB.storage.from(bucket).upload(path,b,{contentType:'image/jpeg',upsert:false});if(error)throw error;return path;}
function m2Scegli(){return new Promise(ok=>{const i=document.createElement('input');i.type='file';i.accept='image/*';i.onchange=()=>ok((i.files&&i.files[0])||null);i.click();});}
function m2Av(o,big){if(o&&o.foto)return`<img class="m2av ${big?'big':''}" src="${esc(m2PubUrl(o.foto))}" alt="">`;
  if(o&&o.avatar&&typeof svAvatar==='function')return svAvatar(o.avatar,big);return`<span class="sav ${big?'big':''}">${esc(((o&&o.nick)||'?')[0].toUpperCase())}</span>`;}
const m2Dot=on=>on?'<i class="m2on" title="online"></i>':'';
function m2Row(o,sub,un){return`<button class="dmt m2row ${un?'un':''}" data-dmr="${esc(o.user_id)}" data-n="${esc(o.nick||'')}"><span class="m2avw">${m2Av(o)}${m2Dot(o.online)}</span><div><b>@${esc(o.nick||'superstite')}${un?` · ${un} nuovi`:''}</b><small>${sub||''}</small></div><i>💬</i></button>`;}
function m2Zoom(src,path,mio){const z=document.createElement('div');z.className='m2zoom';
  z.innerHTML=`<img src="${esc(src)}" alt="">${mio?'':`<button class="btn small ghost" data-m2seg="${esc(path)}">🚩 Segnala la foto</button>`}`;z.onclick=e=>{if(!e.target.closest('[data-m2seg]'))z.remove();};document.body.appendChild(z);}
document.addEventListener('click',async e=>{const b=e.target.closest&&e.target.closest('[data-m2seg]');if(!b)return;e.stopPropagation();
  if(!confirm('Segnalare questa foto? Con 3 segnalazioni sparisce e la controlla l’amministratore.'))return;
  try{const r=await m2Rpc('world_foto_segnala',{p_path:b.dataset.m2seg,p_motivo:null});toast((r&&r.msg)||'Fatto');b.remove();}catch(x){toast('Non riuscito: riprova');}},true);
/* ---------- 💬 la chat (a due o di gruppo) ---------- */
function m2Bolla(m,C){const st=m.mine?(m.stato==='invio'?'⏳':m.stato==='errore'?'⚠️':(C.kind==='dm'&&m.id&&m.id<=C.lf?'<b class="m2letto">✓✓</b>':'✓')):'';
  const img=m.foto?`<img class="m2img" data-fp="${esc(m.foto)}" alt="📷 Foto">`:(m.tolta?'<em class="m2del">📷 Foto tolta</em>':'');
  const txt=m.cancellato?'<em class="m2del">🗑️ Messaggio eliminato</em>':(m.body?`<span>${esc(m.body)}</span>`:'');
  return`<div class="dmm m2b ${m.mine?'mine':''} ${m.stato==='errore'?'err':''}" data-mid="${m.id||''}" data-k="${esc(m.k||'')}">${C.kind==='grp'&&!m.mine?`<i class="m2n">@${esc(m.nick||'')}</i>`:''}${img}${txt}<small>${m2Ora(m.at)} ${st}${m.stato==='errore'?' Non inviato · tocca per riprovare':''}</small></div>`;}
function m2Paint(mode){const C=M2.chat;const box=document.querySelector('#sheet.open .m2list');if(!C||!box)return;
  const giu=box.scrollHeight-box.scrollTop-box.clientHeight<80,h0=box.scrollHeight,t0=box.scrollTop;
  box.innerHTML=(C.altri?'<button class="btn small ghost m2prec" data-m2prec>⬆️ Messaggi precedenti</button>':'')+(C.L.length?C.L.map(m=>m2Bolla(m,C)).join(''):'<p class="muted m2vuoto">Nessun messaggio: scrivi tu per primo.</p>');
  box.querySelectorAll('img.m2img').forEach(async im=>{const u=await m2ChatUrl(im.dataset.fp);if(u)im.src=u;im.onload=()=>{if(giu||mode!=='stay')box.scrollTop=box.scrollHeight;};});
  if(mode==='top')box.scrollTop=box.scrollHeight-h0+t0;else if(mode==='stay'&&!giu)box.scrollTop=t0;else box.scrollTop=box.scrollHeight;}
async function m2Leggi(C,mode){const a={p_dopo:mode==='nuovi'?(C.max||null):null,p_prima:mode==='prec'?C.min:null};let d;
  try{d=C.kind==='dm'?await m2Rpc('world_dm_list2',Object.assign({p_with:C.id},a)):await m2Rpc('world_gruppo_msgs',Object.assign({p_id:+C.id},a));}catch(e){if(mode==='init')throw e;return false;}
  if(!d||!d.ok){if(mode==='init')throw new Error((d&&d.msg)||'Chat non disponibile');return false;}
  const L=(d.msgs||[]).map(m=>Object.assign(m,{stato:'ok'}));let nuovi=0;
  if(mode==='init'){C.L=L.concat(C.L.filter(m=>!m.id));C.altri=!!d.altri;}
  else if(mode==='prec'){C.L=L.concat(C.L);C.altri=!!d.altri;}
  else{const ids=new Set(C.L.filter(m=>m.id).map(m=>m.id));L.forEach(m=>{if(!ids.has(m.id)){C.L.push(m);nuovi++;}});}
  C.L.sort((x,y)=>(x.id||1e15)-(y.id||1e15));
  const ids=C.L.filter(m=>m.id).map(m=>m.id);if(ids.length){C.max=Math.max(...ids);C.min=Math.min(...ids);}
  const lf0=C.lf;if(d.letto_fino!=null)C.lf=+d.letto_fino||0;if(d.lui)C.lui=d.lui;if(d.gruppo)C.gruppo=d.gruppo;
  return mode!=='nuovi'||nuovi>0||C.lf!==lf0;}
async function m2Invia(C,m){m.stato='invio';if(!C.L.includes(m))C.L.push(m);if(M2.chat===C)m2Paint();let r=null;
  for(let t=0;t<4;t++){try{r=C.kind==='dm'?await m2Rpc('world_dm_invia',{p_to:C.id,p_body:m.body||'',p_foto:m.foto||null,p_chiave:m.k})
      :await m2Rpc('world_gruppo_scrivi',{p_id:+C.id,p_body:m.body||'',p_foto:m.foto||null,p_chiave:m.k});}catch(e){r=null;}
    if(r&&r.piano){await new Promise(x=>setTimeout(x,1100));continue;}break;}
  if(r&&r.ok){m.id=r.id;m.at=r.at||m.at;m.stato='ok';const d=C.L.filter(x=>x!==m&&x.id===m.id);if(d.length)C.L=C.L.filter(x=>!d.includes(x));
    const ids=C.L.filter(x=>x.id).map(x=>x.id);C.max=Math.max(C.max||0,...ids);}
  else{m.stato='errore';toast((r&&r.msg)||'Non inviato: controlla la rete e tocca il messaggio per riprovare');}
  if(M2.chat===C)m2Paint();m2Count();return r;}
function m2Nuovo(C,body,foto){return m2Invia(C,{k:m2Uid(),mine:true,body:body||'',foto:foto||null,at:new Date().toISOString(),nick:S.user&&S.user.nick});}
function m2Testa(){const C=M2.chat;const h=document.querySelector('#sheet.open .m2head');if(!C||!h)return;const typ=M2.typ&&Date.now()-(M2.typ.t||0)<3500;
  if(C.kind==='dm'){const l=C.lui||{nick:C.nick};
    h.innerHTML=`<span class="m2avw">${m2Av(l)}${m2Dot(l.online)}</span><div><b>@${esc(l.nick||C.nick||'')}</b><small>${typ?'✍️ sta scrivendo…':l.online?'🟢 online':''}${l.bloccato?' · 🚫 l’hai bloccato':''}</small></div><button class="btn small ghost" data-m2pl>👤</button><button class="btn small ghost" data-m2opz>⋯</button>`;}
  else{const g=C.gruppo||{},M=g.membri||[];
    h.innerHTML=`<span class="sav">👥</span><div><b>${esc(g.nome||'Gruppo')}</b><small>${typ?`✍️ @${esc(M2.typ.n||'')} sta scrivendo…`:`${M.length} persone · ${M.filter(x=>x.online).length} online`}</small></div><button class="btn small ghost" data-m2opz>⋯</button>`;}}
async function m2Opzioni(card){const C=M2.chat;const o=card.querySelector('.m2opz');if(!C||!o)return;if(!o.hidden){o.hidden=true;return;}o.hidden=false;
  if(C.kind==='dm'){const l=C.lui||{};o.innerHTML=`<button class="btn small ghost" data-m2pl>👤 Profilo</button><button class="btn small ghost" data-m2blk="${l.bloccato?0:1}">${l.bloccato?'✅ Sblocca':'🚫 Blocca'}</button>${l.foto?`<button class="btn small ghost" data-m2seg="${esc(l.foto)}">🚩 Segnala la foto</button>`:''}<button class="btn small ghost" data-m2ng>👥 Gruppo con @${esc(l.nick||C.nick||'')}</button>`;}
  else{const g=C.gruppo||{},M=(g.membri||[]).filter(x=>!S.user||x.user_id!==S.user.id);
    o.innerHTML=`<div class="m2mem">${M.map(x=>m2Row(x,x.online?'🟢 online':'')).join('')}</div><div class="row" style="gap:6px;flex-wrap:wrap"><button class="btn small ghost" data-m2add>➕ Aggiungi</button><button class="btn small ghost" data-m2ren>✏️ Rinomina</button><button class="btn small ghost" data-m2esci>👋 Esci</button></div>`;}}
function m2TypStart(C){m2TypStop();if(typeof SB==='undefined'||!SB||!SB.channel||!S.user)return;
  const key=C.kind==='dm'?'zsh-typ-'+[String(S.user.id),String(C.id)].sort().join('-'):'zsh-typ-g'+C.id;
  try{const ch=SB.channel(key,{config:{broadcast:{self:false}}});const T={ch,t:0,n:''};
    ch.on('broadcast',{event:'t'},p=>{const x=p&&p.payload;if(!x||!S.user||x.u===S.user.id)return;T.t=Date.now();T.n=x.n||'';m2Testa();setTimeout(m2Testa,3600);}).subscribe();M2.typ=T;}catch(e){M2.typ=null;}}
function m2Scrivo(){const T=M2.typ;if(!T||!T.ch||Date.now()-M2.lastTyp<2000)return;M2.lastTyp=Date.now();try{T.ch.send({type:'broadcast',event:'t',payload:{u:S.user.id,n:S.user.nick}});}catch(e){}}
function m2TypStop(){const T=M2.typ;M2.typ=null;try{if(T&&T.ch)SB.removeChannel(T.ch);}catch(e){}}
function m2Lega(card,C){const inp=card.querySelector('#dmT');
  const send=async t=>{const b=(t!=null?t:inp.value).trim();if(!b)return;if(t==null){inp.value='';inp.style.height='';}await m2Nuovo(C,b,null);};
  card.querySelector('[data-dms]').onclick=()=>send();
  inp.onkeydown=e=>{if(e.key==='Enter'&&!e.shiftKey){e.preventDefault();send();}};
  inp.oninput=()=>{inp.style.height='';inp.style.height=Math.min(120,inp.scrollHeight)+'px';m2Scrivo();};
  card.querySelectorAll('[data-dmq]').forEach(b=>b.onclick=()=>send(b.dataset.dmq));
  card.querySelector('[data-m2f]').onclick=async e=>{const f=await m2Scegli();if(!f)return;const bt=e.target.closest('button');bt.disabled=true;toast('📷 Preparo la foto…');
    try{const p=await m2Carica('zsh-chat',f,1280);await m2Nuovo(C,inp.value.trim(),p);inp.value='';}catch(x){toast('Foto non inviata: '+((x&&x.message)||'riprova'));}bt.disabled=false;};
  card.querySelector('.m2chat').addEventListener('click',async e=>{const t=e.target;
    if(t.closest('[data-m2prec]')){t.disabled=true;await m2Leggi(C,'prec');m2Paint('top');return;}
    if(t.closest('[data-m2opz]')){m2Opzioni(card);return;}
    if(t.closest('[data-m2pl]')&&C.kind==='dm'){window.SHEET_BACK={t:'‹ Chat',fn:()=>dmSheet(C.id,C.nick)};playerSheet(C.id);return;}
    const bl=t.closest('[data-m2blk]');if(bl){const on=bl.dataset.m2blk==='1';if(on&&!confirm('Bloccare questo superstite? Non potrà più scriverti.'))return;
      try{const r=await m2Rpc('world_block',{p_user:C.id,p_on:on});toast(r.msg);if(C.lui)C.lui.bloccato=on;m2Testa();card.querySelector('.m2opz').hidden=true;}catch(x){toast('Non riuscito');}return;}
    if(t.closest('[data-m2ng]')){m2NuovoGruppo(C.id);return;}
    if(t.closest('[data-m2add]')){m2Aggiungi(C);return;}
    if(t.closest('[data-m2ren]')){const n=prompt('Nuovo nome del gruppo',(C.gruppo&&C.gruppo.nome)||'');if(!n)return;
      try{const r=await m2Rpc('world_gruppo_rinomina',{p_id:+C.id,p_nome:n});toast(r.msg);if(r.ok&&C.gruppo)C.gruppo.nome=n.trim();m2Testa();}catch(x){toast('Non riuscito');}return;}
    if(t.closest('[data-m2esci]')){if(!confirm('Uscire dal gruppo?'))return;try{const r=await m2Rpc('world_gruppo_esci',{p_id:+C.id});toast(r.msg);if(r.ok){closeSheet();m2Count();}}catch(x){toast('Non riuscito');}return;}
    const im=t.closest('img.m2img');if(im&&im.src){const b=im.closest('.m2b');m2Zoom(im.src,im.dataset.fp,b&&b.classList.contains('mine'));return;}
    const b=t.closest('.m2b');if(!b)return;const m=C.L.find(x=>(b.dataset.mid&&String(x.id)===b.dataset.mid)||(b.dataset.k&&x.k===b.dataset.k));if(!m||!m.mine)return;
    if(m.stato==='errore'){m2Invia(C,m);return;}
    if(m.stato==='ok'&&!m.cancellato&&m.id&&Date.now()-new Date(m.at).getTime()<3600e3&&confirm('Eliminare il messaggio per tutti?')){
      try{const r=await m2Rpc(C.kind==='dm'?'world_dm_cancella':'world_gruppo_cancella',C.kind==='dm'?{p_id:m.id}:{p_mid:m.id});toast(r.msg);if(r.ok){m.cancellato=true;m.body='';m.foto=null;m2Paint('stay');}}catch(x){toast('Non riuscito');}}});}
async function m2Apri(C){if(!S.user){toast('Accedi per scrivere');return;}M2.chat=C;C.L=[];C.lf=0;C.max=null;C.min=null;
  openSheet(C.kind==='dm'?'💬 Chat':'👥 Gruppo',`<div class="m2chat"><div class="m2head"></div><div class="m2opz" hidden></div><div class="dmlist m2list" data-with="${esc(String(C.id))}"><p><span class="spin"></span></p></div>
    <div class="dmin m2in"><button class="btn small ghost" data-m2f title="Manda una foto">📷</button><textarea class="field" id="dmT" rows="1" maxlength="500" placeholder="Scrivi un messaggio…"></textarea><button class="btn" data-dms>Invia</button></div>
    ${C.kind==='dm'?`<div class="dmq">${M2_RAPIDI.map(q=>`<button data-dmq="${esc(q)}">${esc(q)}</button>`).join('')}</div>`:''}</div>`,card=>m2Lega(card,C));
  m2Testa();try{await m2Leggi(C,'init');}catch(e){const b=document.querySelector('#sheet.open .m2list');if(b&&M2.chat===C)b.innerHTML=`<p class="notice">${esc((e&&e.message)||'Chat non disponibile')}</p>`;return;}
  if(M2.chat!==C)return;M2.poll=Date.now();m2Testa();m2Paint();m2TypStart(C);m2Count();}
const _dmSheetM2=dmSheet;dmSheet=async function(uid,nick){if(!(await m2Pronto()))return _dmSheetM2.apply(this,arguments);return m2Apri({kind:'dm',id:uid,nick:nick||''});};
function grpSheet(id){return m2Apri({kind:'grp',id:+id});}
/* nuovi messaggi: subito col tempo reale, altrimenti ogni 4 secondi (solo quelli dopo l'ultimo) */
function m2RtStart(){if(!S.user||typeof SB==='undefined'||!SB||!SB.channel||!M2.ok)return;const me=S.user.id;if(M2.rt&&M2.rtUser===me)return;
  try{if(M2.rt)SB.removeChannel(M2.rt);}catch(e){}M2.rt=null;M2.rtOk=false;M2.rtUser=me;
  try{M2.rt=SB.channel('zsh-m2-'+me)
    .on('postgres_changes',{event:'INSERT',schema:'public',table:'world_dm',filter:'to_u=eq.'+me},p=>m2Arriva('dm',p.new))
    .on('postgres_changes',{event:'UPDATE',schema:'public',table:'world_dm',filter:'from_u=eq.'+me},p=>m2Arriva('su',p.new))
    .on('postgres_changes',{event:'INSERT',schema:'public',table:'world_gruppi_msg'},p=>m2Arriva('grp',p.new))
    .subscribe(st=>{M2.rtOk=st==='SUBSCRIBED';});}catch(e){M2.rt=null;}}
function m2Aperta(){return M2.chat&&document.querySelector('#sheet.open .m2chat')?M2.chat:null;}
function m2Arriva(t,r){const C=m2Aperta();if(!r)return;
  const qui=C&&((t==='dm'&&C.kind==='dm'&&r.from_u===C.id)||(t==='su'&&C.kind==='dm'&&r.to_u===C.id)||(t==='grp'&&C.kind==='grp'&&String(r.gruppo_id)===String(C.id)));
  if(qui){m2Leggi(C,'nuovi').then(ch=>{if(ch)m2Paint('stay');});}
  if(t!=='su'&&!(t==='grp'&&S.user&&r.from_u===S.user.id))m2Count();}
zEvery(()=>{try{if(document.hidden||!S.user)return;if(M2.ok)m2RtStart();const C=m2Aperta();
  if(!C){if(M2.chat){M2.chat=null;m2TypStop();}return;}
  if(Date.now()-M2.poll<(M2.rtOk?20000:4000))return;M2.poll=Date.now();m2Leggi(C,'nuovi').then(ch=>{if(ch&&m2Aperta()===C)m2Paint('stay');m2Testa();});}catch(e){}},2000,'messaggi-chat');
/* ---------- numero dei non letti: chat + gruppi ---------- */
const _msgCountM2=msgCount;msgCount=async function(){if(!S.user||typeof SB==='undefined'||!SB)return 0;if(!(await m2Pronto()))return _msgCountM2.apply(this,arguments);
  try{const[t,g]=await Promise.all([m2Rpc('world_dm_threads2'),m2Rpc('world_gruppi_miei').catch(()=>[])]);MSG.L=t||[];M2.G=g||[];
    MSG.n=MSG.L.reduce((a,x)=>a+(+x.unread||0),0)+M2.G.reduce((a,x)=>a+(+x.unread||0),0);MSG.t=Date.now();}catch(e){}return MSG.n;};
function m2Count(){msgCount().then(()=>{try{trrRepaint();}catch(e){}try{if(typeof muPaint==='function')muPaint();}catch(e){}});}
/* ---------- 💬 Messaggi: richieste, chat, gruppi, rubrica ---------- */
const _msgHubM2=msgHub;msgHub=async function(tab){if(!S.user||!(await m2Pronto()))return _msgHubM2.apply(this,arguments);
  if(tab==='alz'){window.SHEET_BACK={t:'‹ Messaggi',fn:()=>msgHub('grp')};return alzChat();}
  if(tab==='al'||tab==='cerca')tab='rub';
  MSG.tab=tab||(typeof REQ!=='undefined'&&REQ.n?'rich':(['rich','conv','grp','rub'].includes(MSG.tab)?MSG.tab:'conv'));
  const nr=typeof REQ!=='undefined'?REQ.n:0,nd=(MSG.L||[]).reduce((a,x)=>a+(+x.unread||0),0),ng=(M2.G||[]).reduce((a,x)=>a+(+x.unread||0),0);
  const T=[['rich','📬 Richieste',nr],['conv','💬 Chat',nd],['grp','👥 Gruppi',ng],['rub','📒 Rubrica',0]];
  openSheet('💬 Messaggi',`<div class="m2top"><button class="btn small ghost" data-m2me>👤 Il mio profilo</button></div><div class="hkvb trtabs m2tabs">${T.map(([k,t,n])=>`<button data-mst="${k}" class="${MSG.tab===k?'on':''}">${t}${n?` (${n})`:''}</button>`).join('')}</div><div class="msgbox"><p><span class="spin"></span></p></div>`,
    c=>{c.querySelectorAll('[data-mst]').forEach(b=>b.onclick=()=>msgHub(b.dataset.mst));c.querySelector('[data-m2me]').onclick=()=>{window.SHEET_BACK={t:'‹ Messaggi',fn:()=>msgHub(MSG.tab)};profiloSheet();};});
  const box=document.querySelector('#sheet.open .msgbox');if(!box)return;
  if(MSG.tab==='rich'){await reqLoad(true);if(!box.isConnected)return;box.innerHTML='<p class="muted" style="font-size:13px;margin:0 0 8px">Qui accetti o rifiuti chi chiede di entrare nelle tue alleanze, chi ti propone un’alleanza e chi dice che vivete insieme.</p>'+reqHTML();reqBind(box,()=>msgHub('rich'));return;}
  if(MSG.tab==='conv'){await msgCount();if(!box.isConnected)return;const L=MSG.L||[];
    box.innerHTML=L.length?L.map(t=>m2Row(t,`${t.mio?'Tu: ':''}${esc(t.last_body||'')} · ${socAgo(t.last_at)}`,+t.unread||0)).join(''):'<p class="muted">Nessuna conversazione. Apri 📒 Rubrica per scrivere a un alleato, o cerca un superstite per nome.</p>';return;}
  if(MSG.tab==='grp'){await msgCount();if(!box.isConnected)return;const G=M2.G||[];
    box.innerHTML=`<button class="btn wide" data-m2new>➕ Nuovo gruppo</button>${G.length?G.map(g=>`<button class="dmt m2row ${g.unread?'un':''}" data-grp="${g.id}"><span class="sav">👥</span><div><b>${esc(g.nome)}${g.unread?` · ${g.unread} nuovi`:''}</b><small>${esc(g.last_body||`${g.membri} persone`)} · ${socAgo(g.last_at)}</small></div><i>💬</i></button>`).join(''):'<p class="muted">Nessun gruppo: creane uno con i tuoi contatti (alleati, preferiti, chi ti ha scritto).</p>'}
      <button class="dmt m2row" data-m2alz><span class="sav">🛡️</span><div><b>Chat delle tue alleanze</b><small>Per i membri delle alleanze a cui sei iscritto</small></div><i>💬</i></button>`;
    box.querySelector('[data-m2new]').onclick=()=>{window.SHEET_BACK={t:'‹ Messaggi',fn:()=>msgHub('grp')};m2NuovoGruppo();};
    box.querySelector('[data-m2alz]').onclick=()=>msgHub('alz');
    box.querySelectorAll('[data-grp]').forEach(b=>b.onclick=()=>{window.SHEET_BACK={t:'‹ Messaggi',fn:()=>msgHub('grp')};grpSheet(b.dataset.grp);});return;}
  await m2Rubrica(box);};
async function m2Rubrica(box){let R=[];try{R=await m2Rpc('world_rubrica')||[];}catch(e){}M2.R=R;if(!box.isConnected)return;
  const sez=[['preferito','⭐ Preferiti'],['alleato','🤝 Alleati'],['alleanza','🛡️ Alleanza'],['gruppo','👥 Nei tuoi gruppi'],['chat','💬 Chi ti ha scritto']];const visti=new Set();
  const H=sez.map(([k,t])=>{const L=R.filter(r=>(r.rel||[]).includes(k)&&!visti.has(r.user_id));L.forEach(r=>visti.add(r.user_id));
    return L.length?`<h4 class="hh">${t} · ${L.length}</h4>${L.map(r=>m2Row(r,[r.online?'🟢 online':'',r.bio?esc(r.bio):'',r.comune?esc(r.comune):''].filter(Boolean).join(' · '),+r.unread||0)).join('')}`:'';}).join('');
  box.innerHTML=`<div class="row" style="gap:8px;margin:6px 0 10px"><input class="field" id="msgQ" placeholder="Cerca un contatto o un superstite per nome" autocomplete="off" style="flex:1;min-width:0"><button class="btn small" data-msq>Cerca</button></div><div class="msgres"></div>
    <div class="m2rub">${H||'<p class="muted">La rubrica si riempie da sola: alleati, preferiti ⭐, compagni di alleanza e di gruppo, chi ti scrive. Cerca un superstite per nome qui sopra.</p>'}</div>`;
  const q=box.querySelector('#msgQ');
  const go_=async()=>{const v=q.value.trim();const r=box.querySelector('.msgres');if(v.length<2){r.innerHTML='<p class="muted">Scrivi almeno 2 lettere.</p>';return;}
    r.innerHTML='<p><span class="spin"></span></p>';let L=[];try{L=await socRpc('world_find',{p_q:v})||[];}catch(e){}
    r.innerHTML=L.length?L.map(x=>m2Row(x,`livello ${x.wlevel||1}${x.comune?' · '+esc(x.comune):''}`)).join(''):'<p class="muted">Nessuno con questo nome.</p>';};
  q.oninput=()=>{const v=q.value.trim().toLowerCase();box.querySelectorAll('.m2rub .m2row').forEach(r=>{r.hidden=!!v&&!(r.dataset.n||'').toLowerCase().includes(v);});};
  box.querySelector('[data-msq]').onclick=go_;q.onkeydown=e=>{if(e.key==='Enter')go_();};}
/* ---------- 👥 gruppi ---------- */
async function m2Contatti(){if(M2.R)return M2.R;try{M2.R=await m2Rpc('world_rubrica')||[];}catch(e){M2.R=[];}return M2.R;}
async function m2NuovoGruppo(preset){const R=await m2Contatti();
  openSheet('👥 Nuovo gruppo',`<input class="field" id="m2gn" maxlength="40" placeholder="Nome del gruppo (es. Quartiere nord)"><p class="muted" style="font-size:13px">Scegli chi aggiungere (al massimo 19): solo i tuoi contatti.</p>
    <div class="m2pick">${R.length?R.map(r=>`<label class="m2pk"><input type="checkbox" value="${esc(r.user_id)}" ${preset===r.user_id?'checked':''}>${m2Av(r)}<b>@${esc(r.nick)}</b></label>`).join(''):'<p class="muted">Non hai ancora contatti: scrivi a qualcuno o aggiungi un preferito ⭐.</p>'}</div>
    <button class="btn wide" data-m2gok>👥 Crea il gruppo</button>`,c=>{c.querySelector('[data-m2gok]').onclick=async e=>{const ids=[...c.querySelectorAll('.m2pick input:checked')].map(x=>x.value);e.target.disabled=true;let r=null;
      try{r=await m2Rpc('world_gruppo_crea',{p_nome:c.querySelector('#m2gn').value,p_membri:ids});}catch(x){}toast((r&&r.msg)||'Non riuscito');
      if(r&&r.ok){window.SHEET_BACK={t:'‹ Messaggi',fn:()=>msgHub('grp')};grpSheet(r.id);m2Count();}else e.target.disabled=false;};});}
async function m2Aggiungi(C){const R=await m2Contatti();const dentro=new Set(((C.gruppo&&C.gruppo.membri)||[]).map(x=>x.user_id));const L=R.filter(r=>!dentro.has(r.user_id));
  const o=document.querySelector('#sheet.open .m2opz');if(!o)return;
  o.innerHTML=L.length?`<p class="muted" style="font-size:13px;margin:0 0 6px">Chi aggiungi?</p>${L.map(r=>`<button class="dmt m2row" data-m2addu="${esc(r.user_id)}"><span class="m2avw">${m2Av(r)}</span><div><b>@${esc(r.nick)}</b></div><i>➕</i></button>`).join('')}`:'<p class="muted">Tutti i tuoi contatti sono già nel gruppo.</p>';
  o.querySelectorAll('[data-m2addu]').forEach(b=>b.onclick=async ev=>{ev.stopPropagation();b.disabled=true;try{const r=await m2Rpc('world_gruppo_aggiungi',{p_id:+C.id,p_uid:b.dataset.m2addu});toast(r.msg);if(r.ok){await m2Leggi(C,'init');m2Testa();o.hidden=true;}else b.disabled=false;}catch(x){toast('Non riuscito');b.disabled=false;}});}
/* ---------- 👤 profilo ---------- */
async function profiloSheet(){if(!S.user){toast('Accedi');return;}if(!(await m2Pronto())){toast('Il profilo arriva con il prossimo aggiornamento del server');return;}
  let p=null;try{p=await m2Rpc('world_profilo_get',{p_uid:S.user.id});}catch(e){}const m=(p&&p.mio)||{foto_vis:'tutti',dm_da:'tutti'};
  const st={foto:m.foto||null,cambiata:false,fv:m.foto_vis||'tutti',dm:m.dm_da||'tutti',bio:(p&&p.bio)||''};
  const scelte=(g,v,L)=>`<div class="gemris" data-m2g="${g}">${L.map(([k,t])=>`<button type="button" data-v="${k}" class="${v===k?'on':''}">${t}</button>`).join('')}</div>`;
  const html=()=>`<div class="m2prof me"><span class="m2fotobox">${st.foto?`<img class="m2av big" src="${esc(m2PubUrl(st.foto))}" alt="">`:m2Av({nick:S.user.nick,avatar:p&&p.avatar},true)}</span><div><b>@${esc(S.user.nick||'')}</b><small>${m.foto_tolta&&!st.cambiata?'⚠️ La tua foto è stata tolta dopo delle segnalazioni':'Così ti vedono gli altri superstiti'}</small></div></div>
    <div class="row" style="gap:6px;flex-wrap:wrap"><button class="btn small" data-m2fc>📷 ${st.foto?'Cambia foto':'Metti una foto'}</button>${st.foto?'<button class="btn small ghost" data-m2fx>🗑️ Togli la foto</button>':''}</div>
    <label class="m2lab">Presentazione <small class="m2cnt">${st.bio.length}/160</small></label><textarea class="field" id="m2bio" maxlength="160" rows="3" placeholder="Es. Difendo il quartiere nord, cerco alleati per le orde del sabato">${esc(st.bio)}</textarea>
    <label class="m2lab">Chi vede la mia foto</label>${scelte('fv',st.fv,[['tutti','🌍 Tutti'],['contatti','🤝 Solo i contatti']])}
    <label class="m2lab">Chi può scrivermi</label>${scelte('dm',st.dm,[['tutti','🌍 Tutti'],['contatti','🤝 Solo i contatti']])}
    <p class="muted" style="font-size:12px">📷 La foto viene rimpicciolita sul telefono e perde la posizione GPS. Non mettere foto con indirizzo, targa o persone che non vogliono: gli altri possono segnalarla. Contatti = alleati, preferiti ⭐, compagni di gruppo e chi vi siete già scritti.</p>
    <button class="btn wide" data-m2save>💾 Salva il profilo</button>`;
  const bind=card=>{const c=card.querySelector('.sheet-b');const bio=c.querySelector('#m2bio');bio.oninput=()=>{st.bio=bio.value;const k=c.querySelector('.m2cnt');if(k)k.textContent=bio.value.length+'/160';};
    c.querySelectorAll('[data-m2g]').forEach(g=>g.querySelectorAll('[data-v]').forEach(b=>b.onclick=()=>{st[g.dataset.m2g]=b.dataset.v;g.querySelectorAll('[data-v]').forEach(x=>x.classList.toggle('on',x===b));}));
    const ridisegna=()=>{c.innerHTML=html();bind(card);};
    c.querySelector('[data-m2fc]').onclick=async e=>{const f=await m2Scegli();if(!f)return;e.target.disabled=true;toast('📷 Carico la foto…');
      try{st.foto=await m2Carica('zsh-profili',f,512);st.cambiata=true;ridisegna();}catch(x){toast('Foto non caricata: '+((x&&x.message)||'riprova'));e.target.disabled=false;}};
    const fx=c.querySelector('[data-m2fx]');if(fx)fx.onclick=()=>{st.foto=null;st.cambiata=true;ridisegna();};
    c.querySelector('[data-m2save]').onclick=async e=>{e.target.disabled=true;let r=null;
      try{r=await m2Rpc('world_profilo_set',{p_bio:st.bio,p_foto:st.cambiata?(st.foto||''):null,p_foto_vis:st.fv,p_dm_da:st.dm});}catch(x){}
      toast((r&&r.msg)||'Non salvato: riprova');e.target.disabled=false;if(r&&r.ok)M2.R=null;};};
  openSheet('👤 Il mio profilo',html(),bind);}
/* nella scheda di un superstite: foto, presentazione, online */
const _playerSheetM2=playerSheet;playerSheet=async function(uid){const r=await _playerSheetM2.apply(this,arguments);
  try{if(!S.user||uid===S.user.id||!(await m2Pronto()))return r;const p=await m2Rpc('world_profilo_get',{p_uid:uid});const c=document.querySelector('#sheet.open .sheet-b');
    if(!c||!p||!p.ok||c.querySelector('.m2prof'))return r;const hd=c.querySelector('.plhead');
    if(hd&&p.foto){const sv=hd.querySelector('.sav');if(sv)sv.outerHTML=`<img class="m2av big" src="${esc(m2PubUrl(p.foto))}" alt="">`;}
    const html=`<div class="m2prof">${p.online?'<span class="m2onl">🟢 online ora</span>':''}${p.bio?`<p class="m2bio">“${esc(p.bio)}”</p>`:''}${p.puo_scrivere?'':'<small class="muted">Riceve messaggi solo dai suoi contatti</small>'}${p.foto?`<button class="btn small ghost" data-m2seg="${esc(p.foto)}">🚩 Segnala la foto</button>`:''}</div>`;
    if(p.online||p.bio||p.foto||!p.puo_scrivere){if(hd)hd.insertAdjacentHTML('afterend',html);else c.insertAdjacentHTML('afterbegin',html);}}catch(e){}return r;};
/* ---------- notifiche, bacheca, menu ---------- */
const _zGoM2=zGoUrl;zGoUrl=function(u){_zGoM2(u);try{const g=new URL(u,location.href).searchParams.get('grp');if(g&&/^\d+$/.test(g))setTimeout(()=>{window.SHEET_BACK=null;grpSheet(g);},900);}catch(e){}};
FD_URL.gruppo_msg=(a,i)=>'/?go=social&grp='+String(i||'').split('|')[0];FD_URL.gruppo_add=FD_URL.gruppo_msg;
const _socLineM2=socLine;socLine=function(f){if(f&&(f.kind==='gruppo_msg'||f.kind==='gruppo_add')){const a=socNick(f.actor,f.actor_nick);const i=String(f.info||'');const g=i.split('|')[0],t=i.slice(g.length+1);
    return`<div class="sitem sgo" data-fk="${esc(f.kind)}" data-fi="${esc(i)}" data-fa="${esc(f.actor||'')}" data-ft="${esc(f.target||'')}"><span class="sic">👥</span><div class="stx">${a} ${f.kind==='gruppo_add'?`ti ha aggiunto al gruppo «${esc(t)}»`:`ha scritto nel gruppo: «${esc(t)}»`}<small>${socAgo(f.created_at)}</small></div></div>`;}
  return _socLineM2.apply(this,arguments);};
const _zmItemsM2=zmItems;zmItems=function(){const L=_zmItemsM2.apply(this,arguments);try{for(const g of L){const i=g[1].findIndex(x=>x[2]==='msg');if(i>=0){g[1].splice(i+1,0,['👤','Il mio profilo','profilo']);break;}}}catch(e){}return L;};
const _zmDoRunM2=zmDoRun;zmDoRun=function(k,b){if(k==='profilo'){profiloSheet();return;}return _zmDoRunM2.apply(this,arguments);};
</script>
