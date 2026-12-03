-- =====================================================================
-- ZombieSafeHouse · MIGRAZIONE 071 — SET-01: correzioni prioritarie (02/12)
-- • BUG-014 condominio: world_quote calcola la griglia anche quando nel palazzo hai già la tua unità
--   (stati mine / myhome / mypending): il palazzo resta un condominio, la tua unità è una casella "tua".
--   Nuovi campi: base (id del palazzo), appart_pieno (tutte le unità occupate).
-- • BUG-001 case infestate: world_casa_entra = "⚔️ Entra" senza comprare (niente mattoni, niente posto libero
--   tra le tue case): dice chi c'è dentro; si combatte con world_guardiano come prima.
-- • BUG-002/004: world_guardiano controlla il posto (deve essere quello che il server ti ha mostrato, dello stesso
--   edificio, libero, del ciclo attuale); w_app_posto tiene l'appartamento che hai esplorato / stai combattendo
--   invece di passare in silenzio a un altro numero; in un condominio pieno non si esplora/combatte più.
--   world_inf_punti ricorda, per ogni giocatore, il punto dell'edificio che il server gli ha mostrato (Entra / Compra /
--   Esplora): world_guardiano combatte solo lì, senza coordinate del client e senza punti scritti da altri.
--   Follow-up di revisione: capienza con i posti già riservati (niente ripiego sul n. 2), liberazione solo se il posto
--   è ancora disponibile alla vittoria (world_scontro_fine), funzioni interne delle infestazioni non chiamabili dai client,
--   messaggio delle spedizioni con il rapporto cibo/energia del server.
-- • BUG-013 spedizioni: world_sup_info restituisce tutte quelle in corso o da raccogliere; il limite di 8 vale
--   solo per lo storico delle raccolte.
-- • 🥫 → 🔋: world_energia_compra senza tetto giornaliero; rapporto in w_en_cfg() (10 cibo = 1 energia);
--   mai oltre il massimo di energia, mai cibo negativo, righe bloccate (niente doppie conversioni).
--   world_energia_info per la Bottega.
-- Nessun dato cancellato o convertito. Si può eseguire più volte.
-- =====================================================================

-- 🥫 → 🔋 regole (il client le legge da world_energia_info / world_sup_info)
create or replace function public.w_en_cfg() returns jsonb language sql immutable as $$
  select jsonb_build_object('cibo_per_energia', 10); $$;

-- il punto dell'edificio che il server ha mostrato a ciascun giocatore (serve a controllare il posto quando combatte)
create table if not exists public.world_inf_punti (
  user_id uuid not null, posto text not null, lat double precision not null, lon double precision not null,
  at timestamptz not null default now(), primary key (user_id, posto));
alter table public.world_inf_punti enable row level security;
revoke all on table public.world_inf_punti from anon, authenticated;

-- =====================================================================
-- 🥫 → 🔋 conversione senza tetto giornaliero
-- =====================================================================
create or replace function public.world_energia_compra(p_n int) returns json
language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); s public.world_superstite; w public.world_wallet; n int; mx int;
  k int := greatest(1, (public.w_en_cfg()->>'cibo_per_energia')::int);
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_sup(me); perform public.w_wallet(me);            -- ricarica dell'energia e portafoglio pronti
  select * into s from public.world_superstite where user_id = me for update;   -- niente conversioni doppie in parallelo
  select * into w from public.world_wallet where user_id = me for update;
  mx := public.w_en_max(s.abil);
  if s.energia >= mx then return json_build_object('ok', false, 'pieno', true, 'msg', 'Energia già al massimo'); end if;
  n := least(greatest(coalesce(p_n, 1), 1), mx - s.energia, floor(coalesce(w.cibo, 0)::numeric / k)::int);
  if n < 1 then return json_build_object('ok', false, 'msg', format('Servono 🥫 %s per 🔋 1', k)); end if;
  update public.world_wallet set cibo = cibo - k * n where user_id = me and cibo >= k * n;
  if not found then return json_build_object('ok', false, 'msg', format('Servono 🥫 %s per 🔋 1', k)); end if;
  update public.world_superstite set energia = least(mx, energia + n) where user_id = me;
  return json_build_object('ok', true, 'n', n, 'cibo_speso', k * n, 'energia', least(mx, s.energia + n), 'energia_max', mx,
    'cibo', coalesce(w.cibo, 0) - k * n, 'msg', format('🔋 +%s energia · 🥫 −%s', n, k * n));
end $$;
revoke all on function public.world_energia_compra(int) from public, anon;
grant execute on function public.world_energia_compra(int) to authenticated;

