-- =====================================================================
-- ZombieSafeHouse · RITORNO INDIETRO dalla migrazione 071 (SET-01)
-- Rimette le funzioni come erano prima (copiate dalle migrazioni 041, 061, 068, 070). Solo se si decide di annullare SET-01.
-- Non tocca i dati. world_casa_entra, world_energia_info, w_en_cfg, w_inf_segna e le colonne lat/lon restano (innocue).
-- Eseguire in un foglio nuovo dell'SQL Editor. In fondo deve comparire "ritorno 071 fatto".
-- =====================================================================

-- da 041_mezzi_superstite.sql
create or replace function public.world_energia_compra(p_n int) returns json
language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); s public.world_superstite; n int; fatti int; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD'); w public.world_wallet;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  s := public.w_sup(me); w := public.w_wallet(me);
  fatti := coalesce((w.caps->>('energia_cibo:' || day))::int, 0);
  if fatti >= 10 then return json_build_object('ok', false, 'msg', 'Oggi hai già convertito 10 energia: riprova domani'); end if;
  if s.energia >= public.w_en_max(s.abil) then return json_build_object('ok', false, 'msg', 'Energia già al massimo'); end if;
  n := least(greatest(coalesce(p_n, 1), 1), 10 - fatti, public.w_en_max(s.abil) - s.energia, floor(w.cibo / 10)::int);
  if n < 1 then return json_build_object('ok', false, 'msg', 'Servono 🥫 10 per 🔋 1'); end if;
  update public.world_wallet set cibo = cibo - 10 * n, caps = jsonb_set(caps, array['energia_cibo:' || day], to_jsonb(fatti + n)) where user_id = me;
  perform public.w_en_add(me, n);
  return json_build_object('ok', true, 'n', n, 'msg', format('🔋 +%s energia · 🥫 −%s', n, 10 * n));
end $$;

-- da 061_correzioni.sql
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
                     'start_at', x.start_at, 'end_at', x.end_at, 'rischio', x.rischio, 'stato', x.stato, 'esito', x.esito) order by x.stato, x.end_at desc), '[]'::json)
                   from (select * from public.world_spedizioni where user_id = me and (stato = 'via' or end_at > now() - interval '24 hours')
                         order by stato, end_at desc limit 8) x));
end $$;

