-- =====================================================================
-- ZombieSafeHouse · RITORNO INDIETRO dalla migrazione 073 (SET-02a, progressione)
-- Solo se si decide di annullare la SET-02a (dopo il Revert della PR). Non tocca i dati.
-- Rimette come prima: energia e ricarica, raggio, calcolo delle spedizioni, bonus Combattente, commissione del Cambio,
-- sviluppo delle abilità (massimo 5, Combattente 9), fine degli sviluppi e scheda del superstite (grado massimo 50).
-- Limiti: chi nel frattempo ha portato un'abilità oltre 5 (Combattente oltre 9) la vede contare come 5 (9) e i punti
-- dei livelli in più tornano liberi; gli sviluppi già avviati finiscono con il loro tempo e costo.
-- Restano (innocue, non usate dalle funzioni di prima): w_prog_cfg, w_prog_tab, w_ab_liv, w_grado_pieno, w_punti_liberi, w_sup_lavoro_secs.
-- Eseguire in un foglio nuovo dell'SQL Editor. In fondo deve comparire "ritorno 073 fatto".
-- =====================================================================

create or replace function public.w_en_max(p_abil jsonb) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select 10 + public.w_ab(p_abil, 'resistenza'); $$;

create or replace function public.w_en_ric(p_abil jsonb) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select 120 - 10 * public.w_ab(p_abil, 'resistenza'); $$;

create or replace function public.w_sup_raggio(p_xp integer, p_abil jsonb) RETURNS numeric
    LANGUAGE sql IMMUTABLE
    AS $$
  select least(30, 3 + 1 * (public.w_grado(p_xp) - 1) + 1 * public.w_ab(p_abil, 'esploratore'))::numeric; $$;

create or replace function public.w_sped_calc(p_km numeric, p_abil jsonb, p_equip jsonb, p_notte boolean) RETURNS json
    LANGUAGE sql IMMUTABLE
    AS $$
  select json_build_object(
    'min', least(180, round(10 + 14 * p_km))::int,
    'energia', least(3, 1 + floor(p_km / 2.5))::int,
    'rischio', least(60, greatest(3, round(10 + 4 * p_km - 4 * public.w_ab(p_abil,'combattente') - 5 * public.w_eq(p_equip,'arma')
                 + case when p_notte and public.w_eq(p_equip,'torcia') = 0 then 10 else 0 end)))::int,
    'bottino', least(25 + 15 * public.w_eq(p_equip,'zaino'), round((10 + 6 * p_km) * (1 + 0.1 * public.w_ab(p_abil,'esploratore'))))::int,
    'xp', (10 + round(6 * p_km))::int,
    'tesoro', (5 + 3 * public.w_ab(p_abil,'cercatore') + 2 * public.w_eq(p_equip,'torcia'))::int); $$;

create or replace function public.w_comb_bonus(p_user uuid) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select (public.w_pvp_cfg()->>'comb_pct')::numeric * coalesce((select public.w_ab(s.abil, 'combattente') from public.world_superstite s where s.user_id = p_user), 0); $$;

create or replace function public.w_cambio_comm(p_user uuid) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select greatest((c->>'comm_min')::int, (c->>'comm')::int - (c->>'comm_mercante')::int
    * public.w_ab(coalesce((select abil from public.world_superstite where user_id = p_user), '{}'::jsonb), 'mercante'))
  from (select public.w_cambio_cfg() c) x; $$;

create or replace function public.w_sup_lavoro_nuovo(p_user uuid, p_tipo text, p_chiave text, p_grado integer, p_fascia integer, p_costo jsonb) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare x public.world_sup_lavori; mins int; l int := coalesce((p_costo->>'legno')::int, 0); m int := coalesce((p_costo->>'mattoni')::int, 0);
begin
  if (select count(*) from public.world_sup_lavori where user_id = p_user and stato = 'lavori') >= (public.w_sup_cfg()->>'max_lavori')::int then
    return json_build_object('ok', false, 'msg', 'Hai già 2 sviluppi in corso: aspetta o completali con 💎'); end if;
  if exists (select 1 from public.world_sup_lavori where user_id = p_user and tipo = p_tipo and chiave = p_chiave and stato = 'lavori') then
    return json_build_object('ok', false, 'msg', 'Questo sviluppo è già in corso'); end if;
  update public.world_wallet set legno = legno - l, mattoni = mattoni - m where user_id = p_user and legno >= l and mattoni >= m;
  if not found then return json_build_object('ok', false, 'msg', format('Servono 🪵 %s%s', l, case when m > 0 then ' e 🧱 ' || m else '' end)); end if;
  if m > 0 then insert into public.world_log(user_id, delta, reason, seen) values (p_user, -m, 'Sviluppo del superstite: ' || p_chiave || ' ' || p_grado, true); end if;
  insert into public.world_sup_lavori(user_id, tipo, chiave, grado, fine, costo)
    values (p_user, p_tipo, p_chiave, p_grado, now() + make_interval(secs => public.w_sup_durata(p_fascia)), p_costo) returning * into x;
  mins := ceil(extract(epoch from x.fine - now()) / 60);
  return json_build_object('ok', true, 'id', x.id, 'fine', x.fine,
    'msg', format('⏳ Sviluppo avviato: pronto fra %s', case when mins >= 60 then (mins / 60) || ' h ' || (mins % 60) || ' min' else greatest(1, mins) || ' min' end));
