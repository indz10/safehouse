-- =====================================================================
-- ZombieSafeHouse · MIGRAZIONE 072 — 💬 Messaggi 2.0 (03/12)
-- • Chat affidabile: world_dm_invia (chiave anti-doppio, una al secondo, foto), world_dm_list2 (pagine da 40,
--   solo i nuovi con p_dopo, ✓✓ letto con letto_fino), world_dm_cancella (entro 60 min), world_dm_threads2.
--   world_dm_send (vecchie app) passa da world_dm_invia.
-- • 📒 Rubrica: world_rubrica (alleati, alleanze, coinquilini, preferiti, chi ti ha scritto, gruppi) con foto e online.
-- • 👤 Profilo: world_profilo (presentazione, foto, chi vede la foto, chi può scrivermi), world_profilo_get/_set.
-- • 📷 Foto: bucket zsh-profili (pubblico) e zsh-chat (privato: solo chi è nella conversazione), regole di Storage;
--   world_foto_segnala (3 segnalazioni → nascosta), admin_foto_segnalate / admin_foto_togli.
-- • 👥 Gruppi: world_gruppi, _membri, _msg; crea, aggiungi, esci, rinomina, scrivi, messaggi, miei; avviso
--   'gruppo_msg' al massimo ogni 30 minuti per gruppo, 'gruppo_add' a chi viene aggiunto.
-- • ⚡ Tempo reale: le tabelle dei messaggi entrano in supabase_realtime; ognuno legge solo i propri (RLS).
-- • 🔒 Privacy: world_feed_list non mostra più agli altri le novità private (messaggi, chat d'alleanza, gruppi).
-- Nessun dato cancellato. Si può eseguire più volte.
-- =====================================================================

-- regole (le legge l'app con world_m2_cfg)
create or replace function public.w_m2_cfg() returns jsonb language sql immutable as $$
  select jsonb_build_object('pagina', 40, 'dm_ogni_s', 1, 'dm_giorno', 300, 'cancella_min', 60, 'bio_max', 160,
    'gruppo_max', 20, 'gruppi_max', 10, 'gruppo_avviso_min', 30, 'segnalazioni_nascondi', 3, 'online_min', 6); $$;

-- ---------------------------------------------------------------------
-- tabelle
-- ---------------------------------------------------------------------
alter table public.world_dm add column if not exists foto text;
alter table public.world_dm add column if not exists chiave text;
alter table public.world_dm add column if not exists cancellato boolean not null default false;
alter table public.world_dm add column if not exists read_at timestamptz;
alter table public.world_dm drop constraint if exists world_dm_body_check;
alter table public.world_dm add constraint world_dm_body_check check (char_length(body) <= 500 and (char_length(body) >= 1 or foto is not null or cancellato));
create unique index if not exists world_dm_chiave on public.world_dm (from_u, chiave) where chiave is not null;

create table if not exists public.world_profilo (
  user_id uuid primary key,
  bio text check (char_length(bio) <= 160),
  foto text,
  foto_vis text not null default 'tutti' check (foto_vis in ('tutti','contatti')),
  dm_da text not null default 'tutti' check (dm_da in ('tutti','contatti')),
  updated_at timestamptz not null default now());
alter table public.world_profilo enable row level security;

create table if not exists public.world_foto_segnala (
  path text not null, da uuid not null, motivo text, at timestamptz not null default now(), primary key (path, da));
alter table public.world_foto_segnala enable row level security;
create table if not exists public.world_foto_tolte (
  path text primary key, da uuid, auto boolean not null default false, at timestamptz not null default now());
alter table public.world_foto_tolte enable row level security;

create table if not exists public.world_gruppi (
  id bigserial primary key, nome text not null check (char_length(nome) between 1 and 40),
  creato_da uuid not null, creato_at timestamptz not null default now());
create table if not exists public.world_gruppi_membri (
  gruppo_id bigint not null references public.world_gruppi(id) on delete cascade, user_id uuid not null,
  dal timestamptz not null default now(), letto_fino bigint not null default 0, primary key (gruppo_id, user_id));
create index if not exists world_gruppi_membri_u on public.world_gruppi_membri (user_id);
create table if not exists public.world_gruppi_msg (
  id bigserial primary key, gruppo_id bigint not null references public.world_gruppi(id) on delete cascade,
  from_u uuid not null, body text not null default '' check (char_length(body) <= 500), foto text, chiave text,
  cancellato boolean not null default false, created_at timestamptz not null default now());
create index if not exists world_gruppi_msg_g on public.world_gruppi_msg (gruppo_id, id desc);
create unique index if not exists world_gruppi_msg_chiave on public.world_gruppi_msg (from_u, chiave) where chiave is not null;
alter table public.world_gruppi enable row level security;
alter table public.world_gruppi_membri enable row level security;
alter table public.world_gruppi_msg enable row level security;

-- ---------------------------------------------------------------------
-- funzioni di servizio (solo per il server)
-- ---------------------------------------------------------------------
-- sono "contatti": alleati (anche d'alleanza e coinquilini), preferiti in un verso o nell'altro, chi si è già scritto, chi sta in un gruppo insieme
create or replace function public.w_m2_contatto(a uuid, b uuid) returns boolean
  language sql stable security definer set search_path to 'public' as $$
  select a is not null and b is not null and a <> b and (
       exists (select 1 from public.w_allies_of(a) u where u = b)
    or exists (select 1 from public.world_favs f where (f.user_id = a and f.fav = b) or (f.user_id = b and f.fav = a))
    or exists (select 1 from public.world_dm d where (d.from_u = a and d.to_u = b) or (d.from_u = b and d.to_u = a))
    or exists (select 1 from public.world_gruppi_membri x join public.world_gruppi_membri y on y.gruppo_id = x.gruppo_id where x.user_id = a and y.user_id = b)); $$;

-- percorso di una foto caricata da p_user: '<utente>/<codice>.jpg' (o .webp)
create or replace function public.w_m2_foto_ok(p_path text, p_user uuid) returns boolean
  language sql immutable as $$
  select p_path is not null and p_user is not null and p_path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.(jpg|webp)$' and split_part(p_path, '/', 1) = p_user::text; $$;

create or replace function public.w_m2_tolta(p_path text) returns boolean
  language sql stable security definer set search_path to 'public' as $$
  select p_path is not null and exists (select 1 from public.world_foto_tolte t where t.path = p_path); $$;

create or replace function public.w_m2_online(p_user uuid) returns boolean
  language sql stable security definer set search_path to 'public' as $$
  select coalesce((select p.visibile and p.seen_at > now() - make_interval(mins => (public.w_m2_cfg()->>'online_min')::int)
    from public.profili_pubblici p where p.user_id = p_user), false); $$;

-- la foto profilo di p_user che p_me può vedere (null se non c'è, è stata tolta o è solo per i contatti)
create or replace function public.w_m2_foto_di(p_user uuid, p_me uuid) returns text
  language sql stable security definer set search_path to 'public' as $$
  select case when pr.foto is null or public.w_m2_tolta(pr.foto) then null
              when pr.foto_vis = 'tutti' or p_me = p_user or public.w_m2_contatto(p_me, p_user) then pr.foto end
  from public.world_profilo pr where pr.user_id = p_user; $$;

create or replace function public.w_m2_membro(p_gid bigint, p_user uuid) returns boolean
  language sql stable security definer set search_path to 'public' as $$
  select exists (select 1 from public.world_gruppi_membri m where m.gruppo_id = p_gid and m.user_id = p_user); $$;

-- sono nel gruppo? (la usa la regola di lettura dei messaggi dei gruppi: dice solo di chi chiede)
create or replace function public.w_m2_sono_membro(p_gid bigint) returns boolean
  language sql stable security definer set search_path to 'public' as $$
  select public.w_m2_membro(p_gid, auth.uid()); $$;

-- chi può vedere una foto della chat (la usa la regola di Storage, con l'utente che la chiede)
create or replace function public.w_m2_foto_vedo(p_name text) returns boolean
  language sql stable security definer set search_path to 'public' as $$
  select auth.uid() is not null and (not public.w_m2_tolta(p_name) or public.is_admin()) and (
       split_part(p_name, '/', 1) = auth.uid()::text
    -- l'admin vede solo le foto segnalate, per decidere se toglierle
    or (public.is_admin() and exists (select 1 from public.world_foto_segnala s where s.path = p_name))
    or exists (select 1 from public.world_dm d where d.foto = p_name and not d.cancellato and (d.from_u = auth.uid() or d.to_u = auth.uid()))
    or exists (select 1 from public.world_gruppi_msg g join public.world_gruppi_membri m on m.gruppo_id = g.gruppo_id and m.user_id = auth.uid()
                where g.foto = p_name and not g.cancellato)); $$;

-- ---------------------------------------------------------------------
-- 💬 chat a due
-- ---------------------------------------------------------------------
create or replace function public.world_m2_cfg() returns json language sql stable as $$ select public.w_m2_cfg()::json; $$;

create or replace function public.world_dm_invia(p_to uuid, p_body text, p_foto text, p_chiave text) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); b text := btrim(coalesce(p_body, '')); k jsonb := public.w_m2_cfg(); d public.world_dm; pr public.world_profilo;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_to is null or p_to = me or not exists (select 1 from public.profili_pubblici p where p.user_id = p_to) then
    return json_build_object('ok', false, 'msg', 'Destinatario non valido'); end if;
  -- la stessa chiave = lo stesso messaggio (tocchi ripetuti, rete che riprova)
  if p_chiave is not null then
    select * into d from public.world_dm where from_u = me and chiave = p_chiave;
    if d.id is not null then return json_build_object('ok', true, 'id', d.id, 'at', d.created_at, 'doppio', true); end if;
  end if;
  if p_foto is not null and not public.w_m2_foto_ok(p_foto, me) then return json_build_object('ok', false, 'msg', 'Foto non valida'); end if;
  if char_length(b) > 500 then return json_build_object('ok', false, 'msg', 'Al massimo 500 caratteri'); end if;
  if char_length(b) < 1 and p_foto is null then return json_build_object('ok', false, 'msg', 'Scrivi qualcosa'); end if;
  if public.w_bad(b) then return json_build_object('ok', false, 'msg', 'Non inviato: niente bestemmie, insulti pesanti o minacce.'); end if;
  if exists (select 1 from public.world_blocks where user_id = p_to and blocked = me) then return json_build_object('ok', false, 'msg', 'Non puoi scrivere a questo giocatore'); end if;
  select * into pr from public.world_profilo where user_id = p_to;
  if pr.dm_da = 'contatti' and not public.w_m2_contatto(me, p_to) then
    return json_build_object('ok', false, 'msg', 'Riceve messaggi solo dai suoi contatti (alleati, preferiti, gruppi)'); end if;
  if exists (select 1 from public.world_dm where from_u = me and created_at > now() - make_interval(secs => (k->>'dm_ogni_s')::int)) then
    return json_build_object('ok', false, 'piano', true, 'msg', 'Piano: un messaggio al secondo'); end if;
  if (select count(*) from public.world_dm where from_u = me and created_at > now() - interval '1 day') >= (k->>'dm_giorno')::int then
    return json_build_object('ok', false, 'msg', 'Hai raggiunto il limite di oggi'); end if;
  insert into public.world_dm(from_u, to_u, body, foto, chiave) values (me, p_to, b, p_foto, p_chiave)
    on conflict (from_u, chiave) where chiave is not null do nothing returning * into d;
  if d.id is null then select * into d from public.world_dm where from_u = me and chiave = p_chiave; end if;
  return json_build_object('ok', true, 'id', d.id, 'at', d.created_at);
end $$;

-- le vecchie app (dmSheet di prima) passano da qui: stesse regole
create or replace function public.world_dm_send(p_to uuid, p_body text) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare r json := public.world_dm_invia(p_to, p_body, null, null);
begin return json_build_object('ok', (r->>'ok')::boolean, 'msg', r->>'msg'); end $$;

-- messaggi con p_with: gli ultimi 40, o quelli prima di p_prima, o solo i nuovi dopo p_dopo; segna letti i suoi
create or replace function public.world_dm_list2(p_with uuid, p_dopo bigint, p_prima bigint) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); n int := (public.w_m2_cfg()->>'pagina')::int; L json; altri boolean; lf bigint;
begin
  if me is null or p_with is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  update public.world_dm set read = true, read_at = now() where to_u = me and from_u = p_with and not read;
  with q as (
    select d.* from public.world_dm d
     where ((d.from_u = me and d.to_u = p_with) or (d.from_u = p_with and d.to_u = me))
       and (p_dopo is null or d.id > p_dopo) and (p_prima is null or d.id < p_prima)
       and not (d.from_u = p_with and exists (select 1 from public.world_blocks bl where bl.user_id = me and bl.blocked = p_with and bl.created_at < d.created_at))
     order by d.id desc limit case when p_dopo is null then n else 200 end)
  select coalesce(json_agg(json_build_object('id', q.id, 'mine', q.from_u = me, 'body', case when q.cancellato then '' else q.body end,
           'foto', case when q.cancellato or public.w_m2_tolta(q.foto) then null else q.foto end, 'tolta', public.w_m2_tolta(q.foto),
           'at', q.created_at, 'letto', q.read, 'cancellato', q.cancellato) order by q.id), '[]'::json) into L from q;
  select exists (select 1 from public.world_dm d where ((d.from_u = me and d.to_u = p_with) or (d.from_u = p_with and d.to_u = me))
           and d.id < coalesce((select min((x->>'id')::bigint) from json_array_elements(L) x), 0)) into altri;
  select max(id) into lf from public.world_dm where from_u = me and to_u = p_with and read;
  return json_build_object('ok', true, 'msgs', L, 'altri', p_dopo is null and altri, 'letto_fino', coalesce(lf, 0),
    'lui', json_build_object('user_id', p_with, 'nick', public.w_nick(p_with), 'foto', public.w_m2_foto_di(p_with, me),
      'online', public.w_m2_online(p_with), 'bloccato', exists (select 1 from public.world_blocks where user_id = me and blocked = p_with),
      'avatar', (select s.avatar from public.world_superstite s where s.user_id = p_with)));
end $$;

create or replace function public.world_dm_cancella(p_id bigint) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); d public.world_dm;
begin
  select * into d from public.world_dm where id = p_id and from_u = me for update;
  if d.id is null then return json_build_object('ok', false, 'msg', 'Messaggio non trovato'); end if;
  if d.created_at < now() - make_interval(mins => (public.w_m2_cfg()->>'cancella_min')::int) then
    return json_build_object('ok', false, 'msg', 'Si può eliminare solo entro un’ora'); end if;
  update public.world_dm set cancellato = true, body = '', foto = null where id = p_id;
  return json_build_object('ok', true, 'msg', '🗑️ Messaggio eliminato per tutti');
end $$;

create or replace function public.world_dm_threads2() returns json
  language sql stable security definer set search_path to 'public' as $$
  with m as (select case when from_u = auth.uid() then to_u else from_u end as other, id, body, foto, cancellato, created_at, from_u = auth.uid() as mio,
                    (to_u = auth.uid() and not read) as un
             from public.world_dm where from_u = auth.uid() or to_u = auth.uid()),
  t as (select other, max(id) as last_id, count(*) filter (where un) as unread from m group by other)
  select coalesce(json_agg(json_build_object('user_id', t.other, 'nick', public.w_nick(t.other), 'foto', public.w_m2_foto_di(t.other, auth.uid()),
           'avatar', (select s.avatar from public.world_superstite s where s.user_id = t.other), 'online', public.w_m2_online(t.other),
           'last_body', case when l.cancellato then '🗑️ Messaggio eliminato' when l.body = '' and l.foto is not null then '📷 Foto' else l.body end,
           'last_at', l.created_at, 'mio', l.mio, 'unread', t.unread) order by l.created_at desc), '[]'::json)
  from (select * from t order by last_id desc limit 60) t join m l on l.id = t.last_id
  where not exists (select 1 from public.world_blocks bl where bl.user_id = auth.uid() and bl.blocked = t.other); $$;

-- ---------------------------------------------------------------------
-- 📒 rubrica e 👤 profilo
-- ---------------------------------------------------------------------
create or replace function public.world_rubrica() returns json
  language sql stable security definer set search_path to 'public' as $$
  with me as (select auth.uid() as u),
  c as (
    select a as uid, 'alleato' as rel from me, public.w_allies_of(me.u) a
    union all select f.fav, 'preferito' from public.world_favs f, me where f.user_id = me.u
    union all select distinct case when d.from_u = me.u then d.to_u else d.from_u end, 'chat' from public.world_dm d, me where d.from_u = me.u or d.to_u = me.u
    union all select distinct y.user_id, 'gruppo' from public.world_gruppi_membri x join public.world_gruppi_membri y on y.gruppo_id = x.gruppo_id, me
      where x.user_id = me.u and y.user_id <> me.u
    union all select distinct mb.user_id, 'alleanza' from public.world_alleanze_membri ma join public.world_alleanze_membri mb on mb.alleanza_id = ma.alleanza_id, me
      where ma.user_id = me.u and mb.user_id <> me.u),
  g as (select uid, array_agg(distinct rel) as rel from c, me where uid is not null and uid <> me.u
          and not exists (select 1 from public.world_blocks bl where bl.user_id = me.u and bl.blocked = c.uid) group by uid)
  select coalesce(json_agg(json_build_object('user_id', g.uid, 'nick', public.w_nick(g.uid), 'rel', g.rel,
           'foto', public.w_m2_foto_di(g.uid, (select u from me)), 'avatar', (select s.avatar from public.world_superstite s where s.user_id = g.uid),
           'online', public.w_m2_online(g.uid), 'comune', (select case when p.visibile then p.comune end from public.profili_pubblici p where p.user_id = g.uid),
           'bio', (select pr.bio from public.world_profilo pr where pr.user_id = g.uid),
           'unread', (select count(*) from public.world_dm d where d.from_u = g.uid and d.to_u = (select u from me) and not d.read))
         order by public.w_m2_online(g.uid) desc, lower(public.w_nick(g.uid))), '[]'::json)
  from (select * from g limit 300) g; $$;

create or replace function public.world_profilo_get(p_uid uuid) returns json
  language sql stable security definer set search_path to 'public' as $$
  select json_build_object('ok', auth.uid() is not null, 'user_id', p_uid, 'nick', public.w_nick(p_uid),
    'bio', pr.bio, 'foto', public.w_m2_foto_di(p_uid, auth.uid()), 'online', public.w_m2_online(p_uid),
    'avatar', (select s.avatar from public.world_superstite s where s.user_id = p_uid),
    'contatto', public.w_m2_contatto(auth.uid(), p_uid),
    'puo_scrivere', coalesce(pr.dm_da, 'tutti') = 'tutti' or public.w_m2_contatto(auth.uid(), p_uid),
    'bloccato', exists (select 1 from public.world_blocks where user_id = auth.uid() and blocked = p_uid),
    'mio', case when p_uid = auth.uid() then json_build_object('foto', pr.foto, 'foto_vis', coalesce(pr.foto_vis, 'tutti'), 'dm_da', coalesce(pr.dm_da, 'tutti'),
       'foto_tolta', public.w_m2_tolta(pr.foto)) end)
  from (select 1) x left join public.world_profilo pr on pr.user_id = p_uid; $$;

-- p_foto: null = non cambiare, '' = togli; p_bio null = non cambiare
create or replace function public.world_profilo_set(p_bio text, p_foto text, p_foto_vis text, p_dm_da text) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); b text := btrim(coalesce(p_bio, ''));
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_bio is not null and char_length(b) > (public.w_m2_cfg()->>'bio_max')::int then return json_build_object('ok', false, 'msg', 'Al massimo 160 caratteri'); end if;
  if p_bio is not null and public.w_bad(b) then return json_build_object('ok', false, 'msg', 'Niente bestemmie, insulti pesanti o minacce'); end if;
  if p_foto is not null and p_foto <> '' and not public.w_m2_foto_ok(p_foto, me) then return json_build_object('ok', false, 'msg', 'Foto non valida'); end if;
  if p_foto_vis is not null and p_foto_vis not in ('tutti','contatti') then return json_build_object('ok', false, 'msg', 'Scelta non valida'); end if;
  if p_dm_da is not null and p_dm_da not in ('tutti','contatti') then return json_build_object('ok', false, 'msg', 'Scelta non valida'); end if;
  insert into public.world_profilo(user_id) values (me) on conflict do nothing;
  update public.world_profilo set
    bio = case when p_bio is null then bio else nullif(b, '') end,
    foto = case when p_foto is null then foto when p_foto = '' then null else p_foto end,
    foto_vis = coalesce(p_foto_vis, foto_vis), dm_da = coalesce(p_dm_da, dm_da), updated_at = now()
   where user_id = me;
  return json_build_object('ok', true, 'msg', '👤 Profilo salvato');
end $$;

-- ---------------------------------------------------------------------
-- 🚩 foto segnalate
-- ---------------------------------------------------------------------
create or replace function public.world_foto_segnala(p_path text, p_motivo text) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); n int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_path is null or p_path !~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.(jpg|webp)$' then return json_build_object('ok', false, 'msg', 'Foto non valida'); end if;
  if split_part(p_path, '/', 1) = me::text then return json_build_object('ok', false, 'msg', 'È una tua foto'); end if;
  -- si segnala solo una foto che si può vedere (profilo visibile o foto della propria chat)
  if not (public.w_m2_foto_vedo(p_path) or exists (select 1 from public.world_profilo pr where pr.foto = p_path)) then
    return json_build_object('ok', false, 'msg', 'Foto non trovata'); end if;
  insert into public.world_foto_segnala(path, da, motivo) values (p_path, me, left(p_motivo, 200)) on conflict do nothing;
  select count(*) into n from public.world_foto_segnala where path = p_path;
  if n >= (public.w_m2_cfg()->>'segnalazioni_nascondi')::int then
    insert into public.world_foto_tolte(path, auto) values (p_path, true) on conflict do nothing; end if;
  return json_build_object('ok', true, 'msg', '🚩 Grazie: la foto è stata segnalata');
