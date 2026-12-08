-- =====================================================================
-- ZombieSafeHouse · RITORNO INDIETRO dalla migrazione 074 (SET-02b, squadra)
-- Solo se si decide di annullare la SET-02b (dopo il Revert della PR). Non cancella dati.
-- Rimette le regole della 065: forza 2 + 1 ogni 5 gradi per tutti i compagni, 🥫 1 al giorno, feriti fermi 24 ore,
-- un compagno salvato entra subito nella squadra, scheda e attacco come prima.
-- Limiti:
--   • i compagni persi nel frattempo (fame, senza letto, scelta) NON tornano da soli: sono in world_compagni_persi
--     (colonna dati, riga completa) e si possono reinserire a mano;
--   • la salute resta nella colonna salute ma le funzioni di prima non la usano (tutti tornano a piena forza);
--   • le specializzazioni restano nella colonna spec, ignorate; i superstiti salvati in attesa (world_reclute) restano
--     in tabella senza effetto;
--   • restano le tabelle world_compagni_bak_074 (copia fatta dalla 074) e world_compagni_persi.
-- Eseguire in un foglio nuovo dell'SQL Editor. In fondo deve comparire "ritorno 074 fatto".
-- =====================================================================

drop trigger if exists world_buildings_letti on public.world_buildings;
drop function if exists public.w_tr_letti_casa();
drop trigger if exists world_attacchi_feriti on public.world_attacchi;
drop function if exists public.w_tr_att_feriti();
drop function if exists public.world_squadra_recluta(bigint, text, text);
drop function if exists public.world_squadra_rifiuta(bigint);
drop function if exists public.world_squadra_specializza(bigint, text);
drop function if exists public.world_squadra_tieni(bigint[]);
drop function if exists public.world_squadra_cura(bigint, integer);
drop function if exists public.w_squadra_feriti(uuid, text, bigint, integer);
drop function if exists public.w_squadra_letti(uuid);
drop function if exists public.w_letto_libero(uuid);
drop function if exists public.w_comp_perdi(bigint, text);
drop function if exists public.w_case_possedute(uuid);
drop function if exists public.w_esploratori_max(uuid);
drop function if exists public.w_comp_val(numeric, numeric);

-- ===== da qui: le funzioni della migrazione 065 così com'erano =====

create table if not exists public.world_compagni (
  id bigserial primary key,
  user_id uuid not null references auth.users(id) on delete cascade,
  nome text not null,
  bid text,                         -- casa dove dorme (null = senza letto)
  fame integer not null default 0,  -- giorni di fila senza mangiare
  ferito_fino timestamptz,
  attacco_id bigint,                -- in viaggio con un attacco
  creato_at timestamptz not null default now()
);
create index if not exists world_compagni_user on public.world_compagni(user_id);
create index if not exists world_compagni_bid on public.world_compagni(bid);
alter table public.world_compagni enable row level security;

create table if not exists public.world_squadra (
  user_id uuid primary key references auth.users(id) on delete cascade,
  pasto date not null default current_date,  -- ultimo giorno in cui la squadra ha mangiato
  porta integer not null default 0,           -- quanti portare nel prossimo attacco
  porta_at timestamptz,
  via text[] not null default '{}'            -- chi se n'è andato per la fame (si mostra una volta)
);
alter table public.world_squadra enable row level security;

create or replace function public.w_squadra_cfg() returns jsonb language sql immutable as $$
  select jsonb_build_object('forza_base', 2, 'forza_gradi', 5, 'letti', 4, 'cibo_giorno', 1, 'fame_via', 3,
    'cibo_viaggio', 1, 'ferita_ore', 24, 'ferita_pct', 0.10, 'porta_min', 30); $$;

