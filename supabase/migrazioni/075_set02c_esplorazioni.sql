-- =====================================================================
-- ZombieSafeHouse · MIGRAZIONE 075 — SET-02c: 🎒 esplorazioni individuali e 📻 Radio (punto 18.4–18.8)
-- • Ogni spedizione la fa UNA unità: il superstite principale (al massimo una personale alla volta) oppure un
--   compagno 🎒 Esploratore (una alla volta ciascuno). Spedizioni insieme = Esploratori reclutati + 1.
-- • L'Esploratore parte dalla casa dove dorme (distanza, raggio e costi da lì, posizione presa dal server);
--   parte solo al 100% di salute, non in missione, non senza letto; torna libero solo dopo il "Raccogli".
-- • 📻 Radio: non dà più spedizioni in più; accorcia la durata del 5% per livello (0–3). Durata = ordinaria × (1 − bonus).
-- • Stesso motore di prima (w_sped_calc, mezzi, energia, carburante, cibo, rischio, tesori, 12 ore per posto).
-- • Spedizioni partite prima della 075: unita = 'vecchia', finiscono e si raccolgono come prima, non occupano nessuno.
-- Regole in w_squadra_cfg() (radio_pct, radio_max, sped_personali, sped_ko_danno). Si può eseguire più volte.
-- =====================================================================

alter table public.world_spedizioni add column if not exists unita text;
alter table public.world_spedizioni add column if not exists compagno_id bigint;
alter table public.world_spedizioni add column if not exists casa text;
alter table public.world_spedizioni add column if not exists radio integer not null default 0;
alter table public.world_spedizioni add column if not exists durata_base integer;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'world_spedizioni_unita_ok') then
    alter table public.world_spedizioni add constraint world_spedizioni_unita_ok check (unita is null or unita in ('io','compagno','vecchia'));
  end if;
end $$;
-- compatibilità: le spedizioni in viaggio partite prima non appartengono a nessuna unità
update public.world_spedizioni set unita = 'vecchia' where stato = 'via' and unita is null;
create index if not exists world_spedizioni_via on public.world_spedizioni(user_id) where stato = 'via';
-- un compagno è fuori in spedizione finché non si raccoglie
alter table public.world_compagni add column if not exists sped_id bigint;
create unique index if not exists world_spedizioni_io_una on public.world_spedizioni(user_id) where stato = 'via' and unita = 'io';
create unique index if not exists world_spedizioni_comp_una on public.world_spedizioni(compagno_id) where stato = 'via' and compagno_id is not null;

create or replace function public.w_squadra_cfg() returns jsonb language sql immutable as $$
  select jsonb_build_object(
    'letti', 4,                       -- posti per casa o appartamento
    'forza_difensore', 5, 'forza_combattente', 5,
    'salute_max', 100, 'salute_min', 1, -- 1% = soglia provvisoria per i danni non letali
    'ferita_pct', 0.10, 'ferita_min', 1,
    'danni', jsonb_build_array(0, 10, 17, 25),  -- lieve, normale, grave (come w_pvp_cfg.integ)
    'cura_cibo', 1,                   -- 🥫 per punto di salute
    'cibo_giorno', 3, 'fame_via', 3, 'giorni_max', 7,
    'esploratori_livello', 1,         -- Esploratori per livello dell'abilità Esploratore
    'esploratore_salute_partenza', 100,
    'recluta_ore', 24,                -- quanto resta in attesa un superstite salvato
    'cibo_viaggio', 1, 'porta_min', 30,
    'migrazione_salute_feriti', 83,
    -- SET-02c (075): esplorazioni
    'radio_pct', 5, 'radio_max', 3,   -- −5% di durata delle spedizioni per livello della Radio (0–3)
    'sped_personali', 1,              -- spedizioni personali del superstite principale nello stesso momento
    'sped_ko_danno', 0,               -- ferita all'Esploratore se la spedizione va male (0 = nessuna, come prima)   -- 074: chi era ferito prima diventa 83%
    -- chiavi di prima (065), lette solo dalle vecchie app
    'forza_base', 5, 'forza_gradi', 0, 'ferita_ore', 0); $$;

create or replace function public.w_squadra_letti(p_user uuid) returns void
  language plpgsql security definer set search_path to 'public' as $$