end $$;

create or replace function public.admin_foto_segnalate() returns json
  language sql stable security definer set search_path to 'public' as $$
  select case when not public.is_admin() then json_build_object('ok', false) else json_build_object('ok', true, 'foto', coalesce((
    select json_agg(json_build_object('path', s.path, 'n', s.n, 'ultima', s.ultima, 'motivi', s.motivi, 'di', public.w_nick(split_part(s.path, '/', 1)::uuid),
             'tolta', public.w_m2_tolta(s.path), 'bucket', case when exists (select 1 from public.world_profilo pr where pr.foto = s.path) then 'zsh-profili' else 'zsh-chat' end)
             order by s.ultima desc)
    from (select path, count(*) as n, max(at) as ultima, array_agg(motivo) filter (where motivo is not null) as motivi from public.world_foto_segnala group by path) s), '[]'::json)) end; $$;

-- togli (p_on true) o rimetti (false) una foto: sparisce da profilo e chat per tutti
create or replace function public.admin_foto_togli(p_path text, p_on boolean) returns json
  language plpgsql security definer set search_path to 'public' as $$
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Solo admin'); end if;
  if p_on then insert into public.world_foto_tolte(path, da, auto) values (p_path, auth.uid(), false) on conflict (path) do update set auto = false, da = auth.uid(), at = now();
  else delete from public.world_foto_tolte where path = p_path; delete from public.world_foto_segnala where path = p_path; end if;
  return json_build_object('ok', true);
