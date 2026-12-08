-- =====================================================================
-- ZombieSafeHouse · MIGRAZIONE 074 — SET-02b: 🧑‍🤝‍🧑 specializzazioni, salute, cure, letti (punto 18.2–18.3, 18.10)
-- Regole in un posto solo: w_squadra_cfg() (le chiavi vecchie restano per le funzioni di prima).
--   • 🛡️ Difensore: 5 × salute/100 alla difesa della casa dove dorme (cumulabile, mai altrove);
--     ⚔️ Combattente: 5 × salute/100 in attacco (solo lui parte con gli attacchi);
--     🎒 Esploratore: niente attacco/difesa; quanti se ne possono avere = livello dell'abilità Esploratore.
--     La specializzazione si sceglie una volta sola (reclutamento, o gratis per i compagni di prima).
--   • ❤️ salute 1–100% (numeric, si arrotonda una volta sola alla fine); ferite: 10% dei coinvolti (almeno 1),
--     −10/−17/−25 secondo la gravità (stessa tabella dell'integrità delle case, w_pvp_cfg.integ); mai sotto l'1%.
--   • 🩹 Cura istantanea: 🥫 1 a punto di salute (world_squadra_cura), mai durante una missione.
--   • 🥫 3 al giorno a compagno; chi resta 3 giorni senza mangiare se ne va (tutti quelli arrivati a 3).
--   • 🛏️ 4 letti per casa; reclutamento con scelta di casa e specializzazione (world_squadra_recluta), solo se c'è
--     un letto; casa persa (venduta, conquistata, tolta): prima chi è fuori in missione, poi chi era in casa,
--     nei letti liberi delle altre case; chi resta senza letto è perso (chi è fuori lo è solo al ritorno, se
--     nel frattempo non si è liberato un letto).
--   • Ogni compagno tolto per sempre è copiato in world_compagni_persi (dati completi) prima di sparire.
-- Si può eseguire più volte.
-- =====================================================================

-- 0) prima di cambiare le regole: i pasti dei giorni passati si pagano con le regole vecchie (niente consumo nuovo
--    retroattivo) e si fa una copia di tutti i compagni come sono adesso.
do $$ begin
  if not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'world_compagni' and column_name = 'spec') then
    perform public.w_squadra_tick();
  end if;
end $$;
create table if not exists public.world_compagni_bak_074 as select c.*, now() as copiato_at from public.world_compagni c;
alter table public.world_compagni_bak_074 enable row level security;

-- 1) dati nuovi
alter table public.world_compagni add column if not exists spec text;
alter table public.world_compagni add column if not exists salute numeric(6,3) not null default 100;
alter table public.world_compagni add column if not exists sfollato boolean not null default false;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'world_compagni_spec_ok') then
    alter table public.world_compagni add constraint world_compagni_spec_ok check (spec is null or spec in ('difensore','combattente','esploratore'));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'world_compagni_salute_ok') then
    alter table public.world_compagni add constraint world_compagni_salute_ok check (salute >= 0 and salute <= 100);
  end if;
end $$;
-- chi era ferito (fermo 24 ore) diventa ferito "normale": salute 83% e subito disponibile
update public.world_compagni set salute = 83, ferito_fino = null where ferito_fino is not null and ferito_fino > now() and salute = 100;
update public.world_compagni set ferito_fino = null where ferito_fino is not null;

alter table public.world_squadra add column if not exists persi jsonb not null default '[]'::jsonb;

-- superstiti salvati in attesa di una scelta (non è una lista d'attesa: si crea solo se c'è un letto e scade)
create table if not exists public.world_reclute (
  id bigserial primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  nome text not null,
  creato_at timestamptz not null default now(),
  scade_at timestamptz not null
);
create index if not exists world_reclute_user on public.world_reclute(user_id);
alter table public.world_reclute enable row level security;

-- compagni tolti per sempre (fame, senza letto, scelta del giocatore): copia completa
create table if not exists public.world_compagni_persi (
  id bigserial primary key,
  compagno_id bigint not null,
  user_id uuid not null,
  motivo text not null,
  dati jsonb not null,
  at timestamptz not null default now()
);
create index if not exists world_compagni_persi_user on public.world_compagni_persi(user_id);
alter table public.world_compagni_persi enable row level security;

