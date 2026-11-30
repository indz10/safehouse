-- =====================================================================
-- ZombieSafeHouse · MIGRAZIONE 067 — FASE 82: 🏘️ complessi di case (30/11)
-- Quante case ci sono in un edificio, con un sistema misto:
--   • se ci abita qualcuno, può dirlo (o correggerlo) lui: world_unita_set (da 1 = casa singola a 60);
--   • altrimenti lo dice la mappa: l'app conta i civici/ingressi di OpenStreetMap dentro l'edificio e le casette
--     attaccate o con lo stesso civico (stesso complesso) e lo manda con world_unita_osm; le casette separate dello
--     stesso complesso diventano UNA griglia (world_complessi: i loro punti portano tutti allo stesso edificio base);
--   • se la mappa non sa niente: stima con la superficie (100 m² ad appartamento, 120 m² per le villette).
-- Chi compra vede sempre "compri 1 casa su N". Una casa comprata intera prima resta fuori dal complesso.
-- Si può eseguire più volte.
-- =====================================================================

create table if not exists public.world_unita (
  base text primary key,
  n integer not null check (n between 1 and 120),
  fonte text not null check (fonte in ('mappa','abitante')),
  tipo text not null default 'condominio',
  by_user uuid references auth.users(id) on delete set null,
  at timestamptz not null default now()
);
alter table public.world_unita enable row level security;

create table if not exists public.world_complessi (
  base text not null,
  lat double precision not null,
  lon double precision not null,
  primary key (base, lat, lon)
);
create index if not exists world_complessi_pos on public.world_complessi(lat, lon);
alter table public.world_complessi enable row level security;

-- l'edificio base del complesso a cui appartiene un punto (entro 8 m da una delle sue case)
create or replace function public.w_cx_base(p_lat double precision, p_lon double precision) returns text
  language sql stable security definer set search_path to 'public' as $$
  select c.base from public.world_complessi c
   where c.lat between p_lat - 0.0001 and p_lat + 0.0001 and c.lon between p_lon - 0.00014 and p_lon + 0.00014
     and public.w_km(c.lat, c.lon, p_lat, p_lon) <= 0.008
   order by public.w_km(c.lat, c.lon, p_lat, p_lon) limit 1; $$;

-- stesso edificio (o stesso complesso)
create or replace function public.w_stesso(p_xbid text, p_xlat double precision, p_xlon double precision, p_base text, p_lat double precision, p_lon double precision) returns boolean
  language sql stable security definer set search_path to 'public' as $$
  select split_part(p_xbid, '#', 1) = p_base or public.w_km(p_xlat, p_xlon, p_lat, p_lon) < 0.025
      or exists (select 1 from public.world_complessi c where c.base = p_base
                  and c.lat between p_xlat - 0.0001 and p_xlat + 0.0001 and c.lon between p_xlon - 0.00014 and p_xlon + 0.00014
                  and public.w_km(c.lat, c.lon, p_xlat, p_xlon) <= 0.008); $$;

-- w_canon: una casetta del complesso porta all'edificio base (salvo se è già stata comprata intera)
create or replace function public.w_canon(p_bid text, p_lat double precision, p_lon double precision) returns text
  language sql stable security definer set search_path to 'public' as $$
  with v as (select coalesce(
    (select b.building_id from public.world_buildings b where b.building_id = split_part(p_bid,'#',1)),
    (select x.bid from (
       select b.building_id as bid, public.w_km(p_lat,p_lon,b.lat,b.lon) as d from public.world_buildings b
        where position('#' in b.building_id) = 0 and position('~' in b.building_id) = 0
          and b.lat between p_lat-0.00005 and p_lat+0.00005 and b.lon between p_lon-0.00007 and p_lon+0.00007
       union all
       select split_part(h.building_id,'#',1), public.w_km(p_lat,p_lon,h.lat,h.lon) from public.world_homes h
        where h.lat between p_lat-0.00005 and p_lat+0.00005 and h.lon between p_lon-0.00007 and p_lon+0.00007
     ) x where x.d <= 0.004 order by x.d limit 1),
    split_part(p_bid,'#',1)) as b)
  select case when exists (select 1 from public.world_buildings w where w.building_id = v.b and w.owner is not null) then v.b
              else coalesce(public.w_cx_base(p_lat, p_lon), v.b) end from v; $$;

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
    if coalesce(g->'main'->>'b', '') in ('house','detached','semidetached_house','terrace','bungalow') then mq := 120; tp := 'villette'; end if;
    piani := case when coalesce((g->'main'->>'lv')::int, 0) > 0 then least((g->'main'->>'lv')::int, 30) else 3 end;
  end if;
  if coalesce(area, 0) >= 30 then n := greatest(2, least(120, floor(area * piani / mq)::int));
    if g->'main'->>'b' = 'semidetached_house' then n := 2; end if;
  else n := 6; end if;
  return json_build_object('n', n, 'piani', piani, 'area', round(coalesce(area, 0)), 'stima', coalesce(area, 0) < 30, 'fonte', 'stima', 'tipo', tp, 'membri', 1);