end $$;

-- ---------------------------------------------------------------------
-- 👥 gruppi
-- ---------------------------------------------------------------------
create or replace function public.world_gruppo_crea(p_nome text, p_membri uuid[]) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); k jsonb := public.w_m2_cfg(); nm text := btrim(coalesce(p_nome, '')); gid bigint; u uuid; n int := 0;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if char_length(nm) < 1 or char_length(nm) > 40 then return json_build_object('ok', false, 'msg', 'Dai un nome al gruppo (max 40 lettere)'); end if;
  if public.w_bad(nm) then return json_build_object('ok', false, 'msg', 'Nome non adatto'); end if;
  if (select count(*) from public.world_gruppi_membri where user_id = me) >= (k->>'gruppi_max')::int then
    return json_build_object('ok', false, 'msg', 'Sei già in 10 gruppi: esci da uno per crearne un altro'); end if;
  if coalesce(array_length(p_membri, 1), 0) < 1 then return json_build_object('ok', false, 'msg', 'Scegli almeno un contatto'); end if;
  if array_length(p_membri, 1) > (k->>'gruppo_max')::int - 1 then return json_build_object('ok', false, 'msg', 'Al massimo 20 persone'); end if;
  insert into public.world_gruppi(nome, creato_da) values (nm, me) returning id into gid;
  insert into public.world_gruppi_membri(gruppo_id, user_id) values (gid, me);
  foreach u in array p_membri loop
    -- solo contatti veri, e mai chi ti ha bloccato
    if u is not null and u <> me and public.w_m2_contatto(me, u) and not exists (select 1 from public.world_blocks where user_id = u and blocked = me) then
      insert into public.world_gruppi_membri(gruppo_id, user_id) values (gid, u) on conflict do nothing;
      if found then n := n + 1; perform public.w_feed_add('gruppo_add', me, u, null, null, gid || '|' || nm); end if;
    end if;
  end loop;
  if n = 0 then delete from public.world_gruppi where id = gid; return json_build_object('ok', false, 'msg', 'Puoi aggiungere solo i tuoi contatti (alleati, preferiti, chi ti ha scritto)'); end if;
  return json_build_object('ok', true, 'id', gid, 'membri', n + 1, 'msg', format('👥 Gruppo «%s» creato', nm));