-- 2) regole
create or replace function public.w_squadra_cfg() returns jsonb language sql immutable as $$
  select jsonb_build_object(
    'letti', 4,                       -- posti per casa o appartamento
    'forza_difensore', 5, 'forza_combattente', 5,
    'salute_max', 100, 'salute_min', 1, -- 1% = soglia provvisoria per i danni non letali
    'ferita_pct', 0.10, 'ferita_min', 1,
    'danni', jsonb_build_array(0, 10, 17, 25),  -- lieve, normale, grave (come w_pvp_cfg.integ)
    'cura_cibo', 1,                   -- 🥫 per punto di salute
    'cibo_giorno', 3, 'fame_via', 3, 'giorni_max', 7,
    'esploratori_livello', 1,         -- Esploratori per livello dell'abilità Esploratore
    'esploratore_salute_partenza', 100,
    'recluta_ore', 24,                -- quanto resta in attesa un superstite salvato
    'cibo_viaggio', 1, 'porta_min', 30,
    'migrazione_salute_feriti', 83,   -- 074: chi era ferito prima diventa 83%
    -- chiavi di prima (065), lette solo dalle vecchie app
    'forza_base', 5, 'forza_gradi', 0, 'ferita_ore', 0); $$;

create or replace function public.w_comp_val(p_salute numeric, p_forza numeric) returns numeric language sql immutable as $$
  select p_forza * greatest(0, least(100, coalesce(p_salute, 0))) / 100.0; $$;

-- compatibilità: la forza "piena" di un compagno (non cresce più col grado)
create or replace function public.w_comp_forza(p_user uuid) returns integer language sql stable as $$
  select (public.w_squadra_cfg()->>'forza_difensore')::int; $$;

create or replace function public.w_esploratori_max(p_user uuid) returns integer language sql stable security definer set search_path to 'public' as $$
  select public.w_ab_liv(coalesce((select abil from public.world_superstite where user_id = p_user), '{}'::jsonb), 'esploratore')
       * (public.w_squadra_cfg()->>'esploratori_livello')::int; $$;

-- case dove un compagno può ancora dormire: anche una casa comprata crollata resta tua finché non passa ad altri
create or replace function public.w_case_possedute(p_user uuid) returns table(bid text) language sql stable security definer set search_path to 'public' as $$
  select h.building_id from public.world_homes h where h.user_id = p_user and h.status in ('home','pending')
  union
  select b.building_id from public.world_buildings b where b.owner = p_user; $$;

-- difesa dei compagni che dormono in una casa: solo Difensori, in proporzione alla salute (dentro w_casa_extra)
create or replace function public.w_squadra_pts(p_bid text) returns integer
  language sql stable security definer set search_path to 'public' as $$
  select round(coalesce(sum(public.w_comp_val(c.salute, (public.w_squadra_cfg()->>'forza_difensore')::numeric)), 0))::int
  from public.world_compagni c
  where c.bid = p_bid and c.spec = 'difensore' and c.attacco_id is null
    and exists (select 1 from public.w_case_letti(c.user_id) l where l.bid = c.bid); $$;

-- un compagno se ne va per sempre: copia completa e poi si toglie
create or replace function public.w_comp_perdi(p_id bigint, p_motivo text) returns void
  language plpgsql security definer set search_path to 'public' as $$
declare c public.world_compagni;
begin
  delete from public.world_compagni where id = p_id returning * into c;
  if c.id is null then return; end if;
  insert into public.world_compagni_persi(compagno_id, user_id, motivo, dati) values (c.id, c.user_id, p_motivo, to_jsonb(c));
  update public.world_squadra set persi = persi || jsonb_build_array(jsonb_build_object('nome', c.nome, 'motivo', p_motivo, 'spec', c.spec))
   where user_id = c.user_id;
end $$;

-- il primo letto libero (casa vera prima, poi in ordine di id)
create or replace function public.w_letto_libero(p_user uuid) returns text
  language sql stable security definer set search_path to 'public' as $$
  select l.bid from public.w_case_letti(p_user) l
   where (select count(*) from public.world_compagni x where x.user_id = p_user and x.bid = l.bid) < (public.w_squadra_cfg()->>'letti')::int
   order by l.vera desc, l.bid limit 1; $$;

-- 🛏️ letti: rientri, case perse, chi è fuori senza letto. Ordine (deterministico):
--   1) chi è fuori in missione (attacco) e ha perso il letto, 2) chi era nella casa persa;
--   a parità: salute più alta, poi il compagno più vecchio (id). Letti: casa vera, poi in ordine di id della casa.
create or replace function public.w_squadra_letti(p_user uuid) returns void
  language plpgsql security definer set search_path to 'public' as $$
