-- =====================================================================
-- ZombieSafeHouse · MIGRAZIONE 066 — FASE 81: ❤️ cuori, 🏃 fuga e zombie feriti (30/11)
-- • Cuori del superstite (w_cuori): 3 + 1 ogni 5 gradi, max 6; ne torna 1 ogni 30 minuti; senza cuori non si combatte
--   (world_scontro_inizia rifiuta); world_cuori_ricarica li riempie con 💎 2 a cuore.
-- • Perdere uno scontro: −1 ❤️. Scappare: 1 energia (senza energia −1 ❤️). I premi già presi (sequenze, ecc.) restano.
-- • Lo zombie resta con la vita che gli hai lasciato (world_zombie_feriti, 6 ore, mai sotto un quarto):
--   world_scontro_fine ha un argomento in più, p_zvita.
-- Si può eseguire più volte.
-- =====================================================================

alter table public.world_superstite add column if not exists cuori integer;
alter table public.world_superstite add column if not exists cuori_at timestamptz;

create table if not exists public.world_zombie_feriti (
  user_id uuid not null references auth.users(id) on delete cascade,
  zid text not null,
  vita integer not null,
  at timestamptz not null default now(),
  primary key (user_id, zid)
);
alter table public.world_zombie_feriti enable row level security;

create or replace function public.w_cuori_cfg() returns jsonb language sql immutable as $$
  select jsonb_build_object('base', 3, 'ogni_gradi', 5, 'max', 6, 'ricarica_min', 30, 'gemme_cuore', 2); $$;

-- cuori di adesso (con la ricarica): {cuori, max, prossimo_s}
create or replace function public.w_cuori(p_user uuid) returns jsonb
  language plpgsql security definer set search_path to 'public' as $$
declare k jsonb := public.w_cuori_cfg(); s public.world_superstite; mx int; n int; ric int := (public.w_cuori_cfg()->>'ricarica_min')::int;
begin
  insert into public.world_superstite(user_id) values (p_user) on conflict (user_id) do nothing;
  select * into s from public.world_superstite where user_id = p_user for update;
  mx := least((k->>'max')::int, (k->>'base')::int + public.w_grado(s.xp) / (k->>'ogni_gradi')::int);
  if s.cuori is null or s.cuori >= mx then
    if s.cuori is distinct from mx or s.cuori_at is not null then update public.world_superstite set cuori = mx, cuori_at = null where user_id = p_user; end if;
    return jsonb_build_object('cuori', mx, 'max', mx, 'prossimo_s', 0);
  end if;
  n := floor(extract(epoch from now() - coalesce(s.cuori_at, now())) / 60.0 / ric)::int;
  if n > 0 then
    s.cuori := least(mx, s.cuori + n);
    s.cuori_at := case when s.cuori >= mx then null else s.cuori_at + make_interval(mins => n * ric) end;
    update public.world_superstite set cuori = s.cuori, cuori_at = s.cuori_at where user_id = p_user;
  end if;
  return jsonb_build_object('cuori', s.cuori, 'max', mx,
    'prossimo_s', case when s.cuori >= mx then 0 else greatest(0, ceil(extract(epoch from s.cuori_at + make_interval(mins => ric) - now())))::int end);
end $$;

-- un cuore in meno (la ricarica parte dal primo che manca)
create or replace function public.w_cuori_usa(p_user uuid) returns void
  language plpgsql security definer set search_path to 'public' as $$
declare c jsonb := public.w_cuori(p_user);
begin
  if (c->>'cuori')::int <= 0 then return; end if;
  update public.world_superstite set cuori = (c->>'cuori')::int - 1, cuori_at = coalesce(cuori_at, now()) where user_id = p_user;
end $$;

create or replace function public.world_cuori_info() returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); c jsonb;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  c := public.w_cuori(me);
  return (c || jsonb_build_object('ok', true, 'costo', ((c->>'max')::int - (c->>'cuori')::int) * (public.w_cuori_cfg()->>'gemme_cuore')::int,
    'ricarica_min', (public.w_cuori_cfg()->>'ricarica_min')::int))::json;
end $$;