-- da 068_prezzo_grandezza.sql
create or replace function public.world_quote(p_bid text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare mo numeric := 1; me uuid := auth.uid(); w public.world_wallet; h public.world_homes; b public.world_buildings; lvl int; nmine int; st text; d double precision; can boolean := false; why text := ''; price int;
  mine_here boolean; other_here boolean; res json; pend boolean; base text; condo boolean := false; app boolean := false; napp int := 0; mio_app boolean := false; app_l json;
  gr json; nab int := 0; celle json;
begin
  if position('~' in p_bid) = 0 then p_bid := public.w_canon(p_bid, p_lat, p_lon); end if;
  base := split_part(p_bid, '~', 1);
  select * into w from public.world_wallet where user_id = me;
  select * into h from public.world_homes where user_id = me;
  select * into b from public.world_buildings where building_id = p_bid;
  lvl := public.w_level(coalesce(w.lifetime,0));
  select count(*) into nmine from public.world_buildings where owner = me;
  mine_here := h.user_id is not null and public.w_stesso(h.building_id, h.lat, h.lon, base, p_lat, p_lon);
  other_here := exists (select 1 from public.world_homes x where x.user_id <> coalesce(me,'00000000-0000-0000-0000-000000000000'::uuid) and x.status in ('home','pending')
                 and public.w_stesso(x.building_id, x.lat, x.lon, base, p_lat, p_lon));
  st := case when exists (select 1 from public.world_excluded where building_id = base) then 'excluded'
             when mine_here and h.status = 'home' then 'myhome'
             when mine_here then 'mypending'
             when b.owner = me then 'mine'
             when other_here then 'home'
             when b.owner is not null then 'owned'
             when public.w_is_npc(p_bid) then 'npc' else 'free' end;
  if st = 'home' then
    select coalesce(json_agg(json_build_object('user_id', x.user_id, 'nick', public.w_nick(x.user_id), 'status', x.status, 'ally', public.w_are_allies(me, x.user_id))), '[]'::json),
           bool_and(x.status = 'pending')
      into res, pend
      from public.world_homes x where x.user_id <> coalesce(me,'00000000-0000-0000-0000-000000000000'::uuid) and x.status in ('home','pending')
       and public.w_stesso(x.building_id, x.lat, x.lon, base, p_lat, p_lon)
       and public.w_home_known(me, x.user_id);
  end if;
  d := case when h.user_id is null then null else public.w_km(h.lat, h.lon, p_lat, p_lon) end;
  price := public.w_price2(me, p_lat, p_lon);
  if st = 'npc' then price := round(price * 1.3); end if;
  -- 🏢 condominio: un appartamento si compra anche se qualcuno ci abita o l'ha già comprato
  if st in ('home','owned','free','npc') and position('~' in p_bid) = 0 then
    condo := public.w_condo_edif(base, p_lat, p_lon);
    if condo then
      select count(*), coalesce(bool_or(a.owner = me), false),
             coalesce(json_agg(json_build_object('nick', public.w_nick(a.owner), 'level', a.level) order by a.bought_at), '[]'::json)
        into napp, mio_app, app_l from public.w_appart(base) a;
      gr := public.w_condo_griglia(base, p_lat, p_lon);
      select count(distinct coalesce(nullif(lower(btrim(x.unit)), ''), x.user_id::text)) into nab from public.world_homes x
       where x.status in ('home','pending') and public.w_stesso(x.building_id, x.lat, x.lon, base, p_lat, p_lon);
      celle := (select coalesce(json_agg(c order by c.o), '[]'::json) from (
          select 0 as o, 'abita' as t, case when public.w_home_known(me, x.user_id) then public.w_nick(x.user_id) end as nick, x.user_id = me as mio, case when x.user_id = me then x.unit end as unit
            from public.world_homes x where x.status in ('home','pending') and public.w_stesso(x.building_id, x.lat, x.lon, base, p_lat, p_lon)
          union all
          select 1, 'comprato', public.w_nick(a.owner), a.owner = me, null from public.w_appart(base) a) c);
      app := not mio_app and st in ('home','owned');   -- 063: libero = si compra come prima (il palazzo conta come primo appartamento)
      if app then
        if me is null then why := 'Accedi per comprare';
        elsif h.user_id is null then why := 'Prima registra la tua casa (Valuta)';
        elsif nab + napp >= (gr->>'n')::int then why := format('Il condominio è pieno: tutti i %s appartamenti sono occupati', gr->>'n');
        elsif nmine >= public.w_max(lvl) then why := 'Hai già il massimo di case per il tuo livello: sali di livello';
        elsif coalesce(w.mattoni,0) < price then why := 'Mattoni insufficienti';
        else can := true; end if;
      end if;
    end if;
  end if;
  -- 068: un edificio intero costa secondo la grandezza (un appartamento costa come una casa normale)
  if st in ('free','npc') and not condo then mo := public.w_prezzo_molt(base, p_lat, p_lon); price := round(price * mo); end if;
  if st in ('free','npc') then
    if me is null then why := 'Accedi per comprare';
    elsif h.user_id is null then why := 'Prima registra la tua casa (Valuta)';
    elsif nmine >= public.w_max(lvl) then why := 'Hai già il massimo di case per il tuo livello: sali di livello';
    elsif coalesce(w.mattoni,0) < price then why := 'Mattoni insufficienti';
    else can := true; end if;
  end if;
  return json_build_object('status', st, 'price', price, 'can', can, 'why', why,
    'owner_nick', case when b.owner is not null then public.w_nick(b.owner) end, 'level', coalesce(b.level,1),
    'value', coalesce(b.paid,0) + coalesce(b.upgrades,0), 'mattoni', coalesce(w.mattoni,0), 'wlevel', lvl,
    'owned', nmine, 'max', public.w_max(lvl), 'radius_km', 20000, 'dist_km', round(coalesce(d,0)::numeric,1),
    'up_cost', 150 * coalesce(b.level,1), 'residents', coalesce(res,'[]'::json),
    'molt', mo, 'condo', condo, 'appart', app, 'appart_n', napp, 'appart_mio', mio_app, 'appart_max', coalesce((gr->>'n')::int, 12), 'appartamenti', coalesce(app_l, '[]'::json),
    'griglia', gr, 'abitanti', nab, 'celle', coalesce(celle, '[]'::json),
    'pending', coalesce(pend, exists (select 1 from public.world_homes x where x.status = 'pending' and public.w_stesso(x.building_id, x.lat, x.lon, base, p_lat, p_lon))));
end $$;

-- da 070_case_infestate.sql
create or replace function public.w_app_posto(p_user uuid, p_base text) returns text
  language plpgsql stable security definer set search_path to 'public' as $$
declare k jsonb := public.w_inf_cfg(); n int; p text;
begin
  select i.posto into p from public.world_infestazioni i
   where i.posto like 'b:' || p_base || '~a%' and i.liberata_da = p_user and i.liberata_at > now() - make_interval(hours => (k->>'precedenza_ore')::int)
     and not exists (select 1 from public.world_buildings b where b.building_id = substr(i.posto, 3) and b.owner is not null)
   order by i.liberata_at desc limit 1;
  if p is not null then return p; end if;
  select min(g) into n from generate_series(2, 400) g
   where not exists (select 1 from public.world_buildings b where b.building_id = p_base || '~a' || g and b.owner is not null)
     and not exists (select 1 from public.world_infestazioni i where i.posto = 'b:' || p_base || '~a' || g and i.liberata_da <> p_user
                       and i.liberata_at > now() - make_interval(hours => (k->>'precedenza_ore')::int));
  return 'b:' || p_base || '~a' || coalesce(n, 2);
end $$;

-- da 070_case_infestate.sql
create or replace function public.w_inf_posto(p_user uuid, p_bid text, p_q json) returns text
  language sql stable security definer set search_path to 'public' as $$
  select case when coalesce((p_q->>'appart')::boolean, false) then public.w_app_posto(p_user, split_part(p_bid, '~', 1))
              else 'b:' || p_bid end; $$;

-- da 070_case_infestate.sql
create or replace function public.world_casa_info(p_bid text, p_lat double precision, p_lon double precision) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); q json; v_posto text; s jsonb; e public.world_esplorazioni; k jsonb := public.w_inf_cfg(); mia boolean;
begin
  if me is null or p_bid is null then return json_build_object('ok', false); end if;
  if position('~' in p_bid) = 0 then p_bid := public.w_canon(p_bid, p_lat, p_lon); end if;
  q := public.world_quote(p_bid, p_lat, p_lon);
  if not (q->>'status' = 'free' or coalesce((q->>'appart')::boolean, false)) then return json_build_object('ok', true, 'conta', false); end if;
  v_posto := public.w_inf_posto(me, p_bid, q); s := public.w_inf_stato(v_posto);
  select * into e from public.world_esplorazioni x where x.user_id = me and x.posto = v_posto and x.ciclo = (s->>'ciclo')::int
     and x.at > now() - make_interval(hours => (k->>'esplora_ore')::int);
  mia := (s->>'liberata_da') = me::text;
  return json_build_object('ok', true, 'conta', true, 'posto', v_posto, 'appart', coalesce((q->>'condo')::boolean, false),
    'esplorata', case when e.user_id is not null then json_build_object('sorpresa', s->>'sorpresa', 'lista', s->'lista', 'n', s->'n',
        'provviste', case when s->>'sorpresa' = 'vuota' then null else public.w_prov_scala(s->'provviste', public.w_inf_molt(q)) end) end,
    'liberata', (s->>'liberata')::boolean, 'mia', mia, 'da_nick', case when (s->>'liberata')::boolean and not mia then public.w_nick((s->>'liberata_da')::uuid) end,
    'fino', s->>'fino', 'prese', (s->>'prese')::boolean, 'provviste', case when mia then s->'provviste_lib' end,
    'energia', (select energia from public.world_superstite where user_id = me), 'esplora_energia', (k->>'esplora_energia')::int);