-- forza di un compagno: 2 + 1 ogni 5 gradi del superstite
create or replace function public.w_comp_forza(p_user uuid) returns integer
  language sql stable security definer set search_path to 'public' as $$
  select ((public.w_squadra_cfg()->>'forza_base')::int
        + public.w_grado(coalesce((select xp from public.world_superstite where user_id = p_user), 0)) / (public.w_squadra_cfg()->>'forza_gradi')::int)::int; $$;

-- le case dove possono dormire: casa vera (anche in conferma) e case/appartamenti comprati
create or replace function public.w_case_letti(p_user uuid) returns table(bid text, vera boolean)
  language sql stable security definer set search_path to 'public' as $$
  select h.building_id, true from public.world_homes h where h.user_id = p_user and h.status in ('home','pending')
  union all
  select b.building_id, false from public.world_buildings b where b.owner = p_user and b.caduta_at is null; $$;

-- punti dei compagni che dormono in una casa (dentro w_casa_extra: valgono per orde e attacchi)
create or replace function public.w_squadra_pts(p_bid text) returns integer
  language sql stable security definer set search_path to 'public' as $$
  select coalesce(sum(case when c.fame > 0 then public.w_comp_forza(c.user_id) / 2.0 else public.w_comp_forza(c.user_id) end), 0)::int
  from public.world_compagni c
  where c.bid = p_bid and c.attacco_id is null and (c.ferito_fino is null or c.ferito_fino < now())
    and exists (select 1 from public.w_case_letti(c.user_id) l where l.bid = c.bid); $$;

create or replace function public.w_casa_extra(p_bid text, p_slot text) returns integer
  language sql stable security definer set search_path to 'public' as $$
  select (least(18, coalesce(sum(pts) filter (where kind = 'assi'), 0)) + least(24, coalesce(sum(pts) filter (where kind = 'aiuto'), 0)) + least(10, coalesce(sum(pts) filter (where kind = 'gioco'), 0))
        - least(40, coalesce(sum(pts) filter (where kind = 'atk'), 0)))::int
       + public.w_squadra_pts(p_bid)   -- 065: i compagni che dormono qui
  from public.world_assalti where bid = p_bid and slot_id = p_slot; $$;

-- pasti, letti e ritorni: si mette in ordine la squadra
create or replace function public.w_squadra_sistema(p_user uuid) returns jsonb
  language plpgsql security definer set search_path to 'public' as $$
declare k jsonb := public.w_squadra_cfg(); s public.world_squadra; giorni int; i int; n int; cb int; mangiano int; uscito text; r record;
begin
  if p_user is null then return '{}'::jsonb; end if;
  insert into public.world_squadra(user_id) values (p_user) on conflict do nothing;
  select * into s from public.world_squadra where user_id = p_user for update;
  -- chi era partito con un attacco già finito torna a casa
  update public.world_compagni c set attacco_id = null where c.user_id = p_user and c.attacco_id is not null
    and not exists (select 1 from public.world_attacchi a where a.id = c.attacco_id and a.stato = 'viaggio');
  -- 🥫 un pasto per ogni giorno passato (al massimo 7 di fila)
  giorni := least(7, current_date - s.pasto);
  for i in 1 .. giorni loop
    select count(*) into n from public.world_compagni where user_id = p_user;
    exit when n = 0;
    cb := coalesce((select w.cibo from public.world_wallet w where w.user_id = p_user), 0);
    mangiano := least(n, greatest(cb, 0) / (k->>'cibo_giorno')::int);
    if mangiano > 0 then update public.world_wallet set cibo = cibo - mangiano * (k->>'cibo_giorno')::int where user_id = p_user; end if;
    update public.world_compagni c set fame = case when t.rn <= mangiano then 0 else c.fame + 1 end
      from (select id, row_number() over (order by fame desc, id) as rn from public.world_compagni where user_id = p_user) t where c.id = t.id;
    -- dopo 3 giorni di fame uno se ne va
    delete from public.world_compagni where id = (select id from public.world_compagni where user_id = p_user and fame >= (k->>'fame_via')::int order by fame desc, id limit 1)
      returning nome into uscito;
    if uscito is not null then update public.world_squadra set via = world_squadra.via || array[uscito] where user_id = p_user; uscito := null; end if;
  end loop;
  if giorni > 0 then update public.world_squadra set pasto = current_date where user_id = p_user; end if;
  -- letti: chi dorme in una casa che non è più tua resta senza letto; chi è senza letto prende il primo libero
  update public.world_compagni c set bid = null where c.user_id = p_user and c.bid is not null
    and not exists (select 1 from public.w_case_letti(p_user) l where l.bid = c.bid);
  for r in select id from public.world_compagni where user_id = p_user and bid is null order by id loop
    update public.world_compagni set bid = (
      select l.bid from public.w_case_letti(p_user) l
       where (select count(*) from public.world_compagni x where x.user_id = p_user and x.bid = l.bid) < (k->>'letti')::int
       order by l.vera desc, l.bid limit 1) where id = r.id;
  end loop;
  return '{}'::jsonb;