declare r record; lb text;
begin
  if p_user is null then return; end if;
  insert into public.world_squadra(user_id) values (p_user) on conflict do nothing;
  perform 1 from public.world_squadra where user_id = p_user for update;
  -- chi era partito con un attacco già finito torna
  update public.world_compagni c set attacco_id = null where c.user_id = p_user and c.attacco_id is not null
    and not exists (select 1 from public.world_attacchi a where a.id = c.attacco_id and a.stato = 'viaggio');
  for r in select c.id, c.attacco_id from public.world_compagni c
            where c.user_id = p_user
              and ((c.bid is not null and not exists (select 1 from public.w_case_possedute(p_user) p where p.bid = c.bid))
                   or (c.bid is null and c.sfollato))
            order by (c.attacco_id is not null) desc, c.salute desc, c.id loop
    lb := public.w_letto_libero(p_user);
    if lb is not null then
      update public.world_compagni set bid = lb, sfollato = false where id = r.id;
    elsif r.attacco_id is not null then
      update public.world_compagni set bid = null, sfollato = true where id = r.id;   -- il letto si cerca al ritorno
    else
      perform public.w_comp_perdi(r.id, 'senza_letto');
    end if;
  end loop;
  -- compagni di prima del 074 rimasti senza letto: prendono un letto libero se c'è (poi si sceglie chi tenere)
  for r in select id from public.world_compagni where user_id = p_user and bid is null and not sfollato order by salute desc, id loop
    lb := public.w_letto_libero(p_user);
    exit when lb is null;
    update public.world_compagni set bid = lb where id = r.id;
  end loop;
end $$;

-- pasti, abbandoni, letti, superstiti salvati scaduti
create or replace function public.w_squadra_sistema(p_user uuid) returns jsonb
  language plpgsql security definer set search_path to 'public' as $$
declare k jsonb := public.w_squadra_cfg(); s public.world_squadra; giorni int; i int; n int; cb int; mangiano int; r record; cg int := (k->>'cibo_giorno')::int;
begin
  if p_user is null then return '{}'::jsonb; end if;
  insert into public.world_squadra(user_id) values (p_user) on conflict do nothing;
  select * into s from public.world_squadra where user_id = p_user for update;
  -- 🥫 un pasto per ogni giorno passato (al massimo giorni_max di fila; ogni notte gira anche zsh-squadra)
  giorni := least((k->>'giorni_max')::int, current_date - s.pasto);
  for i in 1 .. giorni loop
    select count(*) into n from public.world_compagni where user_id = p_user;
    exit when n = 0;
    cb := coalesce((select w.cibo from public.world_wallet w where w.user_id = p_user), 0);
    mangiano := least(n, greatest(cb, 0) / cg);
    if mangiano > 0 then update public.world_wallet set cibo = cibo - mangiano * cg where user_id = p_user; end if;
    update public.world_compagni c set fame = case when t.rn <= mangiano then 0 else c.fame + 1 end
      from (select id, row_number() over (order by fame desc, id) as rn from public.world_compagni where user_id = p_user) t where c.id = t.id;
    for r in select id from public.world_compagni where user_id = p_user and fame >= (k->>'fame_via')::int order by id loop
      perform public.w_comp_perdi(r.id, 'fame');
    end loop;
  end loop;
  if giorni > 0 then update public.world_squadra set pasto = current_date where user_id = p_user; end if;
  delete from public.world_reclute where user_id = p_user and scade_at < now();
  perform public.w_squadra_letti(p_user);
  return '{}'::jsonb;
end $$;

-- 🚑 un superstite salvato: se c'è almeno un letto libero aspetta la tua scelta (casa e specializzazione)
create or replace function public.w_compagno_nuovo(p_user uuid) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare nomi text[] := array['Marta','Gino','Lia','Tonio','Sara','Bruno','Ada','Ettore','Nina','Rocco','Elsa','Dario','Vera','Pietro','Iris','Ugo',
  'Greta','Aldo','Livia','Franco','Teo','Rita','Carlo','Zoe','Mirko','Agata','Nello','Bice','Oscar','Luce']; nm text; nid bigint;
begin
  perform public.w_squadra_sistema(p_user);
  nm := nomi[1 + floor(random() * array_length(nomi, 1))::int];
  if public.w_letto_libero(p_user) is null then
    return json_build_object('ok', true, 'nome', nm, 'letto', false, 'reclutabile', false);
  end if;
  insert into public.world_reclute(user_id, nome, scade_at) values (p_user, nm, now() + make_interval(hours => (public.w_squadra_cfg()->>'recluta_ore')::int))
    returning id into nid;
  return json_build_object('ok', true, 'nome', nm, 'letto', true, 'reclutabile', true, 'offerta', nid);
