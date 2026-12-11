-- =====================================================================
-- ZombieSafeHouse · MIGRAZIONE 078 — Prima passata (punti 4 e 8)
-- • 🏷️ Nomi delle case: tabella world_case_nomi (nome e località per giocatore e casa; l'ID della casa non cambia),
--   world_casa_nome_set, world_casa_localita_set, world_case_nomi, w_casa_etichetta; world_mine dà nome e località.
-- • 📍 Posizione per gli avvisi "vicino a te": tabella world_posizioni (una riga per giocatore, solo l'ultima),
--   world_posizione_set (solo se precisa: 100 m al massimo) e world_posizione_cancella.
-- • 🚨 Eventi: regole in un posto solo w_avvisi_cfg(); eventi intorno a OGNI casa (anche se il proprietario è lontano o
--   offline) e intorno a chi è in giro con una posizione recente; temi diversi per zona e per fascia di 6 ore
--   (w_evt_tema), premi ×0,8…×1,4 (world_eventi.molt); un solo avviso per giocatore e per evento (world_eventi_avvisi)
--   con le case che lo coprono e la distanza da te; world_evento_info (cosa puoi fare: dalla casa o con la Lente)
--   e world_evento_azione_da (parte dalla casa scelta).
-- • 🗑️ Bacheca: world_feed_nascondi (una) e world_feed_pulisci (vecchie: giorni e numero da tenere) per il proprio
--   elenco; le azioni ancora da fare restano.
-- Si può eseguire più volte.
-- =====================================================================

-- ---------- 🏷️ nomi delle case ----------
create table if not exists public.world_case_nomi (
  user_id uuid not null,
  bid text not null,
  nome text,
  localita text,
  updated_at timestamptz not null default now(),
  primary key (user_id, bid)
);
alter table public.world_case_nomi enable row level security;
revoke all on public.world_case_nomi from anon, authenticated;

create or replace function public.w_casa_mia(p_user uuid, p_bid text) returns boolean
  language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from public.world_homes where user_id = p_user and building_id = p_bid)
      or exists (select 1 from public.world_buildings where owner = p_user and building_id = p_bid); $$;

-- testo pulito: niente a capo, niente "|" (separatore degli avvisi), spazi compattati
create or replace function public.w_testo_pulito(p text, p_max int) returns text
  language sql immutable as $$
  select nullif(left(btrim(regexp_replace(regexp_replace(coalesce(p, ''), '[[:cntrl:]|<>]', ' ', 'g'), '\s+', ' ', 'g')), p_max), ''); $$;

create or replace function public.world_casa_nome_set(p_bid text, p_nome text) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); n text := public.w_testo_pulito(p_nome, 32);
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if not public.w_casa_mia(me, p_bid) then return json_build_object('ok', false, 'msg', 'Non è una tua casa'); end if;
  insert into public.world_case_nomi(user_id, bid, nome) values (me, p_bid, n)
    on conflict (user_id, bid) do update set nome = excluded.nome, updated_at = now();
  return json_build_object('ok', true, 'bid', p_bid, 'nome', n,
    'msg', case when n is null then '🏷️ Nome tolto' else '🏷️ Ora si chiama «' || n || '»' end);
end $$;

-- località (comune o quartiere): la trova l'app dalla mappa e la salva una volta
create or replace function public.world_casa_localita_set(p_bid text, p_loc text) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); l text := public.w_testo_pulito(p_loc, 40);
begin
  if me is null or l is null then return json_build_object('ok', false); end if;
  if not public.w_casa_mia(me, p_bid) then return json_build_object('ok', false, 'msg', 'Non è una tua casa'); end if;
  insert into public.world_case_nomi(user_id, bid, localita) values (me, p_bid, l)
    on conflict (user_id, bid) do update set localita = excluded.localita, updated_at = now();
  return json_build_object('ok', true);
end $$;

create or replace function public.world_case_nomi() returns json
  language sql stable security definer set search_path to 'public' as $$
  select coalesce(json_agg(json_build_object('bid', n.bid, 'nome', n.nome, 'localita', n.localita)), '[]'::json)
  from public.world_case_nomi n where n.user_id = auth.uid() and public.w_casa_mia(auth.uid(), n.bid); $$;

-- come si chiama una casa negli avvisi: nome scelto (o "Casa tua" / "Casa comprata") · località
create or replace function public.w_casa_etichetta(p_user uuid, p_bid text) returns text
  language sql stable security definer set search_path to 'public' as $$
  select coalesce(n.nome, case when exists (select 1 from public.world_homes h where h.user_id = p_user and h.building_id = p_bid)
                               then 'Casa tua' else 'Casa comprata' end)
         || coalesce(' · ' || n.localita, '')
  from (select 1) x left join public.world_case_nomi n on n.user_id = p_user and n.bid = p_bid; $$;

