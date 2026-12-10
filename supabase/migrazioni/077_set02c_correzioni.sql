-- =====================================================================
-- ZombieSafeHouse · MIGRAZIONE 077 — SET-02c correzioni (BUG-026, 027, 028, 030)
-- • 🏠 Casa di partenza vera: w_sped_avvia(…, p_compagno, p_casa) controlla che la casa sia tua (w_casa_pt) e che
--   l'Esploratore dorma lì; distanza, durata, energia, cibo, carburante, rischio e bottino si calcolano da quella casa.
--   Senza casa (app di prima, 4 argomenti) resta come prima: casa scelta con "Da quale casa parti", altrimenti la più vicina.
-- • 📌 Ogni spedizione registra l'origine (casa, casa_lat, casa_lon, casa_nome) anche per il superstite principale;
--   resta anche se la casa poi viene persa. Le spedizioni partite prima restano senza origine (niente inventato).
-- • 📦 Casse: world_cassa_manda2(cassa, compagno, casa) = stessa prenotazione unica e annullamento della 033, ma con la
--   scelta di chi parte e da dove; world_cassa_manda(cassa) resta per le app di prima (parte il superstite).
-- • 🆕 world_sped_parti_da(…, p_compagno, p_casa) per l'app; world_sup_info e world_missioni con chi, casa e cassa.
-- Si può eseguire più volte.
-- =====================================================================

alter table public.world_spedizioni add column if not exists casa_lat double precision;
alter table public.world_spedizioni add column if not exists casa_lon double precision;
alter table public.world_spedizioni add column if not exists casa_nome text;

-- casa di partenza quando non è indicata (app di prima): quella scelta negli ultimi 30 minuti, altrimenti la più vicina
create or replace function public.w_sped_origine(p_user uuid, p_lat double precision, p_lon double precision) returns table(bid text, lat double precision, lon double precision)
  language sql stable security definer set search_path to 'public' as $$
  with c as (select caps->'partenza' as p from public.world_wallet where user_id = p_user),
  x as (select h.building_id as bid, h.lat, h.lon from public.world_homes h where h.user_id = p_user
        union all select b.building_id, b.lat, b.lon from public.world_buildings b where b.owner = p_user)
  select x.bid, x.lat, x.lon from x left join c on true
  order by (c.p is not null and x.bid = c.p->>'bid' and (c.p->>'at')::timestamptz > now() - interval '30 minutes') desc,
           public.w_km(x.lat, x.lon, p_lat, p_lon)
  limit 1; $$;

create or replace function public.w_sped_avvia(me uuid, p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint, p_casa text)
  returns json language plpgsql security definer set search_path to 'public' as $$