declare r record; lb text;
begin
  if p_user is null then return; end if;
  insert into public.world_squadra(user_id) values (p_user) on conflict do nothing;
  perform 1 from public.world_squadra where user_id = p_user for update;
  -- chi era partito con un attacco già finito torna
  update public.world_compagni c set attacco_id = null where c.user_id = p_user and c.attacco_id is not null
    and not exists (select 1 from public.world_attacchi a where a.id = c.attacco_id and a.stato = 'viaggio');
  for r in select c.id, (c.attacco_id is not null or c.sped_id is not null) as fuori from public.world_compagni c
            where c.user_id = p_user
              and ((c.bid is not null and not exists (select 1 from public.w_case_possedute(p_user) p where p.bid = c.bid))
                   or (c.bid is null and c.sfollato))
            order by (c.attacco_id is not null or c.sped_id is not null) desc, c.salute desc, c.id loop
    lb := public.w_letto_libero(p_user);
    if lb is not null then
      update public.world_compagni set bid = lb, sfollato = false where id = r.id;
    elsif r.fuori then
      update public.world_compagni set bid = null, sfollato = true where id = r.id;   -- il letto si cerca al ritorno
    else
      perform public.w_comp_perdi(r.id, 'senza_letto');
    end if;
  end loop;
  -- compagni di prima del 074 rimasti senza letto: prendono un letto libero se c'è (poi si sceglie chi tenere)
  for r in select id from public.world_compagni where user_id = p_user and bid is null and not sfollato order by salute desc, id loop
    lb := public.w_letto_libero(p_user);
    exit when lb is null;
    update public.world_compagni set bid = lb where id = r.id;
  end loop;
end $$;

create or replace function public.world_squadra_tieni(p_tieni bigint[]) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); k jsonb := public.w_squadra_cfg(); cap int; n int; serve int; r record; persi text[] := '{}';
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_squadra_sistema(me);
  if not exists (select 1 from public.world_compagni where user_id = me and bid is null and not sfollato) then
    return json_build_object('ok', false, 'msg', 'Tutti i compagni hanno già un letto');
  end if;
  select count(*) * (k->>'letti')::int into cap from public.w_case_letti(me);
  select count(*) into n from public.world_compagni where user_id = me;
  serve := least(n, cap);
  if p_tieni is null or (select count(distinct x) from unnest(p_tieni) x) <> serve
     or exists (select 1 from unnest(p_tieni) x where not exists (select 1 from public.world_compagni c where c.id = x and c.user_id = me)) then
    return json_build_object('ok', false, 'msg', 'Scegli esattamente ' || serve || ' compagni da tenere', 'serve', serve);
  end if;
  if exists (select 1 from public.world_compagni c where c.user_id = me and (c.attacco_id is not null or c.sped_id is not null) and not (c.id = any(p_tieni))) then
    return json_build_object('ok', false, 'msg', 'Chi è fuori in missione resta per forza: sceglilo tra quelli da tenere');
  end if;
  for r in select id, nome from public.world_compagni where user_id = me and not (id = any(p_tieni)) order by id loop
    perform public.w_comp_perdi(r.id, 'scelta');
    persi := persi || r.nome;
  end loop;
  perform public.w_squadra_letti(me);
  return json_build_object('ok', true, 'persi', to_jsonb(persi), 'msg', '🛏️ Ora ogni compagno ha un letto');
end $$;

create or replace function public.world_squadra_cura(p_id bigint, p_punti integer default null) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); k jsonb := public.w_squadra_cfg(); c public.world_compagni; manca int; punti int; costo int; resta int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_squadra_sistema(me);
  select * into c from public.world_compagni where id = p_id and user_id = me for update;
  if c.id is null then return json_build_object('ok', false, 'msg', 'Compagno non trovato'); end if;
  if c.attacco_id is not null or c.sped_id is not null or c.sfollato then return json_build_object('ok', false, 'msg', 'È fuori in missione: lo curi quando torna'); end if;
  manca := ceil((k->>'salute_max')::numeric - c.salute)::int;
  if manca <= 0 then return json_build_object('ok', false, 'msg', 'È già in piena salute'); end if;
  punti := least(manca, coalesce(p_punti, manca));
  if punti <= 0 then return json_build_object('ok', false, 'msg', 'Niente da curare'); end if;
  costo := punti * (k->>'cura_cibo')::int;
  update public.world_wallet set cibo = cibo - costo where user_id = me and cibo >= costo returning cibo into resta;
  if resta is null then
    return json_build_object('ok', false, 'msg', 'Serve 🥫 ' || costo || ' (1 a punto di salute)', 'cibo_poco', true, 'costo', costo);
  end if;
  update public.world_compagni set salute = least((k->>'salute_max')::numeric, salute + punti) where id = p_id returning * into c;
  return json_build_object('ok', true, 'salute', c.salute, 'costo', costo, 'cibo', resta, 'msg', '🩹 ' || c.nome || ' è al ' || round(c.salute) || '%');