end $$;

-- un superstite salvato entra nella squadra
create or replace function public.w_compagno_nuovo(p_user uuid) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare nomi text[] := array['Marta','Gino','Lia','Tonio','Sara','Bruno','Ada','Ettore','Nina','Rocco','Elsa','Dario','Vera','Pietro','Iris','Ugo',
  'Greta','Aldo','Livia','Franco','Teo','Rita','Carlo','Zoe','Mirko','Agata','Nello','Bice','Oscar','Luce']; nm text; nid bigint; b text;
begin
  perform public.w_squadra_sistema(p_user);
  nm := nomi[1 + floor(random() * array_length(nomi, 1))::int];
  insert into public.world_compagni(user_id, nome) values (p_user, nm) returning world_compagni.id into nid;
  perform public.w_squadra_sistema(p_user);
  select bid into b from public.world_compagni where world_compagni.id = nid;
  return json_build_object('ok', true, 'nome', nm, 'letto', b is not null);
end $$;

-- 🚑 evento "salva" riuscito → nuovo compagno
create or replace function public.w_tr_salvato() returns trigger
  language plpgsql security definer set search_path to 'public' as $$
begin
  if exists (select 1 from public.world_eventi e where e.id = new.evento_id and e.kind = 'salva') then perform public.w_compagno_nuovo(new.user_id); end if;
  return new;
end $$;
drop trigger if exists world_eventi_salvato on public.world_eventi_azioni;
create trigger world_eventi_salvato after insert on public.world_eventi_azioni for each row execute function public.w_tr_salvato();

-- ⚔️ in partenza: i compagni scelti salgono sull'attacco (🥫 1 a testa) e la loro forza si aggiunge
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
  with scelti as (select id from public.world_compagni where user_id = new.attaccante and bid is not null and attacco_id is null
                    and (ferito_fino is null or ferito_fino < now()) order by fame, id limit greatest(vuoi, 0))
  update public.world_compagni c set attacco_id = new.id from scelti where c.id = scelti.id;
  get diagnostics presi = row_count;
  if presi > 0 then
    update public.world_wallet set cibo = cibo - presi * (k->>'cibo_viaggio')::int where user_id = new.attaccante;
    select coalesce(sum(case when fame > 0 then public.w_comp_forza(user_id) / 2.0 else public.w_comp_forza(user_id) end), 0) into f
      from public.world_compagni where attacco_id = new.id;
    new.forza := new.forza + round(f, 1);
  end if;
  update public.world_squadra set porta = 0, porta_at = null where user_id = new.attaccante;
  return new;
end $$;
drop trigger if exists world_attacchi_squadra on public.world_attacchi;
create trigger world_attacchi_squadra before insert on public.world_attacchi for each row execute function public.w_tr_att_squadra();

