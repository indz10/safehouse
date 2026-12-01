-- =====================================================================
-- ZombieSafeHouse · MIGRAZIONE 069 — FASE 83: 🐕 branchi, 🧟 gruppi e 🪺 nidi (01/12)
-- • Ogni zombie del mondo (world_zombie_vicini) è un INCONTRO: singolo, 🐕 branco di cani (2–3), 🧟 gruppo in strada
--   (2–4) o 🪺 nido (4–6, l'ultimo è il capo). Deciso dal server (w_zm_inc), uguale per tutti nella stessa ora.
-- • Gli avversari si affrontano UNO ALLA VOLTA nello stesso scontro (world_scontri.seq / lista / inc): vinto uno,
--   lo scontro torna "pronto" col prossimo; i cuori sono quelli del superstite, quindi restano quelli che hai.
-- • Fra un avversario e l'altro: continuare (world_scontro_inizia) o fuggire (world_incontro_fuggi: 1 energia,
--   senza energia −1 ❤️; i premi degli avversari già battuti restano).
-- • Ripulito tutto: premio dell'incontro (w_incontri_cfg) una volta sola.
-- • Correzione: dopo una sconfitta o una fuga lo zombie (o il gruppo, da dove eri arrivato) si può riprovare
--   finché c'è (prima "Hai già affrontato questo zombie").
-- Si può eseguire più volte.
-- =====================================================================

alter table public.world_scontri add column if not exists seq integer not null default 1;
alter table public.world_scontri add column if not exists lista jsonb;
alter table public.world_scontri add column if not exists inc text not null default 'singolo';

-- regole in un posto solo
create or replace function public.w_incontri_cfg() returns jsonb language sql immutable as $$
  select jsonb_build_object(
    'nido_pct', 6, 'gruppo_pct', 18,              -- su 100 zombie (non cani, non leggendari): nidi e gruppi
    'branco', jsonb_build_array(2, 3), 'gruppo', jsonb_build_array(2, 4), 'nido', jsonb_build_array(4, 6),
    'fuga_energia', 1, 'attesa_min', 15,
    'bonus', jsonb_build_object(
      'branco', jsonb_build_object('xp', 25, 'res', 8, 'mattoni', 0, 'gemme', 1),
      'gruppo', jsonb_build_object('xp', 30, 'res', 10, 'mattoni', 10, 'gemme', 1),
      'nido',   jsonb_build_object('xp', 80, 'res', 20, 'mattoni', 30, 'gemme', 2))); $$;

-- tipo a caso (dal seme) con una certa rarità
create or replace function public.w_zm_tipo_rar(p_rar integer, p_seme bigint) returns text language sql immutable as $$
  select x.k from public.w_zm_tipi() x where x.rar = p_rar order by x.k
   offset (abs(p_seme) % (select count(*) from public.w_zm_tipi() y where y.rar = p_rar)) limit 1; $$;

-- com'è fatto l'incontro di uno zombie del mondo: {inc, lista}
create or replace function public.w_zm_inc(p_zid text, p_tipo text) returns jsonb
  language plpgsql immutable set search_path to 'public' as $$
declare k jsonb := public.w_incontri_cfg(); h bigint := abs(hashtext('inc:' || p_zid)); r int; n int; l jsonb; i int; s bigint;
begin
  if p_zid is null or p_zid !~ '^z' or p_tipo is null then return jsonb_build_object('inc', 'singolo', 'lista', jsonb_build_array(p_tipo)); end if;
  select t.rar into r from public.w_zm_tipi() t where t.k = p_tipo;
  if p_tipo = 'cane' then
    n := (k->'branco'->>0)::int + (h / 7) % ((k->'branco'->>1)::int - (k->'branco'->>0)::int + 1);
    select jsonb_agg('cane'::text) into l from generate_series(1, n);
    return jsonb_build_object('inc', 'branco', 'lista', l);
  end if;
  if coalesce(r, 1) >= 4 then return jsonb_build_object('inc', 'singolo', 'lista', jsonb_build_array(p_tipo)); end if;
  if h % 100 < (k->>'nido_pct')::int then
    n := (k->'nido'->>0)::int + (h / 100) % ((k->'nido'->>1)::int - (k->'nido'->>0)::int + 1);
    l := case when r < 3 then jsonb_build_array(p_tipo) else '[]'::jsonb end;
    i := 1;
    while jsonb_array_length(l) < n - 1 loop
      s := abs(hashtext('nm:' || p_zid || ':' || i));
      l := l || to_jsonb(public.w_zm_tipo_rar(case when s % 100 < 70 then 1 else 2 end, s / 100)); i := i + 1;
    end loop;
    -- l'ultimo è il capo (rarità 3)
    l := l || to_jsonb(case when r >= 3 then p_tipo else public.w_zm_tipo_rar(3, h / 1000) end);
    return jsonb_build_object('inc', 'nido', 'lista', l);
  end if;
  if h % 100 < (k->>'nido_pct')::int + (k->>'gruppo_pct')::int then
    n := (k->'gruppo'->>0)::int + (h / 100) % ((k->'gruppo'->>1)::int - (k->'gruppo'->>0)::int + 1);
    l := jsonb_build_array(p_tipo); i := 1;
    while jsonb_array_length(l) < n loop
      s := abs(hashtext('gm:' || p_zid || ':' || i));
      l := l || to_jsonb(public.w_zm_tipo_rar(case when s % 100 < 65 then 1 else 2 end, s / 100)); i := i + 1;
    end loop;
    return jsonb_build_object('inc', 'gruppo', 'lista', l);
  end if;
  return jsonb_build_object('inc', 'singolo', 'lista', jsonb_build_array(p_tipo));