end $$;

create or replace function public.world_squadra_sposta(p_id bigint, p_bid text) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); k jsonb := public.w_squadra_cfg(); c public.world_compagni;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_squadra_sistema(me);
  select * into c from public.world_compagni where id = p_id and user_id = me for update;
  if c.id is null then return json_build_object('ok', false, 'msg', 'Compagno non trovato'); end if;
  if c.attacco_id is not null or c.sped_id is not null or c.sfollato then return json_build_object('ok', false, 'msg', 'È fuori in missione'); end if;
  if c.bid is not distinct from p_bid then return json_build_object('ok', false, 'msg', 'Dorme già lì'); end if;
  if not exists (select 1 from public.w_case_letti(me) l where l.bid = p_bid) then return json_build_object('ok', false, 'msg', 'Non è una tua casa'); end if;
  if (select count(*) from public.world_compagni where user_id = me and bid = p_bid) >= (k->>'letti')::int then
    return json_build_object('ok', false, 'msg', 'Niente letti liberi in quella casa (4 per casa)'); end if;
  update public.world_compagni set bid = p_bid where id = p_id;
  return json_build_object('ok', true, 'msg', '🛏️ Spostato');
end $$;

create or replace function public.world_squadra_info() returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); k jsonb := public.w_squadra_cfg(); s public.world_squadra; cap int; emax int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_squadra_sistema(me);
  select * into s from public.world_squadra where user_id = me;
  update public.world_squadra set via = '{}', persi = '[]'::jsonb where user_id = me and (cardinality(via) > 0 or jsonb_array_length(persi) > 0);
  select count(*) * (k->>'letti')::int into cap from public.w_case_letti(me);
  emax := public.w_esploratori_max(me);
  return json_build_object('ok', true, 'v', 2, 'forza', (k->>'forza_difensore')::int,
    'grado', public.w_grado(coalesce((select xp from public.world_superstite where user_id = me), 0)),
    'cibo', coalesce((select w.cibo from public.world_wallet w where w.user_id = me), 0), 'cfg', k,
    'andati', to_jsonb(coalesce(s.via, '{}')), 'persi', coalesce(s.persi, '[]'::jsonb),
    'porta', case when s.porta_at > now() - make_interval(mins => (k->>'porta_min')::int) then s.porta else 0 end,
    'capienza', cap,
    'occupati', (select count(*) from public.world_compagni c where c.user_id = me and c.bid is not null),
    'senza_letto', (select count(*) from public.world_compagni c where c.user_id = me and c.bid is null and not c.sfollato),
    'esploratori', json_build_object('n', (select count(*) from public.world_compagni c where c.user_id = me and c.spec = 'esploratore'), 'max', emax),
    'reclute', coalesce((select json_agg(json_build_object('id', r.id, 'nome', r.nome, 'scade_at', r.scade_at) order by r.id)
        from public.world_reclute r where r.user_id = me and r.scade_at > now()), '[]'::json),
    'compagni', coalesce((select json_agg(json_build_object('id', c.id, 'nome', c.nome, 'bid', c.bid, 'fame', c.fame, 'spec', c.spec,
        'salute', round(c.salute, 1), 'in_attacco', c.attacco_id is not null, 'in_sped', c.sped_id is not null, 'sfollato', c.sfollato,
        'cura', ceil((k->>'salute_max')::numeric - c.salute)::int * (k->>'cura_cibo')::int,
        'forza', case c.spec when 'difensore' then round(public.w_comp_val(c.salute, (k->>'forza_difensore')::numeric), 2)
                             when 'combattente' then round(public.w_comp_val(c.salute, (k->>'forza_combattente')::numeric), 2) else 0 end,
        'ferito_fino', null) order by c.id) from public.world_compagni c where c.user_id = me), '[]'::json),
    'case', coalesce((select json_agg(json_build_object('bid', l.bid, 'vera', l.vera, 'letti', (k->>'letti')::int,
        'dormono', (select count(*) from public.world_compagni c where c.user_id = me and c.bid = l.bid),
        'difesa', public.w_squadra_pts(l.bid)) order by l.vera desc, l.bid) from public.w_case_letti(me) l), '[]'::json));
