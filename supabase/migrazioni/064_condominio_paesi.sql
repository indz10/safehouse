-- =====================================================================
-- ZombieSafeHouse · MIGRAZIONE 064 — FASE 79c: condomini anche nei paesi (29/11)
-- 1) Un palazzo è un condominio anche con 2 o 3 piani: basta che su OpenStreetMap sia "edificio" generico o
--    "residenziale" (non "casa", "villetta", "negozio"…) e abbia almeno 3 piani, oppure 2 piani (o piani non
--    scritti) e una pianta di almeno 200 m² (una villetta ne ha di solito 80–150).
-- 2) Se chi ci abita ha detto nella valutazione "casa singola", il palazzo resta una casa singola.
-- 3) world_condo_segnala: "🏢 È un condominio? Dividilo in appartamenti" per i palazzi che la mappa non riconosce
--    (non per le case comprate da altri o dove chi abita ha detto "casa singola"; max 10 al giorno).
-- Si può eseguire più volte.
-- =====================================================================

-- area della pianta (m²) dai punti in metri della forma salvata
create or replace function public.w_geo_area(p_g jsonb) returns numeric
  language sql immutable set search_path to 'public' as $$
  select case when jsonb_typeof(p_g->'main'->'p') = 'array' and jsonb_array_length(p_g->'main'->'p') >= 3 then
    (select abs(sum((p1->>0)::numeric * (p2->>1)::numeric - (p2->>0)::numeric * (p1->>1)::numeric)) / 2
       from (select e.v as p1, coalesce(lead(e.v) over (order by e.i), first_value(e.v) over (order by e.i)) as p2
               from jsonb_array_elements(p_g->'main'->'p') with ordinality e(v, i)) t)
  else 0 end; $$;

-- chi ci abita ha scelto "casa singola"?
create or replace function public.w_casa_singola(p_bid text, p_lat double precision, p_lon double precision) returns boolean
  language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from public.world_homes h where h.status in ('home','pending') and h.kind_set and h.kind = 'casa'
                   and (split_part(h.building_id,'#',1) = p_bid or public.w_km(h.lat,h.lon,p_lat,p_lon) < 0.025))
     and not exists (select 1 from public.world_homes h where h.status in ('home','pending') and h.kind in ('condominio','residence')
                   and (split_part(h.building_id,'#',1) = p_bid or public.w_km(h.lat,h.lon,p_lat,p_lon) < 0.025)); $$;

create or replace function public.w_condo_edif(p_bid text, p_lat double precision, p_lon double precision) returns boolean
  language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from public.world_homes h where h.status in ('home','pending') and h.kind in ('condominio','residence')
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
                           from generate_series(-3, 3) dy, generate_series(-3, 3) dx)))); $$;

-- 🏢 "È un condominio? Dividilo in appartamenti"
create or replace function public.world_condo_segnala(p_bid text, p_lat double precision, p_lon double precision) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); base text; n int; kk text; la double precision; lo double precision;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if not exists (select 1 from public.world_homes where user_id = me) then return json_build_object('ok', false, 'msg', 'Prima registra la tua casa (Valuta)'); end if;
  if p_bid is null or p_lat is null or p_lon is null then return json_build_object('ok', false, 'msg', 'Edificio non valido'); end if;
  if position('~' in p_bid) = 0 then p_bid := public.w_canon(p_bid, p_lat, p_lon); end if;
  base := split_part(p_bid, '~', 1);
  if public.w_condo_edif(base, p_lat, p_lon) then return json_build_object('ok', true, 'msg', '🏢 È già un condominio'); end if;
  if public.w_casa_singola(base, p_lat, p_lon) then
    return json_build_object('ok', false, 'msg', '🏠 Chi ci abita ha detto che è una casa singola: non si divide'); end if;
  if exists (select 1 from public.world_buildings b where b.building_id = base and b.owner is not null and b.owner <> me) then
    return json_build_object('ok', false, 'msg', '🔑 È la casa comprata da un altro superstite: non si divide'); end if;
  select count(*) into n from public.world_shapes where by_user = me and kind = 'bt' and val #>> '{}' = 'condo' and updated_at > now() - interval '1 day';
  if n >= 10 then return json_build_object('ok', false, 'msg', 'Per oggi hai già segnalato 10 condomini'); end if;
  select coalesce(b.lat, p_lat), coalesce(b.lon, p_lon) into la, lo from (select 1) x left join public.world_buildings b on b.building_id = base;
  kk := to_char(round(la::numeric, 4), 'FM9990.0000') || '_' || to_char(round(lo::numeric, 4), 'FM9990.0000');
  insert into public.world_shapes(k, kind, val, by_user, updated_at) values (kk, 'bt', to_jsonb('condo'::text), me, now())
  on conflict (k, kind) do update set val = excluded.val, by_user = excluded.by_user, updated_at = now();
  return json_build_object('ok', true, 'msg', '🏢 Fatto: ora è un condominio, ognuno può comprare il suo appartamento');
end $$;
revoke all on function public.world_condo_segnala(text, double precision, double precision) from public;
grant execute on function public.world_condo_segnala(text, double precision, double precision) to authenticated;

-- controllo: deve comparire "condomini dei paesi pronti"
select 'condomini dei paesi pronti' as controllo;
