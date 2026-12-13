<script>
/* =========================================================
   🎨 MONDO A FUMETTO — passi 1 e 2 (solo con ?tavola=1, nessun SQL)
   Vale in ogni posto del mondo: tutto è disegnato dal codice sui dati veri della mappa (OpenStreetMap),
   nessuna immagine di un posto preciso. Il gioco non cambia: si cambiano solo i "vestiti" degli strati che ci sono già.
   1) Luce e atmosfera: cielo e foschia calda del tramonto (setSky), luce calda e radente sugli edifici (setLight),
      velo caldo con vignetta sopra la mappa (.tfluce, sotto i segnaposti: non prende i tocchi). Di notte viola.
   2) Case: facciate intonacate e scrostate con mattoni a vista, persiane, davanzali, edera (6 varianti `tff0..5`,
      scelte dall'ID dell'edificio: sempre le stesse) su `bld3d`; tetti di coppi con tegole mancanti e muschio
      (`mfc0..2`) sul tetto del 3D (`w3-tetto`) e sugli edifici visti dall'alto in 2D (`bld`); edifici danneggiati
      e bruciati di p137 (`p2-rovina`) con muri crollati e fuliggine (`mfr-d`, `mfr-b`).
   Applicato da zEvery ogni 1,5 s solo se manca qualcosa (cambio di stile giorno/notte, 3D acceso dopo): niente
   ascoltatori di 'styledata' (ogni setPaintProperty ne fa partire uno). Con la mappa coperta (arena, Lente…) non fa niente.
   ========================================================= */
const TF={on:typeof muTavola!=='undefined'&&muTavola,n:0,err:null};
function tfNotte(){try{if(typeof zIsNight==="function")return !!zIsNight();}catch(e){}const h=new Date().getHours();return h>=19||h<6;}
function tfRnd(seed){let s=(seed*2654435761)>>>0||1;return()=>{s^=s<<13;s^=s>>>17;s^=s<<5;return((s>>>0)%100000)/100000;};}
function tfImg(W,H,f){const c=document.createElement('canvas');c.width=W;c.height=H;const x=c.getContext('2d');f(x,W,H);return x.getImageData(0,0,W,H);}
const TF_INK='#1a1024';
const TF_MURI=['#eea95a','#f4c578','#e48a66','#dc7a48','#dcb26e','#f6d08a'];
const TF_PERS=['#4c6b3a','#56783f','#6b4a2e','#4a6a6a','#5d7a3a','#7a5232'];
/* mattoni a vista dentro un tratto di muro scrostato */
function tfMattoni(x,a,b,w,h,r){x.save();x.beginPath();x.moveTo(a+w*.1,b);for(let i=1;i<=6;i++){const t=i/6*Math.PI*2;x.lineTo(a+w/2+Math.cos(t)*w*(.38+r()*.14),b+h/2+Math.sin(t)*h*(.38+r()*.14));}x.closePath();
  x.fillStyle='#9c4e35';x.fill();x.clip();x.strokeStyle='#e0c2a0';x.lineWidth=.9;
  for(let yy=b;yy<b+h+4;yy+=4){x.beginPath();x.moveTo(a-2,yy);x.lineTo(a+w+2,yy);x.stroke();for(let xx=a+((yy/4)%2?0:3);xx<a+w+2;xx+=6){x.beginPath();x.moveTo(xx,yy);x.lineTo(xx,yy+4);x.stroke();}}
  x.restore();x.strokeStyle='rgba(26,16,36,.55)';x.lineWidth=1;x.stroke();}