declare s public.world_superstite; cp public.world_compagni; k jsonb := public.w_squadra_cfg(); spid uuid; km numeric; c json; en int; mins int; base int; rd int;
  h int; nid bigint; notte boolean; co json; cc int; ck int; w public.world_wallet; mz text; casa text; clat double precision; clon double precision; chi text; cnome text;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_kind not in ('cibo','legno','carb','farmaco','misto','sponsor') then return json_build_object('ok', false, 'msg', 'Posto sconosciuto'); end if;
  if p_lat is null or p_lon is null then return json_build_object('ok', false, 'msg', 'Posto senza posizione'); end if;
  if p_kind = 'sponsor' then
    select sp.id into spid from public.sponsors sp where sp.active and sp.lat is not null
      and public.w_km(p_lat, p_lon, sp.lat, sp.lon) < 0.06 order by public.w_km(p_lat, p_lon, sp.lat, sp.lon) limit 1;
    if spid is null then return json_build_object('ok', false, 'msg', 'Questa attività non è più sponsor: scegli un altro posto'); end if;
  end if;
  s := public.w_sup(me);
  -- una richiesta alla volta per giocatore: energia, scorte e unità non si usano due volte
  select * into s from public.world_superstite where user_id = me for update;
  -- 🏠 casa di partenza (SET-02c correzioni, 077): quella scelta, controllata qui; mai presa dall'app senza verifica
  if p_casa is not null and p_casa <> '' then
    select q.lat, q.lon into clat, clon from public.w_casa_pt(me, p_casa) q;
    if clat is null then return json_build_object('ok', false, 'casa_no', true, 'msg', 'Quella non è una tua casa'); end if;
    casa := p_casa;
  end if;
  if p_compagno is null then
    if (select count(*) from public.world_spedizioni where user_id = me and stato = 'via' and unita = 'io') >= (k->>'sped_personali')::int then
      return json_build_object('ok', false, 'occupato', true, 'msg', 'Sei già fuori in spedizione: raccogli quella prima di ripartire (o manda un 🎒 Esploratore)');
    end if;
    if casa is null then
      -- app di prima o partenza senza casa: casa scelta con 🏠 Da quale casa parti, altrimenti la più vicina (come prima)
      select o.bid, o.lat, o.lon into casa, clat, clon from public.w_sped_origine(me, p_lat, p_lon) o;
    end if;
    chi := coalesce(nullif(s.nome, ''), 'Il tuo superstite');
  else
    perform public.w_squadra_sistema(me);
    select * into cp from public.world_compagni where id = p_compagno and user_id = me for update;
    if cp.id is null then return json_build_object('ok', false, 'msg', 'Compagno non trovato'); end if;
    if cp.spec is distinct from 'esploratore' then return json_build_object('ok', false, 'msg', 'Solo gli 🎒 Esploratori fanno spedizioni'); end if;
    if cp.sped_id is not null or cp.attacco_id is not null or cp.sfollato then
      return json_build_object('ok', false, 'occupato', true, 'msg', cp.nome || ' è già fuori: torna libero dopo il 📦 Raccogli'); end if;
    if cp.bid is null then return json_build_object('ok', false, 'msg', cp.nome || ' non ha un letto: dagli una casa prima'); end if;
    if casa is not null and cp.bid <> casa then
      return json_build_object('ok', false, 'casa_sbagliata', true, 'msg', cp.nome || ' dorme in un’altra casa: parte solo da lì'); end if;
    if cp.salute < (k->>'esploratore_salute_partenza')::numeric then
      return json_build_object('ok', false, 'ferito', true, 'cura', ceil((k->>'salute_max')::numeric - cp.salute)::int * (k->>'cura_cibo')::int,
        'msg', format('%s è al %s%%: parte solo in piena salute. 🩹 Curalo con 🥫 %s', cp.nome, round(cp.salute), ceil((k->>'salute_max')::numeric - cp.salute)::int * (k->>'cura_cibo')::int));
    end if;
    select q.lat, q.lon into clat, clon from public.w_casa_pt(me, cp.bid) q;
    if clat is null then return json_build_object('ok', false, 'msg', cp.nome || ' dorme in una casa che non trovo: spostalo in un’altra'); end if;
    casa := cp.bid; chi := cp.nome;
  end if;
  if clat is not null then km := round(public.w_km(clat, clon, p_lat, p_lon)::numeric, 2); end if;
  cnome := case when exists (select 1 from public.world_homes hh where hh.user_id = me and hh.building_id = casa and hh.status in ('home','pending'))
                then 'Casa tua' else 'Casa comprata' end;
  if km is null then return json_build_object('ok', false, 'msg', 'Ti serve una casa nel mondo: le spedizioni partono da lì'); end if;
  km := greatest(0.2, km);
  if km > public.w_sup_raggio(s.xp, s.abil) then
    return json_build_object('ok', false, 'msg', format('È a %s km%s: il raggio è %s km (sali di grado o usa 🧭 Esploratore)', km,
      case when p_compagno is not null then ' dalla casa di ' || chi else '' end, public.w_sup_raggio(s.xp, s.abil)));
  end if;
  if exists (select 1 from public.world_spedizioni where user_id = me and abs(lat - p_lat) < 0.0003 and abs(lon - p_lon) < 0.0004 and start_at > now() - interval '12 hours') then
    return json_build_object('ok', false, 'msg', 'Ci sei già stato: il posto si riempie di nuovo fra 12 ore');
  end if;
  h := extract(hour from now() at time zone 'Europe/Rome'); notte := h >= 20 or h < 7;
  c := public.w_sped_calc(km, s.abil, s.equip, notte);
  mz := public.w_mz_eff(me, km * 2);
  en := public.w_mz_en(mz, (c->>'energia')::int);
  base := 2 * public.w_viaggio_mz(km, mz) + (public.w_pvp_cfg()->>'sped_ricerca')::int;
  rd := public.w_eq(s.equip, 'radio');
  mins := public.w_radio_durata(base, rd);
  if s.energia < en then
    return json_build_object('ok', false, 'energia_poca', true, 'msg', format('Serve %s energia %s: ne hai %s (una carica ogni %s min, o 🥫 %s = 🔋 1 in 🛒 Bottega). Con un mezzo a motore non serve energia', en, public.w_mz_nome(mz), s.energia, public.w_en_ric(s.abil), (public.w_en_cfg()->>'cibo_per_energia')::int));
  end if;
  co := public.w_sped_costo(km); cc := (co->>'cibo')::int; ck := public.w_mz_carb(mz, km * 2);
  co := json_build_object('cibo', cc, 'carb', ck, 'mezzo', mz, 'cap', public.w_mz_cap(mz), 'radio', rd, 'durata_base', base, 'chi', chi);
  w := public.w_wallet(me);
  if w.cibo < cc or w.carb < ck then
    return json_build_object('ok', false, 'msg', format('Per il viaggio servono 🥫 %s%s: vai di persona con la Lente (gratis) o prendi scorte', cc, case when ck > 0 then ' e ⛽ ' || ck else '' end));
  end if;
  update public.world_wallet set cibo = cibo - cc, carb = carb - ck where user_id = me;
  update public.world_superstite set energia = energia - en,
    energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = me;
  insert into public.world_spedizioni(user_id, kind, nome, lat, lon, km, end_at, rischio, energia, calc, unita, compagno_id, casa, radio, durata_base, casa_lat, casa_lon, casa_nome)
    values (me, p_kind, left(coalesce(nullif(trim(p_nome), ''), 'Posto senza nome'), 60), p_lat, p_lon, km, now() + make_interval(mins => mins), (c->>'rischio')::int, en,
            (c::jsonb || co::jsonb), case when p_compagno is null then 'io' else 'compagno' end, p_compagno, casa, rd, base, clat, clon, cnome)
    returning world_spedizioni.id into nid;
  if p_compagno is not null then update public.world_compagni set sped_id = nid where id = p_compagno; end if;
  if spid is not null then
    update public.world_spedizioni set calc = calc || jsonb_build_object('sponsor', spid) where id = nid;
    insert into public.sponsor_events(sponsor_id, kind) values (spid, 'spedizione');
  end if;
  return json_build_object('ok', true, 'id', nid, 'min', mins, 'min_base', base, 'radio', rd, 'energia', en, 'cibo', cc, 'carb', ck, 'end_at', now() + make_interval(mins => mins),
    'mezzo', mz, 'cap', public.w_mz_cap(mz), 'chi', chi, 'compagno', p_compagno, 'casa', casa, 'casa_nome', cnome,
    'msg', format('🎒 %s è partito da %s %s! Torna fra %s min%s · 🥫 −%s%s%s · bottino ×%s', chi, lower(cnome), public.w_mz_nome(mz), mins,
      case when rd > 0 then format(' (📻 −%s%%)', rd * (k->>'radio_pct')::int) else '' end,
      cc, case when ck > 0 then ' ⛽ −' || ck else '' end, case when en > 0 then ' 🔋 −' || en else '' end, replace(public.w_mz_cap(mz)::text, '.', ',')));