end $$;

-- 📍 posizione di una tua casa (casa vera o comprata), letta dal server
create or replace function public.w_casa_pt(p_user uuid, p_bid text) returns table(lat double precision, lon double precision)
  language sql stable security definer set search_path to 'public' as $$
  select x.lat, x.lon from (
    select h.lat, h.lon, 0 as o from public.world_homes h where h.user_id = p_user and h.building_id = p_bid and h.status in ('home','pending')
    union all
    select b.lat, b.lon, 1 from public.world_buildings b where b.owner = p_user and b.building_id = p_bid) x
  order by x.o limit 1; $$;

-- 📻 durata con la Radio: ordinaria × (1 − 5% × livello)
create or replace function public.w_radio_durata(p_min integer, p_radio integer) returns integer language sql immutable as $$
  select greatest(1, round(p_min * (1 - least((public.w_squadra_cfg()->>'radio_max')::int, greatest(0, coalesce(p_radio, 0)))
                                        * (public.w_squadra_cfg()->>'radio_pct')::numeric / 100.0)))::int; $$;

-- 🎒 avvio di una spedizione: superstite principale (p_compagno null) o un Esploratore
create or replace function public.w_sped_avvia(me uuid, p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint)
  returns json language plpgsql security definer set search_path to 'public' as $$
declare s public.world_superstite; cp public.world_compagni; k jsonb := public.w_squadra_cfg(); spid uuid; km numeric; c json; en int; mins int; base int; rd int;
  h int; nid bigint; notte boolean; co json; cc int; ck int; w public.world_wallet; mz text; casa text; clat double precision; clon double precision; chi text;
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
  if p_compagno is null then
    if (select count(*) from public.world_spedizioni where user_id = me and stato = 'via' and unita = 'io') >= (k->>'sped_personali')::int then
      return json_build_object('ok', false, 'occupato', true, 'msg', 'Sei già fuori in spedizione: raccogli quella prima di ripartire (o manda un 🎒 Esploratore)');
    end if;
    km := public.w_sped_km(me, p_lat, p_lon);
    chi := coalesce(nullif(s.nome, ''), 'Il tuo superstite');
  else
    perform public.w_squadra_sistema(me);
    select * into cp from public.world_compagni where id = p_compagno and user_id = me for update;
    if cp.id is null then return json_build_object('ok', false, 'msg', 'Compagno non trovato'); end if;
    if cp.spec is distinct from 'esploratore' then return json_build_object('ok', false, 'msg', 'Solo gli 🎒 Esploratori fanno spedizioni'); end if;
    if cp.sped_id is not null or cp.attacco_id is not null or cp.sfollato then
      return json_build_object('ok', false, 'occupato', true, 'msg', cp.nome || ' è già fuori: torna libero dopo il 📦 Raccogli'); end if;
    if cp.bid is null then return json_build_object('ok', false, 'msg', cp.nome || ' non ha un letto: dagli una casa prima'); end if;
    if cp.salute < (k->>'esploratore_salute_partenza')::numeric then
      return json_build_object('ok', false, 'ferito', true, 'cura', ceil((k->>'salute_max')::numeric - cp.salute)::int * (k->>'cura_cibo')::int,
        'msg', format('%s è al %s%%: parte solo in piena salute. 🩹 Curalo con 🥫 %s', cp.nome, round(cp.salute), ceil((k->>'salute_max')::numeric - cp.salute)::int * (k->>'cura_cibo')::int));
    end if;
    select q.lat, q.lon into clat, clon from public.w_casa_pt(me, cp.bid) q;
    if clat is null then return json_build_object('ok', false, 'msg', cp.nome || ' dorme in una casa che non trovo: spostalo in un’altra'); end if;
    km := round(public.w_km(clat, clon, p_lat, p_lon)::numeric, 2);
    casa := cp.bid; chi := cp.nome;
  end if;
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
  insert into public.world_spedizioni(user_id, kind, nome, lat, lon, km, end_at, rischio, energia, calc, unita, compagno_id, casa, radio, durata_base)
    values (me, p_kind, left(coalesce(nullif(trim(p_nome), ''), 'Posto senza nome'), 60), p_lat, p_lon, km, now() + make_interval(mins => mins), (c->>'rischio')::int, en,
            (c::jsonb || co::jsonb), case when p_compagno is null then 'io' else 'compagno' end, p_compagno, casa, rd, base)
    returning world_spedizioni.id into nid;
  if p_compagno is not null then update public.world_compagni set sped_id = nid where id = p_compagno; end if;
  if spid is not null then
    update public.world_spedizioni set calc = calc || jsonb_build_object('sponsor', spid) where id = nid;
    insert into public.sponsor_events(sponsor_id, kind) values (spid, 'spedizione');
  end if;
  return json_build_object('ok', true, 'id', nid, 'min', mins, 'min_base', base, 'radio', rd, 'energia', en, 'cibo', cc, 'carb', ck, 'end_at', now() + make_interval(mins => mins),
    'mezzo', mz, 'cap', public.w_mz_cap(mz), 'chi', chi, 'compagno', p_compagno,
    'msg', format('🎒 %s è partito %s! Torna fra %s min%s · 🥫 −%s%s%s · bottino ×%s', chi, public.w_mz_nome(mz), mins,
      case when rd > 0 then format(' (📻 −%s%%)', rd * (k->>'radio_pct')::int) else '' end,
      cc, case when ck > 0 then ' ⛽ −' || ck else '' end, case when en > 0 then ' 🔋 −' || en else '' end, replace(public.w_mz_cap(mz)::text, '.', ',')));
