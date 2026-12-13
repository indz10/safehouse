<script>
/* =========================================================
   OROLOGIO UNICO (Fase 4f-2)
   Prima: 28 setInterval permanenti sparsi in 20 moduli, ognuno col suo timer di sistema.
   Ora: UN solo timer (ogni 250 ms) che fa girare i compiti periodici, ognuno col suo intervallo
   di sempre. zEvery(fn, ms, nome) ha gli stessi argomenti di setInterval(fn, ms).
   I timer "di una volta" dentro pagine e animazioni (ruota, musica, attese) restano setInterval.
   Un errore in un compito non ferma gli altri (come con setInterval).
   Con l'app in sfondo l'orologio si ferma (Fase 7a).
   ========================================================= */
const ZCLOCK={tick:250,h:null,t:[]};
function zEvery(fn,ms,nome){const t={fn,ms:Math.max(ZCLOCK.tick,+ms||0),nome:nome||(fn&&fn.name)||'',next:Date.now()+(+ms||0)};ZCLOCK.t.push(t);
  if(!ZCLOCK.h)ZCLOCK.h=setInterval(zClockTick,ZCLOCK.tick);return t;}
/* Fase 7a: con l'app in sfondo (telefono bloccato, altra app) i compiti non girano: meno batteria e niente richieste inutili.
   Al ritorno in primo piano ripartono subito (quelli scaduti girano al primo giro dell'orologio). */
function zClockTick(){if(document.hidden)return;const now=Date.now();
  /* FLUIDITÀ: durante uno scontro nell'arena i compiti aspettano (ripartono alla fine, sparsi in 2 s per non bloccare il risultato) */
  const lotta=typeof ARN!=='undefined'&&ARN&&ARN.g&&!ARN.g.fine;let i=0;
  for(const t of ZCLOCK.t){i++;if(lotta&&!t.inLotta){if(t.next<now+300)t.next=now+300+(i%8)*250;continue;}if(now<t.next-60)continue;   /* 60 ms di tolleranza: il compito da 1 s gira davvero ogni secondo */
    t.next+=t.ms;if(t.next<=now)t.next=now+t.ms;          /* cadenza fissa; dopo una pausa lunga riparte da adesso */
    try{t.fn();}catch(e){console.warn('orologio',t.nome,e);}}}
/* FLUIDITÀ: la mappa del Mondo è coperta (app in sfondo, arena, Lente, Gioco, Assedio, boss, fumetto o una scheda aperta)?
   Allora le sue animazioni (zombie 3D, sirene, neon, zombie che camminano) si fermano: prima la mappa 3D si ridisegnava
   60 volte al secondo anche sotto l'arena e il picchiaduro andava a scatti. */
function zCoperta(){try{if(document.hidden)return true;
  if(typeof ARN!=='undefined'&&ARN&&ARN.g)return true;if(typeof LENTE!=='undefined'&&LENTE&&LENTE.on)return true;
  if(typeof GM!=='undefined'&&GM&&GM.on)return true;
  return !!document.querySelector('#sheet.open,#assedio,#bossf,#difesa,#fumetto');}catch(e){return false;}}
/* ridisegno di una mappa chiesto da un'animazione: al massimo uno ogni `ms` (25 al secondo) e mai con la mappa coperta;
   quando la mappa torna scoperta riparte da sola (compito 'mappe-riparti') */
const ZRIP=new Set();
/* la mappa del Gioco (#gmap) sta sopra al Mondo: per lei conta solo ciò che copre il Gioco */
function zCopertaDi(m){try{if(typeof GM!=='undefined'&&GM&&GM.map===m)return document.hidden||!GM.on||!!(typeof ARN!=='undefined'&&ARN&&ARN.g)||!!(typeof LENTE!=='undefined'&&LENTE&&LENTE.on)||!!document.querySelector('#assedio,#bossf');}catch(e){}return zCoperta();}
function zRipeti(m,ms){if(!m)return;if(zCopertaDi(m)){m._zwant=1;ZRIP.add(m);return;}if(m._zrip)return;
  m._zrip=setTimeout(()=>{m._zrip=0;try{if(zCopertaDi(m)){m._zwant=1;ZRIP.add(m);}else m.triggerRepaint();}catch(e){}},ms||40);}
zEvery(()=>{if(!ZRIP.size)return;ZRIP.forEach(m=>{try{if(!m.getCanvas||!document.body.contains(m.getCanvas())){ZRIP.delete(m);return;}}catch(e){ZRIP.delete(m);return;}if(zCopertaDi(m))return;ZRIP.delete(m);m._zwant=0;try{if(m.getCanvas&&document.body.contains(m.getCanvas()))m.triggerRepaint();}catch(e){}});},500,'mappe-riparti');
</script>