end $$;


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
                  or (m.b in ('yes','residential','') and (m.lv >= 3 or (m.lv in (0, 2) and public.w_geo_area(s.val) >= 200))))
             and s.k in (select to_char(round((p_lat + dy * 0.00001)::numeric, 5), 'FM9990.00000') || '_' || to_char(round((p_lon + dx * 0.00001)::numeric, 5), 'FM9990.00000')
                           from generate_series(-3, 3) dy, generate_series(-3, 3) dx))))) end; $$;


create or replace function public.world_quote(p_bid text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; h public.world_homes; b public.world_buildings; lvl int; nmine int; st text; d double precision; can boolean := false; why text := ''; price int;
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
    'condo', condo, 'appart', app, 'appart_n', napp, 'appart_mio', mio_app, 'appart_max', coalesce((gr->>'n')::int, 12), 'appartamenti', coalesce(app_l, '[]'::json),
    'griglia', gr, 'abitanti', nab, 'celle', coalesce(celle, '[]'::json),
    'pending', coalesce(pend, exists (select 1 from public.world_homes x where x.status = 'pending' and public.w_stesso(x.building_id, x.lat, x.lon, base, p_lat, p_lon))));
end $$;


create or replace function public.world_shape_put(p_k text, p_kind text, p_val jsonb) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
declare me uuid := auth.uid(); n int;
begin
  if me is null then return json_build_object('ok', false); end if;
  if p_kind not in ('geo','bt') or p_k !~ '^-?[0-9]{1,3}\.[0-9]{4,5}_-?[0-9]{1,3}\.[0-9]{4,5}$' then return json_build_object('ok', false, 'msg', 'chiave'); end if;
  if p_val is not null and octet_length(p_val::text) > 40000 then return json_build_object('ok', false, 'msg', 'troppo grande'); end if;
  select count(*) into n from public.world_shapes where by_user = me and updated_at > now() - interval '1 day';
  if n >= 400 then return json_build_object('ok', false, 'msg', 'limite di oggi'); end if;
  insert into public.world_shapes(k, kind, val, by_user, updated_at) values (p_k, p_kind, p_val, me, now())
  on conflict (k, kind) do update set val = excluded.val, by_user = excluded.by_user, updated_at = now()
    -- una forma trovata non viene sostituita da un "non trovato"; si aggiorna se è vecchia di 60 giorni
    where world_shapes.val is null or (excluded.val is not null and (world_shapes.updated_at < now() - interval '60 days'
          or (excluded.val ? 'v' and not world_shapes.val ? 'v')));  -- 067: la forma con civici e casette vicine (v) prende il posto di quella vecchia
  return json_build_object('ok', true);
end $_$;