-- ---------- 🚨 regole degli avvisi (un posto solo) ----------
-- casa_km: un evento entro questa distanza da una tua casa ti viene segnalato (era il "3 km" di w_eventi_tick).
-- vicino_m: avvisi "vicino a te" entro 1.000 m inclusi dall'ultima posizione valida.
-- pos_min / pos_acc_m: una posizione vale se ha meno di 30 minuti e precisione di 100 m o meglio.
-- lente_m / lente_acc_max: per agire di persona (world_evento_qui, invariato) 60 m + precisione GPS (max 30).
create or replace function public.w_avvisi_cfg() returns jsonb
  language sql immutable as $$
  select jsonb_build_object('casa_km', 3, 'vicino_m', 1000, 'pos_min', 30, 'pos_acc_m', 100, 'lente_m', 60, 'lente_acc_max', 30,
    'molt_min', 0.8, 'molt_max', 1.4); $$;

-- ---------- 📍 posizione per gli avvisi ----------
create table if not exists public.world_posizioni (
  user_id uuid primary key,
  lat double precision not null,
  lon double precision not null,
  acc real not null,
  at timestamptz not null default now()
);
alter table public.world_posizioni enable row level security;
revoke all on public.world_posizioni from anon, authenticated;

-- casa o posto (case attive: casa vera + case comprate)
create or replace function public.w_case_tutte() returns table(user_id uuid, bid text, lat double precision, lon double precision)
  language sql stable security definer set search_path to 'public' as $$
  select h.user_id, h.building_id, h.lat, h.lon from public.world_homes h
  union all select b.owner, b.building_id, b.lat, b.lon from public.world_buildings b where b.owner is not null; $$;

-- tema della zona per 6 ore: 0 provviste, 1 combattimento, 2 superstiti da aiutare, 3-4 misto
create or replace function public.w_evt_tema(p_cella text) returns int
  language sql stable as $$
  select abs(hashtext(p_cella || ':' || to_char(now() at time zone 'UTC', 'YYYY-MM-DD') || ':' || (extract(hour from now() at time zone 'UTC')::int / 6))) % 5; $$;

create or replace function public.w_evt_scegli(p_cella text, p_sponsor boolean) returns text
  language plpgsql volatile as $$
declare t int := public.w_evt_tema(p_cella); r numeric := random();
begin
  if p_sponsor and r < 0.12 then return 'sponsor'; end if;
  r := random();
  if t = 0 then return case when r < 0.30 then 'cassa' when r < 0.50 then 'lancio' when r < 0.65 then 'auto' when r < 0.85 then 'farmacia' when r < 0.93 then 'salva' else 'nido' end;
  elsif t = 1 then return case when r < 0.10 then 'cassa' when r < 0.40 then 'nido' when r < 0.70 then 'cani' when r < 0.85 then 'orda' when r < 0.93 then 'salva' else 'auto' end;
  elsif t = 2 then return case when r < 0.35 then 'salva' when r < 0.65 then 'scorta' when r < 0.80 then 'cassa' when r < 0.90 then 'farmacia' else 'cani' end;
  end if;
  return case when r < 0.16 then 'cassa' when r < 0.27 then 'lancio' when r < 0.38 then 'auto' when r < 0.49 then 'farmacia' when r < 0.62 then 'salva'
              when r < 0.71 then 'scorta' when r < 0.82 then 'cani' when r < 0.94 then 'nido' else 'orda' end;
end $$;

alter table public.world_eventi add column if not exists molt numeric not null default 1;

-- un evento nuovo in una cella (r_min..r_max km dal punto); null se nella cella ce n'è stato uno negli ultimi 40 minuti
create or replace function public.w_evento_crea(p_lat double precision, p_lon double precision, p_rmin numeric, p_rmax numeric, p_gente int)
  returns bigint language plpgsql security definer set search_path to 'public' as $$
declare sp record; k text; r numeric; t numeric; la double precision; lo double precision; nid bigint; dur int; nm text; att int;
  cl text := public.w_cella(p_lat, p_lon); c jsonb := public.w_avvisi_cfg(); m numeric;