end $$;

-- ✅ recluta un superstite salvato: casa e specializzazione definitive
create or replace function public.world_squadra_recluta(p_offerta bigint, p_bid text, p_spec text) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); k jsonb := public.w_squadra_cfg(); o public.world_reclute; b text := p_bid; nid bigint;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_squadra_sistema(me);
  select * into o from public.world_reclute where id = p_offerta and user_id = me for update;
  if o.id is null or o.scade_at < now() then return json_build_object('ok', false, 'msg', 'Questo superstite non aspetta più'); end if;
  if p_spec is null or p_spec not in ('difensore','combattente','esploratore') then return json_build_object('ok', false, 'msg', 'Scegli una specializzazione'); end if;
  if p_spec = 'esploratore' and (select count(*) from public.world_compagni where user_id = me and spec = 'esploratore') >= public.w_esploratori_max(me) then
    return json_build_object('ok', false, 'msg', 'Hai già tutti gli Esploratori che puoi avere: uno per ogni livello dell’abilità Esploratore', 'esploratori_pieni', true);
  end if;
  if b is null or b = '' then b := public.w_letto_libero(me); end if;
  if b is null then return json_build_object('ok', false, 'msg', 'Nessun letto libero: 4 per casa', 'letti_pieni', true); end if;
  if not exists (select 1 from public.w_case_letti(me) l where l.bid = b) then return json_build_object('ok', false, 'msg', 'Non è una tua casa'); end if;
  if (select count(*) from public.world_compagni where user_id = me and bid = b) >= (k->>'letti')::int then
    return json_build_object('ok', false, 'msg', 'Niente letti liberi in quella casa (4 per casa)', 'letti_pieni', true);
  end if;
  insert into public.world_compagni(user_id, nome, bid, spec, salute) values (me, o.nome, b, p_spec, (k->>'salute_max')::numeric) returning id into nid;
  delete from public.world_reclute where id = o.id;
  return json_build_object('ok', true, 'id', nid, 'nome', o.nome, 'spec', p_spec, 'bid', b, 'msg', '🧑‍🤝‍🧑 ' || o.nome || ' entra nella tua squadra');
end $$;

create or replace function public.world_squadra_rifiuta(p_offerta bigint) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid();
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  delete from public.world_reclute where id = p_offerta and user_id = me;
  return json_build_object('ok', true);
end $$;

-- 🎖️ specializzazione dei compagni di prima: gratis, una volta sola
create or replace function public.world_squadra_specializza(p_id bigint, p_spec text) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); c public.world_compagni;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_squadra_sistema(me);
  select * into c from public.world_compagni where id = p_id and user_id = me for update;
  if c.id is null then return json_build_object('ok', false, 'msg', 'Compagno non trovato'); end if;
  if c.spec is not null then return json_build_object('ok', false, 'msg', 'La specializzazione è già scelta e non si cambia'); end if;
  if p_spec is null or p_spec not in ('difensore','combattente','esploratore') then return json_build_object('ok', false, 'msg', 'Scegli una specializzazione'); end if;
  if p_spec = 'esploratore' and (select count(*) from public.world_compagni where user_id = me and spec = 'esploratore') >= public.w_esploratori_max(me) then
    return json_build_object('ok', false, 'msg', 'Hai già tutti gli Esploratori che puoi avere: uno per ogni livello dell’abilità Esploratore', 'esploratori_pieni', true);
  end if;
  update public.world_compagni set spec = p_spec where id = p_id;
  return json_build_object('ok', true, 'spec', p_spec);
end $$;