-- feriti: il 10% (almeno 1) di un gruppo resta fermo 24 ore
create or replace function public.w_squadra_feriti(p_user uuid, p_bid text, p_attacco bigint) returns integer
  language plpgsql security definer set search_path to 'public' as $$
declare k jsonb := public.w_squadra_cfg(); n int; f int;
begin
  select count(*) into n from public.world_compagni where user_id = p_user and (ferito_fino is null or ferito_fino < now())
    and ((p_attacco is not null and attacco_id = p_attacco) or (p_attacco is null and bid = p_bid and attacco_id is null));
  if n = 0 then return 0; end if;
  f := greatest(1, ceil(n * (k->>'ferita_pct')::numeric)::int);
  update public.world_compagni set ferito_fino = now() + make_interval(hours => (k->>'ferita_ore')::int)
   where id in (select id from public.world_compagni where user_id = p_user and (ferito_fino is null or ferito_fino < now())
                  and ((p_attacco is not null and attacco_id = p_attacco) or (p_attacco is null and bid = p_bid and attacco_id is null))
                order by random() limit f);
  return f;
end $$;

-- ⚔️ a fine attacco: chi perde ha dei feriti, i compagni partiti tornano
create or replace function public.w_tr_att_fine() returns trigger
  language plpgsql security definer set search_path to 'public' as $$
declare e int;
begin
  if old.stato <> 'viaggio' or new.stato = 'viaggio' then return new; end if;
  if new.stato = 'risolto' then
    e := coalesce((new.esito->>'esito')::int, 0);
    if e <= 0 and new.attaccante is not null then perform public.w_squadra_feriti(new.attaccante, null, new.id);
    elsif e > 0 then perform public.w_squadra_feriti(new.vittima, new.bid, null); end if;
  end if;
  update public.world_compagni set attacco_id = null where attacco_id = new.id;
  return new;
end $$;
drop trigger if exists world_attacchi_squadra_fine on public.world_attacchi;
create trigger world_attacchi_squadra_fine after update of stato on public.world_attacchi for each row execute function public.w_tr_att_fine();

-- 🧟 l'orda sfonda una casa: feriti tra chi ci dorme
create or replace function public.w_tr_orda_feriti() returns trigger
  language plpgsql security definer set search_path to 'public' as $$
declare x jsonb;
begin
  if jsonb_typeof(new.case_cadute) = 'array' then
    for x in select * from jsonb_array_elements(new.case_cadute) loop
      if coalesce((x->>'esito')::int, 1) > 0 and x ? 'bid' then perform public.w_squadra_feriti(new.user_id, x->>'bid', null); end if;
    end loop;
  end if;
  return new;
end $$;
drop trigger if exists world_orde_feriti on public.world_orde_esiti;
create trigger world_orde_feriti after insert on public.world_orde_esiti for each row execute function public.w_tr_orda_feriti();

-- 📋 la scheda Squadra
create or replace function public.world_squadra_info() returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); k jsonb := public.w_squadra_cfg(); fz int; s public.world_squadra;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_squadra_sistema(me);
  fz := public.w_comp_forza(me);
  select * into s from public.world_squadra where user_id = me;
  update public.world_squadra set via = '{}' where user_id = me and cardinality(via) > 0;
  return json_build_object('ok', true, 'forza', fz, 'grado', public.w_grado(coalesce((select xp from public.world_superstite where user_id = me), 0)),
    'cibo', coalesce((select w.cibo from public.world_wallet w where w.user_id = me), 0), 'cfg', k, 'andati', to_jsonb(coalesce(s.via, '{}')),
    'porta', case when s.porta_at > now() - make_interval(mins => (k->>'porta_min')::int) then s.porta else 0 end,
    'compagni', coalesce((select json_agg(json_build_object('id', c.id, 'nome', c.nome, 'bid', c.bid, 'fame', c.fame,
        'ferito_fino', case when c.ferito_fino > now() then c.ferito_fino end, 'in_attacco', c.attacco_id is not null,
        'forza', case when c.fame > 0 then fz / 2.0 else fz end) order by c.id) from public.world_compagni c where c.user_id = me), '[]'::json),
    'case', coalesce((select json_agg(json_build_object('bid', l.bid, 'vera', l.vera, 'letti', (k->>'letti')::int,
        'dormono', (select count(*) from public.world_compagni c where c.user_id = me and c.bid = l.bid),
        'difesa', public.w_squadra_pts(l.bid)) order by l.vera desc, l.bid) from public.w_case_letti(me) l), '[]'::json));
