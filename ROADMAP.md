# ZombieSafeHouse — Road map di pulizia e crescita (per Claude Code)

Obiettivo: stessa app, stesse funzioni, ma **senza sovrapposizioni**, più **veloce** e **chiara** per chi la usa; poi le funzioni nuove (realtà aumentata, presidi, store).
Regola d'oro: **una fase = una proposta (pull request)**, piccola, provata, controllata da Alessandro sul telefono prima di unirla.

## Situazione di partenza (5/11/2026, versione zsh-202611050013)
- 76 moduli nella build, ~2,6 MB di sorgenti, app pubblicata ~1,3 MB.
- Funzioni avvolte da molti moduli (`const _x=f; f=function(){…}`): splitHub 14 strati, houseSheet 12, socPaint 10, liveMap 9, go 8, renderHome 7, renderHub 6, e altre (wSheet, wMine, onLogin, playerSheet, socLine, zmDo, zmItems, renderMenu, manualHTML, ssOf).
- Vecchio gioco a carte/notti ancora presente e nascosto: 12 moduli p5* (~267 KB). Usati in parte: zArt, sfx, ruota/gratta (p5b), premio del giorno (p5c), renderHub di base.
- 30 file SQL (blocchi eseguiti a mano in tempi diversi), 62 prove Playwright con server finto (sb_mock.js).

## Regole di lavoro (valgono per tutte le fasi)
1. Prima di cambiare: leggi CLAUDE.md, questa road map e il riepilogo. Proponi il piano, poi esegui.
2. Ogni fase su un ramo suo → pull request con titolo "Fase N — …" e descrizione in italiano: cosa cambia, cosa NON cambia, cosa controllare sul telefono (max 5 punti).
3. Nessuna funzione visibile all'utente deve sparire senza che sia scritto nella fase.
4. Prove prima di proporre: build ok, `t_ar3.py` → `ERR2 []`, prove della zona toccata, `t_buttons.py`, `t_fronte_lento.py`, `t_account.py`. Se l'ambiente non può avviare Chromium, dillo e indica quali prove non hai potuto fare.
5. SQL: mai eseguirlo da solo. Prepara i blocchi in `supabase/migrazioni/NNN_nome.sql` e scrivi nella PR, passo per passo, come incollarli (un foglio nuovo per blocco).
6. Mai chiedere o scrivere la chiave secret di Supabase.
7. Alla fine di ogni fase aggiorna CLAUDE.md, questa road map (tabella Stato) e ZombieSafeHouse_Riepilogo_per_nuova_chat.md.

---

