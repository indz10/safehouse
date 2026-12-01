-- =====================================================================
-- ZombieSafeHouse · MIGRAZIONE 070 — FASE 84: 🏚️ case infestate al posto dei superstiti simulati (01/12)
-- Piano approvato dai soci (documento "Case infestate — piano").
-- • Niente più superstiti simulati (w_is_npc sempre falso): niente 🤖, niente +30%, nessuna icona nuova.
-- • Ogni casa libera (e ogni appartamento, a sé) è una sorpresa decisa dal server per ciclo (w_sorpresa):
--   vuota (si compra come sempre), 🧟 guardiano o 🪺 nidiata (più zombie uno alla volta, come la Fase 83).
-- • Tre passi distinti: liberare (arena: world_guardiano → world_scontro_fine), prendere le provviste
--   (world_casa_provviste, una volta, solo chi ha liberato), comprare (world_buy, 24 ore di precedenza a chi ha liberato).
-- • Esplorare prima (world_esplora_casa, 1 energia, vale 24 ore). Reinfestazione dopo 3 giorni se non comprata.
-- • Condomini e complessi: ogni appartamento è un posto a sé ('b:<palazzo>~a<n>', w_app_posto).
-- • I presidi restano come prima (guardiano sempre, world_liberate).
-- Regole in w_inf_cfg(). Si può eseguire più volte.
-- =====================================================================

-- 🤖 i superstiti simulati non ci sono più
create or replace function public.w_is_npc(p_bid text) returns boolean language sql immutable as $$ select false; $$;