end $$;

-- la versione a 6 argomenti (075) passa da quella nuova, senza casa
create or replace function public.w_sped_avvia(me uuid, p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint) returns json
  language sql security definer set search_path to 'public' as $$
  select public.w_sped_avvia(me, p_kind, p_nome, p_lat, p_lon, p_compagno, null::text); $$;

-- 🆕 per l'app: chi parte (null = tu) e da quale casa
create or replace function public.world_sped_parti_da(p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint, p_casa text) returns json
  language sql security definer set search_path to 'public' as $$
  select public.w_sped_avvia(auth.uid(), p_kind, p_nome, p_lat, p_lon, p_compagno, p_casa); $$;

create or replace function public.world_cassa_manda2(p_id text, p_compagno bigint, p_casa text) returns json
language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); z json; r json;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  z := public.w_zm_trova(p_id);
  if z is null or z->>'k' <> 'cassa' then return json_build_object('ok', false, 'msg', 'La cassa non c’è più'); end if;
  -- prenotata subito: chi la apre con la Lente nello stesso momento trova "L'hai già aperta"
  insert into public.world_zombie_presi(user_id, zid, tipo) values (me, p_id, 'cassa') on conflict do nothing;
  if not found then return json_build_object('ok', false, 'msg', 'L’hai già presa'); end if;
  r := public.w_sped_avvia(me, 'misto', '📦 Cassa di rifornimenti', (z->>'lat')::float, (z->>'lon')::float, p_compagno, p_casa);
  if not coalesce((r->>'ok')::boolean, false) then
    delete from public.world_zombie_presi where user_id = me and zid = p_id;   -- non è partito: la cassa resta da prendere
    return r;
  end if;
  update public.world_spedizioni set calc = calc || jsonb_build_object('cassa', p_id) where id = (r->>'id')::bigint;
  return r;