-- 💎 riempi i cuori
create or replace function public.world_cuori_ricarica() returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); c jsonb; manca int; costo int; g int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  c := public.w_cuori(me); manca := (c->>'max')::int - (c->>'cuori')::int;
  if manca <= 0 then return json_build_object('ok', true, 'msg', '❤️ Hai già tutti i cuori', 'cuori', c); end if;
  costo := manca * (public.w_cuori_cfg()->>'gemme_cuore')::int;
  g := public.w_gemme_add(me, -costo, 'Cuori ricaricati', 'cuori', 'cuori:' || me || ':' || to_char(now(), 'YYYYMMDDHH24MISSMS'));
  if g is null then return json_build_object('ok', false, 'gemme_poche', true, 'msg', format('Servono 💎 %s', costo)); end if;
  update public.world_superstite set cuori = (c->>'max')::int, cuori_at = null where user_id = me;
  return json_build_object('ok', true, 'msg', format('❤️ Cuori pieni (−💎 %s)', costo), 'gemme', g, 'cuori', public.w_cuori(me));
end $$;

revoke all on function public.world_cuori_info() from public;
revoke all on function public.world_cuori_ricarica() from public;
grant execute on function public.world_cuori_info() to authenticated;
grant execute on function public.world_cuori_ricarica() to authenticated;
revoke all on function public.w_cuori(uuid) from public, anon, authenticated;
revoke all on function public.w_cuori_usa(uuid) from public, anon, authenticated;

create or replace function public.world_scontro_inizia(p_id bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); sc public.world_scontri; st jsonb; zs jsonb; lv int; cu jsonb; rv int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_scontri_tick();
  select * into sc from public.world_scontri where id = p_id and user_id = me for update;
  if sc.id is null then return json_build_object('ok', false, 'msg', 'Scontro non trovato'); end if;
  if sc.stato = 'viaggio' then return json_build_object('ok', false, 'msg', 'Il superstite è ancora in viaggio'); end if;
  if sc.stato <> 'pronto' then return json_build_object('ok', false, 'gia', true, 'stato', sc.stato, 'msg', case sc.stato when 'vinto' then '✅ Questo zombie l’hai già battuto' when 'scaduto' then '⌛ Lo zombie non ti ha aspettato: è andato via' when 'lotta' then 'Lo scontro è già aperto' else 'Questo scontro è già finito' end); end if;
  -- 081: ❤️ servono cuori per combattere
  cu := public.w_cuori(me);
  if (cu->>'cuori')::int <= 0 then return json_build_object('ok', false, 'cuori', cu, 'msg', format('❤️ Niente cuori: il prossimo torna fra %s min (o ricaricali con 💎)', ceil((cu->>'prossimo_s')::numeric / 60))); end if;
  st := public.w_sup_stats(me); zs := public.w_arena_zstats(sc.tipo, sc.livello);
  -- 081: lo zombie che ti ha già battuto (o da cui sei scappato) ha ancora la vita che gli avevi lasciato
  select vita into rv from public.world_zombie_feriti where user_id = me and zid = sc.zid and at > now() - interval '6 hours';
  if rv is not null and rv < (zs->>'vita')::int then zs := zs || jsonb_build_object('vita0', (zs->>'vita')::int, 'vita', rv); end if;
  -- 🏰 vicino a casa (entro 300 m da una tua casa) le fortificazioni aiutano: ❤️ +5 e 🛡️ +1 per livello della casa (max 5)
  select max(least(5, greatest(1, coalesce(b.level, 1)))) into lv from (select building_id, lat, lon from public.world_homes where user_id = me
      union select building_id, lat, lon from public.world_buildings where owner = me) x left join public.world_buildings b on b.building_id = x.building_id
    where sc.zlat is not null and public.w_km(x.lat, x.lon, sc.zlat, sc.zlon) <= 0.3;
  if lv is not null then st := st || jsonb_build_object('vita', (st->>'vita')::int + 5 * lv, 'difesa', (st->>'difesa')::int + lv, 'casa', lv); end if;
  update public.world_scontri set stato = 'lotta', inizio = now(), stats = st, zstats = zs where id = p_id;
  return json_build_object('ok', true, 'id', p_id, 'diff', sc.diff, 'modo', sc.modo, 'io', st, 'zombie', zs,
    'danno_io', public.w_arena_danno((st->>'forza')::int, (zs->>'difesa')::int),
    'danno_z', public.w_arena_danno((zs->>'forza')::int, (st->>'difesa')::int),
    'cuori', cu, 'nome', (select nome from public.world_superstite where user_id = me), 'avatar', (select avatar from public.world_superstite where user_id = me));
end $$;