create or replace function public.world_energia_info() returns json
language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); s public.world_superstite; w public.world_wallet; mx int; k int := greatest(1, (public.w_en_cfg()->>'cibo_per_energia')::int);
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  s := public.w_sup(me); w := public.w_wallet(me); mx := public.w_en_max(s.abil);
  return json_build_object('ok', true, 'cibo', coalesce(w.cibo, 0), 'energia', s.energia, 'energia_max', mx, 'cibo_per_energia', k,
    'possibili', greatest(0, least(mx - s.energia, floor(coalesce(w.cibo, 0)::numeric / k)::int)));
end $$;
revoke all on function public.world_energia_info() from public, anon;
grant execute on function public.world_energia_info() to authenticated;

-- =====================================================================
-- 🎒 spedizioni: tutte quelle in corso o da raccogliere, lo storico al massimo 8
-- =====================================================================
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

-- =====================================================================
-- 🏢 world_quote: la griglia del condominio anche con la tua unità dentro (BUG-014)
-- =====================================================================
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
  -- 071: la griglia c'è anche quando la tua unità è in questo palazzo (mine / myhome / mypending)
  if st in ('home','owned','free','npc','mine','myhome','mypending') and position('~' in p_bid) = 0 then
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
  return json_build_object('status', st, 'price', price, 'can', can, 'why', why, 'base', base,
    'owner_nick', case when b.owner is not null then public.w_nick(b.owner) end, 'level', coalesce(b.level,1),
    'value', coalesce(b.paid,0) + coalesce(b.upgrades,0), 'mattoni', coalesce(w.mattoni,0), 'wlevel', lvl,
    'owned', nmine, 'max', public.w_max(lvl), 'radius_km', 20000, 'dist_km', round(coalesce(d,0)::numeric,1),
    'up_cost', 150 * coalesce(b.level,1), 'residents', coalesce(res,'[]'::json),
    'molt', mo, 'condo', condo, 'appart', app, 'appart_n', napp, 'appart_mio', mio_app, 'appart_max', coalesce((gr->>'n')::int, 12), 'appartamenti', coalesce(app_l, '[]'::json),
    'appart_pieno', condo and nab + napp >= coalesce((gr->>'n')::int, 12),
    'griglia', gr, 'abitanti', nab, 'celle', coalesce(celle, '[]'::json),
    'pending', coalesce(pend, exists (select 1 from public.world_homes x where x.status = 'pending' and public.w_stesso(x.building_id, x.lat, x.lon, base, p_lat, p_lon))));
end $$;

-- =====================================================================
-- 🏚️ il posto (appartamento) resta lo stesso dall'esplorazione all'acquisto (BUG-004)
-- =====================================================================
-- Ordine: 1) liberato da me e non comprato; 2) quello che sto combattendo (scontro aperto o perso nelle ultime 24 ore);
-- 3) quello che ho esplorato (entro esplora_ore); 4) il primo numero libero e non liberato da altri.
-- Mai un appartamento già comprato o liberato da un altro con la precedenza ancora valida.
create or replace function public.w_app_posto(p_user uuid, p_base text) returns text
  language plpgsql stable security definer set search_path to 'public' as $$
declare k jsonb := public.w_inf_cfg(); n int; p text; pre interval := make_interval(hours => (public.w_inf_cfg()->>'precedenza_ore')::int);
begin
  select i.posto into p from public.world_infestazioni i
   where i.posto like 'b:' || p_base || '~a%' and i.liberata_da = p_user and i.liberata_at > now() - pre
     and not exists (select 1 from public.world_buildings b where b.building_id = substr(i.posto, 3) and b.owner is not null)
   order by i.liberata_at desc limit 1;
  if p is not null then return p; end if;
  -- 071: lo scontro col guardiano di un appartamento di questo palazzo (zid 'g:b:<palazzo>~a<n>')
  select substr(c.zid, 3) into p from public.world_scontri c
   where c.user_id = p_user and c.zid like 'g:b:' || p_base || '~a%' and c.stato <> 'vinto'
     and c.creato > now() - interval '24 hours'
     and not exists (select 1 from public.world_buildings b where b.building_id = substr(c.zid, 5) and b.owner is not null)
     and not exists (select 1 from public.world_infestazioni i where i.posto = substr(c.zid, 3) and i.liberata_da <> p_user and i.liberata_at > now() - pre)
   order by c.id desc limit 1;
  if p is not null then return p; end if;
  -- 071: l'appartamento che ho esplorato
  select e.posto into p from public.world_esplorazioni e
   where e.user_id = p_user and e.posto like 'b:' || p_base || '~a%' and e.at > now() - make_interval(hours => (k->>'esplora_ore')::int)
     and not exists (select 1 from public.world_buildings b where b.building_id = substr(e.posto, 3) and b.owner is not null)
     and not exists (select 1 from public.world_infestazioni i where i.posto = e.posto and i.liberata_da <> p_user and i.liberata_at > now() - pre)
   order by e.at desc limit 1;
  if p is not null then return p; end if;
  select min(g) into n from generate_series(2, 400) g
   where not exists (select 1 from public.world_buildings b where b.building_id = p_base || '~a' || g and b.owner is not null)
     and not exists (select 1 from public.world_infestazioni i where i.posto = 'b:' || p_base || '~a' || g and i.liberata_da <> p_user
                       and i.liberata_at > now() - pre);
  -- follow-up: nessun numero libero → nessun posto (prima ripiegava sul 2, che poteva essere di un altro)
  return case when n is null then null else 'b:' || p_base || '~a' || n end;