end $$;

-- chiave del singolo avversario (zombie feriti, zombipedia)
create or replace function public.w_inc_key(p_zid text, p_lista jsonb, p_seq integer) returns text language sql immutable as $$
  select p_zid || case when coalesce(jsonb_array_length(p_lista), 1) > 1 then '#' || p_seq else '' end; $$;

-- 🗺️ zombie vicini: con il tipo d'incontro, quanti sono e quanti ne hai già battuti
create or replace function public.world_zombie_vicini(p_lat double precision, p_lon double precision) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); ci int; cj int; o bigint := public.w_zm_ora(); out json[] := '{}'; q json; i int; j int; ic jsonb; sq int;
begin
  if me is null or p_lat is null or p_lon is null then return '[]'::json; end if;
  ci := floor(p_lat / 0.0014); cj := floor(p_lon / 0.0019);
  for i in ci - 4 .. ci + 4 loop for j in cj - 4 .. cj + 4 loop
    q := public.w_zm_qua(i, j, o);
    if (q->>'zombie')::boolean then
      ic := public.w_zm_inc(q->>'zid', q->>'tipo');
      select s.seq - 1 into sq from public.world_scontri s where s.user_id = me and s.zid = q->>'zid' and s.stato <> 'vinto';
      out := out || json_build_object('k', 'zombie', 'id', q->>'zid', 'tipo', q->>'tipo', 'lat', (q->>'lat')::float, 'lon', (q->>'lon')::float,
        'inc', ic->>'inc', 'n', jsonb_array_length(ic->'lista'), 'lista', ic->'lista', 'fatti', coalesce(sq, 0),
        'preso', exists (select 1 from public.world_zombie_presi p where p.user_id = me and p.zid = q->>'zid'));
    end if;
    if (q->>'cassa')::boolean then
      out := out || json_build_object('k', 'cassa', 'id', q->>'cid', 'lat', (q->>'clat')::float, 'lon', (q->>'clon')::float,
        'preso', exists (select 1 from public.world_zombie_presi p where p.user_id = me and p.zid = q->>'cid'));
    end if;
  end loop; end loop;
  return json_build_object('ora', o, 'fine', to_timestamp((o + 1) * 3600), 'L', array_to_json(out));
end $$;

