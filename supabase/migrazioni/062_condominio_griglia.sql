-- =====================================================================
-- ZombieSafeHouse · MIGRAZIONE 062 — FASE 79: 🏢 CONDOMINIO A GRIGLIA (scelte di Alessandro, 29/11)
-- 1) Ogni condominio è una griglia di appartamenti da 100 m²: n = superficie del palazzo × piani ÷ 100
--    (w_condo_griglia: superficie dalla forma salvata in world_shapes 'geo', piani da OpenStreetMap o 3 se non si sa;
--    senza forma una stima di 6). Si può comprare finché ci sono appartamenti liberi (abitanti + comprati < n).
-- 2) I vicini di condominio NON sono più alleati per forza: alleati per forza restano solo quelli della stessa casa
--    (stesso appartamento / stessa famiglia). Si possono attaccare e rompere le alleanze come con tutti.
-- 3) Le difese comuni del palazzo non contano più nella difesa (w_condo_bonus = 0): restano solo disegnate.
-- Si può eseguire più volte.
-- =====================================================================

-- 2) alleati per forza solo nella stessa casa
create or replace function public.w_coinq(p_a uuid, p_b uuid) returns boolean
  language sql stable security definer set search_path to 'public' as $$
  select coalesce(p_a <> p_b and exists (select 1 from public.world_homes a, public.world_homes b where a.user_id = p_a and b.user_id = p_b
    and (a.building_id = b.building_id
         or (public.w_km(a.lat,a.lon,b.lat,b.lon) < 0.025 and a.kind <> 'condominio' and b.kind <> 'condominio'))), false); $$;

create or replace function public.w_allies_of(p_user uuid) returns setof uuid
  language sql stable security definer set search_path to 'public' as $$
  select distinct t.u from (
    select case when x.requester = p_user then x.target else x.requester end as u from public.world_allies x where x.status = 'ok' and (x.requester = p_user or x.target = p_user)
    union select mb.user_id from public.world_alleanze_membri ma join public.world_alleanze_membri mb on mb.alleanza_id = ma.alleanza_id where ma.user_id = p_user
    union select h.user_id from public.world_homes h, public.world_homes me where me.user_id = p_user and h.user_id <> p_user
      and h.lat between me.lat - 0.0005 and me.lat + 0.0005 and h.lon between me.lon - 0.0007 and me.lon + 0.0007 and public.w_coinq(p_user, h.user_id)) t
  where t.u is not null and t.u <> p_user and not public.w_rift(p_user, t.u); $$;

create or replace function public.world_ally_rompi(p_target uuid) returns json language plpgsql security definer set search_path = public as $$
declare me uuid := auth.uid();
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_target is null or p_target = me then return json_build_object('ok', false, 'msg', 'Superstite non valido'); end if;
  if public.w_coinq(me, p_target) then
    return json_build_object('ok', false, 'msg', '🏠 Vivete nella stessa casa: siete alleati per forza e vi difendete insieme'); end if;
  delete from public.world_allies where (requester = me and target = p_target) or (requester = p_target and target = me);
  if exists (select 1 from public.world_alleanze_membri ma join public.world_alleanze_membri mb on mb.alleanza_id = ma.alleanza_id where ma.user_id = me and mb.user_id = p_target) then
    return json_build_object('ok', false, 'msg', 'Siete nella stessa alleanza a gruppi: per separarvi uno dei due deve uscire dall’alleanza (☰ → 🛡️ La mia alleanza)'); end if;
  return json_build_object('ok', true, 'msg', '💔 Alleanza rotta: ora non siete più alleati');
end $$;
grant execute on function public.world_ally_rompi(uuid) to authenticated;

create or replace function public.world_condo_break(p_user uuid) returns json
  language plpgsql security definer set search_path to 'public' as $$
begin
  return json_build_object('ok', false, 'msg', '🏢 I vicini di condominio non sono più alleati per forza: se lo siete, usa 💔 Rompi l’alleanza nella sua scheda');
end $$;

-- 3) difese comuni solo disegnate
create or replace function public.w_condo_bonus(p_user uuid) returns integer
  language sql stable security definer set search_path to 'public' as $$ select 0; $$;

-- 1) la griglia del condominio
create or replace function public.w_condo_griglia(p_bid text, p_lat double precision, p_lon double precision) returns json
  language plpgsql stable security definer set search_path to 'public' as $$
declare g jsonb; area numeric := 0; piani int := 3; n int; la double precision; lo double precision;
begin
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
    piani := case when coalesce((g->'main'->>'lv')::int, 0) > 0 then least((g->'main'->>'lv')::int, 30) else 3 end;
  end if;
  if coalesce(area, 0) >= 30 then n := greatest(2, least(120, floor(area * piani / 100)::int));
  else n := 6; end if;
  return json_build_object('n', n, 'piani', piani, 'area', round(coalesce(area, 0)), 'stima', coalesce(area, 0) < 30);
end $$;
revoke all on function public.w_condo_griglia(text, double precision, double precision) from public, anon, authenticated;