end $$;

create or replace function public.world_gruppo_aggiungi(p_id bigint, p_uid uuid) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); nm text;
begin
  if not public.w_m2_membro(p_id, me) then return json_build_object('ok', false, 'msg', 'Non sei nel gruppo'); end if;
  if (select count(*) from public.world_gruppi_membri where gruppo_id = p_id) >= (public.w_m2_cfg()->>'gruppo_max')::int then return json_build_object('ok', false, 'msg', 'Il gruppo è pieno (20)'); end if;
  if not public.w_m2_contatto(me, p_uid) or exists (select 1 from public.world_blocks where user_id = p_uid and blocked = me) then
    return json_build_object('ok', false, 'msg', 'Puoi aggiungere solo i tuoi contatti'); end if;
  insert into public.world_gruppi_membri(gruppo_id, user_id) values (p_id, p_uid) on conflict do nothing;
  if not found then return json_build_object('ok', false, 'msg', 'È già nel gruppo'); end if;
  select nome into nm from public.world_gruppi where id = p_id;
  perform public.w_feed_add('gruppo_add', me, p_uid, null, null, p_id || '|' || nm);
  return json_build_object('ok', true, 'msg', format('➕ @%s aggiunto', public.w_nick(p_uid)));
end $$;

create or replace function public.world_gruppo_esci(p_id bigint) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid();
begin
  delete from public.world_gruppi_membri where gruppo_id = p_id and user_id = me;
  if not found then return json_build_object('ok', false, 'msg', 'Non sei nel gruppo'); end if;
  if not exists (select 1 from public.world_gruppi_membri where gruppo_id = p_id) then delete from public.world_gruppi where id = p_id; end if;
  return json_build_object('ok', true, 'msg', '👋 Sei uscito dal gruppo');