-- 🛏️ troppi compagni per i letti (solo chi li aveva prima del 074): il giocatore sceglie chi tenere
create or replace function public.world_squadra_tieni(p_tieni bigint[]) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); k jsonb := public.w_squadra_cfg(); cap int; n int; serve int; r record; persi text[] := '{}';
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_squadra_sistema(me);
  if not exists (select 1 from public.world_compagni where user_id = me and bid is null and not sfollato) then
    return json_build_object('ok', false, 'msg', 'Tutti i compagni hanno già un letto');
  end if;
  select count(*) * (k->>'letti')::int into cap from public.w_case_letti(me);
  select count(*) into n from public.world_compagni where user_id = me;
  serve := least(n, cap);
  if p_tieni is null or (select count(distinct x) from unnest(p_tieni) x) <> serve
     or exists (select 1 from unnest(p_tieni) x where not exists (select 1 from public.world_compagni c where c.id = x and c.user_id = me)) then
    return json_build_object('ok', false, 'msg', 'Scegli esattamente ' || serve || ' compagni da tenere', 'serve', serve);
  end if;
  if exists (select 1 from public.world_compagni c where c.user_id = me and c.attacco_id is not null and not (c.id = any(p_tieni))) then
    return json_build_object('ok', false, 'msg', 'Chi è fuori in missione resta per forza: sceglilo tra quelli da tenere');
  end if;
  for r in select id, nome from public.world_compagni where user_id = me and not (id = any(p_tieni)) order by id loop
    perform public.w_comp_perdi(r.id, 'scelta');
    persi := persi || r.nome;
  end loop;
  perform public.w_squadra_letti(me);
  return json_build_object('ok', true, 'persi', to_jsonb(persi), 'msg', '🛏️ Ora ogni compagno ha un letto');
end $$;

-- 🩹 cura istantanea: 🥫 1 a punto di salute (tutto, o i punti chiesti)
create or replace function public.world_squadra_cura(p_id bigint, p_punti integer default null) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); k jsonb := public.w_squadra_cfg(); c public.world_compagni; manca int; punti int; costo int; resta int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_squadra_sistema(me);
  select * into c from public.world_compagni where id = p_id and user_id = me for update;
  if c.id is null then return json_build_object('ok', false, 'msg', 'Compagno non trovato'); end if;
  if c.attacco_id is not null or c.sfollato then return json_build_object('ok', false, 'msg', 'È fuori in missione: lo curi quando torna'); end if;
  manca := ceil((k->>'salute_max')::numeric - c.salute)::int;
  if manca <= 0 then return json_build_object('ok', false, 'msg', 'È già in piena salute'); end if;
  punti := least(manca, coalesce(p_punti, manca));
  if punti <= 0 then return json_build_object('ok', false, 'msg', 'Niente da curare'); end if;
  costo := punti * (k->>'cura_cibo')::int;
  update public.world_wallet set cibo = cibo - costo where user_id = me and cibo >= costo returning cibo into resta;
  if resta is null then
    return json_build_object('ok', false, 'msg', 'Serve 🥫 ' || costo || ' (1 a punto di salute)', 'cibo_poco', true, 'costo', costo);
  end if;
  update public.world_compagni set salute = least((k->>'salute_max')::numeric, salute + punti) where id = p_id returning * into c;
  return json_build_object('ok', true, 'salute', c.salute, 'costo', costo, 'cibo', resta, 'msg', '🩹 ' || c.nome || ' è al ' || round(c.salute) || '%');
end $$;

-- 🛏️ sposta un compagno in un'altra tua casa (anche ferito; mai se è fuori)
create or replace function public.world_squadra_sposta(p_id bigint, p_bid text) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); k jsonb := public.w_squadra_cfg(); c public.world_compagni;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_squadra_sistema(me);
  select * into c from public.world_compagni where id = p_id and user_id = me for update;
  if c.id is null then return json_build_object('ok', false, 'msg', 'Compagno non trovato'); end if;
  if c.attacco_id is not null or c.sfollato then return json_build_object('ok', false, 'msg', 'È fuori in missione'); end if;
  if c.bid is not distinct from p_bid then return json_build_object('ok', false, 'msg', 'Dorme già lì'); end if;
  if not exists (select 1 from public.w_case_letti(me) l where l.bid = p_bid) then return json_build_object('ok', false, 'msg', 'Non è una tua casa'); end if;
  if (select count(*) from public.world_compagni where user_id = me and bid = p_bid) >= (k->>'letti')::int then
    return json_build_object('ok', false, 'msg', 'Niente letti liberi in quella casa (4 per casa)'); end if;
  update public.world_compagni set bid = p_bid where id = p_id;
  return json_build_object('ok', true, 'msg', '🛏️ Spostato');
end $$;

-- ⚔️ in partenza: solo i Combattenti scelti salgono sull'attacco (🥫 1 a testa), forza 5 × salute
create or replace function public.w_tr_att_squadra() returns trigger
  language plpgsql security definer set search_path to 'public' as $$