end $$;

-- app di prima: parte il superstite principale (come la 033)
create or replace function public.world_cassa_manda(p_id text) returns json
  language sql security definer set search_path to 'public' as $$
  select public.world_cassa_manda2(p_id, null, null); $$;

create or replace function public.world_sup_info() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); kq jsonb := public.w_squadra_cfg(); s public.world_superstite; inv json; g int; gb int; c jsonb := public.w_prog_cfg(); today date := (now() at time zone 'Europe/Rome')::date;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_wallet(me);
  inv := public.w_sup_inviti(me);
  s := public.w_sup(me);
  g := public.w_grado_pieno(s.xp); gb := public.w_grado(s.xp);
  return json_build_object('ok', true,
    'xp', s.xp, 'grado', g, 'grado_benefici', gb, 'grado_max', (c->>'grado_max')::int,
    'xp_da', public.w_grado_xp(g), 'xp_a', case when g >= (c->>'grado_max')::int then null else public.w_grado_xp(g + 1) end,
    'punti', public.w_punti_liberi(me),
    'abil', s.abil, 'equip', s.equip,
    'prog', jsonb_build_object('abil_max', c->'abil_max', 'abil_secs', c->'abil_secs', 'abil_legno', c->'abil_legno', 'esp_bottino', c->'esp_bottino',
              'esp_km', c->'esp_km', 'esp_reclut', c->'esp_reclut', 'res_energia', c->'res_energia', 'res_ric_min', c->'res_ric_min',
              'comb_pct', c->'comb_pct', 'cerc_pct', c->'cerc_pct', 'merc_comm', c->'merc_comm', 'grado_benefici', c->'grado_benefici'),
    'energia', s.energia, 'energia_max', public.w_en_max(s.abil), 'ricarica_min', public.w_en_ric(s.abil),
    'cibo_per_energia', (public.w_en_cfg()->>'cibo_per_energia')::int,
    'prossima_s', case when s.energia >= public.w_en_max(s.abil) then 0
                       else greatest(0, round(extract(epoch from (s.energia_at + make_interval(mins => public.w_en_ric(s.abil)) - now()))))::int end,
    'raggio_km', public.w_sup_raggio(s.xp, s.abil),
    -- 075: spedizioni insieme = Esploratori reclutati + 1 (il superstite principale); la Radio accorcia la durata
    'max_sped', 1 + (select count(*) from public.world_compagni c where c.user_id = me and c.spec = 'esploratore'),
    'radio', public.w_eq(s.equip, 'radio'), 'radio_pct', (kq->>'radio_pct')::int,
    'unita', (select json_agg(u0.u order by u0.o, u0.id) from (
        select 0 as o, 0::bigint as id, json_build_object('tipo', 'io', 'nome', coalesce(nullif(s.nome, ''), 'Il tuo superstite'),
          'libero', not exists (select 1 from public.world_spedizioni z where z.user_id = me and z.stato = 'via' and z.unita = 'io'),
          'end_at', (select z.end_at from public.world_spedizioni z where z.user_id = me and z.stato = 'via' and z.unita = 'io' limit 1),
          'sped', (select z.id from public.world_spedizioni z where z.user_id = me and z.stato = 'via' and z.unita = 'io' limit 1)) as u
        union all
        select 1, c.id, json_build_object('tipo', 'compagno', 'id', c.id, 'nome', c.nome, 'bid', c.bid, 'salute', round(c.salute, 1),
          'vera', exists (select 1 from public.world_homes h where h.user_id = me and h.building_id = c.bid and h.status in ('home','pending')),
          'cura', ceil((kq->>'salute_max')::numeric - c.salute)::int * (kq->>'cura_cibo')::int,
          'stato', case when c.sped_id is not null then 'in_sped' when c.attacco_id is not null or c.sfollato then 'fuori'
                        when c.bid is null then 'senza_letto' when c.salute < (kq->>'esploratore_salute_partenza')::numeric then 'ferito' else 'libero' end,
          'end_at', (select z.end_at from public.world_spedizioni z where z.id = c.sped_id), 'sped', c.sped_id,
          'lat', (select q.lat from public.w_casa_pt(me, c.bid) q), 'lon', (select q.lon from public.w_casa_pt(me, c.bid) q))
        from public.world_compagni c where c.user_id = me and c.spec = 'esploratore') u0(o, id, u)),
    'serie', case when s.serie_day >= today - 1 then s.serie else 0 end,
    'serie_oggi', coalesce(s.serie_day = today, false),
    'share_oggi', coalesce(s.share_day = today, false),
    'inviti', inv,
    'notte', extract(hour from now() at time zone 'Europe/Rome') >= 20 or extract(hour from now() at time zone 'Europe/Rome') < 7,
    'spedizioni', (select coalesce(json_agg(json_build_object('id', x.id, 'kind', x.kind, 'nome', x.nome, 'lat', x.lat, 'lon', x.lon, 'km', x.km,
                     'start_at', x.start_at, 'end_at', x.end_at, 'rischio', x.rischio, 'stato', x.stato, 'esito', x.esito,
                     'unita', x.unita, 'compagno', x.compagno_id, 'chi', x.calc->>'chi', 'radio', x.radio, 'durata_base', x.durata_base,
                     'casa', x.casa, 'casa_lat', x.casa_lat, 'casa_lon', x.casa_lon, 'casa_nome', x.casa_nome, 'cassa', x.calc->>'cassa') order by x.o, x.end_at desc), '[]'::json)
                   from (select a.*, 0 as o from public.world_spedizioni a where a.user_id = me and a.stato = 'via'
                         union all
                         select y.*, 1 from (select * from public.world_spedizioni b where b.user_id = me and b.stato <> 'via' and b.end_at > now() - interval '24 hours'
                                             order by b.end_at desc limit 8) y) x));