create or replace function public.w_inf_cfg() returns jsonb language sql immutable as $$
  select jsonb_build_object(
    'infestate_pct', 17, 'nidiata_su3', 1,          -- circa 1 casa su 6 infestata; fra le infestate 1 su 3 nidiata
    'nidiata', jsonb_build_array(3, 5),             -- quanti zombie in una nidiata (l'ultimo è il capo)
    'cibo', jsonb_build_array(10, 30), 'legno', jsonb_build_array(10, 30), 'carb', jsonb_build_array(0, 15),
    'nidiata_molt', 1.5, 'appart_molt', 0.5, 'edificio_molt_max', 3,
    'esplora_energia', 1, 'esplora_ore', 24, 'precedenza_ore', 24, 'reinfesta_giorni', 3, 'provviste_giorno', 5); $$;

create table if not exists public.world_infestazioni (
  posto text primary key,
  ciclo integer not null default 0,
  liberata_at timestamptz,
  liberata_da uuid references auth.users(id) on delete set null,
  provviste jsonb,
  prese_at timestamptz,
  prese_da uuid references auth.users(id) on delete set null
);
alter table public.world_infestazioni enable row level security;

create table if not exists public.world_esplorazioni (
  user_id uuid not null references auth.users(id) on delete cascade,
  posto text not null,
  ciclo integer not null,
  at timestamptz not null default now(),
  primary key (user_id, posto)
);
alter table public.world_esplorazioni enable row level security;

-- la sorpresa di un posto in un ciclo: {sorpresa: vuota|guardiano|nidiata, tipo, lista, provviste}
create or replace function public.w_sorpresa(p_posto text, p_ciclo integer) returns jsonb
  language plpgsql immutable set search_path to 'public' as $$
declare k jsonb := public.w_inf_cfg(); h bigint := abs(hashtext('inf:' || p_posto || ':' || p_ciclo)); s bigint; n int; l jsonb; i int; g json; m numeric := 1; sp text;
begin
  if h % 100 >= (k->>'infestate_pct')::int then sp := 'vuota';
  elsif (h / 100) % 3 < (k->>'nidiata_su3')::int then sp := 'nidiata';
  else sp := 'guardiano'; end if;
  if sp = 'vuota' then return jsonb_build_object('sorpresa', 'vuota'); end if;
  if sp = 'guardiano' then
    g := public.w_guardiano(p_posto || '@' || p_ciclo); l := jsonb_build_array(g->>'tipo');
  else
    n := (k->'nidiata'->>0)::int + (h / 300) % ((k->'nidiata'->>1)::int - (k->'nidiata'->>0)::int + 1);
    l := '[]'::jsonb; i := 1;
    while jsonb_array_length(l) < n - 1 loop
      s := abs(hashtext('infm:' || p_posto || ':' || p_ciclo || ':' || i));
      l := l || to_jsonb(public.w_zm_tipo_rar(case when s % 100 < 70 then 1 else 2 end, s / 100)); i := i + 1;
    end loop;
    l := l || to_jsonb(public.w_zm_tipo_rar(3, h / 7000));
    m := (k->>'nidiata_molt')::numeric;
  end if;
  return jsonb_build_object('sorpresa', sp, 'tipo', l->>0, 'lista', l, 'n', jsonb_array_length(l),
    'provviste', jsonb_build_object(
      'cibo', round(((k->'cibo'->>0)::int + (h / 11) % ((k->'cibo'->>1)::int - (k->'cibo'->>0)::int + 1)) * m)::int,
      'legno', round(((k->'legno'->>0)::int + (h / 13) % ((k->'legno'->>1)::int - (k->'legno'->>0)::int + 1)) * m)::int,
      'carb', round(((k->'carb'->>0)::int + (h / 17) % ((k->'carb'->>1)::int - (k->'carb'->>0)::int + 1)) * m)::int));
end $$;

-- 🏢 l'appartamento che toccherebbe a me in un condominio: quello che ho liberato (e non è comprato),
--    altrimenti il primo numero libero e non liberato da altri nelle ultime 24 ore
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

-- stato di un posto adesso (con la reinfestazione: liberata e non comprata da più di 3 giorni → nuovo ciclo)
create or replace function public.w_inf_stato(p_posto text) returns jsonb
  language plpgsql security definer set search_path to 'public' as $$
declare k jsonb := public.w_inf_cfg(); r public.world_infestazioni; sp jsonb;
begin
  select * into r from public.world_infestazioni where posto = p_posto for update;
  if r.posto is not null and r.liberata_at is not null and r.liberata_at < now() - make_interval(days => (k->>'reinfesta_giorni')::int)
     and not exists (select 1 from public.world_buildings b where b.building_id = substr(p_posto, 3) and b.owner is not null) then
    update public.world_infestazioni set ciclo = ciclo + 1, liberata_at = null, liberata_da = null, provviste = null, prese_at = null, prese_da = null
      where posto = p_posto returning * into r;
  end if;
  sp := public.w_sorpresa(p_posto, coalesce(r.ciclo, 0));
  return sp || jsonb_build_object('posto', p_posto, 'ciclo', coalesce(r.ciclo, 0),
    'liberata', r.liberata_at is not null, 'liberata_at', r.liberata_at, 'liberata_da', r.liberata_da,
    'fino', r.liberata_at + make_interval(hours => (k->>'precedenza_ore')::int),
    'prese', r.prese_at is not null, 'provviste_lib', r.provviste,
    'infestata', sp->>'sorpresa' <> 'vuota' and r.liberata_at is null);
end $$;

-- il posto di un edificio per me: appartamento (se nel condominio compro un appartamento) o edificio intero
create or replace function public.w_inf_posto(p_user uuid, p_bid text, p_q json) returns text
  language sql stable security definer set search_path to 'public' as $$
  select case when coalesce((p_q->>'appart')::boolean, false) then public.w_app_posto(p_user, split_part(p_bid, '~', 1))
              else 'b:' || p_bid end; $$;

-- provviste × moltiplicatore (arrotondate)
create or replace function public.w_prov_scala(p jsonb, m numeric) returns jsonb language sql immutable as $$
  select jsonb_build_object('cibo', round(coalesce((p->>'cibo')::int, 0) * m)::int, 'legno', round(coalesce((p->>'legno')::int, 0) * m)::int,
                            'carb', round(coalesce((p->>'carb')::int, 0) * m)::int); $$;

-- quanto valgono le provviste di quel posto: appartamento metà, edificio intero secondo la grandezza (max ×3)
create or replace function public.w_inf_molt(p_q json) returns numeric language sql immutable as $$
  select case when coalesce((p_q->>'condo')::boolean, false) then (public.w_inf_cfg()->>'appart_molt')::numeric
              else least((public.w_inf_cfg()->>'edificio_molt_max')::numeric, greatest(1, coalesce((p_q->>'molt')::numeric, 1))) end; $$;

-- 🏚️ scheda della casa: cosa si sa (esplorata), liberata da chi, provviste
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
revoke all on function public.world_casa_info(text, double precision, double precision) from public;
grant execute on function public.world_casa_info(text, double precision, double precision) to authenticated;

-- 🔦 esplora: 1 energia, sai cosa c'è dentro per 24 ore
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
revoke all on function public.world_esplora_casa(text, double precision, double precision) from public;
grant execute on function public.world_esplora_casa(text, double precision, double precision) to authenticated;

-- 🎒 provviste della casa liberata: una volta sola, solo chi l'ha liberata, max 5 case al giorno
create or replace function public.world_casa_provviste(p_posto text) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); p jsonb; got json; k jsonb := public.w_inf_cfg(); day text := to_char(now() at time zone 'Europe/Rome', 'YYYY-MM-DD'); n int; w public.world_wallet;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  w := public.w_wallet(me); n := coalesce((w.caps->>('prov:' || day))::int, 0);
  if n >= (k->>'provviste_giorno')::int then return json_build_object('ok', false, 'msg', format('Oggi hai già svuotato %s case: le provviste di questa restano qui fino a domani', n)); end if;
  update public.world_infestazioni set prese_at = now(), prese_da = me
   where posto = p_posto and liberata_da = me and liberata_at is not null and prese_at is null returning provviste into p;
  if p is null then return json_build_object('ok', false, 'msg', 'Le provviste di questa casa le hai già prese (o non l’hai liberata tu)'); end if;
  got := public.w_res(me, coalesce((p->>'legno')::int, 0), coalesce((p->>'cibo')::int, 0), coalesce((p->>'carb')::int, 0));
  update public.world_wallet set caps = jsonb_set(caps, array['prov:' || day], to_jsonb(n + 1)) where user_id = me;
  return json_build_object('ok', true, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int, 'carb', (got->>'carb')::int,
    'msg', format('🎒 Provviste prese: 🥫 %s · 🪵 %s · ⛽ %s', got->>'cibo', got->>'legno', got->>'carb'));