create or replace function public.world_scontro_info(p_zid text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); z json; st jsonb; g int; c jsonb := public.w_arena_cfg(); v jsonb; sc public.world_scontri;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_scontri_tick();
  select * into sc from public.world_scontri where user_id = me and zid = p_zid;
  z := public.w_zm_trova(p_zid);
  if sc.id is null and (z is null or z->>'k' <> 'zombie') then return json_build_object('ok', false, 'msg', 'Questo zombie è sparito'); end if;
  if sc.id is null and exists (select 1 from public.world_zombie_presi where user_id = me and zid = p_zid) then return json_build_object('ok', false, 'msg', 'L’hai già abbattuto'); end if;
  perform public.w_sup(me); st := public.w_sup_stats(me); g := (st->>'grado')::int;
  v := public.w_arena_viaggio(me, coalesce(sc.zlat, (z->>'lat')::float), coalesce(sc.zlon, (z->>'lon')::float));
  return json_build_object('ok', true, 'cuori', public.w_cuori(me), 'zvita', (select vita from public.world_zombie_feriti f where f.user_id = me and f.zid = p_zid and f.at > now() - interval '6 hours'), 'zid', p_zid, 'tipo', coalesce(sc.tipo, z->>'tipo'), 'io', st, 'cfg', c, 'viaggio', v,
    'scontro', case when sc.id is null then null else json_build_object('id', sc.id, 'stato', sc.stato, 'modo', sc.modo, 'diff', sc.diff,
      'arrivo', sc.arrivo, 'scade', sc.scade, 'secondi', greatest(0, extract(epoch from sc.arrivo - now()))::int) end,
    'livelli', json_build_object(
      'facile', public.w_arena_zstats(coalesce(sc.tipo, z->>'tipo'), greatest(1, g + (c->'diff'->>'facile')::int)),
      'equilibrato', public.w_arena_zstats(coalesce(sc.tipo, z->>'tipo'), greatest(1, g)),
      'difficile', public.w_arena_zstats(coalesce(sc.tipo, z->>'tipo'), greatest(1, g + (c->'diff'->>'difficile')::int))));
end $$;