-- ℹ️ scheda dello zombie: l'avversario di adesso, l'incontro, e uno scontro chiuso male non blocca più
create or replace function public.world_scontro_info(p_zid text) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); z json; st jsonb; g int; c jsonb := public.w_arena_cfg(); v jsonb; sc public.world_scontri; ic jsonb; tp text; sq int := 1; att boolean;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_scontri_tick();
  select * into sc from public.world_scontri where user_id = me and zid = p_zid;
  z := public.w_zm_trova(p_zid);
  if sc.id is null and (z is null or z->>'k' <> 'zombie') then return json_build_object('ok', false, 'msg', 'Questo zombie è sparito'); end if;
  if exists (select 1 from public.world_zombie_presi where user_id = me and zid = p_zid) and (sc.id is null or sc.stato = 'vinto') then
    return json_build_object('ok', false, 'msg', case when coalesce(sc.inc, 'singolo') = 'singolo' then 'L’hai già abbattuto' else '✅ Li hai già battuti tutti' end); end if;
  att := sc.id is not null and sc.stato in ('viaggio','pronto','lotta');
  if sc.id is not null and not att and (z is null or z->>'k' <> 'zombie') then return json_build_object('ok', false, 'msg', 'Questo zombie è andato via'); end if;
  if sc.id is not null then ic := jsonb_build_object('inc', sc.inc, 'lista', coalesce(sc.lista, jsonb_build_array(sc.tipo))); sq := sc.seq;
  else ic := public.w_zm_inc(p_zid, z->>'tipo'); end if;
  tp := coalesce(ic->'lista'->>(sq - 1), sc.tipo, z->>'tipo');
  perform public.w_sup(me); st := public.w_sup_stats(me); g := (st->>'grado')::int;
  v := public.w_arena_viaggio(me, coalesce(sc.zlat, (z->>'lat')::float), coalesce(sc.zlon, (z->>'lon')::float));
  return json_build_object('ok', true, 'cuori', public.w_cuori(me),
    'zvita', (select vita from public.world_zombie_feriti f where f.user_id = me and f.zid = public.w_inc_key(p_zid, ic->'lista', sq) and f.at > now() - interval '6 hours'),
    'zid', p_zid, 'tipo', tp, 'io', st, 'cfg', c, 'viaggio', v,
    'incontro', json_build_object('inc', ic->>'inc', 'n', jsonb_array_length(ic->'lista'), 'lista', ic->'lista', 'seq', sq,
      'riprendi', sc.id is not null and not att and sq > 1),
    'energia', (select energia from public.world_superstite where user_id = me),
    'scontro', case when not att then null else json_build_object('id', sc.id, 'stato', sc.stato, 'modo', sc.modo, 'diff', sc.diff,
      'arrivo', sc.arrivo, 'scade', sc.scade, 'secondi', greatest(0, extract(epoch from sc.arrivo - now()))::int) end,
    'livelli', json_build_object(
      'facile', public.w_arena_zstats(tp, greatest(1, g + (c->'diff'->>'facile')::int)),
      'equilibrato', public.w_arena_zstats(tp, greatest(1, g)),
      'difficile', public.w_arena_zstats(tp, greatest(1, g + (c->'diff'->>'difficile')::int))));
end $$;