end $$;

-- quanti compagni portare nel prossimo attacco (vale 30 minuti)
create or replace function public.world_squadra_porta(p_n integer) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); liberi int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_squadra_sistema(me);
  select count(*) into liberi from public.world_compagni where user_id = me and bid is not null and attacco_id is null and (ferito_fino is null or ferito_fino < now());
  insert into public.world_squadra(user_id, porta, porta_at) values (me, least(greatest(coalesce(p_n, 0), 0), liberi), now())
    on conflict (user_id) do update set porta = excluded.porta, porta_at = excluded.porta_at;
  return json_build_object('ok', true, 'porta', least(greatest(coalesce(p_n, 0), 0), liberi), 'liberi', liberi, 'forza', public.w_comp_forza(me));
end $$;

-- sposta un compagno in un'altra tua casa (se c'è un letto)
create or replace function public.world_squadra_sposta(p_id bigint, p_bid text) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); k jsonb := public.w_squadra_cfg();
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if not exists (select 1 from public.world_compagni where id = p_id and user_id = me) then return json_build_object('ok', false, 'msg', 'Compagno non trovato'); end if;
  if exists (select 1 from public.world_compagni where id = p_id and attacco_id is not null) then return json_build_object('ok', false, 'msg', 'È fuori con un attacco'); end if;
  if not exists (select 1 from public.w_case_letti(me) l where l.bid = p_bid) then return json_build_object('ok', false, 'msg', 'Non è una tua casa'); end if;
  if (select count(*) from public.world_compagni where user_id = me and bid = p_bid and id <> p_id) >= (k->>'letti')::int then
    return json_build_object('ok', false, 'msg', 'Niente letti liberi in quella casa (4 per casa)'); end if;
  update public.world_compagni set bid = p_bid where id = p_id;
  return json_build_object('ok', true, 'msg', '🛏️ Spostato');
end $$;

revoke all on function public.world_squadra_info() from public;
revoke all on function public.world_squadra_porta(integer) from public;
revoke all on function public.world_squadra_sposta(bigint, text) from public;
grant execute on function public.world_squadra_info() to authenticated;
grant execute on function public.world_squadra_porta(integer) to authenticated;
grant execute on function public.world_squadra_sposta(bigint, text) to authenticated;
revoke all on function public.w_squadra_sistema(uuid) from public, anon, authenticated;
revoke all on function public.w_compagno_nuovo(uuid) from public, anon, authenticated;
revoke all on function public.w_squadra_feriti(uuid, text, bigint) from public, anon, authenticated;

-- 🥫 pasto di ogni notte anche per chi non apre l'app
create or replace function public.w_squadra_tick() returns void
  language plpgsql security definer set search_path to 'public' as $$
declare u uuid;
begin
  for u in select distinct user_id from public.world_compagni loop perform public.w_squadra_sistema(u); end loop;
end $$;
do $$ begin
  if exists (select 1 from pg_extension where extname = 'pg_cron') then
    perform cron.unschedule('zsh-squadra') where exists (select 1 from cron.job where jobname = 'zsh-squadra');
    perform cron.schedule('zsh-squadra', '23 2 * * *', 'select public.w_squadra_tick();');
  end if;
end $$;

grant execute on function public.w_squadra_tick() to service_role;
select 'ritorno 074 fatto' as controllo;