end $$;

-- il posto per me: null se è un condominio pieno (niente da esplorare o combattere)
-- follow-up: le unità libere sono griglia − abitanti − comprate; quelle liberate da altri (nella precedenza) sono
-- riservate: se non ne resta nessuna e tu non ne hai già una (liberata, in combattimento o esplorata), niente posto.
create or replace function public.w_inf_posto(p_user uuid, p_bid text, p_q json) returns text
  language plpgsql stable security definer set search_path to 'public' as $$
declare v_base text := split_part(p_bid, '~', 1); p text; libere int; ris int; mio boolean; pre interval := make_interval(hours => (public.w_inf_cfg()->>'precedenza_ore')::int);
begin
  if not coalesce((p_q->>'appart')::boolean, false) then return 'b:' || p_bid; end if;
  if coalesce((p_q->>'appart_pieno')::boolean, false) then return null; end if;
  p := public.w_app_posto(p_user, v_base);
  if p is null then return null; end if;
  mio := exists (select 1 from public.world_infestazioni i where i.posto = p and i.liberata_da = p_user and i.liberata_at > now() - pre)
      or exists (select 1 from public.world_scontri c where c.user_id = p_user and c.zid = 'g:' || p and c.stato <> 'vinto' and c.creato > now() - interval '24 hours')
      or exists (select 1 from public.world_esplorazioni e where e.user_id = p_user and e.posto = p and e.at > now() - make_interval(hours => (public.w_inf_cfg()->>'esplora_ore')::int));
  if mio then return p; end if;
  libere := coalesce((p_q->'griglia'->>'n')::int, (p_q->>'appart_max')::int, 12) - coalesce((p_q->>'abitanti')::int, 0) - coalesce((p_q->>'appart_n')::int, 0);
  select count(*) into ris from public.world_infestazioni i
   where i.posto like 'b:' || v_base || '~a%' and i.liberata_da is not null and i.liberata_da <> p_user and i.liberata_at > now() - pre
     and not exists (select 1 from public.world_buildings b where b.building_id = substr(i.posto, 3) and b.owner is not null);
  if libere - ris <= 0 then return null; end if;
  return p;
end $$;

-- il server ricorda dove sta l'edificio del posto che ha mostrato (per controllarlo quando si combatte)
-- (ognuno ha il suo punto: chi scrive coordinate sbagliate non cambia il posto degli altri)
drop function if exists public.w_inf_segna(text, int, double precision, double precision);
create or replace function public.w_inf_segna(p_user uuid, p_posto text, p_lat double precision, p_lon double precision) returns void
  language sql security definer set search_path to 'public' as $$
  insert into public.world_inf_punti(user_id, posto, lat, lon, at)
    select p_user, p_posto, p_lat, p_lon, now() where p_user is not null and p_posto is not null and p_lat is not null and p_lon is not null
  on conflict (user_id, posto) do update set lat = excluded.lat, lon = excluded.lon, at = now(); $$;
revoke all on function public.w_inf_segna(uuid, text, double precision, double precision) from public, anon, authenticated;

-- 🏚️ scheda della casa (070 + posto null in un condominio pieno)
create or replace function public.world_casa_info(p_bid text, p_lat double precision, p_lon double precision) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); q json; v_posto text; s jsonb; e public.world_esplorazioni; k jsonb := public.w_inf_cfg(); mia boolean;
begin
  if me is null or p_bid is null then return json_build_object('ok', false); end if;
  if position('~' in p_bid) = 0 then p_bid := public.w_canon(p_bid, p_lat, p_lon); end if;
  q := public.world_quote(p_bid, p_lat, p_lon);
  if not (q->>'status' = 'free' or coalesce((q->>'appart')::boolean, false)) then return json_build_object('ok', true, 'conta', false); end if;
  v_posto := public.w_inf_posto(me, p_bid, q);
  if v_posto is null then return json_build_object('ok', true, 'conta', false, 'pieno', true); end if;
  s := public.w_inf_stato(v_posto);
  select * into e from public.world_esplorazioni x where x.user_id = me and x.posto = v_posto and x.ciclo = (s->>'ciclo')::int
     and x.at > now() - make_interval(hours => (k->>'esplora_ore')::int);
  mia := (s->>'liberata_da') = me::text;
  return json_build_object('ok', true, 'conta', true, 'posto', v_posto, 'appart', coalesce((q->>'condo')::boolean, false),
    'esplorata', case when e.user_id is not null then json_build_object('sorpresa', s->>'sorpresa', 'lista', s->'lista', 'n', s->'n',
        'provviste', case when s->>'sorpresa' = 'vuota' then null else public.w_prov_scala(s->'provviste', public.w_inf_molt(q)) end) end,
    'liberata', (s->>'liberata')::boolean, 'mia', mia, 'da_nick', case when (s->>'liberata')::boolean and not mia then public.w_nick((s->>'liberata_da')::uuid) end,
    'fino', s->>'fino', 'prese', (s->>'prese')::boolean, 'provviste', case when mia then s->'provviste_lib' end,
    'infestata', (s->>'infestata')::boolean and e.user_id is not null,
    'energia', (select energia from public.world_superstite where user_id = me), 'esplora_energia', (k->>'esplora_energia')::int);