declare k jsonb := public.w_squadra_cfg(); s public.world_squadra; vuoi int; cb int; presi int; f numeric;
begin
  if new.kind <> 'pvp' or new.attaccante is null or new.stato <> 'viaggio' then return new; end if;
  select * into s from public.world_squadra where user_id = new.attaccante;
  if s.user_id is null or s.porta <= 0 or s.porta_at is null or s.porta_at < now() - make_interval(mins => (k->>'porta_min')::int) then return new; end if;
  perform public.w_squadra_sistema(new.attaccante);
  cb := coalesce((select w.cibo from public.world_wallet w where w.user_id = new.attaccante), 0);
  vuoi := least(s.porta, cb / (k->>'cibo_viaggio')::int);
  with scelti as (select id from public.world_compagni where user_id = new.attaccante and spec = 'combattente' and bid is not null
                    and attacco_id is null and not sfollato order by salute desc, id limit greatest(vuoi, 0))
  update public.world_compagni c set attacco_id = new.id from scelti where c.id = scelti.id;
  get diagnostics presi = row_count;
  if presi > 0 then
    update public.world_wallet set cibo = cibo - presi * (k->>'cibo_viaggio')::int where user_id = new.attaccante;
    select coalesce(sum(public.w_comp_val(salute, (k->>'forza_combattente')::numeric)), 0) into f from public.world_compagni where attacco_id = new.id;
    new.forza := new.forza + round(f, 2);
  end if;
  update public.world_squadra set porta = 0, porta_at = null where user_id = new.attaccante;
  return new;
end $$;

-- 🩸 ferite: il 10% (almeno 1) dei coinvolti perde 10/17/25 punti di salute (mai sotto l'1%)
--    attacco: i Combattenti partiti con quell'attacco; casa: i Difensori che ci dormono e sono a casa.
create or replace function public.w_squadra_feriti(p_user uuid, p_bid text, p_attacco bigint, p_grav integer) returns integer
  language plpgsql security definer set search_path to 'public' as $$
declare k jsonb := public.w_squadra_cfg(); n int; f int; d numeric;
begin
  select count(*) into n from public.world_compagni where user_id = p_user
    and ((p_attacco is not null and attacco_id = p_attacco) or (p_attacco is null and bid = p_bid and spec = 'difensore' and attacco_id is null));
  if n = 0 then return 0; end if;
  f := least(n, greatest((k->>'ferita_min')::int, ceil(n * (k->>'ferita_pct')::numeric)::int));
  d := (k->'danni'->>least(3, greatest(1, coalesce(p_grav, 2))))::numeric;
  update public.world_compagni set salute = greatest((k->>'salute_min')::numeric, salute - d)
   where id in (select id from public.world_compagni where user_id = p_user
                  and ((p_attacco is not null and attacco_id = p_attacco) or (p_attacco is null and bid = p_bid and spec = 'difensore' and attacco_id is null))
                order by random() limit f);
  return f;
end $$;
drop function if exists public.w_squadra_feriti(uuid, text, bigint);

-- ⚔️ a fine attacco: chi perde ha dei feriti (gravità dal rapporto delle forze). Prima di world_attacchi_integ
--    (trigger BEFORE, in ordine di nome: "feriti" < "integ"), così i Difensori di una casa conquistata sono feriti
--    nella casa dove si sono difesi, poi si ricollocano.
create or replace function public.w_tr_att_feriti() returns trigger
  language plpgsql security definer set search_path to 'public' as $$
declare e int; r numeric; g int;
begin
  if old.stato <> 'viaggio' or new.stato <> 'risolto' then return new; end if;
  e := coalesce((new.esito->>'esito')::int, 0);
  if e <= 0 and new.attaccante is not null then
    r := nullif((new.esito->>'r')::numeric, 0);
    g := case when r is null then 1 else least(3, greatest(1, public.w_esito(round(1 / r, 3)))) end;
    perform public.w_squadra_feriti(new.attaccante, null, new.id, g);
  elsif e > 0 then perform public.w_squadra_feriti(new.vittima, new.bid, null, least(3, e)); end if;
  return new;
end $$;
drop trigger if exists world_attacchi_feriti on public.world_attacchi;
create trigger world_attacchi_feriti before update of stato on public.world_attacchi for each row execute function public.w_tr_att_feriti();

-- ⚔️ a fine attacco i compagni partiti tornano
create or replace function public.w_tr_att_fine() returns trigger
  language plpgsql security definer set search_path to 'public' as $$
begin
  if old.stato <> 'viaggio' or new.stato = 'viaggio' then return new; end if;
  update public.world_compagni set attacco_id = null where attacco_id = new.id;
  return new;
end $$;

-- 🧟 l'orda sfonda una casa: feriti tra i Difensori che ci dormono (gravità = esito della casa)
create or replace function public.w_tr_orda_feriti() returns trigger
  language plpgsql security definer set search_path to 'public' as $$
declare x jsonb;
begin
  if jsonb_typeof(new.case_cadute) = 'array' then
    for x in select * from jsonb_array_elements(new.case_cadute) loop
      if coalesce((x->>'esito')::int, 1) > 0 and x ? 'bid' then
        perform public.w_squadra_feriti(new.user_id, x->>'bid', null, least(3, greatest(1, coalesce((x->>'esito')::int, 1))));
      end if;
    end loop;
  end if;
  return new;
end $$;

-- 🏚️ una casa comprata cambia padrone (venduta, conquistata, liberata) o sparisce: i suoi compagni si ricollocano subito
create or replace function public.w_tr_letti_casa() returns trigger
  language plpgsql security definer set search_path to 'public' as $$
begin
  if tg_op = 'UPDATE' and new.owner is not distinct from old.owner then return null; end if;
  if old.owner is not null and exists (select 1 from public.world_compagni c where c.user_id = old.owner) then
    perform public.w_squadra_letti(old.owner);
  end if;
  return null;
end $$;
drop trigger if exists world_buildings_letti on public.world_buildings;
create trigger world_buildings_letti after update of owner or delete on public.world_buildings for each row execute function public.w_tr_letti_casa();

-- quanti Combattenti portare nel prossimo attacco (vale 30 minuti)
create or replace function public.world_squadra_porta(p_n integer) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); liberi int; n int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_squadra_sistema(me);
  select count(*) into liberi from public.world_compagni where user_id = me and spec = 'combattente' and bid is not null and attacco_id is null and not sfollato;
  n := least(greatest(coalesce(p_n, 0), 0), liberi);
  insert into public.world_squadra(user_id, porta, porta_at) values (me, n, now())
    on conflict (user_id) do update set porta = excluded.porta, porta_at = excluded.porta_at;
  return json_build_object('ok', true, 'porta', n, 'liberi', liberi, 'forza', public.w_comp_forza(me));
