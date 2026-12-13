# Revisione dell'anteprima #146 — prova grafica (12/12/2026)

Ramo `claude/prova-quaternius`, pull request #146 in **bozza** (da non unire prima del riscontro del titolare).
Anteprima: https://deploy-preview-146--safehousezombie.netlify.app/?prova=q — con `&fps=1` compare in alto l'indicatore delle misure.
Contiene anche la #145 (scenografia 3D). Base: `main` = #144. Nessun SQL, budget zero.

## Stato dei rami (verificato)
- `main` = merge della #144 (aabedd7). Migrazione 078 eseguita.
- #145 `claude/fase-p2b-modelli`: aperta, unibile, prove verdi.
- #146 `claude/prova-quaternius`: aperta in bozza, contiene tutta la #145 (stessa base `main`). Se si unisce la #146, la #145 entra con lei.

## 1. Materiali e texture
- **Diagnosi.** Lo stesso modello è stato provato prima in una scena Three.js isolata (texture giuste: zombie verde con pantaloni blu) e poi nello strato della mappa. Il "viola" che sembrava un difetto delle texture è il **colore vero** del modello Quaternius *Zombie_Chubby*, verificato nella scena isolata. Le texture **funzionano** anche sulla tela della mappa.
- **Difetto vero corretto alla fonte.** L'atlante Quaternius è fatto di quadratini di colore pieno. Con il filtro lineare e le mipmap i quadratini vicini si mescolavano e i colori "sporcavano". Ora si legge con `NearestFilter`, senza mipmap, in spazio colore sRGB, con materiali ruvidi (roughness 0,92) e senza metallo.
- **Ripiego.** I colori copiati sui vertici restano disponibili con `?prova=q&vc=1`.
- **Luce.** Aggiunta una luce cielo/suolo (Hemisphere), perché i materiali "veri" senza ambiente restavano scuri e piatti. Aggiunte ombre di contatto morbide sotto zombie e auto.
- **Auto.** Materiali Standard consumati: colori spenti verso la ruggine, finestrini scuri, auto storta. Ogni auto si posa sul **punto di strada vera più vicino** (entro 40 m) e ne prende la direzione: mai in acqua o dentro una casa. Se non c'è una strada vicina, l'auto non si mette.
- **Stesso oggetto in tre forme.** Nella prova, le auto e gli zombie "di scena" a cubetti della #145 vengono sostituiti dai modelli Quaternius (stesso posto e grandezza). Restano a cubetti solo le casse, le barricate e i barili. Il segnaposto HTML degli zombie è trasparente col 3D acceso (serve solo per il tocco).
- **Provenienza e licenze:** `pwa/modelli/LEGGIMI.txt` (CC0). Gli zombie vengono dal Zombie Apocalypse Kit, le auto dal pacchetto Cars.
- **Valutazione dei modelli.** Gli zombie hanno proporzioni e animazioni buone, ma uno stile "cartoon" low-poly: vanno bene per provare ingombri e animazioni, ma per il realismo chiesto sono **provvisori**. Anche le auto sono low-poly lisce; con i materiali consumati reggono a zoom quartiere, ma da vicino richiedono una sostituzione.

## 2. Terreno
- **Il terreno era già acceso** col 3D (p19: sorgente `dem3`, quote AWS "terrarium", gratuite, licenza aperta, esagerazione 1,4, maxzoom 14). Le richieste rispondono 200 e permettono l'uso da altri siti (CORS).
- **Difetto 1: modelli a quota 0.** Tutti i modelli dello strato `zw3` stavano a quota 0, mentre il terreno a Piazza Italia è a 159 m (esagerazione compresa) e a Lamon a 830 m. **Sul telefono finivano sotto terra.** Corretto in `p140_quota.js`: ogni modello prende la quota del suo punto (`queryTerrainElevation`, letta una volta e tenuta in memoria). Misurato: a Volta zombie a 158–160 m, auto a 159 m; a Lamon 830 m; sul Garda 115–121 m; a Cassis 2–9 m.
- **Difetto 2: col terreno acceso spariscono strade ed edifici.** Col terreno MapLibre disegna a gruppi gli strati stesi sul rilievo (fondo, aree, strade, rilievo, edifici) su tele nascoste e poi le stende (codice `render_to_texture.ts` di MapLibre 4.7.1). Uno strato personalizzato (Three.js) **in mezzo** spezzava i gruppi: strade ed edifici sparivano (restavano solo le scritte) o uscivano stirati. Prove: togliendo lo strato Three.js la mappa col terreno torna giusta; una mappa minima col terreno nello stesso browser si disegna bene; con lo strato rimesso in cima il terreno è giusto. Correzione in `p140_quota.js`: col terreno acceso gli strati personalizzati stanno **in cima** (`qtCima`; `getStyle()` non elenca gli strati personalizzati, si usa `m.style._order`). In più Three.js rimette tela e misure dopo ogni disegno (`qtTela`). Questo difetto colpiva anche il **sito attuale** col 3D acceso.
- **Da verificare sul telefono.** Nel browser simulato (circa 1 immagine al secondo) subito dopo il salto in un posto nuovo la quota del centro risulta ancora 0 (quote non arrivate): a Lamon i modelli possono non vedersi e sul Garda, vicino alla camera, i palazzi possono uscire "appesi" finché le quote non arrivano. Per confrontare c'è il tasto **⛰️ Rilievo** nella barra della prova.
- **Posti di prova** (barra 🧪): ⛰️ Lamon (pendio), 🌊 Malcesine (riva del Garda), 🏖️ Cassis (costa francese), oltre a Volta e Riquewihr. I posti si aprono come "Portami lì": il GPS non sposta la vista e "↩ Torna da me" riporta dove sei.
- **Limiti.** Le quote AWS arrivano fino al livello 14 (circa 10 m per punto): pendii e vallate si leggono, gli scalini delle singole case no. Laghi, fiumi, boschi e coste vengono dalla cartografia OpenFreeMap (acqua, verde, costa). Gli zombie del server non sanno dove c'è acqua: uno zombie può cadere sul lago (da correggere sul server in una fase successiva).