end $$;

-- da 070_case_infestate.sql
create or replace function public.world_esplora_casa(p_bid text, p_lat double precision, p_lon double precision) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); q json; v_posto text; s jsonb; k jsonb := public.w_inf_cfg(); su public.world_superstite; en int := (public.w_inf_cfg()->>'esplora_energia')::int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if position('~' in p_bid) = 0 then p_bid := public.w_canon(p_bid, p_lat, p_lon); end if;
  q := public.world_quote(p_bid, p_lat, p_lon);
  if not (q->>'status' = 'free' or coalesce((q->>'appart')::boolean, false)) then return json_build_object('ok', false, 'msg', 'Qui non c’è niente da esplorare'); end if;
  v_posto := public.w_inf_posto(me, p_bid, q); s := public.w_inf_stato(v_posto);
  if (s->>'liberata')::boolean then return json_build_object('ok', false, 'msg', 'È già stata liberata: dentro non c’è più nessuno'); end if;
  if not exists (select 1 from public.world_esplorazioni x where x.user_id = me and x.posto = v_posto and x.ciclo = (s->>'ciclo')::int
                   and x.at > now() - make_interval(hours => (k->>'esplora_ore')::int)) then
    su := public.w_sup(me);
    if su.energia < en then return json_build_object('ok', false, 'msg', format('Serve %s energia: si ricarica da sola', en)); end if;
    update public.world_superstite set energia = energia - en, energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = me;
    insert into public.world_esplorazioni(user_id, posto, ciclo, at) values (me, v_posto, (s->>'ciclo')::int, now())
      on conflict (user_id, posto) do update set ciclo = excluded.ciclo, at = now();
  end if;
  return json_build_object('ok', true, 'posto', v_posto, 'sorpresa', s->>'sorpresa', 'lista', s->'lista', 'n', s->'n',
    'provviste', case when s->>'sorpresa' = 'vuota' then null else public.w_prov_scala(s->'provviste', public.w_inf_molt(q)) end,
    'msg', case s->>'sorpresa' when 'vuota' then '🔦 Dentro non c’è nessuno: puoi comprarla subito'
                               when 'guardiano' then '🔦 C’è un guardiano: dovrai batterlo per liberarla'
                               else format('🔦 C’è una nidiata di %s zombie: li affronterai uno alla volta', s->'n') end);