end $$;

create or replace function public.world_gruppo_rinomina(p_id bigint, p_nome text) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare nm text := btrim(coalesce(p_nome, ''));
begin
  if not public.w_m2_membro(p_id, auth.uid()) then return json_build_object('ok', false, 'msg', 'Non sei nel gruppo'); end if;
  if char_length(nm) < 1 or char_length(nm) > 40 or public.w_bad(nm) then return json_build_object('ok', false, 'msg', 'Nome non valido'); end if;
  update public.world_gruppi set nome = nm where id = p_id;
  return json_build_object('ok', true, 'msg', '✏️ Nome cambiato');
end $$;

create or replace function public.world_gruppo_scrivi(p_id bigint, p_body text, p_foto text, p_chiave text) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); b text := btrim(coalesce(p_body, '')); k jsonb := public.w_m2_cfg(); x public.world_gruppi_msg;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if not public.w_m2_membro(p_id, me) then return json_build_object('ok', false, 'msg', 'Non sei nel gruppo'); end if;
  if p_chiave is not null then
    select * into x from public.world_gruppi_msg where from_u = me and chiave = p_chiave;
    if x.id is not null then return json_build_object('ok', true, 'id', x.id, 'at', x.created_at, 'doppio', true); end if;
  end if;
  if p_foto is not null and not public.w_m2_foto_ok(p_foto, me) then return json_build_object('ok', false, 'msg', 'Foto non valida'); end if;
  if char_length(b) > 500 then return json_build_object('ok', false, 'msg', 'Al massimo 500 caratteri'); end if;
  if char_length(b) < 1 and p_foto is null then return json_build_object('ok', false, 'msg', 'Scrivi qualcosa'); end if;
  if public.w_bad(b) then return json_build_object('ok', false, 'msg', 'Non inviato: niente bestemmie, insulti pesanti o minacce.'); end if;
  if exists (select 1 from public.world_gruppi_msg where from_u = me and created_at > now() - make_interval(secs => (k->>'dm_ogni_s')::int)) then
    return json_build_object('ok', false, 'piano', true, 'msg', 'Piano: un messaggio al secondo'); end if;
  if (select count(*) from public.world_gruppi_msg where from_u = me and created_at > now() - interval '1 day') >= (k->>'dm_giorno')::int then
    return json_build_object('ok', false, 'msg', 'Hai raggiunto il limite di oggi'); end if;
  insert into public.world_gruppi_msg(gruppo_id, from_u, body, foto, chiave) values (p_id, me, b, p_foto, p_chiave)
    on conflict (from_u, chiave) where chiave is not null do nothing returning * into x;
  if x.id is null then select * into x from public.world_gruppi_msg where from_u = me and chiave = p_chiave; end if;
  update public.world_gruppi_membri set letto_fino = greatest(letto_fino, x.id) where gruppo_id = p_id and user_id = me;
  return json_build_object('ok', true, 'id', x.id, 'at', x.created_at);