drop function if exists public.world_scontro_fine(bigint, text, integer);
create or replace function public.world_scontro_fine(p_id bigint, p_esito text, p_colpi integer, p_zvita integer default null) returns json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); sc public.world_scontri; c jsonb := public.w_arena_cfg(); el numeric; serve int; tmin numeric; v boolean;
  xp int := 0; q int; got json; nuovo boolean := false; g0 int; s public.world_superstite; rar int; mt int := 0;
  h record; cu jsonb; pen text := ''; zv int; gm int := 0; pz int := 0; gq int; nid text := public.w_slot_id(public.w_next_slot(now())); cg int := 0;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_esito not in ('vinto','perso','abbandonato') then return json_build_object('ok', false, 'msg', 'Esito non valido'); end if;
  select * into sc from public.world_scontri where id = p_id and user_id = me for update;
  if sc.id is null or sc.stato <> 'lotta' then return json_build_object('ok', false, 'msg', 'Scontro già chiuso'); end if;
  el := extract(epoch from now() - sc.inizio);
  serve := ceil((sc.zstats->>'vita')::numeric / public.w_arena_danno((sc.stats->>'forza')::int, (sc.zstats->>'difesa')::int) / 3.0);  -- la mossa speciale fa ×3
  tmin := serve / (c->>'colpi_s')::numeric;
  v := p_esito = 'vinto' and el >= tmin and el <= (c->>'durata_max_s')::int and coalesce(p_colpi, 0) >= serve;
  if not v then
    -- 081: lo zombie resta con la vita che gli hai lasciato (mai sotto un quarto); perdere = −1 ❤️; scappare = 1 energia (senza energia −1 ❤️)
    zv := greatest(ceil((coalesce((sc.zstats->>'vita0')::int, (sc.zstats->>'vita')::int)) * 0.25)::int, least((sc.zstats->>'vita')::int, coalesce(p_zvita, (sc.zstats->>'vita')::int)));
    insert into public.world_zombie_feriti(user_id, zid, vita, at) values (me, sc.zid, zv, now())
      on conflict (user_id, zid) do update set vita = least(public.world_zombie_feriti.vita, excluded.vita), at = now();
    if p_esito = 'abbandonato' then
      s := public.w_sup(me);
      if s.energia >= 1 then update public.world_superstite set energia = energia - 1 where user_id = me; pen := 'energia';
      else perform public.w_cuori_usa(me); pen := 'cuore'; end if;
    else perform public.w_cuori_usa(me); pen := 'cuore'; end if;
    cu := public.w_cuori(me);
    update public.world_scontri set stato = case when p_esito = 'abbandonato' then 'abbandonato' else 'perso' end, fine = now(),
      premi = jsonb_build_object('rifiutato', p_esito = 'vinto') where id = p_id;
    return json_build_object('ok', true, 'vinto', false, 'esito', case when p_esito = 'abbandonato' then 'abbandonato' else 'perso' end,
      'cuori', cu, 'pena', pen, 'zvita', zv,
      'msg', case when p_esito = 'vinto' then 'Lo scontro non torna: niente premi' when p_esito = 'abbandonato' then (case when pen = 'energia' then '🏃 Sei scappato (−1 energia): lo zombie resta lì, ferito' else '🏃 Sei scappato senza energia: −1 ❤️' end)
                  else '💀 Lo zombie ha vinto: −1 ❤️. Resta ferito: riprovaci' end);
  end if;
  rar := (sc.zstats->>'rar')::int;
  delete from public.world_zombie_feriti where user_id = me and zid = sc.zid;
  -- 🧟 guardiano battuto: la casa o il presidio restano liberati per te 24 ore
  if sc.modo = 'guardiano' then insert into public.world_liberate(user_id, target, at) values (me, substr(sc.zid, 3), now())
    on conflict (user_id, target) do update set at = now(); end if;
  nuovo := not exists (select 1 from public.world_zombie_presi where user_id = me and tipo = sc.tipo);
  insert into public.world_zombie_presi(user_id, zid, tipo) values (me, sc.zid, sc.tipo) on conflict do nothing;
  s := public.w_sup(me); g0 := public.w_grado(s.xp);
  xp := round((10 + 3 * sc.livello + 6 * rar) * (c->'xp_molt'->>sc.diff)::numeric)::int + case when nuovo then 20 else 0 end;
  q := 3 + sc.livello / 2 + rar * 2;
  got := public.w_res(me, q, q, q / 2); perform public.w_xp(me, xp);
  if rar >= 3 then mt := case rar when 3 then 10 else 30 end; perform public.w_pay(me, mt, 'Arena: ' || (sc.zstats->>'nome') || ' abbattuto'); end if;
  -- 🏠 zombie battuto entro 1 km da una tua casa: +2 alla difesa di quella casa per la prossima orda (max +10 a casa)
  for h in select x.building_id as bid from (select building_id, lat, lon from public.world_homes where user_id = me
      union select building_id, lat, lon from public.world_buildings where owner = me) x
      where sc.zlat is not null and public.w_km(x.lat, x.lon, sc.zlat, sc.zlon) <= 1 loop
    insert into public.world_assalti(bid, user_id, slot_id, kind, pts) values (h.bid, me, nid, 'gioco', 2)
      on conflict (bid, user_id, slot_id, kind) do update set pts = public.world_assalti.pts + 2;
    cg := cg + 1;
  end loop;
  -- 💎 gemme dal Gioco (tetto giornaliero) e 🎖️ piastrine per la pista settimanale
  gq := case when sc.diff = 'difficile' then 2 else 1 end
    + case when not exists (select 1 from public.world_scontri x where x.user_id = me and x.stato = 'vinto' and x.id <> sc.id
        and (x.fine at time zone 'Europe/Rome')::date = (now() at time zone 'Europe/Rome')::date) then 2 else 0 end
    + case when nuovo then 3 else 0 end;
  gm := public.w_gioco_gemme(me, gq, 'Gioco: vittoria in arena', 'scontro:' || sc.id, 'gioco:scontro:' || sc.id);
  pz := case sc.diff when 'difficile' then 15 when 'facile' then 6 else 10 end;
  perform public.w_piastrine(me, pz);
  s := public.w_sup(me);
  update public.world_scontri set stato = 'vinto', fine = now(),
    premi = jsonb_build_object('xp', xp, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int, 'carb', (got->>'carb')::int, 'mattoni', mt, 'nuovo', nuovo, 'case', cg, 'gemme', gm, 'piastrine', pz) where id = p_id;
  return json_build_object('ok', true, 'vinto', true, 'esito', 'vinto', 'xp', xp, 'nuovo', nuovo, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int,
    'carb', (got->>'carb')::int, 'mattoni', mt, 'salito', public.w_grado(s.xp) > g0, 'grado', public.w_grado(s.xp), 'nome', sc.zstats->>'nome', 'ic', sc.zstats->>'ic',
    'case_difese', cg, 'orda', right(nid, 2), 'gemme', gm, 'piastrine', pz, 'gemme_oggi', public.w_gioco_oggi(me), 'liberata', case when sc.modo = 'guardiano' then substr(sc.zid, 3) end, 'gemme_max', (public.w_gioco_cfg()->>'max_giorno')::int, 'cuori', public.w_cuori(me));
end $$;

revoke all on function public.world_scontro_fine(bigint, text, integer, integer) from public;
grant execute on function public.world_scontro_fine(bigint, text, integer, integer) to authenticated;

-- controllo: deve comparire "cuori pronti"
select 'cuori pronti' as controllo;