end $$;

-- 🔦 esplora (070 + posto ricordato, condominio pieno)
create or replace function public.world_esplora_casa(p_bid text, p_lat double precision, p_lon double precision) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); q json; v_posto text; s jsonb; k jsonb := public.w_inf_cfg(); su public.world_superstite; en int := (public.w_inf_cfg()->>'esplora_energia')::int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if position('~' in p_bid) = 0 then p_bid := public.w_canon(p_bid, p_lat, p_lon); end if;
  q := public.world_quote(p_bid, p_lat, p_lon);
  if not (q->>'status' = 'free' or coalesce((q->>'appart')::boolean, false)) then return json_build_object('ok', false, 'msg', 'Qui non c’è niente da esplorare'); end if;
  v_posto := public.w_inf_posto(me, p_bid, q);
  if v_posto is null then return json_build_object('ok', false, 'msg', 'Il condominio è pieno: non ci sono appartamenti abbandonati'); end if;
  s := public.w_inf_stato(v_posto);
  if (s->>'liberata')::boolean then return json_build_object('ok', false, 'msg', 'È già stata liberata: dentro non c’è più nessuno'); end if;
  if not exists (select 1 from public.world_esplorazioni x where x.user_id = me and x.posto = v_posto and x.ciclo = (s->>'ciclo')::int
                   and x.at > now() - make_interval(hours => (k->>'esplora_ore')::int)) then
    su := public.w_sup(me);
    if su.energia < en then return json_build_object('ok', false, 'msg', format('Serve %s energia: si ricarica da sola', en), 'energia', true); end if;
    update public.world_superstite set energia = energia - en, energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = me;
    insert into public.world_esplorazioni(user_id, posto, ciclo, at) values (me, v_posto, (s->>'ciclo')::int, now())
      on conflict (user_id, posto) do update set ciclo = excluded.ciclo, at = now();
  end if;
  perform public.w_inf_segna(me, v_posto, p_lat, p_lon);
  return json_build_object('ok', true, 'posto', v_posto, 'sorpresa', s->>'sorpresa', 'lista', s->'lista', 'n', s->'n',
    'provviste', case when s->>'sorpresa' = 'vuota' then null else public.w_prov_scala(s->'provviste', public.w_inf_molt(q)) end,
    'msg', case s->>'sorpresa' when 'vuota' then '🔦 Dentro non c’è nessuno: puoi comprarla subito'
                               when 'guardiano' then '🔦 C’è un guardiano: dovrai batterlo per liberarla'
                               else format('🔦 C’è una nidiata di %s zombie: li affronterai uno alla volta', s->'n') end);
end $$;