end $$;
revoke all on function public.world_casa_provviste(text) from public;
grant execute on function public.world_casa_provviste(text) to authenticated;

-- 🔑 acquisto: casa (o appartamento) infestata → prima l'arena; liberata da un altro → aspetta la sua precedenza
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

-- ⚔️ guardiano o nidiata: per le case la sorpresa del ciclo; i presidi come prima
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

-- 🏁 fine (070): il guardiano o la nidiata di una casa la liberano solo all'ultimo avversario; le provviste restano da prendere a parte
create or replace function public.world_scontro_fine(p_id bigint, p_esito text, p_colpi integer, p_zvita integer default null) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); sc public.world_scontri; c jsonb := public.w_arena_cfg(); el numeric; serve int; tmin numeric; v boolean;
  xp int := 0; q int; got json; nuovo boolean := false; g0 int; s public.world_superstite; rar int; mt int := 0;
  h record; cu jsonb; pen text := ''; zv int; gm int := 0; pz int := 0; gq int; nid text := public.w_slot_id(public.w_next_slot(now())); cg int := 0;
  fk text; nn int; k jsonb := public.w_incontri_cfg(); b jsonb; bx int := 0; bq int := 0; bm int := 0; bg int := 0; bgot json; nxt text; zn jsonb; avanti json; rip json; lib text; lprov jsonb;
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
    -- 🧟 guardiano o nidiata battuti: il posto è liberato (presidi: 24 ore per te; case: per il ciclo, con 24 ore di precedenza)
    if sc.modo = 'guardiano' then
      lib := substr(sc.zid, 3);
      insert into public.world_liberate(user_id, target, at) values (me, lib, now()) on conflict (user_id, target) do update set at = now();
      if left(lib, 2) = 'b:' then
        insert into public.world_infestazioni(posto, ciclo, liberata_at, liberata_da, provviste)
          values (lib, 0, now(), me, public.w_sorpresa(lib, 0)->'provviste')
          on conflict (posto) do update set liberata_at = now(), liberata_da = me, prese_at = null, prese_da = null
          where public.world_infestazioni.liberata_at is null
          returning provviste into lprov;
      end if;
    end if;
    -- ripulito tutto: premio dell'incontro, una volta sola (la riga passa a "vinto")
    if nn > 1 and sc.modo <> 'guardiano' then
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
    'liberata', lib, 'provviste', lprov, 'gemme_max', (public.w_gioco_cfg()->>'max_giorno')::int, 'cuori', public.w_cuori(me),
    'seq', sc.seq, 'n', nn, 'inc', sc.inc, 'avanti', avanti, 'ripulito', rip);
end $$;


-- controllo: deve comparire "case infestate pronte"
select 'case infestate pronte' as controllo;