begin
  if exists (select 1 from public.world_eventi e where e.cella = cl and (e.stato = 'attivo' and e.end_at > now() or e.start_at > now() - interval '40 minutes')) then return null; end if;
  select s.id, s.name, s.lat, s.lon into sp from public.sponsors s
    where s.active and s.lat is not null and public.w_km(p_lat, p_lon, s.lat, s.lon) < greatest(1, p_rmax) order by random() limit 1;
  k := public.w_evt_scegli(cl, sp.id is not null);
  if k = 'sponsor' then la := sp.lat; lo := sp.lon;
  else t := random() * 2 * pi(); r := p_rmin + random() * (p_rmax - p_rmin);
       la := p_lat + r * cos(t) / 111.0; lo := p_lon + r * sin(t) / (111.0 * cos(radians(p_lat))); end if;
  dur := case k when 'nido' then 60 when 'orda' then 90 when 'sponsor' then 45 when 'lancio' then 40 else 30 end;
  att := least(80, 20 + 10 * greatest(1, coalesce(p_gente, 1)));
  att := case k when 'cani' then greatest(12, round(att * 0.6)::int) when 'orda' then least(200, att * 2) else att end;
  -- premi diversi per zona e nel tempo (stessa cella e stessa fascia = stesso moltiplicatore per tutti)
  m := round(((c->>'molt_min')::numeric + ((c->>'molt_max')::numeric - (c->>'molt_min')::numeric)
        * (abs(hashtext(cl || ':' || to_char(now() at time zone 'UTC', 'YYYY-MM-DD-HH24'))) % 1000) / 999.0)::numeric, 1);
  nm := case k when 'cassa' then '📦 Rifornimento caduto' when 'lancio' then '🚁 Lancio dall’elicottero' when 'auto' then '🚗 Auto abbandonata'
             when 'farmacia' then '💊 Farmacia aperta' when 'salva' then '🚑 Superstite ferito' when 'scorta' then '🚐 Famiglia da scortare'
             when 'cani' then '🐕 Branco di cani rabbiosi' when 'nido' then '🧟 Nido di zombie' when 'orda' then '🧟‍♂️ Orda di passaggio'
             else '⭐ ' || left(sp.name, 40) || ' sotto assedio' end;
  insert into public.world_eventi(kind, nome, lat, lon, cella, end_at, hp, hp_max, posti, sponsor_id, molt)
    values (k, nm, la, lo, cl, now() + make_interval(mins => dur),
            case when public.w_evt_stile(k) = 'nido' then att else 0 end, case when public.w_evt_stile(k) = 'nido' then att else 0 end,
            case k when 'cassa' then 3 when 'lancio' then 5 when 'auto' then 2 when 'farmacia' then 3 else 1 end, case when k = 'sponsor' then sp.id end, m)
    returning id into nid;
  return nid;
end $$;

-- quello usato dalla Lente (world_eventi_qui): stesse regole, 150–600 m da dove sei
create or replace function public.w_evento_nuovo(p_lat double precision, p_lon double precision) returns bigint
  language sql security definer set search_path to 'public' as $$
  select public.w_evento_crea(p_lat, p_lon, 0.15, 0.6, 1); $$;

-- ---------- 🔔 un avviso per giocatore e per evento ----------
create table if not exists public.world_eventi_avvisi (
  user_id uuid not null,
  evento_id bigint not null,
  case_n int not null default 0,
  vicino_m int,
  at timestamptz not null default now(),
  primary key (user_id, evento_id)
);
alter table public.world_eventi_avvisi enable row level security;
revoke all on public.world_eventi_avvisi from anon, authenticated;

-- per ogni evento attivo (o uno solo) e ogni giocatore (o uno solo): case entro casa_km e/o posizione recente entro vicino_m
create or replace function public.w_eventi_avvisa(p_evento bigint, p_user uuid) returns int
  language plpgsql security definer set search_path to 'public' as $$
declare c jsonb := public.w_avvisi_cfg(); ck numeric := (c->>'casa_km')::numeric; vm numeric := (c->>'vicino_m')::numeric;
  e record; u record; n int := 0; dla double precision; dlo double precision;