-- ⚔️ ENTRA (BUG-001): chi c'è dentro, senza comprare. Non chiede mattoni né posti liberi tra le tue case;
--    non costa niente (il combattimento costa 1 energia in world_guardiano). Casa vuota: si dice e basta.
create or replace function public.world_casa_entra(p_bid text, p_lat double precision, p_lon double precision) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); q json; v_posto text; s jsonb; g json;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_bid is null or p_lat is null or p_lon is null then return json_build_object('ok', false, 'msg', 'Edificio non valido'); end if;
  p_bid := public.w_canon(split_part(p_bid, '~', 1), p_lat, p_lon);
  q := public.world_quote(p_bid, p_lat, p_lon);
  if not (q->>'status' = 'free' or coalesce((q->>'appart')::boolean, false)) then
    return json_build_object('ok', false, 'msg', 'Qui non ci sono case abbandonate in cui entrare'); end if;
  v_posto := public.w_inf_posto(me, p_bid, q);
  if v_posto is null then return json_build_object('ok', false, 'msg', 'Il condominio è pieno: non ci sono appartamenti abbandonati'); end if;
  s := public.w_inf_stato(v_posto);
  perform public.w_inf_segna(me, v_posto, p_lat, p_lon);
  if (s->>'liberata')::boolean then
    return json_build_object('ok', true, 'vuota', true, 'liberata', true, 'target', v_posto, 'mia', (s->>'liberata_da') = me::text,
      'msg', case when (s->>'liberata_da') = me::text then '✅ L’hai già liberata tu' else format('🔒 L’ha liberata @%s', public.w_nick((s->>'liberata_da')::uuid)) end); end if;
  if not (s->>'infestata')::boolean then
    return json_build_object('ok', true, 'vuota', true, 'target', v_posto, 'msg', '🏚️ Dentro non c’è nessuno: non serve combattere'); end if;
  select json_build_object('tipo', t.k, 'nome', t.nome, 'ic', t.ic, 'rar', t.rar) into g from public.w_zm_tipi() t where t.k = s->>'tipo';
  return json_build_object('ok', true, 'guardiano', g, 'target', v_posto, 'sorpresa', s->>'sorpresa',
    'nidiata', case when s->>'sorpresa' = 'nidiata' then json_build_object('n', s->'n', 'lista', s->'lista') end,
    'msg', case when s->>'sorpresa' = 'nidiata' then format('🪺 Dentro c’è una nidiata di %s zombie!', s->'n') else '🧟 Dentro c’è un guardiano!' end);
end $$;
revoke all on function public.world_casa_entra(text, double precision, double precision) from public, anon;
grant execute on function public.world_casa_entra(text, double precision, double precision) to authenticated;

-- 🔑 acquisto (070 + posto ricordato, condominio pieno). Prezzi, regole e precedenza invariati.
create or replace function public.world_buy(p_bid text, p_lat double precision, p_lon double precision) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); q json; price int; got text; v_posto text; s jsonb; g json;
begin
  p_bid := public.w_canon(split_part(p_bid, '~', 1), p_lat, p_lon);
  if me is null then return json_build_object('ok',false,'msg','Accedi per comprare'); end if;
  perform public.w_cleanup();
  q := public.world_quote(p_bid, p_lat, p_lon);
  if q->>'status' = 'free' or coalesce((q->>'appart')::boolean, false) then
    v_posto := public.w_inf_posto(me, p_bid, q);
    if v_posto is null then return json_build_object('ok',false,'msg',coalesce(nullif(q->>'why',''),'Il condominio è pieno')); end if;
    s := public.w_inf_stato(v_posto);
    if (s->>'infestata')::boolean then
      perform public.w_inf_segna(me, v_posto, p_lat, p_lon);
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