end $$;

create or replace function public.world_gruppo_cancella(p_mid bigint) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare x public.world_gruppi_msg;
begin
  select * into x from public.world_gruppi_msg where id = p_mid and from_u = auth.uid() for update;
  if x.id is null then return json_build_object('ok', false, 'msg', 'Messaggio non trovato'); end if;
  if x.created_at < now() - make_interval(mins => (public.w_m2_cfg()->>'cancella_min')::int) then return json_build_object('ok', false, 'msg', 'Si può eliminare solo entro un’ora'); end if;
  update public.world_gruppi_msg set cancellato = true, body = '', foto = null where id = p_mid;
  return json_build_object('ok', true, 'msg', '🗑️ Messaggio eliminato per tutti');
end $$;

create or replace function public.world_gruppo_msgs(p_id bigint, p_dopo bigint, p_prima bigint) returns json
  language plpgsql security definer set search_path to 'public' as $$
declare me uuid := auth.uid(); n int := (public.w_m2_cfg()->>'pagina')::int; L json; altri boolean; mx bigint;
begin
  if not public.w_m2_membro(p_id, me) then return json_build_object('ok', false, 'msg', 'Non sei nel gruppo'); end if;
  with q as (select g.* from public.world_gruppi_msg g where g.gruppo_id = p_id and (p_dopo is null or g.id > p_dopo) and (p_prima is null or g.id < p_prima)
               and not exists (select 1 from public.world_blocks bl where bl.user_id = me and bl.blocked = g.from_u)
             order by g.id desc limit case when p_dopo is null then n else 200 end)
  select coalesce(json_agg(json_build_object('id', q.id, 'mine', q.from_u = me, 'from', q.from_u, 'nick', public.w_nick(q.from_u),
           'body', case when q.cancellato then '' else q.body end, 'foto', case when q.cancellato or public.w_m2_tolta(q.foto) then null else q.foto end,
           'tolta', public.w_m2_tolta(q.foto), 'at', q.created_at, 'cancellato', q.cancellato) order by q.id), '[]'::json) into L from q;
  select exists (select 1 from public.world_gruppi_msg g where g.gruppo_id = p_id and g.id < coalesce((select min((x->>'id')::bigint) from json_array_elements(L) x), 0)) into altri;
  select max(id) into mx from public.world_gruppi_msg where gruppo_id = p_id;
  update public.world_gruppi_membri set letto_fino = greatest(letto_fino, coalesce(mx, 0)) where gruppo_id = p_id and user_id = me;
  return json_build_object('ok', true, 'msgs', L, 'altri', p_dopo is null and altri,
    'gruppo', (select json_build_object('id', g.id, 'nome', g.nome, 'creato_da', g.creato_da, 'membri', (select json_agg(json_build_object('user_id', m.user_id,
       'nick', public.w_nick(m.user_id), 'online', public.w_m2_online(m.user_id), 'foto', public.w_m2_foto_di(m.user_id, me)) order by m.dal)
       from public.world_gruppi_membri m where m.gruppo_id = g.id)) from public.world_gruppi g where g.id = p_id));