end $$;

-- da 070_case_infestate.sql
create or replace function public.world_buy(p_bid text, p_lat double precision, p_lon double precision) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); q json; price int; got text; v_posto text; s jsonb; g json;
begin
  p_bid := public.w_canon(split_part(p_bid, '~', 1), p_lat, p_lon);
  if me is null then return json_build_object('ok',false,'msg','Accedi per comprare'); end if;
  perform public.w_cleanup();
  q := public.world_quote(p_bid, p_lat, p_lon);
  if q->>'status' = 'free' or coalesce((q->>'appart')::boolean, false) then
    v_posto := public.w_inf_posto(me, p_bid, q); s := public.w_inf_stato(v_posto);
    if (s->>'infestata')::boolean then
      select json_build_object('tipo', t.k, 'nome', t.nome, 'ic', t.ic, 'rar', t.rar) into g from public.w_zm_tipi() t where t.k = s->>'tipo';
      return json_build_object('ok', false, 'guardiano', g, 'target', v_posto, 'sorpresa', s->>'sorpresa',
        'nidiata', case when s->>'sorpresa' = 'nidiata' then json_build_object('n', s->'n', 'lista', s->'lista') end,
        'msg', case when s->>'sorpresa' = 'nidiata' then format('🪺 Sorpresa: dentro c’è una nidiata di %s zombie!', s->'n') else '🧟 Sorpresa: la casa è infestata!' end);
    end if;
    if (s->>'liberata')::boolean and (s->>'liberata_da') <> me::text and (s->>'fino')::timestamptz > now() then
      return json_build_object('ok', false, 'msg', format('🔒 L’ha liberata @%s: ha la precedenza fino alle %s', public.w_nick((s->>'liberata_da')::uuid),
        to_char((s->>'fino')::timestamptz at time zone 'Europe/Rome', 'HH24:MI'))); end if;
  end if;
  if not (q->>'can')::boolean then return json_build_object('ok',false,'msg',coalesce(nullif(q->>'why',''),'Non disponibile: qui abita qualcuno')); end if;
  price := (q->>'price')::int;
  if (q->>'appart')::boolean then
    -- 🏢 appartamento nel condominio: la riga "<palazzo>~a<n>" del posto che tocca a me (ogni appartamento è a sé)
    perform pg_advisory_xact_lock(hashtext('appart:' || p_bid));
    if exists (select 1 from public.w_appart(p_bid) a where a.owner = me) then return json_build_object('ok',false,'msg','Hai già un appartamento qui'); end if;
    got := substr(v_posto, 3);
    if exists (select 1 from public.world_buildings b where b.building_id = got and b.owner is not null) then
      return json_build_object('ok',false,'msg','Qualcuno ha appena comprato questo appartamento: riprova'); end if;
    update public.world_wallet set mattoni = mattoni - price where user_id = me and mattoni >= price;
    if not found then return json_build_object('ok',false,'msg','Mattoni insufficienti'); end if;
    insert into public.world_buildings(building_id, lat, lon, owner, paid, bought_at) values (got, p_lat, p_lon, me, price, now())
      on conflict (building_id) do update set owner = me, paid = price, bought_at = now();
    insert into public.world_log(user_id, delta, reason, ref, seen) values (me, -price, 'Appartamento comprato', got, true);
    return json_build_object('ok',true,'msg','Appartamento comprato: ora hai casa anche in questo condominio','price',price,'appart',true,'bid',got);
  end if;
  insert into public.world_buildings(building_id, lat, lon) values (p_bid, p_lat, p_lon) on conflict (building_id) do nothing;
  update public.world_buildings set owner = me, paid = price, bought_at = now()
    where building_id = p_bid and owner is null
      and not exists (select 1 from public.world_homes h where h.status in ('home','pending')
                      and (split_part(h.building_id,'#',1) = p_bid or public.w_km(h.lat,h.lon,p_lat,p_lon) < 0.025))
    returning building_id into got;
  if got is null then return json_build_object('ok',false,'msg','Non disponibile: qualcuno l’ha appena comprata o ci abita'); end if;
  update public.world_wallet set mattoni = mattoni - price where user_id = me and mattoni >= price;
  if not found then
    update public.world_buildings set owner = null, paid = 0, bought_at = null where building_id = p_bid;
    return json_build_object('ok',false,'msg','Mattoni insufficienti');
  end if;
  insert into public.world_log(user_id, delta, reason, ref, seen) values (me, -price, 'Casa comprata', p_bid, true);
  return json_build_object('ok',true,'msg','Casa comprata','price',price);