end $$;

-- per le app di prima e per le casse dal divano: parte il superstite principale
create or replace function public.world_sped_parti(p_kind text, p_nome text, p_lat double precision, p_lon double precision) returns json
  language sql security definer set search_path to 'public' as $$
  select public.w_sped_avvia(auth.uid(), p_kind, p_nome, p_lat, p_lon, null); $$;

-- scegli chi parte: p_compagno null = il superstite principale
create or replace function public.world_sped_parti_unita(p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint) returns json
  language sql security definer set search_path to 'public' as $$
  select public.w_sped_avvia(auth.uid(), p_kind, p_nome, p_lat, p_lon, p_compagno); $$;


-- 📦 Raccogli: premi come prima; l'Esploratore torna libero solo adesso
create or replace function public.world_sped_raccogli(p_id bigint) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); x public.world_spedizioni; s public.world_superstite; w public.world_wallet; c jsonb; b int; ko boolean;
  cp public.world_compagni; kq jsonb := public.w_squadra_cfg(); fer numeric := 0;
  l int := 0; f int := 0; k int := 0; e int := 0; xp int; mt int := 0; got json; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD'); g0 int; tes int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into x from public.world_spedizioni where id = p_id and user_id = me for update;
  if x.id is null or x.stato <> 'via' then return json_build_object('ok', false, 'msg', 'Spedizione già raccolta'); end if;
  if x.end_at > now() then return json_build_object('ok', false, 'msg', 'Non è ancora tornato'); end if;
  s := public.w_sup(me); g0 := public.w_grado(s.xp); c := x.calc;
  ko := random() * 100 < x.rischio;
  b := round((c->>'bottino')::int * coalesce((c->>'cap')::numeric, 1)); if ko then b := b / 2; end if;
  case x.kind
    when 'cibo' then f := b;
    when 'legno' then l := b;
    when 'carb' then k := round(b * 0.6);
    when 'farmaco' then f := b / 2; e := case when ko then 1 else 2 end;
    when 'sponsor' then l := b / 2; f := b / 2; k := b / 3;
    else l := b / 3; f := b / 3; k := b / 3;
  end case;
  got := public.w_res(me, l, f, k);
  if e > 0 then perform public.w_en_add(me, e); end if;
  xp := (c->>'xp')::int + case when x.kind = 'sponsor' then 5 else 0 end; if ko then xp := xp / 2; end if;
  perform public.w_xp(me, xp);
  w := public.w_wallet(me); tes := coalesce((w.caps->>('tesori:' || day))::int, 0);
  if random() * 100 < (c->>'tesoro')::int and tes < 5 then
    mt := least(60, 15 + 5 * g0);
    update public.world_wallet set caps = jsonb_set(caps, array['tesori:' || day], to_jsonb(tes + 1)) where user_id = me;
    perform public.w_pay(me, mt, 'Spedizione: tesoro trovato');
  end if;
  update public.world_spedizioni set stato = 'raccolta', avvisato = true,
    esito = jsonb_build_object('ko', ko, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int, 'carb', (got->>'carb')::int, 'energia', e, 'xp', xp, 'mattoni', mt)
    where id = p_id;
  -- 🎒 l'Esploratore torna libero (ed eventualmente ferito se è andata male, secondo w_squadra_cfg.sped_ko_danno)
  if x.compagno_id is not null then
    fer := case when ko then coalesce((kq->>'sped_ko_danno')::numeric, 0) else 0 end;
    update public.world_compagni set sped_id = null, salute = greatest((kq->>'salute_min')::numeric, salute - fer)
     where id = x.compagno_id and sped_id = x.id returning * into cp;
    perform public.w_squadra_letti(me);   -- se nel frattempo aveva perso il letto, ne cerca uno (o se ne va)
  end if;
  s := public.w_sup(me);
  return json_build_object('ok', true, 'ko', ko, 'compagno', x.compagno_id, 'chi', coalesce(cp.nome, x.calc->>'chi'), 'ferita', fer, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int, 'carb', (got->>'carb')::int,
    'energia', e, 'xp', xp, 'mattoni', mt, 'grado', public.w_grado(s.xp), 'salito', public.w_grado(s.xp) > g0,
    'msg', case when ko then 'Gli zombie l’hanno inseguito: ha portato a casa metà' else 'Spedizione riuscita' end);