-- ⚔️ guardiano (070 + controlli BUG-002): per una casa il posto deve essere quello che il server ti ha mostrato
create or replace function public.world_guardiano(p_target text, p_diff text, p_lat double precision, p_lon double precision) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); c jsonb := public.w_arena_cfg(); gd json; su public.world_superstite; g int; liv int; nid bigint; sc public.world_scontri;
  la double precision := p_lat; lo double precision := p_lon; v_zid text := 'g:' || p_target; w public.world_wallet;
  day text := to_char(now() at time zone 'Europe/Rome', 'YYYY-MM-DD'); n int; s jsonb; l jsonb; v_inc text := 'singolo'; sq int := 1; q json;
  v_base text; v_atteso text;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_target !~ '^(b|p):' then return json_build_object('ok', false, 'msg', 'Posto non valido'); end if;
  if coalesce(p_diff, '') not in ('facile','equilibrato','difficile') then p_diff := 'equilibrato'; end if;
  if left(p_target, 2) = 'p:' then
    if public.w_liberata(me, p_target) then return json_build_object('ok', true, 'liberata', true, 'msg', '✅ L’hai già liberato: ora puoi prenderlo'); end if;
    select lat, lon into la, lo from public.world_presidi where id = substr(p_target, 3);
    gd := public.w_guardiano(p_target); l := jsonb_build_array(gd->>'tipo');
  else
    -- 071: il posto deve avere la forma giusta, il punto dell'edificio deve essere quello ricordato dal server
    if p_target !~ '^b:[^~#]+(~a[0-9]+)?$' then return json_build_object('ok', false, 'msg', 'Posto non valido'); end if;
    v_base := split_part(substr(p_target, 3), '~', 1);
    -- solo il punto che il server ha mostrato a te (Entra / Compra / Esplora): le coordinate del client non contano
    select pt.lat, pt.lon into la, lo from public.world_inf_punti pt where pt.user_id = me and pt.posto = p_target and pt.at > now() - interval '24 hours';
    if la is null or lo is null then return json_build_object('ok', false, 'riapri', true, 'msg', 'Riapri la scheda della casa e tocca di nuovo ⚔️ Entra'); end if;
    if public.w_canon(v_base, la, lo) <> v_base then return json_build_object('ok', false, 'msg', 'Riapri la scheda della casa e tocca di nuovo ⚔️ Entra'); end if;
    q := public.world_quote(v_base, la, lo);
    if not (q->>'status' = 'free' or coalesce((q->>'appart')::boolean, false)) then
      return json_build_object('ok', false, 'msg', 'Questa casa non è più abbandonata: qualcuno ci abita o l’ha comprata'); end if;
    v_atteso := public.w_inf_posto(me, v_base, q);
    if v_atteso is null then return json_build_object('ok', false, 'msg', 'Il condominio è pieno: non ci sono appartamenti abbandonati'); end if;
    if v_atteso <> p_target then
      return json_build_object('ok', false, 'msg', 'Questo appartamento non è più libero: riapri la scheda del palazzo', 'riapri', true); end if;
    if exists (select 1 from public.world_buildings b where b.building_id = substr(p_target, 3) and b.owner is not null) then
      return json_build_object('ok', false, 'msg', 'Questa casa è già stata comprata'); end if;
    s := public.w_inf_stato(p_target);
    if not (s->>'infestata')::boolean then
      return json_build_object('ok', true, 'liberata', true, 'msg', case when (s->>'liberata')::boolean then '✅ È già stata liberata' else '🏚️ Dentro non c’è nessuno' end); end if;
    l := s->'lista'; v_inc := case when s->>'sorpresa' = 'nidiata' then 'nido' else 'singolo' end;
    select json_build_object('tipo', t.k, 'nome', t.nome, 'ic', t.ic, 'rar', t.rar) into gd from public.w_zm_tipi() t where t.k = l->>0;
    -- le provviste di questo ciclo (appartamento metà, edificio intero secondo la grandezza)
    insert into public.world_infestazioni(posto, ciclo, provviste) values (p_target, (s->>'ciclo')::int, public.w_prov_scala(s->'provviste', public.w_inf_molt(q)))
      on conflict (posto) do update set provviste = excluded.provviste
      where public.world_infestazioni.liberata_at is null;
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
  if su.energia < 1 then return json_build_object('ok', false, 'energia', true, 'msg', format('Serve 1 energia: si ricarica da sola (1 ogni %s min)', public.w_en_ric(su.abil))); end if;
  update public.world_superstite set energia = energia - 1, energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = me;
  update public.world_wallet set caps = jsonb_set(caps, array['arena:' || day], to_jsonb(n + 1)) where user_id = me;
  g := public.w_grado(su.xp); liv := greatest(1, g + (c->'diff'->>p_diff)::int);
  insert into public.world_scontri(user_id, zid, tipo, modo, diff, livello, zlat, zlon, costo, stato, scade, seq, lista, inc)
    values (me, v_zid, l->>(sq - 1), 'guardiano', p_diff, liv, coalesce(la, 0), coalesce(lo, 0), '{"energia":1}', 'pronto', now() + interval '15 minutes', sq, l, v_inc) returning id into nid;
  return json_build_object('ok', true, 'id', nid, 'tipo', l->>(sq - 1), 'guardiano', gd, 'seq', sq, 'n', jsonb_array_length(l),
    'msg', case when v_inc = 'nido' then '🪺 Alla nidiata!' else '🧟 Allo scontro col guardiano!' end);
end $$;

-- =====================================================================
-- 🏚️ follow-up di revisione: liberazione solo se il posto è ancora disponibile (BUG-005)
-- =====================================================================
-- il posto 'b:<edificio>' / 'b:<palazzo>~a<n>' è ancora da liberare per p_user? (non comprato, il palazzo è libero o ha
-- appartamenti, il posto che il server dà a p_user è proprio questo). Il punto è quello dello scontro (fissato dal server).
create or replace function public.w_inf_disponibile(p_user uuid, p_posto text, p_lat double precision, p_lon double precision) returns boolean
  language plpgsql stable security definer set search_path to 'public' as $$
declare v_base text := split_part(substr(p_posto, 3), '~', 1); q json; la double precision := p_lat; lo double precision := p_lon;
begin
  if p_user is null or p_posto !~ '^b:[^~#]+(~a[0-9]+)?$' then return false; end if;
  if exists (select 1 from public.world_buildings b where b.building_id = substr(p_posto, 3) and b.owner is not null) then return false; end if;
  select pt.lat, pt.lon into la, lo from public.world_inf_punti pt where pt.user_id = p_user and pt.posto = p_posto;
  la := coalesce(la, p_lat); lo := coalesce(lo, p_lon);
  if la is null or lo is null then return false; end if;
  -- world_quote legge auth.uid(): qui è sempre chi ha combattuto (p_user)
  q := public.world_quote(v_base, la, lo);
  if not (q->>'status' = 'free' or coalesce((q->>'appart')::boolean, false)) then return false; end if;
  return coalesce(public.w_inf_posto(p_user, v_base, q) = p_posto, false);