-- ⚔️ partenza: con l'incontro; uno scontro perso, abbandonato o scaduto si riprende da dove eri
create or replace function public.world_scontro_parti(p_zid text, p_modo text, p_diff text, p_lat double precision, p_lon double precision, p_acc double precision) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); z json; c jsonb := public.w_arena_cfg(); s public.world_superstite; g int; liv int; w public.world_wallet;
  day text := to_char(now() at time zone 'Europe/Rome', 'YYYY-MM-DD'); n int; v jsonb; d numeric; nid bigint; en int; cc int; ck int; ex public.world_esplora;
  old public.world_scontri; ic jsonb; sq int := 1; tp text;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_modo not in ('persona','superstite','esplora') or p_diff not in ('facile','equilibrato','difficile') then return json_build_object('ok', false, 'msg', 'Scelta non valida'); end if;
  z := public.w_zm_trova(p_zid);
  if z is null or z->>'k' <> 'zombie' then return json_build_object('ok', false, 'msg', 'Questo zombie è sparito'); end if;
  if exists (select 1 from public.world_zombie_presi where user_id = me and zid = p_zid) then return json_build_object('ok', false, 'msg', 'L’hai già abbattuto'); end if;
  select * into old from public.world_scontri where user_id = me and zid = p_zid for update;
  if old.id is not null and old.stato in ('viaggio','pronto','lotta') then return json_build_object('ok', false, 'msg', 'Hai già uno scontro aperto con questo zombie', 'id', old.id); end if;
  if old.id is not null and old.stato = 'vinto' then return json_build_object('ok', false, 'msg', 'L’hai già abbattuto'); end if;
  if p_modo = 'superstite' and exists (select 1 from public.world_scontri where user_id = me and stato in ('viaggio','pronto') and modo = 'superstite') then
    return json_build_object('ok', false, 'msg', 'Il superstite è già in viaggio verso uno zombie: affronta prima quello'); end if;
  if old.id is not null then ic := jsonb_build_object('inc', old.inc, 'lista', coalesce(old.lista, jsonb_build_array(old.tipo))); sq := old.seq;
  else ic := public.w_zm_inc(p_zid, z->>'tipo'); end if;
  tp := coalesce(ic->'lista'->>(sq - 1), z->>'tipo');
  w := public.w_wallet(me); n := coalesce((w.caps->>('arena:' || day))::int, 0);
  if n >= (c->>'max_giorno')::int then return json_build_object('ok', false, 'msg', 'Oggi hai già fatto ' || n || ' scontri: riposati'); end if;
  s := public.w_sup(me); g := public.w_grado(s.xp); liv := greatest(1, g + (c->'diff'->>p_diff)::int);
  if p_modo = 'esplora' then
    select * into ex from public.world_esplora where user_id = me;
    if ex.user_id is null or ex.at < now() - interval '3 minutes' then return json_build_object('ok', false, 'msg', 'Porta il superstite vicino allo zombie sulla mappa del gioco'); end if;
    d := public.w_km(ex.lat, ex.lon, (z->>'lat')::float, (z->>'lon')::float) * 1000;
    if d > (c->>'esplora_m')::int then return json_build_object('ok', false, 'msg', format('Il superstite è a %s m: avvicinalo a meno di %s m', round(d), (c->>'esplora_m')::int)); end if;
    if s.energia < 1 then return json_build_object('ok', false, 'msg', format('Serve 1 energia: si ricarica da sola (1 ogni %s min)', public.w_en_ric(s.abil))); end if;
  elsif p_modo = 'persona' then
    d := public.w_km(p_lat, p_lon, (z->>'lat')::float, (z->>'lon')::float) * 1000;
    if p_lat is null or d > (c->>'dist_m')::int + least(greatest(coalesce(p_acc, 0), 0), (c->>'acc_max_m')::int) then
      return json_build_object('ok', false, 'msg', format('Avvicinati: sei a %s m, serve meno di %s m', round(coalesce(d, 9999)), (c->>'dist_m')::int + least(greatest(coalesce(p_acc, 0), 0), (c->>'acc_max_m')::int)::int)); end if;
    if s.energia < 1 then return json_build_object('ok', false, 'msg', format('Serve 1 energia: si ricarica da sola (1 ogni %s min)', public.w_en_ric(s.abil))); end if;
  else
    v := public.w_arena_viaggio(me, (z->>'lat')::float, (z->>'lon')::float);
    if not coalesce((v->>'ok')::boolean, false) then
      return json_build_object('ok', false, 'msg', coalesce(v->>'msg', format('È a %s km: il raggio del superstite è %s km', v->>'km', v->>'raggio'))); end if;
    en := (v->>'energia')::int; cc := (v->>'cibo')::int; ck := (v->>'carb')::int;
    if s.energia < en then return json_build_object('ok', false, 'msg', format('Serve %s energia %s: ne hai %s', en, v->>'mezzo_nome', s.energia)); end if;
    if w.cibo < cc or w.carb < ck then return json_build_object('ok', false, 'msg', format('Per il viaggio servono 🥫 %s%s', cc, case when ck > 0 then ' e ⛽ ' || ck else '' end)); end if;
  end if;
  -- si riprende: la riga vecchia (persa, abbandonata o scaduta) lascia il posto alla nuova, dallo stesso avversario
  if old.id is not null then delete from public.world_scontri where id = old.id; end if;
  if p_modo in ('esplora','persona') then
    update public.world_superstite set energia = energia - 1, energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = me;
    insert into public.world_scontri(user_id, zid, tipo, modo, diff, livello, zlat, zlon, costo, stato, scade, seq, lista, inc)
      values (me, p_zid, tp, p_modo, p_diff, liv, (z->>'lat')::float, (z->>'lon')::float, '{"energia":1}', 'pronto', now() + interval '15 minutes', sq, ic->'lista', ic->>'inc') returning id into nid;
  else
    update public.world_wallet set cibo = cibo - cc, carb = carb - ck where user_id = me;
    update public.world_superstite set energia = energia - en, energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = me;
    insert into public.world_scontri(user_id, zid, tipo, modo, diff, livello, zlat, zlon, km, costo, stato, arrivo, scade, seq, lista, inc)
      values (me, p_zid, tp, 'superstite', p_diff, liv, (z->>'lat')::float, (z->>'lon')::float, (v->>'km')::numeric,
              jsonb_build_object('cibo', cc, 'carb', ck, 'energia', en, 'mezzo', v->>'mezzo'), 'viaggio',
              now() + make_interval(mins => (v->>'min')::int), now() + make_interval(mins => (v->>'min')::int + (c->>'attesa_min')::int), sq, ic->'lista', ic->>'inc') returning id into nid;
  end if;
  update public.world_wallet set caps = jsonb_set(caps, array['arena:' || day], to_jsonb(n + 1)) where user_id = me;
  return json_build_object('ok', true, 'id', nid, 'stato', case when p_modo = 'superstite' then 'viaggio' else 'pronto' end,
    'min', case when p_modo = 'superstite' then (v->>'min')::int else 0 end, 'seq', sq, 'n', jsonb_array_length(ic->'lista'), 'inc', ic->>'inc',
    'msg', case when p_modo <> 'superstite' then '🧟 Allo scontro!' else format('🎒 Il superstite parte %s: arriva fra %s min. Ti avviso io', v->>'mezzo_nome', v->>'min') end);
