// ZombieSafeHouse · zsh-push
// Invia le notifiche push: 30 minuti prima dell'orda, all'orda, e le novità personali.
// In più legge (e aggiorna ogni 90 minuti) il METEO VERO all'ora della prossima orda e la PENDENZA intorno a ogni casa del mondo
// (Open-Meteo) e li salva in world_wx e world_terrain: il server li usa per calcolare l'attacco degli zombie.
// Le chiavi VAPID vengono create alla prima chiamata e salvate in public.push_keys.
// Impostazioni della funzione: "Verify JWT" SPENTO (la chiama l'orologio del database).
import { createClient } from "npm:@supabase/supabase-js@2.45.4";
import webpush from "npm:web-push@3.6.7";

const sb = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
const json = (d: unknown, s = 200) => new Response(JSON.stringify(d), { status: s, headers: { ...cors, "Content-Type": "application/json" } });

async function keys() {
  let { data } = await sb.from("push_keys").select("*").eq("id", 1).maybeSingle();
  if (!data) {
    const k = webpush.generateVAPIDKeys();
    const ins = await sb.from("push_keys").insert({ id: 1, public_key: k.publicKey, private_key: k.privateKey, cron_secret: crypto.randomUUID() }).select().single();
    data = ins.data;
  }
  return data;
}
function romeNow() {
  const f = new Intl.DateTimeFormat("en-GB", { timeZone: "Europe/Rome", year: "numeric", month: "2-digit", day: "2-digit", hour: "2-digit", minute: "2-digit", hour12: false });
  const p: Record<string, string> = Object.fromEntries(f.formatToParts(new Date()).map((x) => [x.type, x.value]));
  return { date: `${p.year}-${p.month}-${p.day}`, h: +p.hour, m: +p.minute };
}
// deno-lint-ignore no-explicit-any
async function sendTo(s: any, payload: Record<string, string>) {
  try {
    await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, JSON.stringify(payload), { TTL: 3600 });
    return 1;
  } catch (e) {
    // deno-lint-ignore no-explicit-any
    const code = (e as any)?.statusCode;
    if (code === 404 || code === 410) await sb.from("push_subs").delete().eq("endpoint", s.endpoint);
    return 0;
  }
}
async function once(slot: string, kind: string) {
  const { error } = await sb.from("push_log").insert({ slot, kind });
  return !error;
}