-- 🗺️ dalla mappa: quante case ci sono e quali casette fanno parte dello stesso complesso
create or replace function public.world_unita_osm(p_bid text, p_lat double precision, p_lon double precision, p_n integer, p_tipo text, p_membri jsonb) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); bb text; u public.world_unita; m jsonb; la double precision; lo double precision; k int := 0; n int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_lat is null or p_lon is null or p_n is null then return json_build_object('ok', false, 'msg', 'Dati mancanti'); end if;
  bb := public.w_canon(split_part(p_bid, '~', 1), p_lat, p_lon);
  if exists (select 1 from public.world_buildings w where w.building_id = bb and w.owner is not null and position('~' in w.building_id) = 0)
     and not exists (select 1 from public.world_buildings w where w.building_id like bb || '~%') then
    return json_build_object('ok', false, 'msg', 'Casa già comprata intera'); end if;
  select * into u from public.world_unita where world_unita.base = bb;
  if u.fonte = 'abitante' then return json_build_object('ok', true, 'msg', 'Deciso da chi ci abita', 'n', u.n); end if;
  if (select count(*) from public.world_unita x where x.by_user = me and x.at > now() - interval '1 day') >= 40 then
    return json_build_object('ok', false, 'msg', 'limite di oggi'); end if;
  n := least(60, greatest(2, p_n));
  insert into public.world_complessi(base, lat, lon) values (bb, round(p_lat::numeric, 5), round(p_lon::numeric, 5)) on conflict do nothing;
  if jsonb_typeof(p_membri) = 'array' then
    for m in select * from jsonb_array_elements(p_membri) limit 20 loop
      la := round((m->>'lat')::numeric, 5); lo := round((m->>'lon')::numeric, 5);
      continue when la is null or lo is null or public.w_km(la, lo, p_lat, p_lon) > 0.15;
      -- fuori: le case già comprate intere e quelle che sono già di un altro complesso
      continue when exists (select 1 from public.world_buildings w where w.owner is not null and position('~' in w.building_id) = 0
                              and w.lat between la - 0.0001 and la + 0.0001 and w.lon between lo - 0.00014 and lo + 0.00014 and public.w_km(w.lat, w.lon, la, lo) <= 0.006);
      continue when coalesce(public.w_cx_base(la, lo), bb) <> bb;
      insert into public.world_complessi(base, lat, lon) values (bb, la, lo) on conflict do nothing; k := k + 1;
    end loop;
  end if;
  insert into public.world_unita(base, n, fonte, tipo, by_user, at) values (bb, n, 'mappa', coalesce(nullif(p_tipo, ''), 'condominio'), me, now())
    on conflict (base) do update set n = excluded.n, tipo = excluded.tipo, by_user = excluded.by_user, at = now() where world_unita.fonte = 'mappa';
  return json_build_object('ok', true, 'base', bb, 'n', n, 'membri', k + 1);
end $$;

-- 🏠 chi ci abita dice quante case ci sono (1 = casa singola). Con p_n null risponde solo come stanno le cose.
create or replace function public.world_unita_set(p_n integer) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); h public.world_homes; bb text; u public.world_unita; occ int; ab int; co int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into h from public.world_homes where user_id = me and status in ('home','pending');
  if h.user_id is null then return json_build_object('ok', false, 'msg', 'Prima registra la tua casa'); end if;
  bb := coalesce(public.w_cx_base(h.lat, h.lon), split_part(h.building_id, '#', 1));
  select count(distinct coalesce(nullif(lower(btrim(x.unit)), ''), x.user_id::text)) into ab from public.world_homes x
   where x.status in ('home','pending') and public.w_stesso(x.building_id, x.lat, x.lon, bb, h.lat, h.lon);
  select count(*) into co from public.w_appart(bb) a where a.building_id like bb || '~%';
  occ := ab + co;
  select * into u from public.world_unita where world_unita.base = bb;
  if p_n is null then
    return json_build_object('ok', true, 'base', bb, 'n', coalesce(u.n, (public.w_condo_griglia(bb, h.lat, h.lon)->>'n')::int), 'fonte', coalesce(u.fonte, 'stima'),
      'abitanti', ab, 'comprati', co, 'condo', public.w_condo_edif(bb, h.lat, h.lon));
  end if;
  if p_n < 1 or p_n > 60 then return json_build_object('ok', false, 'msg', 'Scegli un numero da 1 a 60'); end if;
  if p_n < occ then return json_build_object('ok', false, 'msg', format('Qui ci sono già %s case occupate (abitanti e comprate): non puoi scendere sotto', occ)); end if;
  insert into public.world_unita(base, n, fonte, tipo, by_user, at) values (bb, p_n, 'abitante', case when p_n = 1 then 'casa' else coalesce(u.tipo, 'condominio') end, me, now())
    on conflict (base) do update set n = excluded.n, fonte = 'abitante', tipo = excluded.tipo, by_user = me, at = now();
  return json_build_object('ok', true, 'n', p_n, 'msg', case when p_n = 1 then '🏠 Segnata come casa singola' else format('🏘️ Segnato: %s case in questo edificio', p_n) end);
end $$;

revoke all on function public.world_unita_osm(text, double precision, double precision, integer, text, jsonb) from public;
revoke all on function public.world_unita_set(integer) from public;
grant execute on function public.world_unita_osm(text, double precision, double precision, integer, text, jsonb) to authenticated;
grant execute on function public.world_unita_set(integer) to authenticated;

-- controllo: deve comparire "complessi pronti"
select 'complessi pronti' as controllo;