end $$;

-- ⚔️ inizio: l'avversario di adesso (ferito solo lui)
create or replace function public.world_scontro_inizia(p_id bigint) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); sc public.world_scontri; st jsonb; zs jsonb; lv int; cu jsonb; rv int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_scontri_tick();
  select * into sc from public.world_scontri where id = p_id and user_id = me for update;
  if sc.id is null then return json_build_object('ok', false, 'msg', 'Scontro non trovato'); end if;
  if sc.stato = 'viaggio' then return json_build_object('ok', false, 'msg', 'Il superstite è ancora in viaggio'); end if;
  if sc.stato <> 'pronto' then return json_build_object('ok', false, 'gia', true, 'stato', sc.stato, 'msg', case sc.stato when 'vinto' then '✅ Questo zombie l’hai già battuto' when 'scaduto' then '⌛ Lo zombie non ti ha aspettato: è andato via' when 'lotta' then 'Lo scontro è già aperto' else 'Questo scontro è già finito' end); end if;
  cu := public.w_cuori(me);
  if (cu->>'cuori')::int <= 0 then return json_build_object('ok', false, 'cuori', cu, 'msg', format('❤️ Niente cuori: il prossimo torna fra %s min (o ricaricali con 💎)', ceil((cu->>'prossimo_s')::numeric / 60))); end if;
  st := public.w_sup_stats(me); zs := public.w_arena_zstats(sc.tipo, sc.livello);
  -- 083: il capo del nido è più robusto
  if sc.inc = 'nido' and sc.seq = jsonb_array_length(sc.lista) then
    zs := zs || jsonb_build_object('vita', round((zs->>'vita')::int * 1.3)::int, 'capo', true, 'nome', 'Capo: ' || (zs->>'nome')); end if;
  select vita into rv from public.world_zombie_feriti where user_id = me and zid = public.w_inc_key(sc.zid, sc.lista, sc.seq) and at > now() - interval '6 hours';
  if rv is not null and rv < (zs->>'vita')::int then zs := zs || jsonb_build_object('vita0', (zs->>'vita')::int, 'vita', rv); end if;
  select max(least(5, greatest(1, coalesce(b.level, 1)))) into lv from (select building_id, lat, lon from public.world_homes where user_id = me
      union select building_id, lat, lon from public.world_buildings where owner = me) x left join public.world_buildings b on b.building_id = x.building_id
    where sc.zlat is not null and public.w_km(x.lat, x.lon, sc.zlat, sc.zlon) <= 0.3;
  if lv is not null then st := st || jsonb_build_object('vita', (st->>'vita')::int + 5 * lv, 'difesa', (st->>'difesa')::int + lv, 'casa', lv); end if;
  update public.world_scontri set stato = 'lotta', inizio = now(), stats = st, zstats = zs where id = p_id;
  return json_build_object('ok', true, 'id', p_id, 'diff', sc.diff, 'modo', sc.modo, 'io', st, 'zombie', zs,
    'danno_io', public.w_arena_danno((st->>'forza')::int, (zs->>'difesa')::int),
    'danno_z', public.w_arena_danno((zs->>'forza')::int, (st->>'difesa')::int),
    'incontro', json_build_object('inc', sc.inc, 'seq', sc.seq, 'n', coalesce(jsonb_array_length(sc.lista), 1), 'lista', coalesce(sc.lista, jsonb_build_array(sc.tipo))),
    'cuori', cu, 'nome', (select nome from public.world_superstite where user_id = me), 'avatar', (select avatar from public.world_superstite where user_id = me));
