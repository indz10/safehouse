<script>
/* ===== Fase 76 — 🐞 RACCOGLITORE DEGLI ERRORI (migrazione 060, al posto di Sentry) =====
   Caricato subito dopo l'orologio: prende gli errori JavaScript (window 'error') e le promesse rifiutate senza catch
   ('unhandledrejection') fin dall'avvio, li tiene in coda (ERR.q) e, quando il collegamento al server è pronto (SB),
   li manda con world_errore(msg, dove, stack, pagina, versione, telefono). Al massimo 15 per apertura, ognuno una volta
   sola; niente rumore (Script error, ResizeObserver, estensioni del browser). Nelle prove (file://) non manda niente,
   salvo con window.__errProva. Niente dati personali: l'indirizzo della pagina non viene mandato. */
const ERR={q:[],visti:{},n:0,ver:'__BUILD__'};
function errPagina(){try{const s=document.querySelector('#sheet.open h3');return((typeof S!=='undefined'&&S.tab)||'?')+(s?' › '+s.textContent.slice(0,40):'')+(document.getElementById('gmap')?' · gioco':'')+(document.getElementById('arena')?' · arena':'')+(document.getElementById('lente')?' · lente':'');}catch(e){return'?';}}
function errAdd(msg,stack){try{msg=String(msg||'').slice(0,300);stack=String(stack||'').split('\n').slice(0,6).join('\n');
  if(!msg||/^Script error\.?$|ResizeObserver loop|extension:\/\/|Non-Error promise rejection captured/i.test(msg+' '+stack))return;
  const dove=((stack.match(/(?:at\s+)?([\w$.<>]*)\s*\(?[^\s()]*:(\d+):(\d+)\)?/)||[]).slice(1).join(':'))||'';
  const k=msg+'|'+dove;if(ERR.visti[k]||ERR.n>=15)return;ERR.visti[k]=1;ERR.n++;
  ERR.q.push({p_msg:msg,p_dove:dove,p_stack:stack,p_pagina:errPagina(),p_ver:ERR.ver,p_ua:(navigator.userAgent||'').slice(0,200)});errInvia();}catch(e){}}
async function errInvia(){if(ERR.busy||!ERR.q.length)return;if(location.protocol==='file:'&&!window.__errProva)return;
  if(typeof SB==='undefined'||!SB||!SB.rpc)return;ERR.busy=1;
  try{while(ERR.q.length){const x=ERR.q[0];try{await SB.rpc('world_errore',x);}catch(e){}ERR.q.shift();}}finally{ERR.busy=0;}}
window.addEventListener('error',e=>{if(e&&e.target&&e.target!==window&&e.target.tagName)return;/* file non caricati: non sono errori del codice */
  errAdd(e&&(e.message||(e.error&&e.error.message)),e&&e.error&&e.error.stack||((e&&e.filename?e.filename:'')+':'+(e&&e.lineno)+':'+(e&&e.colno)));},true);
window.addEventListener('unhandledrejection',e=>{const r=e&&e.reason;errAdd('Promessa: '+((r&&r.message)||r),r&&r.stack);});
zEvery(errInvia,5000,'errori');
</script>