end $$;

create or replace function public.world_gruppi_miei() returns json
  language sql stable security definer set search_path to 'public' as $$
  select coalesce(json_agg(json_build_object('id', g.id, 'nome', g.nome,
           'membri', (select count(*) from public.world_gruppi_membri x where x.gruppo_id = g.id),
           'unread', (select count(*) from public.world_gruppi_msg u where u.gruppo_id = g.id and u.id > m.letto_fino and u.from_u <> auth.uid()),
           'last_body', (select case when l.cancellato then '🗑️ Messaggio eliminato' else public.w_nick(l.from_u) || ': ' || case when l.body = '' and l.foto is not null then '📷 Foto' else l.body end end
                         from public.world_gruppi_msg l where l.gruppo_id = g.id order by l.id desc limit 1),
           'last_at', coalesce((select max(l.created_at) from public.world_gruppi_msg l where l.gruppo_id = g.id), g.creato_at))
         order by coalesce((select max(l.created_at) from public.world_gruppi_msg l where l.gruppo_id = g.id), g.creato_at) desc), '[]'::json)
  from public.world_gruppi_membri m join public.world_gruppi g on g.id = m.gruppo_id where m.user_id = auth.uid(); $$;

-- avviso del gruppo: al massimo uno ogni 30 minuti per gruppo e per persona
create or replace function public.w_tr_gruppo_msg() returns trigger
  language plpgsql security definer set search_path to 'public' as $$
declare m record; nm text; mn int := (public.w_m2_cfg()->>'gruppo_avviso_min')::int;
begin
  select nome into nm from public.world_gruppi where id = new.gruppo_id;
  for m in select user_id from public.world_gruppi_membri where gruppo_id = new.gruppo_id and user_id <> new.from_u loop
    if exists (select 1 from public.world_blocks bl where bl.user_id = m.user_id and bl.blocked = new.from_u) then continue; end if;
    if not exists (select 1 from public.world_feed f where f.target = m.user_id and f.kind = 'gruppo_msg' and split_part(f.info, '|', 1) = new.gruppo_id::text
                     and f.created_at > now() - make_interval(mins => mn)) then
      perform public.w_feed_add('gruppo_msg', new.from_u, m.user_id, null, null,
        new.gruppo_id || '|' || left(nm || ': ' || case when new.body = '' and new.foto is not null then '📷 Foto' else new.body end, 70));
    end if;
  end loop;
  return new;
end $$;
drop trigger if exists world_gruppi_msg_avviso on public.world_gruppi_msg;
create trigger world_gruppi_msg_avviso after insert on public.world_gruppi_msg for each row execute function public.w_tr_gruppo_msg();

