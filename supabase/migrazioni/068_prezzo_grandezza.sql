-- =====================================================================
-- ZombieSafeHouse · MIGRAZIONE 068 — FASE 82b: prezzo secondo la grandezza e condomini riconosciuti dalla mappa (30/11)
-- • Un edificio comprato intero costa il prezzo di zona × la sua grandezza (w_prezzo_molt: superficie × piani ÷ 180 m²,
--   da 1 a 8 volte; senza forma ×1). Un appartamento di un condominio costa come una casa normale.
-- • Una "casa" della mappa con almeno 250 m² di pianta (400 se ha un piano solo) conta come condominio: in Italia molte
--   palazzine sono segnate "house" senza il numero di piani.
-- • L'app ora salva subito la forma del palazzo presa dalla mappa (con l'altezza), senza aspettare OpenStreetMap.
-- Si può eseguire più volte.
-- =====================================================================

create or replace function public.w_prezzo_molt(p_bid text, p_lat double precision, p_lon double precision) returns numeric
  language sql stable security definer set search_path to 'public' as $$
  select coalesce((
    select greatest(1, least(8, round((public.w_geo_area(s.val) * greatest(coalesce(nullif(s.val->'main'->>'lv','')::int, 0), 2) / 180.0)::numeric, 1)))
      from public.world_shapes s
     where s.kind = 'geo' and s.val ? 'main' and s.k in (
       select to_char(round((p_lat + dy * 0.00001)::numeric, 5), 'FM9990.00000') || '_' || to_char(round((p_lon + dx * 0.00001)::numeric, 5), 'FM9990.00000')
         from generate_series(-3, 3) dy, generate_series(-3, 3) dx)
     limit 1), 1); $$;

create or replace function public.w_condo_edif(p_bid text, p_lat double precision, p_lon double precision) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select case when exists (select 1 from public.world_unita u where u.base = p_bid and u.n < 2) then false
              when exists (select 1 from public.world_unita u where u.base = p_bid and u.n >= 2) then true else (
  exists (select 1 from public.world_homes h where h.status in ('home','pending') and h.kind in ('condominio','residence')
                   and (split_part(h.building_id,'#',1) = p_bid or public.w_km(h.lat,h.lon,p_lat,p_lon) < 0.025))
      or exists (select 1 from public.world_buildings b where b.building_id like p_bid || '~%')
      or (not public.w_casa_singola(p_bid, p_lat, p_lon) and (
         exists (select 1 from public.world_shapes s where s.kind = 'bt' and s.val #>> '{}' = 'condo' and s.k in (
           select to_char(round((coalesce(bb.lat, p_lat) + dy * 0.0001)::numeric, 4), 'FM9990.0000') || '_' || to_char(round((coalesce(bb.lon, p_lon) + dx * 0.0001)::numeric, 4), 'FM9990.0000')
             from generate_series(-2, 2) dy, generate_series(-2, 2) dx
             left join public.world_buildings bb on bb.building_id = p_bid))
      -- 064: dalla forma del palazzo, anche nei paesi (2–3 piani)
      or exists (select 1 from public.world_shapes s, lateral (select coalesce(s.val->'main'->>'b','yes') as b,
                        coalesce(nullif(s.val->'main'->>'lv','')::int, 0) as lv) m
           where s.kind = 'geo' and s.val ? 'main'
             and (m.b in ('apartments','dormitory')
                  or (m.b in ('yes','residential','') and (m.lv >= 3 or (m.lv in (0, 2) and public.w_geo_area(s.val) >= 200)))
                  -- 068: molte palazzine sono segnate "house" senza piani: grande pianta = condominio
                  or (m.b in ('house','detached') and ((m.lv <> 1 and public.w_geo_area(s.val) >= 250) or public.w_geo_area(s.val) >= 400))
                  or m.b in ('terrace','semidetached_house'))  -- 068: schiera e bifamiliare sono sempre più case
             and s.k in (select to_char(round((p_lat + dy * 0.00001)::numeric, 5), 'FM9990.00000') || '_' || to_char(round((p_lon + dx * 0.00001)::numeric, 5), 'FM9990.00000')
                           from generate_series(-3, 3) dy, generate_series(-3, 3) dx))))) end; $$;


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


create or replace function public.w_condo_griglia(p_bid text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare g jsonb; area numeric := 0; piani int := 3; n int; la double precision; lo double precision; u public.world_unita; nm int; mq int := 100; tp text := 'condominio';
begin
  -- 067: numero di case già deciso (dalla mappa: civici e casette dello stesso complesso; o da chi ci abita)
  select * into u from public.world_unita where base = p_bid;
  select count(*) into nm from public.world_complessi where base = p_bid;
  if u.base is not null and u.n >= 2 then
    return json_build_object('n', u.n, 'piani', null, 'area', null, 'stima', false, 'fonte', u.fonte, 'tipo', case when nm > 1 then 'complesso' else u.tipo end, 'membri', nm);
  end if;
  select coalesce(b.lat, p_lat), coalesce(b.lon, p_lon) into la, lo from (select 1) x left join public.world_buildings b on b.building_id = p_bid;
  la := coalesce(la, p_lat); lo := coalesce(lo, p_lon);
  select s.val into g from public.world_shapes s
   where s.kind = 'geo' and s.val ? 'main' and s.k in (
     select to_char(round((la + dy * 0.00001)::numeric, 5), 'FM9990.00000') || '_' || to_char(round((lo + dx * 0.00001)::numeric, 5), 'FM9990.00000')
       from generate_series(-3, 3) dy, generate_series(-3, 3) dx)
   limit 1;
  if g is not null and jsonb_typeof(g->'main'->'p') = 'array' and jsonb_array_length(g->'main'->'p') >= 3 then
    -- area con la formula del laccio (punti in metri)
    select abs(sum((p1->>0)::numeric * (p2->>1)::numeric - (p2->>0)::numeric * (p1->>1)::numeric)) / 2 into area
      from (select e.v as p1, coalesce(lead(e.v) over (order by e.i), first_value(e.v) over (order by e.i)) as p2
              from jsonb_array_elements(g->'main'->'p') with ordinality e(v, i)) t;
    if coalesce(g->'main'->>'b', '') in ('house','detached','semidetached_house','terrace','bungalow') then mq := 120; tp := case when g->'main'->>'b' in ('terrace','semidetached_house') then 'villette' else 'condominio' end; end if;
    piani := case when coalesce((g->'main'->>'lv')::int, 0) > 0 then least((g->'main'->>'lv')::int, 30) else case when mq = 120 then 2 else 3 end end;  -- 068: villette senza piani = 2
  end if;
  if coalesce(area, 0) >= 30 then n := greatest(2, least(120, floor(area * piani / mq)::int));
    if g->'main'->>'b' = 'semidetached_house' then n := 2; end if;
  else n := 6; end if;
  return json_build_object('n', n, 'piani', piani, 'area', round(coalesce(area, 0)), 'stima', coalesce(area, 0) < 30, 'fonte', 'stima', 'tipo', tp, 'membri', 1);
end $$;


-- controllo: deve comparire "prezzi pronti"
select 'prezzi pronti' as controllo;