begin
  for e in select * from public.world_eventi ev where ev.stato = 'attivo' and ev.end_at > now() and (p_evento is null or ev.id = p_evento) loop
    dla := ck / 111.0; dlo := ck / (111.0 * greatest(0.1, cos(radians(e.lat))));
    for u in
      with ca as (
        select t.user_id, t.bid, public.w_km(e.lat, e.lon, t.lat, t.lon) as km from public.w_case_tutte() t
        where t.lat between e.lat - dla and e.lat + dla and t.lon between e.lon - dlo and e.lon + dlo
          and (p_user is null or t.user_id = p_user)),
      cc as (select user_id, string_agg(public.w_casa_etichetta(user_id, bid), ' + ' order by km) as case_txt, count(*) as n
             from ca where km <= ck group by user_id),
      po as (select p.user_id, round(public.w_km(e.lat, e.lon, p.lat, p.lon) * 1000)::int as m from public.world_posizioni p
             where p.at > now() - make_interval(mins => (c->>'pos_min')::int) and p.acc <= (c->>'pos_acc_m')::numeric
               and (p_user is null or p.user_id = p_user)
               and p.lat between e.lat - 0.0095 and e.lat + 0.0095 and p.lon between e.lon - 0.0095 / greatest(0.1, cos(radians(e.lat))) and e.lon + 0.0095 / greatest(0.1, cos(radians(e.lat))))
      select coalesce(cc.user_id, po.user_id) as user_id, cc.case_txt, coalesce(cc.n, 0) as n, case when po.m <= vm then po.m end as m
      from cc full join po on po.user_id = cc.user_id
      where cc.user_id is not null or po.m <= vm
    loop
      insert into public.world_eventi_avvisi(user_id, evento_id, case_n, vicino_m) values (u.user_id, e.id, u.n, u.m)
        on conflict do nothing;
      continue when not found;
      insert into public.world_feed(kind, actor, target, info)
        values ('evento', null, u.user_id, e.kind || '|' || e.id || '|v2|' || coalesce(u.case_txt, '') || '|' || coalesce(u.m::text, '')
                || '|' || floor(extract(epoch from e.end_at))::bigint);
      n := n + 1;
    end loop;
  end loop;
  return n;
end $$;

-- il giro (zsh-push, ogni 10 minuti): eventi intorno a tutte le case e a chi è in giro, poi gli avvisi
create or replace function public.w_eventi_tick() returns integer
  language plpgsql security definer set search_path to 'public' as $$
declare c record; cf jsonb := public.w_avvisi_cfg(); nuovi int := 0; nid bigint;
begin
  update public.world_eventi set stato = 'finito' where stato = 'attivo' and end_at <= now();
  for c in
    select x.cella, count(distinct x.user_id) as n, bool_or(x.giro) as giro,
           (array_agg(x.lat || ',' || x.lon order by random()))[1] as pt
    from (select public.w_cella(t.lat, t.lon) as cella, t.lat, t.lon, t.user_id, false as giro from public.w_case_tutte() t
          union all
          select public.w_cella(p.lat, p.lon), p.lat, p.lon, p.user_id, true from public.world_posizioni p
          where p.at > now() - make_interval(mins => (cf->>'pos_min')::int) and p.acc <= (cf->>'pos_acc_m')::numeric) x
    group by x.cella order by random() limit 300
  loop
    nid := public.w_evento_crea(split_part(c.pt, ',', 1)::double precision, split_part(c.pt, ',', 2)::double precision,
                                case when c.giro then 0.15 else 0.3 end, case when c.giro then 0.6 else 1.5 end, c.n::int);
    if nid is not null then nuovi := nuovi + 1; end if;
  end loop;
  perform public.w_eventi_avvisa(null, null);
  return nuovi;
end $$;

-- 📍 l'app manda la posizione (solo se precisa); se non c'è niente entro 1 km ne nasce uno (al massimo ogni 30 minuti a testa)
create or replace function public.world_posizione_set(p_lat double precision, p_lon double precision, p_acc double precision) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); c jsonb := public.w_avvisi_cfg(); w public.world_wallet; ul timestamptz; n int := 0; nid bigint;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_lat is null or p_lon is null or abs(p_lat) > 90 or abs(p_lon) > 180 then return json_build_object('ok', false, 'motivo', 'posizione'); end if;
  if p_acc is null or p_acc > (c->>'pos_acc_m')::numeric then
    return json_build_object('ok', false, 'motivo', 'impreciso', 'acc', round(coalesce(p_acc, 0)), 'max', (c->>'pos_acc_m')::int); end if;
  insert into public.world_posizioni(user_id, lat, lon, acc, at) values (me, p_lat, p_lon, p_acc, now())
    on conflict (user_id) do update set lat = excluded.lat, lon = excluded.lon, acc = excluded.acc, at = now();
  if not exists (select 1 from public.world_eventi e where e.stato = 'attivo' and e.end_at > now()
                 and public.w_km(e.lat, e.lon, p_lat, p_lon) * 1000 <= (c->>'vicino_m')::numeric) then
    w := public.w_wallet(me); ul := nullif(w.caps->>'evt_qui', '')::timestamptz;
    if ul is null or ul < now() - interval '30 minutes' then
      nid := public.w_evento_crea(p_lat, p_lon, 0.15, 0.6, 1);
      if nid is not null then update public.world_wallet set caps = caps || jsonb_build_object('evt_qui', now()) where user_id = me; end if;
    end if;
  end if;
  n := public.w_eventi_avvisa(null, me);
  return json_build_object('ok', true, 'avvisi', n);