end $$;

-- fine dello scontro (070) con il controllo qui sopra e una sola liberazione anche con due vincitori quasi insieme
create or replace function public.world_scontro_fine(p_id bigint, p_esito text, p_colpi integer, p_zvita integer default null) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); sc public.world_scontri; c jsonb := public.w_arena_cfg(); el numeric; serve int; tmin numeric; v boolean;
  xp int := 0; q int; got json; nuovo boolean := false; g0 int; s public.world_superstite; rar int; mt int := 0;
  h record; cu jsonb; pen text := ''; zv int; gm int := 0; pz int := 0; gq int; nid text := public.w_slot_id(public.w_next_slot(now())); cg int := 0;
  fk text; nn int; k jsonb := public.w_incontri_cfg(); b jsonb; bx int := 0; bq int := 0; bm int := 0; bg int := 0; bgot json; nxt text; zn jsonb; avanti json; rip json; lib text; lprov jsonb; nolib text; nlib int := 0;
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
      if left(lib, 2) = 'b:' then
        -- 071 (follow-up): si libera solo se alla vittoria il posto è ancora disponibile (non comprato, non abitato,
        -- ancora il tuo posto nel palazzo) e se nessun altro l'ha liberato un attimo prima. I premi dello scontro restano.
        if not public.w_inf_disponibile(me, lib, sc.zlat, sc.zlon) then
          nolib := 'Nel frattempo la casa non è più libera: niente liberazione (i premi dello scontro restano)'; lib := null;
        else
          update public.world_infestazioni set liberata_at = now(), liberata_da = me, prese_at = null, prese_da = null
            where posto = lib and liberata_at is null returning provviste into lprov;
          get diagnostics nlib = row_count;
          if nlib = 0 then
            insert into public.world_infestazioni(posto, ciclo, liberata_at, liberata_da, provviste)
              values (lib, 0, now(), me, public.w_sorpresa(lib, 0)->'provviste') on conflict (posto) do nothing returning provviste into lprov;
            get diagnostics nlib = row_count;
          end if;
          if nlib = 0 then nolib := 'Un altro superstite l’ha liberata un attimo prima di te: ha lui la precedenza (i premi dello scontro restano)'; lib := null; lprov := null;
          else insert into public.world_liberate(user_id, target, at) values (me, lib, now()) on conflict (user_id, target) do update set at = now(); end if;
        end if;
      else
        insert into public.world_liberate(user_id, target, at) values (me, lib, now()) on conflict (user_id, target) do update set at = now();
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
    'liberata', lib, 'provviste', lprov, 'liberata_no', nolib, 'gemme_max', (public.w_gioco_cfg()->>'max_giorno')::int, 'cuori', public.w_cuori(me),
    'seq', sc.seq, 'n', nn, 'inc', sc.inc, 'avanti', avanti, 'ripulito', rip);
end $$;