/* facciata 64×64 = 2 finestre × 2 piani (16 punti sullo schermo, come le finestre di prima) */
function tfFacciata(k,notte,rovina){return tfImg(64,64,(x,W,H)=>{const r=tfRnd(k*97+(rovina?7:0)+1);const muro=rovina==='b'?'#6a5a55':TF_MURI[k%6];
  x.fillStyle=muro;x.fillRect(0,0,W,H);
  for(let i=0;i<140;i++){x.fillStyle=r()<.5?'rgba(255,255,255,.07)':'rgba(70,40,20,.08)';x.fillRect(r()*W,r()*H,1+r()*2,1+r()*2);}
  for(let i=0;i<5;i++){const a=r()*W;const g=x.createLinearGradient(0,0,0,H);g.addColorStop(0,'rgba(60,40,30,.18)');g.addColorStop(1,'rgba(60,40,30,0)');x.fillStyle=g;x.fillRect(a,r()*20,2+r()*3,30+r()*30);}
  const nb=rovina?3:(k%3===2?2:1);for(let i=0;i<nb;i++)tfMattoni(x,r()*44,r()*44,14+r()*(rovina?14:8),10+r()*(rovina?12:6),r);
  for(let j=0;j<2;j++){x.fillStyle='rgba(255,240,210,.35)';x.fillRect(0,j*32+29,W,2);x.fillStyle='rgba(26,16,36,.35)';x.fillRect(0,j*32+31,W,1);}
  for(let i=0;i<2;i++)for(let j=0;j<2;j++){const cx=i*32+11,cy=j*32+7,ww=10,hh=15;const p=TF_PERS[(k+i+j)%6];
    const rotta=rovina?r()<.7:r()<.12,chiusa=!rotta&&r()<.3,accesa=!rovina&&!chiusa&&r()<(notte?.45:.06);
    x.fillStyle=TF_INK;x.fillRect(cx-1,cy-1,ww+2,hh+2);
    x.fillStyle=rovina==='b'?'#120c14':accesa?'#ffcf6b':'#2b2340';x.fillRect(cx,cy,ww,hh);
    if(accesa){x.fillStyle='rgba(255,220,140,.35)';x.fillRect(cx-3,cy-3,ww+6,hh+6);x.fillStyle='#ffcf6b';x.fillRect(cx,cy,ww,hh);}
    if(rotta){x.strokeStyle='#cfd8e8';x.lineWidth=.8;x.beginPath();x.moveTo(cx+2,cy+2);x.lineTo(cx+ww/2,cy+hh/2);x.lineTo(cx+ww-3,cy+3);x.moveTo(cx+ww/2,cy+hh/2);x.lineTo(cx+4,cy+hh-2);x.stroke();}
    else{x.fillStyle='rgba(255,255,255,.18)';x.fillRect(cx+1,cy+1,ww-2,3);x.fillStyle=TF_INK;x.fillRect(cx+ww/2-.5,cy,1,hh);}
    if(chiusa){x.fillStyle=p;x.fillRect(cx,cy,ww,hh);x.strokeStyle='rgba(0,0,0,.35)';x.lineWidth=1;for(let s=cy+2;s<cy+hh;s+=3){x.beginPath();x.moveTo(cx,s);x.lineTo(cx+ww,s);x.stroke();}x.fillStyle=TF_INK;x.fillRect(cx+ww/2-.5,cy,1,hh);}
    else{[cx-5,cx+ww].forEach((sx,lato)=>{if(rotta&&lato===1&&r()<.6)return;x.fillStyle=p;x.fillRect(sx,cy,5,hh);x.strokeStyle='rgba(0,0,0,.35)';x.lineWidth=.8;for(let s=cy+2;s<cy+hh;s+=3){x.beginPath();x.moveTo(sx,s);x.lineTo(sx+5,s);x.stroke();}x.strokeStyle=TF_INK;x.lineWidth=1;x.strokeRect(sx+.5,cy+.5,4,hh-1);});}
    x.fillStyle='#efe0c4';x.fillRect(cx-3,cy+hh+1,ww+6,2);x.fillStyle=TF_INK;x.fillRect(cx-3,cy+hh+3,ww+6,1);}
  if(rovina){x.strokeStyle=TF_INK;x.lineWidth=1.2;x.beginPath();let px=r()*W,py=0;x.moveTo(px,py);while(py<H){px+=(r()-.5)*10;py+=4+r()*6;x.lineTo(px,py);}x.stroke();}
  if(rovina==='b')for(let i=0;i<2;i++)for(let j=0;j<2;j++){const g=x.createLinearGradient(0,j*32+6,0,j*32-10);g.addColorStop(0,'rgba(10,6,10,.85)');g.addColorStop(1,'rgba(10,6,10,0)');x.fillStyle=g;x.fillRect(i*32+5,j*32-10,22,18);}
  if(!rovina&&k===1){const verdi=['#3f6b2a','#5a8a34','#76a642'];for(let i=0;i<28;i++){const yy=H-r()*r()*H*.8,xx=r()*W*.3*(1-(H-yy)/H*.6);x.fillStyle=verdi[i%3];x.beginPath();x.arc(xx,yy,1.5+r()*2.2,0,7);x.fill();}}
  x.fillStyle='rgba(26,16,36,.5)';x.fillRect(0,0,1,H);});}
/* coppi 64×64 visti dall'alto: file di tegole curve, qualcuna rotta, muschio */
function tfCoppi(k){return tfImg(64,64,(x,W,H)=>{const r=tfRnd(k*131+5);const base=['#b85a34','#a14b2e','#c4744a'][k%3];
  x.fillStyle='#5e2a1a';x.fillRect(0,0,W,H);
  for(let row=0;row<4;row++){const y0=row*16;for(let c=-1;c<4;c++){const x0=c*16+(row%2?8:0),t=r();
      if(t<.06){x.fillStyle='#24161a';x.fillRect(x0+1,y0+1,14,15);continue;}
      const g=x.createLinearGradient(x0,0,x0+16,0);g.addColorStop(0,'#7a3320');g.addColorStop(.42,t>.5?'#e08a5c':'#d27a4c');g.addColorStop(1,'#80361f');
      x.fillStyle=g;x.beginPath();x.moveTo(x0+1,y0+16);x.lineTo(x0+1,y0+4);x.quadraticCurveTo(x0+8,y0-1,x0+15,y0+4);x.lineTo(x0+15,y0+16);x.closePath();x.fill();
      x.strokeStyle='rgba(26,16,36,.7)';x.lineWidth=1;x.stroke();
      if(t>.9){x.fillStyle='rgba(104,128,58,.85)';x.beginPath();x.arc(x0+8,y0+11,3+r()*3,0,7);x.fill();}}}
  for(let i=0;i<30;i++){x.fillStyle='rgba(30,20,10,.15)';x.fillRect(r()*W,r()*H,2,2);}});}