end $$;

create or replace function public.world_posizione_cancella() returns json
  language sql security definer set search_path to 'public' as $$
  with d as (delete from public.world_posizioni where user_id = auth.uid() returning 1)
  select json_build_object('ok', true, 'tolta', (select count(*) from d)); $$;

-- ---------- 🚨 scheda dell'evento: cosa puoi fare e da dove ----------
create or replace function public.world_evento_info(p_id bigint, p_lat double precision, p_lon double precision, p_acc double precision) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); e public.world_eventi; s public.world_superstite; c jsonb := public.w_avvisi_cfg(); R numeric; m numeric; mx numeric; cs json;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into e from public.world_eventi where id = p_id;
  if e.id is null then return json_build_object('ok', false, 'msg', 'Evento non trovato'); end if;
  s := public.w_sup(me); R := public.w_sup_raggio(s.xp, s.abil);
  select coalesce(json_agg(json_build_object('bid', x.bid, 'nome', public.w_casa_etichetta(me, x.bid), 'km', round(x.km::numeric, 2), 'copre', x.km <= R) order by x.km), '[]'::json)
    into cs from (select t.bid, public.w_km(e.lat, e.lon, t.lat, t.lon) as km from public.w_case_tutte() t where t.user_id = me) x;
  if p_lat is not null and p_lon is not null then
    m := round(public.w_km(p_lat, p_lon, e.lat, e.lon) * 1000);
    mx := (c->>'lente_m')::numeric + least((c->>'lente_acc_max')::numeric, greatest(0, coalesce(p_acc, 0)));
  end if;
  return json_build_object('ok', true, 'id', e.id, 'kind', e.kind, 'nome', e.nome, 'lat', e.lat, 'lon', e.lon, 'end_at', e.end_at,
    'attivo', e.stato = 'attivo' and e.end_at > now(), 'hp', e.hp, 'hp_max', e.hp_max, 'posti', e.posti, 'molt', e.molt,
    'gente', (select count(*) from public.world_eventi_azioni a where a.evento_id = e.id),
    'mio', (select row_to_json(a) from public.world_eventi_azioni a where a.evento_id = e.id and a.user_id = me),
    'raggio', R, 'case', cs, 'qui_m', m, 'qui_max', mx, 'qui_ok', m is not null and m <= mx,
    'energia', s.energia, 'cfg', c);
end $$;

-- 🎒 parte dalla casa scelta (deve essere tua e coprire l'evento: lo controlla w_evento_esegui col raggio)
create or replace function public.world_evento_azione_da(p_id bigint, p_casa text) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); e public.world_eventi; s public.world_superstite; h record; km numeric; R numeric;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into e from public.world_eventi where id = p_id;
  if e.id is null or e.stato <> 'attivo' or e.end_at <= now() then return json_build_object('ok', false, 'msg', 'L’evento è finito'); end if;
  select t.lat, t.lon into h from public.w_case_tutte() t where t.user_id = me and t.bid = p_casa limit 1;
  if h.lat is null then return json_build_object('ok', false, 'msg', 'Non è una tua casa'); end if;
  s := public.w_sup(me); R := public.w_sup_raggio(s.xp, s.abil); km := round(public.w_km(h.lat, h.lon, e.lat, e.lon)::numeric, 2);
  if km > R then return json_build_object('ok', false, 'msg', format('Da questa casa è a %s km: il raggio del tuo superstite è %s km', km, R)); end if;
  perform public.w_wallet(me);
  update public.world_wallet set caps = jsonb_set(caps, '{partenza}', jsonb_build_object('bid', p_casa, 'at', now())) where user_id = me;
  return public.w_evento_esegui(me, p_id, false);
end $$;

-- ---------- 🗑️ bacheca ----------
create table if not exists public.world_feed_nascosti (
  user_id uuid not null,
  feed_id bigint not null,
  at timestamptz not null default now(),
  primary key (user_id, feed_id)
);
alter table public.world_feed_nascosti enable row level security;
revoke all on public.world_feed_nascosti from anon, authenticated;

-- azioni ancora da fare: restano (voti, inviti, richieste, attacchi in arrivo, aiuti chiesti, raduni) per 48 ore
create or replace function public.w_feed_da_fare(p_kind text, p_at timestamptz) returns boolean
  language sql stable as $$
  select p_kind in ('all_voto','all_invito','ally_req','pvp_arrivo','pvp_aiuto','raduno','casa_manca') and p_at > now() - interval '48 hours'; $$;