end $$;

-- 📋 la scheda Squadra
create or replace function public.world_squadra_info() returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); k jsonb := public.w_squadra_cfg(); s public.world_squadra; cap int; emax int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_squadra_sistema(me);
  select * into s from public.world_squadra where user_id = me;
  update public.world_squadra set via = '{}', persi = '[]'::jsonb where user_id = me and (cardinality(via) > 0 or jsonb_array_length(persi) > 0);
  select count(*) * (k->>'letti')::int into cap from public.w_case_letti(me);
  emax := public.w_esploratori_max(me);
  return json_build_object('ok', true, 'v', 2, 'forza', (k->>'forza_difensore')::int,
    'grado', public.w_grado(coalesce((select xp from public.world_superstite where user_id = me), 0)),
    'cibo', coalesce((select w.cibo from public.world_wallet w where w.user_id = me), 0), 'cfg', k,
    'andati', to_jsonb(coalesce(s.via, '{}')), 'persi', coalesce(s.persi, '[]'::jsonb),
    'porta', case when s.porta_at > now() - make_interval(mins => (k->>'porta_min')::int) then s.porta else 0 end,
    'capienza', cap,
    'occupati', (select count(*) from public.world_compagni c where c.user_id = me and c.bid is not null),
    'senza_letto', (select count(*) from public.world_compagni c where c.user_id = me and c.bid is null and not c.sfollato),
    'esploratori', json_build_object('n', (select count(*) from public.world_compagni c where c.user_id = me and c.spec = 'esploratore'), 'max', emax),
    'reclute', coalesce((select json_agg(json_build_object('id', r.id, 'nome', r.nome, 'scade_at', r.scade_at) order by r.id)
        from public.world_reclute r where r.user_id = me and r.scade_at > now()), '[]'::json),
    'compagni', coalesce((select json_agg(json_build_object('id', c.id, 'nome', c.nome, 'bid', c.bid, 'fame', c.fame, 'spec', c.spec,
        'salute', round(c.salute, 1), 'in_attacco', c.attacco_id is not null, 'sfollato', c.sfollato,
        'cura', ceil((k->>'salute_max')::numeric - c.salute)::int * (k->>'cura_cibo')::int,
        'forza', case c.spec when 'difensore' then round(public.w_comp_val(c.salute, (k->>'forza_difensore')::numeric), 2)
                             when 'combattente' then round(public.w_comp_val(c.salute, (k->>'forza_combattente')::numeric), 2) else 0 end,
        'ferito_fino', null) order by c.id) from public.world_compagni c where c.user_id = me), '[]'::json),
    'case', coalesce((select json_agg(json_build_object('bid', l.bid, 'vera', l.vera, 'letti', (k->>'letti')::int,
        'dormono', (select count(*) from public.world_compagni c where c.user_id = me and c.bid = l.bid),
        'difesa', public.w_squadra_pts(l.bid)) order by l.vera desc, l.bid) from public.w_case_letti(me) l), '[]'::json));