## Fase 1 — Fondamenta del repository
**Obiettivo:** il repository contiene i sorgenti; Netlify pubblica la cartella `dist/` costruita.
- Estrai `ZombieSafeHouse_sorgenti.zip` alla radice del repo (il contenuto della cartella `ZombieSafeHouse/` va alla radice), poi cancella lo zip.
- Crea `netlify.toml` con `[build] publish = "dist"` (nessun comando di build: `dist/` è nel repo, costruita da te). Verifica che `dist/` contenga TUTTI i file oggi pubblicati alla radice (index.html, sw.js, manifest.json, icone, admin.html, negozio.html, elimina-account.html, privacy/termini e pagine legali, orde.ics se usato). Solo dopo togli i vecchi file pubblicati dalla radice.
- `build.sh`: deve funzionare in qualsiasi cartella (niente percorsi fissi).
- `.gitignore` per file temporanei (app.html, y*.png, __pycache__).
- Script `prove.sh` che lancia le prove principali.
**Controllo di Alessandro:** anteprima Netlify della PR (se c'è) o, dopo l'unione, safehousezombie.netlify.app/sw.js con la nuova versione; l'app funziona come prima.

## Fase 2 — Mappa del codice (solo rapporto, nessuna modifica)
- Per ogni modulo: cosa fa, cosa avvolge, se è ancora usato.
- Per ogni catena di avvolgimenti: l'ordine reale e cosa aggiunge ogni strato.
- Elenco del codice morto e dei doppioni.
- Proposta della nuova struttura (Fase 4) e ordine dei lavori.
**Consegna:** `docs/MAPPA_CODICE.md` e un riassunto di 10 righe nella PR.
**Esito (9/11):** fatta. Proposta: dividere la Fase 3 in 3a (file fuori build, funzioni mai chiamate, strati scavalcati) e 3b (spostare ciò che serve del vecchio gioco, poi toglierlo). Vedi §7 della mappa.

## Fase 3 — Via il vecchio gioco a carte/notti
**3b divisa a sua volta (9/11):** **3b-1** la scheda Orda disegna direttamente i suoi 6 riquadri (`p63_orda.js`) e non costruisce più il vecchio gioco per poi nasconderlo; **3b-2** toglie il codice del vecchio gioco rimasto senza uso (catena `splitHub`, p4b, p5*, gli strati di p20 sul vecchio quartiere) e le prove che lo provavano.
**Divisa in due (decisione 9/11):** **3a** toglie solo il codice sicuramente morto (file fuori build, funzioni mai chiamate, versioni vecchie già sostituite: vedi `docs/MAPPA_CODICE.md` §2 e §4); **3b** sposta ciò che serve ancora del vecchio gioco (§5 della mappa) e poi toglie il resto.
- Togli battaglia a carte, campagna, arena, sfide, vecchi presidi locali, "Difendi tu", monete, attrezzi, perk, quartieri finti.
- Tieni (spostandoli nei moduli giusti): disegno zombie (zArt), suoni (sfx), ruota e gratta e vinci, premio del giorno, missioni del giorno se usate.
- renderHub di base sostituita da una pagina Orda pulita (fronte, orda del mondo, alleati, premi, missioni).
**Controllo:** Orda, ruota, gratta e vinci, premio del giorno, missioni funzionano; l'app è più leggera.

## Fase 4 — Una funzione per ogni cosa (niente più strati)
Riscrivi per aree, ognuna con le sue funzioni definite UNA volta:
- `casa/` pagina della casa (disegno, fortificazioni, simulatore, abitazione, diario, legenda) e La mia casa.
- `mappa/` liveMap unica (giorno/notte col tramonto, 3D, sponsor, attività, effetti, case del mondo, residenti).
- `orda/` fronte, orda del mondo, assedio a fumetto, scheda zombie, alleati per l'orda.
- `superstiti/` Piazza, privati, bacheca, alleati, rivali, classifica, profilo giocatore.
- `menu/` menu, controllo del gioco, versione, uscita, benvenuto inviti.
- `comune/` stato, cloud, account, Mattoni/premi, notifiche, formule condivise (thrCalc), testi.
Una sola funzione `go`, `openSheet`, `houseSheet`, `renderHome`, `liveMap`. Un unico orologio centrale per i timer.
**Ordine deciso (9/11):** 4a pagina della casa → 4b Orda → 4c Mappa → 4d Superstiti → 4e Menu → 4f Comune (orologio unico).
- **Nota di Alessandro (9/11):** nella pagina della casa compare prima la versione vecchia e poi quella nuova (strati sovrapposti): la pagina deve disegnarsi una volta sola, già nella forma finale.
- **Nota di Alessandro (9/11, sull'anteprima della Fase 2):** aprendo una casa compaiono subito i potenziamenti vecchi e dopo qualche secondo le fortificazioni nuove; dalla homepage il pulsante "🏠 La mia casa" a volte apre la vecchia pagina "La mia casa" con tutte le case; da Mappa/Orda la casa mia e la 2 si aprono bene, la 1 no. Cause in `docs/MAPPA_CODICE.md` §3.
**Controllo:** tutte le schermate uguali o più chiare; nessuna funzione persa (lista nella PR).

## Fase 5 — Chiarezza per chi usa l'app
- **Richiesta di Alessandro (4e):** dal menu ☰, dopo aver aperto una voce, poter tornare al menu (oggi si chiude e bisogna riaprirlo con ☰).
- Piano a passi: **5a** testi del vecchio gioco (monete, notti, battaglia, "Difendi tu") · **5b** una sola pagina "La mia casa" · **5c** tornare al menu ☰ dopo una voce · **5d** aggiornamento all'apertura · **5e** stessi nomi ovunque, guida e "Il tuo prossimo passo".
- **5a fatta:** Invita amici, servizi della mappa (farmacia…: ora "Vivibilità"), Ho cambiato casa, Oggi e luna piena, regali agli alleati (niente più monete tra i doni), premi dell'orda e delle missioni in 🧱, bottega e pagina Io senza monete, giro guidato senza il passo "Difendi tu", istruzioni sui regali.
- **5b fatta:** una sola strada per le case: "🏠 Le mie case" (elenco, ❤️ casa dove abiti in cima, poi le comprate) → pagina della casa; nella casa vera ci sono anche piano d'azione e valutazione. La vecchia pagina Casa resta solo per chi non ha l'account.
- **5c fatta:** "‹ Menu" nelle finestre aperte dal menu ☰ (e "‹ Torna al menu" nelle pagine), "‹ Le mie case" nella pagina di una casa aperta dall'elenco. Corretto anche il link d'invito: puntava all'indirizzo da cui si invitava (un'anteprima → versione vecchia, niente notifiche); ora è sempre il sito vero.
- **5e fatta:** stesso premio d'invito ovunque (🧱 150 + 💎 5, come dà il server), "Il tuo prossimo passo" (Scudo x/5 con il passo successivo; "Potenzia" solo se hai case comprate e apre la casa), "Difese mirate" → "Fortificazioni contro questi zombie", giro guidato da 6 a 9 passi (fronte, Superstiti, Le mie case; missioni descritte come sono oggi).
- **5d fatta:** alla prima apertura dopo un aggiornamento l'app mostrava la versione vecchia. Causa: l'iPhone riapre l'app dallo sfondo con la pagina vecchia in memoria; l'aggiornamento automatico partiva solo nei primi 20 s dall'avvio vero o senza finestre aperte (il premio del giorno lo bloccava). Ora, appena l'app torna in primo piano: "✨ Aggiorno l'app…" e ricarica.
- Ogni schermata risponde a: dove sono, cosa vedo, cosa posso fare ora.
- Una sola pagina per casa: togliere i doppioni in La mia casa.
- Testi brevi, stessi nomi ovunque (Mattoni, gemme, fortificazioni, livello, Punteggio Superstite).
- Guida/aiuto e "Il tuo prossimo passo" aggiornati alle funzioni vere.
- Coerenza grafica (pulsanti, schede, colori, icone).
**Controllo:** Alessandro e un tester nuovo provano senza spiegazioni.

## Fase 6 — Database in ordine
- Piano a passi: **6a** stato ricostruito (`supabase/schema.sql`), inventario (`docs/DATABASE.md`), controllo di sola lettura del database vero · **6b** prima migrazione: togliere le funzioni non usate e sistemare le differenze trovate · **6c** formule in un posto solo (SQL = app) · **6d** funzioni Edge con istruzioni.
- **6d:** funzioni Edge nel repo una per cartella (`supabase/functions/zsh-push`, `supabase/functions/zsh-api`, spostata da `supabase/zsh-api.ts`), istruzioni di pubblicazione e segreti in `supabase/functions/LEGGIMI.md`, controllo di sola lettura delle notifiche `supabase/controllo/002_notifiche.sql`. Risultato del 10/11/2026: orologio e zsh-push funzionano (144 chiamate/24 h, 0 fallite, 12 avvisi in 3 giorni); un solo telefono iscritto → chi non riceve notifiche non le ha attivate dall'app sulla schermata Home.
- **6c:** le % "di tenere" erano calcolate in 3 modi diversi (minaccia vera, "Perché"/fronte con una formula vecchia, pagina della casa) → nella prova la stessa casa dava 37% e 88%. Ora l'app usa ovunque la minaccia vera (`frChanceOf`). Nel server il bonus del condominio era nella % e nel Punteggio ma non nel risultato vero dell'orda né nella mappa degli assalti: migrazione `002_formule_uguali.sql`. Formule in `docs/FORMULE.md`, prova `docs/strumenti/prova_formule.js` (96 controlli; senza la 002 trova 20 differenze).
- **6b:** controllo del database vero (10/11/2026, `supabase/controllo/impronte_vere_20261110.json`): tabelle e colonne identiche; **mancavano 7 funzioni usate dall'app** (`world_gifts_in`, `world_gift_claim`, `world_loans`, `w_settle_loans`, `world_mine2` da mondo_v4; `world_house_log` da assedio; `world_inviter` da benvenuto) → regali e prestiti tra alleati non arrivavano, diario della casa solo sul telefono. Migrazione `001_funzioni_mancanti.sql` le rimette e toglie `w_attack`, `w_power`, `world_blocked`. Restano differenze innocue: nomi diversi delle regole di `profili_pubblici`/`poi_reports`/`hidden_pois` (stesse protezioni), 4 tabelle vecchie non usate (`houses`, `leaderboard`, `messages`, `sponsors_vecchia_…`), `rls_auto_enable` (di Supabase). L'SQL Editor toglie le righe di commento dalle funzioni: il controllo le ignora.
- **6a:** i 30 file eseguiti in ordine su un Postgres di prova girano senza errori: 42 tabelle, 124 funzioni (3 non usate: `w_attack`, `w_power`, `world_blocked`), 41 regole, 11 trigger, 1 lavoro programmato.
- `supabase/schema.sql`: lo stato attuale completo (tabelle, funzioni, permessi) ricostruito dai 30 file.
- `supabase/migrazioni/`: da ora ogni cambio è un file numerato.
- Elenco delle funzioni SQL non più usate dall'app e blocco per toglierle.
- Formule (attacco, difesa, fortificazioni, punteggio) documentate in un posto e identiche tra SQL e app.
- Funzione Edge `zsh-push` nel repo con istruzioni di pubblicazione.
**Controllo:** Alessandro esegue i blocchi indicati; l'app funziona come prima.

## Fase 7 — Velocità e peso
- Piano a passi: **7a** Radio Operatore rifatta + orologio fermo in sfondo · **7b** forme degli edifici salvate su Supabase per tutti (casa 1 generica, case lente) · **7c** peso e apertura (caricare a pezzi, `t_perf.py` prima/dopo).
- **7c:** misure (`t_perf.py`, processore ×4 più lento, caratteri di Google lenti 1,5 s): app 1.012 KB → 854 KB, scaricata dal telefono 319 KB → 277 KB (compressione con esbuild in `build.sh`/`minifica.js`, 418 regole di stile mai usate tolte con `docs/strumenti/css_morto.js`; nessun pixel diverso su 12 schermate). Prima schermata 1,7 s → 0,3 s: i caratteri di Google non bloccano più il disegno. Service worker: se la rete tarda più di 3 s o il sito è in errore apre la copia salvata (rete lentissima: 8,1 s → 3,1 s). Il calcolo all'avvio era già piccolo (~60 ms): la lentezza vera veniva dalla rete. Obiettivo "sotto 700 KB" non raggiunto senza caricare a pezzi (lavoro grande, rimandato: conta quello che si scarica, già 277 KB).
- **7b:** forme e tipi degli edifici salvati su Supabase (`world_shapes`, migrazione 003): ordine memoria → telefono → server (max 2,5 s) → OpenStreetMap; la prima risposta di OpenStreetMap viene salvata per tutti; "non c'è un edificio" vale 3 giorni. Prova `t_forme.py` (in `prove.sh`). Se la casa 1 resta generica anche dopo: in OpenStreetMap non c'è un edificio entro 60 m dal punto (serve la posizione per verificarlo).
- **7a fatta:** Radio Operatore a misura di schermo (prima casella e domande finivano sotto la barra in basso, "Aiuto" sopra "Invia"); risposte automatiche aggiornate al gioco di oggi (servono finché manca `ANTHROPIC_API_KEY` su Supabase: l'IA non è mai stata attiva, decisione sul pagamento rimandata); istruzioni per l'IA aggiornate; orologio unico fermo con l'app in sfondo.
- Con l'orologio unico (4f-2) si può, in un posto solo, fermare o rallentare i compiti periodici quando l'app è in background (oggi solo alcuni lo fanno da sé).
- Obiettivo: app pubblicata sotto 700 KB, prima schermata in meno di 2 s sul telefono.
- Caricare a pezzi le parti pesanti (fumetto, disegni, classifica, piazza).
- Animazioni leggere (transform/opacity), niente lavoro con l'app in background.
- Prova di prestazioni (`t_perf.py`) confrontata prima/dopo nella PR.
- **Nota di Alessandro (9/11):** l'app è lenta all'apertura.
- **Nota di Alessandro (9/11, anteprima Fase 3a):** la **casa 1** resta sempre generica (disegno e potenziamenti; i potenziamenti si sistemano dopo qualche secondo, il disegno no). Probabile causa: in OpenStreetMap non c'è un edificio entro 60 m dal punto salvato, o la risposta di Overpass non arriva. Da verificare con paese/via e posizione del segnaposto.
- **Controllo sul telefono dopo la Fase 1 (9/11):** la casa 2 resta stilizzata (disegno generico), la casa 3 impiega molto ad apparire: stessa causa (forma da Overpass).
- **Nota di Alessandro (9/11):** a volte la casa è il disegno generico (mattoni, garage, auto) invece dell'edificio vero: la forma arriva da Overpass (lento) ed è salvata solo nella memoria del browser. Salvare la forma dell'edificio **una volta sul server (Supabase) per tutti**, e usare Overpass solo se manca (servirà un blocco SQL in `supabase/migrazioni/`).

## Fase 8 — Prove automatiche su GitHub
- GitHub Actions: a ogni pull request build + prove principali; risultato visibile nella PR.
- **8 fatta:** `.github/workflows/prove.yml`, due lavori a ogni pull request verso main e a ogni modifica di main: **App** (`prove.sh` + t_case, t_map, t_menu, t_reale; controllo che `dist/` nel commit sia ricostruita dai sorgenti; schermate allegate se qualcosa fallisce) e **Database** (file SQL e migrazioni sul Postgres di prova senza errori, `impronte_attese.txt` aggiornato, `prova_formule.js` → FORMULE UGUALI).

## Fase 9 — Funzioni nuove già decise
- Ordine deciso da Alessandro (11/11): **9-0** ricerca di un luogo in tutto il mondo sulla mappa · **9a** pannello del negozio e primi sponsor · **9b** presidi veri condivisi · poi considerazioni su come "confezionare il prodotto" prima degli store.
- **9b:** presidi veri condivisi. Luoghi pubblici veri da OpenStreetMap (parchi, piazze, stazioni, scuole, biblioteche, municipi, chiese…), uguali per tutti (`world_presidi`, migrazione 006). Chi ha una casa entro 1 km ne occupa uno libero (max 3). Ogni orda (9:00 e 21:00) attacca anche i presidi: attacco 50–99, difesa 55 + 12 per guardia (max 5: chi lo tiene e i suoi alleati/coinquilini, "🛡️ Fai la guardia"); se cade torna libero. Finché è tenuto dà **+3 di difesa a tutte le case entro 500 m** (anche dei vicini, max +6), dentro la difesa vera del server (`w_pres_bonus`). App: pulsante "🚩 Presidi" e segnaposto sulla mappa, scheda con Occupa / Fai la guardia / Lascia, riga "🚩 Presidi" nel "Perché" (p69_presidi.js). I luoghi li manda l'app la prima volta che qualcuno guarda la mappa vicino a una sua casa. Prova `t_presidi.py`; formule con i presidi in `prova_formule.js`.
- **9a-2 (pronta, spenta):** pagamento degli sponsor con Stripe. Funzione Edge `zsh-pay` (pagina di pagamento Stripe per un pacchetto del listino; conferma di Stripe con firma verificata → `sponsor_pagato`: pacchetto, scadenza +12 mesi, in evidenza; abbonamento registrato), migrazione 005 (listino `sponsor_prezzi`, scadenze ogni notte), riquadro "💳 Pacchetti e rinnovo" nel pannello del negozio. Si accende quando Alessandro avrà partita IVA e account Stripe: istruzioni in `supabase/functions/LEGGIMI.md`.
- **9a-1:** sponsor che si iscrivono da soli. App: "Diventa sponsor" su un'attività della mappa o "Iscrivi la tua attività" in Sponsor e partner → modulo (`sponsorJoin`, p14) → `sponsor_request` (in attesa). Admin: richieste in cima con Approva/Rifiuta, per ogni sponsor 🚫 Oscurato / Normale / ⭐ In evidenza (`admin_sponsor_set`). Negozio: stato e scadenza, scheda (contatti, sito, Google, social, orari, descrizione), offerta, preventivi, statistiche con i contatti toccati. Scheda dello sponsor nell'app: Google, sito, social, TikTok, orari; ogni tocco conta (`sponsor_events` clic_…). In evidenza: in cima agli elenchi e segnaposto più grande. Sicurezza: il negoziante non può più cambiare stato, visibilità, pacchetto e scadenza (trigger `sponsors_guard`). Migrazione 004. Prova `t_sponsor.py`. Prossimo: **9a-2** pagamento online (Stripe).
- **9-0:** pulsante **🔎 Cerca un luogo** sulla mappa (`cercaLuogo` in p65): ricerca in tutto il mondo (Nominatim, prima era solo Italia ed era nascosta nel menu ⋯), la mappa ci vola sopra; ultime 5 ricerche e "Torna a casa mia". Correzione (11/11, Londra dava errore): se Nominatim non risponde si usa Photon (stessi dati OpenStreetMap); se falliscono entrambi il messaggio dice il motivo. Correzione 2 (11/11, foto da Londra): errore "LngLatLike argument must be specified" in `lmLabels` (nomi delle vie): in alcune città le mappe hanno punti o forme nel livello dei nomi; ora si saltano e un errore lì non ferma più la mappa. Correzione 3: lontano da casa (oltre 3 km) attività e servizi pubblici della mappa si accendono da soli (`mfApply`, p25); vicino a casa vale il filtro "Servizi". Comprare lontano funzionava già lato server (prezzo = 200 + 10 ogni 50 km da casa, +10% per casa posseduta, max 9.000).
- Pannello del negozio e primi sponsor veri.
- Pubblicazione negli store (Google Play, poi App Store).

## Fase 10 — Realtà aumentata "Lente ZombieSafeHouse"
**10A — nella PWA (fattibile ora, su iPhone e Android):** ✅ fatta (p70_lente.js, "📷 Lente" nella Mappa e nel menu ☰; prova `t_lente.py`). Zombie con le emoji a fumetto; le etichette delle case usano gli stessi dati della mappa (`world_view`: nome solo se il server lo manda). **10A-2** (dalle prove di Alessandro): filtro più fumetto (colori a tinte piatte, contorni doppi, retino più grande, cornice e scritte GRRR!), casa tua sempre visibile ("📍 Sei qui" se sei entro 40 m), pannello "Potenzia" dentro la Lente (stesso simulatore della pagina della casa: fortificazioni, livello, Prepara, Consigliami, Compra). **10A-3**: mirino al centro che riconosce l'edificio inquadrato (forme da OpenStreetMap, raggio dalla tua posizione nella direzione della bussola): tipo, piani, m², indirizzo, stato (libero / abitato / tuo), livello, distanza; toccandolo (o toccando l'edificio sullo schermo) si apre la scheda del mondo **sopra la Lente** per comprarla. GPS più stabile (misure peggiori ignorate, media pesata con la precisione, ±m mostrati) e "Sei qui" su una sola casa (la casa vera se il GPS non distingue). Filtro con i colori dell'app (notte viola, carta, giallo, rosso, verde). Servizi e attività vere come etichette (carabinieri, vigili del fuoco, farmacie, municipio, negozi, bar…), con scheda dentro la Lente e "Portami lì". **10A-4** (foto di Alessandro, 11/11: puntando casa sua il mirino non mostrava niente): il GPS lo metteva "dentro" la casa e la Lente scartava l'edificio in cui sei → ora lo riconosce; forme delle case anche da quelle già in memoria (subito, senza aspettare OpenStreetMap); suggerimento nel mirino quando non c'è niente; le mie case fuori inquadratura come frecce ai bordi (◀ 25 m · girati); in alto quante case riconosce.
- Fotocamera a schermo intero (getUserMedia) con **filtro fumetto in tempo reale** (shader WebGL: contorni neri spessi, colori a tinte piatte, retino a puntini, palette ZombieSafeHouse): tutto quello che inquadri diventa fumetto.
- **Etichette in realtà aumentata con GPS + bussola** (DeviceOrientation, con permesso iOS): sopra gli edifici inquadrati le tue case, quelle degli alleati, gli sponsor, i presidi; per i superstiti che hanno scelto "Tutti" nome, livello e Punteggio Superstite; per le case degli altri solo "🏠 Casa abitata". Precisione: GPS 5–20 m, bussola 10–20° → etichette "fluttuanti", non incollate al muro.
- Zombie a fumetto che camminano nell'inquadratura all'ora dell'orda.
- Privacy: nessuna informazione su chi abita in una casa se non ha scelto "Tutti"; niente foto salvate o inviate; tutto elaborato sul telefono.
**10B — nell'app degli store:**
- ARKit / ARCore con ancore geospaziali (la Geospatial API di ARCore funziona anche su iPhone): case a fumetto 3D allineate agli edifici veri, fortificazioni sopra la casa reale inquadrata, zombie che escono dagli angoli delle strade.

---

### Dopo la Fase 10A (11/11)
- Menu ☰: la versione usciva "v—" e spariva "🩺 Controlla il mio gioco" (il menu si ridisegna e cancellava le aggiunte): ora sono dentro il menu. Tolte le monete rimaste nel menu.
- Inviti: chi installa l'app prima di creare l'account (o la apre da WhatsApp) perdeva il collegamento con chi l'ha invitato (iPhone: memoria separata). Ora "🤝 Ti ha invitato qualcuno? Collegati" (finestra Invita e Controlla il mio gioco): cerca il nome e collega, diventate subito alleati.
- Mappa dell'app: elenco delle funzioni di ogni pagina; anche in PDF.
- **Installazione e notifiche su Android** (12/11: coinquilino e amico non vedevano l'app nelle Impostazioni e non potevano attivare le notifiche): "📲 Installa l'app" con l'installazione vera di Chrome o i passi giusti per ogni browser; messaggi delle notifiche giusti per Android e per chi apre il link dentro WhatsApp.
- **Mezzi, distanza e assalti** (richiesta 11/11, migrazione 009): il mezzo (a piedi, bici, moto, auto, fuoristrada; dalla valutazione o comprato in Bottega) decide portata, tempo di viaggio, valore dei rinforzi e forza delle orde; orde dei rivali solo entro 20 km, più forti col livello e il mezzo di chi attacca, più deboli contro barricate, recinto e fossato; tetti −30 orde / −35 malus / +24 rinforzi.
- **🤝 Insieme** (richiesta 11/11): cooperazione visiva tra coinquilini (persone con ✅/⏳, barra della difesa che vi date, Prepara e Avvisa) e condominio (palazzo disegnato con una finestra per famiglia accesa se pronta, difese comuni sul tetto). Migrazione 008 (`world_house_info` dice chi è pronto).
- **Notifiche della piazza** (richiesta 11/11): migrazione 007 + funzione Edge `zsh-push` aggiornata: al massimo un avviso ogni 30 minuti con l'ultimo messaggio della piazza della tua zona (o anche del Mondo), scelta in 🔔 Notifiche delle orde; toccando l'avviso si apre la Piazza.
- **Il telefono dell'amico** (Android, foto 11/11): l'app non si collegava al server ("Cannot read properties of null (reading 'rpc')": 0 Mattoni, casa "non ancora nel mondo"). La libreria di Supabase arrivava solo da jsdelivr, irraggiungibile da quella rete: ora è nel nostro sito, con due riserve e nuovo tentativo quando torna la rete; "Controlla il mio gioco" dice se il server è collegato. Corretto anche l'errore vZona (analisi della zona finita dopo aver cambiato pagina) e tolti i messaggi "Esegui il file ….sql su Supabase".

## Ordine di lavoro (aggiornato 02/12/2026)
1. **SET-01 — Correzioni prioritarie** (migrazione 071): ha la precedenza su tutto il resto. Esplorazione (resta istantanea, solo energia), ⚔️ Entra nelle case infestate senza comprare (BUG-001), controllo del bersaglio del guardiano (BUG-002), appartamento che resta lo stesso dall'esplorazione all'acquisto (BUG-004), 🎒 Raccogli da Missioni e spedizioni in corso sempre visibili (BUG-013), condominio che resta condominio con la tua unità dentro (BUG-014), 🥫 → 🔋 senza tetto giornaliero. Dopo la PR ci si ferma per la revisione indipendente.
2. **💬 Messaggi 2.0** (migrazione 072, richiesta di Alessandro del 02/12): chat affidabile, rubrica, gruppi, profilo con foto; corregge anche la privacy della bacheca (R4 del registro SET-01).
3. **SET-02 — punto 18, prima parte** (approvato dai soci, documento 08/12): **SET-02a** progressione del superstite (migrazione 073), poi **SET-02b** specializzazioni, salute, cure, letti e migrazione dei compagni, poi **SET-02c** esplorazioni individuali e nuova Radio; una fase alla volta, con revisione fra l'una e l'altra. Decisioni di Alessandro (08/12): Mercante che non peggiora (10% al livello 5, 5% al 20), tetto del raggio 30 km + Esploratore e bonus bottino dopo il tetto, Combattente nel rischio delle spedizioni fermo al 9, gemme dei gradi solo fino al 50, compagni a forza fissa 5, Radio senza periodo di passaggio (al lancio si riparte da zero), cibo ×3 con avviso. Note per il futuro (non da fare ora): tempi e consumi dei trasferimenti, disponibilità del superstite principale fra attacco/difesa/esplorazione, Esploratori al 50% di salute, limiti geografici delle case, spiegazione delle abilità e dell'irreversibilità, tutorial, bilanciamento del cibo, condizioni di morte, nuovi attacchi, spionaggio, rapporti esplorativi, comunità del 17.2.
4. Poi la roadmap riprende da dove era, senza togliere niente di quanto pianificato: **87b** superstite e mezzi in viaggio disegnati sulla mappa unica; le funzioni future (comunità, specializzazioni, diplomazia, spionaggio, bilanciamento) solo dopo approvazione.

## Stato
| Fase | Stato | PR | Note |
|---|---|---|---|
| 1 | fatta | #1, #2 | sorgenti alla radice, netlify.toml → dist/ (con controllo che dist/ sia completa), build.sh e prove senza percorsi fissi, prove.sh |
| 2 | fatta | #3 | docs/MAPPA_CODICE.md, strumenti in docs/strumenti/ |
| 3 | fatta: 3a (#4), 3b-1 (#5), 3b-2 (#6), 3c (#7), 3d (#8) | #4–#8 | app pubblicata da 1.336 KB a 1.037 KB (−22 %): 3a codice morto; 3b-1 Orda pulita (p63); 3b-2 tolti 7 moduli del vecchio gioco, p5_game da 145 a 15 KB, circa 30 strati che li avvolgevano e 34 funzioni rimaste orfane. 3c: "Come si gioca" e istruzioni riscritte per il gioco di oggi. Restano p4b e p5j_giorno (Fase 4) |
| 4 | fatta: 4a–4f-2 (#9–#18) | #9–#18 | 4f-2: un solo timer di sistema al posto di 28 (p1z_orologio.js, zEvery), tolto un contatore sponsor doppio. 4f-1: navigazione go (base + 8 strati), accesso, salvataggi, finestre e analisi della zona definiti una volta in p68. 4e: menu ☰ (zmDo base + 5 strati), barre e istruzioni (manualHTML base + 5) definiti una volta in p67; tolto il vecchio menu a tendina di p10. 4d: socPaint (base + 10 strati) e altre 11 funzioni dei Superstiti definite una volta in p66. 4c: liveMap (base + 9 strati) e altre 6 funzioni della mappa definite una volta in p65. 4b: 14 funzioni dell'Orda definite una volta in p63 (prima base + 1–3 strati), tolte le catene morte del vecchio hub. 4a: houseSheet unica in p64_casa.js, la pagina compare una volta sola già completa; "La mia casa" dalla homepage aspetta i dati invece di aprire la pagina vecchia |
| 5 | fatta: 5a–5e (#19–#23) | #19–#23 | 5e: premio inviti uguale ovunque, prossimo passo e giro guidato aggiornati. 5d: "Aggiorno l'app…" e ricarica anche quando l'app torna dallo sfondo. 5c: pulsanti ‹ Menu e ‹ Le mie case, link d'invito al sito vero. 5b: elenco Le mie case, piano e valutazione nella pagina della casa vera. 5a: via monete, notti, battaglia e "Difendi tu" dai testi ancora visibili; premi mostrati in 🧱 |
| 6 | fatta: 6a–6d (#24–#26; migrazioni 001 e 002 eseguite) | #24–#26 | 6d: funzioni Edge con istruzioni, controllo notifiche. 6c: una sola % di tenere, migrazione 002, docs/FORMULE.md. 6b: migrazione 001 (7 funzioni mancanti, 3 tolte). 6a: schema.sql ricostruito, inventario, controllo di sola lettura |
| 7 | fatta: 7a–7c (#27–#29; migrazione 003 eseguita) | #27–#29 | 7c: compressione, stile pulito, caratteri non bloccanti, copia salvata se la rete tarda |
| 8 | fatta | #30 | .github/workflows/prove.yml: App + Database |
| 9 | 9-0, 9a-1, 9a-2, 9b fatte (#31–#37; Stripe pronto ma spento) | #31–#37 | 9c store: le considerazioni si riprendono a prodotto finito (decisione di Alessandro 11/11) |
| 10 | 10A fatta (#38) | #38 | mappa dell'app pronta (`docs/strumenti/mappa_app.py`): ora modifiche pagina per pagina chieste da Alessandro; 10B dopo gli store |
| 11–16 | fatte (#39–#57; migrazioni 007–013) | #39–#57 | notifiche, coop, mezzi, invito, Trova, risorse, alleati sulla mappa, Mondo, Capitano Kilo, condominio, Trova sulla mappa (dettagli in CLAUDE.md) |
| 17 | fatta (#58–#60; migrazioni 014–016) | #58, #59 | Territorio: presenza settimanale a casa, case comprate e presidi assaltabili e conquistabili, saccheggio delle case vere incustodite, ⛽ carburante per i viaggi, 🪵 assi, scorte e case in basso nel Mondo. 17b: superstite sempre vicino a casa sua, case segnate sulla mappa, scorte in alto. 17c: guida "Cosa fare", presidi entro 5 km che rendono il doppio, amministratore del condominio, niente doppioni sulla mappa. 17d: elenco presidi subito, dettagli della difesa. 17e: fortificazioni fisse dei presidi (migrazione 017), messaggi da ovunque. 18: alleanze a gruppi con voto, chat e classifica (migrazione 018). 18b: più alleanze, una per zona (migrazione 019) |
| 18–19 | fatte (#61–#63; migrazioni 017–019) | #61–#63 | presidi più veloci e con dettagli, 🧱 mura e 🗼 torretta, 💬 messaggi da ovunque, 🛡️ alleanze a gruppi con voto, chat e classifica, più alleanze una per zona |
| 20 | fatta (#64; migrazione 020) | #64 | 🎖️ Il superstite che cresce: grado ed esperienza, abilità, ⚡ energia, 📅 serie di 7 giorni, 🎒 spedizioni nei posti veri, 🛠️ attrezzi; 📣 condivisione sui social con immagine e premio per chi entra dal link. Dopo: 🔫 caccia agli zombie nella Lente |
| 21 | fatta (#65) | #65 | superstite più chiaro: è il giocatore (tondo "Tu" sulla mappa, aspetto per grado Recluta → Leggenda, spiegazione in 3 passi, riquadro ADESSO, cammina sulla mappa verso la spedizione); condomini: casa non registrata → "Registra la mia casa" |
| 22 | fatta (#66; migrazione 021) | #66 | 🔫 caccia agli zombie nella Lente; spedizioni con raggio da 3 km (+1 per grado, max 30) e ⭐ sponsor come mete, posti mostrati subito; condomini: edificio riconosciuto dal bordo, registrazione automatica, guida, scheda e notifica a chi non ha la casa nel mondo |
| 23 | fatta (#67; migrazione 022) | #67 | 👉 una mossa alla volta (carta ADESSO), ⚡ eventi dal vivo, 🏆 sfida del quartiere, 🏢 scelta del condominio |
| 24 | fatta (#68; migrazione 023) | #68 | 🎮 Difendi la casa: minigioco da 45 s sempre disponibile, premi in scorte ed esperienza; 🛒 Bottega con ⚡ energia, 💣 bombe, 🛡️ scudi |
| 25 | fatta (#69) | #69 | 📬 Richieste in un posto solo (accetta/rifiuta alleanze, inviti, coinquilini); energia 🔋 spiegata, eventi 🚨 |
| 26 | fatta (#70; migrazione 024) | #70 | 🧟 Assedio a livelli al posto di Difendi la casa: strada dei livelli, difese da piazzare, stelle, potenziamenti |
| 27 | fatta (#71; nessun SQL) | #71 | 📱 schermata semplice con 4 tasti in basso (Mondo, Gioca, Io, Amici): stesse funzioni, meno pulsanti sullo schermo |
| 28 | fatta (#72; migrazione 025) | #72 | 🧟 zombie nel mondo vero nella Lente (stile Pokémon GO), 📦 casse, 📖 Zombipedia, lotta con punti deboli e schivate; dopo: difesa in realtà aumentata e boss |
| 29 | fatta (#73; migrazione 026) | #73 | 🛡️ difesa della casa nella Lente (torrette nelle direzioni vere, 3 ondate) e 👹 boss della settimana per zona, più forte insieme agli alleati |
| 30 | fatta (#74; migrazione 027) | #74 | 🌍 il mondo vero spiegato: posti veri di persona gratis con la Lente o col superstite a pagamento, "hai protetto un vicino", notifiche "apri la Lente", pacchi da lontano per gli alleati, Gioca a sezioni |
| 31 | fatta (#75; nessun SQL) | #75 | 🎯 mira e spara nella Lente (un tasto solo), 📷 tasto Lente sulla mappa con zombie e casse entro 80 m, riquadro ADESSO che si abbassa |
| 32 | fatta (#76; nessun SQL) | #76 | 🎁 posti veri sulla mappa col premio, nella Lente "🎁 PRENDI" gratis di persona, dal divano col superstite a pagamento; mappa più pulita |
| 33 | fatta (#77; nessun SQL) | #77 | 🗺️ Mondo = solo la mappa con i tasti (🏠 case, 3D, Presidi, Alleati, Cerca, Lente); 🧑 Io = superstite e la tua orda; premi riscattati in automatico |
| 34 | fatta (#78; nessun SQL) | #78 | 🧟 il fronte sulla mappa del Mondo (strade per pendenza, zombie che camminano), riquadri in basso a sinistra, zombie dell’orda nella Zombipedia |
| 35 | fatta (migrazione 028) | #79 | ⚔️ attacchi tra superstiti: regole e motore unico, attacco singolo con viaggio, notifica, risoluzione anche offline, bottino, danni, storico; Combattente fino a +45% |
| 36 | fatta (migrazione 029) | #80 | 🛡️ rinforzi che arrivano in tempo e richiesta all'alleanza durante l'avvicinamento |
| 37 | fatta (migrazione 030) | #81 | 🛡️ attacchi d'alleanza (raduno, partecipanti, bottino diviso per contributo) |
| 38 | fatta (migrazione 031) | #82 | 🏚️ integrità delle case comprate (0–100), caduta, 48 ore per riparare, conquista o recupero |
| 39 | in revisione (migrazione 032) | — | 🧟 orde sul motore unico: stesse perdite (10/20/30%), danni e integrità, avvisi a 60 e 15 minuti |
| 40–47 | fatte (migrazioni 033–038) | #84–#91 | casse dal divano, @nomi, mezzi e cantieri, stato delle case, casa di partenza, eventi vari e boss, creator e notifiche all'azione |
| 48 | fatta | #92 | 📬 Bacheca e Per te toccabili (la beta per i tester è pronta in `docs/beta/`, da attivare dopo) |
| 49 | fatta (migrazione 040) | #93 | 🛡️ danni alle singole difese secondo gli zombie dell'orda, % collegata, 🔧 restauro prima del potenziamento |
| 50 | fatta (migrazione 041) | #94 | 🚗 mezzi del superstite: furgone, energia a piedi/bici, ⛽ a motore, bottino per capienza, 🥫 → 🔋, casa di partenza per le spedizioni |
| 51 | fatta (migrazione 042) | #96 | 💎 gemme sul server, registro, cambio in risorse, completa subito, gemme ai gradi, cibo senza ricariche (piano v2 in docs/piano/GIOCO_V2.md) |
| 52 | fatta (migrazioni 043–044) | #97 | 🧑 superstite: creazione (nome e aspetto), statistiche, sviluppi a tempo per fasce (statistiche, abilità, attrezzi), 💎 completa subito; usura delle difese anche quando la casa tiene |
| 53a | fatta (migrazione 045) | #98 | 🔔 notifiche sempre attive: l’app si riscrive da sola se l’iscrizione scade |
| 53 | fatta (migrazione 046) | #99 | 🧟 arena: zombie di persona (80 m + GPS) o col superstite (viaggio, notifica, 💎 solo sul viaggio), difficoltà, arena orizzontale con colpo, parata, schivata, speciale |
| 54 | fatta (migrazione 047) | #100 | 🧭 5 tasti (Mappa · Lente · Superstite · Casa · Amici), ⏳ missioni in corso con 💎 per finire subito, scudo e dispetti con le gemme del server |
| 55 | fatta (migrazione 048) | #101 | 🎮 Gioco: mappa stile Pokémon col superstite che cammina per le strade; arena a round, combo, SUPER, furia; arena non più tagliata; niente notifica doppia con le 💎 |
| 56 | fatta | #102 | 🎮 Gioco sulla mappa vera in stile Pokémon, 🏠 Case, arena con telecamera
| 57 | fatta #103 (migrazione 049) | — | 🧭 guidi tu il superstite sulla mappa del Gioco (tocco, strade, server che controlla velocità e raggio), mappa toccabile, arena in orizzontale |
| 58 | fatta #104 (nessun SQL) | — | 🕹️ croce direzionale sulla mappa del Gioco; arena: salto, abbassati, colpi alti/bassi, TRIPLA e calcio rotante, a terra e rialzo, suoni sintetizzati, POW, ogni tipo di zombie con aspetto e mosse sue |
| 59 | fatta #105 (migrazione 050) | — | 🔗 Mondo e Gioco insieme: zombie battuti entro 1 km da casa → +2 difesa per l'orda (max +10), arena vicino a casa con bonus delle fortificazioni, presidi e case degli alleati sulla mappa del Gioco; mappa stile GTA anni '90 con i colori del gioco, il superstite va da solo per le strade col suo mezzo (visto dall'alto), arena in orizzontale con i lottatori interi |
| 60 | fatta #106 (nessun SQL) | — | mappa del Gioco in 3D con nomi delle vie, in viaggio si muove il mezzo, un solo tasto per mandare il superstite, percorsi sempre per le strade, arena in orizzontale misurata sullo schermo vero |
| 61 | fatta #107 (nessun SQL) | — | percorsi che seguono davvero le strade (pezzi di strada uniti), mappa 3D più dettagliata (negozi e posti coi nomi, numeri civici, ferrovie, palazzi per altezza), arena senza zoom del doppio tocco |
| 62 | fatta #108 (migrazione 051) | — | round da 90 s con le combo a schermo ed effetti nuovi; mappa più bella (palazzi colorati con tetti, mezzi grandi e dettagliati, visuale vicina che segue il viaggio) |
| 63 | fatta #109 (nessun SQL) | — | 🏙️ mappa del Gioco in 3D: mezzi, superstite, zombie e casse come modelli 3D che si muovono, palazzi con le finestre accese di sera (il Mondo non cambia) |
| 64 | fatta #109 (nessun SQL) | — | ⌨️ arena: sequenze di tasti per difendersi dagli attacchi speciali degli zombie e per la super combo |
| 65 | fatta #110 (nessun SQL) | — | 🏙️ Mondo con il tasto 3D curato come il Gioco (finestre, tetti, posti, civici) e arena con più effetti (pioggia, lampi, stelle d'urto, scie, fuoco del SUPER, macchie, bordo rosso) |
| 66 | fatta #111 (migrazione 052) | — | 💎 il Gioco fa guadagnare gemme (max 10 al giorno) e 🎖️ piastrine per la pista della settimana con premi per il Mondo |
| 67 | fatta #112 (migrazione 053) | — | 📷 Lente senza mirino sulle case e senza acquisti; 🔄 Cambio libero in Bottega (da 💎/🥫/🪵/⛽/🧱, quantità scelta dal giocatore) |
| 68 | fatta #113 (migrazione 054) | — | 📷 Lente senza mirino, 📸 foto da condividere, 🚨 eventi del quartiere intorno a dove sei (anche lontano da casa) da fare di persona senza energia |
| 69 | fatta #114 (nessun SQL) | — | 🎥 Gioco: vista da dietro al mezzo tra i palazzi veri, navigatore con le svolte e mappa piccola |
| 70 | fatta #115 (migrazione 055) | — | 🏰 fortificazioni visibili sulle case in 3D (Gioco, vista da vicino, Mondo col 3D): tue e alleati con livello e danni, rivali senza livello; ☣️ scenario apocalittico nel Gioco e vista da vicino corretta (niente tetti chiari e scritte, percorso sulla strada, foschia e cenere) |
| 71 | in sospeso (nessun SQL; tolta dal ramo con un revert, si rimette annullando il revert) | — | ☣️ scenario apocalittico anche sulla mappa del Mondo (dall'alto e in 3D): auto bruciate, macerie, barricate, barili in fiamme, zombie di scena, cenere |
| 72 | fatta #116 (migrazione 056) | — | 🧟 guardiani da battere nel picchiaduro per comprare case e occupare presidi; ⚔️ attacchi: alleati solo quelli veri, scudo 3 giorni, casa custodita attaccabile (+30% difesa); 🔄 mattoni senza tetto nel Cambio |
| 73 | fatta #117–#119 (migrazioni 057, 058) | — | 🏴 case comprate conquistate subito vincendo un attacco (casa vera mai), bottino d'alleanza diviso per forza portata; 🤝 alleati solo veri ovunque; 💔 Rompi l'alleanza (058: anche tra coinquilini/vicini) |
| 74 | fatta #119 (migrazioni 058, 059) | — | 🏢 condominio insieme: chi vive nello stesso palazzo è alleato per forza (niente rotture, rotture tolte); appartamenti comprabili anche nei palazzi abitati o già comprati (max 12); 74b: nella valutazione "Appartamento in condominio" + scala e interno, salvati da soli nel mondo |
| 75 | fatta #120 (nessun SQL) | — | 🧹 pulizia: tutte le 114 prove lanciate, tolte 7 prove di pagine che non esistono più, sistemate 4 prove; tolte funzioni e stile non usati e i resti del 😈 Rompi del condominio; mappa dell'app rifatta (51 schermate, barra a 5 tasti, Gioco, Superstite, Gemme) |
| 76 | fatta #121 (migrazione 060) | — | 🐞 raccoglitore degli errori dei telefoni veri (al posto di Sentry): tabella `world_errori`, riquadro in admin.html con "Copia per Claude" |
| 77 | fatta #122 (migrazione 061) | — | correzioni: "Le mie case" e "Home page", vendita aggiornata ovunque, Assedio con conferma, punti abilità scalati subito, l'orda non toglie provviste |
| 78 | fatta #123 (nessun SQL) | — | ‹ Indietro tra le schede e dopo Gioco/Assedio/Lente, pulsanti in attesa senza doppi invii, zombie dal GPS con avviso "Apri la Lente", notifiche raggruppate |
| 79 | fatta #124 (migrazione 062) | — | 🏢 condominio a griglia (appartamenti da 100 m², 3 piani se non si sa), vicini non più alleati per forza e attaccabili, difese comuni solo disegnate |
| 79b | ✅ (migrazione 063) | — | griglia sempre visibile: condominio riconosciuto anche dalla mappa (appartamenti o 4+ piani) e griglia anche sui palazzi liberi |
| 79c | ✅ (migrazione 064) | — | condomini dei paesi (2–3 piani, pianta ≥ 200 m²), "🏢 È un condominio?" e griglia anche nella casa abitata da un altro |
| 79d | ✅ | — | notifiche: etichetta unica e `renotify` (prima la nuova sostituiva la vecchia in silenzio); controllo dei condomini `003_condomini.sql` |
| 80 | ✅ (migrazione 065) | — | 🧑‍🤝‍🧑 squadra di compagni: superstiti salvati, letti, cibo, difesa, attacco, feriti |
| 81 | ✅ (migrazione 066) | — | ❤️ cuori, 🏃 fuga a pagamento, 🩹 zombie feriti, sequenze più lente, arena più fluida in orizzontale |
| 82 | ✅ (migrazione 067) | — | 🏘️ complessi di case: villette a schiera, bifamiliari e casette dello stesso complesso in una griglia; numero dalla mappa (civici) o da chi ci abita; "compri 1 casa su N" |
| 82b | ✅ (migrazione 068) | — | 🏗️ prezzo secondo la grandezza; palazzine segnate "casa" sulla mappa riconosciute; forma presa subito dalla mappa |
| 83 | ✅ (migrazione 069) | — | 🐕 branchi di cani, 🧟 gruppi in strada, 🪺 nidi col capo: uno alla volta, continua o fuggi, premio dell'incontro; zombie persi si riprendono |
| 84 | ✅ (migrazione 070) | — | 🏚️ case infestate al posto dei superstiti simulati: sorpresa (vuota, guardiano, nidiata) senza icone, 🔦 esplora, liberare / provviste / comprare separati, appartamenti a sé, reinfestazione dopo 3 giorni |
| 85 | ✅ (nessun SQL) | — | 📖 fumetto degli attacchi tra superstiti: 4 vignette dai numeri veri, prima del riepilogo per gli esiti nuovi, "Guarda il fumetto" nel riepilogo |
| 86 | ✅ (nessun SQL) | — | 🗺️ mappe: rotazione a 360° (Mondo e Gioco), bussola col nord, 👁️ Mostra (case, superstiti, risorse, nemici), mezzo girato con la mappa; documento "Mappe — proposta e valutazione" |
| 87 | ✅ (nessun SQL) | — | 🗺️ mappa unica: niente tasto Gioco in basso, tasti per giocare a sinistra e casa/amici a destra coi numeri, stile più dettagliato a fumetto (asfalto, riga gialla, vie come cartelli, civici), ADESSO abbassato |
| 88 | ✅ (nessun SQL) | — | 🏙️ la Mappa parte in 3D (palazzi, finestre, luce, colline), zombie e casse come modelli 3D, posti del 3D toccabili; scelta 3D spento ricordata |
| SET-01 | fatta (migrazione 071, eseguita 03/12) | #137 | correzioni prioritarie: ⚔️ Entra senza comprare, bersaglio del guardiano controllato, appartamento fisso dall'esplorazione all'acquisto, 📦 Raccogli da Missioni e spedizioni sempre visibili, condominio con la tua unità (griglia + "La tua unità qui"), 🥫 → 🔋 senza tetto giornaliero; follow-up: Entra dopo Esplora, Entra non compra mai, punti per giocatore, posti riservati, liberazione solo se disponibile, funzioni interne chiuse (registro in docs/piano/REGISTRO_SET01.md) |
| Messaggi 2.0 | fatta (migrazione 072 eseguita 03/12, zsh-push aggiornata) | #138 | 💬 chat affidabile (tempo reale, ✓✓, Riprova, pagine, elimina, foto), 📒 rubrica, 👥 gruppi, 👤 profilo con foto e "chi può scrivermi", 🚩 foto segnalate in admin; privacy: la bacheca non mostra più i messaggi privati degli altri |
| SET-02a | fatta (migrazione 073 eseguita) | #139 | progressione del superstite: abilità fino al livello 20 con tempi e 🪵 da tabella, grado fino a 101 (100 punti), benefici del grado fermi a 50, nuove curve di Esploratore, Resistenza, Combattente, Cercatore, Mercante (mai peggio di prima), punto definitivo con conferma |
| SET-02b | fatta (migrazione 074 eseguita) | #140 | squadra: Difensori, Combattenti ed Esploratori (scelta definitiva), salute e forza 5 × salute, ferite −10/−17/−25 mai sotto 1%, cura 🥫 1 a punto, 🥫 3 al giorno, reclutamento con scelta di casa e specializzazione, compagni di prima specializzati gratis e scelta di chi tenere, case perse con letti riservati a chi è fuori |
| SET-02c | fatta (migrazione 075 eseguita) | #141 | esplorazioni individuali: ogni spedizione la fa una persona (tu, una alla volta, o un 🎒 Esploratore dalla sua casa, solo al 100%), spedizioni insieme = Esploratori + 1, libero solo dopo il Raccogli, 📻 Radio −5% di durata per livello, spedizioni di prima completate come prima |
| MOD-031 | fatta (migrazione 076 eseguita) | #142 | Cambio della Bottega senza limiti giornalieri (commissioni, Mercante e massimo per cambio invariati); XP dai cambi in 🧱 resta (decisione di Alessandro) |
| SET-02c correzioni | fatta (migrazione 077 eseguita) | #142 | BUG-026…030: casse con chi parte e da dove, casa di partenza vera e controllata, origine registrata e mostrata, pulsanti con lo stato vero, percorsi sulla mappa dalla casa registrata |
| Prima passata (punti 1–8) | fatta (migrazione 078 eseguita) | #143 | selettore della casa di partenza, energia sempre visibile, rientro dall’arena, mappa dal GPS / Portami lì / nomi delle case, Cerca attività, cosa conta nella %, numeri rossi, eventi per casa e posizione con un avviso per evento |
| Seconda passata (punto 9, mappa) | fatta | #144 | mappa del Mondo dopo l’apocalisse in ogni posto: edifici rovinati, crepe, erba, auto, macerie, serrande e neon sui negozi veri, cartelloni inventati nella lingua del posto, casa abitata con luce e assi, segnaposti raggruppati, avviso di copertura, ricerca da tre fonti |
| Scenografia 3D sul Mondo | in revisione (nessun SQL) | — | modelli 3D lungo le strade vere: auto bruciate, macerie, barili in fiamme, barricate, zombie di scena |
| Prova grafica Quaternius + quota del terreno e fluidità | in revisione, bozza (nessun SQL) | #146 | zombie animati e auto Quaternius con texture, ombre e luce; 5 posti di prova (Volta, Riquewihr, Lamon, Garda, Cassis); modelli alla quota del terreno (prima sotto terra), terreno che non cancella più strade ed edifici, mappa più leggera (stili uguali saltati, 3D applicato una volta, animazioni a 30 al secondo e ferme sotto l'arena) |