create or replace function public.world_feed_nascondi(p_id bigint) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); f public.world_feed;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into f from public.world_feed where id = p_id;
  if f.id is null then return json_build_object('ok', false, 'msg', 'Già tolta'); end if;
  if f.target = me and public.w_feed_da_fare(f.kind, f.created_at) then
    return json_build_object('ok', false, 'msg', 'È un’azione ancora da fare: rispondi prima'); end if;
  insert into public.world_feed_nascosti(user_id, feed_id) values (me, p_id) on conflict do nothing;
  return json_build_object('ok', true, 'msg', '🗑️ Tolta');
end $$;

-- vecchie: più vecchie di p_giorni giorni, oppure oltre le p_tieni più recenti (solo quelle "per te")
create or replace function public.world_feed_pulisci(p_giorni int, p_tieni int) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); n int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  with v as (
    select f.id, f.kind, f.created_at, row_number() over (order by f.id desc) as rn from public.world_feed f
    where f.target = me and not exists (select 1 from public.world_feed_nascosti z where z.user_id = me and z.feed_id = f.id)),
  t as (select id from v where not public.w_feed_da_fare(kind, created_at)
          and (created_at < now() - make_interval(days => greatest(0, coalesce(p_giorni, 7))) or rn > greatest(0, coalesce(p_tieni, 40)))),
  i as (insert into public.world_feed_nascosti(user_id, feed_id) select me, id from t on conflict do nothing returning 1)
  select count(*) into n from i;
  return json_build_object('ok', true, 'tolte', n, 'msg', case when n = 0 then 'Niente da togliere' else '🗑️ Tolte ' || n || ' notifiche vecchie' end);
end $$;

create or replace function public.world_feed_list(p_scope text) returns table(id bigint, kind text, actor uuid, actor_nick text, target uuid, target_nick text, comune text, info text, created_at timestamp with time zone)
  language sql stable security definer set search_path to 'public' as $$
  with me as (select lat, lon from public.world_homes where user_id = auth.uid())
  select f.id, f.kind, f.actor, public.w_nick(f.actor), f.target, case when f.target is not null then public.w_nick(f.target) end,
    (select case when p.visibile then p.comune end from public.profili_pubblici p where p.user_id = f.actor), f.info, f.created_at
  from public.world_feed f
  where f.created_at > now() - interval '7 days'
    and (f.kind not in ('dm','all_msg','gruppo_msg','gruppo_add') or f.target = auth.uid())
    and not exists (select 1 from public.world_feed_nascosti z where z.user_id = auth.uid() and z.feed_id = f.id)
    and (p_scope = 'mondo'
      or (p_scope = 'zona' and exists (select 1 from me where f.lat between me.lat - 0.3 and me.lat + 0.3 and f.lon between me.lon - 0.4 and me.lon + 0.4))
      or (p_scope = 'alleati' and (f.actor = auth.uid() or f.target = auth.uid() or public.w_are_allies(auth.uid(), f.actor)))
      or (p_scope = 'pervoi' and f.target = auth.uid()))
  order by f.id desc limit 40;
$$;