-- =====================================================================
-- 🎒 spedizioni (041): il messaggio "manca energia" usa il rapporto del server (w_en_cfg) e rimanda alla Bottega
-- =====================================================================
create or replace function public.world_sped_parti(p_kind text, p_nome text, p_lat double precision, p_lon double precision) RETURNS json
language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); s public.world_superstite; spid uuid; km numeric; c json; en int; mins int; h int; nid bigint; notte boolean;
  co json; cc int; ck int; w public.world_wallet; mz text;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_kind not in ('cibo','legno','carb','farmaco','misto','sponsor') then return json_build_object('ok', false, 'msg', 'Posto sconosciuto'); end if;
  if p_kind = 'sponsor' then
    select sp.id into spid from public.sponsors sp where sp.active and sp.lat is not null
      and public.w_km(p_lat, p_lon, sp.lat, sp.lon) < 0.06 order by public.w_km(p_lat, p_lon, sp.lat, sp.lon) limit 1;
    if spid is null then return json_build_object('ok', false, 'msg', 'Questa attività non è più sponsor: scegli un altro posto'); end if;
  end if;
  if p_lat is null or p_lon is null then return json_build_object('ok', false, 'msg', 'Posto senza posizione'); end if;
  s := public.w_sup(me);
  km := public.w_sped_km(me, p_lat, p_lon);
  if km is null then return json_build_object('ok', false, 'msg', 'Ti serve una casa nel mondo: le spedizioni partono da lì'); end if;
  km := greatest(0.2, km);
  if km > public.w_sup_raggio(s.xp, s.abil) then
    return json_build_object('ok', false, 'msg', format('È a %s km: il tuo raggio è %s km (sali di grado o usa 🧭 Esploratore)', km, public.w_sup_raggio(s.xp, s.abil)));
  end if;
  if (select count(*) from public.world_spedizioni where user_id = me and stato = 'via') >= 1 + public.w_eq(s.equip, 'radio') then
    return json_build_object('ok', false, 'msg', 'La squadra è già fuori: raccogli prima chi è tornato (📻 la Radio ne fa partire di più)');
  end if;
  if exists (select 1 from public.world_spedizioni where user_id = me and abs(lat - p_lat) < 0.0003 and abs(lon - p_lon) < 0.0004 and start_at > now() - interval '12 hours') then
    return json_build_object('ok', false, 'msg', 'Ci sei già stato: il posto si riempie di nuovo fra 12 ore');
  end if;
  h := extract(hour from now() at time zone 'Europe/Rome'); notte := h >= 20 or h < 7;
  c := public.w_sped_calc(km, s.abil, s.equip, notte);
  -- tempo e carburante dal mezzo (035): andata e ritorno + ricerca; più veloce = più ⛽
  mz := public.w_mz_eff(me, km * 2);
  en := public.w_mz_en(mz, (c->>'energia')::int); mins := 2 * public.w_viaggio_mz(km, mz) + (public.w_pvp_cfg()->>'sped_ricerca')::int;
  if s.energia < en then
    return json_build_object('ok', false, 'energia_poca', true, 'msg', format('Serve %s energia %s: ne hai %s (una carica ogni %s min, o 🥫 %s = 🔋 1 in 🛒 Bottega). Con un mezzo a motore non serve energia', en, public.w_mz_nome(mz), s.energia, public.w_en_ric(s.abil), (public.w_en_cfg()->>'cibo_per_energia')::int));
  end if;
  co := public.w_sped_costo(km); cc := (co->>'cibo')::int; ck := public.w_mz_carb(mz, km * 2);
  co := json_build_object('cibo', cc, 'carb', ck, 'mezzo', mz, 'cap', public.w_mz_cap(mz));
  w := public.w_wallet(me);
  if w.cibo < cc or w.carb < ck then
    return json_build_object('ok', false, 'msg', format('Per il viaggio servono 🥫 %s%s: vai di persona con la Lente (gratis) o prendi scorte', cc, case when ck > 0 then ' e ⛽ ' || ck else '' end));
  end if;
  update public.world_wallet set cibo = cibo - cc, carb = carb - ck where user_id = me;
  update public.world_superstite set energia = energia - en,
    energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = me;
  insert into public.world_spedizioni(user_id, kind, nome, lat, lon, km, end_at, rischio, energia, calc)
    values (me, p_kind, left(coalesce(nullif(trim(p_nome), ''), 'Posto senza nome'), 60), p_lat, p_lon, km, now() + make_interval(mins => mins), (c->>'rischio')::int, en, (c::jsonb || co::jsonb))
    returning world_spedizioni.id into nid;
  if spid is not null then
    update public.world_spedizioni set calc = calc || jsonb_build_object('sponsor', spid) where id = nid;
    insert into public.sponsor_events(sponsor_id, kind) values (spid, 'spedizione');
  end if;
  return json_build_object('ok', true, 'id', nid, 'min', mins, 'energia', en, 'cibo', cc, 'carb', ck, 'end_at', now() + make_interval(mins => mins),
    'mezzo', mz, 'cap', public.w_mz_cap(mz), 'msg', format('🎒 Partito %s! Torna fra %s min · 🥫 −%s%s%s · bottino ×%s', public.w_mz_nome(mz), mins, cc, case when ck > 0 then ' ⛽ −' || ck else '' end, case when en > 0 then ' 🔋 −' || en else '' end, replace(public.w_mz_cap(mz)::text, '.', ',')));
end $$;


-- =====================================================================
-- 🔒 funzioni interne delle infestazioni e del cambio: le usano solo le funzioni del server, mai l'app
--    (prima chiunque poteva chiedere a w_sorpresa / w_inf_stato cosa c'è dentro una casa senza esplorarla)
-- =====================================================================
do $r$ declare f text; begin
  foreach f in array array['public.w_sorpresa(text, integer)','public.w_inf_stato(text)','public.w_app_posto(uuid, text)',
      'public.w_inf_posto(uuid, text, json)','public.w_inf_molt(json)','public.w_prov_scala(jsonb, numeric)','public.w_inf_cfg()',
      'public.w_inf_disponibile(uuid, text, double precision, double precision)','public.w_en_cfg()'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    if exists (select 1 from pg_roles where rolname = 'service_role') then execute format('grant execute on function %s to service_role', f); end if;
  end loop;
end $r$;
-- il combattimento col guardiano è solo per chi ha l'account (la funzione rispondeva già "Accedi")
revoke all on function public.world_guardiano(text, text, double precision, double precision) from public, anon;
grant execute on function public.world_guardiano(text, text, double precision, double precision) to authenticated;

-- controllo: deve comparire "set-01 pronto"
select 'set-01 pronto' as controllo;