// ---------- meteo e terreno veri per ogni casa ----------
function nextSlot() {
  const t = romeNow(); let H = 9, add = 0;
  if (t.h < 9) H = 9; else if (t.h < 21) H = 21; else { H = 9; add = 1; }
  const mins = (H - t.h) * 60 - t.m + add * 24 * 60;
  const ts = new Date(Date.now() + mins * 60000);
  const d = new Date(Date.parse(t.date + "T12:00:00Z") + add * 86400000);
  const id = `${d.toISOString().slice(0, 10)}-${String(H).padStart(2, "0")}`;
  return { id, ts, mins, H };
}
function moonFull(ts: Date) {
  const age = (((ts.getTime() - Date.UTC(2000, 0, 6, 18, 14)) / 86400000) % 29.530588853 + 29.530588853) % 29.530588853;
  return Math.abs(age - 14.77) < 1.5;
}
function evOf(c: number, pr: number, vis: number | null, g: number, night: boolean, full: boolean) {
  if (c >= 95 || g >= 60) return "blackout";
  if ((c >= 71 && c <= 77) || c === 85 || c === 86) return "neve";
  if (c === 45 || c === 48 || (vis != null && vis < 1000)) return "nebbia";
  if ((c >= 51 && c <= 67) || (c >= 80 && c <= 82) || pr >= 0.2) return "pioggia";
  if (full && night) return "luna";
  return "calma";
}
async function myBuildings() {
  const a = await sb.from("world_homes").select("building_id,lat,lon");
  const b = await sb.from("world_buildings").select("building_id,lat,lon").not("owner", "is", null);
  const m = new Map<string, { bid: string; lat: number; lon: number }>();
  for (const r of [...(a.data || []), ...(b.data || [])]) if (r.building_id && r.lat != null) m.set(r.building_id, { bid: r.building_id, lat: r.lat, lon: r.lon });
  return [...m.values()];
}
async function wxTask(force = false) {
  const s = nextSlot(); if (!force && s.mins > 13 * 60) return { wx: 0 };
  const all = await myBuildings();
  // meteo già letto per questa orda e ancora fresco (meno di 90 minuti): non lo rileggo
  const fresh = new Date(Date.now() - 90 * 60000).toISOString();
  const have = await sb.from("world_wx").select("building_id").eq("slot_id", s.id).gt("updated_at", fresh);
  const got = new Set((have.data || []).map((r: { building_id: string }) => r.building_id));
  const miss = all.filter((b) => !got.has(b.bid)); if (!miss.length) return { wx: 0 };
  const cells = new Map<string, typeof miss>();
  for (const b of miss) { const k = b.lat.toFixed(1) + "," + b.lon.toFixed(1); if (!cells.has(k)) cells.set(k, []); cells.get(k)!.push(b); }
  const keys = [...cells.keys()].slice(0, 400); const rows: Record<string, unknown>[] = [];
  const hourIso = new Date(Math.round(s.ts.getTime() / 3600000) * 3600000).toISOString().slice(0, 13) + ":00";
  const full = moonFull(s.ts), night = s.H >= 18;
  for (let i = 0; i < keys.length; i += 40) {
    const part = keys.slice(i, i + 40); const la = part.map((k) => k.split(",")[0]).join(","), lo = part.map((k) => k.split(",")[1]).join(",");
    try {
      const r = await fetch(`https://api.open-meteo.com/v1/forecast?latitude=${la}&longitude=${lo}&hourly=weather_code,precipitation,visibility,wind_gusts_10m,temperature_2m&timezone=GMT&forecast_days=3`);
      let d = await r.json(); if (!Array.isArray(d)) d = [d];
      part.forEach((k, j) => {
        const x = d[j]; if (!x || !x.hourly) return; const ix = x.hourly.time.indexOf(hourIso); if (ix < 0) return;
        const ev = evOf(x.hourly.weather_code[ix], x.hourly.precipitation[ix] || 0, x.hourly.visibility ? x.hourly.visibility[ix] : null, x.hourly.wind_gusts_10m ? x.hourly.wind_gusts_10m[ix] : 0, night, full);
        for (const b of cells.get(k)!) rows.push({ building_id: b.bid, slot_id: s.id, ev, code: x.hourly.weather_code[ix], temp: x.hourly.temperature_2m[ix], updated_at: new Date().toISOString() });
      });
    } catch { /* riprova al giro dopo */ }
  }
  if (rows.length) await sb.from("world_wx").upsert(rows);
  return { wx: rows.length, slot: s.id };
}
async function terrainTask() {
  const all = await myBuildings();
  const have = await sb.from("world_terrain").select("building_id");
  const got = new Set((have.data || []).map((r: { building_id: string }) => r.building_id));
  const miss = all.filter((b) => !got.has(b.bid)).slice(0, 40); if (!miss.length) return { terrain: 0 };
  const rows: Record<string, unknown>[] = [];
  for (let i = 0; i < miss.length; i += 20) {
    const part = miss.slice(i, i + 20); const pts: number[][] = [];
    for (const b of part) { const k = 111320 * Math.cos(b.lat * Math.PI / 180); const dl = 400 / 110540, dn = 400 / k;
      pts.push([b.lat, b.lon], [b.lat + dl, b.lon], [b.lat, b.lon + dn], [b.lat - dl, b.lon], [b.lat, b.lon - dn]); }
    try {
      const r = await fetch(`https://api.open-meteo.com/v1/elevation?latitude=${pts.map((p) => p[0].toFixed(5)).join(",")}&longitude=${pts.map((p) => p[1].toFixed(5)).join(",")}`);
      const d = await r.json(); const e: number[] = d.elevation || [];
      part.forEach((b, j) => { const v = e.slice(j * 5, j * 5 + 5); if (v.length < 5) return; const ring = (v[1] + v[2] + v[3] + v[4]) / 4;
        rows.push({ building_id: b.bid, elev: v[0], slope: Math.max(-0.12, Math.min(0.12, (v[0] - ring) / 400)), updated_at: new Date().toISOString() }); });
    } catch { /* riprova al giro dopo */ }
  }
  if (rows.length) await sb.from("world_terrain").upsert(rows);
  return { terrain: rows.length };
}

