-- =====================================================================
-- ZombieSafeHouse · MIGRAZIONE 073 — SET-02a: progressione del superstite (punto 18.1)
-- • Le 5 abilità arrivano al livello 20; tempi e costi in 🪵 legno da una tabella sola (w_prog_cfg).
-- • Grado fino a 101 (XP = 50 × (grado − 1)²): un punto abilità per grado, 100 in tutto = tutte le abilità al 20.
--   I benefici automatici del grado (statistiche, raggio, gemme a ogni grado, livello degli zombie…) restano fermi a 50:
--   w_grado resta "grado dei benefici" (massimo 50), w_grado_pieno è il grado vero (massimo 101) e conta solo per i punti.
-- • Benefici delle abilità da tabelle 0–20 (w_prog_cfg): Esploratore (bottino %, raggio km, esploratori reclutabili),
--   Resistenza (energia massima, minuti per 1 energia), Combattente (bonus attacco/difesa), Cercatore (tesori %),
--   Mercante (commissione del cambio). Le formule vecchie che usavano il livello in modo lineare (rischio delle
--   spedizioni, danni negli eventi, boss, caccia, vecchio Mercato) restano com'erano: per loro il livello conta al
--   massimo fino a 5 (9 per Combattente), come prima (w_ab non cambia).
-- • Esploratore: tetto del raggio = 30 km + livello; il bonus bottino si applica dopo il tetto del trasporto.
-- • Mercante: fino al livello 5 come prima (30% − 4 per livello = 10%), poi scende fino al 5% al livello 20
--   (la curva del documento, 25% al livello 5, peggiorava chi l'aveva già: decisione di Alessandro 08/12).
-- • Punto abilità definitivo: niente redistribuzioni; la riga del superstite si blocca durante l'assegnazione
--   (due richieste insieme non usano lo stesso punto).
-- Nessun dato cancellato o convertito: XP, abilità, sviluppi in corso, attrezzi e risorse restano come sono.
-- Si può eseguire più volte.
-- =====================================================================

-- ---------------------------------------------------------------------
-- regole in un posto solo (le legge anche l'app, con world_sup_info → prog)
-- tabelle "per livello" con indice 0…20; tempi e costi con indice 0 = livello 1
-- ---------------------------------------------------------------------
create or replace function public.w_prog_cfg() returns jsonb language sql immutable as $$
  select jsonb_build_object(
    'abil_max', 20, 'grado_max', 101, 'grado_benefici', 50, 'xp_coeff', 50, 'max_lavori', 2,
    'formule_vecchie_max', jsonb_build_object('combattente', 9, 'altre', 5),
    -- livello da raggiungere 1…20: secondi e 🪵 legno
    'abil_secs', jsonb_build_array(90, 600, 1800, 7200, 21600, 43200, 72000, 86400, 129600, 172800,
                                    216000, 259200, 345600, 432000, 518400, 604800, 691200, 777600, 864000, 1036800),
    'abil_legno', jsonb_build_array(10, 20, 30, 40, 50, 70, 90, 120, 150, 180, 220, 260, 300, 350, 400, 460, 520, 600, 700, 800),
    -- benefici per livello 0…20
    'esp_bottino', jsonb_build_array(0, 10, 20, 30, 40, 50, 52, 54, 56, 58, 60, 62, 64, 66, 68, 70, 72, 74, 76, 78, 80),
    'esp_km', jsonb_build_array(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20),
    'esp_reclut', jsonb_build_array(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20),
    'res_energia', jsonb_build_array(10, 11, 12, 13, 14, 15, 15, 15, 16, 16, 16, 16, 17, 17, 18, 18, 18, 19, 19, 20, 20),
    'res_ric_min', jsonb_build_array(120, 110, 100, 90, 80, 70, 68, 66, 64, 62, 60, 58, 56, 54, 52, 50, 48, 46, 44, 42, 40),
    'comb_pct', jsonb_build_array(0, 5, 10, 15, 20, 25, 30, 35, 40, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56),
    'cerc_pct', jsonb_build_array(5, 8, 11, 14, 17, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35),
    'merc_comm', jsonb_build_array(30, 26, 22, 18, 14, 10, 10, 9, 9, 9, 8, 8, 8, 7, 7, 7, 6, 6, 6, 5, 5),
    'raggio_base', 3, 'raggio_tetto', 30,
    'ric_min_minimo', 1); $$;

-- valore di una tabella per un livello (fuori dai limiti: il primo o l'ultimo)
create or replace function public.w_prog_tab(p_k text, p_liv integer) returns numeric language sql immutable as $$
  select (c->p_k->>least(jsonb_array_length(c->p_k) - 1, greatest(0, coalesce(p_liv, 0))))::numeric from (select public.w_prog_cfg() c) x; $$;

-- livello vero di un'abilità (0…20); w_ab resta quello di prima (fermo a 5, Combattente a 9) per le formule vecchie
create or replace function public.w_ab_liv(p_abil jsonb, p_k text) returns integer language sql immutable as $$
  select least((public.w_prog_cfg()->>'abil_max')::int, greatest(0, coalesce((p_abil->>p_k)::int, 0))); $$;

-- grado vero (1…101): conta per i punti abilità; i benefici restano su w_grado (massimo 50)
create or replace function public.w_grado_pieno(p_xp integer) returns integer language sql immutable as $$
  select least((public.w_prog_cfg()->>'grado_max')::int,
               1 + floor(sqrt(greatest(coalesce(p_xp, 0), 0) / (public.w_prog_cfg()->>'xp_coeff')::numeric))::int); $$;

-- punti abilità ancora da usare: (grado vero − 1) − livelli già presi − sviluppi di abilità in corso
create or replace function public.w_punti_liberi(p_user uuid) returns integer language sql stable security definer set search_path to 'public' as $$
  select greatest(0, (public.w_grado_pieno(s.xp) - 1)
    - (select coalesce(sum(public.w_ab_liv(s.abil, k)), 0) from unnest(array['esploratore','resistenza','combattente','cercatore','mercante']) k)
    - (select count(*) from public.world_sup_lavori l where l.user_id = p_user and l.tipo = 'abil' and l.stato = 'lavori'))::int
  from public.world_superstite s where s.user_id = p_user; $$;

-- ---------------------------------------------------------------------
-- benefici delle abilità
-- ---------------------------------------------------------------------
-- 🔋 Resistenza
create or replace function public.w_en_max(p_abil jsonb) returns integer language sql immutable as $$
  select public.w_prog_tab('res_energia', public.w_ab_liv(p_abil, 'resistenza'))::int; $$;
create or replace function public.w_en_ric(p_abil jsonb) returns integer language sql immutable as $$
  select greatest((public.w_prog_cfg()->>'ric_min_minimo')::int, public.w_prog_tab('res_ric_min', public.w_ab_liv(p_abil, 'resistenza'))::int); $$;

-- 🧭 Esploratore: raggio = 3 km + 1 per grado (benefici, max 50) + km dell'abilità, con tetto 30 km + km dell'abilità
create or replace function public.w_sup_raggio(p_xp integer, p_abil jsonb) returns numeric language sql immutable as $$
  select least((c->>'raggio_tetto')::int + e, (c->>'raggio_base')::int + (public.w_grado(p_xp) - 1) + e)::numeric
  from (select public.w_prog_cfg() c, public.w_prog_tab('esp_km', public.w_ab_liv(p_abil, 'esploratore'))::int e) x; $$;

-- 🎒 spedizioni: bottino (tetto del trasporto, poi + % Esploratore) e tesoro (% Cercatore + Torcia) dalle tabelle;
--    durata, energia, rischio e XP come prima (il rischio usa ancora Combattente fino a 9)
create or replace function public.w_sped_calc(p_km numeric, p_abil jsonb, p_equip jsonb, p_notte boolean) returns json language sql immutable as $$
  select json_build_object(
    'min', least(180, round(10 + 14 * p_km))::int,
    'energia', least(3, 1 + floor(p_km / 2.5))::int,
    'rischio', least(60, greatest(3, round(10 + 4 * p_km - 4 * public.w_ab(p_abil,'combattente') - 5 * public.w_eq(p_equip,'arma')
                 + case when p_notte and public.w_eq(p_equip,'torcia') = 0 then 10 else 0 end)))::int,
    'bottino', round(least(25 + 15 * public.w_eq(p_equip,'zaino'), round(10 + 6 * p_km))
                     * (1 + public.w_prog_tab('esp_bottino', public.w_ab_liv(p_abil,'esploratore')) / 100.0))::int,
    'xp', (10 + round(6 * p_km))::int,
    'tesoro', (public.w_prog_tab('cerc_pct', public.w_ab_liv(p_abil,'cercatore')) + 2 * public.w_eq(p_equip,'torcia'))::int); $$;

-- ⚔️ Combattente: bonus di attacco e difesa negli attacchi tra superstiti (frazione: 0,45 = +45%)
create or replace function public.w_comb_bonus(p_user uuid) returns numeric language sql stable security definer set search_path to 'public' as $$
  select public.w_prog_tab('comb_pct', coalesce((select public.w_ab_liv(s.abil, 'combattente') from public.world_superstite s where s.user_id = p_user), 0)) / 100.0; $$;

-- 🤝 Mercante: commissione del cambio (%)
create or replace function public.w_cambio_comm(p_user uuid) returns integer language sql stable security definer set search_path to 'public' as $$
  select public.w_prog_tab('merc_comm', public.w_ab_liv(coalesce((select abil from public.world_superstite where user_id = p_user), '{}'::jsonb), 'mercante'))::int; $$;

-- ---------------------------------------------------------------------
-- 🧠 sviluppo di un'abilità: punto definitivo, tempi e costi della tabella, massimo 20
-- ---------------------------------------------------------------------
-- come w_sup_lavoro_nuovo, ma con la durata in secondi già decisa (le abilità usano la tabella abil_secs)
create or replace function public.w_sup_lavoro_secs(p_user uuid, p_tipo text, p_chiave text, p_grado integer, p_secs integer, p_costo jsonb) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare x public.world_sup_lavori; mins int; l int := coalesce((p_costo->>'legno')::int, 0); m int := coalesce((p_costo->>'mattoni')::int, 0);
begin
  if (select count(*) from public.world_sup_lavori where user_id = p_user and stato = 'lavori') >= (public.w_prog_cfg()->>'max_lavori')::int then
    return json_build_object('ok', false, 'msg', 'Hai già 2 sviluppi in corso: aspetta o completali con 💎'); end if;
  if exists (select 1 from public.world_sup_lavori where user_id = p_user and tipo = p_tipo and chiave = p_chiave and stato = 'lavori') then
    return json_build_object('ok', false, 'msg', 'Questo sviluppo è già in corso'); end if;
  update public.world_wallet set legno = legno - l, mattoni = mattoni - m where user_id = p_user and legno >= l and mattoni >= m;
  if not found then return json_build_object('ok', false, 'msg', format('Servono 🪵 %s%s', l, case when m > 0 then ' e 🧱 ' || m else '' end)); end if;
  if m > 0 then insert into public.world_log(user_id, delta, reason, seen) values (p_user, -m, 'Sviluppo del superstite: ' || p_chiave || ' ' || p_grado, true); end if;
  insert into public.world_sup_lavori(user_id, tipo, chiave, grado, fine, costo)
    values (p_user, p_tipo, p_chiave, p_grado, now() + make_interval(secs => p_secs), p_costo) returning * into x;
  mins := ceil(extract(epoch from x.fine - now()) / 60);
  return json_build_object('ok', true, 'id', x.id, 'fine', x.fine,
    'msg', format('⏳ Sviluppo avviato: pronto fra %s', case when mins >= 1440 then (mins / 1440) || ' g ' || (mins % 1440 / 60) || ' h'
                                                            when mins >= 60 then (mins / 60) || ' h ' || (mins % 60) || ' min' else greatest(1, mins) || ' min' end));
exception when unique_violation then return json_build_object('ok', false, 'msg', 'Questo sviluppo è già in corso');
end $$;

-- statistiche e attrezzi: stessa strada di prima (durata dalla fascia), ora passando da w_sup_lavoro_secs
create or replace function public.w_sup_lavoro_nuovo(p_user uuid, p_tipo text, p_chiave text, p_grado integer, p_fascia integer, p_costo jsonb) returns json
  language sql security definer set search_path to 'public' as $$
  select public.w_sup_lavoro_secs(p_user, p_tipo, p_chiave, p_grado, public.w_sup_durata(p_fascia), p_costo); $$;

create or replace function public.world_sup_abilita(p_k text) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); s public.world_superstite; a int; mx int := (public.w_prog_cfg()->>'abil_max')::int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_k not in ('esploratore','resistenza','combattente','cercatore','mercante') then return json_build_object('ok', false, 'msg', 'Abilità sconosciuta'); end if;
  perform public.w_sup_lavori_tick();
  perform public.w_sup(me);
  -- la riga resta bloccata fino alla fine: due richieste insieme non possono usare lo stesso punto
  select * into s from public.world_superstite where user_id = me for update;
  if public.w_punti_liberi(me) <= 0 then return json_build_object('ok', false, 'msg', 'Nessun punto libero: sali di grado con l’esperienza'); end if;
  a := public.w_ab_liv(s.abil, p_k);
  if a >= mx then return json_build_object('ok', false, 'msg', format('Questa abilità è già al massimo (%s)', mx)); end if;
  return public.w_sup_lavoro_secs(me, 'abil', p_k, a + 1,
    (public.w_prog_cfg()->'abil_secs'->>a)::int, jsonb_build_object('legno', (public.w_prog_cfg()->'abil_legno'->>a)::int));
end $$;

-- fine degli sviluppi: per le abilità conta il livello vero (fino a 20)
create or replace function public.w_sup_lavori_tick() returns integer
  language plpgsql security definer set search_path to 'public' as $$
declare l public.world_sup_lavori; n int := 0;
begin
  for l in select * from public.world_sup_lavori where stato = 'lavori' and fine <= now() order by fine limit 200 for update skip locked loop
    if l.tipo = 'stat' then
      update public.world_superstite set stat = jsonb_set(stat, array[l.chiave], to_jsonb(greatest(coalesce((stat->>l.chiave)::int, 0), l.grado))) where user_id = l.user_id;
    elsif l.tipo = 'abil' then
      update public.world_superstite set abil = jsonb_set(abil, array[l.chiave], to_jsonb(least((public.w_prog_cfg()->>'abil_max')::int, greatest(public.w_ab_liv(abil, l.chiave), l.grado)))) where user_id = l.user_id;
    else
      update public.world_superstite set equip = jsonb_set(equip, array[l.chiave], to_jsonb(greatest(public.w_eq(equip, l.chiave), l.grado))) where user_id = l.user_id;
    end if;
    update public.world_sup_lavori set stato = 'finito' where id = l.id;
    perform public.w_feed_add('sup_lavoro', l.user_id, l.user_id, null, null, l.tipo || '|' || l.chiave || '|' || l.grado);
    n := n + 1;
  end loop;
  return n;
end $$;

-- ---------------------------------------------------------------------
-- 🎖️ scheda del superstite: grado vero, punti, grado dei benefici e tabelle per l'app
-- ---------------------------------------------------------------------
create or replace function public.world_sup_info() returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); s public.world_superstite; inv json; g int; gb int; c jsonb := public.w_prog_cfg(); today date := (now() at time zone 'Europe/Rome')::date;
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
    'max_sped', 1 + public.w_eq(s.equip, 'radio'),
    'serie', case when s.serie_day >= today - 1 then s.serie else 0 end,
    'serie_oggi', coalesce(s.serie_day = today, false),
    'share_oggi', coalesce(s.share_day = today, false),
    'inviti', inv,
    'notte', extract(hour from now() at time zone 'Europe/Rome') >= 20 or extract(hour from now() at time zone 'Europe/Rome') < 7,
    'spedizioni', (select coalesce(json_agg(json_build_object('id', x.id, 'kind', x.kind, 'nome', x.nome, 'lat', x.lat, 'lon', x.lon, 'km', x.km,
                     'start_at', x.start_at, 'end_at', x.end_at, 'rischio', x.rischio, 'stato', x.stato, 'esito', x.esito) order by x.o, x.end_at desc), '[]'::json)
                   from (select a.*, 0 as o from public.world_spedizioni a where a.user_id = me and a.stato = 'via'
                         union all
                         select y.*, 1 from (select * from public.world_spedizioni b where b.user_id = me and b.stato <> 'via' and b.end_at > now() - interval '24 hours'
                                             order by b.end_at desc limit 8) y) x));
end $$;

-- ---------------------------------------------------------------------
-- permessi: le funzioni nuove sono interne (solo il server)
-- ---------------------------------------------------------------------
do $p$ declare f text; begin
  foreach f in array array['public.w_prog_cfg()','public.w_prog_tab(text, integer)','public.w_ab_liv(jsonb, text)','public.w_grado_pieno(integer)',
      'public.w_punti_liberi(uuid)','public.w_sup_lavoro_secs(uuid, text, text, integer, integer, jsonb)'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    if exists (select 1 from pg_roles where rolname = 'service_role') then execute format('grant execute on function %s to service_role', f); end if;
  end loop;
end $p$;

-- controllo: deve comparire "progressione pronta"
select 'progressione pronta' as controllo;