end $$;

-- 🏁 fine: un avversario alla volta; vinto l'ultimo, premio dell'incontro
create or replace function public.world_scontro_fine(p_id bigint, p_esito text, p_colpi integer, p_zvita integer default null) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); sc public.world_scontri; c jsonb := public.w_arena_cfg(); el numeric; serve int; tmin numeric; v boolean;
  xp int := 0; q int; got json; nuovo boolean := false; g0 int; s public.world_superstite; rar int; mt int := 0;
  h record; cu jsonb; pen text := ''; zv int; gm int := 0; pz int := 0; gq int; nid text := public.w_slot_id(public.w_next_slot(now())); cg int := 0;
  fk text; nn int; k jsonb := public.w_incontri_cfg(); b jsonb; bx int := 0; bq int := 0; bm int := 0; bg int := 0; bgot json; nxt text; zn jsonb; avanti json; rip json;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_esito not in ('vinto','perso','abbandonato') then return json_build_object('ok', false, 'msg', 'Esito non valido'); end if;
  select * into sc from public.world_scontri where id = p_id and user_id = me for update;
  if sc.id is null or sc.stato <> 'lotta' then return json_build_object('ok', false, 'msg', 'Scontro già chiuso'); end if;
  nn := coalesce(jsonb_array_length(sc.lista), 1); fk := public.w_inc_key(sc.zid, sc.lista, sc.seq);
  el := extract(epoch from now() - sc.inizio);
  serve := ceil((sc.zstats->>'vita')::numeric / public.w_arena_danno((sc.stats->>'forza')::int, (sc.zstats->>'difesa')::int) / 3.0);
  tmin := serve / (c->>'colpi_s')::numeric;
  v := p_esito = 'vinto' and el >= tmin and el <= (c->>'durata_max_s')::int and coalesce(p_colpi, 0) >= serve;
  if not v then
    zv := greatest(ceil((coalesce((sc.zstats->>'vita0')::int, (sc.zstats->>'vita')::int)) * 0.25)::int, least((sc.zstats->>'vita')::int, coalesce(p_zvita, (sc.zstats->>'vita')::int)));
    insert into public.world_zombie_feriti(user_id, zid, vita, at) values (me, fk, zv, now())
      on conflict (user_id, zid) do update set vita = least(public.world_zombie_feriti.vita, excluded.vita), at = now();
    if p_esito = 'abbandonato' then
      s := public.w_sup(me);
      if s.energia >= 1 then update public.world_superstite set energia = energia - 1 where user_id = me; pen := 'energia';
      else perform public.w_cuori_usa(me); pen := 'cuore'; end if;
    else perform public.w_cuori_usa(me); pen := 'cuore'; end if;
    cu := public.w_cuori(me);
    update public.world_scontri set stato = case when p_esito = 'abbandonato' then 'abbandonato' else 'perso' end, fine = now(),
      premi = coalesce(premi, '{}'::jsonb) || jsonb_build_object('rifiutato', p_esito = 'vinto') where id = p_id;
    return json_build_object('ok', true, 'vinto', false, 'esito', case when p_esito = 'abbandonato' then 'abbandonato' else 'perso' end,
      'cuori', cu, 'pena', pen, 'zvita', zv, 'seq', sc.seq, 'n', nn, 'inc', sc.inc,
      'msg', case when p_esito = 'vinto' then 'Lo scontro non torna: niente premi' when p_esito = 'abbandonato' then (case when pen = 'energia' then '🏃 Sei scappato (−1 energia): lo zombie resta lì, ferito' else '🏃 Sei scappato senza energia: −1 ❤️' end)
                  else '💀 Lo zombie ha vinto: −1 ❤️. Resta ferito: riprovaci' end
        || case when nn > 1 then format(' · ripartirai dall’avversario %s di %s', sc.seq, nn) else '' end);
  end if;
  rar := (sc.zstats->>'rar')::int;
  delete from public.world_zombie_feriti where user_id = me and zid = fk;
  if sc.modo = 'guardiano' then insert into public.world_liberate(user_id, target, at) values (me, substr(sc.zid, 3), now())
    on conflict (user_id, target) do update set at = now(); end if;
  nuovo := not exists (select 1 from public.world_zombie_presi where user_id = me and tipo = sc.tipo);
  insert into public.world_zombie_presi(user_id, zid, tipo) values (me, fk, sc.tipo) on conflict do nothing;
  s := public.w_sup(me); g0 := public.w_grado(s.xp);
  xp := round((10 + 3 * sc.livello + 6 * rar) * (c->'xp_molt'->>sc.diff)::numeric)::int + case when nuovo then 20 else 0 end;
  q := 3 + sc.livello / 2 + rar * 2;
  got := public.w_res(me, q, q, q / 2); perform public.w_xp(me, xp);
  if rar >= 3 then mt := case rar when 3 then 10 else 30 end; perform public.w_pay(me, mt, 'Arena: ' || (sc.zstats->>'nome') || ' abbattuto'); end if;
  for h in select x.building_id as bid from (select building_id, lat, lon from public.world_homes where user_id = me
      union select building_id, lat, lon from public.world_buildings where owner = me) x
      where sc.zlat is not null and public.w_km(x.lat, x.lon, sc.zlat, sc.zlon) <= 1 loop
    insert into public.world_assalti(bid, user_id, slot_id, kind, pts) values (h.bid, me, nid, 'gioco', 2)
      on conflict (bid, user_id, slot_id, kind) do update set pts = public.world_assalti.pts + 2;
    cg := cg + 1;
  end loop;
  gq := case when sc.diff = 'difficile' then 2 else 1 end
    + case when coalesce((sc.premi->>'vinti')::int, 0) = 0 and not exists (select 1 from public.world_scontri x where x.user_id = me and x.stato = 'vinto' and x.id <> sc.id
        and (x.fine at time zone 'Europe/Rome')::date = (now() at time zone 'Europe/Rome')::date) then 2 else 0 end
    + case when nuovo then 3 else 0 end;
  gm := public.w_gioco_gemme(me, gq, 'Gioco: vittoria in arena', 'scontro:' || sc.id || case when nn > 1 then ':' || sc.seq else '' end,
    'gioco:scontro:' || sc.id || case when nn > 1 then ':' || sc.seq else '' end);
  pz := case sc.diff when 'difficile' then 15 when 'facile' then 6 else 10 end;
  perform public.w_piastrine(me, pz);
  if sc.seq < nn then
    -- 083: avanti il prossimo avversario, nello stesso scontro
    nxt := sc.lista->>sc.seq; zn := public.w_arena_zstats(nxt, sc.livello);
    update public.world_scontri set stato = 'pronto', seq = sc.seq + 1, tipo = nxt, inizio = null, stats = null, zstats = null,
      scade = now() + make_interval(mins => (k->>'attesa_min')::int),
      premi = coalesce(premi, '{}'::jsonb) || jsonb_build_object('vinti', coalesce((premi->>'vinti')::int, 0) + 1,
        'xp', coalesce((premi->>'xp')::int, 0) + xp, 'gemme', coalesce((premi->>'gemme')::int, 0) + gm) where id = p_id;
    avanti := json_build_object('seq', sc.seq + 1, 'n', nn, 'tipo', nxt, 'nome', zn->>'nome', 'ic', zn->>'ic', 'rar', (zn->>'rar')::int,
      'capo', sc.inc = 'nido' and sc.seq + 1 = nn, 'energia', (select energia from public.world_superstite where user_id = me),
      'fuga_energia', (k->>'fuga_energia')::int);
  else
    -- ripulito tutto: premio dell'incontro, una volta sola (la riga passa a "vinto")
    if nn > 1 then
      b := k->'bonus'->coalesce(sc.inc, 'gruppo');
      if b is not null then
        bx := (b->>'xp')::int; bq := (b->>'res')::int; bm := (b->>'mattoni')::int;
        bgot := public.w_res(me, bq, bq, bq / 2); perform public.w_xp(me, bx);
        if bm > 0 then perform public.w_pay(me, bm, case sc.inc when 'nido' then 'Nido ripulito' when 'branco' then 'Branco abbattuto' else 'Gruppo abbattuto' end); end if;
        bg := public.w_gioco_gemme(me, (b->>'gemme')::int, 'Gioco: incontro completato', 'incontro:' || sc.id, 'gioco:incontro:' || sc.id);
      end if;
      insert into public.world_zombie_presi(user_id, zid, tipo) values (me, sc.zid, sc.tipo) on conflict do nothing;
      rip := json_build_object('inc', sc.inc, 'n', nn, 'xp', bx, 'legno', coalesce((bgot->>'legno')::int, 0), 'cibo', coalesce((bgot->>'cibo')::int, 0),
        'carb', coalesce((bgot->>'carb')::int, 0), 'mattoni', bm, 'gemme', bg);
    end if;
    update public.world_scontri set stato = 'vinto', fine = now(),
      premi = coalesce(premi, '{}'::jsonb) || jsonb_build_object('xp', xp, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int, 'carb', (got->>'carb')::int,
        'mattoni', mt, 'nuovo', nuovo, 'case', cg, 'gemme', gm, 'piastrine', pz, 'vinti', coalesce((sc.premi->>'vinti')::int, 0) + 1, 'ripulito', rip) where id = p_id;
  end if;
  s := public.w_sup(me);
  return json_build_object('ok', true, 'vinto', true, 'esito', 'vinto', 'xp', xp, 'nuovo', nuovo, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int,
    'carb', (got->>'carb')::int, 'mattoni', mt, 'salito', public.w_grado(s.xp) > g0, 'grado', public.w_grado(s.xp), 'nome', sc.zstats->>'nome', 'ic', sc.zstats->>'ic',
    'case_difese', cg, 'orda', right(nid, 2), 'gemme', gm, 'piastrine', pz, 'gemme_oggi', public.w_gioco_oggi(me),
    'liberata', case when sc.modo = 'guardiano' then substr(sc.zid, 3) end, 'gemme_max', (public.w_gioco_cfg()->>'max_giorno')::int, 'cuori', public.w_cuori(me),
    'seq', sc.seq, 'n', nn, 'inc', sc.inc, 'avanti', avanti, 'ripulito', rip);