end $$;

-- 🧑 scheda del superstite: unità che possono partire, Radio, chi è fuori
create or replace function public.world_sup_info() returns json
  language plpgsql security definer set search_path to 'public' as $$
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
          'end_at', (select z.end_at from public.world_spedizioni z where z.user_id = me and z.stato = 'via' and z.unita = 'io' limit 1)) as u
        union all
        select 1, c.id, json_build_object('tipo', 'compagno', 'id', c.id, 'nome', c.nome, 'bid', c.bid, 'salute', round(c.salute, 1),
          'vera', exists (select 1 from public.world_homes h where h.user_id = me and h.building_id = c.bid and h.status in ('home','pending')),
          'cura', ceil((kq->>'salute_max')::numeric - c.salute)::int * (kq->>'cura_cibo')::int,
          'stato', case when c.sped_id is not null then 'in_sped' when c.attacco_id is not null or c.sfollato then 'fuori'
                        when c.bid is null then 'senza_letto' when c.salute < (kq->>'esploratore_salute_partenza')::numeric then 'ferito' else 'libero' end,
          'end_at', (select z.end_at from public.world_spedizioni z where z.id = c.sped_id),
          'lat', (select q.lat from public.w_casa_pt(me, c.bid) q), 'lon', (select q.lon from public.w_casa_pt(me, c.bid) q))
        from public.world_compagni c where c.user_id = me and c.spec = 'esploratore') u0(o, id, u)),
    'serie', case when s.serie_day >= today - 1 then s.serie else 0 end,
    'serie_oggi', coalesce(s.serie_day = today, false),
    'share_oggi', coalesce(s.share_day = today, false),
    'inviti', inv,
    'notte', extract(hour from now() at time zone 'Europe/Rome') >= 20 or extract(hour from now() at time zone 'Europe/Rome') < 7,
    'spedizioni', (select coalesce(json_agg(json_build_object('id', x.id, 'kind', x.kind, 'nome', x.nome, 'lat', x.lat, 'lon', x.lon, 'km', x.km,
                     'start_at', x.start_at, 'end_at', x.end_at, 'rischio', x.rischio, 'stato', x.stato, 'esito', x.esito,
                     'unita', x.unita, 'compagno', x.compagno_id, 'chi', x.calc->>'chi', 'radio', x.radio, 'durata_base', x.durata_base) order by x.o, x.end_at desc), '[]'::json)
                   from (select a.*, 0 as o from public.world_spedizioni a where a.user_id = me and a.stato = 'via'
                         union all
                         select y.*, 1 from (select * from public.world_spedizioni b where b.user_id = me and b.stato <> 'via' and b.end_at > now() - interval '24 hours'
                                             order by b.end_at desc limit 8) y) x));
end $$;

-- permessi
do $p$ declare f text; begin
  foreach f in array array['public.w_casa_pt(uuid, text)','public.w_radio_durata(integer, integer)',
      'public.w_sped_avvia(uuid, text, text, double precision, double precision, bigint)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    if exists (select 1 from pg_roles where rolname = 'service_role') then execute format('grant execute on function %s to service_role', f); end if;
  end loop;
  foreach f in array array['public.world_sped_parti(text, text, double precision, double precision)',
      'public.world_sped_parti_unita(text, text, double precision, double precision, bigint)','public.world_sped_raccogli(bigint)','public.world_sup_info()'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $p$;

-- controllo: deve comparire "esplorazioni pronte"
select 'esplorazioni pronte' as controllo;