function tfImmagini(m){const notte=tfNotte();const add=(n,img,pr)=>{try{if(m.hasImage&&m.hasImage(n))return;m.addImage(n,img,{pixelRatio:pr||4});}catch(e){TF.err=String(e&&e.message||e);}};
  if(m._tfNotte!==notte){['tff0','tff1','tff2','tff3','tff4','tff5'].forEach(n=>{try{if(m.hasImage(n))m.removeImage(n);}catch(e){}});m._tfNotte=notte;}
  for(let k=0;k<6;k++)if(!m.hasImage('tff'+k))add('tff'+k,tfFacciata(k,notte,''));
  for(let k=0;k<3;k++)if(!m.hasImage('mfc'+k))add('mfc'+k,tfCoppi(k),2);
  if(!m.hasImage('mfr-d'))add('mfr-d',tfFacciata(2,notte,'d'));if(!m.hasImage('mfr-b'))add('mfr-b',tfFacciata(3,notte,'b'));}
function tfSet(m,id,p,v){try{if(!m.getLayer(id))return;if(JSON.stringify(m.getPaintProperty(id,p))===JSON.stringify(v))return;m.setPaintProperty(id,p,v);TF.n++;}catch(e){TF.err=String(e&&e.message||e);}}
const TF_V6=['%',['to-number',['id'],0],6],TF_V3=['%',['to-number',['id'],0],3];
/* luce e cielo: tramonto di giorno, viola di notte */
function tfCielo(m){const n=tfNotte();const key=n?'n':'g';let lc='';try{lc=(m.getLight()||{}).color||'';}catch(e){}if(m._tfCielo===key&&m.getSky&&m.getSky()&&lc===(n?'#b9a3ff':'#ffd39a'))return;
  try{m.setSky(n?{'sky-color':'#1d1733','horizon-color':'#5b3b6f','fog-color':'#2b2142','sky-horizon-blend':.7,'horizon-fog-blend':.6,'fog-ground-blend':.4,'atmosphere-blend':['interpolate',['linear'],['zoom'],0,1,12,0]}
    :{'sky-color':'#86a9c8','horizon-color':'#f7c27c','fog-color':'#eab27c','sky-horizon-blend':.6,'horizon-fog-blend':.55,'fog-ground-blend':.35,'atmosphere-blend':['interpolate',['linear'],['zoom'],0,1,12,0]});}catch(e){}
  try{m.setLight(n?{anchor:'map',color:'#b9a3ff',intensity:.35,position:[1.4,210,40]}:{anchor:'map',color:'#ffd39a',intensity:.55,position:[1.5,245,32]});}catch(e){}
  m._tfCielo=key;}
function tfVelo(m){try{const cv=m.getCanvas&&m.getCanvas();if(!cv||!cv.parentNode)return;let v=cv.parentNode.querySelector(':scope>.tfluce');
  if(!v){v=document.createElement('div');v.className='tfluce';cv.insertAdjacentElement('afterend',v);}v.classList.toggle('notte',tfNotte());}catch(e){}}
function tfApplica(m){if(!TF.on||!m||!m.getLayer||!m.getLayer('bld'))return;try{if(m.style&&m.style._loaded===false)return;}catch(e){}
  tfImmagini(m);tfCielo(m);tfVelo(m);
  tfSet(m,'bld','fill-pattern',['concat','mfc',['to-string',TF_V3]]);
  tfSet(m,'bld3d','fill-extrusion-pattern',['concat','tff',['to-string',TF_V6]]);
  tfSet(m,'w3-tetto','fill-extrusion-pattern',['concat','mfc',['to-string',TF_V3]]);
  if(typeof P2_BRUC!=='undefined')tfSet(m,'p2-rovina','fill-extrusion-pattern',['case',P2_BRUC,'mfr-b','mfr-d']);}
/* le finestre di prima (p110) sul Mondo diventano le facciate a fumetto */
if(TF.on){const _g3FinTF=g3Finestre;g3Finestre=function(m,lid){if(window.__mf&&window.__mf.map===m&&lid==='bld3d'){try{tfImmagini(m);tfSet(m,'bld3d','fill-extrusion-pattern',['concat','tff',['to-string',TF_V6]]);}catch(e){}return;}return _g3FinTF.apply(this,arguments);};
  zEvery(()=>{try{if(document.hidden||zCoperta())return;const lm=window.__mf;if(lm&&lm.map&&S.tab==='mappa')tfApplica(lm.map);}catch(e){TF.err=String(e&&e.message||e);}},1500,'mondo-fumetto');}
</script>