create or replace function public.world_quote(p_bid text, p_lat double precision, p_lon double precision) returns json
  language plpgsql stable security definer set search_path to 'public' as $$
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
  mine_here := h.user_id is not null and (split_part(h.building_id,'#',1) = base or public.w_km(h.lat,h.lon,p_lat,p_lon) < 0.025);
  other_here := exists (select 1 from public.world_homes x where x.user_id <> coalesce(me,'00000000-0000-0000-0000-000000000000'::uuid) and x.status in ('home','pending')
                 and (split_part(x.building_id,'#',1) = base or public.w_km(x.lat,x.lon,p_lat,p_lon) < 0.025));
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
       and (split_part(x.building_id,'#',1) = base or public.w_km(x.lat,x.lon,p_lat,p_lon) < 0.025)
       and public.w_home_known(me, x.user_id);
  end if;
  d := case when h.user_id is null then null else public.w_km(h.lat, h.lon, p_lat, p_lon) end;
  price := public.w_price2(me, p_lat, p_lon);
  if st = 'npc' then price := round(price * 1.3); end if;
  -- 🏢 condominio: un appartamento si compra anche se qualcuno ci abita o l'ha già comprato
  if st in ('home','owned') and position('~' in p_bid) = 0 then
    condo := public.w_condo_edif(base, p_lat, p_lon);
    if condo then
      select count(*), coalesce(bool_or(a.owner = me), false),
             coalesce(json_agg(json_build_object('nick', public.w_nick(a.owner), 'level', a.level) order by a.bought_at), '[]'::json)
        into napp, mio_app, app_l from public.w_appart(base) a;
      gr := public.w_condo_griglia(base, p_lat, p_lon);
      select count(distinct coalesce(nullif(lower(btrim(x.unit)), ''), x.user_id::text)) into nab from public.world_homes x
       where x.status in ('home','pending') and (split_part(x.building_id,'#',1) = base or public.w_km(x.lat,x.lon,p_lat,p_lon) < 0.025);
      celle := (select coalesce(json_agg(c order by c.o), '[]'::json) from (
          select 0 as o, 'abita' as t, case when public.w_home_known(me, x.user_id) then public.w_nick(x.user_id) end as nick, x.user_id = me as mio, case when x.user_id = me then x.unit end as unit
            from public.world_homes x where x.status in ('home','pending') and (split_part(x.building_id,'#',1) = base or public.w_km(x.lat,x.lon,p_lat,p_lon) < 0.025)
          union all
          select 1, 'comprato', public.w_nick(a.owner), a.owner = me, null from public.w_appart(base) a) c);
      app := not mio_app;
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
    'pending', coalesce(pend, exists (select 1 from public.world_homes x where x.status = 'pending' and (split_part(x.building_id,'#',1) = base or public.w_km(x.lat,x.lon,p_lat,p_lon) < 0.025))));
end $$;

create or replace function public.world_buy(p_bid text, p_lat double precision, p_lon double precision) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); q json; price int; got text; n int;
begin
  p_bid := public.w_canon(split_part(p_bid, '~', 1), p_lat, p_lon);
  if me is null then return json_build_object('ok',false,'msg','Accedi per comprare'); end if;
  perform public.w_cleanup();
  -- 🧟 prima il guardiano: la casa va liberata nel picchiaduro (vale 24 ore)
  if not public.w_liberata(me, 'b:' || p_bid) then
    return json_build_object('ok', false, 'guardiano', public.w_guardiano('b:' || p_bid), 'target', 'b:' || p_bid,
      'msg', '🧟 La casa è infestata: batti prima il suo guardiano'); end if;
  q := public.world_quote(p_bid, p_lat, p_lon);
  if not (q->>'can')::boolean then return json_build_object('ok',false,'msg',coalesce(nullif(q->>'why',''),'Non disponibile: qui abita qualcuno')); end if;
  price := (q->>'price')::int;
  if (q->>'appart')::boolean then
    -- 🏢 appartamento nel condominio: una riga nuova "<palazzo>~a<n>"
    perform pg_advisory_xact_lock(hashtext('appart:' || p_bid));
    if exists (select 1 from public.w_appart(p_bid) a where a.owner = me) then return json_build_object('ok',false,'msg','Hai già un appartamento qui'); end if;
    select coalesce(max(nullif(regexp_replace(split_part(b.building_id, '~a', 2), '\D', '', 'g'), '')::int), 1) + 1 into n
      from public.world_buildings b where b.building_id like p_bid || '~%';
    got := p_bid || '~a' || n;
    update public.world_wallet set mattoni = mattoni - price where user_id = me and mattoni >= price;
    if not found then return json_build_object('ok',false,'msg','Mattoni insufficienti'); end if;
    insert into public.world_buildings(building_id, lat, lon, owner, paid, bought_at) values (got, p_lat, p_lon, me, price, now());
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

-- controllo: deve comparire "griglia pronta"
select 'griglia pronta' as controllo;