end $$;

-- 🏃 fuga fra un avversario e l'altro: 1 energia (senza energia −1 ❤️); i premi già presi restano
create or replace function public.world_incontro_fuggi(p_id bigint) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); sc public.world_scontri; s public.world_superstite; pen text; k jsonb := public.w_incontri_cfg(); fe int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into sc from public.world_scontri where id = p_id and user_id = me for update;
  if sc.id is null or sc.stato <> 'pronto' or sc.seq <= 1 then return json_build_object('ok', false, 'msg', 'Non c’è niente da cui fuggire'); end if;
  fe := (k->>'fuga_energia')::int; s := public.w_sup(me);
  if s.energia >= fe then update public.world_superstite set energia = energia - fe where user_id = me; pen := 'energia';
  else perform public.w_cuori_usa(me); pen := 'cuore'; end if;
  update public.world_scontri set stato = 'abbandonato', fine = now() where id = p_id;
  return json_build_object('ok', true, 'pena', pen, 'cuori', public.w_cuori(me), 'energia', (select energia from public.world_superstite where user_id = me),
    'battuti', sc.seq - 1, 'n', coalesce(jsonb_array_length(sc.lista), 1),
    'msg', case when pen = 'energia' then format('🏃 Sei fuggito (−%s energia). Hai battuto %s su %s: i premi restano. Puoi tornare finché ci sono', fe, sc.seq - 1, coalesce(jsonb_array_length(sc.lista), 1))
                else format('🏃 Sei fuggito senza energia: −1 ❤️. Hai battuto %s su %s: i premi restano', sc.seq - 1, coalesce(jsonb_array_length(sc.lista), 1)) end);
end $$;
revoke all on function public.world_incontro_fuggi(bigint) from public;
grant execute on function public.world_incontro_fuggi(bigint) to authenticated;

-- scontri in corso: con l'avversario a cui sei arrivato
create or replace function public.world_scontri_miei() returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid();
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_scontri_tick();
  return json_build_object('ok', true, 'scontri', coalesce((select json_agg(json_build_object('id', s.id, 'zid', s.zid, 'tipo', s.tipo, 'modo', s.modo, 'diff', s.diff,
      'livello', s.livello, 'stato', s.stato, 'arrivo', s.arrivo, 'scade', s.scade, 'km', s.km, 'costo', s.costo,
      'secondi', greatest(0, extract(epoch from s.arrivo - now()))::int, 'nome', t.nome, 'ic', t.ic,
      'inc', s.inc, 'seq', s.seq, 'n', coalesce(jsonb_array_length(s.lista), 1)) order by s.arrivo)
    from public.world_scontri s join public.w_zm_tipi() t on t.k = s.tipo where s.user_id = me and s.stato in ('viaggio','pronto')), '[]'::json));
end $$;

-- controllo: deve comparire "incontri pronti"
select 'incontri pronti' as controllo;