-- 💰 premi con il moltiplicatore della zona (molt): stesso corpo di prima, quantità × molt
create or replace function public.w_evento_esegui(p_me uuid, p_id bigint, p_persona boolean) RETURNS json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := p_me; e public.world_eventi; st text; qa int[]; c1 int := 0; c2 int := 0; c3 int := 0; s public.world_superstite; w public.world_wallet; a public.world_eventi_azioni;
  km numeric; n int; q int; xp int; d int; g int; got json; mt int := 0; p record; tot int; fin boolean := false;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into e from public.world_eventi where id = p_id for update;
  if e.id is null or e.stato <> 'attivo' or e.end_at <= now() then return json_build_object('ok', false, 'msg', 'L’evento è finito'); end if;
  s := public.w_sup(me); w := public.w_wallet(me); g := public.w_grado(s.xp);
  if not p_persona then
    km := public.w_sped_km(me, e.lat, e.lon);
    if km is null then return json_build_object('ok', false, 'msg', 'Ti serve una casa nel mondo'); end if;
    if km > public.w_sup_raggio(s.xp, s.abil) then
      return json_build_object('ok', false, 'msg', format('È a %s km: il raggio del tuo superstite è %s km', km, public.w_sup_raggio(s.xp, s.abil)));
    end if;
  end if;
  st := public.w_evt_stile(e.kind);
  select * into a from public.world_eventi_azioni where evento_id = e.id and user_id = me;
  if st in ('cassa','salva') and a.user_id is not null then return json_build_object('ok', false, 'msg', 'Ci sei già andato'); end if;
  if st = 'nido' and coalesce(a.colpi, 0) >= 3 then return json_build_object('ok', false, 'msg', 'Hai già dato 3 colpi: lascia spazio agli altri'); end if;
  if e.kind = 'salva' and w.cibo < 5 then return json_build_object('ok', false, 'msg', 'Servono 🥫 5 per curarlo'); end if;
  if e.kind = 'scorta' and w.carb < 5 then return json_build_object('ok', false, 'msg', 'Servono ⛽ 5 per scortarli'); end if;
  if st = 'cassa' and (select count(*) from public.world_eventi_azioni where evento_id = e.id) >= e.posti then
    update public.world_eventi set stato = 'finito' where id = e.id; return json_build_object('ok', false, 'msg', 'Arrivato tardi: la cassa è vuota');
  end if;
  -- di persona (con la Lente) niente energia: il viaggio l'hai fatto tu
  if not p_persona then
    if s.energia < 1 then return json_build_object('ok', false, 'msg', format('Serve 1 energia: si ricarica una ogni %s min', public.w_en_ric(s.abil))); end if;
    update public.world_superstite set energia = energia - 1,
      energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = me;
  end if;

  if st = 'cassa' then
    n := (select count(*) from public.world_eventi_azioni where evento_id = e.id);
    if n >= e.posti then update public.world_eventi set stato = 'finito' where id = e.id; return json_build_object('ok', false, 'msg', 'Arrivato tardi: è già tutto preso'); end if;
    -- quanto prende chi arriva 1°, 2°, … (per tipo)
    qa := case e.kind when 'lancio' then array[30,22,16,10,6] when 'auto' then array[30,15] when 'farmacia' then array[30,18,10] else array[24,14,8] end;
    q := greatest(1, round(qa[least(n + 1, array_length(qa, 1))] * coalesce(e.molt, 1))::int); xp := greatest(10, 30 - 10 * n);
    c1 := case e.kind when 'auto' then 0 when 'farmacia' then 0 when 'lancio' then q / 2 else q end;
    c2 := case e.kind when 'auto' then 0 when 'lancio' then q / 2 else q end;
    c3 := case e.kind when 'farmacia' then 0 else q end;
    got := public.w_res(me, c1, c2, c3); perform public.w_xp(me, xp);
    insert into public.world_eventi_azioni(evento_id, user_id, colpi, posto, premio) values (e.id, me, 1, n + 1, jsonb_build_object('legno', c1, 'cibo', c2, 'carb', c3, 'xp', xp));
    if n + 1 >= e.posti then update public.world_eventi set stato = 'finito' where id = e.id; end if;
    return json_build_object('ok', true, 'kind', e.kind, 'posto', n + 1, 'xp', xp, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int, 'carb', (got->>'carb')::int,
      'msg', format('%s Sei arrivato %s°: hai preso la tua parte', left(e.nome, 1), n + 1));
  elsif e.kind = 'salva' then
    update public.world_wallet set cibo = cibo - 5 where user_id = me;
    perform public.w_xp(me, 50); perform public.w_pay(me, 20, 'Evento: superstite salvato'); got := public.w_res(me, 0, 0, 10);
    insert into public.world_eventi_azioni(evento_id, user_id, colpi, posto, premio) values (e.id, me, 1, 1, '{"xp":50,"mattoni":20,"carb":10}'::jsonb);
    update public.world_eventi set stato = 'finito' where id = e.id;
    return json_build_object('ok', true, 'kind', e.kind, 'xp', 50, 'mattoni', 20, 'carb', (got->>'carb')::int, 'msg', '🚑 L’hai salvato! Ti ringrazia con quello che aveva');
  elsif e.kind = 'scorta' then
    update public.world_wallet set carb = carb - 5 where user_id = me;
    perform public.w_xp(me, 60); perform public.w_pay(me, 25, 'Evento: famiglia scortata'); got := public.w_res(me, 0, 15, 0);
    insert into public.world_eventi_azioni(evento_id, user_id, colpi, posto, premio) values (e.id, me, 1, 1, '{"xp":60,"mattoni":25,"cibo":15}'::jsonb);
    update public.world_eventi set stato = 'finito' where id = e.id;
    return json_build_object('ok', true, 'kind', e.kind, 'xp', 60, 'mattoni', 25, 'cibo', (got->>'cibo')::int, 'msg', '🚐 Famiglia al sicuro! Ti lasciano le loro provviste');
  end if;

  -- nido e sponsor: si abbatte insieme
  d := 5 + g / 2 + 2 * public.w_ab(s.abil, 'combattente') + 2 * public.w_eq(s.equip, 'arma');
  insert into public.world_eventi_azioni(evento_id, user_id, colpi, danno) values (e.id, me, 1, d)
    on conflict (evento_id, user_id) do update set colpi = public.world_eventi_azioni.colpi + 1, danno = public.world_eventi_azioni.danno + d, at = now();
  update public.world_eventi set hp = greatest(0, hp - d) where id = e.id returning * into e;
  perform public.w_xp(me, 5);
  if e.kind = 'sponsor' and e.sponsor_id is not null then
    begin insert into public.sponsor_events(sponsor_id, kind) values (e.sponsor_id, 'spedizione'); exception when others then null; end;
  end if;
  if e.hp <= 0 then
    fin := true;
    update public.world_eventi set stato = 'finito' where id = e.id;
    tot := greatest(1, (select sum(danno) from public.world_eventi_azioni where evento_id = e.id));
    for p in select * from public.world_eventi_azioni where evento_id = e.id loop
      q := round((10 + 40.0 * p.danno / tot) * case e.kind when 'orda' then 1.5 when 'cani' then 0.7 else 1 end * coalesce(e.molt, 1));
      perform public.w_res(p.user_id, q, q, q / 2); perform public.w_xp(p.user_id, 20 + p.danno);
      update public.world_eventi_azioni set premio = jsonb_build_object('legno', q, 'cibo', q, 'carb', q / 2, 'xp', 20 + p.danno) where evento_id = e.id and user_id = p.user_id;
      if p.user_id <> me then insert into public.world_feed(kind, actor, target, info) values ('evento_vinto', me, p.user_id, e.nome); end if;
    end loop;
    mt := case e.kind when 'orda' then 25 when 'cani' then 10 else 15 end; perform public.w_pay(me, mt, 'Evento: colpo finale');
  end if;
  return json_build_object('ok', true, 'kind', e.kind, 'danno', d, 'hp', e.hp, 'hp_max', e.hp_max, 'finito', fin, 'mattoni', mt,
    'msg', case when fin then '💥 Abbattuto! Premi a tutti quelli che hanno colpito, e 🧱 ' || mt || ' a te per il colpo finale' else format('💥 −%s: ne restano %s', d, e.hp) end);