end $$;

-- da 070_case_infestate.sql
create or replace function public.world_guardiano(p_target text, p_diff text, p_lat double precision, p_lon double precision) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); c jsonb := public.w_arena_cfg(); gd json; su public.world_superstite; g int; liv int; nid bigint; sc public.world_scontri;
  la double precision := p_lat; lo double precision := p_lon; v_zid text := 'g:' || p_target; w public.world_wallet;
  day text := to_char(now() at time zone 'Europe/Rome', 'YYYY-MM-DD'); n int; s jsonb; l jsonb; v_inc text := 'singolo'; sq int := 1; q json;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_target !~ '^(b|p):' then return json_build_object('ok', false, 'msg', 'Posto non valido'); end if;
  if coalesce(p_diff, '') not in ('facile','equilibrato','difficile') then p_diff := 'equilibrato'; end if;
  if left(p_target, 2) = 'p:' then
    if public.w_liberata(me, p_target) then return json_build_object('ok', true, 'liberata', true, 'msg', '✅ L’hai già liberato: ora puoi prenderlo'); end if;
    select lat, lon into la, lo from public.world_presidi where id = substr(p_target, 3);
    gd := public.w_guardiano(p_target); l := jsonb_build_array(gd->>'tipo');
  else
    s := public.w_inf_stato(p_target);
    if not (s->>'infestata')::boolean then
      return json_build_object('ok', true, 'liberata', true, 'msg', case when (s->>'liberata')::boolean then '✅ È già stata liberata' else '🏚️ Dentro non c’è nessuno' end); end if;
    l := s->'lista'; v_inc := case when s->>'sorpresa' = 'nidiata' then 'nido' else 'singolo' end;
    select json_build_object('tipo', t.k, 'nome', t.nome, 'ic', t.ic, 'rar', t.rar) into gd from public.w_zm_tipi() t where t.k = l->>0;
    -- le provviste di questo ciclo (appartamento metà, edificio intero secondo la grandezza)
    q := public.world_quote(split_part(substr(p_target, 3), '~', 1), p_lat, p_lon);
    insert into public.world_infestazioni(posto, ciclo, provviste) values (p_target, (s->>'ciclo')::int, public.w_prov_scala(s->'provviste', public.w_inf_molt(q)))
      on conflict (posto) do update set provviste = excluded.provviste where public.world_infestazioni.liberata_at is null;
  end if;
  -- uno scontro già aperto per questo posto: si riprende quello
  select * into sc from public.world_scontri where user_id = me and world_scontri.zid = v_zid for update;
  if sc.id is not null and sc.stato in ('pronto','lotta') and coalesce(sc.scade, now()) > now() then
    if sc.stato = 'lotta' then update public.world_scontri set stato = 'pronto' where id = sc.id; end if;
    return json_build_object('ok', true, 'id', sc.id, 'tipo', sc.tipo, 'guardiano', gd);
  end if;
  -- perso, scappato o scaduto: si riparte dallo stesso zombie della nidiata (se è la stessa)
  if sc.id is not null then
    if sc.stato <> 'vinto' and coalesce(sc.lista, '[]'::jsonb) = l then sq := sc.seq; end if;
    delete from public.world_scontri where id = sc.id;
  end if;
  w := public.w_wallet(me); n := coalesce((w.caps->>('arena:' || day))::int, 0);
  if n >= (c->>'max_giorno')::int then return json_build_object('ok', false, 'msg', 'Oggi hai già fatto ' || n || ' scontri: riposati'); end if;
  su := public.w_sup(me);
  if su.energia < 1 then return json_build_object('ok', false, 'msg', format('Serve 1 energia: si ricarica da sola (1 ogni %s min)', public.w_en_ric(su.abil))); end if;
  update public.world_superstite set energia = energia - 1, energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = me;
  update public.world_wallet set caps = jsonb_set(caps, array['arena:' || day], to_jsonb(n + 1)) where user_id = me;
  g := public.w_grado(su.xp); liv := greatest(1, g + (c->'diff'->>p_diff)::int);
  insert into public.world_scontri(user_id, zid, tipo, modo, diff, livello, zlat, zlon, costo, stato, scade, seq, lista, inc)
    values (me, v_zid, l->>(sq - 1), 'guardiano', p_diff, liv, coalesce(la, 0), coalesce(lo, 0), '{"energia":1}', 'pronto', now() + interval '15 minutes', sq, l, v_inc) returning id into nid;
  return json_build_object('ok', true, 'id', nid, 'tipo', l->>(sq - 1), 'guardiano', gd, 'seq', sq, 'n', jsonb_array_length(l),
    'msg', case when v_inc = 'nido' then '🪺 Alla nidiata!' else '🧟 Allo scontro col guardiano!' end);
end $$;

select 'ritorno 071 fatto' as controllo;