// NOVITÀ PERSONALI (migrazione 011): ogni novità con il suo titolo e la sua pagina; al massimo 3 notifiche
// per giro (la terza dice quante altre ce ne sono). La chiama il giro dei 10 minuti e, subito, il database
// (task "feed") quando arriva una novità per qualcuno con le notifiche attive.
const SHOUTS = ["", "👋 Ciao vicino!", "🛡️ Ti copro io stanotte", "🙏 Grazie dei rinforzi!", "🧟 Attento, arriva l’orda!", "🤝 Facciamo squadra?", "💪 Bella difesa!", "😈 Ci vediamo all’orda…", "🎁 Grazie del regalo!", "🏠 Bella casa!", "🆘 Mi serve aiuto!", "🔥 Che assalto!", "🌙 Buona guardia stanotte"];
// deno-lint-ignore no-explicit-any
function feedMsg(f: any, who: string, id: string): { title: string; body: string; url: string } {
  const so = "/?go=social", al = "/?go=social&tab=squadra";
  switch (f.kind) {
    case "dm": return { title: `💬 Messaggio da ${who}`, body: f.info ? `«${f.info}»` : "Ti ha scritto un messaggio", url: `/?go=social&dm=${id}` };
    case "ally_req": return { title: "🤝 Proposta di alleanza", body: `${who} ti propone un’alleanza: tocca per accettare`, url: "/?go=social&req=1" };
    case "ally": return { title: "🤝 Nuovo alleato", body: `${who} è ora tuo alleato`, url: al };
    case "house_req": return { title: "🏠 Richiesta di coinquilino", body: `${who} dice che vivete nella stessa casa: tocca per confermare`, url: "/?go=social&req=1" };
    case "house_ok": return { title: "🏠 Ora abitate insieme", body: `${who} ha confermato: siete coinquilini`, url: so };
    case "invite_join": return { title: "🎉 Il tuo invito ha funzionato", body: `${who} è entrato con il tuo link: ora siete alleati`, url: al };
    case "help": return { title: "🛡️ Rinforzi in arrivo", body: `${who} ti ha mandato rinforzi per l’orda`, url: "/?go=orda&case=1" };
    case "attack": return { title: "🧟 Ti hanno mandato un’orda!", body: `${who} ti ha mandato un’orda contro: prepara le case`, url: "/?go=orda&case=1" };
    case "curse": return { title: "😈 Dispetto!", body: `${who} ti ha fatto un dispetto: chiedi aiuto agli alleati`, url: "/?go=orda&case=1" };
    case "shield": return { title: "🛡️ Scudo ricevuto", body: `${who} ti ha dato uno scudo: +5 alla prossima orda`, url: "/?go=orda&case=1" };
    case "gift": return { title: "🎁 Regalo", body: `${who} ti ha ${f.info === "prestito" ? "prestato dei Mattoni" : "fatto un regalo"}`, url: so };
    case "all_voto": return { title: "🗳️ Vota chi entra nell’alleanza", body: `${who} ${f.info === "invito" ? "ha invitato un superstite" : "chiede di entrare"}: tocca per votare`, url: "/?go=social&req=1" };
    case "all_invito": return { title: "📨 Invito in un’alleanza", body: `${who} ti invita nell’alleanza «${f.info || ""}»`, url: "/?go=social&req=1" };
    case "all_entrato": return { title: "🛡️ Nuovo membro", body: `${who} è entrato nell’alleanza «${f.info || ""}»`, url: "/?go=social&alz=1" };
    case "all_si": return { title: "🛡️ Sei dentro!", body: `Benvenuto nell’alleanza «${f.info || ""}»`, url: "/?go=social&alz=1" };
    case "all_no": return { title: "❌ Domanda respinta", body: `La domanda per l’alleanza «${f.info || ""}» non è passata`, url: "/?go=social&alz=1" };
    case "all_msg": return { title: "💬 Chat dell’alleanza", body: `${who}: «${f.info || ""}»`, url: "/?go=social&alz=chat" };
    // Messaggi 2.0 (migrazione 072): info = "<id del gruppo>|<testo>"
    case "gruppo_msg": { const [g, ...r] = String(f.info || "").split("|"); const t = r.join("|"); const i = t.indexOf(": ");
      return { title: `👥 ${i > 0 ? t.slice(0, i) : "Gruppo"}`, body: `${who}: «${i > 0 ? t.slice(i + 2) : t}»`, url: `/?go=social&grp=${g}` }; }
    case "gruppo_add": { const [g, ...r] = String(f.info || "").split("|");
      return { title: "👥 Sei in un gruppo nuovo", body: `${who} ti ha aggiunto a «${r.join("|")}»`, url: `/?go=social&grp=${g}` }; }
    case "assalto": return { title: "⚔️ Ti stanno assaltando!", body: `${who} ha mandato una squadra contro ${f.info === "pres" ? "il tuo presidio" : f.info === "home" ? "la tua casa (incustodita)" : "una tua casa"}: inchioda le assi e chiama gli alleati`, url: "/?go=orda&case=1" };
    case "conquista": return { title: "🏴 Hai perso un edificio", body: `${who} ha conquistato ${String(f.info || "").startsWith("presidio") ? "il tuo presidio" : "una tua casa: ti torna metà della spesa"}`, url: "/?go=orda&case=1" };
    case "saccheggio": return { title: "💰 Saccheggio!", body: `${who} ha saccheggiato le tue scorte. Passa da casa almeno una volta a settimana per renderla intoccabile`, url: "/?go=orda&case=1" };
    case "respinto": return { title: "🛡️ Assalto respinto", body: `${who} ha respinto il tuo assalto`, url: "/?go=orda&attacchi=1" };
    case "difesa": return { title: "🛡️ Un alleato ti difende", body: `${who} sta arrivando a difendere un tuo edificio`, url: "/?go=orda&case=1" };
    case "assi": return { title: "🪵 Assi inchiodate", body: `${who} ha rinforzato una tua casa con le assi`, url: "/?go=orda&case=1" };
    case "evento": { const [k, id] = String(f.info || "").split("|"); const T: Record<string, [string, string]> = {
        cassa: ["📦 Rifornimento caduto vicino a te!", "I primi 3 superstiti che arrivano si prendono le scorte: corri!"],
        salva: ["🚑 Un superstite ferito qui vicino", "Il primo che lo cura con 🥫 5 prende ⭐ 50 e 🧱 20"],
        nido: ["🧟 Nido di zombie nel quartiere!", "Abbattetelo insieme ai vicini: premi a tutti quelli che colpiscono"],
        sponsor: ["⭐ Un negozio sponsor è sotto assedio!", "Difendilo con i vicini: premi a tutti"],
        lancio: ["🚁 Lancio dall’elicottero qui vicino!", "5 casse di carburante e scorte: i primi 5 le prendono"],
        auto: ["🚗 Auto abbandonata col pieno!", "I primi 2 superstiti si prendono il carburante"],
        farmacia: ["💊 Farmacia aperta nel quartiere", "I primi 3 si prendono cibo e carburante"],
        scorta: ["🚐 Una famiglia chiede una scorta", "Il primo che la porta al sicuro con ⛽ 5 prende ⭐ 60 e 🧱 25"],
        cani: ["🐕 Cani rabbiosi nel quartiere!", "Abbatteteli insieme: premi a tutti quelli che colpiscono"],
        orda: ["🧟‍♂️ Un’orda sta attraversando la zona!", "Servono tanti vicini: premi ×1,5 a tutti quelli che colpiscono"] };
      const m = T[k] || ["🚨 Evento qui vicino", "Tocca per partecipare col tuo superstite"];
      // migrazione 078: kind|id|v2|case che lo coprono|metri da te|fine (secondi)
      const P = String(f.info || "").split("|");
      if (P[2] === "v2") {
        const N: Record<string, string> = { cassa: "cassa di provviste", lancio: "lancio di casse", auto: "auto col pieno", farmacia: "farmacia aperta",
          salva: "superstite ferito", scorta: "famiglia da scortare", nido: "nido di zombie", cani: "branco di cani", orda: "orda di passaggio", sponsor: "negozio sotto assedio" };
        const ic = (m[0].match(/^\S+/) || ["🚨"])[0], cosa = N[k] || "evento", case_ = P[3] || "", vic = P[4] || "";
        const fine = +P[5] ? Math.max(1, Math.round((+P[5] * 1000 - Date.now()) / 60000)) : 0;
        const dur = fine ? ` · finisce fra ${fine >= 60 ? Math.floor(fine / 60) + " h " + (fine % 60) + " min" : fine + " min"}` : "";
        const lontano = (+vic || 0) >= 1000 ? (+vic / 1000).toFixed(1).replace(".", ",") + " km" : (+vic || 0) + " m";
        if (vic !== "") return { title: `${ic} Vicino a te · ${lontano} — ${cosa}`, body: (case_ ? `Anche vicino a ${case_}. ` : "") + "Apri la Lente: quando sei abbastanza vicino lo prendi" + dur, url: `/?go=mappa&lente=1&evt=${id || ""}` };
        return { title: `${ic} ${case_.split(" + ")[0] || "La tua casa"} — ${cosa} vicino alla tua casa`, body: (case_.includes(" + ") ? `Lo coprono: ${case_}. ` : "") + m[1] + dur, url: `/?go=mappa&evt=${id || ""}` };
      }
      return { title: m[0], body: m[1], url: `/?go=mappa&evt=${id || ""}` }; }
    case "evento_vinto": return { title: "💥 Abbattuto!", body: `${who} ha dato il colpo finale a «${f.info || "l’evento"}»: hai ricevuto la tua parte di premi`, url: "/?go=mappa" };
    case "orda_perdite": { const [, e, l] = String(f.info || "").split("|"); const [le, ci, ca, ma] = String(l || "").split(",").map(Number); const v = [le ? `🪵 ${le}` : "", ci ? `🥫 ${ci}` : "", ca ? `⛽ ${ca}` : "", ma ? `🧱 ${ma}` : ""].filter(Boolean).join(" ");
      return { title: ["", "🧟 L’orda ti ha colpito", "🧟 L’orda ha sfondato", "💀 L’orda ha travolto le tue case"][Number(e) || 1], body: `Le provviste sono salve, ma difese e case sono danneggiate: riparale in 🏠 Le mie case con 🪵`, url: "/?go=orda&case=1" }; }
    case "casa_crollata": if (String(f.info || "").endsWith("|orda")) return { title: "💥 L’orda ha fatto crollare una tua casa!", body: "Hai 48 ore per ripararla in Io (🪵 e 🧱 50), altrimenti torna libera e ti rendiamo metà della spesa", url: "/?go=orda&case=1" };
      return { title: "💥 Una tua casa è crollata!", body: `${who} l’ha abbattuta. Hai 48 ore per ripararla (🪵 e 🧱 50), altrimenti passa a lui. Niente affitto finché è crollata`, url: "/?go=orda&case=1" };
    case "casa_libera": return { title: "🏚️ Casa persa", body: "Una tua casa comprata è crollata e non è stata riparata in 48 ore: è tornata libera. Ti torna metà della spesa", url: "/?go=orda&case=1" };
    case "sup_lavoro": { const [t, k, g] = String(f.info || "").split("|"); const N: Record<string, string> = { vita: "❤️ Vita", forza: "💪 Forza", difesa: "🛡️ Difesa", agilita: "💨 Agilità", zaino: "🎒 Zaino", torcia: "🔦 Torcia", arma: "🔪 Arma", radio: "📻 Radio" };
      return { title: "⬆️ Sviluppo finito!", body: `${N[k] || k} ${t === "abil" ? "abilità " : ""}grado ${g || "?"}: il tuo superstite è più forte`, url: "/?go=mappa&sup=1" }; }
    case "scontro_pronto": { const [id, z] = String(f.info || "").split("|"); return { title: "🧟 Il superstite è arrivato!", body: `${z || "Lo zombie"} ti aspetta 30 minuti: entra nell’arena e combatti`, url: `/?go=mappa&scontro=${id || ""}` }; }
    case "cantiere_ok": { const [, c] = String(f.info || "").split("|"); return { title: "🔨 Lavori finiti!", body: `Il cantiere della tua ${c === "comprata" ? "casa comprata" : "casa"} ha finito: è di nuovo a posto`, url: "/?go=orda&case=1" }; }
    case "raduno": { const [, m, chi, all] = String(f.info || "").split("|"); return { title: `📯 ${all || "La tua alleanza"} all’attacco!`, body: `${who} chiama il raduno contro @${chi || "un rivale"}: hai ${m || "pochi"} minuti per unirti. Il bottino si divide secondo la forza di ciascuno`, url: "/?go=orda&attacchi=1" }; }
    case "pvp_arrivo": { const [, m, c, all, n] = String(f.info || "").split("|"); if (all) return { title: "⚔️ Un’alleanza ti attacca!", body: `«${all}» (${n || "più"} superstiti, guidati da ${who}) arriva alla tua ${c === "comprata" ? "casa comprata" : "casa"} fra ${m || "pochi"} minuti. Prepara la difesa e chiedi rinforzi!`, url: "/?go=orda&attacchi=1" };
      return { title: "⚔️ Attacco in arrivo!", body: `${who} sta arrivando alla tua ${c === "comprata" ? "casa comprata" : "casa"}: impatto fra ${m || "pochi"} minuti. Prepara la difesa e chiedi rinforzi!`, url: "/?go=orda&attacchi=1" }; }
    case "pvp_esito": { const [, e, r] = String(f.info || "").split("|"); const k = Number(e || 0); const dif = r === "dif";
      return { title: dif ? (k ? "💥 Casa saccheggiata" : "🛡️ Attacco respinto!") : (k ? "⚔️ Vittoria!" : "❌ Squadra respinta"), body: dif ? (k ? `${who} ha vinto e ti ha preso delle scorte: guarda il riepilogo` : `${who} non ha preso niente: la tua difesa ha tenuto`) : (k ? `Contro ${who}: bottino portato a casa` : `${who} si è difeso: niente bottino`), url: "/?go=orda&attacchi=1" }; }
    case "pvp_aiuto": { const [, m, da] = String(f.info || "").split("|"); return { title: "🆘 Un alleato è sotto attacco!", body: `${who} chiede rinforzi: @${da || "qualcuno"} lo attacca fra ${m || "pochi"} minuti. Manda la tua squadra prima dell’impatto: se lo respingete ⭐ 15 e 🥫 5`, url: "/?go=orda&attacchi=1" }; }
    case "pvp_rinf": { const [, m] = String(f.info || "").split("|"); return { title: "🛡️ Arrivano rinforzi!", body: `${who} ha mandato la sua squadra a difenderti: arriva fra ${m || "pochi"} minuti`, url: "/?go=orda&attacchi=1" }; }
    case "pvp_difeso": { const [, da] = String(f.info || "").split("|"); return { title: "🛡️ Attacco respinto insieme!", body: `Grazie ai tuoi rinforzi ${who} ha respinto @${da || "l’attaccante"}: ⭐ 15 e 🥫 5 per te`, url: "/?go=orda&attacchi=1" }; }
    case "zm_aiuto": { const [z, m] = String(f.info || "").split("|"); return { title: "🛡️ Ti hanno protetto!", body: `${who} ha abbattuto ${z || "uno zombie"} a ${m || "pochi"} m da casa tua. Ringrazialo o proponigli un’alleanza`, url: "/?go=social" }; }
    case "lente": { const [z, c, r] = String(f.info || "").split("|"); return { title: +r >= 3 ? "👑 Zombie raro vicino a casa!" : +c ? "📦 Casse e zombie vicino a te" : "📷 Apri la Lente", body: `Vicino a casa tua: 🧟 ${z || 0} zombie${+c ? ` e 📦 ${c} ${+c === 1 ? "cassa" : "casse"}` : ""}. Vai a cacciarli con la Lente${+c ? " oppure manda il superstite a prendere le casse senza muoverti" : ""}`, url: +c ? "/?go=mappa&casse=1" : "/?go=mappa&lente=1" }; }
    case "aiuto_lontano": return { title: "📦 Pacco di aiuti da lontano", body: `${who} ti ha mandato aiuti da ${Number(f.info || 0).toLocaleString("it-IT")} km: +6 alla tua difesa alla prossima orda`, url: "/?go=social" };
    case "boss_caduto": return { title: "💀 Boss abbattuto!", body: `«${f.info || "Il boss"}» è caduto: hai ricevuto la tua parte di premi`, url: "/?go=mappa&boss=1" };
    case "sfida_vinta": return { title: "🏆 Sfida del quartiere", body: `Sei arrivato ${f.info}° nel tuo quartiere la settimana scorsa: premio in 🧱 Mattoni!`, url: "/?go=mappa&sfida=1" };
    case "casa_manca": return { title: "🏠 Registra la tua casa nel mondo", body: "Abiti in un condominio? La tua casa non risulta ancora nel mondo: tocca qui e premi “Registra la mia casa” (o “Sono a casa adesso”). Senza, le orde non la contano e i vicini non ti vedono.", url: "/?go=mappa&reg=1" };
    case "sped_ok": return { title: "🎒 Il tuo superstite è tornato", body: `Dalla spedizione a «${f.info || "un posto vicino"}»: tocca per raccogliere provviste ed esperienza`, url: "/?go=mappa&sup=1" };
    case "ask_ally": return { title: "🆘 Un alleato chiede aiuto", body: `${who} chiede il tuo aiuto per la prossima orda`, url: so };
    case "shout": return { title: `📣 ${who}`, body: SHOUTS[+f.info] || "ti ha salutato", url: so };
    default: return { title: "🔔 ZombieSafeHouse", body: `${who} ti cerca`, url: so };
  }
}
// deno-lint-ignore no-explicit-any
async function feedFor(L: any[]): Promise<number> {
  let sent = 0;
  for (const s of L) {
    if (!s.user_id) continue;
    const { data: f } = await sb.from("world_feed").select("id,kind,actor,created_at,info").eq("target", s.user_id).gt("created_at", s.last_feed).order("created_at", { ascending: false }).limit(10);
    if (!f || !f.length) continue;
    // segna subito come avvisate, così il giro dei 10 minuti e la chiamata del database non mandano due volte
    await sb.from("push_subs").update({ last_feed: f[0].created_at }).eq("endpoint", s.endpoint);
    // Fase 78: novità dello stesso tipo raggruppate in una notifica sola ("e altre N simili"), al massimo 3 gruppi;
    // 79d: il tag torna unico per ogni notifica (con lo stesso tag il telefono sostituiva la vecchia senza suonare né mostrarla)
    // deno-lint-ignore no-explicit-any
    const gruppi: { k: string; L: any[] }[] = [];
    for (const x of f) { const k = x.kind === "dm" ? "dm-" + (x.actor || "") : x.kind === "evento" ? "evento-" + x.id : x.kind; const g = gruppi.find((y) => y.k === k); if (g) g.L.push(x); else gruppi.push({ k, L: [x] }); }
    const show = gruppi.slice(0, 3);
    const resto = gruppi.slice(3).reduce((a, g) => a + g.L.length, 0);
    for (let i = 0; i < show.length; i++) {
      const x = show[i].L[0], simili = show[i].L.length - 1;
      const { data: p } = await sb.from("profili_pubblici").select("nick").eq("user_id", x.actor).maybeSingle();
      const m = feedMsg(x, p?.nick ? "@" + p.nick : "Un superstite", x.actor || "");
      // chi ha fatto l'azione: se la notifica non porta già in un posto preciso, apre la sua scheda (pl=)
      if (x.actor && x.actor !== s.user_id && m.url && !/[?&](dm|pl|attacchi|casse|lente|evt|boss|sfida|reg|sup|req|alz|case|grp)=/.test(m.url)) m.url += (m.url.includes("?") ? "&" : "?") + "pl=" + x.actor;
      const more = (simili ? ` (e altre ${simili} simili)` : "") + (i === show.length - 1 && resto ? ` (+${resto} novità)` : "");
      sent += await sendTo(s, { title: m.title, body: m.body + more, url: m.url, tag: "zsh-" + show[i].k + "-" + x.id });
    }
  }
  return sent;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  // deno-lint-ignore no-explicit-any
  let body: any = {};
  try { body = await req.json(); } catch { /* vuoto */ }
  const K = await keys();
  if (!K) return json({ ok: false, msg: "chiavi non disponibili: esegui push.sql" }, 500);
  webpush.setVapidDetails("mailto:raschi.ale@gmail.com", K.public_key, K.private_key);

  if (body.task === "key") return json({ publicKey: K.public_key });
  if (body.task === "wx") { if (body.secret !== K.cron_secret) return json({ ok: false }, 401); return json({ ...(await wxTask(true)), ...(await terrainTask()) }); }

  if (body.task === "test") {
    const { data: s } = await sb.from("push_subs").select("*").eq("endpoint", body.endpoint).maybeSingle();
    if (!s) return json({ ok: false, msg: "telefono non iscritto" });
    const ok = await sendTo(s, { title: "✅ Notifiche attive", body: "Ti avviseremo un’ora e 15 minuti prima di ogni orda e quando ti cercano.", url: "/?go=orda" });
    return json({ ok: !!ok });
  }

  if (body.task === "feed") {
    if (body.secret !== K.cron_secret) return json({ ok: false }, 401);
    const { data: subs } = await sb.from("push_subs").select("*").eq("user_id", body.user);
    return json({ ok: true, sent: await feedFor(subs || []) });
  }

  if (body.task === "tick") {
    if (body.secret !== K.cron_secret) return json({ ok: false }, 401);
    let geo: Record<string, unknown> = {};
    try { geo = { ...(await wxTask()), ...(await terrainTask()) }; } catch { /* non blocca le notifiche */ }
    const t = romeNow();
    const { data: subs } = await sb.from("push_subs").select("*");
    const L = subs || [];
    let sent = 0;
    for (const H of [9, 21]) {
      const hh = String(H).padStart(2, "0");
      const slot = `${t.date}-${hh}`;
      // avvisi 60 e 15 minuti prima (Fase 39: le case che cadono perdono scorte, difese e integrità)
      if (t.h === H - 1 && t.m < 30 && await once(slot, "prep60")) {
        for (const s of L) sent += await sendTo(s, { title: "🧟 Fra un’ora arriva l’orda!", body: "Se una casa cade perdi dal 10 al 30% delle scorte e si danneggia. Prepara le case (+15) e chiedi rinforzi agli alleati.", url: "/?go=orda" });
      }
      if (t.h === H - 1 && t.m >= 45 && await once(slot, "prep15")) {
        for (const s of L) sent += await sendTo(s, { title: "🧟 Fra 15 minuti l’orda!", body: "Ultimo momento per preparare le case e chiedere aiuto: dopo l’orda le scorte perse spariscono.", url: "/?go=orda" });
      }
      if (t.h === H && t.m < 30 && await once(slot, "raid")) {
        for (const s of L) sent += await sendTo(s, { title: `🧟 L’orda delle ${hh}:00 sta attaccando!`, body: "Guarda l’assalto sulle tue case e riscatta i premi.", url: "/?assalto=last" });
      }
      // conseguenze dell'orda (migrazione 032): anche qui, oltre al pg_cron ogni 5 minuti
      if (t.h === H && t.m < 30) { try { await sb.rpc("w_orde_tick"); } catch { /* blocco SQL 032 non ancora eseguito */ } }
    }
    // spedizioni tornate (migrazione 020): una novità "sped_ok" per ciascuna, poi la manda feedFor
    try { await sb.rpc("w_sped_tick"); } catch { /* blocco SQL 020 non ancora eseguito */ }
    // eventi dal vivo e premi della sfida del quartiere (migrazione 022)
    try { await sb.rpc("w_eventi_tick"); } catch { /* blocco SQL 022 non ancora eseguito */ }
    // "📷 Apri la Lente": zombie e casse vicino a casa, tra le 10 e le 20, al massimo ogni 8 ore (migrazione 027)
    try { await sb.rpc("w_lente_tick"); } catch { /* blocco SQL 027 non ancora eseguito */ }
    try { await sb.rpc("w_sfida_premi"); } catch { /* blocco SQL 022 non ancora eseguito */ }
    // chi ha valutato la casa ma non ce l'ha nel mondo (condomini): promemoria al massimo ogni 3 giorni (migrazione 021)
    if (t.m < 10) { try { await sb.rpc("w_casa_manca_tick"); } catch { /* blocco SQL 021 non ancora eseguito */ } }
    // novità personali: messaggi, alleanze, rinforzi, orde ricevute, regali, saluti, inviti (feedFor)
    sent += await feedFor(L);
    // messaggi della piazza (migrazione 007): al massimo un avviso ogni 30 minuti, con l'ultimo messaggio e quanti altri
    for (const s of L) {
      const mode = s.piazza || "zona";
      if (mode === "no" || !s.user_id) continue;
      const da = s.last_chat ? new Date(s.last_chat).getTime() : 0;
      if (Date.now() - da < 30 * 60 * 1000) continue;
      const { data: c, error: ce } = await sb.rpc("w_piazza_nuovi", { p_user: s.user_id, p_since: s.last_chat || new Date(Date.now() - 30 * 60 * 1000).toISOString(), p_mode: mode });
      if (ce || !c || !c.n) continue;
      const who = c.nick ? "@" + c.nick : "Un superstite";
      sent += await sendTo(s, { title: c.zona ? "💬 Piazza della tua zona" : "💬 Piazza del Mondo", body: `${who}: «${c.body}»` + (c.n > 1 ? ` (+${c.n - 1} messaggi)` : ""), url: "/?go=social&tab=piazza", tag: "piazza" });
      await sb.from("push_subs").update({ last_chat: new Date().toISOString() }).eq("endpoint", s.endpoint);
    }
    return json({ ok: true, sent, rome: t, iscritti: L.length, ...geo });
  }
  return json({ ok: false, msg: "task sconosciuto" }, 400);
});