end $$;

-- 🏷️ world_mine con nome e località delle case
create or replace function public.world_mine() RETURNS json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); w public.world_wallet; h public.world_homes; lvl int; rate int; hrs double precision;
begin
  if me is null then return null; end if;
  perform public.w_settle(me);
  w := public.w_wallet(me);
  select * into h from public.world_homes where user_id = me;
  lvl := public.w_level(w.lifetime);
  select coalesce(sum(5 + 5*level),0) into rate from public.world_buildings where owner = me;
  hrs := least(168, extract(epoch from (now() - w.last_rent)) / 3600.0);
  return json_build_object('mattoni', w.mattoni, 'lifetime', w.lifetime, 'wlevel', lvl, 'next', 100 * power(lvl,2),
    'max', public.w_max(lvl), 'radius_km', public.w_radius(lvl), 'rate', rate, 'ready', floor(rate*hrs/24.0),
    'home', case when h.user_id is null then null else json_build_object('building_id',h.building_id,'status',h.status,'lat',h.lat,'lon',h.lon,'first_at',h.first_at,'nome',(select n.nome from public.world_case_nomi n where n.user_id = me and n.bid = h.building_id),'localita',(select n.localita from public.world_case_nomi n where n.user_id = me and n.bid = h.building_id)) end,
    'houses', coalesce((select json_agg(json_build_object('building_id',b.building_id,'lat',b.lat,'lon',b.lon,'level',b.level,'value',b.paid+b.upgrades,'nome',n.nome,'localita',n.localita) order by b.bought_at) from public.world_buildings b left join public.world_case_nomi n on n.user_id = me and n.bid = b.building_id where b.owner = me),'[]'::json),
    'news', coalesce((select json_agg(json_build_object('delta',delta,'reason',reason) order by created_at) from public.world_log where user_id = me and not seen),'[]'::json));
end $$;

-- funzioni interne: non si chiamano dall'app
do $$ declare f text; begin
  foreach f in array array['public.w_casa_mia(uuid,text)','public.w_casa_etichetta(uuid,text)','public.w_case_tutte()',
    'public.w_evento_crea(double precision,double precision,numeric,numeric,integer)','public.w_evento_nuovo(double precision,double precision)',
    'public.w_eventi_avvisa(bigint,uuid)','public.w_eventi_tick()','public.w_evento_esegui(uuid,bigint,boolean)','public.w_evt_scegli(text,boolean)'] loop
    execute 'revoke execute on function ' || f || ' from public, anon, authenticated';
  end loop; end $$;

select 'prima passata pronta' as fatto;