end $$;

-- 🥫 pasto di ogni notte anche per chi non apre l'app
create or replace function public.w_squadra_tick() returns void
  language plpgsql security definer set search_path to 'public' as $$
declare u uuid;
begin
  for u in select distinct user_id from public.world_compagni union select distinct user_id from public.world_reclute loop
    perform public.w_squadra_sistema(u);
  end loop;
end $$;

-- permessi: le funzioni interne non si chiamano dall'app
revoke all on function public.w_squadra_cfg() from public, anon, authenticated;
revoke all on function public.w_comp_val(numeric, numeric) from public, anon, authenticated;
revoke all on function public.w_comp_forza(uuid) from public, anon, authenticated;
revoke all on function public.w_esploratori_max(uuid) from public, anon, authenticated;
revoke all on function public.w_case_possedute(uuid) from public, anon, authenticated;
revoke all on function public.w_squadra_pts(text) from public, anon, authenticated;
revoke all on function public.w_comp_perdi(bigint, text) from public, anon, authenticated;
revoke all on function public.w_letto_libero(uuid) from public, anon, authenticated;
revoke all on function public.w_squadra_letti(uuid) from public, anon, authenticated;
revoke all on function public.w_squadra_sistema(uuid) from public, anon, authenticated;
revoke all on function public.w_compagno_nuovo(uuid) from public, anon, authenticated;
revoke all on function public.w_squadra_feriti(uuid, text, bigint, integer) from public, anon, authenticated;
revoke all on function public.w_squadra_tick() from public, anon, authenticated;
revoke all on function public.w_tr_letti_casa() from public, anon, authenticated;
revoke all on function public.w_tr_att_feriti() from public, anon, authenticated;
revoke all on function public.w_case_letti(uuid) from public, anon, authenticated;
do $$ declare f text; begin
  foreach f in array array['w_squadra_cfg()','w_comp_val(numeric, numeric)','w_comp_forza(uuid)','w_esploratori_max(uuid)','w_case_possedute(uuid)',
    'w_squadra_pts(text)','w_comp_perdi(bigint, text)','w_letto_libero(uuid)','w_squadra_letti(uuid)','w_squadra_sistema(uuid)','w_compagno_nuovo(uuid)',
    'w_squadra_feriti(uuid, text, bigint, integer)','w_squadra_tick()','w_case_letti(uuid)'] loop
    execute 'grant execute on function public.' || f || ' to service_role';
  end loop;
end $$;
do $$ declare f text; begin
  foreach f in array array['world_squadra_info()','world_squadra_porta(integer)','world_squadra_sposta(bigint, text)',
    'world_squadra_recluta(bigint, text, text)','world_squadra_rifiuta(bigint)','world_squadra_specializza(bigint, text)',
    'world_squadra_tieni(bigint[])','world_squadra_cura(bigint, integer)'] loop
    execute 'revoke all on function public.' || f || ' from public, anon';
    execute 'grant execute on function public.' || f || ' to authenticated';
  end loop;
end $$;

-- 3) dopo il cambio: letti messi in ordine per tutti (nessun compagno cancellato qui: chi ha troppi compagni sceglie nell'app)
do $$ declare u uuid; begin
  -- chi a casa dorme in una casa che non è più tua resta "senza letto" (come prima), non viene perso
  update public.world_compagni c set bid = null where c.bid is not null and c.attacco_id is null
    and not exists (select 1 from public.w_case_possedute(c.user_id) p where p.bid = c.bid);
  for u in select distinct user_id from public.world_compagni loop
    perform public.w_squadra_letti(u);
  end loop;
end $$;

-- controllo: deve comparire "squadra specializzata pronta"
select 'squadra specializzata pronta' as controllo;