end $$;

create or replace function public.world_missioni() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); k jsonb := public.w_gem_cfg(); L jsonb := '[]'::jsonb;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_cantieri_tick(); perform public.w_sup_lavori_tick(); perform public.w_scontri_tick(); perform public.w_attacchi_tick();
  -- 🔨 cantieri delle case
  L := L || coalesce((select jsonb_agg(jsonb_build_object('tipo','cantiere','id',c.id,'ic',case c.tipo when 'potenzia' then '🏗️' when 'restaura' then '🔧' else '🔨' end,
      'titolo', case c.tipo when 'potenzia' then 'Potenziamento ' || coalesce(c.def_kind,'') || ' → ' || coalesce(c.def_level::text,'') when 'restaura' then 'Restauro ' || coalesce(c.def_kind,'') else 'Riparazione' end,
      'meta', case when c.home then '❤️ Casa tua' else '🔑 Casa comprata' end, 'inizio', c.inizio, 'fine', c.fine,
      'secondi', greatest(0, extract(epoch from c.fine - now()))::int, 'gemme', public.w_gem_costo(c.fine, now()), 'bid', c.bid))
    from public.world_cantieri c where c.user_id = me and c.stato = 'lavori'), '[]'::jsonb);
  -- 🧑 sviluppi del superstite
  L := L || coalesce((select jsonb_agg(jsonb_build_object('tipo','sup','id',l.id,'ic','⬆️',
      'titolo', case l.tipo when 'stat' then 'Sviluppo ' || l.chiave when 'abil' then 'Abilità ' || l.chiave else 'Attrezzo ' || l.chiave end || ' · grado ' || l.grado,
      'meta', '🧑 Il tuo superstite', 'inizio', l.inizio, 'fine', l.fine, 'secondi', greatest(0, extract(epoch from l.fine - now()))::int, 'gemme', public.w_gem_costo(l.fine, now())))
    from public.world_sup_lavori l where l.user_id = me and l.stato = 'lavori'), '[]'::jsonb);
  -- 🎒 spedizioni (tornate = da raccogliere)
  L := L || coalesce((select jsonb_agg(jsonb_build_object('tipo','spedizione','id',p.id,'ic','🎒','titolo','Spedizione', 'meta', coalesce(p.calc->>'chi', '') || case when p.calc ? 'chi' then ' → ' else '' end || coalesce(p.nome,'') || ' · ' || p.km || ' km' || case when p.casa_nome is not null then ' · da ' || lower(p.casa_nome) else '' end,
    'chi', p.calc->>'chi', 'casa', p.casa, 'casa_nome', p.casa_nome, 'unita', p.unita, 'lat', p.lat, 'lon', p.lon,
      'inizio', p.start_at, 'fine', p.end_at, 'secondi', greatest(0, extract(epoch from p.end_at - now()))::int, 'pronto', p.end_at <= now(),
      'gemme', case when p.end_at > now() then public.w_gem_costo(p.end_at, now()) end))
    from public.world_spedizioni p where p.user_id = me and p.stato = 'via'), '[]'::jsonb);
  -- 🧟 superstite verso lo zombie (arrivato = pronto per l'arena)
  L := L || coalesce((select jsonb_agg(jsonb_build_object('tipo','scontro','id',s.id,'ic',t.ic,'titolo','Verso ' || t.nome || ' · Lv ' || s.livello,
      'meta', '🎒 Superstite · ' || coalesce(s.km::text,'') || ' km', 'lat', s.zlat, 'lon', s.zlon, 'zid', s.zid, 'tipo_z', s.tipo, 'inizio', s.creato, 'fine', s.arrivo, 'scade', s.scade,
      'secondi', greatest(0, extract(epoch from s.arrivo - now()))::int, 'pronto', s.stato = 'pronto',
      'gemme', case when s.stato = 'viaggio' then public.w_gem_costo(s.arrivo, now()) end))
    from public.world_scontri s join public.w_zm_tipi() t on t.k = s.tipo where s.user_id = me and s.modo = 'superstite' and s.stato in ('viaggio','pronto')), '[]'::jsonb);
  -- ⚔️ i tuoi attacchi in viaggio (mai prima di 5 minuti dall'arrivo)
  L := L || coalesce((select jsonb_agg(jsonb_build_object('tipo','attacco','id',a.id,'ic','⚔️','titolo','Attacco a @' || coalesce(pp.nick,'?'),
      'meta', coalesce(a.km::text,'') || ' km', 'inizio', a.partenza, 'fine', a.impatto, 'secondi', greatest(0, extract(epoch from a.impatto - now()))::int,
      'gemme', case when a.impatto > now() + make_interval(mins => (k->>'attacco_min_rimasti')::int)
        then public.w_gem_costo(a.impatto, now() + make_interval(mins => (k->>'attacco_min_rimasti')::int)) end))
    from public.world_attacchi a left join public.profili_pubblici pp on pp.user_id = a.vittima where a.attaccante = me and a.stato = 'viaggio'), '[]'::jsonb);
  -- 🛡️ i tuoi rinforzi in viaggio
  L := L || coalesce((select jsonb_agg(jsonb_build_object('tipo','rinforzo','id',r.id,'ic','🛡️','titolo','Rinforzi per @' || coalesce(pp.nick,'?'),
      'meta', coalesce(r.km::text,'') || ' km', 'inizio', r.partenza, 'fine', r.arrivo, 'secondi', greatest(0, extract(epoch from r.arrivo - now()))::int,
      'gemme', public.w_gem_costo(r.arrivo, now())))
    from public.world_attacchi_rinforzi r join public.world_attacchi a on a.id = r.attacco_id left join public.profili_pubblici pp on pp.user_id = a.vittima
    where r.helper = me and r.arrivo > now() and a.stato = 'viaggio'), '[]'::jsonb);
  -- 🚨 attacchi in arrivo a te (solo da guardare: si risponde con Prepara e rinforzi)
  L := L || coalesce((select jsonb_agg(jsonb_build_object('tipo','arrivo','id',a.id,'ic','🚨','titolo','Attacco in arrivo da @' || coalesce(pp.nick,'?'),
      'meta', case when a.casa_vera then '❤️ Casa tua' else '🔑 Casa comprata' end, 'inizio', a.partenza, 'fine', a.impatto,
      'secondi', greatest(0, extract(epoch from a.impatto - now()))::int))
    from public.world_attacchi a left join public.profili_pubblici pp on pp.user_id = a.attaccante where a.vittima = me and a.stato = 'viaggio'), '[]'::jsonb);
  return json_build_object('ok', true, 'cfg', json_build_object('min_per_gemma', k->'min_per_gemma', 'subito_min', k->'subito_min'),
    'missioni', (select coalesce(jsonb_agg(x order by (x->>'pronto')::boolean desc nulls last, (x->>'fine')::timestamptz), '[]'::jsonb) from jsonb_array_elements(L) x));
end $$;

-- permessi
do $p$ declare f text; begin
  foreach f in array array['public.w_sped_origine(uuid, double precision, double precision)',
      'public.w_sped_avvia(uuid, text, text, double precision, double precision, bigint, text)',
      'public.w_sped_avvia(uuid, text, text, double precision, double precision, bigint)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    if exists (select 1 from pg_roles where rolname = 'service_role') then execute format('grant execute on function %s to service_role', f); end if;
  end loop;
  foreach f in array array['public.world_sped_parti_da(text, text, double precision, double precision, bigint, text)',
      'public.world_cassa_manda2(text, bigint, text)','public.world_cassa_manda(text)','public.world_sup_info()','public.world_missioni()'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $p$;

-- controllo: deve comparire "partenze sistemate"
select 'partenze sistemate' as controllo;