## 3. Fluidità
Misure in Chromium simulato (SwiftShader, molto più lento di un iPhone: vale il **confronto**, non i millisecondi). Inquadratura: Piazza Italia, zoom 17,3, inclinazione 60, prova accesa. Dieci secondi fermo, poi dieci secondi di gesti (spostamento, zoom, rotazione, inclinazione).

| 10 s | prima | dopo |
|---|---|---|
| fermo: modifiche di stile | 65 | **6** |
| fermo: richieste di ridisegno | 206 | **113** |
| fermo: cicli `requestAnimationFrame` | 161 | **58** |
| gesti: modifiche di stile chiamate (quelle uguali ora saltate) | 324 | **172** |
| gesti: richieste di ridisegno | 840 | **364** |
| gesti: eventi `styledata` | 13 | **1** |

Cause trovate (con chi chiama, misurato):
1. **Giro continuo del 3D del Mondo**: `styledata` → `w3Apply` (p111) riapplica 6 strati, finestre e luce → nuovo `styledata` → … e `p2Edifici` (p137) rimetteva le sue altezze. Ora `w3Apply` si applica una volta e si riapplica solo se gli strati mancano o il 3D si spegne e riaccende.
2. **Modifiche di stile con lo stesso valore** (icone dei negozi a ogni gesto, luce, visibilità): ora si saltano (`qtNoDoppi`).
3. **Strato dei modelli ridisegnato a ogni fotogramma per sempre**: ora al massimo 30 ridisegni al secondo, fermi con arena, Lente o Gioco aperti, o con l'app in sfondo.
4. **Zombie del fronte (p96, `mfoLoop`)**: spostava 14 segnaposti HTML a ogni fotogramma, anche fuori dallo schermo e sotto l'arena. Ora 20 volte al secondo, solo quelli inquadrati e mai sotto arena o Lente. `mfoMount` dipende ancora dalla casa vera e dalle case entro 1.500 m (strato visivo: esplorando altrove non compare, come prima).
- Uscendo dall'arena 3 volte non restano compiti periodici in più (prova `t_prova_q.py`). Le richieste duplicate a Overpass e Open-Meteo viste nelle misure sono dovute al browser simulato, che le blocca e le fa ritentare: sul telefono vanno verificate con `&fps=1` e il registro di Safari.
- **Indicatore sul telefono**: `?prova=q&fps=1` mostra il tempo per fotogramma (mediana e 95° percentile), gli scatti oltre 50 ms, le modifiche di stile saltate, le letture di quota e se il terreno è acceso.

## 4. Collaudo
- `./prove.sh` + prove della mappa (t_fronte_mondo, t_mappa3d, t_mappa_unica, t_p2, t_gioco, t_zombie_mondo, t_mappe) + nuova `t_prova_q.py` (posti, vista uguale dopo 3 arene, mappa ferma sotto l'arena, nomi). Anche su GitHub.
- **Simulato** (`ml_stub.js` + `sb_mock.js`): ritorno dall'arena, barra, nomi, compiti periodici.
- **Disegno WebGL vero** (MapLibre vero, mattonelle OpenFreeMap e quote AWS vere, SwiftShader): foto, quote, terreno, texture.
- **Da verificare su iPhone**: fluidità vera (60 o 30 immagini al secondo), memoria, tocco al primo colpo con le dita, tre giri mappa → Lente → arena → mappa.

## Non fatto in questo giro (dopo il riscontro)
- Zombie erranti con percorsi su strade e terreno lontano dalle case, nidi e cani visibili da lontano, evidenziazione esatta dell'edificio toccato con prezzo e azione, varianti persistenti degli edifici per tipo e luogo.
- Verifica di quali coordinate e identificatori arrivano agli altri giocatori quando il nome della casa è nascosto.
- Punti 10–13 (chat multimediale e chiamate, eventi sponsorizzati, video premiati).

## Stile a fumetto e categorie (13/12/2026)
- Le correzioni della Fluidità (#147) sono dentro: `qtCoperta` e `qtRipeti` usano `zCoperta` e `zRipeti`.
- Stile a fumetto (`p141_fumetto3d.js`): ombre a 3 bande e contorno nero su zombie, auto, casse, barili e barricate, colori spenti.
- Misure corrette: i modelli Quaternius si misuravano senza ossa (0,57 invece di 1,19), per cui gli zombie uscivano alti 3,8–6 m. Ora sono 1,8 m (bruto 2,3 m).
- 12 categorie riconoscibili: vagante, corridore, urlatrice, bruto, sputatore, cane, operaio, soldato, dottore, clown, re, strega.
- Vetrina 🧟 Categorie nella barra della prova. Le foto sono fatte nel browser simulato, senza scheda grafica.
- Limiti: gli accessori sono forme semplici (scatole, coni, sfere); il cane è ancora quello a cubetti.