exception when unique_violation then return json_build_object('ok', false, 'msg', 'Questo sviluppo è già in corso');
end $$;

create or replace function public.world_sup_abilita(p_k text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); s public.world_superstite; liberi int; a int; mx int; inc int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_k not in ('esploratore','resistenza','combattente','cercatore','mercante') then return json_build_object('ok', false, 'msg', 'Abilità sconosciuta'); end if;
  perform public.w_sup_lavori_tick();
  s := public.w_sup(me);
  inc := (select count(*) from public.world_sup_lavori where user_id = me and tipo = 'abil' and stato = 'lavori');
  liberi := (public.w_grado(s.xp) - 1) - inc - (select coalesce(sum(public.w_ab(s.abil, k)), 0) from unnest(array['esploratore','resistenza','combattente','cercatore','mercante']) k);
  a := public.w_ab(s.abil, p_k); mx := case when p_k = 'combattente' then 9 else 5 end;
  if liberi <= 0 then return json_build_object('ok', false, 'msg', 'Nessun punto libero: sali di grado con l’esperienza'); end if;
  if a >= mx then return json_build_object('ok', false, 'msg', format('Questa abilità è già al massimo (%s)', mx)); end if;
  return public.w_sup_lavoro_nuovo(me, 'abil', p_k, a + 1, (public.w_sup_cfg()->>'abil_fascia')::int * (a + 1), jsonb_build_object('legno', 10 * (a + 1)));
end $$;

create or replace function public.w_sup_lavori_tick() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare l public.world_sup_lavori; n int := 0;
begin
  for l in select * from public.world_sup_lavori where stato = 'lavori' and fine <= now() order by fine limit 200 for update skip locked loop
    if l.tipo = 'stat' then
      update public.world_superstite set stat = jsonb_set(stat, array[l.chiave], to_jsonb(greatest(coalesce((stat->>l.chiave)::int, 0), l.grado))) where user_id = l.user_id;
    elsif l.tipo = 'abil' then
      update public.world_superstite set abil = jsonb_set(abil, array[l.chiave], to_jsonb(greatest(public.w_ab(abil, l.chiave), l.grado))) where user_id = l.user_id;
    else
      update public.world_superstite set equip = jsonb_set(equip, array[l.chiave], to_jsonb(greatest(public.w_eq(equip, l.chiave), l.grado))) where user_id = l.user_id;
    end if;
    update public.world_sup_lavori set stato = 'finito' where id = l.id;
    perform public.w_feed_add('sup_lavoro', l.user_id, l.user_id, null, null, l.tipo || '|' || l.chiave || '|' || l.grado);
    n := n + 1;
  end loop;
  return n;
end $$;

-- scheda del superstite come nella 071
create or replace function public.world_sup_info() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); s public.world_superstite; inv json; g int; today date := (now() at time zone 'Europe/Rome')::date;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_wallet(me);
  inv := public.w_sup_inviti(me);
  s := public.w_sup(me);
  g := public.w_grado(s.xp);
  return json_build_object('ok', true,
    'xp', s.xp, 'grado', g, 'xp_da', public.w_grado_xp(g), 'xp_a', public.w_grado_xp(g + 1),
    'punti', greatest(0, (g - 1) - (select coalesce(sum(public.w_ab(s.abil, k)), 0) from unnest(array['esploratore','resistenza','combattente','cercatore','mercante']) k)
                        - (select count(*) from public.world_sup_lavori l where l.user_id = me and l.tipo = 'abil' and l.stato = 'lavori')),
    'abil', s.abil, 'equip', s.equip,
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
    -- 071: prima tutte quelle in viaggio o da raccogliere (stato 'via', mai tagliate), poi le ultime 8 raccolte delle 24 ore
    'spedizioni', (select coalesce(json_agg(json_build_object('id', x.id, 'kind', x.kind, 'nome', x.nome, 'lat', x.lat, 'lon', x.lon, 'km', x.km,
                     'start_at', x.start_at, 'end_at', x.end_at, 'rischio', x.rischio, 'stato', x.stato, 'esito', x.esito) order by x.o, x.end_at desc), '[]'::json)
                   from (select a.*, 0 as o from public.world_spedizioni a where a.user_id = me and a.stato = 'via'
                         union all
                         select y.*, 1 from (select * from public.world_spedizioni b where b.user_id = me and b.stato <> 'via' and b.end_at > now() - interval '24 hours'
                                             order by b.end_at desc limit 8) y) x));
end $$;

select 'ritorno 073 fatto' as controllo;