-- avviso del messaggio a due: anche per le foto (prima il testo vuoto non c'era)
create or replace function public.w_tr_dm() returns trigger
  language plpgsql security definer set search_path to 'public' as $$
begin perform public.w_feed_add('dm', new.from_u, new.to_u, null, null, left(case when new.body = '' and new.foto is not null then '📷 Foto' else new.body end, 60)); return new; end $$;

-- ---------------------------------------------------------------------
-- 🔒 bacheca: le novità private si vedono solo da chi le riceve (prima "Mondo" e "Zona" mostravano a tutti
--    l'inizio dei messaggi privati e della chat d'alleanza)
-- ---------------------------------------------------------------------
create or replace function public.world_feed_list(p_scope text) returns table(id bigint, kind text, actor uuid, actor_nick text, target uuid, target_nick text, comune text, info text, created_at timestamp with time zone)
  language sql stable security definer set search_path to 'public' as $$
  with me as (select lat, lon from public.world_homes where user_id = auth.uid())
  select f.id, f.kind, f.actor, public.w_nick(f.actor), f.target, case when f.target is not null then public.w_nick(f.target) end,
    (select case when p.visibile then p.comune end from public.profili_pubblici p where p.user_id = f.actor), f.info, f.created_at
  from public.world_feed f
  where f.created_at > now() - interval '7 days'
    and (f.kind not in ('dm','all_msg','gruppo_msg','gruppo_add') or f.target = auth.uid())
    and (p_scope = 'mondo'
      or (p_scope = 'zona' and exists (select 1 from me where f.lat between me.lat - 0.3 and me.lat + 0.3 and f.lon between me.lon - 0.4 and me.lon + 0.4))
      or (p_scope = 'alleati' and (f.actor = auth.uid() or f.target = auth.uid() or public.w_are_allies(auth.uid(), f.actor)))
      or (p_scope = 'pervoi' and f.target = auth.uid()))
  order by f.id desc limit 40;
$$;

-- ---------------------------------------------------------------------
-- ⚡ tempo reale: ognuno legge (e riceve) solo i propri messaggi
-- ---------------------------------------------------------------------
drop policy if exists world_dm_miei on public.world_dm;
create policy world_dm_miei on public.world_dm for select to authenticated using (from_u = auth.uid() or to_u = auth.uid());
drop policy if exists world_gruppi_msg_miei on public.world_gruppi_msg;
create policy world_gruppi_msg_miei on public.world_gruppi_msg for select to authenticated using (public.w_m2_sono_membro(gruppo_id));
grant select on public.world_dm, public.world_gruppi_msg to authenticated;
do $rt$ begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'world_dm') then
      execute 'alter publication supabase_realtime add table public.world_dm'; end if;
    if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'world_gruppi_msg') then
      execute 'alter publication supabase_realtime add table public.world_gruppi_msg'; end if;
  end if;
end $rt$;

-- ---------------------------------------------------------------------
-- 📷 Storage (solo su Supabase: nel database di prova lo schema storage non c'è)
-- ---------------------------------------------------------------------
do $st$ begin
  if exists (select 1 from information_schema.tables where table_schema = 'storage' and table_name = 'buckets') then
    execute $q$insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
      values ('zsh-profili', 'zsh-profili', true, 400000, array['image/jpeg','image/webp']),
             ('zsh-chat', 'zsh-chat', false, 800000, array['image/jpeg','image/webp'])
      on conflict (id) do update set public = excluded.public, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types$q$;
    execute 'drop policy if exists zsh_foto_carica on storage.objects';
    execute $q$create policy zsh_foto_carica on storage.objects for insert to authenticated
      with check (bucket_id in ('zsh-profili','zsh-chat') and (storage.foldername(name))[1] = auth.uid()::text)$q$;
    execute 'drop policy if exists zsh_foto_chat_vedi on storage.objects';
    execute $q$create policy zsh_foto_chat_vedi on storage.objects for select to authenticated
      using (bucket_id = 'zsh-chat' and public.w_m2_foto_vedo(name))$q$;
    execute 'drop policy if exists zsh_foto_togli on storage.objects';
    execute $q$create policy zsh_foto_togli on storage.objects for delete to authenticated
      using (bucket_id in ('zsh-profili','zsh-chat') and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()))$q$;
  end if;
end $st$;

-- ---------------------------------------------------------------------
-- permessi: le funzioni pubbliche solo ai giocatori, quelle interne a nessun client
-- ---------------------------------------------------------------------
do $p$ declare f text; begin
  foreach f in array array['public.world_dm_invia(uuid, text, text, text)','public.world_dm_list2(uuid, bigint, bigint)','public.world_dm_cancella(bigint)',
      'public.world_dm_threads2()','public.world_rubrica()','public.world_profilo_get(uuid)','public.world_profilo_set(text, text, text, text)',
      'public.world_foto_segnala(text, text)','public.admin_foto_segnalate()','public.admin_foto_togli(text, boolean)','public.world_gruppo_crea(text, uuid[])',
      'public.world_gruppo_aggiungi(bigint, uuid)','public.world_gruppo_esci(bigint)','public.world_gruppo_rinomina(bigint, text)',
      'public.world_gruppo_scrivi(bigint, text, text, text)','public.world_gruppo_cancella(bigint)','public.world_gruppo_msgs(bigint, bigint, bigint)',
      'public.world_gruppi_miei()','public.world_m2_cfg()','public.w_m2_foto_vedo(text)','public.w_m2_sono_membro(bigint)'] loop
    execute format('revoke all on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
  foreach f in array array['public.w_m2_cfg()','public.w_m2_contatto(uuid, uuid)','public.w_m2_foto_ok(text, uuid)','public.w_m2_tolta(text)',
      'public.w_m2_online(uuid)','public.w_m2_foto_di(uuid, uuid)','public.w_m2_membro(bigint, uuid)','public.w_tr_gruppo_msg()'] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    if exists (select 1 from pg_roles where rolname = 'service_role') then execute format('grant execute on function %s to service_role', f); end if;
  end loop;
end $p$;

-- controllo: deve comparire "messaggi 2.0 pronti"
select 'messaggi 2.0 pronti' as controllo;
