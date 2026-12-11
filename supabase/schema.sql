-- ZombieSafeHouse · STATO DEL DATABASE (schema public) ricostruito eseguendo in ordine i file *.sql
-- e supabase/migrazioni/ su un Postgres di prova (docs/strumenti/db_locale.sh). È un DOCUMENTO: non eseguirlo.
-- Per cambiare il database: un file nuovo in supabase/migrazioni/NNN_nome.sql.
-- Lavori programmati (cron): zsh-push-tick */10 * * * *; zsh-sponsor-scadenze 17 3 * * *; zsh-presidi 3 * * * *
--
-- PostgreSQL database dump
--

--
-- Name: public; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA public;

--
-- Name: SCHEMA public; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA public IS 'standard public schema';

--
-- Name: admin_errori(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_errori(p_giorni integer DEFAULT 7) RETURNS json
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Solo per amministratori'); end if;
  return json_build_object('ok', true, 'righe', coalesce((select json_agg(r order by r.tot desc, r.ultimo desc) from (
    select e.firma, max(e.msg) as msg, max(e.dove) as dove, max(e.stack) as stack, max(e.pagina) as pagina, max(e.ver) as ver,
           max(e.ua) as ua, sum(e.n)::int as tot, sum(e.utenti)::int as utenti, count(*)::int as giorni, min(e.primo) as primo, max(e.ultimo) as ultimo
      from public.world_errori e
     where e.giorno >= (now() at time zone 'Europe/Rome')::date - greatest(1, least(coalesce(p_giorni, 7), 60))
     group by e.firma limit 200) r), '[]'::json));
end $$;

--
-- Name: admin_foto_segnalate(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_foto_segnalate() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select case when not public.is_admin() then json_build_object('ok', false) else json_build_object('ok', true, 'foto', coalesce((
    select json_agg(json_build_object('path', s.path, 'n', s.n, 'ultima', s.ultima, 'motivi', s.motivi, 'di', public.w_nick(split_part(s.path, '/', 1)::uuid),
             'tolta', public.w_m2_tolta(s.path), 'bucket', case when exists (select 1 from public.world_profilo pr where pr.foto = s.path) then 'zsh-profili' else 'zsh-chat' end)
             order by s.ultima desc)
    from (select path, count(*) as n, max(at) as ultima, array_agg(motivo) filter (where motivo is not null) as motivi from public.world_foto_segnala group by path) s), '[]'::json)) end; $$;

--
-- Name: admin_foto_togli(text, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_foto_togli(p_path text, p_on boolean) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Solo admin'); end if;
  if p_on then insert into public.world_foto_tolte(path, da, auto) values (p_path, auth.uid(), false) on conflict (path) do update set auto = false, da = auth.uid(), at = now();
  else delete from public.world_foto_tolte where path = p_path; delete from public.world_foto_segnala where path = p_path; end if;
  return json_build_object('ok', true);
end $$;

--
-- Name: admin_link_sponsor(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_link_sponsor(p_sponsor uuid, p_email text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare uid uuid;
begin
  if not public.is_admin() then return 'Solo per amministratori'; end if;
  select id into uid from auth.users where lower(email) = lower(trim(p_email));
  if uid is null then return 'Nessun account con questa email: il negoziante deve prima registrarsi nell''app'; end if;
  insert into public.sponsor_users(sponsor_id, user_id) values (p_sponsor, uid) on conflict do nothing;
  return 'ok';
end $$;

--
-- Name: admin_sponsor_accounts(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_sponsor_accounts(p_sponsor uuid) RETURNS TABLE(email text, user_id uuid)
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select u.email::text, u.id from public.sponsor_users su join auth.users u on u.id = su.user_id
  where su.sponsor_id = p_sponsor and public.is_admin();
$$;

--
-- Name: admin_sponsor_set(uuid, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_sponsor_set(p_id uuid, p_stato text, p_visibility text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare s public.sponsors;
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'solo admin'); end if;
  select * into s from public.sponsors where id = p_id;
  if s.id is null then return json_build_object('ok', false, 'msg', 'sponsor non trovato'); end if;
  update public.sponsors set
    stato = coalesce(nullif(p_stato,''), stato),
    visibility = coalesce(nullif(p_visibility,''), visibility),
    active = (coalesce(nullif(p_stato,''), stato) = 'attivo' and coalesce(nullif(p_visibility,''), visibility) <> 'nascosto'),
    valid_from = case when coalesce(nullif(p_stato,''), stato) = 'attivo' and valid_from is null then current_date else valid_from end
  where id = p_id returning * into s;
  return json_build_object('ok', true, 'stato', s.stato, 'visibility', s.visibility, 'active', s.active);
end $$;

--
-- Name: admin_world_exclude(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_world_exclude(p_bid text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare b public.world_buildings;
begin
  if not public.is_admin() then return 'Solo per amministratori'; end if;
  select * into b from public.world_buildings where building_id = p_bid;
  if b.owner is not null then perform public.w_pay(b.owner, b.paid + b.upgrades, 'Edificio escluso dal gioco: rimborso completo', p_bid); end if;
  delete from public.world_buildings where building_id = p_bid;
  insert into public.world_excluded(building_id) values (p_bid) on conflict do nothing;
  return 'ok';
end $$;

--
-- Name: delete_my_account(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.delete_my_account() RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  delete from auth.users where id = auth.uid();
end $$;

--
-- Name: is_admin(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.is_admin() RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists (select 1 from public.admins where user_id = auth.uid());
$$;

--
-- Name: miei_invitati(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.miei_invitati() RETURNS TABLE(nick text, valutato boolean, dal timestamp with time zone)
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select p.nick, p.indice is not null, p.updated_at from public.profili_pubblici p
  where p.invitato_da = left(auth.uid()::text, 8) and p.user_id <> auth.uid();
$$;

--
-- Name: my_sponsor(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.my_sponsor(s uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists (select 1 from public.sponsor_users where sponsor_id = s and user_id = auth.uid());
$$;

--
-- Name: push_piazza(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.push_piazza(p_endpoint text, p_mode text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare m text;
begin
  if auth.uid() is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if coalesce(p_mode, '') <> '' then
    if p_mode not in ('no','zona','tutto') then return json_build_object('ok', false, 'msg', 'scelta non valida'); end if;
    update public.push_subs set piazza = p_mode, last_chat = now() where endpoint = p_endpoint and user_id = auth.uid();
  end if;
  select piazza into m from public.push_subs where endpoint = p_endpoint and user_id = auth.uid();
  if m is null then return json_build_object('ok', false, 'msg', 'Notifiche non attive su questo telefono'); end if;
  return json_build_object('ok', true, 'piazza', m);
end $$;

--
-- Name: push_subscribe(text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.push_subscribe(p_endpoint text, p_p256dh text, p_auth text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare c boolean;
begin
  if auth.uid() is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  c := exists (select 1 from public.push_subs where endpoint = p_endpoint);
  insert into public.push_subs(endpoint, user_id, p256dh, auth) values (p_endpoint, auth.uid(), p_p256dh, p_auth)
    on conflict (endpoint) do update set user_id = auth.uid(), p256dh = excluded.p256dh, auth = excluded.auth;
  return json_build_object('ok', true, 'nuovo', not c);
end $$;

--
-- Name: push_unsubscribe(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.push_unsubscribe(p_endpoint text) RETURNS json
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  delete from public.push_subs where endpoint = p_endpoint and user_id = auth.uid();
  select json_build_object('ok',true);
$$;

--
-- Name: redeem_coupon(text, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.redeem_coupon(p_code text, p_amount numeric DEFAULT NULL::numeric) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare c public.coupons;
begin
  select * into c from public.coupons where code = upper(p_code);
  if not found then return 'Codice inesistente'; end if;
  if not public.my_sponsor(c.sponsor_id) then return 'Codice di un altro negozio'; end if;
  if c.redeemed_at is not null then return 'Codice già usato'; end if;
  if c.expires_at < now() then return 'Codice scaduto'; end if;
  update public.coupons set redeemed_at = now(), amount_eur = p_amount where id = c.id;
  insert into public.sponsor_events (sponsor_id, kind) values (c.sponsor_id, 'codice_usato');
  return 'Codice valido: sconto applicato';
end; $$;

--
-- Name: sponsor_pagato(uuid, text, text, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.sponsor_pagato(p_sponsor uuid, p_package text, p_stripe_id text, p_eur numeric) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare pr public.sponsor_prezzi; s public.sponsors; da date; fino date;
begin
  if exists (select 1 from public.subscriptions where stripe_id = p_stripe_id) then return json_build_object('ok', true, 'msg', 'già registrato'); end if;
  select * into pr from public.sponsor_prezzi where package = p_package;
  select * into s from public.sponsors where id = p_sponsor;
  if pr.package is null or s.id is null then return json_build_object('ok', false, 'msg', 'pacchetto o sponsor sconosciuto'); end if;
  da := greatest(current_date, coalesce(s.valid_to, current_date));
  fino := (da + make_interval(months => pr.mesi))::date;
  update public.sponsors set package = pr.package, valid_from = coalesce(valid_from, current_date), valid_to = fino,
    stato = 'attivo', visibility = case when visibility = 'nascosto' then 'nascosto' when pr.evidenza then 'evidenza' else 'normale' end,
    active = (visibility <> 'nascosto')
  where id = p_sponsor;
  insert into public.subscriptions(sponsor_id, package, price_eur, period, starts_on, ends_on, status, stripe_id)
  values (p_sponsor, pr.package, coalesce(p_eur, pr.prezzo_eur), pr.mesi || ' mesi', da, fino, 'attivo', p_stripe_id);
  return json_build_object('ok', true, 'fino', fino);
end $$;

--
-- Name: sponsor_request(jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.sponsor_request(p jsonb) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); n int; sid uuid; nm text := left(trim(coalesce(p->>'name','')), 80); sl text;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi per iscrivere la tua attività'); end if;
  if length(nm) < 2 then return json_build_object('ok', false, 'msg', 'Scrivi il nome dell''attività'); end if;
  select count(*) into n from public.sponsors where richiesto_da = me and stato = 'in_attesa';
  if n > 0 then return json_build_object('ok', false, 'msg', 'Hai già una richiesta in attesa: INDZ la sta controllando'); end if;
  select count(*) into n from public.sponsors where richiesto_da = me;
  if n >= 5 then return json_build_object('ok', false, 'msg', 'Troppe richieste da questo account: scrivi a INDZ'); end if;
  sl := trim(both '-' from regexp_replace(lower(nm), '[^a-z0-9]+', '-', 'g')) || '-' || left(md5(random()::text), 4);
  insert into public.sponsors(slug, name, logo_text, category, package, address, comune, lat, lon, phone, whatsapp, website, instagram, facebook,
                              tiktok, google_url, orari, descrizione, active, stato, visibility, richiesto_da, richiesto_il)
  values (sl, nm, left(coalesce(nullif(p->>'logo',''), upper(left(nm, 2))), 3), left(coalesce(nullif(p->>'category',''), 'Attività'), 60), 'vetrina',
          left(p->>'address', 160), left(p->>'comune', 80), nullif(p->>'lat','')::double precision, nullif(p->>'lon','')::double precision,
          left(p->>'phone', 40), left(p->>'whatsapp', 40), left(p->>'website', 200), left(p->>'instagram', 200), left(p->>'facebook', 200),
          left(p->>'tiktok', 200), left(p->>'google_url', 300), left(p->>'orari', 300), left(p->>'descrizione', 600),
          false, 'in_attesa', 'normale', me, now())
  returning id into sid;
  insert into public.sponsor_users(sponsor_id, user_id) values (sid, me);
  if length(trim(coalesce(p->>'offer',''))) > 1 then
    insert into public.offers(sponsor_id, title, details, active) values (sid, left(trim(p->>'offer'), 120), left(p->>'offer_details', 400), true);
  end if;
  return json_build_object('ok', true, 'id', sid, 'msg', 'Richiesta inviata: INDZ la controlla e la attiva');
end $$;

--
-- Name: sponsor_scadenze(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.sponsor_scadenze() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare n int;
begin
  update public.subscriptions set status = 'scaduto' where status = 'attivo' and ends_on < current_date;
  update public.sponsors set visibility = 'normale' where visibility = 'evidenza' and valid_to is not null and valid_to < current_date;
  get diagnostics n = row_count;
  return n;
end $$;

--
-- Name: sponsors_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.sponsors_guard() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if auth.uid() is null or public.is_admin() then return new; end if;
  new.id := old.id; new.slug := old.slug; new.package := old.package; new.founder := old.founder;
  new.active := old.active; new.stato := old.stato; new.visibility := old.visibility;
  new.valid_from := old.valid_from; new.valid_to := old.valid_to; new.created_at := old.created_at;
  new.richiesto_da := old.richiesto_da; new.richiesto_il := old.richiesto_il;
  new.lat := old.lat; new.lon := old.lon; new.category := old.category; new.name := old.name;
  return new;
end $$;

--
-- Name: w_ab(jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_ab(p_abil jsonb, p_k text) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select least(case when p_k = 'combattente' then 9 else 5 end, greatest(0, coalesce((p_abil->>p_k)::int, 0))); $$;

--
-- Name: w_ab_liv(jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_ab_liv(p_abil jsonb, p_k text) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select least((public.w_prog_cfg()->>'abil_max')::int, greatest(0, coalesce((p_abil->>p_k)::int, 0))); $$;

--
-- Name: w_alleanza_chiudi(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_alleanza_chiudi(p_id bigint) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare d public.world_alleanze_domande; serve uuid[]; m uuid; an record; why text;
begin
  select * into d from public.world_alleanze_domande where id = p_id for update;
  if d.id is null or d.stato <> 'aperta' then return coalesce(d.stato, 'nessuna'); end if;
  if d.created_at < now() - interval '7 days' then update public.world_alleanze_domande set stato = 'scaduta' where id = p_id; return 'scaduta'; end if;
  if cardinality(d.no) > 0 then update public.world_alleanze_domande set stato = 'rifiutata' where id = p_id;
    perform public.w_feed_add('all_no', d.no[1], d.user_id, null, null, (select nome from public.world_alleanze where id = d.alleanza_id)); return 'rifiutata'; end if;
  select coalesce(array_agg(v), '{}') into serve from unnest(d.votanti) v where public.w_in_alleanza(v, d.alleanza_id);
  if cardinality(serve) = 0 then serve := public.w_votanti(d.alleanza_id); update public.world_alleanze_domande set votanti = serve where id = p_id; end if;
  if not d.candidato_ok or exists (select 1 from unnest(serve) v where not (v = any(d.si))) then return 'aperta'; end if;
  why := public.w_perche_no(d.user_id, d.alleanza_id);
  if why is not null then update public.world_alleanze_domande set stato = 'rifiutata' where id = p_id; return 'rifiutata'; end if;
  if (select count(*) from public.world_alleanze_membri where alleanza_id = d.alleanza_id) >= 20 then update public.world_alleanze_domande set stato = 'rifiutata' where id = p_id; return 'piena'; end if;
  select * into an from public.w_ancora(d.user_id, d.alleanza_id);
  insert into public.world_alleanze_membri(user_id, alleanza_id, lat, lon) values (d.user_id, d.alleanza_id, an.lat, an.lon) on conflict do nothing;
  update public.world_alleanze_domande set stato = 'accettata' where id = p_id;
  for m in select user_id from public.world_alleanze_membri where alleanza_id = d.alleanza_id and user_id <> d.user_id loop
    perform public.w_feed_add('all_entrato', d.user_id, m, null, null, (select nome from public.world_alleanze where id = d.alleanza_id)); end loop;
  perform public.w_feed_add('all_si', coalesce(d.da, serve[1]), d.user_id, null, null, (select nome from public.world_alleanze where id = d.alleanza_id));
  return 'accettata';
end $$;

--
-- Name: w_alleanza_di(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_alleanza_di(p_user uuid) RETURNS bigint
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select alleanza_id from public.world_alleanze_membri where user_id = p_user order by dal limit 1; $$;

--
-- Name: w_alleati_veri(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_alleati_veri(a uuid, b uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select a <> b and not public.w_rift(a, b) and (
    exists (select 1 from public.world_allies x where x.status = 'ok' and ((x.requester = a and x.target = b) or (x.requester = b and x.target = a)))
    or exists (select 1 from public.world_alleanze_membri ma join public.world_alleanze_membri mb on mb.alleanza_id = ma.alleanza_id where ma.user_id = a and mb.user_id = b)
    or public.w_coinq(a, b)); $$;

--
-- Name: w_allies_of(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_allies_of(p_user uuid) RETURNS SETOF uuid
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select distinct t.u from (
    select case when x.requester = p_user then x.target else x.requester end as u from public.world_allies x where x.status = 'ok' and (x.requester = p_user or x.target = p_user)
    union select mb.user_id from public.world_alleanze_membri ma join public.world_alleanze_membri mb on mb.alleanza_id = ma.alleanza_id where ma.user_id = p_user
    union select h.user_id from public.world_homes h, public.world_homes me where me.user_id = p_user and h.user_id <> p_user
      and h.lat between me.lat - 0.0005 and me.lat + 0.0005 and h.lon between me.lon - 0.0007 and me.lon + 0.0007 and public.w_coinq(p_user, h.user_id)) t
  where t.u is not null and t.u <> p_user and not public.w_rift(p_user, t.u); $$;

--
-- Name: w_ally_state(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_ally_state(a uuid, b uuid) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select case when public.w_are_allies(a, b) then 'ok'
    when exists (select 1 from public.world_allies x where x.requester = a and x.target = b and x.status = 'pending') then 'out'
    when exists (select 1 from public.world_allies x where x.requester = b and x.target = a and x.status = 'pending') then 'in'
    else 'none' end; $$;

--
-- Name: w_ancora(uuid, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_ancora(p_user uuid, p_aid bigint) RETURNS TABLE(lat double precision, lon double precision)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select c.lat, c.lon from (select h.lat, h.lon from public.world_homes h where h.user_id = p_user union all select b.lat, b.lon from public.world_buildings b where b.owner = p_user) c
  where coalesce(public.w_dist_alleanza(p_aid, c.lat, c.lon), 999) <= 50 and public.w_zona_libera(p_user, c.lat, c.lon, p_aid)
  order by public.w_dist_alleanza(p_aid, c.lat, c.lon) limit 1; $$;

--
-- Name: w_app_posto(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_app_posto(p_user uuid, p_base text) RETURNS text
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_buildings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_buildings (
    building_id text NOT NULL,
    lat double precision NOT NULL,
    lon double precision NOT NULL,
    owner uuid,
    paid integer DEFAULT 0 NOT NULL,
    upgrades integer DEFAULT 0 NOT NULL,
    level integer DEFAULT 1 NOT NULL,
    bought_at timestamp with time zone,
    danno integer DEFAULT 0 NOT NULL,
    integrita integer DEFAULT 100 NOT NULL,
    caduta_at timestamp with time zone,
    caduta_da uuid
);

--
-- Name: w_appart(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_appart(p_bid text) RETURNS SETOF public.world_buildings
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select * from public.world_buildings b where b.owner is not null and (b.building_id = p_bid or b.building_id like p_bid || '~%'); $$;

--
-- Name: w_are_allies(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_are_allies(a uuid, b uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce(a <> b and not public.w_rift(a, b) and (
    exists (select 1 from public.world_allies x where x.status = 'ok' and ((x.requester = a and x.target = b) or (x.requester = b and x.target = a)))
    or exists (select 1 from public.world_alleanze_membri ma join public.world_alleanze_membri mb on mb.alleanza_id = ma.alleanza_id where ma.user_id = a and mb.user_id = b)
    or public.w_coinq(a, b)), false); $$;

--
-- Name: w_arena_cfg(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_arena_cfg() RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object(
    'dist_m', 80, 'acc_max_m', 50, 'attesa_min', 30, 'max_giorno', 30,
    'diff', jsonb_build_object('facile', -2, 'equilibrato', 0, 'difficile', 2),
    'xp_molt', jsonb_build_object('facile', 0.7, 'equilibrato', 1.0, 'difficile', 1.5),
    'durata_max_s', 450, 'colpi_s', 2.5,
    'esplora_m', 50, 'esplora_vel_ms', 20, 'esplora_toll_m', 30, 'esplora_casa_m', 150);
$$;

--
-- Name: w_arena_danno(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_arena_danno(p_forza integer, p_difesa integer) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select greatest(1, round(p_forza * 1.5 - p_difesa * 0.6))::int; $$;

--
-- Name: w_arena_viaggio(uuid, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_arena_viaggio(p_user uuid, p_lat double precision, p_lon double precision) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare km numeric; mz text; s public.world_superstite;
begin
  km := public.w_sped_km(p_user, p_lat, p_lon);
  if km is null then return jsonb_build_object('ok', false, 'msg', 'Ti serve una casa nel mondo: il superstite parte da lì'); end if;
  km := greatest(0.1, round(km, 2)); s := public.w_sup(p_user);
  mz := public.w_mz_eff(p_user, km);
  return jsonb_build_object('ok', km <= public.w_sup_raggio(s.xp, s.abil), 'km', km, 'raggio', public.w_sup_raggio(s.xp, s.abil),
    'mezzo', mz, 'mezzo_nome', public.w_mz_nome(mz), 'min', public.w_viaggio_mz(km, mz),
    'cibo', 1 + ceil(km)::int, 'carb', public.w_mz_carb(mz, km), 'energia', public.w_mz_en(mz, 1));
end $$;

--
-- Name: w_arena_zstats(text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_arena_zstats(p_tipo text, p_liv integer) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object('livello', p_liv, 'tipo', t.k, 'nome', t.nome, 'ic', t.ic, 'rar', t.rar,
    'vita', 50 + t.hp * 8 + p_liv * 10,
    'forza', 7 + round(p_liv * 1.2 + t.rar * 2)::int,
    'difesa', 4 + p_liv + t.rar,
    'agilita', 5 + p_liv / 2 + case t.k when 'corridore' then 4 when 'cane' then 4 when 'bruto' then -2 else 0 end)
  from public.w_zm_tipi() t where t.k = p_tipo; $$;

--
-- Name: world_assedio; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_assedio (
    user_id uuid NOT NULL,
    stelle jsonb DEFAULT '{}'::jsonb NOT NULL,
    max_liv integer DEFAULT 0 NOT NULL,
    up jsonb DEFAULT '{}'::jsonb NOT NULL
);

--
-- Name: w_ass(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_ass(p_user uuid) RETURNS public.world_assedio
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare a public.world_assedio;
begin
  insert into public.world_assedio(user_id) values (p_user) on conflict (user_id) do nothing;
  select * into a from public.world_assedio where user_id = p_user;
  return a;
end $$;

--
-- Name: w_ass_piano(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_ass_piano(p_liv integer) RETURNS json
    LANGUAGE sql IMMUTABLE
    AS $$
  select json_build_object('livello', p_liv,
    'zombie', least(60, 6 + 2 * p_liv),
    'corridori', case when p_liv >= 3 then least(0.35, 0.1 + 0.02 * p_liv) else 0 end,
    'bruti', case when p_liv >= 5 then least(0.25, 0.05 + 0.015 * p_liv) else 0 end,
    'hp_extra', p_liv / 6,
    'provviste', 60 + 5 * p_liv,
    'intervallo', greatest(0.6, 2.2 - 0.06 * p_liv),
    'min_s', 8 + p_liv); $$;

--
-- Name: w_ass_up(jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_ass_up(p_up jsonb, p_k text) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select least(3, greatest(0, coalesce((p_up->>p_k)::int, 0))); $$;

--
-- Name: w_assalti_tick(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_assalti_tick() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare pid text := public.w_slot_id(public.w_prev_slot(now())); r record; b public.world_buildings; held boolean; top uuid; refund int; n int := 0;
  vw public.world_wallet; tl int; tc int; tf int; tm int;
begin
  for r in select a.bid, a.slot_id, max(a.vittima::text)::uuid as vittima from public.world_assalti a
           where a.kind = 'atk' and a.slot_id <= pid and a.bid not like 'pres:%' and a.created_at > now() - interval '3 days'
             and not exists (select 1 from public.world_assalti_esiti e where e.bid = a.bid and e.slot_id = a.slot_id)
           group by a.bid, a.slot_id limit 50 loop
    insert into public.world_assalti_esiti(bid, slot_id, held, esito) values (r.bid, r.slot_id, true, 'in_corso') on conflict do nothing;
    if not found then continue; end if;
    select a.user_id into top from public.world_assalti a where a.bid = r.bid and a.slot_id = r.slot_id and a.kind = 'atk' order by a.pts desc, a.created_at limit 1;
    if r.vittima is not null then
      -- casa vera incustodita: saccheggio
      held := coalesce(public.w_home_held(r.vittima, r.slot_id), true);
      if held then
        update public.world_assalti_esiti set esito = 'respinto', perdente = r.vittima where bid = r.bid and slot_id = r.slot_id;
        perform public.w_feed_add('respinto', r.vittima, top, null, null, 'casa');
      else
        vw := public.w_wallet(r.vittima);
        tl := least(60, floor(vw.legno * 0.25)::int); tc := least(60, floor(vw.cibo * 0.25)::int); tf := least(60, floor(vw.carb * 0.25)::int); tm := least(50, floor(vw.mattoni * 0.10)::int);
        update public.world_wallet set legno = legno - tl, cibo = cibo - tc, carb = carb - tf, mattoni = mattoni - tm where user_id = r.vittima;
        perform public.w_wallet(top);
        update public.world_wallet set legno = legno + tl, cibo = cibo + tc, carb = carb + tf, mattoni = mattoni + tm where user_id = top;
        if tm > 0 then
          insert into public.world_log(user_id, delta, reason, seen) values (r.vittima, -tm, 'Casa saccheggiata da @' || public.w_nick(top), false);
          insert into public.world_log(user_id, delta, reason, seen) values (top, tm, 'Bottino del saccheggio', false);
        end if;
        update public.world_assalti_esiti set held = false, esito = 'saccheggio', vincitore = top, perdente = r.vittima where bid = r.bid and slot_id = r.slot_id;
        perform public.w_feed_add('saccheggio', top, r.vittima, null, null, tm || ',' || tl || ',' || tc || ',' || tf);
      end if;
    else
      select * into b from public.world_buildings where building_id = r.bid for update;
      if b.owner is null then
        update public.world_assalti_esiti set esito = 'vuota' where bid = r.bid and slot_id = r.slot_id; continue; end if;
      held := public.w_power3(b.level, public.w_upower(b.owner, r.slot_id) + public.w_pres_bonus(r.bid, r.slot_id) + public.w_casa_extra(r.bid, r.slot_id), false)
              >= public.w_attack3(r.slot_id, r.bid, public.w_lvl_of(b.owner));
      if held or top is null or top = b.owner then
        update public.world_assalti_esiti set esito = 'respinto', perdente = b.owner where bid = r.bid and slot_id = r.slot_id;
        if top is not null then perform public.w_feed_add('respinto', b.owner, top, b.lat, b.lon, 'edificio'); end if;
      elsif (select count(*) from public.world_buildings x where x.owner = top) < public.w_max(public.w_lvl_of(top)) then
        refund := round(0.5 * (coalesce(b.paid,0) + coalesce(b.upgrades,0)));
        if refund > 0 then
          update public.world_wallet set mattoni = mattoni + refund where user_id = b.owner;
          insert into public.world_log(user_id, delta, reason, ref, seen) values (b.owner, refund, 'Casa conquistata da @' || public.w_nick(top) || ': ti torna metà della spesa', r.bid, false);
        end if;
        update public.world_buildings set owner = top, paid = 0, upgrades = 0, bought_at = now() where building_id = r.bid;
        delete from public.world_assalti where bid = r.bid and slot_id > r.slot_id;
        update public.world_assalti_esiti set held = false, esito = 'conquista', vincitore = top, perdente = b.owner where bid = r.bid and slot_id = r.slot_id;
        perform public.w_feed_add('conquista', top, b.owner, b.lat, b.lon, 'casa');
        -- chi ha assaltato insieme a lui: 🧱 20
        perform public.w_pay(a.user_id, 20, 'Assalto riuscito insieme a @' || public.w_nick(top), r.bid)
          from public.world_assalti a where a.bid = r.bid and a.slot_id = r.slot_id and a.kind = 'atk' and a.user_id <> top;
      else
        perform public.w_pay(top, 40, 'Bottino dell''assalto (hai già il massimo di case)', r.bid); perform public.w_res(top, 20, 0, 0);
        update public.world_assalti_esiti set held = false, esito = 'bottino', vincitore = top, perdente = b.owner where bid = r.bid and slot_id = r.slot_id;
        perform public.w_feed_add('saccheggio', top, b.owner, b.lat, b.lon, '40,20,0,0');
      end if;
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;

--
-- Name: w_atk_b(uuid, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_atk_b(p_user uuid, p_mz text, p_bid text) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select greatest(3, round((6 + 0.5 * public.w_lvl_of(p_user)) * public.w_mz_atk(p_mz) * (1 - least(0.6, 0.1 * public.w_fort(p_bid)))))::int; $$;

--
-- Name: w_atk_pts(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_atk_pts(a uuid, b uuid) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with h as (select building_id from public.world_homes where user_id = b limit 1)
  select greatest(3, round((6 + 0.5 * public.w_lvl_of(a)) * public.w_mz_atk(public.w_mezzo(a))
           * (1 - least(0.6, 0.1 * coalesce((select public.w_def(h.building_id,'barricate') + public.w_def(h.building_id,'recinto') + public.w_def(h.building_id,'fossato') from h), 0)))))::int;
$$;

--
-- Name: w_attacchi_integ(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_attacchi_integ() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare k jsonb := public.w_pvp_cfg(); e int; meno int; resta int; chi uuid; gia boolean; cq uuid; x jsonb;
begin
  if new.stato <> 'risolto' or old.stato <> 'viaggio' or new.casa_vera then return new; end if;
  e := coalesce((new.esito->>'esito')::int, 0);
  if e <= 0 then return new; end if;
  meno := (k->'integ'->>e)::int;
  chi := coalesce((new.esito->'squadra'->0->>'u')::uuid, new.attaccante);
  select caduta_at is not null into gia from public.world_buildings where building_id = new.bid and owner = new.vittima;
  if gia is null then return new; end if;
  -- 🏴 attacco vinto: la casa passa subito a chi ha vinto (d'alleanza: chi ha portato più forza e ha posto)
  if new.kind = 'alleanza' and jsonb_typeof(new.esito->'squadra') = 'array' then
    for x in select * from jsonb_array_elements(new.esito->'squadra') loop
      if (select count(*) from public.world_buildings b where b.owner = (x->>'u')::uuid) < public.w_max(public.w_lvl_of((x->>'u')::uuid)) then cq := (x->>'u')::uuid; exit; end if;
    end loop;
  elsif (select count(*) from public.world_buildings b where b.owner = new.attaccante) < public.w_max(public.w_lvl_of(new.attaccante)) then cq := new.attaccante;
  end if;
  if cq is not null then
    update public.world_buildings set owner = cq, paid = 0, upgrades = 0, bought_at = now(), integrita = (k->>'integ_conquista')::int,
      danno = 0, caduta_at = null, caduta_da = null where building_id = new.bid and owner = new.vittima;
    if found then
      new.esito := new.esito || jsonb_build_object('conquistata', true, 'nuovo', cq, 'nuovo_nick', public.w_nick(cq));
      perform public.w_feed_add('conquista', cq, new.vittima, new.lat, new.lon, 'casa');
      return new;
    end if;
  end if;
  if gia then new.esito := new.esito || jsonb_build_object('integ', 0, 'integrita', 0, 'crollata', true); return new; end if;
  update public.world_buildings set integrita = greatest(0, integrita - meno),
    caduta_at = case when integrita - meno <= 0 then now() else caduta_at end,
    caduta_da = case when integrita - meno <= 0 then chi else caduta_da end
    where building_id = new.bid and owner = new.vittima returning integrita into resta;
  if resta is null then return new; end if;
  new.esito := new.esito || jsonb_build_object('integ', meno, 'integrita', resta, 'crollata', resta <= 0);
  if resta <= 0 then
    perform public.w_feed_add('casa_crollata', chi, new.vittima, new.lat, new.lon, new.bid || '|' || (k->>'caduta_ore'));
  end if;
  return new;
end $$;

--
-- Name: w_attacchi_tick(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_attacchi_tick() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare k jsonb := public.w_pvp_cfg(); a public.world_attacchi; t jsonb; dif numeric; rf numeric; att numeric; res jsonb; e int; loot jsonb; dn int; n int := 0; h record;
        sq jsonb; tot numeric; quote jsonb; resto jsonb; q jsonb; x jsonb; r text; v int; bad boolean; u uuid;
begin
  perform public.w_raduni_tick();
  for a in select * from public.world_attacchi where stato = 'viaggio' and impatto <= now() order by impatto limit 50 for update skip locked loop
    t := public.w_bersaglio(null, a.bid);
    if a.kind = 'alleanza' then
      sq := public.w_squadra(a.raduno_id, a.vittima);
      -- chi nel frattempo è diventato alleato della vittima esce e riprende il 🥫
      update public.world_wallet w set cibo = w.cibo + m.cibo from public.world_raduni_membri m
        where m.raduno_id = a.raduno_id and w.user_id = m.user_id and m.user_id = any(a.squadra)
          and not exists (select 1 from jsonb_array_elements(sq->'membri') y where (y->>'u')::uuid = m.user_id);
      att := (sq->>'forza')::numeric; bad := att <= 0;
    else
      att := a.forza; bad := public.w_alleati_veri(a.attaccante, a.vittima);
    end if;
    -- regola assoluta e bersaglio ancora valido, controllati anche all'impatto
    if t is null or (t->>'owner')::uuid <> a.vittima or bad then
      update public.world_attacchi set stato = 'annullato', esito = jsonb_build_object('msg', 'Attacco annullato: il bersaglio non è più attaccabile') where id = a.id;
      if a.kind = 'alleanza' then
        update public.world_wallet w set cibo = w.cibo + m.cibo from public.world_raduni_membri m
          where m.raduno_id = a.raduno_id and w.user_id = m.user_id and exists (select 1 from jsonb_array_elements(sq->'membri') y where (y->>'u')::uuid = m.user_id);
      else update public.world_wallet set cibo = cibo + (k->>'costo_cibo')::int where user_id = a.attaccante; end if;
      update public.world_wallet w set cibo = cibo + (k->>'rinf_cibo')::int from public.world_attacchi_rinforzi rr where rr.attacco_id = a.id and w.user_id = rr.helper;
      continue;
    end if;
    rf := public.w_rinf_tot(a.id, a.impatto);
    dif := public.w_forza_dif(a.vittima, a.bid) * case when (t->>'home')::boolean and public.w_custodita(a.vittima) then 1.3 else 1 end + rf;
    res := public.w_combat(att, dif, 'pvp' || a.id); e := (res->>'esito')::int;
    loot := public.w_bottino(a.vittima, e);
    quote := '{}'::jsonb;
    if e > 0 then
      if a.kind = 'alleanza' then
        -- il bottino diviso secondo il contributo; il resto delle divisioni va al primo
        tot := greatest(0.1, (select sum((y->>'c')::numeric) from jsonb_array_elements(sq->'membri') y)); resto := loot;
        for x in select * from jsonb_array_elements(sq->'membri') loop
          q := '{}'::jsonb;
          foreach r in array array['legno','cibo','carb','mattoni'] loop
            v := floor((loot->>r)::int * (x->>'c')::numeric / tot)::int; q := q || jsonb_build_object(r, v);
            resto := jsonb_set(resto, array[r], to_jsonb((resto->>r)::int - v));
          end loop;
          quote := quote || jsonb_build_object(x->>'u', q);
        end loop;
        x := sq->'membri'->0;
        quote := jsonb_set(quote, array[x->>'u'], (select jsonb_object_agg(kk, (quote->(x->>'u')->>kk)::int + (resto->>kk)::int) from unnest(array['legno','cibo','carb','mattoni']) kk));
      else
        quote := jsonb_build_object(a.attaccante::text, loot);
      end if;
      for u in select (jsonb_object_keys(quote))::uuid loop
        q := quote->(u::text);
        perform public.w_wallet(u);
        update public.world_wallet set legno = legno + (q->>'legno')::int, cibo = cibo + (q->>'cibo')::int, carb = carb + (q->>'carb')::int,
          mattoni = mattoni + (q->>'mattoni')::int where user_id = u;
        if (q->>'mattoni')::int > 0 then insert into public.world_log(user_id, delta, reason, seen) values (u, (q->>'mattoni')::int, 'Bottino di un attacco', false); end if;
      end loop;
      dn := (k->'danni'->>e)::int;
      if a.casa_vera then update public.world_homes set danno = least((k->>'danni_max')::int, danno + dn) where user_id = a.vittima;
      else update public.world_buildings set danno = least((k->>'danni_max')::int, danno + dn) where building_id = a.bid; end if;
    else
      dn := 0;
      for h in select helper from public.world_attacchi_rinforzi where attacco_id = a.id and arrivo <= a.impatto loop
        perform public.w_wallet(h.helper);
        update public.world_wallet set cibo = cibo + (k->>'rinf_premio_cibo')::int where user_id = h.helper;
        perform public.w_xp(h.helper, (k->>'rinf_xp')::int);
        perform public.w_feed_add('pvp_difeso', a.vittima, h.helper, null, null, a.id || '|' || public.w_nick(a.attaccante));
      end loop;
    end if;
    update public.world_attacchi set stato = 'risolto', esito = res || jsonb_build_object('att', att, 'dif', dif, 'rinf', rf,
      'rinf_n', (select count(*) from public.world_attacchi_rinforzi where attacco_id = a.id and arrivo <= a.impatto), 'loot', loot, 'danno', dn, 'quote', quote,
      'squadra', case when a.kind = 'alleanza' then sq->'membri' end) where id = a.id;
    if a.kind = 'alleanza' then
      for x in select * from jsonb_array_elements(sq->'membri') loop
        perform public.w_feed_add('pvp_esito', (x->>'u')::uuid, a.vittima, null, null, a.id || '|' || e || '|' || 'dif');
      end loop;
    else
      perform public.w_feed_add('pvp_esito', a.attaccante, a.vittima, null, null, a.id || '|' || e || '|' || 'dif');
    end if;
    perform public.w_feed_add('pvp_esito', a.vittima, a.attaccante, null, null, a.id || '|' || e || '|' || 'att');
    n := n + 1;
  end loop;
  return n;
end $$;

--
-- Name: w_attacco_no(uuid, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_attacco_no(p_me uuid, p_t jsonb) RETURNS text
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare k jsonb := public.w_pvp_cfg(); o uuid; last timestamptz;
begin
  if p_t is null then return 'Qui non abita nessuno'; end if;
  o := (p_t->>'owner')::uuid;
  if o = p_me then return 'È casa tua'; end if;
  if public.w_alleati_veri(p_me, o) then return 'È un tuo alleato: tra alleati non ci si attacca'; end if;
  if public.w_scudo_pvp(o) then return 'È appena arrivato: ha lo scudo del nuovo arrivato (3 giorni)'; end if;
  if not (p_t->>'home')::boolean and exists (select 1 from public.world_buildings where building_id = p_t->>'bid' and caduta_at is not null) then
    return 'È già crollata: aspetta che la ripari o che passi a chi l’ha abbattuta'; end if;
  if public.w_lvl_of(o) < public.w_lvl_of(p_me) - 3 then return 'È molto più debole di te: è protetto'; end if;
  if exists (select 1 from public.world_attacchi where (attaccante = p_me or p_me = any(coalesce(squadra, '{}'))) and bid = p_t->>'bid' and stato = 'viaggio') then
    return 'La tua squadra è già in viaggio verso questa casa'; end if;
  if exists (select 1 from public.world_raduni r join public.world_raduni_membri m on m.raduno_id = r.id where m.user_id = p_me and r.bid = p_t->>'bid' and r.stato = 'raduno') then
    return 'Sei già nel raduno contro questa casa'; end if;
  select max(partenza) into last from public.world_attacchi where (attaccante = p_me or p_me = any(coalesce(squadra, '{}'))) and vittima = o and stato <> 'annullato';
  if last > now() - make_interval(hours => (k->>'coppia_ore')::int) then
    return format('L’hai già attaccato: riprova fra %s ore', ceil(extract(epoch from (last + make_interval(hours => (k->>'coppia_ore')::int) - now())) / 3600)); end if;
  if exists (select 1 from public.world_attacchi where vittima = o and stato = 'risolto' and (esito->>'esito')::int > 0 and impatto > now() - make_interval(hours => (k->>'scudo_ore')::int)) then
    return 'È appena stato saccheggiato: riprova fra qualche ora'; end if;
  if (select count(*) from public.world_attacchi where vittima = o and stato = 'risolto' and (esito->>'esito')::int > 0 and impatto > now() - interval '24 hours') >= (k->>'max_sconfitte')::int then
    return 'Oggi ha già perso troppe volte: lascialo respirare'; end if;
  if (select count(*) from public.world_attacchi where attaccante = p_me and kind = 'pvp' and (partenza at time zone 'Europe/Rome')::date = (now() at time zone 'Europe/Rome')::date)
     + (select count(*) from public.world_raduni_membri m join public.world_raduni r on r.id = m.raduno_id where m.user_id = p_me and r.stato <> 'annullato'
          and (m.joined_at at time zone 'Europe/Rome')::date = (now() at time zone 'Europe/Rome')::date) >= (k->>'max_attacchi')::int then
    return format('Oggi hai già fatto %s attacchi', k->>'max_attacchi'); end if;
  return null;
end $$;

--
-- Name: w_attack3(text, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_attack3(p_slot text, p_bid text, p_lvl integer) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with v as (select least(greatest(p_lvl,1),30) as wl, public.w_slope(p_bid) as s, public.w_wxev(p_bid,p_slot) as ev,
                    coalesce(nullif(right(p_slot,2),'')::int, 21) as hh, get_byte(decode(md5(p_slot || p_bid), 'hex'), 0) % 50 as r)
  select (round((30 + 2*v.wl + v.r) * public.w_zm('walker', v.s, v.ev, v.hh) * (1 - 0.06*least(public.w_defe(p_bid,'trappole'),3)))
          + coalesce((select sum(t.base * (1 + 0.03*v.wl) * public.w_zm(t.k, v.s, v.ev, v.hh)
                                 * (1 - 0.3*least(public.w_defe(p_bid, t.dk),3)) * (1 - 0.15*least(public.w_defe(p_bid, t.dk2),3)))
                      from public.w_ztypes() t where v.wl >= t.minl), 0))::int
  from v;
$$;

--
-- Name: w_attivita(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_attivita(p_user uuid) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select count(distinct (l.created_at at time zone 'Europe/Rome')::date)::int from public.world_log l
  where l.user_id = p_user and l.created_at > now() - interval '30 days'; $$;

--
-- Name: w_avvisi_cfg(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_avvisi_cfg() RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object('casa_km', 3, 'vicino_m', 1000, 'pos_min', 30, 'pos_acc_m', 100, 'lente_m', 60, 'lente_acc_max', 30,
    'molt_min', 0.8, 'molt_max', 1.4); $$;

--
-- Name: w_azione(uuid, text, double precision, double precision, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_azione(me uuid, p_bid text, p_lat double precision, p_lon double precision, p_kind text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare t json; tipo text; own uuid; tb text; la double precision; lo double precision; w public.world_wallet; nid text := public.w_slot_id(public.w_next_slot(now()));
  d double precision; mz text; mzp text; carb int; eta int; sid text; pp int; why text; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD'); somma int;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  t := public.w_target(p_bid, p_lat, p_lon); tipo := t->>'tipo';
  if tipo = 'none' then return json_build_object('ok',false,'msg','Qui non c''è niente da assaltare o difendere'); end if;
  tb := t->>'bid'; own := (t->>'owner')::uuid; la := (t->>'lat')::double precision; lo := (t->>'lon')::double precision;
  w := public.w_wallet(me);
  if p_kind = 'assi' then
    if tipo = 'pres' and own is null then return json_build_object('ok',false,'tipo',tipo,'msg','Il presidio è libero: occupalo prima'); end if;
    if own <> me and not public.w_are_allies(me, own) then return json_build_object('ok',false,'tipo',tipo,'msg','Le assi si inchiodano solo sulle tue case e su quelle degli alleati'); end if;
    somma := coalesce((select sum(pts) from public.world_assalti where bid = t->>'bid' and slot_id = nid and kind = 'assi'), 0);
    if somma >= 18 then return json_build_object('ok',false,'tipo',tipo,'msg','Già 3 file di assi per questa orda (+18)'); end if;
    if w.legno < 20 then return json_build_object('ok',false,'tipo',tipo,'msg','Servono 🪵 20 di legno (lo danno parchi e campi sportivi tenuti, le orde rette e l''accesso del giorno)'); end if;
    return json_build_object('ok',true,'tipo',tipo,'bid',tb,'owner',own,'slot',nid,'pts',6,'legno',20,'somma',somma);
  end if;
  if own is null then return json_build_object('ok',false,'tipo',tipo,'msg','Non lo tiene nessuno'); end if;
  d := public.w_dist_pt(me, la, lo);
  if d is null then return json_build_object('ok',false,'tipo',tipo,'msg','Serve una tua casa nel mondo'); end if;
  mzp := public.w_mezzo(me); mz := public.w_mz_eff(me, d); carb := public.w_mz_carb(mz, d);
  if p_kind = 'atk' then
    if own = me then return json_build_object('ok',false,'tipo',tipo,'msg','È tua'); end if;
    if tipo = 'home' and public.w_custodita(own) then return json_build_object('ok',false,'tipo',tipo,'msg','Casa vera custodita: chi ci abita è passato da lì negli ultimi 7 giorni. È intoccabile'); end if;
    if public.w_are_allies(me, own) then return json_build_object('ok',false,'tipo',tipo,'msg','È di un tuo alleato: puoi solo difenderla'); end if;
    if public.w_shielded(own) then return json_build_object('ok',false,'tipo',tipo,'msg','È di un nuovo arrivato: 15 giorni di scudo'); end if;
    if public.w_lvl_of(own) < public.w_lvl_of(me) - 3 then return json_build_object('ok',false,'tipo',tipo,'msg','È molto più debole di te: è protetto'); end if;
    if exists (select 1 from public.world_assalti where bid = t->>'bid' and user_id = me and slot_id >= nid and kind = 'atk') then
      return json_build_object('ok',false,'tipo',tipo,'msg','La tua squadra è già in viaggio'); end if;
    if coalesce((w.caps->>('assalti:' || day))::int,0) >= 3 then return json_build_object('ok',false,'tipo',tipo,'msg','Oggi hai già fatto 3 assalti'); end if;
    pp := public.w_atk_b(me, mz, tb);
  elsif p_kind = 'aiuto' then
    if own = me then return json_build_object('ok',false,'tipo',tipo,'msg','È tua: inchioda le assi o chiedi agli alleati'); end if;
    if not public.w_are_allies(me, own) then return json_build_object('ok',false,'tipo',tipo,'msg','Si difendono solo gli alleati'); end if;
    if exists (select 1 from public.world_assalti where bid = t->>'bid' and user_id = me and slot_id >= nid and kind = 'aiuto') then
      return json_build_object('ok',false,'tipo',tipo,'msg','Sei già in viaggio per difenderla'); end if;
    pp := public.w_mz_help(mz) + public.w_dot(me);
  else return json_build_object('ok',false,'msg','Azione non valida'); end if;
  if d > least(20, public.w_mz_range(mz)) then
    why := 'È a ' || round(d::numeric,1) || ' km: ' || public.w_mz_nome(mz) || ' arrivi fino a ' || least(20, public.w_mz_range(mz)) || ' km'
      || case when mz <> mzp then ' (per andare ' || public.w_mz_nome(mzp) || ' servono ⛽ ' || public.w_mz_carb(mzp, d) || ', ne hai ' || w.carb || ')' when d > 20 then '' else '. Un mezzo più veloce in Bottega' end;
    return json_build_object('ok',false,'tipo',tipo,'msg',why,'dist_km',round(d::numeric,1),'mezzo',mz); end if;
  if p_kind = 'atk' and w.cibo < 10 then return json_build_object('ok',false,'tipo',tipo,'msg','Servono 🥫 10 di cibo per la squadra'); end if;
  eta := ceil(d / public.w_mz_speed(mz) * 60); sid := public.w_slot_id(public.w_next_slot(now() + make_interval(mins => eta)));
  return json_build_object('ok',true,'tipo',tipo,'bid',tb,'owner',own,'dist_km',round(d::numeric,1),'mezzo',mz,'mezzo_pieno',mzp,'carb',carb,
    'cibo',case when p_kind = 'atk' then 10 else 0 end,'eta_min',eta,'slot',sid,'in_tempo',sid = nid,'pts',pp);
end $$;

--
-- Name: w_bad(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_bad(p_text text) RETURNS boolean
    LANGUAGE sql IMMUTABLE
    AS $$
  select lower(p_text) ~ '(porc[oa] ?(dio|madonna)|dio ?(cane|porco|maiale|boia)|madonna ?(puttana|troia)|\mnegr[oaie]\M|\mfroc[io]|ricchion|\mterron[ei]\M|ti ammazzo|ti uccido|ti sgozzo|ti vengo a prendere|ammazzati|\mpedofil|\mstupr|\mnazist)';
$$;

--
-- Name: w_basi(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_basi(p_user uuid) RETURNS SETOF text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select split_part(split_part(h.building_id, '#', 1), '~', 1) from public.world_homes h where h.user_id = p_user and h.status in ('home', 'pending')
  union select split_part(b.building_id, '~', 1) from public.world_buildings b where b.owner = p_user; $$;

--
-- Name: w_bersaglio(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_bersaglio(p_user uuid, p_bid text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare h public.world_homes; b public.world_buildings;
begin
  if p_bid is not null then
    select * into h from public.world_homes where building_id = p_bid limit 1;
    if h.user_id is not null then return jsonb_build_object('owner', h.user_id, 'bid', h.building_id, 'home', true, 'lat', h.lat, 'lon', h.lon, 'label', 'casa di @' || public.w_nick(h.user_id)); end if;
    select * into b from public.world_buildings where building_id = p_bid;
    if b.owner is not null then return jsonb_build_object('owner', b.owner, 'bid', b.building_id, 'home', false, 'lat', b.lat, 'lon', b.lon, 'label', 'casa comprata di @' || public.w_nick(b.owner)); end if;
    return null;
  end if;
  select * into h from public.world_homes where user_id = p_user;
  if h.user_id is null then return null; end if;
  return jsonb_build_object('owner', h.user_id, 'bid', h.building_id, 'home', true, 'lat', h.lat, 'lon', h.lon, 'label', 'casa di @' || public.w_nick(h.user_id));
end $$;

--
-- Name: w_boost(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_boost(p_user uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce(public.w_lvl_of(p_user) < public.w_median_near(p_user), false);
$$;

--
-- Name: w_boss_cella(double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_boss_cella(p_lat double precision, p_lon double precision) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  select floor(p_lat / 0.25)::int || ':' || floor(p_lon / 0.35)::int; $$;

--
-- Name: world_boss; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_boss (
    id bigint NOT NULL,
    cella text NOT NULL,
    settimana text NOT NULL,
    tipo text NOT NULL,
    nome text NOT NULL,
    ic text NOT NULL,
    hp0 integer NOT NULL,
    hp integer NOT NULL,
    end_at timestamp with time zone NOT NULL,
    caduto_at timestamp with time zone
);

--
-- Name: w_boss_di(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_boss_di(p_user uuid) RETURNS public.world_boss
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare h public.world_homes; c text; sett text := public.w_boss_settimana(); b public.world_boss; n int; t record; fine timestamptz;
begin
  select * into h from public.world_homes where user_id = p_user;
  if h.user_id is null then return null; end if;
  c := public.w_boss_cella(h.lat, h.lon);
  select * into b from public.world_boss where cella = c and settimana = sett;
  if b.id is not null then return b; end if;
  select count(*) into n from public.world_homes x where public.w_boss_cella(x.lat, x.lon) = c;
  select * into t from public.w_boss_tipi() x order by md5(c || sett || x.k) limit 1;
  fine := ((date_trunc('week', now() at time zone 'Europe/Rome') + interval '7 days') at time zone 'Europe/Rome');
  insert into public.world_boss(cella, settimana, tipo, nome, ic, hp0, hp, end_at)
    values (c, sett, t.k, t.nome, t.ic, least(4000, 300 + 150 * n), least(4000, 300 + 150 * n), fine)
    on conflict (cella, settimana) do nothing;
  select * into b from public.world_boss where cella = c and settimana = sett;
  return b;
end $$;

--
-- Name: w_boss_molt(uuid, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_boss_molt(p_user uuid, p_boss bigint) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select least(2, 1 + 0.25 * count(distinct c.user_id)) from public.world_boss_colpi c
  where c.boss_id = p_boss and c.danno > 0 and c.user_id <> p_user and c.user_id in (select public.w_allies_of(p_user))
    and (c.start_at at time zone 'Europe/Rome')::date = (now() at time zone 'Europe/Rome')::date; $$;

--
-- Name: w_boss_settimana(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_boss_settimana() RETURNS text
    LANGUAGE sql STABLE
    AS $$
  select to_char(now() at time zone 'Europe/Rome', 'IYYY-IW'); $$;

--
-- Name: w_boss_tipi(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_boss_tipi() RETURNS TABLE(k text, nome text, ic text)
    LANGUAGE sql IMMUTABLE
    AS $$
  values ('gigante','Il Gigante di fango','👹'),('abominio','L’Abominio','🐙'),('colosso','Il Colosso','🦍'),('conte','Il Conte dei morti','🧛'),('regina','La Regina dell’orda','👸'); $$;

--
-- Name: w_bottino(uuid, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_bottino(p_vittima uuid, p_esito integer) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare k jsonb := public.w_pvp_cfg(); w public.world_wallet; pc numeric; out jsonb := '{}'::jsonb; r text; val int; prot int; prend int;
begin
  if coalesce(p_esito, 0) <= 0 then return jsonb_build_object('legno',0,'cibo',0,'carb',0,'mattoni',0); end if;
  pc := (k->'perc'->>p_esito)::numeric; w := public.w_wallet(p_vittima);
  foreach r in array array['legno','cibo','carb','mattoni'] loop
    val := case r when 'legno' then w.legno when 'cibo' then w.cibo when 'carb' then w.carb else w.mattoni end;
    prot := greatest((k->'prot_min'->>r)::int, floor(val * (k->>'prot_pct')::numeric)::int);
    prend := least((k->'cap'->>r)::int, floor(greatest(0, val - prot) * pc)::int);
    out := out || jsonb_build_object(r, prend);
  end loop;
  update public.world_wallet set legno = legno - (out->>'legno')::int, cibo = cibo - (out->>'cibo')::int, carb = carb - (out->>'carb')::int,
    mattoni = mattoni - (out->>'mattoni')::int where user_id = p_vittima;
  if (out->>'mattoni')::int > 0 then insert into public.world_log(user_id, delta, reason, seen) values (p_vittima, -(out->>'mattoni')::int, 'Scorte perse in un attacco', false); end if;
  return out;
end $$;

--
-- Name: w_cadute_tick(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_cadute_tick() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare k jsonb := public.w_pvp_cfg(); b public.world_buildings; refund int; n int := 0;
begin
  for b in select * from public.world_buildings where caduta_at is not null and caduta_at < now() - make_interval(hours => (k->>'caduta_ore')::int)
           and not exists (select 1 from public.world_cantieri c where c.bid = building_id and c.stato = 'lavori')
           order by caduta_at limit 50 for update skip locked loop
    refund := round(0.5 * (coalesce(b.paid, 0) + coalesce(b.upgrades, 0)));
    if b.owner is not null and refund > 0 then
      update public.world_wallet set mattoni = mattoni + refund where user_id = b.owner;
      insert into public.world_log(user_id, delta, reason, ref, seen) values (b.owner, refund, 'Casa crollata e non riparata: ti torna metà della spesa', b.building_id, false);
    end if;
    if b.caduta_da is not null and b.caduta_da <> coalesce(b.owner, '00000000-0000-0000-0000-000000000000'::uuid)
       and (select count(*) from public.world_buildings x where x.owner = b.caduta_da) < public.w_max(public.w_lvl_of(b.caduta_da)) then
      update public.world_buildings set owner = b.caduta_da, paid = 0, upgrades = 0, bought_at = now(), integrita = (k->>'integ_conquista')::int,
        danno = 0, caduta_at = null, caduta_da = null where building_id = b.building_id;
      perform public.w_feed_add('conquista', b.caduta_da, b.owner, b.lat, b.lon, 'casa');
    else
      update public.world_buildings set owner = null, paid = 0, upgrades = 0, bought_at = null, integrita = 100, danno = 0, caduta_at = null, caduta_da = null
        where building_id = b.building_id;
      if b.owner is not null then perform public.w_feed_add('casa_libera', b.owner, b.owner, b.lat, b.lon, b.building_id); end if;
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;

--
-- Name: w_cambio_cfg(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_cambio_cfg() RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object(
    'valori', jsonb_build_object('gemme', 300, 'cibo', 30, 'legno', 30, 'carb', 36, 'mattoni', 20),
    'comm', 30, 'comm_mercante', 4, 'comm_min', 10,
    'max_gemme', 200, 'max_altro', 5000); $$;

--
-- Name: w_cambio_comm(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_cambio_comm(p_user uuid) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select public.w_prog_tab('merc_comm', public.w_ab_liv(coalesce((select abil from public.world_superstite where user_id = p_user), '{}'::jsonb), 'mercante'))::int; $$;

--
-- Name: w_canon(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_canon(p_bid text, p_lat double precision, p_lon double precision) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with v as (select coalesce(
    (select b.building_id from public.world_buildings b where b.building_id = split_part(p_bid,'#',1)),
    (select x.bid from (
       select b.building_id as bid, public.w_km(p_lat,p_lon,b.lat,b.lon) as d from public.world_buildings b
        where position('#' in b.building_id) = 0 and position('~' in b.building_id) = 0
          and b.lat between p_lat-0.00005 and p_lat+0.00005 and b.lon between p_lon-0.00007 and p_lon+0.00007
       union all
       select split_part(h.building_id,'#',1), public.w_km(p_lat,p_lon,h.lat,h.lon) from public.world_homes h
        where h.lat between p_lat-0.00005 and p_lat+0.00005 and h.lon between p_lon-0.00007 and p_lon+0.00007
     ) x where x.d <= 0.004 order by x.d limit 1),
    split_part(p_bid,'#',1)) as b)
  select case when exists (select 1 from public.world_buildings w where w.building_id = v.b and w.owner is not null) then v.b
              else coalesce(public.w_cx_base(p_lat, p_lon), v.b) end from v; $$;

--
-- Name: w_cantieri_tick(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_cantieri_tick() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare c public.world_cantieri; n int := 0;
begin
  for c in select * from public.world_cantieri where stato = 'lavori' and fine <= now() order by fine limit 100 for update skip locked loop
    if c.tipo = 'potenzia' then
      insert into public.world_defs(building_id, kind, level) values (c.bid, c.def_kind, c.def_level)
        on conflict (building_id, kind) do update set level = greatest(public.world_defs.level, excluded.level);
    elsif c.tipo = 'restaura' then
      update public.world_defs set danno = 0 where building_id = c.bid and kind = c.def_kind;
    elsif c.home then update public.world_homes set danno = 0 where user_id = c.user_id;
    else update public.world_buildings set danno = 0, integrita = 100, caduta_at = null, caduta_da = null where building_id = c.bid and owner = c.user_id; end if;
    update public.world_cantieri set stato = 'finito' where id = c.id;
    perform public.w_feed_add('cantiere_ok', c.user_id, c.user_id, null, null, c.bid || '|' || case when c.home then 'casa' else 'comprata' end || '|' || c.tipo || '|' || coalesce(c.def_kind, ''));
    n := n + 1;
  end loop;
  return n;
end $$;

--
-- Name: w_casa_etichetta(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_casa_etichetta(p_user uuid, p_bid text) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce(n.nome, case when exists (select 1 from public.world_homes h where h.user_id = p_user and h.building_id = p_bid)
                               then 'Casa tua' else 'Casa comprata' end)
         || coalesce(' · ' || n.localita, '')
  from (select 1) x left join public.world_case_nomi n on n.user_id = p_user and n.bid = p_bid; $$;

--
-- Name: w_casa_extra(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_casa_extra(p_bid text, p_slot text) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select (least(18, coalesce(sum(pts) filter (where kind = 'assi'), 0)) + least(24, coalesce(sum(pts) filter (where kind = 'aiuto'), 0)) + least(10, coalesce(sum(pts) filter (where kind = 'gioco'), 0))
        - least(40, coalesce(sum(pts) filter (where kind = 'atk'), 0)))::int
       + public.w_squadra_pts(p_bid)   -- 065: i compagni che dormono qui
  from public.world_assalti where bid = p_bid and slot_id = p_slot; $$;

--
-- Name: w_casa_manca_tick(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_casa_manca_tick() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare n int;
begin
  insert into public.world_feed(kind, actor, target, info)
    select 'casa_manca', null, p.user_id, null from public.profili_pubblici p
    where p.indice is not null
      and exists (select 1 from auth.users u where u.id = p.user_id)
      and not exists (select 1 from public.world_homes h where h.user_id = p.user_id)
      and not exists (select 1 from public.world_feed f where f.target = p.user_id and f.kind = 'casa_manca' and f.created_at > now() - interval '3 days');
  get diagnostics n = row_count;
  return n;
end $$;

--
-- Name: w_casa_mia(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_casa_mia(p_user uuid, p_bid text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists (select 1 from public.world_homes where user_id = p_user and building_id = p_bid)
      or exists (select 1 from public.world_buildings where owner = p_user and building_id = p_bid); $$;

--
-- Name: w_casa_pt(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_casa_pt(p_user uuid, p_bid text) RETURNS TABLE(lat double precision, lon double precision)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select x.lat, x.lon from (
    select h.lat, h.lon, 0 as o from public.world_homes h where h.user_id = p_user and h.building_id = p_bid and h.status in ('home','pending')
    union all
    select b.lat, b.lon, 1 from public.world_buildings b where b.owner = p_user and b.building_id = p_bid) x
  order by x.o limit 1; $$;

--
-- Name: w_casa_singola(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_casa_singola(p_bid text, p_lat double precision, p_lon double precision) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists (select 1 from public.world_homes h where h.status in ('home','pending') and h.kind_set and h.kind = 'casa'
                   and (split_part(h.building_id,'#',1) = p_bid or public.w_km(h.lat,h.lon,p_lat,p_lon) < 0.025))
     and not exists (select 1 from public.world_homes h where h.status in ('home','pending') and h.kind in ('condominio','residence')
                   and (split_part(h.building_id,'#',1) = p_bid or public.w_km(h.lat,h.lon,p_lat,p_lon) < 0.025)); $$;

--
-- Name: w_casa_vicina_km(uuid, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_casa_vicina_km(p_user uuid, p_lat double precision, p_lon double precision) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select min(public.w_km(p_lat, p_lon, x.lat, x.lon))::numeric from (
    select h.lat, h.lon from public.world_homes h where h.user_id = p_user and h.lat is not null
    union all select b.lat, b.lon from public.world_buildings b where b.owner = p_user and b.lat is not null) x; $$;

--
-- Name: w_case_letti(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_case_letti(p_user uuid) RETURNS TABLE(bid text, vera boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select h.building_id, true from public.world_homes h where h.user_id = p_user and h.status in ('home','pending')
  union all
  select b.building_id, false from public.world_buildings b where b.owner = p_user and b.caduta_at is null; $$;

--
-- Name: w_case_possedute(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_case_possedute(p_user uuid) RETURNS TABLE(bid text)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select h.building_id from public.world_homes h where h.user_id = p_user and h.status in ('home','pending')
  union
  select b.building_id from public.world_buildings b where b.owner = p_user; $$;

--
-- Name: w_case_tutte(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_case_tutte() RETURNS TABLE(user_id uuid, bid text, lat double precision, lon double precision)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select h.user_id, h.building_id, h.lat, h.lon from public.world_homes h
  union all select b.owner, b.building_id, b.lat, b.lon from public.world_buildings b where b.owner is not null; $$;

--
-- Name: w_cella(double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_cella(p_lat double precision, p_lon double precision) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  select floor(p_lat / 0.05)::int || ':' || floor(p_lon / 0.07)::int; $$;

--
-- Name: w_cleanup(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_cleanup() RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare r record;
begin
  for r in select b.* from public.world_buildings b
     where b.owner is not null and not exists (select 1 from public.profili_pubblici p where p.user_id = b.owner and p.seen_at > now() - interval '30 days')
       and coalesce(b.bought_at, now()) < now() - interval '30 days' limit 50 loop
    perform public.w_pay(r.owner, ((r.paid + r.upgrades) / 2), 'Casa liberata per inattività: rimborso 50%', r.building_id);
    update public.world_buildings set owner = null, paid = 0, bought_at = null where building_id = r.building_id;
  end loop;
end $$;

--
-- Name: w_coinq(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_coinq(p_a uuid, p_b uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce(p_a <> p_b and exists (select 1 from public.world_homes a, public.world_homes b where a.user_id = p_a and b.user_id = p_b
    and (a.building_id = b.building_id
         or (public.w_km(a.lat,a.lon,b.lat,b.lon) < 0.025 and a.kind <> 'condominio' and b.kind <> 'condominio'))), false); $$;

--
-- Name: w_comb_bonus(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_comb_bonus(p_user uuid) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select public.w_prog_tab('comb_pct', coalesce((select public.w_ab_liv(s.abil, 'combattente') from public.world_superstite s where s.user_id = p_user), 0)) / 100.0; $$;

--
-- Name: w_combat(numeric, numeric, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_combat(p_att numeric, p_dif numeric, p_seed text) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  with c as (select public.w_pvp_cfg() as k),
  v as (select k, (abs(hashtext(p_seed)) % 2001 - 1000) / 1000.0 * (k->>'caso')::numeric as x from c),
  r as (select k, x, round(p_att * (1 + x) / greatest(1, p_dif), 3) as r from v)
  select jsonb_build_object('r', r, 'caso', round(x, 3),
    'esito', case when r < (k->'soglie'->>0)::numeric then 0 when r < (k->'soglie'->>1)::numeric then 1 when r < (k->'soglie'->>2)::numeric then 2 else 3 end) from r; $$;

--
-- Name: w_comp_forza(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_comp_forza(p_user uuid) RETURNS integer
    LANGUAGE sql STABLE
    AS $$
  select (public.w_squadra_cfg()->>'forza_difensore')::int; $$;

--
-- Name: w_comp_perdi(bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_comp_perdi(p_id bigint, p_motivo text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare c public.world_compagni;
begin
  delete from public.world_compagni where id = p_id returning * into c;
  if c.id is null then return; end if;
  insert into public.world_compagni_persi(compagno_id, user_id, motivo, dati) values (c.id, c.user_id, p_motivo, to_jsonb(c));
  update public.world_squadra set persi = persi || jsonb_build_array(jsonb_build_object('nome', c.nome, 'motivo', p_motivo, 'spec', c.spec))
   where user_id = c.user_id;
end $$;

--
-- Name: w_comp_val(numeric, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_comp_val(p_salute numeric, p_forza numeric) RETURNS numeric
    LANGUAGE sql IMMUTABLE
    AS $$
  select p_forza * greatest(0, least(100, coalesce(p_salute, 0))) / 100.0; $$;

--
-- Name: w_compagno_nuovo(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_compagno_nuovo(p_user uuid) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: w_condo_admin(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_condo_admin(p_ckey text) RETURNS uuid
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select g.user_id from public.world_condo_gifts g where g.ckey = p_ckey and g.created_at > now() - interval '30 days' and g.user_id is not null
  group by g.user_id order by sum(g.amount) desc, g.user_id limit 1; $$;

--
-- Name: w_condo_bonus(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_condo_bonus(p_user uuid) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ select 0; $$;

--
-- Name: w_condo_edif(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_condo_edif(p_bid text, p_lat double precision, p_lon double precision) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select case when exists (select 1 from public.world_unita u where u.base = p_bid and u.n < 2) then false
              when exists (select 1 from public.world_unita u where u.base = p_bid and u.n >= 2) then true else (
  exists (select 1 from public.world_homes h where h.status in ('home','pending') and h.kind in ('condominio','residence')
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
                  or (m.b in ('yes','residential','') and (m.lv >= 3 or (m.lv in (0, 2) and public.w_geo_area(s.val) >= 200)))
                  -- 068: molte palazzine sono segnate "house" senza piani: grande pianta = condominio
                  or (m.b in ('house','detached') and ((m.lv <> 1 and public.w_geo_area(s.val) >= 250) or public.w_geo_area(s.val) >= 400))
                  or m.b in ('terrace','semidetached_house'))  -- 068: schiera e bifamiliare sono sempre più case
             and s.k in (select to_char(round((p_lat + dy * 0.00001)::numeric, 5), 'FM9990.00000') || '_' || to_char(round((p_lon + dx * 0.00001)::numeric, 5), 'FM9990.00000')
                           from generate_series(-3, 3) dy, generate_series(-3, 3) dx))))) end; $$;

--
-- Name: w_condo_griglia(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_condo_griglia(p_bid text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare g jsonb; area numeric := 0; piani int := 3; n int; la double precision; lo double precision; u public.world_unita; nm int; mq int := 100; tp text := 'condominio';
begin
  -- 067: numero di case già deciso (dalla mappa: civici e casette dello stesso complesso; o da chi ci abita)
  select * into u from public.world_unita where base = p_bid;
  select count(*) into nm from public.world_complessi where base = p_bid;
  if u.base is not null and u.n >= 2 then
    return json_build_object('n', u.n, 'piani', null, 'area', null, 'stima', false, 'fonte', u.fonte, 'tipo', case when nm > 1 then 'complesso' else u.tipo end, 'membri', nm);
  end if;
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
    if coalesce(g->'main'->>'b', '') in ('house','detached','semidetached_house','terrace','bungalow') then mq := 120; tp := case when g->'main'->>'b' in ('terrace','semidetached_house') then 'villette' else 'condominio' end; end if;
    piani := case when coalesce((g->'main'->>'lv')::int, 0) > 0 then least((g->'main'->>'lv')::int, 30) else case when mq = 120 then 2 else 3 end end;  -- 068: villette senza piani = 2
  end if;
  if coalesce(area, 0) >= 30 then n := greatest(2, least(120, floor(area * piani / mq)::int));
    if g->'main'->>'b' = 'semidetached_house' then n := 2; end if;
  else n := 6; end if;
  return json_build_object('n', n, 'piani', piani, 'area', round(coalesce(area, 0)), 'stima', coalesce(area, 0) < 30, 'fonte', 'stima', 'tipo', tp, 'membri', 1);
end $$;

--
-- Name: w_condo_key(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_condo_key(p_user uuid) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select min(split_part(o.building_id,'#',1)) from public.world_homes m join public.world_homes o
    on o.kind = 'condominio' and (split_part(o.building_id,'#',1) = split_part(m.building_id,'#',1) or public.w_km(o.lat,o.lon,m.lat,m.lon) < 0.025)
  where m.user_id = p_user and m.kind = 'condominio';
$$;

--
-- Name: w_condo_vicini(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_condo_vicini(p_a uuid, p_b uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ select false; $$;

--
-- Name: w_cuori(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_cuori(p_user uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: w_cuori_cfg(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_cuori_cfg() RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object('base', 3, 'ogni_gradi', 5, 'max', 6, 'ricarica_min', 30, 'gemme_cuore', 2); $$;

--
-- Name: w_cuori_usa(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_cuori_usa(p_user uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare c jsonb := public.w_cuori(p_user);
begin
  if (c->>'cuori')::int <= 0 then return; end if;
  update public.world_superstite set cuori = (c->>'cuori')::int - 1, cuori_at = coalesce(cuori_at, now()) where user_id = p_user;
end $$;

--
-- Name: w_custodita(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_custodita(p_user uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce((select h.status = 'pending' or coalesce(h.presente_at, now()) > now() - interval '7 days' from public.world_homes h where h.user_id = p_user), true); $$;

--
-- Name: w_cx_base(double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_cx_base(p_lat double precision, p_lon double precision) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select c.base from public.world_complessi c
   where c.lat between p_lat - 0.0001 and p_lat + 0.0001 and c.lon between p_lon - 0.00014 and p_lon + 0.00014
     and public.w_km(c.lat, c.lon, p_lat, p_lon) <= 0.008
   order by public.w_km(c.lat, c.lon, p_lat, p_lon) limit 1; $$;

--
-- Name: w_def(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_def(p_bid text, p_kind text) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce((select level from public.world_defs where building_id = p_bid and kind = p_kind), 0);
$$;

--
-- Name: w_defe(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_defe(p_bid text, p_kind text) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce((select round(level * (100 - danno) / 100.0, 2) from public.world_defs where building_id = p_bid and kind = p_kind), 0); $$;

--
-- Name: w_difese_pct(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_difese_pct(p_bid text) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce(round(sum(level * danno)::numeric / nullif(sum(level), 0))::int, 0) from public.world_defs where building_id = p_bid and level > 0; $$;

--
-- Name: w_difese_stato(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_difese_stato(p_bid text) RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce(json_agg(json_build_object('kind', kind, 'level', level, 'danno', danno,
    'restauro', json_build_object('legno', public.w_restauro_legno(level, danno), 'minuti', public.w_restauro_min(level, danno)),
    'lavori', exists (select 1 from public.world_cantieri c where c.bid = p_bid and c.def_kind = d.kind and c.stato = 'lavori')) order by kind), '[]'::json)
  from public.world_defs d where building_id = p_bid and level > 0; $$;

--
-- Name: w_dist_alleanza(bigint, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_dist_alleanza(p_aid bigint, p_lat double precision, p_lon double precision) RETURNS double precision
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select min(public.w_km(m.lat, m.lon, p_lat, p_lon)) from public.world_alleanze_membri m where m.alleanza_id = p_aid and m.lat is not null; $$;

--
-- Name: w_dist_km(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_dist_km(a uuid, b uuid) RETURNS double precision
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with ca as (select lat, lon from public.w_partenza(a)
              union all select lat, lon from public.world_homes where user_id = a and not exists (select 1 from public.w_partenza(a))
              union all select lat, lon from public.world_buildings where owner = a and not exists (select 1 from public.w_partenza(a))),
       cb as (select lat, lon from public.world_homes where user_id = b union all select lat, lon from public.world_buildings where owner = b)
  select min(public.w_km(ca.lat, ca.lon, cb.lat, cb.lon)) from ca, cb; $$;

--
-- Name: w_dist_pt(uuid, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_dist_pt(p_user uuid, p_lat double precision, p_lon double precision) RETURNS double precision
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce((select public.w_km(q.lat, q.lon, p_lat, p_lon) from public.w_partenza(p_user) q),
    (select min(public.w_km(x.lat, x.lon, p_lat, p_lon)) from (
      select lat, lon from public.world_homes where user_id = p_user union all select lat, lon from public.world_buildings where owner = p_user) x)); $$;

--
-- Name: w_dot(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_dot(p_user uuid) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select least(3, greatest(0, coalesce((select (caps->>'dotazioni')::int from public.world_wallet where user_id = p_user), 0)));
$$;

--
-- Name: w_en_add(uuid, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_en_add(p_user uuid, p_n integer) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare s public.world_superstite;
begin
  if coalesce(p_n,0) <= 0 then return; end if;
  s := public.w_sup(p_user);
  update public.world_superstite set energia = least(public.w_en_max(s.abil) + 5, energia + p_n) where user_id = p_user;
end $$;

--
-- Name: w_en_cfg(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_en_cfg() RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object('cibo_per_energia', 10); $$;

--
-- Name: w_en_max(jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_en_max(p_abil jsonb) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select public.w_prog_tab('res_energia', public.w_ab_liv(p_abil, 'resistenza'))::int; $$;

--
-- Name: w_en_ric(jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_en_ric(p_abil jsonb) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select greatest((public.w_prog_cfg()->>'ric_min_minimo')::int, public.w_prog_tab('res_ric_min', public.w_ab_liv(p_abil, 'resistenza'))::int); $$;

--
-- Name: w_eq(jsonb, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_eq(p_equip jsonb, p_k text) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select least(3, greatest(0, coalesce((p_equip->>p_k)::int, 0))); $$;

--
-- Name: w_esito(numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_esito(p_r numeric) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  with k as (select public.w_pvp_cfg() as c)
  select case when p_r < (c->'soglie'->>0)::numeric then 0 when p_r < (c->'soglie'->>1)::numeric then 1 when p_r < (c->'soglie'->>2)::numeric then 2 else 3 end from k; $$;

--
-- Name: w_esploratori_max(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_esploratori_max(p_user uuid) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select public.w_ab_liv(coalesce((select abil from public.world_superstite where user_id = p_user), '{}'::jsonb), 'esploratore')
       * (public.w_squadra_cfg()->>'esploratori_livello')::int; $$;

--
-- Name: w_eventi_avvisa(bigint, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_eventi_avvisa(p_evento bigint, p_user uuid) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: w_eventi_tick(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_eventi_tick() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: w_evento_crea(double precision, double precision, numeric, numeric, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_evento_crea(p_lat double precision, p_lon double precision, p_rmin numeric, p_rmax numeric, p_gente integer) RETURNS bigint
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: w_evento_esegui(uuid, bigint, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_evento_esegui(p_me uuid, p_id bigint, p_persona boolean) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: w_evento_nuovo(double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_evento_nuovo(p_lat double precision, p_lon double precision) RETURNS bigint
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select public.w_evento_crea(p_lat, p_lon, 0.15, 0.6, 1); $$;

--
-- Name: w_evt_scegli(text, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_evt_scegli(p_cella text, p_sponsor boolean) RETURNS text
    LANGUAGE plpgsql
    AS $$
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

--
-- Name: w_evt_stile(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_evt_stile(p_kind text) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  select case when p_kind in ('cassa','lancio','auto','farmacia') then 'cassa' when p_kind in ('salva','scorta') then 'salva' else 'nido' end; $$;

--
-- Name: w_evt_tema(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_evt_tema(p_cella text) RETURNS integer
    LANGUAGE sql STABLE
    AS $$
  select abs(hashtext(p_cella || ':' || to_char(now() at time zone 'UTC', 'YYYY-MM-DD') || ':' || (extract(hour from now() at time zone 'UTC')::int / 6))) % 5; $$;

--
-- Name: w_feed_add(text, uuid, uuid, double precision, double precision, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_feed_add(p_kind text, p_actor uuid, p_target uuid, p_lat double precision, p_lon double precision, p_info text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare la double precision := p_lat; lo double precision := p_lon;
begin
  if la is null then select h.lat, h.lon into la, lo from public.world_homes h where h.user_id = p_actor; end if;
  insert into public.world_feed(kind, actor, target, lat, lon, info)
    values (p_kind, p_actor, p_target, round(la::numeric,2)::double precision, round(lo::numeric,2)::double precision, p_info);
end $$;

--
-- Name: w_feed_da_fare(text, timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_feed_da_fare(p_kind text, p_at timestamp with time zone) RETURNS boolean
    LANGUAGE sql STABLE
    AS $$
  select p_kind in ('all_voto','all_invito','ally_req','pvp_arrivo','pvp_aiuto','raduno','casa_manca') and p_at > now() - interval '48 hours'; $$;

--
-- Name: w_fort(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_fort(p_bid text) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select case when p_bid like 'pres:%' then 2 * public.w_pres_liv(substr(p_bid, 6), 'torretta')
    else round(public.w_defe(p_bid,'barricate') + public.w_defe(p_bid,'recinto') + public.w_defe(p_bid,'fossato'))::int end; $$;

--
-- Name: w_forza_att(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_forza_att(p_user uuid, p_mz text) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select round(((public.w_pvp_cfg()->>'atk_base')::numeric + (public.w_pvp_cfg()->>'atk_lvl')::numeric * least(greatest(public.w_lvl_of(p_user), 1), 30))
               * (1 + public.w_comb_bonus(p_user)) * public.w_mz_atk(p_mz), 1); $$;

--
-- Name: w_forza_dif(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_forza_dif(p_owner uuid, p_bid text) RETURNS numeric
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare sid text := public.w_slot_id(public.w_next_slot(now())); home boolean; lvl int; d int; base numeric;
begin
  home := exists (select 1 from public.world_homes where user_id = p_owner and building_id = p_bid);
  lvl := coalesce((select level from public.world_buildings where building_id = p_bid), 1);
  d := case when home then coalesce((select danno from public.world_homes where user_id = p_owner), 0) else coalesce((select danno from public.world_buildings where building_id = p_bid), 0) end;
  base := 45 + 12 * greatest(lvl, 1) + case when home then 5 + public.w_condo_bonus(p_owner) else 0 end
        + public.w_upower(p_owner, sid) + public.w_pres_bonus(p_bid, sid) + public.w_casa_extra(p_bid, sid);
  return round(greatest(10, base * (1 + public.w_comb_bonus(p_owner)) - d), 1);
end $$;

--
-- Name: w_gem_cfg(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_gem_cfg() RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object(
    'provvisorio', true,
    -- completa subito: 1 💎 ogni 'min_per_gemma' minuti che mancano (arrotondato in su), minimo 1
    'min_per_gemma', 6, 'subito_min', 1,
    'attacco_min_rimasti', 5,                     -- un attacco accelerato arriva comunque fra almeno 5 minuti
    -- 1 💎 = …
    'cambio', jsonb_build_object('cibo', 10, 'legno', 10, 'carb', 8, 'mattoni', 15),
    'cambio_max', 200,                            -- 💎 massime per singolo cambio
    -- gemme a ogni livello nuovo del superstite: base + per_livello × livello
    'livello_base', 3, 'livello_per', 1,
    'traguardi', jsonb_build_array(
      jsonb_build_object('id','liv5','liv',5,'gemme',20,'nome','Grado 5: Sopravvissuto vero'),
      jsonb_build_object('id','liv10','liv',10,'gemme',50,'nome','Grado 10: Veterano'),
      jsonb_build_object('id','liv15','liv',15,'gemme',80,'nome','Grado 15: Esperto'),
      jsonb_build_object('id','liv20','liv',20,'gemme',120,'nome','Grado 20: Comandante'),
      jsonb_build_object('id','liv30','liv',30,'gemme',200,'nome','Grado 30: Leggenda')),
    'pacchetti', jsonb_build_array(
      jsonb_build_object('id','p1','gemme',60,'prezzo_cent',99),
      jsonb_build_object('id','p2','gemme',330,'prezzo_cent',499),
      jsonb_build_object('id','p3','gemme',700,'prezzo_cent',999),
      jsonb_build_object('id','p4','gemme',1500,'prezzo_cent',1999)),
    'pagamenti_attivi', false); $$;

--
-- Name: w_gem_costo(timestamp with time zone, timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_gem_costo(p_fine timestamp with time zone, p_nuova timestamp with time zone) RETURNS integer
    LANGUAGE sql STABLE
    AS $$
  select greatest((public.w_gem_cfg()->>'subito_min')::int,
    ceil(greatest(0, extract(epoch from p_fine - p_nuova) / 60.0) / (public.w_gem_cfg()->>'min_per_gemma')::numeric)::int); $$;

--
-- Name: w_gem_usi(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_gem_usi() RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object('scudo', 20, 'nebbia', 15, 'sabotaggio', 25); $$;

--
-- Name: w_gemme_add(uuid, integer, text, text, text, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_gemme_add(p_user uuid, p_delta integer, p_motivo text, p_ref text, p_chiave text, p_test boolean DEFAULT false) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare s int;
begin
  if p_user is null or coalesce(p_delta, 0) = 0 then return null; end if;
  perform public.w_wallet(p_user);
  if p_chiave is not null and exists (select 1 from public.world_gemme_mov where chiave = p_chiave) then return -1; end if;
  update public.world_wallet set gemme = gemme + p_delta where user_id = p_user and gemme + p_delta >= 0 returning gemme into s;
  if s is null then return null; end if;
  insert into public.world_gemme_mov(user_id, delta, saldo, motivo, ref, chiave, test) values (p_user, p_delta, s, left(p_motivo, 120), p_ref, p_chiave, coalesce(p_test, false));
  return s;
exception when unique_violation then
  raise exception 'gemme_doppione';
end $$;

--
-- Name: w_gemme_costo(timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_gemme_costo(p_fine timestamp with time zone) RETURNS integer
    LANGUAGE sql STABLE
    AS $$
  select greatest((public.w_gem_cfg()->>'subito_min')::int,
    ceil(greatest(0, extract(epoch from p_fine - now()) / 60.0) / (public.w_gem_cfg()->>'min_per_gemma')::numeric)::int); $$;

--
-- Name: w_gemme_livello(uuid, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_gemme_livello(p_user uuid, p_da integer, p_a integer) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare k jsonb := public.w_gem_cfg(); g int; t jsonb;
begin
  if p_a <= p_da then return; end if;
  for g in (p_da + 1)..p_a loop
    perform public.w_gemme_add(p_user, (k->>'livello_base')::int + (k->>'livello_per')::int * g, 'Grado ' || g || ' raggiunto', null, 'liv:' || p_user || ':' || g);
    for t in select * from jsonb_array_elements(k->'traguardi') loop
      if (t->>'liv')::int = g then
        perform public.w_gemme_add(p_user, (t->>'gemme')::int, 'Traguardo: ' || (t->>'nome'), t->>'id', 'trg:' || p_user || ':' || (t->>'id'));
      end if;
    end loop;
  end loop;
end $$;

--
-- Name: w_gemme_pagato(bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_gemme_pagato(p_ordine bigint, p_rif text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare o public.world_gemme_ordini; s int;
begin
  select * into o from public.world_gemme_ordini where id = p_ordine for update;
  if o.id is null then return json_build_object('ok', false, 'msg', 'ordine?'); end if;
  if o.stato = 'pagato' then return json_build_object('ok', true, 'gia', true); end if;
  update public.world_gemme_ordini set stato = 'pagato', rif_pagamento = p_rif, pagato_at = now() where id = o.id;
  s := public.w_gemme_add(o.user_id, o.gemme, 'Acquisto ' || o.pacchetto, o.id::text, 'ord:' || o.id);
  return json_build_object('ok', true, 'gemme', s);
end $$;

--
-- Name: w_geo_area(jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_geo_area(p_g jsonb) RETURNS numeric
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'public'
    AS $$
  select case when jsonb_typeof(p_g->'main'->'p') = 'array' and jsonb_array_length(p_g->'main'->'p') >= 3 then
    (select abs(sum((p1->>0)::numeric * (p2->>1)::numeric - (p2->>0)::numeric * (p1->>1)::numeric)) / 2
       from (select e.v as p1, coalesce(lead(e.v) over (order by e.i), first_value(e.v) over (order by e.i)) as p2
               from jsonb_array_elements(p_g->'main'->'p') with ordinality e(v, i)) t)
  else 0 end; $$;

--
-- Name: w_gioco_cfg(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_gioco_cfg() RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object('max_giorno', 10, 'boss_finale', 5, 'qte', 1,
    'tappe', jsonb_build_array(
      jsonb_build_object('p', 50,  'cibo', 20, 'legno', 20),
      jsonb_build_object('p', 120, 'gemme', 2),
      jsonb_build_object('p', 200, 'energia', 3),
      jsonb_build_object('p', 300, 'mattoni', 80),
      jsonb_build_object('p', 420, 'gemme', 3),
      jsonb_build_object('p', 560, 'cibo', 40, 'legno', 40, 'carb', 40),
      jsonb_build_object('p', 720, 'energia', 5),
      jsonb_build_object('p', 900, 'mattoni', 200, 'gemme', 5))); $$;

--
-- Name: w_gioco_gemme(uuid, integer, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_gioco_gemme(p_user uuid, p_n integer, p_motivo text, p_ref text, p_chiave text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare dar int;
begin
  if p_user is null or coalesce(p_n, 0) <= 0 then return 0; end if;
  dar := least(p_n, greatest(0, (public.w_gioco_cfg()->>'max_giorno')::int - public.w_gioco_oggi(p_user)));
  if dar <= 0 then return 0; end if;
  if public.w_gemme_add(p_user, dar, p_motivo, p_ref, p_chiave) is null then return 0; end if;
  return dar;
exception when others then return 0;
end $$;

--
-- Name: w_gioco_oggi(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_gioco_oggi(p_user uuid) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce(sum(delta), 0)::int from public.world_gemme_mov
  where user_id = p_user and delta > 0 and motivo like 'Gioco:%'
    and (created_at at time zone 'Europe/Rome')::date = (now() at time zone 'Europe/Rome')::date; $$;

--
-- Name: w_grado(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_grado(p_xp integer) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select least(50, 1 + floor(sqrt(greatest(coalesce(p_xp,0),0) / 50.0))::int); $$;

--
-- Name: w_grado_pieno(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_grado_pieno(p_xp integer) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select least((public.w_prog_cfg()->>'grado_max')::int,
               1 + floor(sqrt(greatest(coalesce(p_xp, 0), 0) / (public.w_prog_cfg()->>'xp_coeff')::numeric))::int); $$;

--
-- Name: w_grado_xp(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_grado_xp(p_g integer) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select 50 * (greatest(p_g,1) - 1) * (greatest(p_g,1) - 1); $$;

--
-- Name: w_guardiano(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_guardiano(p_target text) RETURNS json
    LANGUAGE sql STABLE
    AS $$
  select json_build_object('tipo', t.k, 'nome', t.nome, 'ic', t.ic, 'rar', t.rar)
  from (select k, nome, ic, rar, row_number() over (order by k) - 1 as i, count(*) over () as n from public.w_zm_tipi()) t
  where t.i = abs(hashtext('guard:' || p_target)) % t.n; $$;

--
-- Name: w_home_held(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_home_held(p_user uuid, p_slot text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select public.w_power3(coalesce((select b.level from public.world_buildings b where b.building_id = h.building_id),1), public.w_upower(p_user,p_slot) + public.w_condo_bonus(p_user) + public.w_pres_bonus(h.building_id,p_slot) + public.w_casa_extra(h.building_id,p_slot), true)
         >= public.w_attack3(p_slot, h.building_id, public.w_lvl_of(p_user))
  from public.world_homes h where h.user_id = p_user;
$$;

--
-- Name: w_home_known(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_home_known(p_me uuid, p_u uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select p_u = p_me or public.w_are_allies(p_me, p_u) or public.w_coinq(p_me, p_u)
      or coalesce((select vis = 'tutti' from public.world_homes where user_id = p_u), false);
$$;

--
-- Name: w_in_alleanza(uuid, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_in_alleanza(p_user uuid, p_aid bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists (select 1 from public.world_alleanze_membri where user_id = p_user and alleanza_id = p_aid); $$;

--
-- Name: w_inc_key(text, jsonb, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_inc_key(p_zid text, p_lista jsonb, p_seq integer) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  select p_zid || case when coalesce(jsonb_array_length(p_lista), 1) > 1 then '#' || p_seq else '' end; $$;

--
-- Name: w_incontri_cfg(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_incontri_cfg() RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object(
    'nido_pct', 6, 'gruppo_pct', 18,              -- su 100 zombie (non cani, non leggendari): nidi e gruppi
    'branco', jsonb_build_array(2, 3), 'gruppo', jsonb_build_array(2, 4), 'nido', jsonb_build_array(4, 6),
    'fuga_energia', 1, 'attesa_min', 15,
    'bonus', jsonb_build_object(
      'branco', jsonb_build_object('xp', 25, 'res', 8, 'mattoni', 0, 'gemme', 1),
      'gruppo', jsonb_build_object('xp', 30, 'res', 10, 'mattoni', 10, 'gemme', 1),
      'nido',   jsonb_build_object('xp', 80, 'res', 20, 'mattoni', 30, 'gemme', 2))); $$;

--
-- Name: w_inf_cfg(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_inf_cfg() RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object(
    'infestate_pct', 17, 'nidiata_su3', 1,          -- circa 1 casa su 6 infestata; fra le infestate 1 su 3 nidiata
    'nidiata', jsonb_build_array(3, 5),             -- quanti zombie in una nidiata (l'ultimo è il capo)
    'cibo', jsonb_build_array(10, 30), 'legno', jsonb_build_array(10, 30), 'carb', jsonb_build_array(0, 15),
    'nidiata_molt', 1.5, 'appart_molt', 0.5, 'edificio_molt_max', 3,
    'esplora_energia', 1, 'esplora_ore', 24, 'precedenza_ore', 24, 'reinfesta_giorni', 3, 'provviste_giorno', 5); $$;

--
-- Name: w_inf_disponibile(uuid, text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_inf_disponibile(p_user uuid, p_posto text, p_lat double precision, p_lon double precision) RETURNS boolean
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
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
end $_$;

--
-- Name: w_inf_molt(json); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_inf_molt(p_q json) RETURNS numeric
    LANGUAGE sql IMMUTABLE
    AS $$
  select case when coalesce((p_q->>'condo')::boolean, false) then (public.w_inf_cfg()->>'appart_molt')::numeric
              else least((public.w_inf_cfg()->>'edificio_molt_max')::numeric, greatest(1, coalesce((p_q->>'molt')::numeric, 1))) end; $$;

--
-- Name: w_inf_posto(uuid, text, json); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_inf_posto(p_user uuid, p_bid text, p_q json) RETURNS text
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: w_inf_segna(uuid, text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_inf_segna(p_user uuid, p_posto text, p_lat double precision, p_lon double precision) RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  insert into public.world_inf_punti(user_id, posto, lat, lon, at)
    select p_user, p_posto, p_lat, p_lon, now() where p_user is not null and p_posto is not null and p_lat is not null and p_lon is not null
  on conflict (user_id, posto) do update set lat = excluded.lat, lon = excluded.lon, at = now(); $$;

--
-- Name: w_inf_stato(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_inf_stato(p_posto text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: w_is_npc(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_is_npc(p_bid text) RETURNS boolean
    LANGUAGE sql IMMUTABLE
    AS $$ select false; $$;

--
-- Name: w_km(double precision, double precision, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_km(a_lat double precision, a_lon double precision, b_lat double precision, b_lon double precision) RETURNS double precision
    LANGUAGE sql IMMUTABLE
    AS $$
  select sqrt(power((b_lat-a_lat)*111.0,2) + power((b_lon-a_lon)*111.0*cos(radians(a_lat)),2));
$$;

--
-- Name: w_league(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_league(p_lvl integer) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  select case when p_lvl <= 5 then 'Bronzo' when p_lvl <= 12 then 'Argento' when p_lvl <= 20 then 'Oro' else 'Diamante' end;
$$;

--
-- Name: w_lente_tick(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_lente_tick() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare h int := extract(hour from now() at time zone 'Europe/Rome'); o bigint := public.w_zm_ora(); u record; i int; j int; ci int; cj int; q json;
  nz int; nc int; mr int; n int := 0; r int;
begin
  if h < 10 or h >= 20 then return 0; end if;
  for u in select distinct on (hm.user_id) hm.user_id, hm.lat, hm.lon from public.world_homes hm
           where exists (select 1 from public.push_subs ps where ps.user_id = hm.user_id)
             and not exists (select 1 from public.world_feed f where f.target = hm.user_id and f.kind = 'lente' and f.created_at > now() - interval '8 hours') loop
    ci := floor(u.lat / 0.0014); cj := floor(u.lon / 0.0019); nz := 0; nc := 0; mr := 0;
    for i in ci - 2 .. ci + 2 loop for j in cj - 2 .. cj + 2 loop
      q := public.w_zm_qua(i, j, o);
      if (q->>'zombie')::boolean and not exists (select 1 from public.world_zombie_presi p where p.user_id = u.user_id and p.zid = q->>'zid') then
        nz := nz + 1; select greatest(mr, x.rar) into mr from public.w_zm_tipi() x where x.k = q->>'tipo';
      end if;
      if (q->>'cassa')::boolean and not exists (select 1 from public.world_zombie_presi p where p.user_id = u.user_id and p.zid = q->>'cid') then nc := nc + 1; end if;
    end loop; end loop;
    if nz + nc > 0 then
      insert into public.world_feed(kind, actor, target, info) values ('lente', null, u.user_id, nz || '|' || nc || '|' || coalesce(mr, 0));
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;

--
-- Name: w_letto_libero(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_letto_libero(p_user uuid) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select l.bid from public.w_case_letti(p_user) l
   where (select count(*) from public.world_compagni x where x.user_id = p_user and x.bid = l.bid) < (public.w_squadra_cfg()->>'letti')::int
   order by l.vera desc, l.bid limit 1; $$;

--
-- Name: w_level(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_level(p_life integer) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select 1 + floor(sqrt(greatest(p_life,0)/100.0))::int;
$$;

--
-- Name: w_liberata(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_liberata(p_user uuid, p_target text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists (select 1 from public.world_liberate where user_id = p_user and target = p_target and at > now() - interval '24 hours'); $$;

--
-- Name: w_lontano_costo(double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_lontano_costo(p_km double precision) RETURNS json
    LANGUAGE sql IMMUTABLE
    AS $$
  select json_build_object('cibo', 20, 'carb', 10 + least(40, ceil(coalesce(p_km, 0) / 250))::int, 'mattoni', 25, 'pts', 6); $$;

--
-- Name: w_lvl_of(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_lvl_of(p_user uuid) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select public.w_level(coalesce((select lifetime from public.world_wallet where user_id = p_user),0));
$$;

--
-- Name: w_m2_cfg(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_m2_cfg() RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object('pagina', 40, 'dm_ogni_s', 1, 'dm_giorno', 300, 'cancella_min', 60, 'bio_max', 160,
    'gruppo_max', 20, 'gruppi_max', 10, 'gruppo_avviso_min', 30, 'segnalazioni_nascondi', 3, 'online_min', 6); $$;

--
-- Name: w_m2_contatto(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_m2_contatto(a uuid, b uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select a is not null and b is not null and a <> b and (
       exists (select 1 from public.w_allies_of(a) u where u = b)
    or exists (select 1 from public.world_favs f where (f.user_id = a and f.fav = b) or (f.user_id = b and f.fav = a))
    or exists (select 1 from public.world_dm d where (d.from_u = a and d.to_u = b) or (d.from_u = b and d.to_u = a))
    or exists (select 1 from public.world_gruppi_membri x join public.world_gruppi_membri y on y.gruppo_id = x.gruppo_id where x.user_id = a and y.user_id = b)); $$;

--
-- Name: w_m2_foto_di(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_m2_foto_di(p_user uuid, p_me uuid) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select case when pr.foto is null or public.w_m2_tolta(pr.foto) then null
              when pr.foto_vis = 'tutti' or p_me = p_user or public.w_m2_contatto(p_me, p_user) then pr.foto end
  from public.world_profilo pr where pr.user_id = p_user; $$;

--
-- Name: w_m2_foto_ok(text, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_m2_foto_ok(p_path text, p_user uuid) RETURNS boolean
    LANGUAGE sql IMMUTABLE
    AS $_$
  select p_path is not null and p_user is not null and p_path ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.(jpg|webp)$' and split_part(p_path, '/', 1) = p_user::text; $_$;

--
-- Name: w_m2_foto_vedo(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_m2_foto_vedo(p_name text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select auth.uid() is not null and (not public.w_m2_tolta(p_name) or public.is_admin()) and (
       split_part(p_name, '/', 1) = auth.uid()::text
    -- l'admin vede solo le foto segnalate, per decidere se toglierle
    or (public.is_admin() and exists (select 1 from public.world_foto_segnala s where s.path = p_name))
    or exists (select 1 from public.world_dm d where d.foto = p_name and not d.cancellato and (d.from_u = auth.uid() or d.to_u = auth.uid()))
    or exists (select 1 from public.world_gruppi_msg g join public.world_gruppi_membri m on m.gruppo_id = g.gruppo_id and m.user_id = auth.uid()
                where g.foto = p_name and not g.cancellato)); $$;

--
-- Name: w_m2_membro(bigint, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_m2_membro(p_gid bigint, p_user uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists (select 1 from public.world_gruppi_membri m where m.gruppo_id = p_gid and m.user_id = p_user); $$;

--
-- Name: w_m2_online(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_m2_online(p_user uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce((select p.visibile and p.seen_at > now() - make_interval(mins => (public.w_m2_cfg()->>'online_min')::int)
    from public.profili_pubblici p where p.user_id = p_user), false); $$;

--
-- Name: w_m2_sono_membro(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_m2_sono_membro(p_gid bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select public.w_m2_membro(p_gid, auth.uid()); $$;

--
-- Name: w_m2_tolta(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_m2_tolta(p_path text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select p_path is not null and exists (select 1 from public.world_foto_tolte t where t.path = p_path); $$;

--
-- Name: w_max(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_max(p_lvl integer) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select 2 + p_lvl / 2;
$$;

--
-- Name: w_median_near(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_median_near(p_user uuid) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with me as (select lat, lon from public.world_homes where user_id = p_user),
  v as (select public.w_level(w.lifetime) as l from public.world_wallet w join public.world_homes h on h.user_id = w.user_id, me
        where w.user_id <> p_user and h.lat between me.lat - 0.18 and me.lat + 0.18 and h.lon between me.lon - 0.25 and me.lon + 0.25
          and exists (select 1 from public.profili_pubblici p where p.user_id = w.user_id and p.seen_at > now() - interval '30 days'))
  select case when count(*) >= 3 then percentile_cont(0.5) within group (order by l)::numeric end from v;
$$;

--
-- Name: w_mezzo(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_mezzo(p_user uuid) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with w as (select coalesce(caps->>'mezzo_vero','piedi') as v, coalesce(caps->>'mezzo_comprato','piedi') as c from public.world_wallet where user_id = p_user)
  select coalesce((select case when public.w_mz_rank(c) > public.w_mz_rank(v) then c else v end from w), 'piedi');
$$;

--
-- Name: w_mz_atk(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_mz_atk(p text) RETURNS numeric
    LANGUAGE sql IMMUTABLE
    AS $$
  select case p when 'bici' then 0.9 when 'moto' then 1.0 when 'auto' then 1.2 when 'fuori' then 1.3 when 'furgone' then 1.1 else 0.8 end::numeric; $$;

--
-- Name: w_mz_cap(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_mz_cap(p text) RETURNS numeric
    LANGUAGE sql IMMUTABLE
    AS $$
  select case p when 'bici' then 1.2 when 'moto' then 1.4 when 'auto' then 1.8 when 'fuori' then 2.2 when 'furgone' then 3.0 else 1.0 end::numeric; $$;

--
-- Name: w_mz_carb(text, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_mz_carb(p_mz text, p_km double precision) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select ceil(greatest(coalesce(p_km,0),0) * case p_mz when 'moto' then 1 when 'auto' then 1.5 when 'fuori' then 2 when 'furgone' then 2.5 else 0 end)::int; $$;

--
-- Name: w_mz_eff(uuid, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_mz_eff(p_user uuid, p_km double precision) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with m as (select public.w_mezzo(p_user) as best, coalesce((select carb from public.world_wallet where user_id = p_user), 0) as carb,
                    coalesce((select caps->>'mezzo_vero' from public.world_wallet where user_id = p_user), 'piedi') as vero,
                    (select caps->>'mezzo_scelto' from public.world_wallet where user_id = p_user) as sc),
  c as (select *, case when sc is not null and public.w_mz_rank(sc) <= public.w_mz_rank(best) then sc else best end as mz from m)
  select case when public.w_mz_carb(mz, p_km) <= carb then mz when public.w_mz_rank('bici') <= public.w_mz_rank(mz) and (vero = 'bici' or public.w_mz_rank(best) >= public.w_mz_rank('bici')) then 'bici' else 'piedi' end from c; $$;

--
-- Name: w_mz_en(text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_mz_en(p text, p_base integer) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select case p when 'piedi' then greatest(1, coalesce(p_base, 1)) when 'bici' then greatest(1, coalesce(p_base, 1)) + 1 else 0 end; $$;

--
-- Name: w_mz_help(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_mz_help(p text) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select case p when 'bici' then 5 when 'moto' then 6 when 'auto' then 8 when 'furgone' then 9 when 'fuori' then 10 else 4 end; $$;

--
-- Name: w_mz_nome(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_mz_nome(p_mz text) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  select case p_mz when 'bici' then 'in bici' when 'moto' then 'in moto' when 'auto' then 'in auto' when 'fuori' then 'in fuoristrada' when 'furgone' then 'in furgone' else 'a piedi' end; $$;

--
-- Name: w_mz_range(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_mz_range(p text) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select case p when 'bici' then 5 when 'moto' then 12 when 'auto' then 20 when 'fuori' then 20 when 'furgone' then 20 else 2 end; $$;

--
-- Name: w_mz_rank(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_mz_rank(p text) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select case p when 'bici' then 1 when 'moto' then 2 when 'auto' then 3 when 'fuori' then 4 when 'furgone' then 5 else 0 end; $$;

--
-- Name: w_mz_speed(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_mz_speed(p text) RETURNS numeric
    LANGUAGE sql IMMUTABLE
    AS $$
  select case p when 'bici' then 15 when 'moto' then 40 when 'auto' then 50 when 'fuori' then 45 when 'furgone' then 45 else 5 end::numeric; $$;

--
-- Name: w_next_slot(timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_next_slot(p_ts timestamp with time zone) RETURNS timestamp with time zone
    LANGUAGE sql STABLE
    AS $$
  select min(t) from (
    select ((date_trunc('day', p_ts at time zone 'Europe/Rome') + d * interval '1 day' + h * interval '1 hour') at time zone 'Europe/Rome') as t
    from (values (0),(1)) dd(d), (values (9),(21)) hh(h)) x
  where t > p_ts;
$$;

--
-- Name: w_nick(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_nick(p_user uuid) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce((select nick from public.profili_pubblici where user_id = p_user), 'superstite');
$$;

--
-- Name: w_orde_tick(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_orde_tick() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare k jsonb := public.w_pvp_cfg(); pt timestamptz := public.w_prev_slot(now()); pid text := public.w_slot_id(public.w_prev_slot(now()));
  u uuid; x record; lvl int; bon int; cb int; comb numeric; p int; a int; e int; emax int; cad jsonb; loot jsonb; sc boolean; resta int; n int := 0; zt record; wl int; dd jsonb; dm int;
begin
  -- solo le orde arrivate dopo l'installazione, e al massimo 12 ore fa
  if pt <= coalesce((select t from public.world_orde_avvio where id = 1), now()) or pt < now() - interval '12 hours' then return 0; end if;
  for u in select z.uid from (select h.user_id as uid from public.world_homes h where h.first_at <= pt
                              union select b.owner from public.world_buildings b where b.owner is not null and b.bought_at <= pt) z
           where not exists (select 1 from public.world_orde_esiti o where o.slot_id = pid and o.user_id = z.uid) limit 300 loop
    lvl := public.w_lvl_of(u); bon := public.w_upower(u, pid); cb := public.w_condo_bonus(u); comb := public.w_comb_bonus(u);
    emax := 0; cad := '[]'::jsonb; sc := public.w_shielded(u);
    for x in select * from public.w_raid_houses(u, pt) loop
      p := public.w_power3(x.level, bon + (case when x.home then cb else 0 end) + public.w_pres_bonus(x.building_id, pid) + public.w_casa_extra(x.building_id, pid), x.home);
      a := public.w_attack3(pid, x.building_id, lvl);
      if p >= a then
        -- 🛡️ la casa ha tenuto: ogni difesa si consuma secondo gli zombie che l'hanno colpita (w_usura_difese)
        if not sc then perform public.w_usura_difese(x.building_id, pid, lvl, a::numeric / greatest(1, p)); end if;
        continue;
      end if;
      e := public.w_esito(round(a::numeric / greatest(1, p * (1 + comb)), 3));
      dd := '{}'::jsonb;
      if not sc and e > 0 then
        -- ogni tipo di zombie dell'orda rovina le difese che lo fermano: la principale 10 + 10 × esito, la seconda la metà;
        -- i vaganti consumano le trappole (5 × esito). Una difesa rovinata va restaurata prima di salire di livello.
        wl := least(greatest(lvl, 1), 30);
        dm := 5 * e;
        update public.world_defs set danno = least(100, danno + dm) where building_id = x.building_id and kind = 'trappole' and level > 0;
        if found then dd := dd || jsonb_build_object('trappole', dm); end if;
        for zt in select * from public.w_ztypes() z where wl >= z.minl loop
          dm := 10 + 10 * e;
          update public.world_defs set danno = least(100, danno + dm) where building_id = x.building_id and kind = zt.dk and level > 0;
          if found then dd := dd || jsonb_build_object(zt.dk, coalesce((dd->>zt.dk)::int, 0) + dm); end if;
          dm := 5 + 5 * e;
          update public.world_defs set danno = least(100, danno + dm) where building_id = x.building_id and kind = zt.dk2 and level > 0;
          if found then dd := dd || jsonb_build_object(zt.dk2, coalesce((dd->>zt.dk2)::int, 0) + dm); end if;
        end loop;
      end if;
      cad := cad || jsonb_build_object('bid', x.building_id, 'home', x.home, 'attacco', a, 'difesa', p, 'esito', e, 'difese', dd);
      if sc or e <= 0 then continue; end if;
      emax := greatest(emax, e);
      if x.home then
        update public.world_homes set danno = least((k->>'danni_max')::int, danno + (k->'danni'->>e)::int) where user_id = u;
      else
        update public.world_buildings set danno = least((k->>'danni_max')::int, danno + (k->'danni'->>e)::int),
          integrita = greatest(0, integrita - (k->'integ'->>e)::int),
          caduta_at = case when caduta_at is null and integrita - (k->'integ'->>e)::int <= 0 then now() else caduta_at end
          where building_id = x.building_id and owner = u and caduta_at is null returning integrita into resta;
        if resta is not null and resta <= 0 then
          perform public.w_feed_add('casa_crollata', u, u, x.lat, x.lon, x.building_id || '|' || (k->>'caduta_ore') || '|orda');
        end if;
        resta := null;
      end if;
    end loop;
    loot := jsonb_build_object('legno', 0, 'cibo', 0, 'carb', 0, 'mattoni', 0);   -- 061: l'orda non toglie più le provviste, rompe solo case e difese
    insert into public.world_orde_esiti(slot_id, user_id, esito, scudo, loot, case_cadute) values (pid, u, emax, sc, loot, cad) on conflict do nothing;
    if emax > 0 then
      perform public.w_feed_add('orda_perdite', u, u, null, null,
        pid || '|' || emax || '|' || (loot->>'legno') || ',' || (loot->>'cibo') || ',' || (loot->>'carb') || ',' || (loot->>'mattoni'));
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;

--
-- Name: w_partenza(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_partenza(p_user uuid) RETURNS TABLE(lat double precision, lon double precision)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with c as (select caps->'partenza' as p from public.world_wallet where user_id = p_user)
  select x.lat, x.lon from c, (
    select h.building_id as bid, h.lat, h.lon from public.world_homes h where h.user_id = p_user
    union all select b.building_id, b.lat, b.lon from public.world_buildings b where b.owner = p_user) x
  where c.p is not null and x.bid = c.p->>'bid' and (c.p->>'at')::timestamptz > now() - interval '30 minutes'
  limit 1; $$;

--
-- Name: w_pay(uuid, integer, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_pay(p_user uuid, p_delta integer, p_reason text, p_ref text DEFAULT NULL::text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare extra int; inv uuid; pad int;
begin
  perform public.w_wallet(p_user);
  update public.world_wallet set mattoni = mattoni + p_delta, lifetime = lifetime + greatest(p_delta, 0) where user_id = p_user;
  insert into public.world_log(user_id, delta, reason, ref) values (p_user, p_delta, p_reason, p_ref);
  if p_delta > 0 then perform public.w_xp(p_user, greatest(1, p_delta / 4)); end if;
  if p_delta > 0 and p_reason in ('Notte vinta','Missione del giorno','Accesso del giorno','Orda del mondo: premi','Affitti delle tue case','Rinforzi mandati a un alleato') then
    -- 3) spinta di recupero: chi è sotto il livello medio della zona guadagna il 50% in più
    if public.w_boost(p_user) then
      extra := floor(p_delta * 0.5);
      if extra > 0 then
        update public.world_wallet set mattoni = mattoni + extra, lifetime = lifetime + extra where user_id = p_user;
        insert into public.world_log(user_id, delta, reason, ref, seen) values (p_user, extra, 'Spinta di recupero +50%', p_ref, true);
      end if;
    end if;
    -- 6) padrino: nei primi 14 giorni chi ti ha invitato riceve il 10% in più (non lo togliamo a te)
    select q.user_id into inv from public.profili_pubblici p join public.profili_pubblici q on left(q.user_id::text,8) = p.invitato_da
      where p.user_id = p_user and p.invitato_da is not null and q.user_id <> p_user
        and (select created_at from auth.users where id = p_user) > now() - interval '14 days' limit 1;
    pad := floor(p_delta * 0.1);
    if inv is not null and pad > 0 then
      perform public.w_wallet(inv);
      update public.world_wallet set mattoni = mattoni + pad where user_id = inv;
      insert into public.world_log(user_id, delta, reason, ref) values (inv, pad, 'Padrino: il tuo invitato sta giocando', p_ref);
    end if;
  end if;
end $$;

--
-- Name: w_perche_no(uuid, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_perche_no(p_user uuid, p_aid bigint) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select case
    when public.w_in_alleanza(p_user, p_aid) then 'È già in questa alleanza'
    when (select count(*) from public.world_alleanze_membri where user_id = p_user) >= 3 then 'Ha già 3 alleanze (il massimo)'
    when not exists (select 1 from (select h.lat, h.lon from public.world_homes h where h.user_id = p_user union all select b.lat, b.lon from public.world_buildings b where b.owner = p_user) c
                     where coalesce(public.w_dist_alleanza(p_aid, c.lat, c.lon), 999) <= 50) then 'Serve una casa entro 50 km dalla casa di un membro'
    when not public.w_vicino_alleanza(p_user, p_aid) then 'In quella zona c''è già un''altra sua alleanza: le alleanze devono stare a più di 50 km l''una dall''altra'
    end; $$;

--
-- Name: w_piastrine(uuid, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_piastrine(p_user uuid, p_n integer) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare t int;
begin
  if p_user is null or coalesce(p_n, 0) <= 0 then return null; end if;
  insert into public.world_pista(user_id, sett, piastrine) values (p_user, public.w_settimana(), p_n)
    on conflict (user_id, sett) do update set piastrine = public.world_pista.piastrine + p_n returning piastrine into t;
  return t;
end $$;

--
-- Name: w_piazza_nuovi(uuid, timestamp with time zone, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_piazza_nuovi(p_user uuid, p_since timestamp with time zone, p_mode text) RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with z as (select 'z:' || round(h.lat::numeric,1) || ':' || round(h.lon::numeric,1) as room from public.world_homes h where h.user_id = p_user),
  m as (select c.id, c.user_id, c.body, c.room from public.world_chat c
         where c.created_at > p_since and not c.hidden and c.user_id is distinct from p_user
           and (c.room in (select room from z) or (p_mode = 'tutto' and c.room = 'mondo'))
           and not exists (select 1 from public.world_blocks b where b.user_id = p_user and b.blocked = c.user_id))
  select json_build_object('n', (select count(*) from m),
    'nick', (select public.w_nick(m.user_id) from m order by m.id desc limit 1),
    'body', (select left(m.body, 90) from m order by m.id desc limit 1),
    'zona', (select bool_or(m.room <> 'mondo') from m));
$$;

--
-- Name: w_power3(integer, integer, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_power3(p_level integer, p_bonus integer, p_home boolean) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select 45 + 12 * greatest(p_level,1) + p_bonus + (case when p_home then 5 else 0 end);
$$;

--
-- Name: w_pres_attack(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_pres_attack(p_slot text, p_id text) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select 50 + get_byte(decode(md5(p_slot || 'presidio' || p_id), 'hex'), 0) % 50;
$$;

--
-- Name: w_pres_bonus(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_pres_bonus(p_bid text, p_slot text) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with c as (select coalesce((select b.lat from public.world_buildings b where b.building_id = p_bid), (select h.lat from public.world_homes h where h.building_id = p_bid limit 1)) as lat,
                    coalesce((select b.lon from public.world_buildings b where b.building_id = p_bid), (select h.lon from public.world_homes h where h.building_id = p_bid limit 1)) as lon,
                    public.w_slot_t(p_slot) as t)
  select least(10, coalesce(sum((select case when min(t.dal) <= c.t - interval '7 days' then 5 else 3 end from public.world_presidi_tenute t
                                  where t.presidio_id = p.id and t.dal < c.t and (t.al is null or t.al >= c.t))), 0))::int
  from c join public.world_presidi p on p.lat between c.lat - 0.005 and c.lat + 0.005 and public.w_km(c.lat, c.lon, p.lat, p.lon) <= 0.5
  where exists (select 1 from public.world_presidi_tenute t where t.presidio_id = p.id and t.dal < c.t and (t.al is null or t.al >= c.t)); $$;

--
-- Name: w_pres_def(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_pres_def(p_id text, p_slot text) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select 55 + 8 * public.w_pres_liv(p_id, 'mura')
       + 12 * least(5, (select count(*) from public.world_presidi_guardie g where g.presidio_id = p_id and g.slot_id = p_slot))::int
       + public.w_casa_extra('pres:' || p_id, p_slot); $$;

--
-- Name: w_pres_liv(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_pres_liv(p_id text, p_kind text) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce((select level from public.world_pres_defs where presidio_id = p_id and kind = p_kind), 0); $$;

--
-- Name: w_pres_near(uuid, double precision, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_pres_near(p_user uuid, p_lat double precision, p_lon double precision, p_km double precision) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists (select 1 from public.world_homes h where h.user_id = p_user and h.lat between p_lat - p_km/100 and p_lat + p_km/100 and public.w_km(h.lat, h.lon, p_lat, p_lon) <= p_km)
      or exists (select 1 from public.world_buildings b where b.owner = p_user and b.lat between p_lat - p_km/100 and p_lat + p_km/100 and public.w_km(b.lat, b.lon, p_lat, p_lon) <= p_km);
$$;

--
-- Name: w_pres_rendita(uuid, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_pres_rendita(p_user uuid, p_kind text, p_record integer) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare r int := greatest(coalesce(p_record,1),1); a int := 40 + least(40, 4 * greatest(coalesce(p_record,1),1));
begin
  if p_user is null then return; end if;
  if p_kind in ('parco','sport') then perform public.w_res(p_user, a, 0, 0);
  elsif p_kind in ('piazza','centro','chiesa') then perform public.w_res(p_user, a, 0, 0);   -- (042) legno, non cibo
  elsif p_kind in ('stazione','polizia','pompieri') then perform public.w_res(p_user, 0, 0, a);
  else perform public.w_pay(p_user, 30 + least(30, 2 * r), 'Presidio tenuto'); end if;
end $$;

--
-- Name: w_pres_tick(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_pres_tick() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare pt timestamptz := public.w_prev_slot(now()); pid text := public.w_slot_id(public.w_prev_slot(now())); p record; n int := 0; top uuid;
begin
  for p in select * from public.world_presidi where holder is not null and coalesce(ultimo_slot, '') < pid and held_since < pt for update skip locked loop
    if public.w_pres_def(p.id, pid) >= public.w_pres_attack(pid, p.id) then
      update public.world_presidi set ultimo_slot = pid, record = record + 1 where id = p.id;
      perform public.w_pres_rendita(p.holder, p.kind, p.record + 1);
      insert into public.world_assalti_esiti(bid, slot_id, held, esito, perdente) select 'pres:' || p.id, pid, true, 'respinto', p.holder
        where exists (select 1 from public.world_assalti a where a.bid = 'pres:' || p.id and a.slot_id = pid and a.kind = 'atk') on conflict do nothing;
    else
      update public.world_presidi_tenute set al = pt where presidio_id = p.id and al is null;
      -- le fortificazioni fisse escono danneggiate: −1 livello ciascuna
      update public.world_pres_defs set level = greatest(0, level - 1) where presidio_id = p.id;
      select a.user_id into top from public.world_assalti a where a.bid = 'pres:' || p.id and a.slot_id = pid and a.kind = 'atk' and a.user_id <> p.holder
        order by a.pts desc, a.created_at limit 1;
      if top is not null and (select count(*) from public.world_presidi where holder = top) < 3 then
        update public.world_presidi set ultimo_slot = pid, holder = top, held_since = now(), record = 0, perso_da = p.holder, perso_il = pt where id = p.id;
        insert into public.world_presidi_tenute(presidio_id, user_id, dal) values (p.id, top, now());
        perform public.w_feed_add('conquista', top, p.holder, p.lat, p.lon, 'presidio:' || p.name);
        insert into public.world_assalti_esiti(bid, slot_id, held, esito, vincitore, perdente) values ('pres:' || p.id, pid, false, 'conquista', top, p.holder) on conflict do nothing;
      else
        update public.world_presidi set ultimo_slot = pid, holder = null, held_since = null, record = 0, perso_da = p.holder, perso_il = pt where id = p.id;
      end if;
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;

--
-- Name: w_prev_slot(timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_prev_slot(p_ts timestamp with time zone) RETURNS timestamp with time zone
    LANGUAGE sql STABLE
    AS $$
  select max(t) from (
    select ((date_trunc('day', p_ts at time zone 'Europe/Rome') + d * interval '1 day' + h * interval '1 hour') at time zone 'Europe/Rome') as t
    from (values (-1),(0)) dd(d), (values (9),(21)) hh(h)) x
  where t <= p_ts;
$$;

--
-- Name: w_prezzo_molt(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_prezzo_molt(p_bid text, p_lat double precision, p_lon double precision) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce((
    select greatest(1, least(8, round((public.w_geo_area(s.val) * greatest(coalesce(nullif(s.val->'main'->>'lv','')::int, 0), 2) / 180.0)::numeric, 1)))
      from public.world_shapes s
     where s.kind = 'geo' and s.val ? 'main' and s.k in (
       select to_char(round((p_lat + dy * 0.00001)::numeric, 5), 'FM9990.00000') || '_' || to_char(round((p_lon + dx * 0.00001)::numeric, 5), 'FM9990.00000')
         from generate_series(-3, 3) dy, generate_series(-3, 3) dx)
     limit 1), 1); $$;

--
-- Name: w_price(double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_price(p_lat double precision, p_lon double precision) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select least(2000, 200 + 25 * (select count(*) from public.world_buildings b
     where b.owner is not null and b.lat between p_lat-0.009 and p_lat+0.009 and b.lon between p_lon-0.013 and p_lon+0.013))::int;
$$;

--
-- Name: w_price2(uuid, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_price2(p_user uuid, p_lat double precision, p_lon double precision) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select least(9000, round(
    (public.w_price(p_lat,p_lon) + coalesce((select (floor(public.w_km(h.lat,h.lon,p_lat,p_lon)/50)*10)::int from public.world_homes h where h.user_id = p_user),0))
    * (1 + 0.10 * (select count(*) from public.world_buildings b where b.owner = p_user))))::int;
$$;

--
-- Name: w_prog_cfg(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_prog_cfg() RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object(
    'abil_max', 20, 'grado_max', 101, 'grado_benefici', 50, 'xp_coeff', 50, 'max_lavori', 2,
    'formule_vecchie_max', jsonb_build_object('combattente', 9, 'altre', 5),
    -- livello da raggiungere 1…20: secondi e 🪵 legno
    'abil_secs', jsonb_build_array(90, 600, 1800, 7200, 21600, 43200, 72000, 86400, 129600, 172800,
                                    216000, 259200, 345600, 432000, 518400, 604800, 691200, 777600, 864000, 1036800),
    'abil_legno', jsonb_build_array(10, 20, 30, 40, 50, 70, 90, 120, 150, 180, 220, 260, 300, 350, 400, 460, 520, 600, 700, 800),
    -- benefici per livello 0…20
    'esp_bottino', jsonb_build_array(0, 10, 20, 30, 40, 50, 52, 54, 56, 58, 60, 62, 64, 66, 68, 70, 72, 74, 76, 78, 80),
    'esp_km', jsonb_build_array(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20),
    'esp_reclut', jsonb_build_array(0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20),
    'res_energia', jsonb_build_array(10, 11, 12, 13, 14, 15, 15, 15, 16, 16, 16, 16, 17, 17, 18, 18, 18, 19, 19, 20, 20),
    'res_ric_min', jsonb_build_array(120, 110, 100, 90, 80, 70, 68, 66, 64, 62, 60, 58, 56, 54, 52, 50, 48, 46, 44, 42, 40),
    'comb_pct', jsonb_build_array(0, 5, 10, 15, 20, 25, 30, 35, 40, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, 56),
    'cerc_pct', jsonb_build_array(5, 8, 11, 14, 17, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35),
    'merc_comm', jsonb_build_array(30, 26, 22, 18, 14, 10, 10, 9, 9, 9, 8, 8, 8, 7, 7, 7, 6, 6, 6, 5, 5),
    'raggio_base', 3, 'raggio_tetto', 30,
    'ric_min_minimo', 1); $$;

--
-- Name: w_prog_tab(text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_prog_tab(p_k text, p_liv integer) RETURNS numeric
    LANGUAGE sql IMMUTABLE
    AS $$
  select (c->p_k->>least(jsonb_array_length(c->p_k) - 1, greatest(0, coalesce(p_liv, 0))))::numeric from (select public.w_prog_cfg() c) x; $$;

--
-- Name: w_prov_scala(jsonb, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_prov_scala(p jsonb, m numeric) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object('cibo', round(coalesce((p->>'cibo')::int, 0) * m)::int, 'legno', round(coalesce((p->>'legno')::int, 0) * m)::int,
                            'carb', round(coalesce((p->>'carb')::int, 0) * m)::int); $$;

--
-- Name: w_punti_liberi(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_punti_liberi(p_user uuid) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select greatest(0, (public.w_grado_pieno(s.xp) - 1)
    - (select coalesce(sum(public.w_ab_liv(s.abil, k)), 0) from unnest(array['esploratore','resistenza','combattente','cercatore','mercante']) k)
    - (select count(*) from public.world_sup_lavori l where l.user_id = p_user and l.tipo = 'abil' and l.stato = 'lavori'))::int
  from public.world_superstite s where s.user_id = p_user; $$;

--
-- Name: w_pvp_cfg(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_pvp_cfg() RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object(
    'comb_pct', 0.05, 'comb_max', 9,                                   -- Combattente: +5% attacco e difesa per livello (max 9 = +45%)
    'viaggio', jsonb_build_array(jsonb_build_array(1,5), jsonb_build_array(5,10), jsonb_build_array(20,20), jsonb_build_array(50,40), jsonb_build_array(100,60)),
    'viaggio_oltre', 90,                                               -- minuti oltre 100 km
    'soglie', jsonb_build_array(1, 1.25, 1.6),                         -- rapporto attacco/difesa per misura, normale, schiacciante
    'perc', jsonb_build_array(0, 0.10, 0.20, 0.30),                    -- scorte perse per esito
    'danni', jsonb_build_array(0, 5, 10, 15),                          -- punti di difesa danneggiati per esito
    'danni_max', 30,
    'prot_pct', 0.30,                                                  -- scorta protetta: il più alto tra il 30% e il minimo
    'prot_min', jsonb_build_object('legno', 50, 'cibo', 50, 'carb', 50, 'mattoni', 100),
    'cap', jsonb_build_object('legno', 150, 'cibo', 150, 'carb', 150, 'mattoni', 100),   -- massimo per attacco
    'caso', 0.10,                                                      -- variazione casuale ±10% decisa dal server
    'atk_base', 30, 'atk_lvl', 3,                                      -- forza = (30 + 3 × livello) × (1 + Combattente) × mezzo
    'costo_cibo', 10, 'energia', 1,
    'coppia_ore', 12, 'scudo_ore', 6, 'max_sconfitte', 3, 'max_attacchi', 5,
    'riparo_legno', 2,
    -- rinforzi (029)
    'rinf_quota', 0.5,
    'calo', jsonb_build_array(1, 0.6, 0.4, 0.25),                      -- dalla più forte: 1ª, 2ª, 3ª, dalla 4ª in poi (rinforzi e attacchi d'alleanza)
    'rinf_max', 60, 'rinf_max_n', 6,
    'rinf_cibo', 5, 'rinf_xp', 15, 'rinf_premio_cibo', 5,
    -- attacchi d'alleanza (030)
    'raduno_max', 10, 'raduno_minuti', jsonb_build_array(10, 20, 30),
    -- integrità delle case comprate (031)
    'integ', jsonb_build_array(0, 10, 17, 25),                         -- integrità persa per esito (di misura, normale, schiacciante)
    'caduta_ore', 48,                                                  -- ore per riparare una casa crollata prima di perderla
    'rip_integ_legno', 1, 'rip_caduta_mattoni', 50,                    -- riparare: 🪵 1 a punto di integrità, +🧱 50 se è crollata
    'integ_conquista', 50,
    -- orde sul motore unico (032)
    'orda_avvisi', jsonb_build_array(60, 15),
    -- mezzi e cantieri (035)
    'velocita', jsonb_build_object('piedi', 5, 'bici', 15, 'moto', 40, 'auto', 60, 'fuori', 50, 'furgone', 45),   -- km/h
    'viaggio_base', 2,                                                 -- minuti per partire
    'sped_ricerca', 5,                                                 -- minuti di ricerca sul posto (spedizioni)
    'cant_danno', 3, 'cant_integ', 2, 'cant_crollo', 240, 'cant_min', 10,   -- minuti di cantiere
    'acc_min', 5,
    -- potenziamenti a tempo (036)
    'pot_min', 20);                                                    -- minuti per livello: 20, 40, 60                                                     -- accelerare: 🧱 1 ogni 5 minuti che mancano
  $$;

--
-- Name: w_radio_durata(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_radio_durata(p_min integer, p_radio integer) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select greatest(1, round(p_min * (1 - least((public.w_squadra_cfg()->>'radio_max')::int, greatest(0, coalesce(p_radio, 0)))
                                        * (public.w_squadra_cfg()->>'radio_pct')::numeric / 100.0)))::int; $$;

--
-- Name: w_radius(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_radius(p_lvl integer) RETURNS double precision
    LANGUAGE sql IMMUTABLE
    AS $$
  select case when p_lvl >= 50 then 20000 when p_lvl >= 30 then 300 when p_lvl >= 20 then 100 else greatest(1, p_lvl) end::double precision;
$$;

--
-- Name: w_raduni_tick(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_raduni_tick() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare r public.world_raduni; t jsonb; sq jsonb; mins int; km numeric; nid bigint; n int := 0; sqd uuid[]; v_nome text;
begin
  for r in select * from public.world_raduni where stato = 'raduno' and partenza <= now() order by partenza limit 30 for update skip locked loop
    t := public.w_bersaglio(null, r.bid); sq := public.w_squadra(r.id, r.vittima);
    if t is null or (t->>'owner')::uuid <> r.vittima or (sq->>'forza')::numeric <= 0 then
      update public.world_raduni set stato = 'annullato' where id = r.id;
      perform public.w_raduno_rimborsa(r.id, true);
      continue;
    end if;
    select array_agg((x->>'u')::uuid) into sqd from jsonb_array_elements(sq->'membri') x;
    select max(m.minuti), min(m.km) into mins, km from public.world_raduni_membri m where m.raduno_id = r.id and m.user_id = any(sqd);
    select al.nome into v_nome from public.world_alleanze al where al.id = r.alleanza_id;
    insert into public.world_attacchi(kind, attaccante, vittima, bid, casa_vera, lat, lon, km, minuti, mezzo, forza, impatto, squadra, raduno_id, alleanza_id)
      values ('alleanza', r.capo, r.vittima, r.bid, r.casa_vera, r.lat, r.lon, km, mins, null, (sq->>'forza')::numeric, now() + make_interval(mins => mins), sqd, r.id, r.alleanza_id)
      returning id into nid;
    update public.world_raduni set stato = 'partito', attacco_id = nid where id = r.id;
    perform public.w_feed_add('pvp_arrivo', r.capo, r.vittima, null, null, nid || '|' || mins || '|' || case when r.casa_vera then 'casa' else 'comprata' end || '|' || coalesce(v_nome, '') || '|' || cardinality(sqd));
    n := n + 1;
  end loop;
  return n;
end $$;

--
-- Name: w_raduno_entra(uuid, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_raduno_entra(p_me uuid, p_raduno bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare k jsonb := public.w_pvp_cfg(); r public.world_raduni; why text; km double precision; mz text; c int; s public.world_superstite; lost boolean;
begin
  select * into r from public.world_raduni where id = p_raduno for update;
  why := public.w_raduno_no(p_me, p_raduno);
  if why is not null then return json_build_object('ok', false, 'msg', why); end if;
  km := public.w_dist_pt(p_me, r.lat, r.lon);
  if km is null then return json_build_object('ok', false, 'msg', 'Ti serve una casa nel mondo'); end if;
  s := public.w_sup(p_me);
  if s.energia < (k->>'energia')::int then return json_build_object('ok', false, 'msg', 'Serve 1 energia: si ricarica da sola'); end if;
  mz := public.w_mz_eff(p_me, km); c := public.w_mz_carb(mz, km);
  perform public.w_wallet(p_me);
  update public.world_wallet set cibo = cibo - (k->>'costo_cibo')::int, carb = carb - c where user_id = p_me and cibo >= (k->>'costo_cibo')::int and carb >= c;
  if not found then return json_build_object('ok', false, 'msg', format('Servono 🥫 %s%s', k->>'costo_cibo', case when c > 0 then ' e ⛽ ' || c else '' end)); end if;
  update public.world_superstite set energia = energia - (k->>'energia')::int,
    energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = p_me;
  lost := public.w_shielded(p_me);
  if lost then update public.world_wallet set caps = jsonb_set(caps, '{scudo_off}', '1') where user_id = p_me; end if;
  insert into public.world_raduni_membri(raduno_id, user_id, forza, mezzo, km, minuti, cibo, carb)
    values (r.id, p_me, public.w_forza_att(p_me, mz), mz, round(km::numeric, 2), public.w_viaggio_min(km), (k->>'costo_cibo')::int, c);
  return json_build_object('ok', true, 'msg', format('⚔️ Sei nel raduno %s: partite fra %s min · 🥫 −%s%s%s', public.w_mz_nome(mz),
    greatest(1, ceil(extract(epoch from r.partenza - now()) / 60)), k->>'costo_cibo', case when c > 0 then ' ⛽ −' || c else '' end,
    case when lost then '. Hai perso il tuo scudo del nuovo arrivato' else '' end));
end $$;

--
-- Name: w_raduno_no(uuid, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_raduno_no(p_me uuid, p_raduno bigint) RETURNS text
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare r public.world_raduni;
begin
  select * into r from public.world_raduni where id = p_raduno;
  if r.id is null or r.stato <> 'raduno' or r.partenza <= now() then return 'Il raduno è già partito'; end if;
  if not exists (select 1 from public.world_alleanze_membri where alleanza_id = r.alleanza_id and user_id = p_me) then return 'Non sei in questa alleanza'; end if;
  if exists (select 1 from public.world_raduni_membri where raduno_id = r.id and user_id = p_me) then return 'Ci sei già'; end if;
  if (select count(*) from public.world_raduni_membri where raduno_id = r.id) >= (public.w_pvp_cfg()->>'raduno_max')::int then return 'Il raduno è pieno (10)'; end if;
  return public.w_attacco_no(p_me, public.w_bersaglio(null, r.bid));
end $$;

--
-- Name: w_raduno_rimborsa(bigint, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_raduno_rimborsa(p_raduno bigint, p_carb boolean) RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  update public.world_wallet w set cibo = w.cibo + m.cibo, carb = w.carb + case when p_carb then m.carb else 0 end
  from public.world_raduni_membri m where m.raduno_id = p_raduno and w.user_id = m.user_id; $$;

--
-- Name: w_raid_houses(uuid, timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_raid_houses(p_user uuid, p_slot_t timestamp with time zone) RETURNS TABLE(building_id text, lat double precision, lon double precision, level integer, home boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select h.building_id, h.lat, h.lon, coalesce((select b.level from public.world_buildings b where b.building_id = h.building_id),1), true
    from public.world_homes h where h.user_id = p_user and h.first_at <= p_slot_t
  union all
  select b.building_id, b.lat, b.lon, b.level, false from public.world_buildings b
    where b.owner = p_user and b.bought_at is not null and b.bought_at <= p_slot_t;
$$;

--
-- Name: w_res(uuid, integer, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_res(p_user uuid, p_legno integer, p_cibo integer, p_carb integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare w public.world_wallet; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD');
  gl int; gc int; gf int;
begin
  if p_user is null then return json_build_object('legno',0,'cibo',0,'carb',0); end if;
  w := public.w_wallet(p_user);
  gl := least(greatest(coalesce(p_legno,0),0), 400 - coalesce((w.caps->>('res:legno:'||day))::int,0));
  gc := least(greatest(coalesce(p_cibo,0),0),  400 - coalesce((w.caps->>('res:cibo:'||day))::int,0));
  gf := least(greatest(coalesce(p_carb,0),0),  400 - coalesce((w.caps->>('res:carb:'||day))::int,0));
  gl := greatest(gl,0); gc := greatest(gc,0); gf := greatest(gf,0);
  if gl + gc + gf = 0 then return json_build_object('legno',0,'cibo',0,'carb',0); end if;
  update public.world_wallet set legno = legno + gl, cibo = cibo + gc, carb = carb + gf,
    caps = caps || jsonb_build_object('res:legno:'||day, coalesce((w.caps->>('res:legno:'||day))::int,0) + gl,
                                      'res:cibo:'||day,  coalesce((w.caps->>('res:cibo:'||day))::int,0) + gc,
                                      'res:carb:'||day,  coalesce((w.caps->>('res:carb:'||day))::int,0) + gf)
    where user_id = p_user;
  return json_build_object('legno',gl,'cibo',gc,'carb',gf);
end $$;

--
-- Name: w_restauro_legno(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_restauro_legno(p_level integer, p_danno integer) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select case when p_danno <= 0 then 0 else greatest(5, ceil(p_danno * greatest(p_level, 1) * 0.4))::int end; $$;

--
-- Name: w_restauro_min(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_restauro_min(p_level integer, p_danno integer) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select case when p_danno <= 0 then 0 else greatest(5, ceil(p_danno * greatest(p_level, 1) * 0.3))::int end; $$;

--
-- Name: w_rift(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_rift(p_a uuid, p_b uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists (select 1 from public.world_condo_rifts r where (r.a = p_a and r.b = p_b) or (r.a = p_b and r.b = p_a)); $$;

--
-- Name: w_rinf_no(uuid, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_rinf_no(p_me uuid, p_att bigint) RETURNS text
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare k jsonb := public.w_pvp_cfg(); a public.world_attacchi; km double precision;
begin
  select * into a from public.world_attacchi where id = p_att;
  if a.id is null or a.stato <> 'viaggio' or a.impatto <= now() then return 'Questo attacco è già finito'; end if;
  if p_me = a.vittima then return 'È casa tua: chiedi rinforzi ai tuoi alleati'; end if;
  if p_me = a.attaccante then return 'Sei tu ad attaccare'; end if;
  if not (public.w_are_allies(p_me, a.vittima) or public.w_coinq(p_me, a.vittima)) then return 'Solo i suoi alleati possono mandare rinforzi'; end if;
  if public.w_are_allies(p_me, a.attaccante) or public.w_coinq(p_me, a.attaccante) then return 'Anche chi attacca è tuo alleato: tra alleati non si combatte, resti fuori'; end if;
  if exists (select 1 from public.world_attacchi_rinforzi where attacco_id = p_att and helper = p_me) then return 'La tua squadra è già partita'; end if;
  if (select count(*) from public.world_attacchi_rinforzi where attacco_id = p_att) >= (k->>'rinf_max_n')::int then return 'Ci sono già abbastanza squadre a difenderlo'; end if;
  km := public.w_dist_pt(p_me, a.lat, a.lon);
  if km is null then return 'Ti serve una casa nel mondo'; end if;
  if now() + make_interval(mins => public.w_viaggio_min(km)) > a.impatto then
    return format('Non arrivi in tempo: ti servono %s min, l’impatto è fra %s', public.w_viaggio_min(km), greatest(1, ceil(extract(epoch from a.impatto - now()) / 60))); end if;
  return null;
end $$;

--
-- Name: w_rinf_tot(bigint, timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_rinf_tot(p_att bigint, p_impatto timestamp with time zone) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with k as (select public.w_pvp_cfg() as c),
  r as (select forza, row_number() over (order by forza desc, id) as n from public.world_attacchi_rinforzi where attacco_id = p_att and arrivo <= p_impatto)
  select round(least((k.c->>'rinf_max')::numeric,
    coalesce(sum(r.forza * (k.c->>'rinf_quota')::numeric * (k.c->'calo'->>(least(r.n, 4) - 1)::int)::numeric), 0)), 1)
  from k left join r on true group by k.c; $$;

--
-- Name: w_room(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_room(p_room text) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select case when p_room = 'mondo' then 'mondo'
    else coalesce((select 'z:' || round(h.lat::numeric,1) || ':' || round(h.lon::numeric,1) from public.world_homes h where h.user_id = auth.uid()), 'mondo') end;
$$;

--
-- Name: w_scontri_tick(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_scontri_tick() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare n int := 0; r record;
begin
  for r in update public.world_scontri set stato = 'pronto' where stato = 'viaggio' and arrivo <= now() returning id, user_id, tipo loop
    perform public.w_feed_add('scontro_pronto', r.user_id, r.user_id, null, null,
      r.id || '|' || coalesce((select t.ic || ' ' || t.nome from public.w_zm_tipi() t where t.k = r.tipo), 'Zombie'));
    n := n + 1;
  end loop;
  update public.world_scontri set stato = 'scaduto', fine = now() where stato = 'pronto' and scade < now();
  update public.world_scontri set stato = 'abbandonato', fine = now() where stato = 'lotta' and inizio < now() - interval '15 minutes';
  return n;
end $$;

--
-- Name: w_score(uuid, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_score(p_user uuid, p_week boolean) RETURNS json
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare n int := case when p_week then 14 else 30 end; days int := case when p_week then 7 else 30 end;
  base timestamptz := public.w_next_slot(now()); h public.world_homes; held int := 0; tot int := 0; g int; sid text;
  fort int; lvup int; ind numeric; helps int; al int; act int; earn bigint; since text;
  s_dif int; s_for int; s_casa int; s_sq int; s_cos int; s_cre int;
begin
  select * into h from public.world_homes where user_id = p_user;
  if h.user_id is not null and h.status = 'home' then
    for g in 1..n loop
      exit when base - make_interval(hours => 12*g) < coalesce(h.confirmed_at, h.first_at, now());
      sid := public.w_slot_id(base - make_interval(hours => 12*g)); tot := tot + 1;
      if coalesce(public.w_home_held(p_user, sid), false) then held := held + 1; end if;
    end loop;
  end if;
  s_dif := case when tot = 0 then 0 else round(300.0 * held / tot * least(1, tot / 4.0)) end;
  select coalesce(sum(d.level),0) into fort from public.world_defs d
   where d.building_id in (select building_id from public.world_homes where user_id = p_user union select building_id from public.world_buildings where owner = p_user);
  select coalesce(sum(greatest(b.level,1) - 1),0) into lvup from public.world_buildings b
   where b.owner = p_user or b.building_id = h.building_id;
  s_for := round(200 * least(1, (fort + 2 * lvup) / 30.0));
  select p.indice into ind from public.profili_pubblici p where p.user_id = p_user;
  s_casa := case when ind is null then 0 else round(150 * greatest(0, least(1, (10 - ind) / 10.0))) end;
  since := public.w_slot_id(now() - make_interval(days => days));
  helps := (select count(*) from public.world_help_given where helper = p_user and slot_id >= since)
         + (select count(*) from public.world_shields where giver = p_user and slot_id >= since);
  al := (select count(*) from public.w_allies_of(p_user));
  s_sq := round(100 * least(1, helps / (case when p_week then 5.0 else 20.0 end))) + round(50 * least(1, al / 5.0));
  select count(distinct (l.created_at at time zone 'Europe/Rome')::date) into act from public.world_log l
   where l.user_id = p_user and l.created_at > now() - make_interval(days => days);
  s_cos := round(100 * least(1, act::numeric / days));
  select coalesce(sum(l.delta),0) into earn from public.world_log l where l.user_id = p_user and l.delta > 0 and l.created_at > now() - make_interval(days => days)
    and l.reason not like 'Regalo%' and l.reason not like 'Prestito%' and l.reason not like 'Restituzione%' and l.reason not like 'Kit%' and l.reason not like 'Padrino%';
  s_cre := round(100 * least(1, earn / (case when p_week then 800.0 else 3000.0 end)));
  return json_build_object('tot', s_dif + s_for + s_casa + s_sq + s_cos + s_cre,
    'dif', s_dif, 'forte', s_for, 'casa', s_casa, 'squadra', s_sq, 'costanza', s_cos, 'crescita', s_cre,
    'held', held, 'orde', tot, 'fort', fort, 'lvup', lvup, 'indice', ind, 'helps', helps, 'alleati', al, 'giorni', act, 'giorni_max', days, 'mattoni', earn);
end $$;

--
-- Name: w_scudo_pvp(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_scudo_pvp(p_user uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce((select u.created_at > now() - interval '3 days' from auth.users u where u.id = p_user), false)
     and coalesce((select (w.caps->>'scudo_off')::int from public.world_wallet w where w.user_id = p_user), 0) = 0; $$;

--
-- Name: w_settimana(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_settimana() RETURNS text
    LANGUAGE sql STABLE
    AS $$
  select to_char(now() at time zone 'Europe/Rome', 'IYYY-"W"IW'); $$;

--
-- Name: w_settimana(timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_settimana(p_t timestamp with time zone) RETURNS timestamp with time zone
    LANGUAGE sql STABLE
    AS $$
  select (date_trunc('week', p_t at time zone 'Europe/Rome')) at time zone 'Europe/Rome'; $$;

--
-- Name: w_settle(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_settle(p_user uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare r record;
begin
  for r in select * from public.world_bonus where owner = p_user and not paid and due_at <= now() loop
    if exists (select 1 from public.world_homes where user_id = r.claimant and building_id = r.building_id and status = 'home') then
      perform public.w_pay(r.owner, r.amount, 'Bonus: l’abitante è rimasto nella casa', r.building_id);
    end if;
    update public.world_bonus set paid = true where id = r.id;
  end loop;
end $$;

--
-- Name: w_settle_loans(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_settle_loans(p_user uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare r record; bal int; take int;
begin
  for r in select * from public.world_gifts where kind = 'mattoni' and loan and left_due > 0 and due_at <= now()
             and (to_u = p_user or from_u = p_user) order by due_at limit 20 loop
    select mattoni into bal from public.world_wallet where user_id = r.to_u for update;
    take := least(coalesce(bal,0), r.left_due);
    if take > 0 then
      update public.world_wallet set mattoni = mattoni - take where user_id = r.to_u;
      insert into public.world_log(user_id, delta, reason, seen) values (r.to_u, -take, 'Prestito restituito a @' || public.w_nick(r.from_u), false);
      -- la restituzione non conta come guadagno: non fa salire di livello
      perform public.w_wallet(r.from_u);
      update public.world_wallet set mattoni = mattoni + take where user_id = r.from_u;
      insert into public.world_log(user_id, delta, reason) values (r.from_u, take, 'Prestito restituito da @' || public.w_nick(r.to_u));
      update public.world_gifts set left_due = left_due - take where id = r.id;
    end if;
  end loop;
end $$;

--
-- Name: w_sfida_premi(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sfida_premi() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare da timestamptz := public.w_settimana(now()) - interval '7 days'; a timestamptz := public.w_settimana(now()); u record; pos int; n int := 0; m int;
begin
  if exists (select 1 from public.world_sfide_fatte where settimana = da::date) then return 0; end if;
  insert into public.world_sfide_fatte(settimana) values (da::date);
  for u in select hm.user_id, hm.lat, hm.lon, public.w_sfida_punti(hm.user_id, da, a) as punti from public.world_homes hm loop
    continue when u.punti <= 0;
    select 1 + count(*) into pos from public.world_homes o
      where o.user_id <> u.user_id and public.w_km(u.lat, u.lon, o.lat, o.lon) <= 10 and public.w_sfida_punti(o.user_id, da, a) > u.punti;
    continue when pos > 3;
    m := case pos when 1 then 150 when 2 then 100 else 50 end;
    insert into public.world_sfide_premi(settimana, user_id, posto, punti, mattoni) values (da::date, u.user_id, pos, u.punti, m) on conflict do nothing;
    perform public.w_pay(u.user_id, m, 'Sfida del quartiere: ' || pos || '° posto');
    insert into public.world_feed(kind, actor, target, info) values ('sfida_vinta', null, u.user_id, pos::text);
    n := n + 1;
  end loop;
  return n;
end $$;

--
-- Name: w_sfida_punti(uuid, timestamp with time zone, timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sfida_punti(p_user uuid, p_da timestamp with time zone, p_a timestamp with time zone) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select (coalesce((select sum(uccisi) from public.world_cacce where user_id = p_user and start_at >= p_da and start_at < p_a and uccisi is not null), 0) * 2
        + (select count(*) from public.world_spedizioni where user_id = p_user and stato = 'raccolta' and end_at >= p_da and end_at < p_a) * 5
        + (select count(*) from public.world_eventi_azioni where user_id = p_user and at >= p_da and at < p_a) * 10)::int; $$;

--
-- Name: w_shielded(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_shielded(p_user uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce((select u.created_at > now() - interval '15 days' from auth.users u where u.id = p_user), false)
     and coalesce((select (w.caps->>'scudo_off')::int from public.world_wallet w where w.user_id = p_user), 0) = 0; $$;

--
-- Name: w_slope(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_slope(p_bid text) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select greatest(-0.12, least(0.12, coalesce((select slope from public.world_terrain where building_id = p_bid), 0)))::numeric;
$$;

--
-- Name: w_slot_id(timestamp with time zone); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_slot_id(p_t timestamp with time zone) RETURNS text
    LANGUAGE sql STABLE
    AS $$
  select to_char(p_t at time zone 'Europe/Rome', 'YYYY-MM-DD"-"HH24');
$$;

--
-- Name: w_slot_t(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_slot_t(p_slot text) RETURNS timestamp with time zone
    LANGUAGE sql STABLE
    AS $$
  select (to_timestamp(p_slot, 'YYYY-MM-DD-HH24')::timestamp) at time zone 'Europe/Rome';
$$;

--
-- Name: w_sorpresa(text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sorpresa(p_posto text, p_ciclo integer) RETURNS jsonb
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'public'
    AS $$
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

--
-- Name: w_sped_avvia(uuid, text, text, double precision, double precision, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sped_avvia(me uuid, p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint) RETURNS json
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select public.w_sped_avvia(me, p_kind, p_nome, p_lat, p_lon, p_compagno, null::text); $$;

--
-- Name: w_sped_avvia(uuid, text, text, double precision, double precision, bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sped_avvia(me uuid, p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint, p_casa text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare s public.world_superstite; cp public.world_compagni; k jsonb := public.w_squadra_cfg(); spid uuid; km numeric; c json; en int; mins int; base int; rd int;
  h int; nid bigint; notte boolean; co json; cc int; ck int; w public.world_wallet; mz text; casa text; clat double precision; clon double precision; chi text; cnome text;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_kind not in ('cibo','legno','carb','farmaco','misto','sponsor') then return json_build_object('ok', false, 'msg', 'Posto sconosciuto'); end if;
  if p_lat is null or p_lon is null then return json_build_object('ok', false, 'msg', 'Posto senza posizione'); end if;
  if p_kind = 'sponsor' then
    select sp.id into spid from public.sponsors sp where sp.active and sp.lat is not null
      and public.w_km(p_lat, p_lon, sp.lat, sp.lon) < 0.06 order by public.w_km(p_lat, p_lon, sp.lat, sp.lon) limit 1;
    if spid is null then return json_build_object('ok', false, 'msg', 'Questa attività non è più sponsor: scegli un altro posto'); end if;
  end if;
  s := public.w_sup(me);
  -- una richiesta alla volta per giocatore: energia, scorte e unità non si usano due volte
  select * into s from public.world_superstite where user_id = me for update;
  -- 🏠 casa di partenza (SET-02c correzioni, 077): quella scelta, controllata qui; mai presa dall'app senza verifica
  if p_casa is not null and p_casa <> '' then
    select q.lat, q.lon into clat, clon from public.w_casa_pt(me, p_casa) q;
    if clat is null then return json_build_object('ok', false, 'casa_no', true, 'msg', 'Quella non è una tua casa'); end if;
    casa := p_casa;
  end if;
  if p_compagno is null then
    if (select count(*) from public.world_spedizioni where user_id = me and stato = 'via' and unita = 'io') >= (k->>'sped_personali')::int then
      return json_build_object('ok', false, 'occupato', true, 'msg', 'Sei già fuori in spedizione: raccogli quella prima di ripartire (o manda un 🎒 Esploratore)');
    end if;
    if casa is null then
      -- app di prima o partenza senza casa: casa scelta con 🏠 Da quale casa parti, altrimenti la più vicina (come prima)
      select o.bid, o.lat, o.lon into casa, clat, clon from public.w_sped_origine(me, p_lat, p_lon) o;
    end if;
    chi := coalesce(nullif(s.nome, ''), 'Il tuo superstite');
  else
    perform public.w_squadra_sistema(me);
    select * into cp from public.world_compagni where id = p_compagno and user_id = me for update;
    if cp.id is null then return json_build_object('ok', false, 'msg', 'Compagno non trovato'); end if;
    if cp.spec is distinct from 'esploratore' then return json_build_object('ok', false, 'msg', 'Solo gli 🎒 Esploratori fanno spedizioni'); end if;
    if cp.sped_id is not null or cp.attacco_id is not null or cp.sfollato then
      return json_build_object('ok', false, 'occupato', true, 'msg', cp.nome || ' è già fuori: torna libero dopo il 📦 Raccogli'); end if;
    if cp.bid is null then return json_build_object('ok', false, 'msg', cp.nome || ' non ha un letto: dagli una casa prima'); end if;
    if casa is not null and cp.bid <> casa then
      return json_build_object('ok', false, 'casa_sbagliata', true, 'msg', cp.nome || ' dorme in un’altra casa: parte solo da lì'); end if;
    if cp.salute < (k->>'esploratore_salute_partenza')::numeric then
      return json_build_object('ok', false, 'ferito', true, 'cura', ceil((k->>'salute_max')::numeric - cp.salute)::int * (k->>'cura_cibo')::int,
        'msg', format('%s è al %s%%: parte solo in piena salute. 🩹 Curalo con 🥫 %s', cp.nome, round(cp.salute), ceil((k->>'salute_max')::numeric - cp.salute)::int * (k->>'cura_cibo')::int));
    end if;
    select q.lat, q.lon into clat, clon from public.w_casa_pt(me, cp.bid) q;
    if clat is null then return json_build_object('ok', false, 'msg', cp.nome || ' dorme in una casa che non trovo: spostalo in un’altra'); end if;
    casa := cp.bid; chi := cp.nome;
  end if;
  if clat is not null then km := round(public.w_km(clat, clon, p_lat, p_lon)::numeric, 2); end if;
  cnome := case when exists (select 1 from public.world_homes hh where hh.user_id = me and hh.building_id = casa and hh.status in ('home','pending'))
                then 'Casa tua' else 'Casa comprata' end;
  if km is null then return json_build_object('ok', false, 'msg', 'Ti serve una casa nel mondo: le spedizioni partono da lì'); end if;
  km := greatest(0.2, km);
  if km > public.w_sup_raggio(s.xp, s.abil) then
    return json_build_object('ok', false, 'msg', format('È a %s km%s: il raggio è %s km (sali di grado o usa 🧭 Esploratore)', km,
      case when p_compagno is not null then ' dalla casa di ' || chi else '' end, public.w_sup_raggio(s.xp, s.abil)));
  end if;
  if exists (select 1 from public.world_spedizioni where user_id = me and abs(lat - p_lat) < 0.0003 and abs(lon - p_lon) < 0.0004 and start_at > now() - interval '12 hours') then
    return json_build_object('ok', false, 'msg', 'Ci sei già stato: il posto si riempie di nuovo fra 12 ore');
  end if;
  h := extract(hour from now() at time zone 'Europe/Rome'); notte := h >= 20 or h < 7;
  c := public.w_sped_calc(km, s.abil, s.equip, notte);
  mz := public.w_mz_eff(me, km * 2);
  en := public.w_mz_en(mz, (c->>'energia')::int);
  base := 2 * public.w_viaggio_mz(km, mz) + (public.w_pvp_cfg()->>'sped_ricerca')::int;
  rd := public.w_eq(s.equip, 'radio');
  mins := public.w_radio_durata(base, rd);
  if s.energia < en then
    return json_build_object('ok', false, 'energia_poca', true, 'msg', format('Serve %s energia %s: ne hai %s (una carica ogni %s min, o 🥫 %s = 🔋 1 in 🛒 Bottega). Con un mezzo a motore non serve energia', en, public.w_mz_nome(mz), s.energia, public.w_en_ric(s.abil), (public.w_en_cfg()->>'cibo_per_energia')::int));
  end if;
  co := public.w_sped_costo(km); cc := (co->>'cibo')::int; ck := public.w_mz_carb(mz, km * 2);
  co := json_build_object('cibo', cc, 'carb', ck, 'mezzo', mz, 'cap', public.w_mz_cap(mz), 'radio', rd, 'durata_base', base, 'chi', chi);
  w := public.w_wallet(me);
  if w.cibo < cc or w.carb < ck then
    return json_build_object('ok', false, 'msg', format('Per il viaggio servono 🥫 %s%s: vai di persona con la Lente (gratis) o prendi scorte', cc, case when ck > 0 then ' e ⛽ ' || ck else '' end));
  end if;
  update public.world_wallet set cibo = cibo - cc, carb = carb - ck where user_id = me;
  update public.world_superstite set energia = energia - en,
    energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = me;
  insert into public.world_spedizioni(user_id, kind, nome, lat, lon, km, end_at, rischio, energia, calc, unita, compagno_id, casa, radio, durata_base, casa_lat, casa_lon, casa_nome)
    values (me, p_kind, left(coalesce(nullif(trim(p_nome), ''), 'Posto senza nome'), 60), p_lat, p_lon, km, now() + make_interval(mins => mins), (c->>'rischio')::int, en,
            (c::jsonb || co::jsonb), case when p_compagno is null then 'io' else 'compagno' end, p_compagno, casa, rd, base, clat, clon, cnome)
    returning world_spedizioni.id into nid;
  if p_compagno is not null then update public.world_compagni set sped_id = nid where id = p_compagno; end if;
  if spid is not null then
    update public.world_spedizioni set calc = calc || jsonb_build_object('sponsor', spid) where id = nid;
    insert into public.sponsor_events(sponsor_id, kind) values (spid, 'spedizione');
  end if;
  return json_build_object('ok', true, 'id', nid, 'min', mins, 'min_base', base, 'radio', rd, 'energia', en, 'cibo', cc, 'carb', ck, 'end_at', now() + make_interval(mins => mins),
    'mezzo', mz, 'cap', public.w_mz_cap(mz), 'chi', chi, 'compagno', p_compagno, 'casa', casa, 'casa_nome', cnome,
    'msg', format('🎒 %s è partito da %s %s! Torna fra %s min%s · 🥫 −%s%s%s · bottino ×%s', chi, lower(cnome), public.w_mz_nome(mz), mins,
      case when rd > 0 then format(' (📻 −%s%%)', rd * (k->>'radio_pct')::int) else '' end,
      cc, case when ck > 0 then ' ⛽ −' || ck else '' end, case when en > 0 then ' 🔋 −' || en else '' end, replace(public.w_mz_cap(mz)::text, '.', ',')));
end $$;

--
-- Name: w_sped_calc(numeric, jsonb, jsonb, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sped_calc(p_km numeric, p_abil jsonb, p_equip jsonb, p_notte boolean) RETURNS json
    LANGUAGE sql IMMUTABLE
    AS $$
  select json_build_object(
    'min', least(180, round(10 + 14 * p_km))::int,
    'energia', least(3, 1 + floor(p_km / 2.5))::int,
    'rischio', least(60, greatest(3, round(10 + 4 * p_km - 4 * public.w_ab(p_abil,'combattente') - 5 * public.w_eq(p_equip,'arma')
                 + case when p_notte and public.w_eq(p_equip,'torcia') = 0 then 10 else 0 end)))::int,
    'bottino', round(least(25 + 15 * public.w_eq(p_equip,'zaino'), round(10 + 6 * p_km))
                     * (1 + public.w_prog_tab('esp_bottino', public.w_ab_liv(p_abil,'esploratore')) / 100.0))::int,
    'xp', (10 + round(6 * p_km))::int,
    'tesoro', (public.w_prog_tab('cerc_pct', public.w_ab_liv(p_abil,'cercatore')) + 2 * public.w_eq(p_equip,'torcia'))::int); $$;

--
-- Name: w_sped_costo(numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sped_costo(p_km numeric) RETURNS json
    LANGUAGE sql IMMUTABLE
    AS $$
  select json_build_object('cibo', (2 + ceil(p_km))::int, 'carb', case when p_km > 3 then ceil(p_km / 3)::int else 0 end); $$;

--
-- Name: w_sped_km(uuid, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sped_km(p_user uuid, p_lat double precision, p_lon double precision) RETURNS numeric
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select round(public.w_dist_pt(p_user, p_lat, p_lon)::numeric, 2); $$;

--
-- Name: w_sped_origine(uuid, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sped_origine(p_user uuid, p_lat double precision, p_lon double precision) RETURNS TABLE(bid text, lat double precision, lon double precision)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with c as (select caps->'partenza' as p from public.world_wallet where user_id = p_user),
  x as (select h.building_id as bid, h.lat, h.lon from public.world_homes h where h.user_id = p_user
        union all select b.building_id, b.lat, b.lon from public.world_buildings b where b.owner = p_user)
  select x.bid, x.lat, x.lon from x left join c on true
  order by (c.p is not null and x.bid = c.p->>'bid' and (c.p->>'at')::timestamptz > now() - interval '30 minutes') desc,
           public.w_km(x.lat, x.lon, p_lat, p_lon)
  limit 1; $$;

--
-- Name: w_sped_tick(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sped_tick() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare n int;
begin
  with t as (update public.world_spedizioni set avvisato = true where stato = 'via' and not avvisato and end_at <= now() returning user_id, nome)
  insert into public.world_feed(kind, actor, target, info) select 'sped_ok', null, user_id, nome from t;
  get diagnostics n = row_count;
  return n;
end $$;

--
-- Name: w_squadra(bigint, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_squadra(p_raduno bigint, p_vittima uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with k as (select public.w_pvp_cfg() as c),
  m as (select user_id, forza, row_number() over (order by forza desc, joined_at) as n from public.world_raduni_membri
        where raduno_id = p_raduno and not public.w_are_allies(user_id, p_vittima) and not public.w_coinq(user_id, p_vittima) and user_id <> p_vittima),
  w as (select m.user_id, m.forza, round(m.forza * (k.c->'calo'->>(least(m.n, 4) - 1)::int)::numeric, 1) as c from m, k)
  select jsonb_build_object('forza', coalesce(round(sum(c), 1), 0),
    'membri', coalesce(jsonb_agg(jsonb_build_object('u', user_id, 'nick', public.w_nick(user_id), 'f', forza, 'c', c) order by c desc), '[]'::jsonb)) from w; $$;

--
-- Name: w_squadra_cfg(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_squadra_cfg() RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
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
    'migrazione_salute_feriti', 83,
    -- SET-02c (075): esplorazioni
    'radio_pct', 5, 'radio_max', 3,   -- −5% di durata delle spedizioni per livello della Radio (0–3)
    'sped_personali', 1,              -- spedizioni personali del superstite principale nello stesso momento
    'sped_ko_danno', 0,               -- ferita all'Esploratore se la spedizione va male (0 = nessuna, come prima)   -- 074: chi era ferito prima diventa 83%
    -- chiavi di prima (065), lette solo dalle vecchie app
    'forza_base', 5, 'forza_gradi', 0, 'ferita_ore', 0); $$;

--
-- Name: w_squadra_feriti(uuid, text, bigint, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_squadra_feriti(p_user uuid, p_bid text, p_attacco bigint, p_grav integer) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: w_squadra_letti(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_squadra_letti(p_user uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare r record; lb text;
begin
  if p_user is null then return; end if;
  insert into public.world_squadra(user_id) values (p_user) on conflict do nothing;
  perform 1 from public.world_squadra where user_id = p_user for update;
  -- chi era partito con un attacco già finito torna
  update public.world_compagni c set attacco_id = null where c.user_id = p_user and c.attacco_id is not null
    and not exists (select 1 from public.world_attacchi a where a.id = c.attacco_id and a.stato = 'viaggio');
  for r in select c.id, (c.attacco_id is not null or c.sped_id is not null) as fuori from public.world_compagni c
            where c.user_id = p_user
              and ((c.bid is not null and not exists (select 1 from public.w_case_possedute(p_user) p where p.bid = c.bid))
                   or (c.bid is null and c.sfollato))
            order by (c.attacco_id is not null or c.sped_id is not null) desc, c.salute desc, c.id loop
    lb := public.w_letto_libero(p_user);
    if lb is not null then
      update public.world_compagni set bid = lb, sfollato = false where id = r.id;
    elsif r.fuori then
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

--
-- Name: w_squadra_pts(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_squadra_pts(p_bid text) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select round(coalesce(sum(public.w_comp_val(c.salute, (public.w_squadra_cfg()->>'forza_difensore')::numeric)), 0))::int
  from public.world_compagni c
  where c.bid = p_bid and c.spec = 'difensore' and c.attacco_id is null
    and exists (select 1 from public.w_case_letti(c.user_id) l where l.bid = c.bid); $$;

--
-- Name: w_squadra_sistema(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_squadra_sistema(p_user uuid) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: w_squadra_tick(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_squadra_tick() RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare u uuid;
begin
  for u in select distinct user_id from public.world_compagni union select distinct user_id from public.world_reclute loop
    perform public.w_squadra_sistema(u);
  end loop;
end $$;

--
-- Name: w_stesso(text, double precision, double precision, text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_stesso(p_xbid text, p_xlat double precision, p_xlon double precision, p_base text, p_lat double precision, p_lon double precision) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select split_part(p_xbid, '#', 1) = p_base or public.w_km(p_xlat, p_xlon, p_lat, p_lon) < 0.025
      or exists (select 1 from public.world_complessi c where c.base = p_base
                  and c.lat between p_xlat - 0.0001 and p_xlat + 0.0001 and c.lon between p_xlon - 0.00014 and p_xlon + 0.00014
                  and public.w_km(c.lat, c.lon, p_xlat, p_xlon) <= 0.008); $$;

--
-- Name: world_superstite; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_superstite (
    user_id uuid NOT NULL,
    xp integer DEFAULT 0 NOT NULL,
    abil jsonb DEFAULT '{}'::jsonb NOT NULL,
    equip jsonb DEFAULT '{}'::jsonb NOT NULL,
    energia integer DEFAULT 10 NOT NULL,
    energia_at timestamp with time zone DEFAULT now() NOT NULL,
    serie integer DEFAULT 0 NOT NULL,
    serie_day date,
    share_day date,
    inviti_reg integer,
    inviti_val integer,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    bombe integer DEFAULT 0 NOT NULL,
    scudi integer DEFAULT 0 NOT NULL,
    nome text,
    avatar jsonb DEFAULT '{}'::jsonb NOT NULL,
    stat jsonb DEFAULT '{}'::jsonb NOT NULL,
    cuori integer,
    cuori_at timestamp with time zone
);

--
-- Name: w_sup(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sup(p_user uuid) RETURNS public.world_superstite
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare s public.world_superstite; mx int; ric int; n int;
begin
  insert into public.world_superstite(user_id) values (p_user) on conflict (user_id) do nothing;
  select * into s from public.world_superstite where user_id = p_user for update;
  mx := public.w_en_max(s.abil); ric := public.w_en_ric(s.abil);
  if s.energia >= mx then
    if s.energia_at < now() - interval '1 minute' then
      s.energia_at := now(); update public.world_superstite set energia_at = s.energia_at where user_id = p_user;
    end if;
  else
    n := floor(extract(epoch from (now() - s.energia_at)) / 60.0 / ric)::int;
    if n > 0 then
      if s.energia + n >= mx then s.energia := mx; s.energia_at := now();
      else s.energia := s.energia + n; s.energia_at := s.energia_at + make_interval(mins => n * ric); end if;
      update public.world_superstite set energia = s.energia, energia_at = s.energia_at where user_id = p_user;
    end if;
  end if;
  return s;
end $$;

--
-- Name: w_sup_cfg(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sup_cfg() RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object('provvisorio', true, 'max_lavori', 2,
    'durata', jsonb_build_array(30, 90, 300, 600, 900, 1800, 3600, 7200, 14400, 21600, 28800, 43200, 57600, 72000, 86400),
    'richiesto', jsonb_build_array(1, 1, 2, 3, 4, 5, 6, 8, 10, 12, 14, 16, 18, 20, 22),
    'stat_max', 15,
    'stat', jsonb_build_object('vita', 10, 'forza', 2, 'difesa', 2, 'agilita', 2),          -- beneficio per grado
    'base', jsonb_build_object('vita', 100, 'forza', 10, 'difesa', 8, 'agilita', 8),
    'per_grado', jsonb_build_object('vita', 8, 'forza', 1, 'difesa', 1, 'agilita', 1),     -- crescita col grado del superstite
    'abil_fascia', 2, 'equip_fascia', jsonb_build_array(4, 7, 10),
    'equip_richiesto', jsonb_build_array(1, 5, 10)); $$;

--
-- Name: w_sup_costo_stat(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sup_costo_stat(p_g integer) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object('legno', round(8 * power(greatest(p_g,1), 1.7))::int, 'mattoni', case when p_g >= 3 then round(5 * power(p_g, 1.8))::int else 0 end); $$;

--
-- Name: w_sup_durata(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sup_durata(p_fascia integer) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select (public.w_sup_cfg()->'durata'->>(public.w_sup_fascia(p_fascia) - 1))::int; $$;

--
-- Name: w_sup_fascia(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sup_fascia(p_g integer) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$ select least(15, greatest(1, coalesce(p_g, 1))); $$;

--
-- Name: w_sup_inviti(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sup_inviti(p_user uuid) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare s public.world_superstite; reg int; val int; dr int; dv int;
begin
  s := public.w_sup(p_user);
  select count(*), count(*) filter (where indice is not null) into reg, val
    from public.profili_pubblici where invitato_da = left(p_user::text, 8) and user_id <> p_user;
  if s.inviti_reg is null then
    -- prima volta: gli amici di prima della 020 contano già (i loro 🧱 150 erano già stati dati), premio ridotto una volta sola
    update public.world_superstite set inviti_reg = reg, inviti_val = val, xp = xp + 50 * least(reg, 10) where user_id = p_user;
    return json_build_object('nuovi', 0, 'valutati', 0);
  end if;
  dr := least(10, greatest(0, reg - s.inviti_reg)); dv := least(10, greatest(0, val - coalesce(s.inviti_val, 0)));
  if dr + dv = 0 then return json_build_object('nuovi', 0, 'valutati', 0); end if;
  update public.world_superstite set inviti_reg = reg, inviti_val = val, xp = xp + 50 * dr + 150 * dv where user_id = p_user;
  if dr > 0 then perform public.w_en_add(p_user, 2 * dr); end if;
  perform public.w_res(p_user, 10 * dr + 20 * dv, 10 * dr + 20 * dv, 5 * dr + 10 * dv);
  return json_build_object('nuovi', dr, 'valutati', dv);
end $$;

--
-- Name: w_sup_lavori_tick(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sup_lavori_tick() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare l public.world_sup_lavori; n int := 0;
begin
  for l in select * from public.world_sup_lavori where stato = 'lavori' and fine <= now() order by fine limit 200 for update skip locked loop
    if l.tipo = 'stat' then
      update public.world_superstite set stat = jsonb_set(stat, array[l.chiave], to_jsonb(greatest(coalesce((stat->>l.chiave)::int, 0), l.grado))) where user_id = l.user_id;
    elsif l.tipo = 'abil' then
      update public.world_superstite set abil = jsonb_set(abil, array[l.chiave], to_jsonb(least((public.w_prog_cfg()->>'abil_max')::int, greatest(public.w_ab_liv(abil, l.chiave), l.grado)))) where user_id = l.user_id;
    else
      update public.world_superstite set equip = jsonb_set(equip, array[l.chiave], to_jsonb(greatest(public.w_eq(equip, l.chiave), l.grado))) where user_id = l.user_id;
    end if;
    update public.world_sup_lavori set stato = 'finito' where id = l.id;
    perform public.w_feed_add('sup_lavoro', l.user_id, l.user_id, null, null, l.tipo || '|' || l.chiave || '|' || l.grado);
    n := n + 1;
  end loop;
  return n;
end $$;

--
-- Name: w_sup_lavoro_nuovo(uuid, text, text, integer, integer, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sup_lavoro_nuovo(p_user uuid, p_tipo text, p_chiave text, p_grado integer, p_fascia integer, p_costo jsonb) RETURNS json
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select public.w_sup_lavoro_secs(p_user, p_tipo, p_chiave, p_grado, public.w_sup_durata(p_fascia), p_costo); $$;

--
-- Name: w_sup_lavoro_secs(uuid, text, text, integer, integer, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sup_lavoro_secs(p_user uuid, p_tipo text, p_chiave text, p_grado integer, p_secs integer, p_costo jsonb) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare x public.world_sup_lavori; mins int; l int := coalesce((p_costo->>'legno')::int, 0); m int := coalesce((p_costo->>'mattoni')::int, 0);
begin
  if (select count(*) from public.world_sup_lavori where user_id = p_user and stato = 'lavori') >= (public.w_prog_cfg()->>'max_lavori')::int then
    return json_build_object('ok', false, 'msg', 'Hai già 2 sviluppi in corso: aspetta o completali con 💎'); end if;
  if exists (select 1 from public.world_sup_lavori where user_id = p_user and tipo = p_tipo and chiave = p_chiave and stato = 'lavori') then
    return json_build_object('ok', false, 'msg', 'Questo sviluppo è già in corso'); end if;
  update public.world_wallet set legno = legno - l, mattoni = mattoni - m where user_id = p_user and legno >= l and mattoni >= m;
  if not found then return json_build_object('ok', false, 'msg', format('Servono 🪵 %s%s', l, case when m > 0 then ' e 🧱 ' || m else '' end)); end if;
  if m > 0 then insert into public.world_log(user_id, delta, reason, seen) values (p_user, -m, 'Sviluppo del superstite: ' || p_chiave || ' ' || p_grado, true); end if;
  insert into public.world_sup_lavori(user_id, tipo, chiave, grado, fine, costo)
    values (p_user, p_tipo, p_chiave, p_grado, now() + make_interval(secs => p_secs), p_costo) returning * into x;
  mins := ceil(extract(epoch from x.fine - now()) / 60);
  return json_build_object('ok', true, 'id', x.id, 'fine', x.fine,
    'msg', format('⏳ Sviluppo avviato: pronto fra %s', case when mins >= 1440 then (mins / 1440) || ' g ' || (mins % 1440 / 60) || ' h'
                                                            when mins >= 60 then (mins / 60) || ' h ' || (mins % 60) || ' min' else greatest(1, mins) || ' min' end));
exception when unique_violation then return json_build_object('ok', false, 'msg', 'Questo sviluppo è già in corso');
end $$;

--
-- Name: w_sup_raggio(integer, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sup_raggio(p_xp integer, p_abil jsonb) RETURNS numeric
    LANGUAGE sql IMMUTABLE
    AS $$
  select least((c->>'raggio_tetto')::int + e, (c->>'raggio_base')::int + (public.w_grado(p_xp) - 1) + e)::numeric
  from (select public.w_prog_cfg() c, public.w_prog_tab('esp_km', public.w_ab_liv(p_abil, 'esploratore'))::int e) x; $$;

--
-- Name: w_sup_richiesto(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sup_richiesto(p_fascia integer) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select (public.w_sup_cfg()->'richiesto'->>(public.w_sup_fascia(p_fascia) - 1))::int; $$;

--
-- Name: w_sup_stats(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_sup_stats(p_user uuid) RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with s as (select coalesce(public.w_grado(x.xp), 1) as g, coalesce(x.stat, '{}'::jsonb) as st from public.world_superstite x where x.user_id = p_user),
       k as (select public.w_sup_cfg() as c)
  select jsonb_build_object('grado', s.g,
    'vita', (k.c->'base'->>'vita')::int + (k.c->'per_grado'->>'vita')::int * (s.g - 1) + (k.c->'stat'->>'vita')::int * coalesce((s.st->>'vita')::int, 0),
    'forza', (k.c->'base'->>'forza')::int + (k.c->'per_grado'->>'forza')::int * (s.g - 1) + (k.c->'stat'->>'forza')::int * coalesce((s.st->>'forza')::int, 0),
    'difesa', (k.c->'base'->>'difesa')::int + (k.c->'per_grado'->>'difesa')::int * (s.g - 1) + (k.c->'stat'->>'difesa')::int * coalesce((s.st->>'difesa')::int, 0),
    'agilita', (k.c->'base'->>'agilita')::int + (k.c->'per_grado'->>'agilita')::int * (s.g - 1) + (k.c->'stat'->>'agilita')::int * coalesce((s.st->>'agilita')::int, 0))
  from s, k; $$;

--
-- Name: w_target(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_target(p_bid text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare p public.world_presidi; b public.world_buildings; h public.world_homes; bid text;
begin
  if p_bid like 'pres:%' then
    select * into p from public.world_presidi where id = substr(p_bid, 6);
    if p.id is null then return json_build_object('tipo','none'); end if;
    return json_build_object('tipo','pres','bid','pres:' || p.id,'owner',p.holder,'lat',p.lat,'lon',p.lon,'level',1,'nome',p.name);
  end if;
  select * into h from public.world_homes where building_id = p_bid and status = 'home' limit 1;
  if h.user_id is not null then
    return json_build_object('tipo','home','bid',h.building_id,'owner',h.user_id,'lat',h.lat,'lon',h.lon,
      'level',coalesce((select level from public.world_buildings where building_id = h.building_id),1)); end if;
  bid := public.w_canon(p_bid, p_lat, p_lon);
  select * into b from public.world_buildings where building_id = bid and owner is not null;
  if b.building_id is null then return json_build_object('tipo','none'); end if;
  return json_build_object('tipo','owned','bid',b.building_id,'owner',b.owner,'lat',b.lat,'lon',b.lon,'level',b.level);
end $$;

--
-- Name: w_testo_pulito(text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_testo_pulito(p text, p_max integer) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  select nullif(left(btrim(regexp_replace(regexp_replace(coalesce(p, ''), '[[:cntrl:]|<>]', ' ', 'g'), '\s+', ' ', 'g')), p_max), ''); $$;

--
-- Name: w_threats_of(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_threats_of(p_user uuid) RETURNS json
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare nid text := public.w_slot_id(public.w_next_slot(now())); wl int; up int; out json[] := '{}'; h record;
  s numeric; ev text; hh int; sp json; ssum numeric; mw numeric; tr numeric; dt int; amin int; amax int; pb int; ex int;
begin
  if p_user is null then return '[]'::json; end if;
  wl := least(greatest(public.w_lvl_of(p_user),1),30); up := public.w_upower(p_user, nid); hh := coalesce(nullif(right(nid,2),'')::int,21);
  for h in
    select hm.building_id as bid, true as home, coalesce((select bb.level from public.world_buildings bb where bb.building_id = hm.building_id),1) as lvl, hm.lat, hm.lon from public.world_homes hm where hm.user_id = p_user
    union all select bb.building_id, false, bb.level, bb.lat, bb.lon from public.world_buildings bb where bb.owner = p_user
  loop
    s := public.w_slope(h.bid); ev := public.w_wxev(h.bid, nid); mw := public.w_zm('walker', s, ev, hh); tr := 1 - 0.06*least(public.w_defe(h.bid,'trappole'),3);
    select coalesce(json_agg(json_build_object('k', t.k, 'base', round(t.base*(1+0.03*wl),4), 'mod', round(public.w_zm(t.k,s,ev,hh),4),
             'dk', t.dk, 'dl', public.w_defe(h.bid,t.dk), 'dk2', t.dk2, 'dl2', public.w_defe(h.bid,t.dk2),
             'p', round(t.base*(1+0.03*wl)*public.w_zm(t.k,s,ev,hh)*(1-0.3*least(public.w_defe(h.bid,t.dk),3))*(1-0.15*least(public.w_defe(h.bid,t.dk2),3)),1)) order by t.minl), '[]'::json),
           coalesce(sum(t.base*(1+0.03*wl)*public.w_zm(t.k,s,ev,hh)*(1-0.3*least(public.w_defe(h.bid,t.dk),3))*(1-0.15*least(public.w_defe(h.bid,t.dk2),3))),0)
      into sp, ssum from public.w_ztypes() t where wl >= t.minl;
    pb := public.w_pres_bonus(h.bid, nid); ex := public.w_casa_extra(h.bid, nid);
    dt := 45 + 12*greatest(h.lvl,1) + (case when h.home then 5 + public.w_condo_bonus(p_user) else 0 end) + up + pb + ex;
    amin := round((30+2*wl)*mw*tr + ssum); amax := round((30+2*wl+49)*mw*tr + ssum);
    out := out || json_build_object('bid', h.bid, 'home', h.home, 'level', h.lvl, 'lat', h.lat, 'lon', h.lon, 'def', dt, 'bonus', up, 'pres', pb, 'extra', ex, 'condo', case when h.home then public.w_condo_bonus(p_user) else 0 end,
      'wl', wl, 'slope', round(s,3), 'ev', ev, 'temp', (select x.temp from public.world_wx x where x.building_id = h.bid and x.slot_id = nid), 'hh', hh, 'mw', round(mw,4),
      'std_min', 30+2*wl, 'std_max', 30+2*wl+49, 'specials', sp, 'atk_min', amin, 'atk_max', amax,
      'chance', greatest(0, least(100, round((dt - amin + 1)::numeric / greatest(1, amax - amin + 1) * 100))),
      'defs', (select coalesce(json_object_agg(kind, level), '{}'::json) from public.world_defs where building_id = h.bid),
      'defe', (select coalesce(json_object_agg(kind, public.w_defe(h.bid, kind)), '{}'::json) from public.world_defs where building_id = h.bid),
      'danni', (select coalesce(json_object_agg(kind, danno), '{}'::json) from public.world_defs where building_id = h.bid and danno > 0));
  end loop;
  return array_to_json(out);
end $$;

--
-- Name: w_tr_att_feriti(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_tr_att_feriti() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: w_tr_att_fine(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_tr_att_fine() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if old.stato <> 'viaggio' or new.stato = 'viaggio' then return new; end if;
  update public.world_compagni set attacco_id = null where attacco_id = new.id;
  return new;
end $$;

--
-- Name: w_tr_att_squadra(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_tr_att_squadra() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: w_tr_casa_pos(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_tr_casa_pos() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  update public.profili_pubblici set lat_r = lat_r where user_id = new.user_id and lat_r is not null;
  return new;
end $$;

--
-- Name: w_tr_dm(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_tr_dm() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin perform public.w_feed_add('dm', new.from_u, new.to_u, null, null, left(case when new.body = '' and new.foto is not null then '📷 Foto' else new.body end, 60)); return new; end $$;

--
-- Name: w_tr_feed(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_tr_feed() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if tg_table_name = 'world_homes' then
    if new.status = 'home' and (tg_op = 'INSERT' or old.status is distinct from 'home') then perform public.w_feed_add('join', new.user_id, null, new.lat, new.lon, null); end if;
  elsif tg_table_name = 'world_buildings' then
    if new.owner is not null and (tg_op = 'INSERT' or old.owner is distinct from new.owner) then perform public.w_feed_add('buy', new.owner, null, new.lat, new.lon, case when public.w_is_npc(new.building_id) then 'npc' end); end if;
  elsif tg_table_name = 'world_help' then
    perform public.w_feed_add('ask', new.user_id, null, null, null, null);
    insert into public.world_feed(kind, actor, target) select 'ask_ally', new.user_id, a from public.w_allies_of(new.user_id) a;
  elsif tg_table_name = 'world_help_given' then perform public.w_feed_add('help', new.helper, new.target, null, null, null);
  elsif tg_table_name = 'world_attack_given' then perform public.w_feed_add('attack', new.attacker, new.target, null, null, null);
  elsif tg_table_name = 'world_curses' then perform public.w_feed_add('curse', new.attacker, new.target, null, null, new.kind);
  elsif tg_table_name = 'world_shields' then perform public.w_feed_add('shield', new.giver, new.target, null, null, null);
  elsif tg_table_name = 'world_gifts' then perform public.w_feed_add('gift', new.from_u, new.to_u, null, null, case when new.loan then 'prestito' else new.kind end);
  elsif tg_table_name = 'world_allies' then
    if new.status = 'ok' and (tg_op = 'INSERT' or old.status is distinct from 'ok') then perform public.w_feed_add('ally', new.requester, new.target, null, null, null);
    elsif tg_op = 'INSERT' then perform public.w_feed_add('ally_req', new.requester, new.target, null, null, null); end if;
  elsif tg_table_name = 'world_shouts' then perform public.w_feed_add('shout', new.from_u, new.to_u, null, null, new.code::text);
  end if;
  return new;
end $$;

--
-- Name: w_tr_feed_push(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_tr_feed_push() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare s text;
begin
  if new.target is null or new.target = new.actor then return new; end if;
  if not exists (select 1 from public.push_subs where user_id = new.target) then return new; end if;
  begin
    select cron_secret into s from public.push_keys where id = 1;
    if s is null then return new; end if;
    perform net.http_post(
      url := 'https://wmweptdpfworispqjhto.supabase.co/functions/v1/zsh-push',
      headers := '{"Content-Type":"application/json"}'::jsonb,
      body := jsonb_build_object('task','feed','user',new.target,'secret',s));
  exception when others then null; -- mai bloccare l'azione del giocatore: ci pensa il giro dei 10 minuti
  end;
  return new;
end $$;

--
-- Name: w_tr_gruppo_msg(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_tr_gruppo_msg() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: w_tr_invite_join(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_tr_invite_join() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare inv uuid;
begin
  if new.invitato_da is null or (tg_op = 'UPDATE' and old.invitato_da is not distinct from new.invitato_da) then return new; end if;
  select u.id into inv from auth.users u where left(u.id::text, 8) = new.invitato_da and u.id <> new.user_id limit 1;
  if inv is null then return new; end if;
  insert into public.world_feed(kind, actor, target, info) values ('invite_join', new.user_id, inv, null);
  return new;
end $$;

--
-- Name: w_tr_letti_casa(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_tr_letti_casa() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if tg_op = 'UPDATE' and new.owner is not distinct from old.owner then return null; end if;
  if old.owner is not null and exists (select 1 from public.world_compagni c where c.user_id = old.owner) then
    perform public.w_squadra_letti(old.owner);
  end if;
  return null;
end $$;

--
-- Name: w_tr_orda_feriti(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_tr_orda_feriti() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: w_tr_pos_casa(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_tr_pos_casa() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare h record;
begin
  if new.lat_r is null or new.lon_r is null then return new; end if;
  select lat, lon into h from public.world_homes where user_id = new.user_id and status in ('home','pending');
  if found then
    new.lat_r := round((round(h.lat / 0.002) * 0.002)::numeric, 4);
    new.lon_r := round((round(h.lon / 0.0028) * 0.0028)::numeric, 4);
  end if;
  return new;
end $$;

--
-- Name: w_tr_salvato(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_tr_salvato() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if exists (select 1 from public.world_eventi e where e.id = new.evento_id and e.kind = 'salva') then perform public.w_compagno_nuovo(new.user_id); end if;
  return new;
end $$;

--
-- Name: w_upower(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_upower(p_user uuid, p_slot text) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with pr as (select w.user_id, coalesce((w.caps->>('prep:'||p_slot))::int,0) = 1 as ok from public.world_wallet w),
  x as (
    select (case when coalesce((select ok from pr where user_id = p_user), false) then 15 else 0 end) as prep,
      least(5, coalesce((select (caps->>'rs')::int from public.world_wallet where user_id = p_user),0)) as rs,
      (select coalesce(sum(pts),0) from public.world_help_given where target = p_user and slot_id = p_slot)::int as helps,
      (select count(*) from public.world_shields where target = p_user and slot_id = p_slot)::int as sh,
      (select count(*) from public.w_allies_of(p_user) a(u) join pr on pr.user_id = a.u where pr.ok)::int as ap,
      (select count(*) from public.w_allies_of(p_user) a(u) join pr on pr.user_id = a.u where pr.ok and public.w_coinq(p_user, a.u))::int as cq,
      (select coalesce(sum(pts),0) from public.world_attack_given where target = p_user and slot_id = p_slot)::int as atk,
      (select count(*) from public.world_curses where target = p_user and slot_id = p_slot and kind = 'nebbia')::int as fog,
      (select count(*) from public.world_curses where target = p_user and slot_id = p_slot and kind = 'sabotaggio')::int as sab)
  select prep + 2 * rs + least(24, helps) + least(10, 5 * sh) + (case when ap >= 3 then 5 else 0 end) + least(9, 3 * cq)
       - least(35, least(30, atk) + least(10, 5 * fog) + (case when sab > 0 and prep > 0 then 15 else 0 end))
  from x;
$$;

--
-- Name: w_usura_difese(text, text, integer, numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_usura_difese(p_bid text, p_slot text, p_lvl integer, p_r numeric) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare wl int := least(greatest(p_lvl, 1), 30); s numeric; ev text; hh int; t record; m numeric; d int; out jsonb := '{}'::jsonb;
begin
  if p_r < 0.5 then return out; end if;
  s := public.w_slope(p_bid); ev := public.w_wxev(p_bid, p_slot); hh := coalesce(nullif(right(p_slot, 2), '')::int, 21);
  for t in select 'walker'::text as k, 'trappole'::text as dk, 8 as w
           union all select z.k, z.dk, 12 from public.w_ztypes() z where wl >= z.minl
           union all select z.k, z.dk2, 6 from public.w_ztypes() z where wl >= z.minl loop
    m := public.w_zm(t.k, s, ev, hh);
    select floor(t.w * p_r * m / (1 + 0.5 * level))::int into d from public.world_defs where building_id = p_bid and kind = t.dk and level > 0;
    if d is null or d < 3 then continue; end if;
    update public.world_defs set danno = least(100, danno + d) where building_id = p_bid and kind = t.dk;
    out := out || jsonb_build_object(t.dk, coalesce((out->>t.dk)::int, 0) + d);
  end loop;
  return out;
end $$;

--
-- Name: w_viaggio_min(double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_viaggio_min(p_km double precision) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select case when auth.uid() is not null then public.w_viaggio_mz(p_km, public.w_mz_eff(auth.uid(), p_km))
    else coalesce((select (x->>1)::int from jsonb_array_elements(public.w_pvp_cfg()->'viaggio') with ordinality t(x, i)
                   where coalesce(p_km, 0) <= (x->>0)::numeric order by i limit 1), (public.w_pvp_cfg()->>'viaggio_oltre')::int) end; $$;

--
-- Name: w_viaggio_mz(double precision, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_viaggio_mz(p_km double precision, p_mz text) RETURNS integer
    LANGUAGE sql IMMUTABLE
    AS $$
  select least(1440, greatest(3, (public.w_pvp_cfg()->>'viaggio_base')::int
    + ceil(coalesce(p_km, 0) / greatest(1, coalesce((public.w_pvp_cfg()->'velocita'->>coalesce(p_mz, 'piedi'))::numeric, 5)) * 60)::int)); $$;

--
-- Name: w_vicino_alleanza(uuid, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_vicino_alleanza(p_user uuid, p_aid bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select exists (select 1 from public.w_ancora(p_user, p_aid)); $$;

--
-- Name: w_votanti(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_votanti(p_aid bigint) RETURNS uuid[]
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce(array_agg(u order by att desc, dal), '{}') from (
    select m.user_id as u, public.w_attivita(m.user_id) as att, m.dal from public.world_alleanze_membri m
    where m.alleanza_id = p_aid order by att desc, m.dal limit 3) x; $$;

--
-- Name: world_wallet; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_wallet (
    user_id uuid NOT NULL,
    mattoni integer DEFAULT 0 NOT NULL,
    lifetime integer DEFAULT 0 NOT NULL,
    caps jsonb DEFAULT '{}'::jsonb NOT NULL,
    last_rent timestamp with time zone DEFAULT now() NOT NULL,
    legno integer DEFAULT 0 NOT NULL,
    cibo integer DEFAULT 0 NOT NULL,
    carb integer DEFAULT 0 NOT NULL,
    gemme integer DEFAULT 0 NOT NULL,
    CONSTRAINT world_wallet_gemme_check CHECK ((gemme >= 0))
);

--
-- Name: w_wallet(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_wallet(p_user uuid) RETURNS public.world_wallet
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare w public.world_wallet;
begin
  insert into public.world_wallet(user_id) values (p_user) on conflict (user_id) do nothing;
  select * into w from public.world_wallet where user_id = p_user;
  return w;
end $$;

--
-- Name: w_wxev(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_wxev(p_bid text, p_slot text) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce((select ev from public.world_wx where building_id = p_bid and slot_id = p_slot), 'calma');
$$;

--
-- Name: w_xp(uuid, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_xp(p_user uuid, p_n integer) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare x int; prima int;
begin
  if p_user is null or coalesce(p_n,0) <= 0 then return 0; end if;
  select xp into prima from public.world_superstite where user_id = p_user for update;
  insert into public.world_superstite(user_id, xp) values (p_user, p_n)
    on conflict (user_id) do update set xp = public.world_superstite.xp + excluded.xp returning xp into x;
  perform public.w_gemme_livello(p_user, public.w_grado(coalesce(prima, 0)), public.w_grado(x));
  return x;
end $$;

--
-- Name: w_zm(text, numeric, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_zm(k text, s numeric, ev text, hh integer) RETURNS numeric
    LANGUAGE sql IMMUTABLE
    AS $$
  select greatest(0.3, least(1.8,
    (case k when 'runner' then 1-4*s when 'brute' then 1-3*s when 'boss' then 1-2*s when 'walker' then 1-s when 'casco' then 1-s when 'ombra' then 1-s else 1 end)
    * (case ev
        when 'pioggia' then (case k when 'runner' then 0.7 when 'walker' then 0.9 when 'scavatore' then 1.3 when 'ombra' then 1.1 else 1 end)
        when 'neve' then (case k when 'runner' then 0.5 when 'walker' then 0.8 when 'scavatore' then 0.6 when 'brute' then 0.8 else 1 end)
        when 'nebbia' then (case k when 'ombra' then 1.6 when 'runner' then 0.9 else 1 end)
        when 'blackout' then (case k when 'ombra' then 1.6 else 1.05 end)
        when 'luna' then 1.15 else 1 end)
    * (case when k = 'ombra' then (case when hh >= 18 then 1.2 else 0.6 end) else 1 end)));
$$;

--
-- Name: w_zm_inc(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_zm_inc(p_zid text, p_tipo text) RETURNS jsonb
    LANGUAGE plpgsql IMMUTABLE
    SET search_path TO 'public'
    AS $$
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

--
-- Name: w_zm_ora(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_zm_ora() RETURNS bigint
    LANGUAGE sql STABLE
    AS $$ select floor(extract(epoch from now()) / 3600)::bigint; $$;

--
-- Name: w_zm_qua(integer, integer, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_zm_qua(p_i integer, p_j integer, p_ora bigint) RETURNS json
    LANGUAGE sql IMMUTABLE
    AS $$
  with h as (select abs(hashtext(p_i || ':' || p_j || ':' || p_ora)) as a, abs(hashtext('t' || p_i || ':' || p_j || ':' || p_ora)) as b,
                    abs(hashtext('c' || p_i || ':' || p_j || ':' || p_ora)) as c),
  r as (select a, b, c, case when b % 100 < 60 then 1 when b % 100 < 85 then 2 when b % 100 < 97 then 3 else 4 end as rar from h),
  t as (select r.*, (select x.k from public.w_zm_tipi() x where x.rar = r.rar order by x.k offset (r.b / 100) % (select count(*) from public.w_zm_tipi() y where y.rar = r.rar) limit 1) as k from r)
  select json_build_object(
    'zombie', a % 100 < 35, 'zid', 'z' || p_i || '_' || p_j || '_' || p_ora, 'tipo', k,
    'lat', (p_i + 0.15 + (a % 1000) / 1000.0 * 0.7) * 0.0014, 'lon', (p_j + 0.15 + (b % 997) / 997.0 * 0.7) * 0.0019,
    'cassa', c % 100 < 7, 'cid', 'c' || p_i || '_' || p_j || '_' || p_ora,
    'clat', (p_i + 0.2 + (c % 991) / 991.0 * 0.6) * 0.0014, 'clon', (p_j + 0.2 + ((c / 7) % 983) / 983.0 * 0.6) * 0.0019) from t; $$;

--
-- Name: w_zm_tipi(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_zm_tipi() RETURNS TABLE(k text, nome text, ic text, rar integer, hp integer)
    LANGUAGE sql IMMUTABLE
    AS $$
  values ('vagante','Vagante','🧟',1,3),('corridore','Corridore','🧟‍♂️',1,3),('urlatrice','Urlatrice','🧟‍♀️',1,4),
         ('bruto','Bruto','💪',2,6),('sputatore','Sputatore','🤢',2,5),('cane','Cane zombie','🐕',2,5),('operaio','Operaio','👷',2,6),
         ('soldato','Soldato','🪖',3,9),('dottore','Dottore','🧑‍⚕️',3,8),('clown','Clown','🤡',3,9),
         ('re','Re dei morti','👑',4,14),('strega','Strega','🧙',4,13); $$;

--
-- Name: w_zm_tipo_rar(integer, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_zm_tipo_rar(p_rar integer, p_seme bigint) RETURNS text
    LANGUAGE sql IMMUTABLE
    AS $$
  select x.k from public.w_zm_tipi() x where x.rar = p_rar order by x.k
   offset (abs(p_seme) % (select count(*) from public.w_zm_tipi() y where y.rar = p_rar)) limit 1; $$;

--
-- Name: w_zm_trova(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_zm_trova(p_id text) RETURNS json
    LANGUAGE plpgsql STABLE
    AS $_$
declare m text[]; q json; o bigint := public.w_zm_ora();
begin
  m := regexp_match(p_id, '^([zc])(-?\d+)_(-?\d+)_(\d+)$');
  if m is null then return null; end if;
  if m[4]::bigint not in (o, o - 1) then return null; end if;
  q := public.w_zm_qua(m[2]::int, m[3]::int, m[4]::bigint);
  if m[1] = 'z' and (q->>'zombie')::boolean then return json_build_object('k','zombie','tipo',q->>'tipo','lat',(q->>'lat')::float,'lon',(q->>'lon')::float); end if;
  if m[1] = 'c' and (q->>'cassa')::boolean then return json_build_object('k','cassa','lat',(q->>'clat')::float,'lon',(q->>'clon')::float); end if;
  return null;
end $_$;

--
-- Name: w_zona_libera(uuid, double precision, double precision, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_zona_libera(p_user uuid, p_lat double precision, p_lon double precision, p_aid bigint) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select not exists (select 1 from public.world_alleanze_membri mine where mine.user_id = p_user and mine.alleanza_id is distinct from p_aid
                     and coalesce(public.w_dist_alleanza(mine.alleanza_id, p_lat, p_lon), 999) <= 50); $$;

--
-- Name: w_ztypes(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.w_ztypes() RETURNS TABLE(k text, minl integer, base numeric, dk text, dk2 text)
    LANGUAGE sql IMMUTABLE
    AS $$
  values ('runner',2,4.0,'fossato','trappole'),('casco',3,4.0,'barricate','grate'),('strillone',3,3.0,'sirena','cani'),
         ('scavatore',4,5.0,'fondamenta','pompa'),('brute',5,6.0,'barricate','recinto'),('ombra',6,5.0,'fari','cani'),('boss',8,9.0,'barricate','recinto');
$$;

--
-- Name: world_aiuto_lontano(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_aiuto_lontano(p_target uuid) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); d double precision; co json; w public.world_wallet; k text := 'lontani:' || to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD');
  n int; sid text; cc int; ck int; cm int; v int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_target is null or p_target = me then return json_build_object('ok', false, 'msg', 'Non puoi aiutare te stesso'); end if;
  if not public.w_are_allies(me, p_target) then return json_build_object('ok', false, 'msg', 'I pacchi da lontano si mandano solo agli alleati'); end if;
  d := public.w_dist_km(me, p_target);
  if d is null then return json_build_object('ok', false, 'msg', 'Per aiutare serve che abbiate entrambi una casa nel mondo'); end if;
  co := public.w_lontano_costo(d); cc := (co->>'cibo')::int; ck := (co->>'carb')::int; cm := (co->>'mattoni')::int; v := (co->>'pts')::int;
  w := public.w_wallet(me); n := coalesce((w.caps->>k)::int, 0);
  if n >= 2 then return json_build_object('ok', false, 'msg', 'Oggi hai già mandato 2 pacchi da lontano'); end if;
  if w.cibo < cc or w.carb < ck or w.mattoni < cm then
    return json_build_object('ok', false, 'msg', format('Servono 🥫 %s, ⛽ %s e 🧱 %s', cc, ck, cm));
  end if;
  sid := public.w_slot_id(public.w_next_slot(now() + interval '3 hours'));
  insert into public.world_help_given(helper, target, slot_id, pts) values (me, p_target, sid, v) on conflict do nothing;
  if not found then return json_build_object('ok', false, 'msg', 'Gli hai già mandato aiuti per quella orda'); end if;
  update public.world_wallet set cibo = cibo - cc, carb = carb - ck, mattoni = mattoni - cm, caps = jsonb_set(caps, array[k], to_jsonb(n + 1)) where user_id = me;
  insert into public.world_log(user_id, delta, reason, seen) values (me, -cm, 'Pacco di aiuti da lontano', true);
  insert into public.world_feed(kind, actor, target, info) values ('aiuto_lontano', me, p_target, round(d)::text);
  return json_build_object('ok', true, 'pts', v, 'slot', sid, 'km', round(d),
    'msg', format('📦 Pacco partito (%s km): +%s alla sua difesa all’orda delle %s:00 · 🥫 −%s ⛽ −%s 🧱 −%s', round(d), v, right(sid, 2), cc, ck, cm));
end $$;

--
-- Name: world_alleanza_chat(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_alleanza_chat(p_after bigint) RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ select public.world_alleanza_chat2(public.w_alleanza_di(auth.uid()), p_after); $$;

--
-- Name: world_alleanza_chat2(bigint, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_alleanza_chat2(p_aid bigint, p_after bigint) RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce(json_agg(x order by x.id), '[]'::json) from (
    select c.id, c.user_id, public.w_nick(c.user_id) as nick, c.body, c.created_at, c.user_id = auth.uid() as mine
    from public.world_alleanze_chat c where c.alleanza_id = p_aid and public.w_in_alleanza(auth.uid(), p_aid) and c.id > coalesce(p_after, 0)
    order by c.id desc limit 80) x; $$;

--
-- Name: world_alleanza_chiedi(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_alleanza_chiedi(p_aid bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); v uuid[]; did bigint; x uuid; why text;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  if not exists (select 1 from public.world_alleanze where id = p_aid) then return json_build_object('ok',false,'msg','Alleanza non trovata'); end if;
  why := replace(replace(public.w_perche_no(me, p_aid), 'Ha già', 'Hai già'), 'sua alleanza', 'tua alleanza');
  if why is not null then return json_build_object('ok',false,'msg',why); end if;
  if exists (select 1 from public.world_alleanze_domande where alleanza_id = p_aid and user_id = me and stato = 'aperta') then return json_build_object('ok',false,'msg','Hai già chiesto di entrare: aspetta il voto'); end if;
  if (select count(*) from public.world_alleanze_membri where alleanza_id = p_aid) >= 20 then return json_build_object('ok',false,'msg','L''alleanza è piena (20)'); end if;
  v := public.w_votanti(p_aid);
  insert into public.world_alleanze_domande(alleanza_id, user_id, tipo, votanti) values (p_aid, me, 'richiesta', v) returning id into did;
  foreach x in array v loop perform public.w_feed_add('all_voto', me, x, null, null, 'richiesta'); end loop;
  return json_build_object('ok',true,'id',did,'msg','🗳️ Richiesta inviata: ' || case when cardinality(v) = 1 then 'la vota il capo' else 'la votano i ' || cardinality(v) || ' membri più attivi' end);
end $$;

--
-- Name: world_alleanza_crea(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_alleanza_crea(p_nome text, p_emblema text) RETURNS json
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ select public.world_alleanza_fonda(p_nome, p_emblema, null, null); $$;

--
-- Name: world_alleanza_esci(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_alleanza_esci() RETURNS json
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ select public.world_alleanza_esci2(public.w_alleanza_di(auth.uid())); $$;

--
-- Name: world_alleanza_esci2(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_alleanza_esci2(p_aid bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); nuovo uuid;
begin
  if p_aid is null or not public.w_in_alleanza(me, p_aid) then return json_build_object('ok',false,'msg','Non sei in questa alleanza'); end if;
  delete from public.world_alleanze_membri where user_id = me and alleanza_id = p_aid;
  if not exists (select 1 from public.world_alleanze_membri where alleanza_id = p_aid) then delete from public.world_alleanze where id = p_aid;
    return json_build_object('ok',true,'msg','Sei uscito: l''alleanza, rimasta vuota, è sciolta'); end if;
  if (select capo from public.world_alleanze where id = p_aid) = me then
    select m.user_id into nuovo from public.world_alleanze_membri m where m.alleanza_id = p_aid order by public.w_attivita(m.user_id) desc, m.dal limit 1;
    update public.world_alleanze set capo = nuovo where id = p_aid; end if;
  return json_build_object('ok',true,'msg','Sei uscito dall''alleanza');
end $$;

--
-- Name: world_alleanza_fonda(text, text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_alleanza_fonda(p_nome text, p_emblema text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); n text := btrim(coalesce(p_nome,'')); e text := left(btrim(coalesce(p_emblema,'')), 4); aid bigint; c record;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  if (select count(*) from public.world_alleanze_membri where user_id = me) >= 3 then return json_build_object('ok',false,'msg','Sei già in 3 alleanze (il massimo)'); end if;
  select x.lat, x.lon into c from (select h.lat, h.lon from public.world_homes h where h.user_id = me union all select b.lat, b.lon from public.world_buildings b where b.owner = me) x
    order by public.w_km(x.lat, x.lon, coalesce(p_lat, x.lat), coalesce(p_lon, x.lon)) limit 1;
  if c.lat is null then return json_build_object('ok',false,'msg','Prima registra la tua casa'); end if;
  if p_lat is not null and public.w_km(c.lat, c.lon, p_lat, p_lon) > 0.1 then return json_build_object('ok',false,'msg','Scegli una delle tue case'); end if;
  if not public.w_zona_libera(me, c.lat, c.lon, null) then return json_build_object('ok',false,'msg','Qui intorno (50 km) sei già in un''altra alleanza: scegli una casa in un''altra zona'); end if;
  if char_length(n) < 3 or char_length(n) > 30 then return json_build_object('ok',false,'msg','Il nome deve avere da 3 a 30 caratteri'); end if;
  if public.w_bad(n) then return json_build_object('ok',false,'msg','Nome non permesso'); end if;
  if exists (select 1 from public.world_alleanze where lower(nome) = lower(n)) then return json_build_object('ok',false,'msg','Esiste già un''alleanza con questo nome'); end if;
  insert into public.world_alleanze(nome, emblema, capo) values (n, coalesce(nullif(e,''),'🛡️'), me) returning id into aid;
  insert into public.world_alleanze_membri(user_id, alleanza_id, lat, lon) values (me, aid, c.lat, c.lon);
  return json_build_object('ok',true,'id',aid,'msg','🛡️ Alleanza «' || n || '» fondata: ora invita i superstiti entro 50 km');
end $$;

--
-- Name: world_alleanza_info(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_alleanza_info() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); aid bigint := public.w_alleanza_di(auth.uid()); a public.world_alleanze; d record;
begin
  if me is null then return json_build_object('ok',false); end if;
  for d in select id from public.world_alleanze_domande where stato = 'aperta' and created_at < now() - interval '7 days' loop perform public.w_alleanza_chiudi(d.id); end loop;
  select * into a from public.world_alleanze where id = aid;
  return json_build_object('ok', true,
    'alleanza', case when aid is null then null else json_build_object('id', a.id, 'nome', a.nome, 'emblema', a.emblema, 'capo', a.capo, 'capo_nick', public.w_nick(a.capo),
      'votanti', public.w_votanti(aid), 'ultimo_msg', (select max(id) from public.world_alleanze_chat where alleanza_id = aid),
      'membri', (select coalesce(json_agg(json_build_object('user_id', m.user_id, 'nick', public.w_nick(m.user_id), 'wlevel', public.w_lvl_of(m.user_id),
          'attivita', public.w_attivita(m.user_id), 'seen_at', (select seen_at from public.profili_pubblici where user_id = m.user_id), 'me', m.user_id = me)
          order by public.w_attivita(m.user_id) desc, m.dal), '[]'::json) from public.world_alleanze_membri m where m.alleanza_id = aid)) end,
    'da_votare', (select coalesce(json_agg(json_build_object('id', q.id, 'tipo', q.tipo, 'user_id', q.user_id, 'nick', public.w_nick(q.user_id), 'wlevel', public.w_lvl_of(q.user_id),
          'da', public.w_nick(q.da), 'si', cardinality(q.si), 'no', cardinality(q.no), 'votanti', cardinality(q.votanti), 'candidato_ok', q.candidato_ok,
          'dist_km', round(public.w_dist_km(me, q.user_id)::numeric, 1)) order by q.created_at), '[]'::json)
        from public.world_alleanze_domande q where q.stato = 'aperta' and q.alleanza_id = aid and me = any(q.votanti) and not (me = any(q.si)) and not (me = any(q.no))),
    'in_corso', (select coalesce(json_agg(json_build_object('id', q.id, 'tipo', q.tipo, 'nick', public.w_nick(q.user_id), 'si', cardinality(q.si), 'votanti', cardinality(q.votanti), 'candidato_ok', q.candidato_ok)), '[]'::json)
        from public.world_alleanze_domande q where q.stato = 'aperta' and q.alleanza_id = aid),
    'inviti', (select coalesce(json_agg(json_build_object('id', q.id, 'alleanza', w.nome, 'emblema', w.emblema, 'da', public.w_nick(q.da),
          'membri', (select count(*) from public.world_alleanze_membri x where x.alleanza_id = q.alleanza_id))), '[]'::json)
        from public.world_alleanze_domande q join public.world_alleanze w on w.id = q.alleanza_id where q.stato = 'aperta' and q.user_id = me and q.tipo = 'invito' and not q.candidato_ok),
    'mie_richieste', (select coalesce(json_agg(json_build_object('id', q.id, 'alleanza', w.nome, 'emblema', w.emblema, 'si', cardinality(q.si), 'votanti', cardinality(q.votanti))), '[]'::json)
        from public.world_alleanze_domande q join public.world_alleanze w on w.id = q.alleanza_id where q.stato = 'aperta' and q.user_id = me and q.candidato_ok));
end $$;

--
-- Name: world_alleanza_invita(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_alleanza_invita(p_user uuid) RETURNS json
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select public.world_alleanza_invita2(p_user, (select m.alleanza_id from public.world_alleanze_membri m where m.user_id = auth.uid()
    order by (select min(public.w_dist_km(p_user, x.user_id)) from public.world_alleanze_membri x where x.alleanza_id = m.alleanza_id) nulls last limit 1)); $$;

--
-- Name: world_alleanza_invita2(uuid, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_alleanza_invita2(p_user uuid, p_aid bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); v uuid[]; did bigint; x uuid; why text;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  if p_aid is null or not public.w_in_alleanza(me, p_aid) then return json_build_object('ok',false,'msg','Prima crea un''alleanza o entra in una'); end if;
  if p_user is null or p_user = me then return json_build_object('ok',false,'msg','Non valido'); end if;
  why := public.w_perche_no(p_user, p_aid);
  if why is not null then return json_build_object('ok',false,'msg',why); end if;
  if exists (select 1 from public.world_alleanze_domande where alleanza_id = p_aid and user_id = p_user and stato = 'aperta') then return json_build_object('ok',false,'msg','C''è già una votazione aperta per lui'); end if;
  v := public.w_votanti(p_aid);
  insert into public.world_alleanze_domande(alleanza_id, user_id, tipo, da, votanti, si, candidato_ok)
    values (p_aid, p_user, 'invito', me, v, case when me = any(v) then array[me] else '{}' end, false) returning id into did;
  perform public.w_feed_add('all_invito', me, p_user, null, null, (select nome from public.world_alleanze where id = p_aid));
  foreach x in array v loop if x <> me then perform public.w_feed_add('all_voto', me, x, null, null, 'invito'); end if; end loop;
  return json_build_object('ok',true,'id',did,'msg','📨 Invito partito: deve accettarlo lui e votarlo ' || case when cardinality(v) = 1 then 'tu' else 'i ' || cardinality(v) || ' membri più attivi' end);
end $$;

--
-- Name: world_alleanza_risposta(bigint, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_alleanza_risposta(p_id bigint, p_si boolean) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); d public.world_alleanze_domande; r text; why text;
begin
  select * into d from public.world_alleanze_domande where id = p_id for update;
  if d.id is null or d.stato <> 'aperta' or d.user_id <> me or d.tipo <> 'invito' then return json_build_object('ok',false,'msg','Invito non valido'); end if;
  if not p_si then update public.world_alleanze_domande set stato = 'rifiutata' where id = p_id; return json_build_object('ok',true,'msg','Invito rifiutato'); end if;
  why := public.w_perche_no(me, d.alleanza_id);
  if why is not null then return json_build_object('ok',false,'msg',replace(replace(why, 'Ha già', 'Hai già'), 'sua alleanza', 'tua alleanza')); end if;
  update public.world_alleanze_domande set candidato_ok = true where id = p_id;
  r := public.w_alleanza_chiudi(p_id);
  return json_build_object('ok',true,'esito',r,'msg', case r when 'accettata' then '🛡️ Benvenuto nell''alleanza!' else '👍 Hai accettato: manca il voto dei membri più attivi' end);
end $$;

--
-- Name: world_alleanza_scrivi(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_alleanza_scrivi(p_body text) RETURNS json
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ select public.world_alleanza_scrivi2(public.w_alleanza_di(auth.uid()), p_body); $$;

--
-- Name: world_alleanza_scrivi2(bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_alleanza_scrivi2(p_aid bigint, p_body text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); b text := btrim(coalesce(p_body,'')); m uuid; nm text;
begin
  if p_aid is null or not public.w_in_alleanza(me, p_aid) then return json_build_object('ok',false,'msg','Non sei in questa alleanza'); end if;
  if char_length(b) < 1 or char_length(b) > 500 then return json_build_object('ok',false,'msg','Da 1 a 500 caratteri'); end if;
  if public.w_bad(b) then return json_build_object('ok',false,'msg','Non inviato: niente bestemmie, insulti pesanti o minacce.'); end if;
  if exists (select 1 from public.world_alleanze_chat where user_id = me and created_at > now() - interval '2 seconds') then return json_build_object('ok',false,'msg','Piano: un messaggio ogni 2 secondi'); end if;
  insert into public.world_alleanze_chat(alleanza_id, user_id, body) values (p_aid, me, b);
  select nome into nm from public.world_alleanze where id = p_aid;
  for m in select user_id from public.world_alleanze_membri where alleanza_id = p_aid and user_id <> me loop
    if not exists (select 1 from public.world_feed f where f.target = m and f.kind = 'all_msg' and f.created_at > now() - interval '30 minutes') then
      perform public.w_feed_add('all_msg', me, m, null, null, left(nm || ': ' || b, 60)); end if;
  end loop;
  return json_build_object('ok',true);
end $$;

--
-- Name: world_alleanza_vota(bigint, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_alleanza_vota(p_id bigint, p_si boolean) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); d public.world_alleanze_domande; r text;
begin
  select * into d from public.world_alleanze_domande where id = p_id for update;
  if d.id is null or d.stato <> 'aperta' then return json_build_object('ok',false,'msg','Votazione chiusa'); end if;
  if not (me = any(d.votanti)) then return json_build_object('ok',false,'msg','Votano solo i 3 membri più attivi'); end if;
  if me = any(d.si) or me = any(d.no) then return json_build_object('ok',false,'msg','Hai già votato'); end if;
  if p_si then update public.world_alleanze_domande set si = si || me where id = p_id; else update public.world_alleanze_domande set no = no || me where id = p_id; end if;
  r := public.w_alleanza_chiudi(p_id);
  return json_build_object('ok',true,'esito',r,'msg', case r when 'accettata' then '✅ Accettato: ora è nell''alleanza' when 'rifiutata' then '❌ Domanda respinta' when 'piena' then 'L''alleanza è piena' else '🗳️ Voto registrato: aspettiamo gli altri' end);
end $$;

--
-- Name: world_alleanze_mie(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_alleanze_mie() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); d record;
begin
  if me is null then return json_build_object('ok',false); end if;
  for d in select id from public.world_alleanze_domande where stato = 'aperta' and created_at < now() - interval '7 days' loop perform public.w_alleanza_chiudi(d.id); end loop;
  return json_build_object('ok', true, 'max', 3,
    'alleanze', (select coalesce(json_agg(json_build_object('id', a.id, 'nome', a.nome, 'emblema', a.emblema, 'capo', a.capo, 'capo_nick', public.w_nick(a.capo),
        'votanti', public.w_votanti(a.id), 'casa', json_build_object('lat', mm.lat, 'lon', mm.lon),
        'membri', (select coalesce(json_agg(json_build_object('user_id', m.user_id, 'nick', public.w_nick(m.user_id), 'wlevel', public.w_lvl_of(m.user_id),
            'attivita', public.w_attivita(m.user_id), 'me', m.user_id = me) order by public.w_attivita(m.user_id) desc, m.dal), '[]'::json)
            from public.world_alleanze_membri m where m.alleanza_id = a.id),
        'da_votare', (select coalesce(json_agg(json_build_object('id', q.id, 'tipo', q.tipo, 'user_id', q.user_id, 'nick', public.w_nick(q.user_id), 'wlevel', public.w_lvl_of(q.user_id),
            'da', public.w_nick(q.da), 'si', cardinality(q.si), 'no', cardinality(q.no), 'votanti', cardinality(q.votanti), 'candidato_ok', q.candidato_ok,
            'dist_km', round(public.w_dist_km(me, q.user_id)::numeric, 1)) order by q.created_at), '[]'::json)
            from public.world_alleanze_domande q where q.stato = 'aperta' and q.alleanza_id = a.id and me = any(q.votanti) and not (me = any(q.si)) and not (me = any(q.no))),
        'in_corso', (select coalesce(json_agg(json_build_object('id', q.id, 'tipo', q.tipo, 'nick', public.w_nick(q.user_id), 'si', cardinality(q.si), 'votanti', cardinality(q.votanti), 'candidato_ok', q.candidato_ok)), '[]'::json)
            from public.world_alleanze_domande q where q.stato = 'aperta' and q.alleanza_id = a.id)) order by mm.dal), '[]'::json)
      from public.world_alleanze_membri mm join public.world_alleanze a on a.id = mm.alleanza_id where mm.user_id = me),
    'inviti', (select coalesce(json_agg(json_build_object('id', q.id, 'alleanza', w.nome, 'emblema', w.emblema, 'da', public.w_nick(q.da),
          'membri', (select count(*) from public.world_alleanze_membri x where x.alleanza_id = q.alleanza_id), 'perche_no', public.w_perche_no(me, q.alleanza_id))), '[]'::json)
        from public.world_alleanze_domande q join public.world_alleanze w on w.id = q.alleanza_id where q.stato = 'aperta' and q.user_id = me and q.tipo = 'invito' and not q.candidato_ok),
    'mie_richieste', (select coalesce(json_agg(json_build_object('id', q.id, 'alleanza', w.nome, 'emblema', w.emblema, 'si', cardinality(q.si), 'votanti', cardinality(q.votanti))), '[]'::json)
        from public.world_alleanze_domande q join public.world_alleanze w on w.id = q.alleanza_id where q.stato = 'aperta' and q.user_id = me and q.candidato_ok));
end $$;

--
-- Name: world_alleanze_vicine(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_alleanze_vicine() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce(json_agg(x order by x.dist_km), '[]'::json) from (
    select a.id, a.nome, a.emblema, public.w_nick(a.capo) as capo, (select count(*) from public.world_alleanze_membri z where z.alleanza_id = a.id) as membri,
      round((select min(public.w_dist_alleanza(a.id, c.lat, c.lon)) from (select h.lat, h.lon from public.world_homes h where h.user_id = auth.uid() union all select b.lat, b.lon from public.world_buildings b where b.owner = auth.uid()) c)::numeric, 1) as dist_km,
      exists (select 1 from public.world_alleanze_domande q where q.alleanza_id = a.id and q.user_id = auth.uid() and q.stato = 'aperta') as chiesto,
      replace(replace(public.w_perche_no(auth.uid(), a.id), 'Ha già', 'Hai già'), 'sua alleanza', 'tua alleanza') as perche_no
    from public.world_alleanze a
    where auth.uid() is not null and not public.w_in_alleanza(auth.uid(), a.id)
      and exists (select 1 from (select h.lat, h.lon from public.world_homes h where h.user_id = auth.uid() union all select b.lat, b.lon from public.world_buildings b where b.owner = auth.uid()) c
                  where coalesce(public.w_dist_alleanza(a.id, c.lat, c.lon), 999) <= 50)
    limit 30) x; $$;

--
-- Name: world_allies(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_allies() RETURNS TABLE(user_id uuid, nick text, wlevel integer, dist_km numeric, coinq boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with me as (select * from public.world_homes where user_id = auth.uid())
  select a.u, public.w_nick(a.u), public.w_lvl_of(a.u),
    (select round(public.w_km(me.lat,me.lon,h.lat,h.lon)::numeric,0) from me, public.world_homes h where h.user_id = a.u),
    public.w_coinq(auth.uid(), a.u)
  from public.w_allies_of(auth.uid()) as a(u) limit 80;
$$;

--
-- Name: world_allies_status(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_allies_status() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with n as (select public.w_slot_id(public.w_next_slot(now())) as id),
  al as (select a.u from public.w_allies_of(auth.uid()) a(u)),
  v as (select al.u, public.w_threats_of(al.u) as th from al)
  select coalesce(json_agg(x order by x.prepared, x.worst nulls last), '[]'::json) from (
    select v.u as user_id, public.w_nick(v.u) as nick, public.w_lvl_of(v.u) as wlevel,
      (select seen_at from public.profili_pubblici where user_id = v.u) as seen_at,
      coalesce((select (caps->>('prep:'||n.id))::int from public.world_wallet where user_id = v.u),0) = 1 as prepared,
      exists (select 1 from public.world_help where user_id = v.u and slot_id = n.id) as asked,
      exists (select 1 from public.world_help_given where helper = auth.uid() and target = v.u and slot_id = n.id) as helped_by_me,
      exists (select 1 from public.world_shields where giver = auth.uid() and target = v.u and slot_id = n.id) as shield_by_me,
      public.w_coinq(auth.uid(), v.u) as coinq,
      json_array_length(v.th) as houses,
      (select min((e->>'chance')::int) from json_array_elements(v.th) e) as worst
    from v, n) x;
$$;

--
-- Name: world_ally_answer(uuid, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_ally_answer(p_requester uuid, p_yes boolean) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if p_yes then update public.world_allies set status = 'ok' where requester = p_requester and target = auth.uid();
  else delete from public.world_allies where requester = p_requester and target = auth.uid() and status = 'pending'; end if;
  return json_build_object('ok',true,'msg',case when p_yes then 'Alleanza fatta!' else 'Proposta rifiutata' end);
end $$;

--
-- Name: world_ally_pending(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_ally_pending() RETURNS TABLE(user_id uuid, nick text, wlevel integer)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select x.requester, public.w_nick(x.requester), public.w_lvl_of(x.requester) from public.world_allies x
  where x.target = auth.uid() and x.status = 'pending' order by x.created_at desc limit 30;
$$;

--
-- Name: world_ally_request(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_ally_request(p_target uuid) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); aid bigint;
begin
  if me is null or p_target is null or p_target = me then return json_build_object('ok',false,'msg','Non valido'); end if;
  if exists (select 1 from public.world_allies where requester = p_target and target = me and status = 'pending') then
    update public.world_allies set status = 'ok' where requester = p_target and target = me;
    return json_build_object('ok',true,'msg','Alleanza fatta!'); end if;
  if exists (select 1 from public.world_alleanze_membri a join public.world_alleanze_membri b on b.alleanza_id = a.alleanza_id where a.user_id = me and b.user_id = p_target) then
    return json_build_object('ok',false,'msg','Siete già nella stessa alleanza'); end if;
  select m.alleanza_id into aid from public.world_alleanze_membri m where m.user_id = me and public.w_perche_no(p_target, m.alleanza_id) is null limit 1;
  if aid is not null then return public.world_alleanza_invita2(p_target, aid); end if;
  select m.alleanza_id into aid from public.world_alleanze_membri m where m.user_id = p_target and public.w_perche_no(me, m.alleanza_id) is null limit 1;
  if aid is not null then return public.world_alleanza_chiedi(aid); end if;
  if not exists (select 1 from public.world_alleanze_membri where user_id = me) then
    return json_build_object('ok',false,'msg','Le alleanze ora sono gruppi: fonda la tua (Superstiti → 🛡️ Alleanza) e poi invitalo'); end if;
  return json_build_object('ok',false,'msg','Non potete stare nella stessa alleanza: siete già in alleanze diverse nella stessa zona, o troppo lontani');
end $$;

--
-- Name: world_ally_rompi(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_ally_rompi(p_target uuid) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_ally_shield(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_ally_shield(p_target uuid) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); nid text := public.w_slot_id(public.w_next_slot(now())); g int;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  if p_target is null or p_target = me then return json_build_object('ok',false,'msg','Lo scudo si dà a un alleato'); end if;
  if not public.w_are_allies(me, p_target) then return json_build_object('ok',false,'msg','Solo agli alleati'); end if;
  if not exists (select 1 from public.world_homes where user_id = p_target) then return json_build_object('ok',false,'msg','Non ha una casa nel mondo'); end if;
  if (select count(*) from public.world_shields where target = p_target and slot_id = nid) >= 2 then return json_build_object('ok',false,'msg','Ha già 2 scudi per la prossima orda'); end if;
  if exists (select 1 from public.world_shields where giver = me and target = p_target and slot_id = nid) then return json_build_object('ok',false,'msg','Gli hai già dato uno scudo per questa orda'); end if;
  -- 💎 20 dal saldo del server (prima si toglievano solo sul telefono)
  g := public.w_gemme_add(me, -(public.w_gem_usi()->>'scudo')::int, 'Scudo a un alleato', p_target::text, 'scudo:' || p_target || ':' || nid);
  if g is null then return json_build_object('ok',false,'gemme_poche',true,'msg','Servono 💎 ' || (public.w_gem_usi()->>'scudo')); end if;
  insert into public.world_shields(giver, target, slot_id) values (me, p_target, nid) on conflict do nothing;
  return json_build_object('ok',true,'msg','Scudo dato: +5 alla sua difesa alla prossima orda');
end $$;

--
-- Name: world_ally_view(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_ally_view(p_user uuid) RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with n as (select public.w_slot_id(public.w_next_slot(now())) as id)
  select case when auth.uid() is null or not public.w_are_allies(auth.uid(), p_user) then json_build_object('ok', false, 'msg', 'Solo per i tuoi alleati')
  else json_build_object('ok', true, 'user_id', p_user, 'nick', public.w_nick(p_user), 'wlevel', public.w_lvl_of(p_user),
    'seen_at', (select seen_at from public.profili_pubblici where user_id = p_user),
    'prepared', coalesce((select (caps->>('prep:'||n.id))::int from public.world_wallet where user_id = p_user),0) = 1,
    'asked', exists (select 1 from public.world_help where user_id = p_user and slot_id = n.id),
    'helps_in', (select count(*) from public.world_help_given where target = p_user and slot_id = n.id),
    'shields_in', (select count(*) from public.world_shields where target = p_user and slot_id = n.id),
    'helped_by_me', exists (select 1 from public.world_help_given where helper = auth.uid() and target = p_user and slot_id = n.id),
    'shield_by_me', exists (select 1 from public.world_shields where giver = auth.uid() and target = p_user and slot_id = n.id),
    'coinq', public.w_coinq(auth.uid(), p_user),
    'houses', public.w_threats_of(p_user)) end
  from n;
$$;

--
-- Name: world_ask_help(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_ask_help() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); nid text := public.w_slot_id(public.w_next_slot(now()));
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  if not exists (select 1 from public.world_homes where user_id = me) then return json_build_object('ok',false,'msg','Prima registra la tua casa'); end if;
  insert into public.world_help(user_id, slot_id) values (me, nid) on conflict do nothing;
  return json_build_object('ok',true,'msg','Richiesta di aiuto inviata a tutto il mondo');
end $$;

--
-- Name: world_assalta(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_assalta(p_bid text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); a json; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD'); lost boolean := false; n int; quando text;
begin
  if p_bid not like 'pres:%' then return json_build_object('ok', false, 'nuovo', true, 'bid', p_bid, 'msg', 'Ora si attacca con ⚔️ Attacca: viaggio, bottino e difesa'); end if;
  a := public.w_azione(me, p_bid, p_lat, p_lon, 'atk');
  if not (a->>'ok')::boolean then return a; end if;
  update public.world_wallet set cibo = cibo - 10, carb = carb - (a->>'carb')::int where user_id = me and cibo >= 10 and carb >= (a->>'carb')::int;
  if not found then return json_build_object('ok',false,'msg','Risorse insufficienti'); end if;
  insert into public.world_assalti(bid, user_id, slot_id, kind, pts, vittima)
    values (a->>'bid', me, a->>'slot', 'atk', (a->>'pts')::int, case when a->>'tipo' = 'home' then (a->>'owner')::uuid end) on conflict do nothing;
  n := coalesce((select (caps->>('assalti:' || day))::int from public.world_wallet where user_id = me), 0);
  lost := public.w_shielded(me);
  update public.world_wallet set caps = jsonb_set(jsonb_set(caps, array['assalti:' || day], to_jsonb(n + 1)), '{scudo_off}', case when lost then '1' else coalesce(caps->'scudo_off','0') end) where user_id = me;
  perform public.w_feed_add('assalto', me, (a->>'owner')::uuid, null, null, a->>'tipo');
  quando := case when (a->>'in_tempo')::boolean then 'per l’orda delle ' || right(a->>'slot',2) || ':00' else 'troppo tardi per questa orda: conta per quella delle ' || right(a->>'slot',2) || ':00' end;
  return json_build_object('ok',true,'pts',(a->>'pts')::int,'slot',a->>'slot','msg','⚔️ Squadra partita ' || public.w_mz_nome(a->>'mezzo') || ': arriva tra ' || (a->>'eta_min') || ' min, ' || quando
    || ': −' || (a->>'pts') || ' alla sua difesa. Se cade, è tuo'
    || case when (a->>'carb')::int > 0 then ' · ⛽ −' || (a->>'carb') else '' end || ' · 🥫 −10' || case when lost then '. Hai perso il tuo scudo del nuovo arrivato' else '' end);
end $$;

--
-- Name: world_assedio_bomba(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_assedio_bomba(p_id bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); n int;
begin
  if me is null then return json_build_object('ok', false); end if;
  if not exists (select 1 from public.world_assedio_partite where id = p_id and user_id = me and fine_at is null) then return json_build_object('ok', false, 'msg', 'Partita finita'); end if;
  update public.world_superstite set bombe = bombe - 1 where user_id = me and bombe > 0 returning bombe into n;
  if n is null then return json_build_object('ok', false, 'msg', 'Non hai bombe: le trovi in 🛒 Bottega'); end if;
  update public.world_assedio_partite set bombe = bombe + 1 where id = p_id;
  return json_build_object('ok', true, 'bombe', n);
end $$;

--
-- Name: world_assedio_fine(bigint, boolean, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_assedio_fine(p_id bigint, p_vinto boolean, p_stelle integer, p_uccisi integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); p public.world_assedio_partite; a public.world_assedio; s public.world_superstite; el numeric; st int; prima int; u int; L int; tot int;
  xp int := 0; q int := 0; mt int := 0; nuove int; got json; g0 int; vinto boolean;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into p from public.world_assedio_partite where id = p_id and user_id = me for update;
  if p.id is null or p.fine_at is not null then return json_build_object('ok', false, 'msg', 'Partita già chiusa'); end if;
  el := extract(epoch from (now() - p.start_at)); L := p.livello; tot := (p.piano->>'zombie')::int;
  -- non si vince più in fretta del minimo, e non si abbattono più di 3 zombie al secondo (più quelli delle bombe)
  vinto := coalesce(p_vinto, false) and el >= (p.piano->>'min_s')::numeric and el <= 900;
  u := greatest(0, least(coalesce(p_uccisi, 0), tot, floor(el * 3)::int + p.bombe * 20));
  if vinto and u < tot then vinto := false; end if;
  st := case when vinto then least(3, greatest(1, coalesce(p_stelle, 1))) else 0 end;
  a := public.w_ass(me); s := public.w_sup(me); g0 := public.w_grado(s.xp);
  prima := coalesce((a.stelle->>L::text)::int, 0);
  nuove := greatest(0, st - prima);
  if nuove > 0 then
    xp := nuove * (10 + 2 * L); q := nuove * (4 + L);
    if prima = 0 then mt := least(30, 5 + L); end if;
    update public.world_assedio set stelle = jsonb_set(stelle, array[L::text], to_jsonb(st)), max_liv = greatest(max_liv, case when st > 0 then L else 0 end) where user_id = me;
  elsif vinto then xp := 5; q := 2;
  end if;
  xp := xp + u;
  got := public.w_res(me, q, q, q);
  perform public.w_xp(me, xp);
  if mt > 0 then perform public.w_pay(me, mt, 'Assedio: livello ' || L || ' superato'); end if;
  update public.world_assedio_partite set fine_at = now(), stelle = st, uccisi = u,
    esito = jsonb_build_object('xp', xp, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int, 'carb', (got->>'carb')::int, 'mattoni', mt) where id = p_id;
  s := public.w_sup(me); a := public.w_ass(me);
  return json_build_object('ok', true, 'vinto', vinto, 'stelle', st, 'nuove', nuove, 'uccisi', u, 'xp', xp, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int,
    'carb', (got->>'carb')::int, 'mattoni', mt, 'max_liv', a.max_liv, 'grado', public.w_grado(s.xp), 'salito', public.w_grado(s.xp) > g0);
end $$;

--
-- Name: world_assedio_info(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_assedio_info() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); a public.world_assedio; s public.world_superstite; w public.world_wallet; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD');
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  a := public.w_ass(me); s := public.w_sup(me); w := public.w_wallet(me);
  return json_build_object('ok', true, 'stelle', a.stelle, 'max_liv', a.max_liv, 'up', a.up,
    'tot_stelle', (select coalesce(sum(value::int), 0) from jsonb_each_text(a.stelle)),
    'energia', s.energia, 'bombe', s.bombe, 'scudi', s.scudi, 'legno', w.legno, 'mattoni', w.mattoni,
    'partite', coalesce((w.caps->>('assedio:' || day))::int, 0));
end $$;

--
-- Name: world_assedio_inizia(integer, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_assedio_inizia(p_liv integer, p_scudo boolean) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); a public.world_assedio; s public.world_superstite; w public.world_wallet; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD');
  fatte int; gr boolean; sc boolean := false; nid bigint; p json;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  a := public.w_ass(me); s := public.w_sup(me); w := public.w_wallet(me);
  if p_liv is null or p_liv < 1 or p_liv > least(100, a.max_liv + 1) then return json_build_object('ok', false, 'msg', 'Livello ancora chiuso: vinci quello prima'); end if;
  fatte := coalesce((w.caps->>('assedio:' || day))::int, 0);
  if fatte >= 20 then return json_build_object('ok', false, 'msg', 'Oggi hai giocato 20 partite: gli zombie tornano domani'); end if;
  update public.world_assedio_partite set fine_at = now(), stelle = 0, uccisi = 0, esito = '{"abbandonata":true}'::jsonb where user_id = me and fine_at is null;
  gr := fatte = 0;
  if not gr and s.energia < 1 then return json_build_object('ok', false, 'msg', format('Serve 1 energia: si ricarica da sola (1 ogni %s min) o la trovi in 🛒 Bottega', public.w_en_ric(s.abil))); end if;
  if not gr then
    update public.world_superstite set energia = energia - 1,
      energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = me;
  end if;
  if coalesce(p_scudo, false) and s.scudi > 0 then sc := true; update public.world_superstite set scudi = scudi - 1 where user_id = me; end if;
  update public.world_wallet set caps = jsonb_set(caps, array['assedio:' || day], to_jsonb(fatte + 1)) where user_id = me;
  p := public.w_ass_piano(p_liv);
  insert into public.world_assedio_partite(user_id, livello, piano, gratis, scudo) values (me, p_liv, p::jsonb, gr, sc) returning id into nid;
  return json_build_object('ok', true, 'id', nid, 'piano', p, 'gratis', gr, 'up', a.up, 'bombe', s.bombe,
    'casa', 10 + 2 * public.w_ass_up(a.up, 'casa') + case when sc then 3 else 0 end, 'stelle_prima', coalesce((a.stelle->>p_liv::text)::int, 0));
end $$;

--
-- Name: world_assedio_potenzia(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_assedio_potenzia(p_k text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); a public.world_assedio; w public.world_wallet; lv int; cl int; cm int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_k not in ('torretta','barricata','mina','casa') then return json_build_object('ok', false, 'msg', 'Sconosciuto'); end if;
  a := public.w_ass(me); w := public.w_wallet(me);
  lv := public.w_ass_up(a.up, p_k) + 1;
  if lv > 3 then return json_build_object('ok', false, 'msg', 'Già al massimo (3)'); end if;
  cl := 20 * lv; cm := 30 * lv;
  if w.legno < cl or w.mattoni < cm then return json_build_object('ok', false, 'msg', format('Servono 🪵 %s e 🧱 %s', cl, cm)); end if;
  update public.world_wallet set legno = legno - cl where user_id = me;
  perform public.w_pay(me, -cm, 'Assedio: potenziamento ' || p_k);
  update public.world_assedio set up = jsonb_set(up, array[p_k], to_jsonb(lv)) where user_id = me;
  return json_build_object('ok', true, 'livello', lv, 'msg', 'Potenziato!');
end $$;

--
-- Name: world_assi(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_assi(p_bid text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); a json;
begin
  a := public.w_azione(me, p_bid, p_lat, p_lon, 'assi');
  if not (a->>'ok')::boolean then return a; end if;
  update public.world_wallet set legno = legno - 20 where user_id = me and legno >= 20;
  if not found then return json_build_object('ok',false,'msg','Servono 🪵 20'); end if;
  insert into public.world_assalti(bid, user_id, slot_id, kind, pts) values (a->>'bid', me, a->>'slot', 'assi', 6)
    on conflict (bid, user_id, slot_id, kind) do update set pts = public.world_assalti.pts + 6;
  if (a->>'owner')::uuid <> me then perform public.w_feed_add('assi', me, (a->>'owner')::uuid, null, null, a->>'tipo'); end if;
  return json_build_object('ok',true,'msg','🪵 Assi inchiodate: +6 alla difesa per l’orda delle ' || right(a->>'slot',2) || ':00 (in tutto +' || least(18, (a->>'somma')::int + 6) || ')');
end $$;

--
-- Name: world_attacca(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_attacca(p_user uuid, p_bid text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); k jsonb := public.w_pvp_cfg(); t jsonb; why text; km double precision; mz text; c int; mins int; s public.world_superstite; nid bigint; lost boolean;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  t := public.w_bersaglio(p_user, p_bid); why := public.w_attacco_no(me, t);
  if why is not null then return json_build_object('ok', false, 'msg', why); end if;
  km := public.w_dist_pt(me, (t->>'lat')::float, (t->>'lon')::float);
  if km is null then return json_build_object('ok', false, 'msg', 'Per attaccare ti serve una casa nel mondo'); end if;
  s := public.w_sup(me);
  if s.energia < (k->>'energia')::int then return json_build_object('ok', false, 'msg', 'Serve 1 energia: si ricarica da sola'); end if;
  mz := public.w_mz_eff(me, km); c := public.w_mz_carb(mz, km); mins := public.w_viaggio_min(km);
  update public.world_wallet set cibo = cibo - (k->>'costo_cibo')::int, carb = carb - c where user_id = me and cibo >= (k->>'costo_cibo')::int and carb >= c;
  if not found then return json_build_object('ok', false, 'msg', format('Servono 🥫 %s%s', k->>'costo_cibo', case when c > 0 then ' e ⛽ ' || c else '' end)); end if;
  update public.world_superstite set energia = energia - (k->>'energia')::int,
    energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = me;
  lost := public.w_shielded(me);
  if lost then perform public.w_wallet(me); update public.world_wallet set caps = jsonb_set(caps, '{scudo_off}', '1') where user_id = me; end if;
  insert into public.world_attacchi(kind, attaccante, vittima, bid, casa_vera, lat, lon, km, minuti, mezzo, forza, impatto)
    values ('pvp', me, (t->>'owner')::uuid, t->>'bid', (t->>'home')::boolean, (t->>'lat')::float, (t->>'lon')::float, round(km::numeric, 2), mins, mz,
            public.w_forza_att(me, mz), now() + make_interval(mins => mins)) returning id into nid;
  perform public.w_feed_add('pvp_arrivo', me, (t->>'owner')::uuid, null, null, nid || '|' || mins || '|' || case when (t->>'home')::boolean then 'casa' else 'comprata' end);
  return json_build_object('ok', true, 'id', nid, 'minuti', mins, 'impatto', now() + make_interval(mins => mins),
    'msg', format('⚔️ Squadra partita %s: arriva fra %s min alla %s', public.w_mz_nome(mz), mins, t->>'label')
           || ' · 🥫 −' || (k->>'costo_cibo') || case when c > 0 then ' ⛽ −' || c else '' end || case when lost then '. Hai perso il tuo scudo del nuovo arrivato' else '' end);
end $$;

--
-- Name: world_attacchi_miei(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_attacchi_miei() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid();
begin
  if me is null then return json_build_object('ok', false); end if;
  perform public.w_attacchi_tick();
  return json_build_object('ok', true, 'ora', now(),
    'in_arrivo', coalesce((select json_agg(json_build_object('id', a.id, 'da', public.w_nick(a.attaccante), 'da_id', a.attaccante, 'bid', a.bid, 'casa_vera', a.casa_vera,
        'impatto', a.impatto, 'minuti', a.minuti, 'km', a.km, 'chiesto', a.chiesto is not null, 'rinf', public.w_rinf_tot(a.id, a.impatto),
        'alleanza', (select al.emblema || ' ' || al.nome from public.world_alleanze al where al.id = a.alleanza_id), 'n', cardinality(a.squadra),
        'rinforzi', coalesce((select json_agg(json_build_object('nick', public.w_nick(r.helper), 'arrivo', r.arrivo, 'in_tempo', r.arrivo <= a.impatto) order by r.arrivo)
                              from public.world_attacchi_rinforzi r where r.attacco_id = a.id), '[]'::json)) order by a.impatto)
      from public.world_attacchi a where a.vittima = me and a.stato = 'viaggio'), '[]'::json),
    'in_viaggio', coalesce((select json_agg(json_build_object('id', a.id, 'contro', public.w_nick(a.vittima), 'contro_id', a.vittima, 'bid', a.bid, 'casa_vera', a.casa_vera,
        'impatto', a.impatto, 'minuti', a.minuti, 'forza', a.forza, 'n', cardinality(a.squadra),
        'alleanza', (select al.emblema || ' ' || al.nome from public.world_alleanze al where al.id = a.alleanza_id)) order by a.impatto)
      from public.world_attacchi a where (a.attaccante = me or me = any(coalesce(a.squadra, '{}'))) and a.stato = 'viaggio'), '[]'::json),
    'raduni', coalesce((select json_agg(z.x order by z.p) from (
        select json_build_object('id', r.id, 'alleanza', al.emblema || ' ' || al.nome, 'capo', public.w_nick(r.capo), 'io_capo', r.capo = me,
          'contro', public.w_nick(r.vittima), 'contro_id', r.vittima, 'casa_vera', r.casa_vera, 'partenza', r.partenza,
          'n', (select count(*) from public.world_raduni_membri x where x.raduno_id = r.id), 'max', (public.w_pvp_cfg()->>'raduno_max')::int,
          'forza', (public.w_squadra(r.id, r.vittima)->>'forza')::numeric,
          'membri', (select coalesce(json_agg(public.w_nick(x.user_id) order by x.joined_at), '[]'::json) from public.world_raduni_membri x where x.raduno_id = r.id),
          'ci_sono', exists (select 1 from public.world_raduni_membri x where x.raduno_id = r.id and x.user_id = me),
          'no', public.w_raduno_no(me, r.id),
          'minuti', public.w_viaggio_min(public.w_dist_pt(me, r.lat, r.lon)),
          'costo', json_build_object('cibo', (public.w_pvp_cfg()->>'costo_cibo')::int,
                     'carb', public.w_mz_carb(public.w_mz_eff(me, public.w_dist_pt(me, r.lat, r.lon)), public.w_dist_pt(me, r.lat, r.lon)))) as x, r.partenza as p
        from public.world_raduni r join public.world_alleanze al on al.id = r.alleanza_id
        where r.stato = 'raduno' and r.partenza > now() and exists (select 1 from public.world_alleanze_membri m where m.alleanza_id = r.alleanza_id and m.user_id = me)
        order by r.partenza limit 10) z), '[]'::json),
    'alleati', coalesce((select json_agg(z.x order by z.imp) from (
        select json_build_object('id', a.id, 'chi', public.w_nick(a.vittima), 'chi_id', a.vittima, 'da', public.w_nick(a.attaccante), 'casa_vera', a.casa_vera,
          'impatto', a.impatto, 'km', round(d::numeric, 1), 'minuti', public.w_viaggio_min(d),
          'in_tempo', d is not null and now() + make_interval(mins => public.w_viaggio_min(d)) <= a.impatto,
          'partito', r.arrivo is not null, 'arrivo', r.arrivo, 'chiesto', a.chiesto is not null) as x, a.impatto as imp
        from public.world_attacchi a
        cross join lateral (select public.w_dist_pt(me, a.lat, a.lon) as d) dd
        left join public.world_attacchi_rinforzi r on r.attacco_id = a.id and r.helper = me
        where a.stato = 'viaggio' and a.impatto > now() and a.vittima <> me and a.attaccante <> me and not (me = any(coalesce(a.squadra, '{}')))
          and a.vittima in (select public.w_allies_of(me))
          and not public.w_are_allies(me, a.attaccante) and not public.w_coinq(me, a.attaccante)
        order by a.impatto limit 10) z), '[]'::json),
    'storico', coalesce((select json_agg(z.x order by z.quando desc) from (
        select json_build_object('id', a.id, 'io', case when a.vittima = me then 'dif' else 'att' end,
          'altro', case when a.vittima = me then public.w_nick(a.attaccante) else public.w_nick(a.vittima) end,
          'altro_id', case when a.vittima = me then a.attaccante else a.vittima end, 'casa_vera', a.casa_vera, 'stato', a.stato,
          'esito', a.esito, 'quando', a.impatto, 'mia', a.esito->'quote'->(me::text),
          'alleanza', (select al.emblema || ' ' || al.nome from public.world_alleanze al where al.id = a.alleanza_id)) as x, a.impatto as quando
        from public.world_attacchi a where (a.attaccante = me or a.vittima = me or me = any(coalesce(a.squadra, '{}'))) and a.stato <> 'viaggio'
        order by a.impatto desc limit 20) z(x, quando)), '[]'::json),
    'danno_casa', coalesce((select danno from public.world_homes where user_id = me), 0),
    'danni', coalesce((select json_agg(json_build_object('bid', building_id, 'danno', danno)) from public.world_buildings where owner = me and danno > 0), '[]'::json));
end $$;

--
-- Name: world_attacco_info(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_attacco_info(p_user uuid, p_bid text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); t jsonb; why text; km double precision; mz text; att numeric; dif numeric; s public.world_superstite; r jsonb;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  t := public.w_bersaglio(p_user, p_bid);
  why := public.w_attacco_no(me, t);
  if t is null then return json_build_object('ok', false, 'msg', why); end if;
  km := public.w_dist_pt(me, (t->>'lat')::float, (t->>'lon')::float);
  if km is null then return json_build_object('ok', false, 'msg', 'Per attaccare ti serve una casa nel mondo'); end if;
  mz := public.w_mz_eff(me, km); att := public.w_forza_att(me, mz); dif := public.w_forza_dif((t->>'owner')::uuid, t->>'bid');
  r := public.w_combat(att, dif, 'stima'); s := public.w_sup(me);
  return json_build_object('ok', why is null, 'msg', why, 'owner', t->>'owner', 'nick', public.w_nick((t->>'owner')::uuid), 'bid', t->>'bid', 'home', (t->>'home')::boolean,
    'label', t->>'label', 'km', round(km::numeric, 1), 'minuti', public.w_viaggio_min(km), 'mezzo', mz, 'mezzo_nome', public.w_mz_nome(mz),
    'costo', json_build_object('cibo', (public.w_pvp_cfg()->>'costo_cibo')::int, 'carb', public.w_mz_carb(mz, km), 'energia', (public.w_pvp_cfg()->>'energia')::int),
    'forza', att, 'difesa', round(dif / 10) * 10, 'rapporto', round(att / greatest(1, dif), 2), 'energia', s.energia,
    'combattente', public.w_ab(s.abil, 'combattente'),
    'alleanze', coalesce((select json_agg(json_build_object('id', al.id, 'nome', al.nome, 'emblema', al.emblema,
        'membri', (select count(*) from public.world_alleanze_membri x where x.alleanza_id = al.id),
        'raduno', (select rd.id from public.world_raduni rd where rd.alleanza_id = al.id and rd.bid = t->>'bid' and rd.stato = 'raduno' limit 1)) order by m.dal)
      from public.world_alleanze_membri m join public.world_alleanze al on al.id = m.alleanza_id
      where m.user_id = me and not exists (select 1 from public.world_alleanze_membri v where v.alleanza_id = al.id and v.user_id = (t->>'owner')::uuid)), '[]'::json));
end $$;

--
-- Name: world_block(uuid, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_block(p_user uuid, p_on boolean) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if auth.uid() is null or p_user = auth.uid() then return json_build_object('ok',false,'msg','Non valido'); end if;
  if p_on then insert into public.world_blocks(user_id, blocked) values (auth.uid(), p_user) on conflict do nothing;
  else delete from public.world_blocks where user_id = auth.uid() and blocked = p_user; end if;
  return json_build_object('ok',true,'msg', case when p_on then 'Bloccato: non vedrai più i suoi messaggi' else 'Sbloccato' end);
end $$;

--
-- Name: world_boss_fine(bigint, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_boss_fine(p_id bigint, p_colpi integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); c public.world_boss_colpi; b public.world_boss; el numeric; k int; dn int; s public.world_superstite;
  caduto boolean := false; u record; pos int := 0; got json; gm int := 0;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into c from public.world_boss_colpi where id = p_id and user_id = me for update;
  if c.id is null or c.fine_at is not null then return json_build_object('ok', false, 'msg', 'Attacco già chiuso'); end if;
  select * into b from public.world_boss where id = c.boss_id for update;
  el := extract(epoch from (now() - c.start_at));
  k := case when el > 120 then 0 else greatest(0, least(coalesce(p_colpi, 0), 45, floor(el / 0.45)::int)) end;
  s := public.w_sup(me);
  dn := case when k = 0 then 0 else round(k * c.base * c.molt)::int + public.w_grado(s.xp) end;
  if b.caduto_at is not null then dn := 0; end if;
  dn := least(dn, b.hp);
  update public.world_boss_colpi set fine_at = now(), colpi = k, danno = dn where id = p_id;
  update public.world_boss set hp = hp - dn where id = b.id returning * into b;
  if dn > 0 then perform public.w_xp(me, 5 + k / 3); perform public.w_piastrine(me, 3); end if;
  if b.hp <= 0 and b.caduto_at is null then
    update public.world_boss set caduto_at = now() where id = b.id;
    caduto := true;
    gm := public.w_gioco_gemme(me, (public.w_gioco_cfg()->>'boss_finale')::int, 'Gioco: colpo finale al Boss', 'boss:' || b.id, 'gioco:boss:' || b.id); perform public.w_piastrine(me, 20);
    for u in select user_id, sum(danno)::int d from public.world_boss_colpi where boss_id = b.id and danno > 0 group by user_id order by 2 desc loop
      pos := pos + 1;
      perform public.w_res(u.user_id, 25 + least(75, u.d / 8), 25 + least(75, u.d / 8), 10 + least(40, u.d / 16));
      perform public.w_xp(u.user_id, 40 + least(80, u.d / 5));
      if pos <= 3 then perform public.w_pay(u.user_id, case pos when 1 then 40 when 2 then 25 else 15 end, 'Boss della settimana: ' || b.nome, 'boss:' || b.id); end if;
      insert into public.world_feed(kind, actor, target, info) values ('boss_caduto', me, u.user_id, b.nome);
    end loop;
  end if;
  s := public.w_sup(me);
  return json_build_object('ok', true, 'colpi', k, 'danno', dn, 'hp', greatest(0, b.hp), 'hp0', b.hp0, 'caduto', caduto, 'grado', public.w_grado(s.xp), 'gemme', gm);
end $$;

--
-- Name: world_boss_info(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_boss_info() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); b public.world_boss; oggi int; mio int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  b := public.w_boss_di(me);
  if b.id is null then return json_build_object('ok', false, 'msg', 'Prima registra la tua casa nel mondo'); end if;
  select count(*) into oggi from public.world_boss_colpi c where c.boss_id = b.id and c.user_id = me
    and (c.start_at at time zone 'Europe/Rome')::date = (now() at time zone 'Europe/Rome')::date;
  select coalesce(sum(danno), 0) into mio from public.world_boss_colpi where boss_id = b.id and user_id = me;
  return json_build_object('ok', true, 'id', b.id, 'nome', b.nome, 'ic', b.ic, 'tipo', b.tipo, 'hp', b.hp, 'hp0', b.hp0, 'end_at', b.end_at,
    'caduto', b.caduto_at is not null, 'oggi', oggi, 'max', 3, 'mio', mio, 'molt', public.w_boss_molt(me, b.id),
    'top', coalesce((select json_agg(json_build_object('nick', public.w_nick(x.user_id), 'danno', x.d, 'io', x.user_id = me,
                       'alleato', x.user_id in (select public.w_allies_of(me))) order by x.d desc)
             from (select user_id, sum(danno)::int d from public.world_boss_colpi where boss_id = b.id and danno > 0 group by user_id order by 2 desc limit 10) x), '[]'::json),
    'alleati_oggi', coalesce((select json_agg(distinct public.w_nick(c.user_id)) from public.world_boss_colpi c
             where c.boss_id = b.id and c.danno > 0 and c.user_id <> me and c.user_id in (select public.w_allies_of(me))
               and (c.start_at at time zone 'Europe/Rome')::date = (now() at time zone 'Europe/Rome')::date), '[]'::json),
    'giocatori', (select count(distinct user_id) from public.world_boss_colpi where boss_id = b.id and danno > 0));
end $$;

--
-- Name: world_boss_inizia(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_boss_inizia() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); b public.world_boss; s public.world_superstite; oggi int; nid bigint; base int; m numeric;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  b := public.w_boss_di(me);
  if b.id is null then return json_build_object('ok', false, 'msg', 'Prima registra la tua casa nel mondo'); end if;
  if b.caduto_at is not null then return json_build_object('ok', false, 'msg', 'Il boss è già caduto: il prossimo arriva lunedì'); end if;
  select count(*) into oggi from public.world_boss_colpi c where c.boss_id = b.id and c.user_id = me
    and (c.start_at at time zone 'Europe/Rome')::date = (now() at time zone 'Europe/Rome')::date;
  if oggi >= 3 then return json_build_object('ok', false, 'msg', 'Oggi l’hai già attaccato 3 volte: torna domani'); end if;
  s := public.w_sup(me);
  if s.energia < 1 then return json_build_object('ok', false, 'msg', format('Serve 1 energia: si ricarica da sola (1 ogni %s min)', public.w_en_ric(s.abil))); end if;
  update public.world_superstite set energia = energia - 1,
    energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = me;
  update public.world_boss_colpi set fine_at = now(), colpi = 0 where user_id = me and fine_at is null;
  base := 1 + case when public.w_eq(s.equip, 'arma') >= 2 then 1 else 0 end + public.w_ab(s.abil, 'combattente') / 2;
  m := public.w_boss_molt(me, b.id);
  insert into public.world_boss_colpi(boss_id, user_id, base, molt) values (b.id, me, base, m) returning id into nid;
  return json_build_object('ok', true, 'id', nid, 'nome', b.nome, 'ic', b.ic, 'hp', b.hp, 'hp0', b.hp0, 'base', base, 'molt', m, 'durata', 20, 'rimasti', 2 - oggi);
end $$;

--
-- Name: world_bottega_compra(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_bottega_compra(p_item text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; s public.world_superstite; c int; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD'); n int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_item not in ('energia','bomba','scudo') then return json_build_object('ok', false, 'msg', 'Oggetto sconosciuto'); end if;
  w := public.w_wallet(me); s := public.w_sup(me);
  c := case p_item when 'energia' then 60 else 25 end;
  if w.mattoni < c then return json_build_object('ok', false, 'msg', format('Servono 🧱 %s', c)); end if;
  if p_item = 'energia' then
    n := coalesce((w.caps->>('energia_comprata:' || day))::int, 0);
    if n >= 2 then return json_build_object('ok', false, 'msg', 'Oggi hai già comprato energia 2 volte'); end if;
    update public.world_wallet set caps = jsonb_set(caps, array['energia_comprata:' || day], to_jsonb(n + 1)) where user_id = me;
    update public.world_superstite set energia = least(public.w_en_max(abil) + 5, energia + 5) where user_id = me;
  elsif p_item = 'bomba' then
    if s.bombe >= 5 then return json_build_object('ok', false, 'msg', 'Puoi tenere al massimo 5 bombe'); end if;
    update public.world_superstite set bombe = bombe + 1 where user_id = me;
  else
    if s.scudi >= 5 then return json_build_object('ok', false, 'msg', 'Puoi tenere al massimo 5 scudi'); end if;
    update public.world_superstite set scudi = scudi + 1 where user_id = me;
  end if;
  perform public.w_pay(me, -c, 'Bottega: ' || p_item);
  s := public.w_sup(me);
  return json_build_object('ok', true, 'msg', case p_item when 'energia' then '⚡ +5 energia' when 'bomba' then '💣 Bomba pronta' else '🛡️ Scudo pronto' end,
    'energia', s.energia, 'bombe', s.bombe, 'scudi', s.scudi);
end $$;

--
-- Name: world_buy(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_buy(p_bid text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_buy_mezzo(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_buy_mezzo(p_mezzo text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); price int; w public.world_wallet;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  price := case p_mezzo when 'bici' then 100 when 'moto' then 300 when 'auto' then 600 when 'fuori' then 1200 when 'furgone' then 1800 else null end;
  if price is null then return json_build_object('ok', false, 'msg', 'Mezzo non in vendita'); end if;
  if public.w_mz_rank(p_mezzo) <= public.w_mz_rank(public.w_mezzo(me)) then return json_build_object('ok', false, 'msg', 'Hai già un mezzo uguale o migliore'); end if;
  w := public.w_wallet(me);
  if w.mattoni < price then return json_build_object('ok', false, 'msg', 'Servono ' || price || ' Mattoni'); end if;
  update public.world_wallet set mattoni = mattoni - price, caps = jsonb_set(caps, '{mezzo_comprato}', to_jsonb(p_mezzo)) where user_id = me and mattoni >= price;
  insert into public.world_log(user_id, delta, reason, seen) values (me, -price, 'Mezzo comprato', true);
  return json_build_object('ok', true, 'msg', 'Nuovo mezzo pronto', 'mezzo', p_mezzo);
end $$;

--
-- Name: world_caccia_fine(bigint, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_caccia_fine(p_id bigint, p_uccisi integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); c public.world_cacce; s public.world_superstite; el numeric; u int; xp int; l int := 0; f int := 0; k int := 0;
  r numeric; q int; z jsonb; i int := 0; got json; g0 int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into c from public.world_cacce where id = p_id and user_id = me for update;
  if c.id is null or c.fine_at is not null then return json_build_object('ok', false, 'msg', 'Caccia già chiusa'); end if;
  el := extract(epoch from (now() - c.start_at));
  -- non si possono abbattere zombie più in fretta di così: 3 s per cominciare, poi almeno 1,2 s l'uno
  u := greatest(0, least(coalesce(p_uccisi, 0), c.n, floor((el - 3) / 1.2)::int));
  if el > 600 then u := 0; end if;
  s := public.w_sup(me); g0 := public.w_grado(s.xp);
  -- una scorta da ogni zombie abbattuto (i primi u della lista)
  for z in select * from jsonb_array_elements(c.zombie) loop
    i := i + 1; exit when i > u;
    q := case when z->>'k' = 'bruto' then 6 else 3 end; r := random();
    if r < 0.4 then f := f + q; elsif r < 0.75 then l := l + q; else k := k + q; end if;
  end loop;
  xp := round(5 * u * (1 + 0.1 * public.w_ab(s.abil, 'combattente'))) + case when u = c.n then 10 else 0 end;
  got := public.w_res(me, l, f, k);
  perform public.w_xp(me, xp);
  update public.world_cacce set fine_at = now(), uccisi = u,
    esito = jsonb_build_object('xp', xp, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int, 'carb', (got->>'carb')::int) where id = p_id;
  s := public.w_sup(me);
  return json_build_object('ok', true, 'uccisi', u, 'n', c.n, 'xp', xp, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int, 'carb', (got->>'carb')::int,
    'tutti', u = c.n, 'grado', public.w_grado(s.xp), 'salito', public.w_grado(s.xp) > g0);
end $$;

--
-- Name: world_caccia_inizia(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_caccia_inizia() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); s public.world_superstite; w public.world_wallet; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD');
  fatte int; g int; n int; z jsonb := '[]'::jsonb; i int; k text; nid bigint;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  w := public.w_wallet(me); s := public.w_sup(me);
  fatte := coalesce((w.caps->>('cacce:' || day))::int, 0);
  if fatte >= 10 then return json_build_object('ok', false, 'msg', 'Oggi hai già fatto 10 cacce: gli zombie tornano domani'); end if;
  if s.energia < 1 then return json_build_object('ok', false, 'msg', format('Serve ⚡ 1: si ricarica una ogni %s min', public.w_en_ric(s.abil))); end if;
  -- una caccia lasciata a metà da più di 10 minuti si chiude senza premi
  update public.world_cacce set fine_at = now(), uccisi = 0, esito = '{"scaduta":true}'::jsonb where user_id = me and fine_at is null and start_at < now() - interval '10 minutes';
  if exists (select 1 from public.world_cacce where user_id = me and fine_at is null) then
    return json_build_object('ok', false, 'msg', 'Hai già una caccia in corso');
  end if;
  g := public.w_grado(s.xp); n := least(6, 3 + g / 5);
  for i in 1..n loop
    k := case when random() < least(0.4, 0.1 + 0.02 * g) then 'bruto' when random() < 0.35 then 'corridore' else 'lento' end;
    z := z || jsonb_build_object('k', k, 'hp', case k when 'bruto' then 4 else 2 end,
      'b', round(random() * 240 - 120), 'dt', round(((i - 1) * 2.2 + random() * 1.5)::numeric, 1));
  end loop;
  update public.world_superstite set energia = energia - 1,
    energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = me;
  update public.world_wallet set caps = jsonb_set(caps, array['cacce:' || day], to_jsonb(fatte + 1)) where user_id = me;
  insert into public.world_cacce(user_id, n, zombie) values (me, n, z) returning id into nid;
  return json_build_object('ok', true, 'id', nid, 'zombie', z, 'n', n, 'rimaste', 9 - fatte,
    'danno', 1 + case when public.w_eq(s.equip, 'arma') >= 2 then 1 else 0 end);
end $$;

--
-- Name: world_cambio(text, text, integer, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_cambio(p_da text, p_a text, p_n integer, p_chiave text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; k jsonb := public.w_cambio_cfg();
  vd int; va int; cm int; n int; r int; hav int; s int; mx int;
  ic jsonb := '{"gemme":"💎","cibo":"🥫","legno":"🪵","carb":"⛽","mattoni":"🧱"}'::jsonb;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_da not in ('gemme','cibo','legno','carb','mattoni') or p_a not in ('cibo','legno','carb','mattoni') or p_da = p_a then
    return json_build_object('ok', false, 'msg', 'Cambio non valido (le gemme non si ottengono dalle risorse)'); end if;
  perform public.w_wallet(me);
  select * into w from public.world_wallet where user_id = me for update;
  if coalesce(p_chiave, '') <> '' and w.caps->>'cambio_ultimo' = p_chiave then return json_build_object('ok', true, 'gia', true, 'msg', 'Cambio già fatto'); end if;
  n := coalesce(p_n, 0);
  mx := (k->>(case when p_da = 'gemme' then 'max_gemme' else 'max_altro' end))::int;
  if n < 1 or n > mx then return json_build_object('ok', false, 'msg', 'Quantità da 1 a ' || mx); end if;
  vd := (k->'valori'->>p_da)::int; va := (k->'valori'->>p_a)::int;
  cm := case when p_da = 'gemme' then 0 else public.w_cambio_comm(me) end;
  r := floor(n::numeric * vd * (100 - cm) / 100 / va);
  if r < 1 then return json_build_object('ok', false, 'msg', 'Troppo poco: aumenta la quantità'); end if;
  hav := case p_da when 'gemme' then w.gemme when 'cibo' then w.cibo when 'legno' then w.legno when 'carb' then w.carb else w.mattoni end;
  if hav < n then return json_build_object('ok', false, 'msg', 'Non ne hai abbastanza: hai ' || (ic->>p_da) || ' ' || hav); end if;
  -- toglie
  if p_da = 'gemme' then
    s := public.w_gemme_add(me, -n, 'Cambio in ' || p_a, p_a, case when coalesce(p_chiave,'') <> '' then 'cmb:' || me || ':' || p_chiave end);
    if s = -1 then return json_build_object('ok', true, 'gia', true, 'msg', 'Cambio già fatto'); end if;
    if s is null then return json_build_object('ok', false, 'msg', 'Gemme insufficienti'); end if;
  elsif p_da = 'mattoni' then
    update public.world_wallet set mattoni = mattoni - n where user_id = me;
    insert into public.world_log(user_id, delta, reason, ref, seen) values (me, -n, 'Cambio in ' || p_a, 'cambio', true);
  else
    update public.world_wallet set cibo = cibo - case when p_da = 'cibo' then n else 0 end, legno = legno - case when p_da = 'legno' then n else 0 end,
      carb = carb - case when p_da = 'carb' then n else 0 end where user_id = me;
  end if;
  -- dà
  if p_a = 'mattoni' then perform public.w_pay(me, r, 'Cambio: ' || (ic->>p_da) || ' ' || n);
  else update public.world_wallet set cibo = cibo + case when p_a = 'cibo' then r else 0 end, legno = legno + case when p_a = 'legno' then r else 0 end,
      carb = carb + case when p_a = 'carb' then r else 0 end where user_id = me; end if;
  update public.world_wallet set caps = caps || jsonb_build_object('cambio_ultimo', coalesce(p_chiave, '')) where user_id = me;
  return json_build_object('ok', true, 'dato', n, 'ricevi', r, 'da', p_da, 'a', p_a, 'comm', cm,
    'msg', format('%s −%s → %s +%s', ic->>p_da, n, ic->>p_a, r));
end $$;

--
-- Name: world_cambio_info(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_cambio_info() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; k jsonb := public.w_cambio_cfg();
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  w := public.w_wallet(me);
  return json_build_object('ok', true, 'valori', k->'valori', 'comm', public.w_cambio_comm(me), 'max_gemme', (k->>'max_gemme')::int, 'max_altro', (k->>'max_altro')::int,
    'saldo', json_build_object('gemme', w.gemme, 'cibo', w.cibo, 'legno', w.legno, 'carb', w.carb, 'mattoni', w.mattoni),
    'senza_tetto', true);
end $$;

--
-- Name: world_cantiere_accelera(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_cantiere_accelera(p_id bigint) RETURNS json
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ select public.world_completa_subito('cantiere', p_id, null); $$;

--
-- Name: world_cantieri_miei(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_cantieri_miei() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid();
begin
  if me is null then return json_build_object('ok', false); end if;
  perform public.w_cantieri_tick();
  return json_build_object('ok', true, 'ora', now(), 'cantieri', coalesce((select json_agg(json_build_object('id', c.id, 'bid', c.bid, 'home', c.home, 'fine', c.fine,
      'inizio', c.inizio, 'tipo', c.tipo, 'def_kind', c.def_kind, 'def_level', c.def_level,
      'accelera', greatest(5, ceil(greatest(0, ceil(extract(epoch from c.fine - now()) / 60))::numeric / (public.w_pvp_cfg()->>'acc_min')::int))) order by c.fine)
    from public.world_cantieri c where c.user_id = me and c.stato = 'lavori'), '[]'::json));
end $$;

--
-- Name: world_casa_entra(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_casa_entra(p_bid text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_casa_info(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_casa_info(p_bid text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_casa_localita_set(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_casa_localita_set(p_bid text, p_loc text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); l text := public.w_testo_pulito(p_loc, 40);
begin
  if me is null or l is null then return json_build_object('ok', false); end if;
  if not public.w_casa_mia(me, p_bid) then return json_build_object('ok', false, 'msg', 'Non è una tua casa'); end if;
  insert into public.world_case_nomi(user_id, bid, localita) values (me, p_bid, l)
    on conflict (user_id, bid) do update set localita = excluded.localita, updated_at = now();
  return json_build_object('ok', true);
end $$;

--
-- Name: world_casa_nome_set(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_casa_nome_set(p_bid text, p_nome text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); n text := public.w_testo_pulito(p_nome, 32);
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if not public.w_casa_mia(me, p_bid) then return json_build_object('ok', false, 'msg', 'Non è una tua casa'); end if;
  insert into public.world_case_nomi(user_id, bid, nome) values (me, p_bid, n)
    on conflict (user_id, bid) do update set nome = excluded.nome, updated_at = now();
  return json_build_object('ok', true, 'bid', p_bid, 'nome', n,
    'msg', case when n is null then '🏷️ Nome tolto' else '🏷️ Ora si chiama «' || n || '»' end);
end $$;

--
-- Name: world_casa_provviste(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_casa_provviste(p_posto text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_case_integrita(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_case_integrita() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); k jsonb := public.w_pvp_cfg();
begin
  if me is null then return json_build_object('ok', false); end if;
  return json_build_object('ok', true, 'ora', now(), 'case', coalesce((select json_agg(json_build_object('bid', b.building_id, 'lat', b.lat, 'lon', b.lon, 'level', b.level,
      'integrita', b.integrita, 'danno', b.danno, 'caduta_at', b.caduta_at,
      'scade', b.caduta_at + make_interval(hours => (k->>'caduta_ore')::int), 'chi', public.w_nick(b.caduta_da),
      'legno', b.danno * (k->>'riparo_legno')::int + (100 - b.integrita) * (k->>'rip_integ_legno')::int,
      'mattoni', case when b.caduta_at is not null then (k->>'rip_caduta_mattoni')::int else 0 end) order by b.caduta_at nulls last, b.integrita)
    from public.world_buildings b where b.owner = me and (b.integrita < 100 or b.danno > 0 or b.caduta_at is not null)), '[]'::json));
end $$;

--
-- Name: world_case_nomi(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_case_nomi() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce(json_agg(json_build_object('bid', n.bid, 'nome', n.nome, 'localita', n.localita)), '[]'::json)
  from public.world_case_nomi n where n.user_id = auth.uid() and public.w_casa_mia(auth.uid(), n.bid); $$;

--
-- Name: world_case_stato(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_case_stato() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid();
begin
  if me is null then return json_build_object('ok', false); end if;
  perform public.w_cantieri_tick();
  return json_build_object('ok', true, 'ora', now(),
    'case', coalesce((select json_agg(z.x) from (
      select json_build_object('bid', h.building_id, 'home', true, 'danno', h.danno, 'integrita', 100, 'difese', public.w_difese_stato(h.building_id),
        'danno_pct', greatest(public.w_difese_pct(h.building_id), least(100, round(100.0 * h.danno / greatest(1, 50 + 12 * coalesce((select level from public.world_buildings where building_id = h.building_id), 1)))))) as x
        from public.world_homes h where h.user_id = me
      union all
      select json_build_object('bid', b.building_id, 'home', false, 'danno', b.danno, 'integrita', b.integrita, 'crollata', b.caduta_at is not null,
        'difese', public.w_difese_stato(b.building_id),
        'danno_pct', greatest(public.w_difese_pct(b.building_id), least(100, round(100.0 * b.danno / greatest(1, 45 + 12 * b.level))))) from public.world_buildings b where b.owner = me) z), '[]'::json),
    'orda', (select json_build_object('slot', o.slot_id, 'esito', o.esito, 'loot', o.loot, 'case', o.case_cadute) from public.world_orde_esiti o
             where o.user_id = me order by o.created_at desc limit 1),
    'attacchi', coalesce((select json_agg(json_build_object('bid', a.bid, 'quando', a.impatto, 'da', public.w_nick(a.attaccante), 'esito', (a.esito->>'esito')::int,
        'integ', (a.esito->>'integ')::int, 'danno', (a.esito->>'danno')::int) order by a.impatto desc)
      from (select * from public.world_attacchi where vittima = me and stato = 'risolto' order by impatto desc limit 10) a), '[]'::json),
    'perse', coalesce((select json_agg(json_build_object('kind', f.kind, 'da', case when f.kind = 'conquista' then public.w_nick(f.actor) end, 'quando', f.created_at) order by f.created_at desc)
      from (select * from public.world_feed where target = me and kind in ('conquista','casa_libera') and created_at > now() - interval '30 days' order by created_at desc limit 10) f), '[]'::json));
end $$;

--
-- Name: world_cassa_apri(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_cassa_apri(p_id text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); z json; r numeric; l int; f int; k int; mt int := 0; got json;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  z := public.w_zm_trova(p_id);
  if z is null or z->>'k' <> 'cassa' then return json_build_object('ok', false, 'msg', 'La cassa non c’è più'); end if;
  if p_lat is null or public.w_km(p_lat, p_lon, (z->>'lat')::float, (z->>'lon')::float) > 0.04 then return json_build_object('ok', false, 'msg', 'Avvicinati: devi essere a meno di 40 m'); end if;
  if exists (select 1 from public.world_zombie_presi where user_id = me and zid = p_id) then return json_build_object('ok', false, 'msg', 'L’hai già aperta'); end if;
  insert into public.world_zombie_presi(user_id, zid, tipo) values (me, p_id, 'cassa');
  r := random(); l := 6 + floor(random() * 10); f := 6 + floor(random() * 10); k := 3 + floor(random() * 6);
  got := public.w_res(me, l, f, k); perform public.w_xp(me, 10);
  if r < 0.15 then mt := 10 + floor(random() * 15); perform public.w_pay(me, mt, 'Lente: cassa con mattoni'); end if;
  if r > 0.9 then update public.world_superstite set bombe = least(5, bombe + 1) where user_id = me; end if;
  return json_build_object('ok', true, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int, 'carb', (got->>'carb')::int, 'mattoni', mt, 'bomba', r > 0.9, 'xp', 10);
end $$;

--
-- Name: world_cassa_manda(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_cassa_manda(p_id text) RETURNS json
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select public.world_cassa_manda2(p_id, null, null); $$;

--
-- Name: world_cassa_manda2(text, bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_cassa_manda2(p_id text, p_compagno bigint, p_casa text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); z json; r json;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  z := public.w_zm_trova(p_id);
  if z is null or z->>'k' <> 'cassa' then return json_build_object('ok', false, 'msg', 'La cassa non c’è più'); end if;
  -- prenotata subito: chi la apre con la Lente nello stesso momento trova "L'hai già aperta"
  insert into public.world_zombie_presi(user_id, zid, tipo) values (me, p_id, 'cassa') on conflict do nothing;
  if not found then return json_build_object('ok', false, 'msg', 'L’hai già presa'); end if;
  r := public.w_sped_avvia(me, 'misto', '📦 Cassa di rifornimenti', (z->>'lat')::float, (z->>'lon')::float, p_compagno, p_casa);
  if not coalesce((r->>'ok')::boolean, false) then
    delete from public.world_zombie_presi where user_id = me and zid = p_id;   -- non è partito: la cassa resta da prendere
    return r;
  end if;
  update public.world_spedizioni set calc = calc || jsonb_build_object('cassa', p_id) where id = (r->>'id')::bigint;
  return r;
end $$;

--
-- Name: world_chat_list(text, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_chat_list(p_room text, p_after bigint) RETURNS TABLE(id bigint, user_id uuid, nick text, wlevel integer, body text, created_at timestamp with time zone, mine boolean, room text)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select c.id, c.user_id, public.w_nick(c.user_id), public.w_lvl_of(c.user_id), c.body, c.created_at, c.user_id = auth.uid(), c.room
  from public.world_chat c
  where c.room = public.w_room(p_room) and not c.hidden and c.id > coalesce(p_after,0)
    and c.created_at > now() - interval '90 days'
    and not exists (select 1 from public.world_blocks b where b.user_id = auth.uid() and b.blocked = c.user_id)
  order by c.id desc limit 60;
$$;

--
-- Name: world_chat_report(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_chat_report(p_id bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare n int;
begin
  if auth.uid() is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  if public.is_admin() then update public.world_chat set hidden = true where id = p_id; return json_build_object('ok',true,'msg','Messaggio nascosto'); end if;
  insert into public.world_chat_reports(chat_id, reporter) values (p_id, auth.uid()) on conflict do nothing;
  select count(*) into n from public.world_chat_reports where chat_id = p_id;
  update public.world_chat set reports = n, hidden = (n >= 3) where id = p_id;
  return json_build_object('ok',true,'msg', case when n >= 3 then 'Segnalato: il messaggio è stato nascosto' else 'Segnalazione inviata, grazie' end);
end $$;

--
-- Name: world_chat_send(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_chat_send(p_room text, p_body text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); r text; b text := btrim(coalesce(p_body,''));
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi per scrivere'); end if;
  if char_length(b) < 1 then return json_build_object('ok',false,'msg','Scrivi qualcosa'); end if;
  if char_length(b) > 280 then return json_build_object('ok',false,'msg','Massimo 280 caratteri'); end if;
  if public.w_bad(b) then return json_build_object('ok',false,'msg','Non inviato: niente bestemmie, insulti pesanti o minacce. Si può discutere, non offendere.'); end if;
  if exists (select 1 from public.world_chat where user_id = me and created_at > now() - interval '4 seconds') then return json_build_object('ok',false,'msg','Piano: un messaggio ogni 4 secondi'); end if;
  if (select count(*) from public.world_chat where user_id = me and created_at > now() - interval '1 day') >= 200 then return json_build_object('ok',false,'msg','Oggi hai già scritto 200 messaggi'); end if;
  r := public.w_room(p_room);
  insert into public.world_chat(room, user_id, body) values (r, me, b);
  if random() < 0.02 then delete from public.world_chat where created_at < now() - interval '90 days'; end if;
  return json_build_object('ok',true,'room',r);
end $$;

--
-- Name: world_claim_home(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_claim_home(p_bid text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); h public.world_homes; b public.world_buildings; refund int; bonus int; inv boolean; same boolean;
begin
  p_bid := public.w_canon(p_bid, p_lat, p_lon);
  if me is null then return json_build_object('ok',false,'msg','accedi'); end if;
  if p_bid is null or length(p_bid) < 2 then return json_build_object('ok',false,'msg','edificio non riconosciuto'); end if;
  if exists (select 1 from public.world_excluded where building_id = p_bid) then return json_build_object('ok',false,'msg','edificio escluso dal gioco'); end if;
  perform public.w_wallet(me);
  select * into h from public.world_homes where user_id = me;
  if h.user_id is null then
    insert into public.world_homes(user_id, building_id, lat, lon) values (me, p_bid, p_lat, p_lon);
    return json_build_object('ok',true,'status','pending','msg','Casa registrata: domani riapri l’app per confermarla');
  end if;
  same := split_part(h.building_id,'#',1) = p_bid or public.w_km(h.lat,h.lon,p_lat,p_lon) < 0.025;
  if not same then
    if h.kind <> 'residence' and h.status = 'home' and h.changed_at > now() - interval '30 days' then
      return json_build_object('ok',false,'status',h.status,'msg','Puoi cambiare casa una volta ogni 30 giorni');
    end if;
    update public.world_homes set building_id = p_bid, lat = p_lat, lon = p_lon,
      status = case when h.kind = 'residence' then 'home' else 'pending' end,
      first_at = now(), confirmed_at = case when h.kind = 'residence' then now() else null end, changed_at = now(),
      unit = null, kind = case when h.kind = 'residence' then 'residence' else 'casa' end, kind_set = (h.kind = 'residence')
      where user_id = me;
    if h.kind = 'residence' then return json_build_object('ok',true,'status','home','msg','Residence: nuova casa attiva subito'); end if;
    return json_build_object('ok',true,'status','pending','msg','Nuova casa registrata: domani riapri l’app per confermarla');
  end if;
  if h.status = 'home' then return json_build_object('ok',true,'status','home','msg','È già casa tua'); end if;
  if h.kind <> 'residence' and h.first_at > now() - interval '20 hours' then
    return json_build_object('ok',true,'status','pending','msg','Conferma possibile da domani');
  end if;
  update public.world_homes set status = 'home', confirmed_at = now() where user_id = me;
  select * into b from public.world_buildings where building_id = p_bid for update;
  if b.building_id is null then
    insert into public.world_buildings(building_id, lat, lon) values (p_bid, p_lat, p_lon) on conflict (building_id) do nothing;
  elsif b.owner = me then
    update public.world_buildings set owner = null, paid = 0, bought_at = null where building_id = p_bid;
  elsif b.owner is not null and public.w_condo_edif(p_bid, p_lat, p_lon) then
    null; -- 🏢 condominio: l'appartamento comprato resta al suo padrone, e siete vicini alleati
  elsif b.owner is not null then
    refund := b.paid + b.upgrades;
    perform public.w_pay(b.owner, refund, 'Un abitante è arrivato in una tua casa: rimborso completo', p_bid);
    inv := exists (select 1 from public.profili_pubblici where user_id = me and invitato_da = left(b.owner::text,8));
    bonus := round(refund * (case when inv then 0.75 else 0.25 end));
    if (select count(*) from public.world_bonus where owner = b.owner and due_at > now() - interval '7 days') < 2 then
      insert into public.world_bonus(owner, claimant, building_id, amount, due_at) values (b.owner, me, p_bid, bonus, now() + interval '3 days');
    end if;
    update public.world_buildings set owner = null, paid = 0, bought_at = null where building_id = p_bid;
  end if;
  return json_build_object('ok',true,'status','home','msg','Confermata: questa è casa tua nel mondo');
end $$;

--
-- Name: world_coinq(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_coinq(p_target uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$ select auth.uid() is not null and public.w_coinq(auth.uid(), p_target); $$;

--
-- Name: world_collect(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_collect() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; rate int; hrs double precision; amt int;
begin
  if me is null then return json_build_object('ok',false); end if;
  w := public.w_wallet(me);
  select coalesce(sum(5 + 5*level + public.w_price(lat, lon) / 100),0) into rate from public.world_buildings where owner = me and caduta_at is null;
  hrs := least(168, extract(epoch from (now() - w.last_rent)) / 3600.0);
  amt := floor(rate * hrs / 24.0);
  if amt < 1 then return json_build_object('ok',false,'msg','Ancora niente da riscuotere','rate',rate); end if;
  update public.world_wallet set last_rent = now() where user_id = me;
  perform public.w_pay(me, amt, 'Affitti delle tue case');
  update public.world_log set seen = true where user_id = me and reason = 'Affitti delle tue case' and not seen;
  return json_build_object('ok',true,'got',amt,'rate',rate);
end $$;

--
-- Name: world_completa_subito(text, bigint, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_completa_subito(p_tipo text, p_id bigint, p_costo_visto integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); fine timestamptz; nuova timestamptz; costo int; s int; c public.world_cantieri; sp public.world_spedizioni;
  a public.world_attacchi; rf public.world_attacchi_rinforzi; sl public.world_sup_lavori; k jsonb := public.w_gem_cfg();
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_tipo = 'cantiere' then
    select * into c from public.world_cantieri where id = p_id and user_id = me for update;
    if c.id is null or c.stato <> 'lavori' then return json_build_object('ok', false, 'msg', 'Lavori già finiti'); end if;
    fine := c.fine; nuova := now();
  elsif p_tipo = 'sup' then
    select * into sl from public.world_sup_lavori where id = p_id and user_id = me for update;
    if sl.id is null or sl.stato <> 'lavori' then return json_build_object('ok', false, 'msg', 'Sviluppo già finito'); end if;
    fine := sl.fine; nuova := now();
  elsif p_tipo = 'spedizione' then
    select * into sp from public.world_spedizioni where id = p_id and user_id = me for update;
    if sp.id is null or sp.stato <> 'via' or sp.end_at <= now() then return json_build_object('ok', false, 'msg', 'Il superstite è già tornato'); end if;
    fine := sp.end_at; nuova := now();
  elsif p_tipo = 'attacco' then
    select * into a from public.world_attacchi where id = p_id and stato = 'viaggio' and attaccante = me for update;
    if a.id is null then return json_build_object('ok', false, 'msg', 'Attacco non più in viaggio'); end if;
    fine := a.impatto; nuova := now() + make_interval(mins => (k->>'attacco_min_rimasti')::int);
    if nuova >= fine then return json_build_object('ok', false, 'msg', 'Arriva già fra pochi minuti: non si può accelerare oltre'); end if;
  elsif p_tipo = 'rinforzo' then
    select * into rf from public.world_attacchi_rinforzi where id = p_id and helper = me for update;
    if rf.id is null or rf.arrivo <= now() then return json_build_object('ok', false, 'msg', 'I rinforzi sono già arrivati'); end if;
    fine := rf.arrivo; nuova := now();
  else return json_build_object('ok', false, 'msg', 'Attività non accelerabile'); end if;
  costo := greatest((k->>'subito_min')::int, ceil(greatest(0, extract(epoch from fine - nuova) / 60.0) / (k->>'min_per_gemma')::numeric)::int);
  if p_costo_visto is not null and costo > p_costo_visto then
    return json_build_object('ok', false, 'costo', costo, 'msg', format('Il costo ora è 💎 %s: conferma di nuovo', costo)); end if;
  s := public.w_gemme_add(me, -costo, 'Completa subito: ' || p_tipo, p_tipo || ':' || p_id, 'sub:' || p_tipo || ':' || p_id || ':' || to_char(fine, 'YYYYMMDDHH24MISS'));
  if s = -1 then return json_build_object('ok', true, 'gia', true, 'msg', 'Già completato'); end if;
  if s is null then return json_build_object('ok', false, 'costo', costo, 'msg', format('Servono 💎 %s', costo)); end if;
  if p_tipo = 'cantiere' then update public.world_cantieri set fine = nuova where id = p_id; perform public.w_cantieri_tick();
  elsif p_tipo = 'sup' then update public.world_sup_lavori set fine = nuova where id = p_id; perform public.w_sup_lavori_tick();
  elsif p_tipo = 'spedizione' then update public.world_spedizioni set end_at = nuova where id = p_id;
  elsif p_tipo = 'attacco' then
    update public.world_attacchi set impatto = nuova where id = p_id;
    perform public.w_feed_add('pvp_arrivo', me, a.vittima, a.lat, a.lon, a.id || '|' || (k->>'attacco_min_rimasti') || '|accelerato');
  elsif p_tipo = 'rinforzo' then
    update public.world_attacchi_rinforzi set arrivo = least(nuova, (select impatto from public.world_attacchi where id = rf.attacco_id)) where id = p_id;
  end if;
  return json_build_object('ok', true, 'costo', costo, 'gemme', s, 'msg', format('⚡ Fatto · 💎 −%s · ti restano 💎 %s', costo, s));
end $$;

--
-- Name: world_condo_break(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_condo_break(p_user uuid) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  return json_build_object('ok', false, 'msg', '🏢 I vicini di condominio non sono più alleati per forza: se lo siete, usa 💔 Rompi l’alleanza nella sua scheda');
end $$;

--
-- Name: world_condo_give(text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_condo_give(p_kind text, p_amount integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); k text := public.w_condo_key(auth.uid()); w public.world_wallet; c public.world_condo; ups int := 0; adm uuid; fee int;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  if k is null then return json_build_object('ok',false,'msg','Solo per chi abita in un condominio'); end if;
  if p_kind not in ('portone','cancello','telecamere') then return json_build_object('ok',false,'msg','Difesa non valida'); end if;
  if p_amount < 10 or p_amount > 500 then return json_build_object('ok',false,'msg','Da 10 a 500 Mattoni'); end if;
  w := public.w_wallet(me); if w.mattoni < p_amount then return json_build_object('ok',false,'msg','Mattoni insufficienti'); end if;
  adm := public.w_condo_admin(k);
  insert into public.world_condo(ckey, kind) values (k, p_kind) on conflict do nothing;
  select * into c from public.world_condo where ckey = k and kind = p_kind for update;
  if c.level >= 3 then return json_build_object('ok',false,'msg','Già al massimo'); end if;
  update public.world_wallet set mattoni = mattoni - p_amount where user_id = me;
  insert into public.world_log(user_id, delta, reason, ref, seen) values (me, -p_amount, 'Condominio: '||p_kind, k, true);
  insert into public.world_condo_gifts(ckey, kind, user_id, amount) values (k, p_kind, me, p_amount);
  c.pot := c.pot + p_amount;
  while c.level < 3 and c.pot >= 240 * (c.level + 1) loop c.pot := c.pot - 240 * (c.level + 1); c.level := c.level + 1; ups := ups + 1; end loop;
  update public.world_condo set level = c.level, pot = c.pot where ckey = k and kind = p_kind;
  -- compenso dell'amministratore (chi lo era prima di questo versamento): 10%
  fee := floor(p_amount * 0.10);
  if adm is not null and adm <> me and fee > 0 then perform public.w_pay(adm, fee, 'Compenso da amministratore del condominio'); end if;
  return json_build_object('ok',true,'level',c.level,'pot',c.pot,'up',ups,
    'msg', case when ups > 0 then 'Il condominio sale al livello '||c.level||'!' else 'Grazie! Contributo versato' end);
end $$;

--
-- Name: world_condo_info(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_condo_info() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with k as (select public.w_condo_key(auth.uid()) as ck),
  v as (select g.user_id, sum(g.amount)::int as tot from public.world_condo_gifts g, k where g.ckey = k.ck and g.created_at > now() - interval '30 days' and g.user_id is not null group by g.user_id),
  nb as (select distinct h.user_id, h.unit from public.world_homes h, k where k.ck is not null and h.kind = 'condominio' and h.user_id <> auth.uid()
           and public.w_condo_key(h.user_id) = k.ck)
  select case when auth.uid() is null or (select ck from k) is null then json_build_object('ok', false)
  else json_build_object('ok', true,
    'admin', (select json_build_object('user_id', v.user_id, 'nick', public.w_nick(v.user_id), 'tot', v.tot) from v order by v.tot desc, v.user_id limit 1),
    'sono_admin', (select public.w_condo_admin(ck) from k) = auth.uid(),
    'versati', coalesce((select json_agg(json_build_object('nick', public.w_nick(v.user_id), 'tot', v.tot, 'me', v.user_id = auth.uid()) order by v.tot desc) from v), '[]'::json),
    'me_tot', coalesce((select tot from v where user_id = auth.uid()), 0),
    'bonus', public.w_condo_bonus(auth.uid()),
    'vicini', coalesce((select json_agg(json_build_object('user_id', nb.user_id, 'nick', public.w_nick(nb.user_id), 'unit', nb.unit,
        'rotto', public.w_rift(auth.uid(), nb.user_id),
        'rotto_da_me', exists (select 1 from public.world_condo_rifts r where r.a = auth.uid() and r.b = nb.user_id),
        'pace_chiesta', exists (select 1 from public.world_condo_rifts r where (r.a = auth.uid() and r.b = nb.user_id and r.b_wants_peace) or (r.a = nb.user_id and r.b = auth.uid() and r.b_wants_peace)),
        'puo_rompere', public.w_condo_vicini(auth.uid(), nb.user_id)) order by nb.unit) from nb), '[]'::json)) end; $$;

--
-- Name: world_condo_peace(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_condo_peace(p_user uuid) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); r public.world_condo_rifts;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  select * into r from public.world_condo_rifts where (a = me and b = p_user) or (a = p_user and b = me);
  if r.a is null then return json_build_object('ok',false,'msg','Non avete rotto'); end if;
  if r.a = me then
    delete from public.world_condo_rifts where a = me and b = p_user;
    return json_build_object('ok',true,'peace',true,'msg','Pace fatta: siete di nuovo alleati');
  end if;
  update public.world_condo_rifts set b_wants_peace = true where a = p_user and b = me;
  return json_build_object('ok',true,'peace',false,'msg','Proposta di pace inviata: quando accetta tornate alleati');
end $$;

--
-- Name: world_condo_segnala(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_condo_segnala(p_bid text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_consigli(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_consigli() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); nid text := public.w_slot_id(public.w_next_slot(now())); w public.world_wallet; rate int; hrs double precision;
  minacce json; richieste json; alleati json; presidi json; bersagli json; c record;
begin
  if me is null then return json_build_object('ok', false); end if;
  perform public.w_assalti_tick(); perform public.w_pres_tick();
  w := public.w_wallet(me);
  -- assalti in arrivo sulle mie case e sui miei presidi
  select coalesce(json_agg(x order by x.atk desc), '[]'::json) into minacce from (
    select a.bid, case when a.bid like 'pres:%' then 'pres' when exists (select 1 from public.world_homes h where h.building_id = a.bid and h.user_id = me) then 'home' else 'owned' end as tipo,
      coalesce((select p.name from public.world_presidi p where 'pres:' || p.id = a.bid), '') as nome,
      coalesce((select b.lat from public.world_buildings b where b.building_id = a.bid), (select h.lat from public.world_homes h where h.building_id = a.bid limit 1), (select p.lat from public.world_presidi p where 'pres:' || p.id = a.bid)) as lat,
      coalesce((select b.lon from public.world_buildings b where b.building_id = a.bid), (select h.lon from public.world_homes h where h.building_id = a.bid limit 1), (select p.lon from public.world_presidi p where 'pres:' || p.id = a.bid)) as lon,
      least(40, sum(a.pts) filter (where a.kind = 'atk'))::int as atk, count(*) filter (where a.kind = 'atk')::int as n,
      least(24, coalesce(sum(a.pts) filter (where a.kind = 'aiuto'), 0))::int as aiuti, least(18, coalesce(sum(a.pts) filter (where a.kind = 'assi'), 0))::int as assi
    from public.world_assalti a
    where a.slot_id = nid and (a.bid in (select building_id from public.world_buildings where owner = me) or a.bid in (select building_id from public.world_homes where user_id = me)
           or a.bid in (select 'pres:' || id from public.world_presidi where holder = me))
    group by a.bid having count(*) filter (where a.kind = 'atk') > 0) x;
  -- alleati che chiedono aiuto per la prossima orda (e non li ho ancora aiutati)
  select coalesce(json_agg(x order by x.dist_km), '[]'::json) into richieste from (
    select h.user_id, public.w_nick(h.user_id) as nick, round(public.w_dist_km(me, h.user_id)::numeric, 1) as dist_km,
      public.w_mz_eff(me, coalesce(public.w_dist_km(me, h.user_id), 0)) as mezzo,
      public.w_mz_carb(public.w_mz_eff(me, coalesce(public.w_dist_km(me, h.user_id), 0)), public.w_dist_km(me, h.user_id)) as carb,
      coalesce(public.w_dist_km(me, h.user_id), 99) <= public.w_mz_range(public.w_mz_eff(me, coalesce(public.w_dist_km(me, h.user_id), 0))) as arrivo,
      public.w_mz_help(public.w_mz_eff(me, coalesce(public.w_dist_km(me, h.user_id), 0))) + public.w_dot(me) as pts
    from public.world_help h
    where h.slot_id = nid and h.user_id <> me and public.w_are_allies(me, h.user_id)
      and not exists (select 1 from public.world_help_given g where g.helper = me and g.target = h.user_id and g.slot_id >= nid)
    limit 6) x;
  -- edifici e presidi degli alleati sotto assalto
  select coalesce(json_agg(x), '[]'::json) into alleati from (
    select t.bid, t.owner, public.w_nick(t.owner) as nick, t.tipo, t.lat, t.lon, t.atk,
      public.w_azione(me, t.bid, t.lat, t.lon, 'aiuto') as aiuto
    from (select a.bid, coalesce(b.owner, p.holder) as owner, case when p.id is not null then 'pres' else 'owned' end as tipo,
            coalesce(b.lat, p.lat) as lat, coalesce(b.lon, p.lon) as lon, least(40, sum(a.pts))::int as atk
          from public.world_assalti a left join public.world_buildings b on b.building_id = a.bid left join public.world_presidi p on 'pres:' || p.id = a.bid
          where a.slot_id = nid and a.kind = 'atk' and coalesce(b.owner, p.holder) is not null and coalesce(b.owner, p.holder) <> me
            and public.w_are_allies(me, coalesce(b.owner, p.holder))
          group by a.bid, b.owner, p.holder, p.id, b.lat, p.lat, b.lon, p.lon) t
    where not exists (select 1 from public.world_assalti z where z.bid = t.bid and z.user_id = me and z.slot_id >= nid and z.kind = 'aiuto')
    limit 4) x;
  -- presidi liberi entro 5 km
  select coalesce(json_agg(x order by x.dist_km), '[]'::json) into presidi from (
    select p.id, p.name, p.kind, p.lat, p.lon, round(public.w_dist_pt(me, p.lat, p.lon)::numeric, 1) as dist_km,
      public.w_mz_carb(public.w_mz_eff(me, public.w_dist_pt(me, p.lat, p.lon)), public.w_dist_pt(me, p.lat, p.lon)) as carb
    from public.world_presidi p
    where p.holder is null and public.w_pres_near(me, p.lat, p.lon, 5.0)
    order by public.w_dist_pt(me, p.lat, p.lon) limit 3) x;
  -- case dei rivali più facili (livello basso, poche fortificazioni, vicine) che posso davvero assaltare
  select coalesce(json_agg(x), '[]'::json) into bersagli from (
    select y.building_id as bid, y.lat, y.lon, y.level, public.w_nick(y.owner) as nick, y.dist_km, public.w_fort(y.building_id) as fort,
      public.w_azione(me, y.building_id, y.lat, y.lon, 'atk') as atk
    from (select b.*, round(public.w_dist_pt(me, b.lat, b.lon)::numeric, 1) as dist_km from public.world_buildings b, public.world_homes h
          where h.user_id = me and b.owner is not null and b.owner <> me
            and b.lat between h.lat - 0.1 and h.lat + 0.1 and b.lon between h.lon - 0.14 and h.lon + 0.14
            and not public.w_are_allies(me, b.owner) and not public.w_shielded(b.owner)) y
    where y.dist_km <= 12
    order by y.level, public.w_fort(y.building_id), y.dist_km limit 3) x;
  select coalesce(sum(5 + 5*level + public.w_price(lat, lon) / 100),0) into rate from public.world_buildings where owner = me;
  hrs := least(168, extract(epoch from (now() - w.last_rent)) / 3600.0);
  return json_build_object('ok', true, 'slot', nid, 'minacce', minacce, 'richieste', richieste, 'alleati', alleati, 'presidi', presidi, 'bersagli', bersagli,
    'affitti', floor(rate * hrs / 24.0)::int, 'miei_presidi', (select count(*) from public.world_presidi where holder = me),
    'asked', exists (select 1 from public.world_help where user_id = me and slot_id = nid),
    'risorse', json_build_object('mattoni', w.mattoni, 'legno', w.legno, 'cibo', w.cibo, 'carb', w.carb));
end $$;

--
-- Name: world_coresidents(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_coresidents() RETURNS TABLE(user_id uuid, nick text, status text, seen_at timestamp with time zone, ally boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select o.user_id, public.w_nick(o.user_id), o.status, (select seen_at from public.profili_pubblici where user_id = o.user_id),
         public.w_are_allies(auth.uid(), o.user_id)
  from public.world_homes m join public.world_homes o on o.user_id <> m.user_id
   and (o.building_id = m.building_id or public.w_km(o.lat,o.lon,m.lat,m.lon) < 0.025)
  where m.user_id = auth.uid() and o.status in ('home','pending')
  order by o.status, 2;
$$;

--
-- Name: world_cuori_info(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_cuori_info() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); c jsonb;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  c := public.w_cuori(me);
  return (c || jsonb_build_object('ok', true, 'costo', ((c->>'max')::int - (c->>'cuori')::int) * (public.w_cuori_cfg()->>'gemme_cuore')::int,
    'ricarica_min', (public.w_cuori_cfg()->>'ricarica_min')::int))::json;
end $$;

--
-- Name: world_cuori_ricarica(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_cuori_ricarica() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_def_restaura(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_def_restaura(p_bid text, p_kind text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); d public.world_defs; home boolean; v_legno int; mins int; x public.world_cantieri;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_cantieri_tick();
  home := exists (select 1 from public.world_homes where building_id = p_bid and user_id = me);
  if not home and not exists (select 1 from public.world_buildings where building_id = p_bid and owner = me) then return json_build_object('ok', false, 'msg', 'Non è una tua casa'); end if;
  select * into d from public.world_defs where building_id = p_bid and kind = p_kind;
  if d.building_id is null or d.danno <= 0 then return json_build_object('ok', false, 'msg', 'Questa difesa è intatta'); end if;
  if exists (select 1 from public.world_cantieri where bid = p_bid and def_kind = p_kind and stato = 'lavori') then
    return json_build_object('ok', false, 'msg', '🔧 Ci stanno già lavorando'); end if;
  v_legno := public.w_restauro_legno(d.level, d.danno); mins := public.w_restauro_min(d.level, d.danno);
  update public.world_wallet w set legno = w.legno - v_legno where w.user_id = me and w.legno >= v_legno;
  if not found then return json_build_object('ok', false, 'msg', format('Servono 🪵 %s per restaurarla', v_legno)); end if;
  insert into public.world_cantieri(user_id, bid, home, fine, legno, mattoni, tipo, def_kind, def_level)
    values (me, p_bid, home, greatest(now(), coalesce((select max(fine) from public.world_cantieri where bid = p_bid and stato = 'lavori'), now())) + make_interval(mins => mins),
            v_legno, 0, 'restaura', p_kind, d.level) returning * into x;
  mins := ceil(extract(epoch from x.fine - now()) / 60);
  return json_build_object('ok', true, 'id', x.id, 'minuti', mins, 'fine', x.fine,
    'msg', format('🔧 Restauro avviato: pronto fra %s · 🪵 −%s', case when mins >= 60 then (mins / 60) || ' h ' || (mins % 60) || ' min' else mins || ' min' end, v_legno));
end $$;

--
-- Name: world_def_upgrade(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_def_upgrade(p_bid text, p_kind text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; lv int; cost int; mins int; home boolean; x public.world_cantieri;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  if p_kind not in ('fossato','barricate','sirena','fondamenta','fari','trappole','grate','recinto','cani','pompa') then return json_build_object('ok',false,'msg','Difesa non valida'); end if;
  home := exists (select 1 from public.world_homes where building_id = p_bid and user_id = me);
  if not home and not exists (select 1 from public.world_buildings where building_id = p_bid and owner = me) then return json_build_object('ok',false,'msg','Non è una tua casa'); end if;
  -- una difesa rovinata dall'orda va prima restaurata (world_def_restaura)
  if exists (select 1 from public.world_defs where building_id = p_bid and kind = p_kind and danno > 0) then
    return json_build_object('ok',false,'restaura',true,'danno',(select danno from public.world_defs where building_id = p_bid and kind = p_kind),
      'msg','🔧 Questa difesa è rovinata ('||(select danno from public.world_defs where building_id = p_bid and kind = p_kind)||'%): restaurala prima di salire di livello'); end if;
  if exists (select 1 from public.world_cantieri where bid = p_bid and def_kind = p_kind and tipo = 'restaura' and stato = 'lavori') then
    return json_build_object('ok',false,'msg','🔧 Restauro in corso: potrai salire di livello quando è finito'); end if;
  -- il livello conta anche i lavori già in coda
  lv := greatest(public.w_def(p_bid, p_kind), coalesce((select max(def_level) from public.world_cantieri where bid = p_bid and def_kind = p_kind and stato = 'lavori'), 0));
  if lv >= 3 then return json_build_object('ok',false,'msg','Già al massimo (o già in lavorazione)'); end if;
  cost := 80 * (lv + 1); w := public.w_wallet(me);
  if w.mattoni < cost then return json_build_object('ok',false,'msg','Servono '||cost||' Mattoni'); end if;
  update public.world_wallet set mattoni = mattoni - cost where user_id = me;
  insert into public.world_log(user_id, delta, reason, ref, seen) values (me, -cost, 'Fortificazione: '||p_kind||' livello '||(lv+1), p_bid, true);
  mins := (public.w_pvp_cfg()->>'pot_min')::int * (lv + 1);
  insert into public.world_cantieri(user_id, bid, home, fine, mattoni, tipo, def_kind, def_level)
    values (me, p_bid, home, greatest(now(), coalesce((select max(fine) from public.world_cantieri where bid = p_bid and stato = 'lavori'), now())) + make_interval(mins => mins),
            cost, 'potenzia', p_kind, lv + 1) returning * into x;
  mins := ceil(extract(epoch from x.fine - now()) / 60);
  return json_build_object('ok',true,'level',lv+1,'cost',cost,'cantiere',x.id,'fine',x.fine,'minuti',mins,
    'msg',format('🏗️ Lavori: %s livello %s pronto fra %s', p_kind, lv+1, case when mins >= 60 then (mins / 60) || ' h ' || (mins % 60) || ' min' else mins || ' min' end));
end $$;

--
-- Name: world_difar_fine(bigint, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_difar_fine(p_id bigint, p_uccisi integer, p_casa integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); r public.world_difar; el numeric; u int; v boolean; xp int; q int; got json; mt int := 0;
  w public.world_wallet; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD'); s public.world_superstite; g0 int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into r from public.world_difar where id = p_id and user_id = me for update;
  if r.id is null or r.fine_at is not null then return json_build_object('ok', false, 'msg', 'Difesa già chiusa'); end if;
  el := extract(epoch from (now() - r.start_at));
  if el > 600 then u := 0; else u := greatest(0, least(coalesce(p_uccisi, 0), r.n, floor((el - 2) / 0.8)::int)); end if;
  v := coalesce(p_casa, 0) > 0 and el >= r.ultimo and el <= 600;
  update public.world_difar set fine_at = now(), uccisi = u, vinto = v where id = p_id;
  s := public.w_sup(me); g0 := public.w_grado(s.xp);
  xp := 4 * u + case when v then 25 else 0 end;
  q := 2 * u + case when v then 10 else 0 end;
  got := public.w_res(me, q, q, q / 2);
  if xp > 0 then perform public.w_xp(me, xp); end if;
  if v then
    w := public.w_wallet(me);
    if coalesce((w.caps->>('difar_win:' || day))::int, 0) = 0 then
      mt := 15; perform public.w_pay(me, mt, 'Lente: casa difesa');
      update public.world_wallet set caps = jsonb_set(caps, array['difar_win:' || day], '1'::jsonb) where user_id = me;
    end if;
  end if;
  s := public.w_sup(me);
  return json_build_object('ok', true, 'uccisi', u, 'n', r.n, 'vinto', v, 'xp', xp, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int,
    'carb', (got->>'carb')::int, 'mattoni', mt, 'salito', public.w_grado(s.xp) > g0, 'grado', public.w_grado(s.xp));
end $$;

--
-- Name: world_difar_inizia(double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_difar_inizia(p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); h public.world_homes; s public.world_superstite; w public.world_wallet; a public.world_assedio;
  day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD'); fatte int; g int; d numeric; z jsonb := '[]'::jsonb;
  o int; i int; n int; k text; tot int := 0; ult numeric := 0; dt numeric; nid bigint; tor int; casa int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into h from public.world_homes where user_id = me;
  if h.user_id is null then return json_build_object('ok', false, 'msg', 'Prima registra la tua casa nel mondo'); end if;
  if p_lat is null then return json_build_object('ok', false, 'msg', 'Serve la posizione: permetti il GPS'); end if;
  d := public.w_km(p_lat, p_lon, h.lat, h.lon);
  if d > 0.3 then return json_build_object('ok', false, 'msg', format('Si difende solo vicino a casa: sei a %s m (serve meno di 300 m)', round(d * 1000))); end if;
  w := public.w_wallet(me); s := public.w_sup(me);
  fatte := coalesce((w.caps->>('difar:' || day))::int, 0);
  if fatte >= 6 then return json_build_object('ok', false, 'msg', 'Oggi hai già difeso la casa 6 volte: riposati'); end if;
  if s.energia < 1 then return json_build_object('ok', false, 'msg', format('Serve 1 energia: si ricarica da sola (1 ogni %s min)', public.w_en_ric(s.abil))); end if;
  update public.world_difar set fine_at = now(), uccisi = 0, vinto = false where user_id = me and fine_at is null;
  select * into a from public.world_assedio where user_id = me;
  tor := 1 + least(2, public.w_ass_up(coalesce(a.up, '{}'::jsonb), 'torretta'));
  casa := 5 + public.w_ass_up(coalesce(a.up, '{}'::jsonb), 'casa');
  g := public.w_grado(s.xp);
  for o in 1..3 loop
    n := least(8, 2 + o + g / 6);
    for i in 1..n loop
      k := case when random() < 0.1 + 0.06 * o then 'bruto' when random() < 0.35 then 'corridore' else 'lento' end;
      dt := round(((o - 1) * 22 + (i - 1) * 2.4 + random() * 1.5)::numeric, 1);
      z := z || jsonb_build_object('k', k, 'hp', case k when 'bruto' then 4 else 2 end, 'o', o, 'b', round(random() * 360), 'dt', dt);
      tot := tot + 1; ult := greatest(ult, dt);
    end loop;
  end loop;
  update public.world_superstite set energia = energia - 1,
    energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = me;
  update public.world_wallet set caps = jsonb_set(caps, array['difar:' || day], to_jsonb(fatte + 1)) where user_id = me;
  insert into public.world_difar(user_id, n, ultimo, zombie) values (me, tot, ult, z) returning id into nid;
  return json_build_object('ok', true, 'id', nid, 'zombie', z, 'n', tot, 'torrette', tor, 'casa', casa, 'rimaste', 5 - fatte,
    'danno', 1 + case when public.w_eq(s.equip, 'arma') >= 2 then 1 else 0 end);
end $$;

--
-- Name: world_difendi(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_difendi(p_bid text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); a json; w public.world_wallet; k text := 'aiuti:' || to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD'); n int; quando text;
begin
  a := public.w_azione(me, p_bid, p_lat, p_lon, 'aiuto');
  if not (a->>'ok')::boolean then return a; end if;
  update public.world_wallet set carb = carb - (a->>'carb')::int where user_id = me and carb >= (a->>'carb')::int;
  if not found then return json_build_object('ok',false,'msg','Carburante insufficiente'); end if;
  insert into public.world_assalti(bid, user_id, slot_id, kind, pts) values (a->>'bid', me, a->>'slot', 'aiuto', (a->>'pts')::int) on conflict do nothing;
  w := public.w_wallet(me); n := coalesce((w.caps->>k)::int,0);
  if n < 5 then
    update public.world_wallet set caps = jsonb_set(caps, array[k], to_jsonb(n+1)) where user_id = me;
    perform public.w_pay(me, 10, 'Difesa di un alleato');
    update public.world_log set seen = true where user_id = me and reason = 'Difesa di un alleato' and not seen;
  end if;
  perform public.w_feed_add('difesa', me, (a->>'owner')::uuid, null, null, a->>'tipo');
  quando := case when (a->>'in_tempo')::boolean then 'in tempo per l’orda delle ' || right(a->>'slot',2) || ':00' else 'troppo tardi: vale per l’orda delle ' || right(a->>'slot',2) || ':00' end;
  return json_build_object('ok',true,'pts',(a->>'pts')::int,'msg','🛡️ In viaggio ' || public.w_mz_nome(a->>'mezzo') || ': arrivi tra ' || (a->>'eta_min') || ' min, ' || quando || '. +' || (a->>'pts') || ' alla difesa'
    || case when (a->>'carb')::int > 0 then ' · ⛽ −' || (a->>'carb') else '' end || case when n < 5 then ' · +10 Mattoni a te' else '' end);
end $$;

--
-- Name: world_difesa_bomba(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_difesa_bomba(p_id bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); n int;
begin
  if me is null then return json_build_object('ok', false); end if;
  if not exists (select 1 from public.world_partite where id = p_id and user_id = me and fine_at is null) then return json_build_object('ok', false, 'msg', 'Partita finita'); end if;
  update public.world_superstite set bombe = bombe - 1 where user_id = me and bombe > 0 returning bombe into n;
  if n is null then return json_build_object('ok', false, 'msg', 'Non hai bombe: le trovi in 🛒 Bottega'); end if;
  update public.world_partite set bombe = bombe + 1 where id = p_id;
  return json_build_object('ok', true, 'bombe', n);
end $$;

--
-- Name: world_difesa_fine(bigint, integer, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_difesa_fine(p_id bigint, p_uccisi integer, p_resistita boolean) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); p public.world_partite; s public.world_superstite; w public.world_wallet; el numeric; u int; xp int; q int; r numeric;
  l int := 0; f int := 0; k int := 0; mt int := 0; i int; got json; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD'); fatti int; g0 int; res boolean;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into p from public.world_partite where id = p_id and user_id = me for update;
  if p.id is null or p.fine_at is not null then return json_build_object('ok', false, 'msg', 'Partita già chiusa'); end if;
  el := extract(epoch from (now() - p.start_at));
  -- al massimo 4 zombie al secondo (più quelli spazzati dalle bombe), e la partita dura 45 secondi
  u := greatest(0, least(coalesce(p_uccisi, 0), floor(el * 4)::int + p.bombe * 12, 260));
  if el > 300 then u := 0; end if;
  res := coalesce(p_resistita, false) and el >= 40;
  s := public.w_sup(me); g0 := public.w_grado(s.xp);
  xp := 2 * u + case when res then 15 else 0 end;
  q := u / 2;
  for i in 1..q loop r := random(); if r < 0.4 then f := f + 2; elsif r < 0.75 then l := l + 2; else k := k + 2; end if; end loop;
  got := public.w_res(me, l, f, k);
  perform public.w_xp(me, xp);
  if res then
    w := public.w_wallet(me); fatti := coalesce((w.caps->>('partite_mt:' || day))::int, 0);
    if fatti < 50 then mt := least(5, 50 - fatti);
      update public.world_wallet set caps = jsonb_set(caps, array['partite_mt:' || day], to_jsonb(fatti + mt)) where user_id = me;
      perform public.w_pay(me, mt, 'Difendi la casa: casa salva');
    end if;
  end if;
  update public.world_partite set fine_at = now(), uccisi = u, resistita = res,
    esito = jsonb_build_object('xp', xp, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int, 'carb', (got->>'carb')::int, 'mattoni', mt) where id = p_id;
  s := public.w_sup(me);
  return json_build_object('ok', true, 'uccisi', u, 'resistita', res, 'xp', xp, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int, 'carb', (got->>'carb')::int,
    'mattoni', mt, 'grado', public.w_grado(s.xp), 'salito', public.w_grado(s.xp) > g0,
    'record', u > coalesce((select max(uccisi) from public.world_partite where user_id = me and id <> p_id), 0));
end $$;

--
-- Name: world_difesa_inizia(boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_difesa_inizia(p_scudo boolean) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); s public.world_superstite; w public.world_wallet; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD');
  fatte int; g int; lv int; v int; gr boolean; nid bigint; sc boolean := false;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  w := public.w_wallet(me); s := public.w_sup(me); g := public.w_grado(s.xp);
  fatte := coalesce((w.caps->>('partite:' || day))::int, 0);
  if fatte >= 15 then return json_build_object('ok', false, 'msg', 'Oggi hai giocato 15 partite: gli zombie si riposano fino a domani'); end if;
  update public.world_partite set fine_at = now(), uccisi = 0, resistita = false, esito = '{"scaduta":true}'::jsonb
    where user_id = me and fine_at is null and start_at < now() - interval '5 minutes';
  if exists (select 1 from public.world_partite where user_id = me and fine_at is null) then
    update public.world_partite set fine_at = now(), uccisi = 0, resistita = false, esito = '{"abbandonata":true}'::jsonb where user_id = me and fine_at is null;
  end if;
  gr := fatte = 0;
  if not gr and s.energia < 1 then return json_build_object('ok', false, 'msg', format('Serve ⚡ 1: si ricarica una ogni %s min (o compra energia in 🛒 Bottega)', public.w_en_ric(s.abil))); end if;
  if not gr then
    update public.world_superstite set energia = energia - 1,
      energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = me;
  end if;
  if coalesce(p_scudo, false) and s.scudi > 0 then sc := true; update public.world_superstite set scudi = scudi - 1 where user_id = me; end if;
  lv := coalesce((select b.level from public.world_homes h join public.world_buildings b on b.building_id = h.building_id where h.user_id = me), 1);
  v := least(8, lv + 2) + case when sc then 2 else 0 end;
  update public.world_wallet set caps = jsonb_set(caps, array['partite:' || day], to_jsonb(fatte + 1)) where user_id = me;
  insert into public.world_partite(user_id, vite, ondate, gratis, scudo) values (me, v, least(6, 3 + g / 4), gr, sc) returning id into nid;
  return json_build_object('ok', true, 'id', nid, 'vite', v, 'ondate', least(6, 3 + g / 4), 'durata', 45, 'gratis', gr, 'scudo', sc,
    'bombe', s.bombe, 'velocita', round(1 + 0.04 * least(g, 20), 2), 'rimaste', 14 - fatte);
end $$;

--
-- Name: world_dm_cancella(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_dm_cancella(p_id bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); d public.world_dm;
begin
  select * into d from public.world_dm where id = p_id and from_u = me for update;
  if d.id is null then return json_build_object('ok', false, 'msg', 'Messaggio non trovato'); end if;
  if d.created_at < now() - make_interval(mins => (public.w_m2_cfg()->>'cancella_min')::int) then
    return json_build_object('ok', false, 'msg', 'Si può eliminare solo entro un’ora'); end if;
  update public.world_dm set cancellato = true, body = '', foto = null where id = p_id;
  return json_build_object('ok', true, 'msg', '🗑️ Messaggio eliminato per tutti');
end $$;

--
-- Name: world_dm_invia(uuid, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_dm_invia(p_to uuid, p_body text, p_foto text, p_chiave text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_dm_list(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_dm_list(p_with uuid) RETURNS TABLE(id bigint, mine boolean, body text, created_at timestamp with time zone)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  update public.world_dm set read = true where to_u = auth.uid() and from_u = p_with and not read;
  return query select d.id, d.from_u = auth.uid(), d.body, d.created_at from public.world_dm d
    where (d.from_u = auth.uid() and d.to_u = p_with) or (d.from_u = p_with and d.to_u = auth.uid())
    order by d.id desc limit 60;
end $$;

--
-- Name: world_dm_list2(uuid, bigint, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_dm_list2(p_with uuid, p_dopo bigint, p_prima bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_dm_send(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_dm_send(p_to uuid, p_body text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare r json := public.world_dm_invia(p_to, p_body, null, null);
begin return json_build_object('ok', (r->>'ok')::boolean, 'msg', r->>'msg'); end $$;

--
-- Name: world_dm_threads(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_dm_threads() RETURNS TABLE(user_id uuid, nick text, last_body text, last_at timestamp with time zone, unread bigint)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with m as (select case when from_u = auth.uid() then to_u else from_u end as other, body, created_at, (to_u = auth.uid() and not read) as un
             from public.world_dm where from_u = auth.uid() or to_u = auth.uid())
  select m.other, public.w_nick(m.other), (array_agg(m.body order by m.created_at desc))[1], max(m.created_at), count(*) filter (where m.un)
  from m group by m.other order by max(m.created_at) desc limit 50;
$$;

--
-- Name: world_dm_threads2(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_dm_threads2() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_earn(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_earn(p_reason text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD');
  k text; n int; lim int; amt int; got int := 0; c int; done int;
begin
  if me is null then return json_build_object('ok',false,'msg','accedi'); end if;
  w := public.w_wallet(me);
  if p_reason in ('notte','missione','login') then
    lim := case p_reason when 'notte' then 5 when 'missione' then 3 else 1 end;
    amt := case p_reason when 'notte' then 10 when 'missione' then 15 else 20 end;
    k := p_reason || ':' || day;
    n := coalesce((w.caps->>k)::int, 0);
    if n >= lim then return json_build_object('ok',false,'msg','limite di oggi raggiunto','mattoni',w.mattoni); end if;
    update public.world_wallet set caps = jsonb_set(caps, array[k], to_jsonb(n+1)) where user_id = me;
    perform public.w_pay(me, amt, case p_reason when 'notte' then 'Notte vinta' when 'missione' then 'Missione del giorno' else 'Accesso del giorno' end);
    got := amt;
    -- (042) niente più risorse all'accesso del giorno: il cibo non arriva col tempo
  elsif p_reason = 'verifica' then
    -- valutazione della casa (una volta)
    if coalesce((w.caps->>'valutazione')::int,0) = 0 and exists (select 1 from public.profili_pubblici where user_id = me and indice is not null) then
      update public.world_wallet set caps = jsonb_set(caps, '{valutazione}', '1') where user_id = me;
      perform public.w_pay(me, 200, 'Casa vera valutata'); got := got + 200;
      perform public.w_res(me, 50, 50, 30);
    end if;
    -- codici sconto usati davvero in negozio
    select count(*) into c from public.coupons where user_id = me and redeemed_at is not null;
    done := coalesce((w.caps->>'codici')::int,0);
    if c > done then
      update public.world_wallet set caps = jsonb_set(caps, '{codici}', to_jsonb(c)) where user_id = me;
      perform public.w_pay(me, (c-done)*100, 'Codice sconto usato in negozio'); got := got + (c-done)*100;
    end if;
    -- amici invitati che hanno valutato la casa
    select count(*) into c from public.profili_pubblici where invitato_da = left(me::text,8) and user_id <> me and indice is not null;
    done := coalesce((w.caps->>'inviti')::int,0);
    if c > done then
      update public.world_wallet set caps = jsonb_set(caps, '{inviti}', to_jsonb(c)) where user_id = me;
      perform public.w_pay(me, (c-done)*150, 'Amico invitato ha valutato la casa'); got := got + (c-done)*150;
    end if;
  end if;
  select * into w from public.world_wallet where user_id = me;
  return json_build_object('ok', got > 0, 'got', got, 'mattoni', w.mattoni);
end $$;

--
-- Name: world_edificio_info(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_edificio_info(p_bid text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); t json; own uuid; nid text := public.w_slot_id(public.w_next_slot(now())); b text; vis boolean; e public.world_assalti_esiti;
begin
  perform public.w_assalti_tick(); perform public.w_pres_tick();
  t := public.w_target(p_bid, p_lat, p_lon);
  if t->>'tipo' = 'none' then return json_build_object('tipo','none'); end if;
  own := (t->>'owner')::uuid; b := t->>'bid';
  vis := own is not null and (own = me or public.w_home_known(me, own) or t->>'tipo' <> 'home');
  select * into e from public.world_assalti_esiti where bid = b and slot_id = public.w_slot_id(public.w_prev_slot(now()));
  return json_build_object('tipo', t->>'tipo', 'bid', b, 'level', (t->>'level')::int, 'nome', t->>'nome',
    'owner', case when vis then own end, 'nick', case when vis then public.w_nick(own) end,
    'mio', own = me, 'alleato', own is not null and own <> me and public.w_are_allies(me, own),
    'scudo', own is not null and public.w_shielded(own), 'custodita', case when t->>'tipo' = 'home' then public.w_custodita(own) end,
    'presente_at', case when own = me and t->>'tipo' = 'home' then (select presente_at from public.world_homes where user_id = me) end,
    'fort', public.w_fort(b),
    'rendita', case when t->>'tipo' = 'owned' then 5 + 5 * (t->>'level')::int + public.w_price((t->>'lat')::double precision, (t->>'lon')::double precision) / 100 end,
    'slot', nid,
    'assalti', (select count(*) from public.world_assalti where bid = b and slot_id = nid and kind = 'atk'),
    'assalti_pts', least(40, (select coalesce(sum(pts),0) from public.world_assalti where bid = b and slot_id = nid and kind = 'atk')),
    'aiuti', (select count(*) from public.world_assalti where bid = b and slot_id = nid and kind = 'aiuto'),
    'aiuti_pts', least(24, (select coalesce(sum(pts),0) from public.world_assalti where bid = b and slot_id = nid and kind = 'aiuto')),
    'assi_pts', least(18, (select coalesce(sum(pts),0) from public.world_assalti where bid = b and slot_id = nid and kind = 'assi')),
    'ultimo', case when e.bid is not null then json_build_object('esito', e.esito, 'vincitore', public.w_nick(e.vincitore)) end,
    'atk', public.w_azione(me, p_bid, p_lat, p_lon, 'atk'), 'aiuto', public.w_azione(me, p_bid, p_lat, p_lon, 'aiuto'), 'assi', public.w_azione(me, p_bid, p_lat, p_lon, 'assi'),
    'risorse', (select json_build_object('legno', legno, 'cibo', cibo, 'carb', carb, 'mattoni', mattoni) from public.world_wallet where user_id = me));
end $$;

--
-- Name: world_energia_compra(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_energia_compra(p_n integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_energia_info(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_energia_info() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); s public.world_superstite; w public.world_wallet; mx int; k int := greatest(1, (public.w_en_cfg()->>'cibo_per_energia')::int);
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  s := public.w_sup(me); w := public.w_wallet(me); mx := public.w_en_max(s.abil);
  return json_build_object('ok', true, 'cibo', coalesce(w.cibo, 0), 'energia', s.energia, 'energia_max', mx, 'cibo_per_energia', k,
    'possibili', greatest(0, least(mx - s.energia, floor(coalesce(w.cibo, 0)::numeric / k)::int)));
end $$;

--
-- Name: world_errore(text, text, text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_errore(p_msg text, p_dove text, p_stack text, p_pagina text, p_ver text, p_ua text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare g date := (now() at time zone 'Europe/Rome')::date; m text; d text; v text; f text; me uuid := auth.uid();
begin
  m := left(coalesce(nullif(btrim(p_msg), ''), '?'), 300);
  d := left(coalesce(p_dove, ''), 200);
  v := left(coalesce(p_ver, ''), 20);
  f := md5(m || '|' || d || '|' || v);
  update public.world_errori set n = least(n + 1, 1000000), ultimo = now(),
      utenti = utenti + case when me is not null and ultimo_uid is distinct from me then 1 else 0 end,
      ultimo_uid = coalesce(me, ultimo_uid)
    where giorno = g and firma = f;
  if found then return true; end if;
  if (select count(*) from public.world_errori where giorno = g) >= 3000 then return false; end if;
  insert into public.world_errori(giorno, firma, msg, dove, stack, pagina, ver, ua, ultimo_uid)
    values (g, f, m, d, left(coalesce(p_stack, ''), 2000), left(coalesce(p_pagina, ''), 120), v, left(coalesce(p_ua, ''), 200), me)
    on conflict (giorno, firma) do update set n = public.world_errori.n + 1, ultimo = now();
  if random() < 0.01 then delete from public.world_errori where giorno < g - 60; end if;
  return true;
end $$;

--
-- Name: world_esplora_casa(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_esplora_casa(p_bid text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_esplora_dove(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_esplora_dove() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce((select json_build_object('ok', true, 'lat', lat, 'lon', lon, 'at', at) from public.world_esplora where user_id = auth.uid()), json_build_object('ok', true)); $$;

--
-- Name: world_esplora_muovi(double precision, double precision, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_esplora_muovi(p_lat double precision, p_lon double precision, p_casa boolean DEFAULT false) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); c jsonb := public.w_arena_cfg(); ex public.world_esplora; d numeric; max_m numeric; kc numeric; s public.world_superstite; r numeric;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_lat is null or p_lon is null then return json_build_object('ok', false, 'msg', 'Posizione mancante'); end if;
  kc := public.w_casa_vicina_km(me, p_lat, p_lon);
  if kc is null then return json_build_object('ok', false, 'msg', 'Ti serve una casa nel mondo'); end if;
  select * into ex from public.world_esplora where user_id = me for update;
  if p_casa or ex.user_id is null then
    if kc * 1000 > (c->>'esplora_casa_m')::int then return json_build_object('ok', false, 'msg', 'Il superstite parte da una delle tue case'); end if;
    insert into public.world_esplora(user_id, lat, lon, at) values (me, p_lat, p_lon, now())
      on conflict (user_id) do update set lat = excluded.lat, lon = excluded.lon, at = now();
    return json_build_object('ok', true, 'lat', p_lat, 'lon', p_lon);
  end if;
  s := public.w_sup(me); r := public.w_sup_raggio(s.xp, s.abil);
  if kc > r then return json_build_object('ok', false, 'lat', ex.lat, 'lon', ex.lon, 'msg', format('Più in là no: il superstite si allontana al massimo %s km dalle tue case', r)); end if;
  d := public.w_km(ex.lat, ex.lon, p_lat, p_lon) * 1000;
  max_m := least(600, extract(epoch from now() - ex.at) * (c->>'esplora_vel_ms')::numeric) + (c->>'esplora_toll_m')::numeric;
  if d > max_m then return json_build_object('ok', false, 'lat', ex.lat, 'lon', ex.lon, 'msg', 'Troppo veloce: il superstite cammina, non vola'); end if;
  update public.world_esplora set lat = p_lat, lon = p_lon, at = now() where user_id = me;
  return json_build_object('ok', true, 'lat', p_lat, 'lon', p_lon);
end $$;

--
-- Name: world_eventi_qui(double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_eventi_qui(p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; ul timestamptz;
begin
  if me is null or p_lat is null or p_lon is null then return '[]'::json; end if;
  update public.world_eventi set stato = 'finito' where stato = 'attivo' and end_at <= now() and public.w_km(lat, lon, p_lat, p_lon) < 3;
  if not exists (select 1 from public.world_eventi e where e.stato = 'attivo' and public.w_km(e.lat, e.lon, p_lat, p_lon) < 1.5) then
    w := public.w_wallet(me); ul := nullif(w.caps->>'evt_qui', '')::timestamptz;
    if ul is null or ul < now() - interval '30 minutes' then
      if public.w_evento_nuovo(p_lat, p_lon) is not null then
        update public.world_wallet set caps = caps || jsonb_build_object('evt_qui', now()) where user_id = me;
      end if;
    end if;
  end if;
  return (select coalesce(json_agg(x order by x.m), '[]'::json) from (
    select e.id, e.kind, e.nome, e.lat, e.lon, e.end_at, e.hp, e.hp_max, e.posti, round(public.w_km(p_lat, p_lon, e.lat, e.lon) * 1000) as m,
      (select count(*) from public.world_eventi_azioni a where a.evento_id = e.id) as gente,
      (select row_to_json(a) from public.world_eventi_azioni a where a.evento_id = e.id and a.user_id = me) as mio
    from public.world_eventi e
    where e.stato = 'attivo' and e.end_at > now() and public.w_km(p_lat, p_lon, e.lat, e.lon) <= 2) x);
end $$;

--
-- Name: world_eventi_vicini(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_eventi_vicini() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); s public.world_superstite;
begin
  if me is null then return '[]'::json; end if;
  s := public.w_sup(me);
  return (select coalesce(json_agg(x order by x.km), '[]'::json) from (
    select e.id, e.kind, e.nome, e.lat, e.lon, e.end_at, e.hp, e.hp_max, e.posti,
      public.w_sped_km(me, e.lat, e.lon) as km, public.w_sup_raggio(s.xp, s.abil) as raggio,
      (select count(*) from public.world_eventi_azioni a where a.evento_id = e.id) as gente,
      (select row_to_json(a) from public.world_eventi_azioni a where a.evento_id = e.id and a.user_id = me) as mio
    from public.world_eventi e
    where e.stato = 'attivo' and e.end_at > now() and public.w_sped_km(me, e.lat, e.lon) <= 30) x);
end $$;

--
-- Name: world_evento_azione(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_evento_azione(p_id bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if auth.uid() is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  return public.w_evento_esegui(auth.uid(), p_id, false);
end $$;

--
-- Name: world_evento_azione_da(bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_evento_azione_da(p_id bigint, p_casa text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_evento_info(bigint, double precision, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_evento_info(p_id bigint, p_lat double precision, p_lon double precision, p_acc double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_evento_qui(bigint, double precision, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_evento_qui(p_id bigint, p_lat double precision, p_lon double precision, p_acc double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); e public.world_eventi; d numeric; mx numeric;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into e from public.world_eventi where id = p_id;
  if e.id is null or e.stato <> 'attivo' or e.end_at <= now() then return json_build_object('ok', false, 'msg', 'L’evento è finito'); end if;
  if p_lat is null or p_lon is null then return json_build_object('ok', false, 'msg', 'Serve la posizione: permetti il GPS'); end if;
  d := public.w_km(p_lat, p_lon, e.lat, e.lon) * 1000; mx := 60 + least(30, greatest(0, coalesce(p_acc, 0)));
  if d > mx then return json_build_object('ok', false, 'msg', format('Avvicinati: sei a %s m (serve meno di %s m)', round(d), round(mx))); end if;
  return public.w_evento_esegui(me, p_id, true);
end $$;

--
-- Name: world_fav_set(uuid, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_fav_set(p_user uuid, p_on boolean) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if auth.uid() is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  if p_user is null or p_user = auth.uid() then return json_build_object('ok',false,'msg','Non puoi salvare te stesso'); end if;
  if p_on then
    if (select count(*) from public.world_favs where user_id = auth.uid()) >= 200 then
      return json_build_object('ok',false,'msg','Hai già 200 preferiti'); end if;
    if not exists (select 1 from public.profili_pubblici where user_id = p_user) then
      return json_build_object('ok',false,'msg','Superstite non trovato'); end if;
    insert into public.world_favs(user_id, fav) values (auth.uid(), p_user) on conflict do nothing;
  else
    delete from public.world_favs where user_id = auth.uid() and fav = p_user;
  end if;
  return json_build_object('ok',true,'on',p_on);
end $$;

--
-- Name: world_favs_list(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_favs_list() RETURNS TABLE(user_id uuid, nick text, wlevel integer, comune text, ally text, seen_at timestamp with time zone)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select p.user_id, p.nick, public.w_lvl_of(p.user_id), case when p.visibile then p.comune end,
         public.w_ally_state(auth.uid(), p.user_id), p.seen_at
  from public.world_favs f join public.profili_pubblici p on p.user_id = f.fav
  where f.user_id = auth.uid()
  order by p.nick; $$;

--
-- Name: world_feed_list(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_feed_list(p_scope text) RETURNS TABLE(id bigint, kind text, actor uuid, actor_nick text, target uuid, target_nick text, comune text, info text, created_at timestamp with time zone)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_feed_nascondi(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_feed_nascondi(p_id bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_feed_pulisci(integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_feed_pulisci(p_giorni integer, p_tieni integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_find(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_find(p_q text) RETURNS TABLE(user_id uuid, nick text, wlevel integer, comune text, ally text)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select p.user_id, p.nick, public.w_lvl_of(p.user_id), case when p.visibile then p.comune end,
    case when public.w_are_allies(auth.uid(), p.user_id) then 'ok'
         when exists (select 1 from public.world_allies x where x.requester = auth.uid() and x.target = p.user_id and x.status = 'pending') then 'out'
         when exists (select 1 from public.world_allies x where x.requester = p.user_id and x.target = auth.uid() and x.status = 'pending') then 'in'
         else 'none' end
  from public.profili_pubblici p
  where auth.uid() is not null and p.user_id <> auth.uid() and char_length(btrim(coalesce(p_q,''))) >= 2 and p.nick ilike btrim(p_q) || '%'
  order by p.nick limit 12;
$$;

--
-- Name: world_fortezze(double precision, double precision, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_fortezze(p_minlat double precision, p_minlon double precision, p_maxlat double precision, p_maxlon double precision) RETURNS json
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid();
begin
  if me is null or p_maxlat - p_minlat > 0.05 or p_maxlon - p_minlon > 0.07 then return '[]'::json; end if;
  return (select coalesce(json_agg(x), '[]'::json) from (
    select c.bid, c.lat, c.lon,
      case when c.uid = me then 'mia' when public.w_are_allies(me, c.uid) then 'alleato' else 'altro' end as chi,
      coalesce((select json_object_agg(d.kind, case when c.uid = me or public.w_are_allies(me, c.uid) then d.level else 0 end)
                from public.world_defs d where d.building_id = c.bid and d.level > 0), '{}'::json) as defs,
      case when c.uid = me or public.w_are_allies(me, c.uid) then
        (select json_object_agg(d.kind, d.danno) from public.world_defs d where d.building_id = c.bid and d.level > 0 and d.danno > 0) end as danni,
      c.crollata
    from (
      select h.building_id as bid, h.lat, h.lon, h.user_id as uid, false as crollata
        from public.world_homes h where h.status = 'home' and h.lat between p_minlat and p_maxlat and h.lon between p_minlon and p_maxlon
      union all
      select b.building_id, b.lat, b.lon, b.owner, b.caduta_at is not null
        from public.world_buildings b where b.owner is not null and b.lat between p_minlat and p_maxlat and b.lon between p_minlon and p_maxlon
          and not exists (select 1 from public.world_homes h2 where h2.building_id = b.building_id and h2.status = 'home')
      limit 300) c) x);
end $$;

--
-- Name: world_foto_segnala(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_foto_segnala(p_path text, p_motivo text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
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
end $_$;

--
-- Name: world_gemme_converti(text, integer, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_gemme_converti(p_ris text, p_gemme integer, p_chiave text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); k jsonb := public.w_gem_cfg(); r int; n int; s int; got json;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_ris not in ('cibo','legno','carb','mattoni') then return json_build_object('ok', false, 'msg', 'Risorsa non valida'); end if;
  n := coalesce(p_gemme, 0);
  if n < 1 or n > (k->>'cambio_max')::int then return json_build_object('ok', false, 'msg', 'Da 1 a ' || (k->>'cambio_max') || ' 💎 per volta'); end if;
  r := n * (k->'cambio'->>p_ris)::int;
  s := public.w_gemme_add(me, -n, 'Cambio in ' || p_ris, p_ris, case when coalesce(p_chiave,'') <> '' then 'cmb:' || me || ':' || p_chiave end);
  if s = -1 then return json_build_object('ok', true, 'gia', true, 'msg', 'Cambio già fatto'); end if;
  if s is null then return json_build_object('ok', false, 'msg', 'Gemme insufficienti'); end if;
  if p_ris = 'mattoni' then perform public.w_pay(me, r, 'Cambio: 💎 ' || n);
  else update public.world_wallet set legno = legno + case when p_ris = 'legno' then r else 0 end, cibo = cibo + case when p_ris = 'cibo' then r else 0 end,
         carb = carb + case when p_ris = 'carb' then r else 0 end where user_id = me; end if;
  return json_build_object('ok', true, 'ricevi', r, 'ris', p_ris, 'gemme', s, 'msg', format('💎 −%s → %s +%s · ti restano 💎 %s', n,
    case p_ris when 'cibo' then '🥫' when 'legno' then '🪵' when 'carb' then '⛽' else '🧱' end, r, s));
end $$;

--
-- Name: world_gemme_info(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_gemme_info() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); k jsonb := public.w_gem_cfg(); g int; xp int;
begin
  if me is null then return json_build_object('ok', false); end if;
  perform public.w_wallet(me);
  select coalesce(s.xp, 0) into xp from public.world_superstite s where s.user_id = me; xp := coalesce(xp, 0); g := public.w_grado(xp);
  return json_build_object('ok', true, 'gemme', (select gemme from public.world_wallet where user_id = me), 'cfg', k - 'pagamenti_attivi',
    'pagamenti', (k->>'pagamenti_attivi')::boolean, 'admin', public.is_admin(), 'grado', g, 'xp', xp,
    'xp_prossimo', 50 * g * g, 'prossimo_livello', (k->>'livello_base')::int + (k->>'livello_per')::int * (g + 1),
    'traguardi', (select json_agg(json_build_object('id', t->>'id', 'liv', (t->>'liv')::int, 'gemme', (t->>'gemme')::int, 'nome', t->>'nome',
        'preso', exists (select 1 from public.world_gemme_mov m where m.chiave = 'trg:' || me || ':' || (t->>'id')))) from jsonb_array_elements(k->'traguardi') t),
    'movimenti', coalesce((select json_agg(json_build_object('delta', m.delta, 'saldo', m.saldo, 'motivo', m.motivo, 'test', m.test, 'at', m.created_at) order by m.id desc)
      from (select * from public.world_gemme_mov where user_id = me order by id desc limit 20) m), '[]'::json),
    'legacy', (select n from public.world_gemme_legacy where user_id = me));
end $$;

--
-- Name: world_gemme_legacy_segna(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_gemme_legacy_segna(p_n integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid();
begin
  if me is null or coalesce(p_n, 0) <= 0 then return json_build_object('ok', false); end if;
  insert into public.world_gemme_legacy(user_id, n) values (me, least(p_n, 100000)) on conflict (user_id) do nothing;
  return json_build_object('ok', true);
end $$;

--
-- Name: world_gemme_prova(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_gemme_prova(p_pacchetto text, p_chiave text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); p jsonb; s int;
begin
  if me is null or not public.is_admin() then return json_build_object('ok', false, 'msg', 'I pagamenti non sono ancora attivi'); end if;
  select x into p from jsonb_array_elements(public.w_gem_cfg()->'pacchetti') x where x->>'id' = p_pacchetto;
  if p is null then return json_build_object('ok', false, 'msg', 'Pacchetto?'); end if;
  s := public.w_gemme_add(me, (p->>'gemme')::int, 'PROVA acquisto ' || p_pacchetto, null, 'prova:' || me || ':' || coalesce(p_chiave, ''), true);
  if s = -1 then return json_build_object('ok', true, 'gia', true, 'msg', 'Già fatto'); end if;
  return json_build_object('ok', true, 'gemme', s, 'msg', format('🧪 PROVA: +💎 %s (solo test, nessun pagamento)', p->>'gemme'));
end $$;

--
-- Name: world_gift_claim(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_gift_claim(p_id bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare g public.world_gifts;
begin
  update public.world_gifts set claimed = true where id = p_id and to_u = auth.uid() and not claimed returning * into g;
  if g.id is null then return json_build_object('ok',false); end if;
  return json_build_object('ok',true,'kind',g.kind,'amount',g.amount);
end $$;

--
-- Name: world_gifts_in(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_gifts_in() RETURNS TABLE(id bigint, kind text, amount integer, nick text)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select g.id, g.kind, g.amount, public.w_nick(g.from_u) from public.world_gifts g
  where g.to_u = auth.uid() and not g.claimed and g.kind <> 'mattoni' order by g.created_at limit 50;
$$;

--
-- Name: world_gioco_sequenza(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_gioco_sequenza(p_id bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); sc public.world_scontri; gm int;
begin
  if me is null then return json_build_object('ok', false); end if;
  select * into sc from public.world_scontri where id = p_id and user_id = me;
  if sc.id is null or sc.stato <> 'lotta' then return json_build_object('ok', false); end if;
  if exists (select 1 from public.world_gemme_mov where chiave = 'gioco:qte:' || p_id) then return json_build_object('ok', true, 'gemme', 0, 'piastrine', 0); end if;
  gm := public.w_gioco_gemme(me, (public.w_gioco_cfg()->>'qte')::int, 'Gioco: Difenditi perfetto', 'scontro:' || p_id, 'gioco:qte:' || p_id);
  perform public.w_piastrine(me, 3);
  return json_build_object('ok', true, 'gemme', gm, 'piastrine', 3);
end $$;

--
-- Name: world_give(uuid, text, integer, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_give(p_to uuid, p_kind text, p_amount integer, p_loan boolean) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD');
  lim int; sent int; recv int;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  if p_amount is null or p_amount < 1 then return json_build_object('ok',false,'msg','Quantità non valida'); end if;
  if p_kind not in ('mattoni','monete','gemme','giri','biglietti','cibo','legno','metallo','batterie','medicine') then return json_build_object('ok',false,'msg','Cosa non valida'); end if;
  if p_loan and p_kind <> 'mattoni' then return json_build_object('ok',false,'msg','Si prestano solo i Mattoni'); end if;
  if not public.w_are_allies(me, p_to) then return json_build_object('ok',false,'msg','Potete scambiarvi cose solo da alleati: aiutatevi in un’orda o invitatevi'); end if;
  if (select created_at from auth.users where id = me) > now() - interval '3 days' then return json_build_object('ok',false,'msg','Account troppo nuovo: potrai regalare tra qualche giorno'); end if;
  lim := case p_kind when 'mattoni' then 300 when 'monete' then 300 when 'gemme' then 20 when 'giri' then 1 when 'biglietti' then 1 else 10 end;
  select coalesce(sum(amount),0) into sent from public.world_gifts where from_u = me and kind = p_kind and created_at > now() - interval '1 day';
  if sent + p_amount > lim then return json_build_object('ok',false,'msg','Limite di oggi: '||lim||' '||p_kind||' (ne hai già dati '||sent||')'); end if;
  select coalesce(sum(amount),0) into recv from public.world_gifts where to_u = p_to and kind = p_kind and created_at > now() - interval '1 day';
  if recv + p_amount > lim * 2 then return json_build_object('ok',false,'msg','Il tuo alleato ha già ricevuto il massimo di oggi'); end if;
  if p_kind = 'mattoni' then
    w := public.w_wallet(me);
    if w.mattoni < p_amount then return json_build_object('ok',false,'msg','Mattoni insufficienti'); end if;
    update public.world_wallet set mattoni = mattoni - p_amount where user_id = me;
    insert into public.world_log(user_id, delta, reason, seen) values (me, -p_amount, (case when p_loan then 'Prestito a @' else 'Regalo a @' end) || public.w_nick(p_to), true);
    perform public.w_wallet(p_to);
    update public.world_wallet set mattoni = mattoni + p_amount where user_id = p_to;
    insert into public.world_log(user_id, delta, reason) values (p_to, p_amount, (case when p_loan then 'Prestito da @' else 'Regalo da @' end) || public.w_nick(me) || (case when p_loan then ' (torna fra 3 giorni)' else '' end));
    insert into public.world_gifts(from_u, to_u, kind, amount, loan, due_at, left_due, claimed)
      values (me, p_to, p_kind, p_amount, p_loan, case when p_loan then now() + interval '3 days' end, case when p_loan then p_amount else 0 end, true);
  else
    insert into public.world_gifts(from_u, to_u, kind, amount) values (me, p_to, p_kind, p_amount);
  end if;
  return json_build_object('ok',true,'msg', case when p_loan then 'Prestito fatto: torna da solo fra 3 giorni' else 'Regalo inviato' end);
end $$;

--
-- Name: world_gruppi_miei(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_gruppi_miei() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce(json_agg(json_build_object('id', g.id, 'nome', g.nome,
           'membri', (select count(*) from public.world_gruppi_membri x where x.gruppo_id = g.id),
           'unread', (select count(*) from public.world_gruppi_msg u where u.gruppo_id = g.id and u.id > m.letto_fino and u.from_u <> auth.uid()),
           'last_body', (select case when l.cancellato then '🗑️ Messaggio eliminato' else public.w_nick(l.from_u) || ': ' || case when l.body = '' and l.foto is not null then '📷 Foto' else l.body end end
                         from public.world_gruppi_msg l where l.gruppo_id = g.id order by l.id desc limit 1),
           'last_at', coalesce((select max(l.created_at) from public.world_gruppi_msg l where l.gruppo_id = g.id), g.creato_at))
         order by coalesce((select max(l.created_at) from public.world_gruppi_msg l where l.gruppo_id = g.id), g.creato_at) desc), '[]'::json)
  from public.world_gruppi_membri m join public.world_gruppi g on g.id = m.gruppo_id where m.user_id = auth.uid(); $$;

--
-- Name: world_gruppo_aggiungi(bigint, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_gruppo_aggiungi(p_id bigint, p_uid uuid) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_gruppo_cancella(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_gruppo_cancella(p_mid bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare x public.world_gruppi_msg;
begin
  select * into x from public.world_gruppi_msg where id = p_mid and from_u = auth.uid() for update;
  if x.id is null then return json_build_object('ok', false, 'msg', 'Messaggio non trovato'); end if;
  if x.created_at < now() - make_interval(mins => (public.w_m2_cfg()->>'cancella_min')::int) then return json_build_object('ok', false, 'msg', 'Si può eliminare solo entro un’ora'); end if;
  update public.world_gruppi_msg set cancellato = true, body = '', foto = null where id = p_mid;
  return json_build_object('ok', true, 'msg', '🗑️ Messaggio eliminato per tutti');
end $$;

--
-- Name: world_gruppo_crea(text, uuid[]); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_gruppo_crea(p_nome text, p_membri uuid[]) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_gruppo_esci(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_gruppo_esci(p_id bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid();
begin
  delete from public.world_gruppi_membri where gruppo_id = p_id and user_id = me;
  if not found then return json_build_object('ok', false, 'msg', 'Non sei nel gruppo'); end if;
  if not exists (select 1 from public.world_gruppi_membri where gruppo_id = p_id) then delete from public.world_gruppi where id = p_id; end if;
  return json_build_object('ok', true, 'msg', '👋 Sei uscito dal gruppo');
end $$;

--
-- Name: world_gruppo_msgs(bigint, bigint, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_gruppo_msgs(p_id bigint, p_dopo bigint, p_prima bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_gruppo_rinomina(bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_gruppo_rinomina(p_id bigint, p_nome text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare nm text := btrim(coalesce(p_nome, ''));
begin
  if not public.w_m2_membro(p_id, auth.uid()) then return json_build_object('ok', false, 'msg', 'Non sei nel gruppo'); end if;
  if char_length(nm) < 1 or char_length(nm) > 40 or public.w_bad(nm) then return json_build_object('ok', false, 'msg', 'Nome non valido'); end if;
  update public.world_gruppi set nome = nm where id = p_id;
  return json_build_object('ok', true, 'msg', '✏️ Nome cambiato');
end $$;

--
-- Name: world_gruppo_scrivi(bigint, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_gruppo_scrivi(p_id bigint, p_body text, p_foto text, p_chiave text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_guardiano(text, text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_guardiano(p_target text, p_diff text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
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
end $_$;

--
-- Name: world_help_list(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_help_list() RETURNS TABLE(user_id uuid, nick text, wlevel integer, helpers integer, dist_km numeric, mine_helped boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with n as (select public.w_slot_id(public.w_next_slot(now())) as id), me as (select * from public.world_homes where user_id = auth.uid())
  select r.user_id, public.w_nick(r.user_id), public.w_lvl_of(r.user_id),
    (select count(*) from public.world_help_given g where g.target = r.user_id and g.slot_id = n.id)::int,
    (select round(public.w_km(me.lat,me.lon,h.lat,h.lon)::numeric,0) from me, public.world_homes h where h.user_id = r.user_id),
    exists (select 1 from public.world_help_given g where g.helper = auth.uid() and g.target = r.user_id and g.slot_id = n.id)
  from public.world_help r, n where r.slot_id = n.id and r.user_id <> coalesce(auth.uid(),'00000000-0000-0000-0000-000000000000'::uuid)
  order by r.created_at desc limit 30;
$$;

--
-- Name: world_home_vis(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_home_vis(p_vis text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); v text;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  if p_vis in ('tutti','alleati') then update public.world_homes set vis = p_vis where user_id = me; end if;
  select vis into v from public.world_homes where user_id = me;
  return json_build_object('ok', v is not null, 'vis', v);
end $$;

--
-- Name: world_house_answer(uuid, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_house_answer(p_from uuid, p_yes boolean) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); host public.world_homes;
begin
  if me is null or not exists (select 1 from public.world_house_req where from_u = p_from and to_u = me) then return json_build_object('ok',false,'msg','Richiesta non trovata'); end if;
  delete from public.world_house_req where from_u = p_from and to_u = me;
  if not p_yes then return json_build_object('ok',true,'msg','Richiesta rifiutata'); end if;
  select * into host from public.world_homes where user_id = p_from;
  if host.user_id is null then return json_build_object('ok',false,'msg','Casa non trovata'); end if;
  update public.world_homes set building_id = host.building_id, lat = host.lat, lon = host.lon, kind = host.kind, unit = host.unit, kind_set = true,
    status = case when host.status = 'home' then 'home' else status end, confirmed_at = case when host.status = 'home' then now() else confirmed_at end
    where user_id = me;
  perform public.w_feed_add('house_ok', me, p_from, null, null, null);
  return json_build_object('ok',true,'msg','Ora vivete nella stessa casa: fortificazioni e livello in comune');
end $$;

--
-- Name: world_house_info(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_house_info() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with m as (select * from public.world_homes where user_id = auth.uid()), k as (select public.w_condo_key(auth.uid()) as ck)
  select json_build_object(
    'kind', m.kind, 'unit', m.unit, 'kind_set', m.kind_set, 'building_id', m.building_id, 'status', m.status,
    'me_prep', coalesce((select (w.caps->>('prep:'||public.w_slot_id(public.w_next_slot(now()))))::int from public.world_wallet w where w.user_id = m.user_id),0) = 1,
    'members', (select coalesce(json_agg(json_build_object('user_id', o.user_id, 'nick', public.w_nick(o.user_id), 'prep', coalesce((select (w.caps->>('prep:'||public.w_slot_id(public.w_next_slot(now()))))::int from public.world_wallet w where w.user_id = o.user_id),0) = 1)), '[]'::json)
                from public.world_homes o where o.user_id <> m.user_id and o.building_id = m.building_id),
    'neighbors', (select coalesce(json_agg(json_build_object('user_id', o.user_id, 'nick', public.w_nick(o.user_id), 'status', o.status, 'kind', o.kind, 'unit', o.unit, 'prep', coalesce((select (w.caps->>('prep:'||public.w_slot_id(public.w_next_slot(now()))))::int from public.world_wallet w where w.user_id = o.user_id),0) = 1,
                    'seen_at', (select seen_at from public.profili_pubblici where user_id = o.user_id), 'ally', public.w_are_allies(m.user_id, o.user_id),
                    'asked', exists (select 1 from public.world_house_req r where r.from_u = m.user_id and r.to_u = o.user_id))), '[]'::json)
                from public.world_homes o where o.user_id <> m.user_id and o.building_id <> m.building_id and o.status in ('home','pending')
                  and (split_part(o.building_id,'#',1) = split_part(m.building_id,'#',1) or public.w_km(o.lat,o.lon,m.lat,m.lon) < 0.025)),
    'requests', (select coalesce(json_agg(json_build_object('user_id', r.from_u, 'nick', public.w_nick(r.from_u))), '[]'::json) from public.world_house_req r where r.to_u = m.user_id),
    'condo', case when k.ck is null then null else json_build_object('bonus', public.w_condo_bonus(auth.uid()),
      'defs', (select coalesce(json_agg(json_build_object('kind', x.kind, 'level', coalesce(c.level,0), 'pot', coalesce(c.pot,0),
                 'next', case when coalesce(c.level,0) >= 3 then null else 240 * (coalesce(c.level,0) + 1) end,
                 'top', (select coalesce(json_agg(t), '[]'::json) from (select public.w_nick(g.user_id) as nick, sum(g.amount)::int as tot from public.world_condo_gifts g
                          where g.ckey = k.ck and g.kind = x.kind group by g.user_id order by 2 desc limit 3) t))), '[]'::json)
               from (values ('portone'),('cancello'),('telecamere')) x(kind) left join public.world_condo c on c.ckey = k.ck and c.kind = x.kind)) end)
  from m, k;
$$;

--
-- Name: world_house_invite(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_house_invite(p_to uuid) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid();
begin
  if me is null or p_to is null or p_to = me then return json_build_object('ok',false,'msg','Non valido'); end if;
  if not public.w_coinq(me, p_to) then return json_build_object('ok',false,'msg','Potete vivere insieme solo se abitate nello stesso edificio'); end if;
  insert into public.world_house_req(from_u, to_u) values (me, p_to) on conflict do nothing;
  perform public.w_feed_add('house_req', me, p_to, null, null, null);
  return json_build_object('ok',true,'msg','Richiesta inviata: quando accetta, condividete la stessa casa');
end $$;

--
-- Name: world_house_leave(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_house_leave() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); h public.world_homes; nid text;
begin
  select * into h from public.world_homes where user_id = me;
  if h.user_id is null then return json_build_object('ok',false,'msg','Nessuna casa'); end if;
  nid := split_part(h.building_id,'#',1) || '#p' || left(replace(me::text,'-',''),6);
  insert into public.world_buildings(building_id, lat, lon) values (nid, h.lat, h.lon) on conflict (building_id) do nothing;
  update public.world_homes set building_id = nid where user_id = me;
  return json_build_object('ok',true,'msg','Ora hai una casa tutta tua nello stesso edificio');
end $$;

--
-- Name: world_house_log(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_house_log(p_bid text) RETURNS TABLE(reason text, delta integer, created_at timestamp with time zone)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select l.reason, l.delta, l.created_at from public.world_log l
  where l.user_id = auth.uid() and l.ref = p_bid order by l.created_at desc limit 30;
$$;

--
-- Name: world_incontro_fuggi(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_incontro_fuggi(p_id bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_integrita(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_integrita(p_bid text) RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select coalesce((select json_build_object('ok', true, 'integrita', integrita, 'crollata', caduta_at is not null) from public.world_buildings where building_id = p_bid and owner is not null),
    json_build_object('ok', false)); $$;

--
-- Name: world_inviter(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_inviter(p_code text) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select nick from public.profili_pubblici where left(user_id::text, 8) = lower(left(coalesce(p_code,''), 8)) and nick is not null limit 1;
$$;

--
-- Name: world_loans(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_loans() RETURNS TABLE(dir text, nick text, amount integer, left_due integer, due_at timestamp with time zone)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select 'dato', public.w_nick(to_u), amount, left_due, due_at from public.world_gifts where from_u = auth.uid() and loan and left_due > 0
  union all
  select 'ricevuto', public.w_nick(from_u), amount, left_due, due_at from public.world_gifts where to_u = auth.uid() and loan and left_due > 0;
$$;

--
-- Name: world_m2_cfg(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_m2_cfg() RETURNS json
    LANGUAGE sql STABLE
    AS $$ select public.w_m2_cfg()::json; $$;

--
-- Name: world_mezzi_info(numeric); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_mezzi_info(p_km numeric) RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select json_build_object('ok', auth.uid() is not null, 'km', round(coalesce(p_km, 0), 1),
    'scelto', (select caps->>'mezzo_scelto' from public.world_wallet where user_id = auth.uid()),
    'usato', public.w_mz_eff(auth.uid(), p_km), 'carb', coalesce((select carb from public.world_wallet where user_id = auth.uid()), 0),
    'mezzi', (select json_agg(json_build_object('mz', z, 'nome', public.w_mz_nome(z), 'kmh', (public.w_pvp_cfg()->'velocita'->>z)::int,
        'min', public.w_viaggio_mz(p_km, z), 'carb', public.w_mz_carb(z, p_km), 'forza', public.w_mz_atk(z), 'energia', public.w_mz_en(z, 1), 'cap', public.w_mz_cap(z)) order by public.w_mz_rank(z))
      from unnest(array['piedi','bici','moto','auto','fuori','furgone']) z where public.w_mz_rank(z) <= public.w_mz_rank(public.w_mezzo(auth.uid())))); $$;

--
-- Name: world_mezzo(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_mezzo() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select json_build_object('mezzo', public.w_mezzo(auth.uid()),
    'vero', coalesce((select caps->>'mezzo_vero' from public.world_wallet where user_id = auth.uid()), 'piedi'),
    'comprato', (select caps->>'mezzo_comprato' from public.world_wallet where user_id = auth.uid()),
    'range_km', public.w_mz_range(public.w_mezzo(auth.uid())), 'speed', public.w_mz_speed(public.w_mezzo(auth.uid())),
    'help_pts', public.w_mz_help(public.w_mezzo(auth.uid())) + public.w_dot(auth.uid()), 'dotazioni', public.w_dot(auth.uid()),
    'atk_mult', public.w_mz_atk(public.w_mezzo(auth.uid())),
    'prezzi', json_build_object('bici', 100, 'moto', 300, 'auto', 600, 'fuori', 1200, 'furgone', 1800));
$$;

--
-- Name: world_mezzo_scegli(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_mezzo_scegli(p_mz text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid();
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_wallet(me);
  if coalesce(p_mz, '') in ('', 'migliore') then
    update public.world_wallet set caps = caps - 'mezzo_scelto' where user_id = me;
    return json_build_object('ok', true, 'msg', '🚗 Userai sempre il mezzo più veloce che hai');
  end if;
  if p_mz not in ('piedi','bici','moto','auto','fuori','furgone') or public.w_mz_rank(p_mz) > public.w_mz_rank(public.w_mezzo(me)) then
    return json_build_object('ok', false, 'msg', 'Questo mezzo non ce l’hai: lo trovi in Bottega'); end if;
  update public.world_wallet set caps = jsonb_set(caps, '{mezzo_scelto}', to_jsonb(p_mz)) where user_id = me;
  return json_build_object('ok', true, 'msg', '🚗 Viaggerai ' || public.w_mz_nome(p_mz));
end $$;

--
-- Name: world_mine(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_mine() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_mine2(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_mine2() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if auth.uid() is null then return null; end if;
  perform public.w_settle_loans(auth.uid());
  return public.world_mine();
end $$;

--
-- Name: world_missioni(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_missioni() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); k jsonb := public.w_gem_cfg(); L jsonb := '[]'::jsonb;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_cantieri_tick(); perform public.w_sup_lavori_tick(); perform public.w_scontri_tick(); perform public.w_attacchi_tick();
  -- 🔨 cantieri delle case
  L := L || coalesce((select jsonb_agg(jsonb_build_object('tipo','cantiere','id',c.id,'ic',case c.tipo when 'potenzia' then '🏗️' when 'restaura' then '🔧' else '🔨' end,
      'titolo', case c.tipo when 'potenzia' then 'Potenziamento ' || coalesce(c.def_kind,'') || ' → ' || coalesce(c.def_level::text,'') when 'restaura' then 'Restauro ' || coalesce(c.def_kind,'') else 'Riparazione' end,
      'meta', case when c.home then '❤️ Casa tua' else '🔑 Casa comprata' end, 'inizio', c.inizio, 'fine', c.fine,
      'secondi', greatest(0, extract(epoch from c.fine - now()))::int, 'gemme', public.w_gem_costo(c.fine, now()), 'bid', c.bid))
    from public.world_cantieri c where c.user_id = me and c.stato = 'lavori'), '[]'::jsonb);
  -- 🧑 sviluppi del superstite
  L := L || coalesce((select jsonb_agg(jsonb_build_object('tipo','sup','id',l.id,'ic','⬆️',
      'titolo', case l.tipo when 'stat' then 'Sviluppo ' || l.chiave when 'abil' then 'Abilità ' || l.chiave else 'Attrezzo ' || l.chiave end || ' · grado ' || l.grado,
      'meta', '🧑 Il tuo superstite', 'inizio', l.inizio, 'fine', l.fine, 'secondi', greatest(0, extract(epoch from l.fine - now()))::int, 'gemme', public.w_gem_costo(l.fine, now())))
    from public.world_sup_lavori l where l.user_id = me and l.stato = 'lavori'), '[]'::jsonb);
  -- 🎒 spedizioni (tornate = da raccogliere)
  L := L || coalesce((select jsonb_agg(jsonb_build_object('tipo','spedizione','id',p.id,'ic','🎒','titolo','Spedizione', 'meta', coalesce(p.calc->>'chi', '') || case when p.calc ? 'chi' then ' → ' else '' end || coalesce(p.nome,'') || ' · ' || p.km || ' km' || case when p.casa_nome is not null then ' · da ' || lower(p.casa_nome) else '' end,
    'chi', p.calc->>'chi', 'casa', p.casa, 'casa_nome', p.casa_nome, 'unita', p.unita, 'lat', p.lat, 'lon', p.lon,
      'inizio', p.start_at, 'fine', p.end_at, 'secondi', greatest(0, extract(epoch from p.end_at - now()))::int, 'pronto', p.end_at <= now(),
      'gemme', case when p.end_at > now() then public.w_gem_costo(p.end_at, now()) end))
    from public.world_spedizioni p where p.user_id = me and p.stato = 'via'), '[]'::jsonb);
  -- 🧟 superstite verso lo zombie (arrivato = pronto per l'arena)
  L := L || coalesce((select jsonb_agg(jsonb_build_object('tipo','scontro','id',s.id,'ic',t.ic,'titolo','Verso ' || t.nome || ' · Lv ' || s.livello,
      'meta', '🎒 Superstite · ' || coalesce(s.km::text,'') || ' km', 'lat', s.zlat, 'lon', s.zlon, 'zid', s.zid, 'tipo_z', s.tipo, 'inizio', s.creato, 'fine', s.arrivo, 'scade', s.scade,
      'secondi', greatest(0, extract(epoch from s.arrivo - now()))::int, 'pronto', s.stato = 'pronto',
      'gemme', case when s.stato = 'viaggio' then public.w_gem_costo(s.arrivo, now()) end))
    from public.world_scontri s join public.w_zm_tipi() t on t.k = s.tipo where s.user_id = me and s.modo = 'superstite' and s.stato in ('viaggio','pronto')), '[]'::jsonb);
  -- ⚔️ i tuoi attacchi in viaggio (mai prima di 5 minuti dall'arrivo)
  L := L || coalesce((select jsonb_agg(jsonb_build_object('tipo','attacco','id',a.id,'ic','⚔️','titolo','Attacco a @' || coalesce(pp.nick,'?'),
      'meta', coalesce(a.km::text,'') || ' km', 'inizio', a.partenza, 'fine', a.impatto, 'secondi', greatest(0, extract(epoch from a.impatto - now()))::int,
      'gemme', case when a.impatto > now() + make_interval(mins => (k->>'attacco_min_rimasti')::int)
        then public.w_gem_costo(a.impatto, now() + make_interval(mins => (k->>'attacco_min_rimasti')::int)) end))
    from public.world_attacchi a left join public.profili_pubblici pp on pp.user_id = a.vittima where a.attaccante = me and a.stato = 'viaggio'), '[]'::jsonb);
  -- 🛡️ i tuoi rinforzi in viaggio
  L := L || coalesce((select jsonb_agg(jsonb_build_object('tipo','rinforzo','id',r.id,'ic','🛡️','titolo','Rinforzi per @' || coalesce(pp.nick,'?'),
      'meta', coalesce(r.km::text,'') || ' km', 'inizio', r.partenza, 'fine', r.arrivo, 'secondi', greatest(0, extract(epoch from r.arrivo - now()))::int,
      'gemme', public.w_gem_costo(r.arrivo, now())))
    from public.world_attacchi_rinforzi r join public.world_attacchi a on a.id = r.attacco_id left join public.profili_pubblici pp on pp.user_id = a.vittima
    where r.helper = me and r.arrivo > now() and a.stato = 'viaggio'), '[]'::jsonb);
  -- 🚨 attacchi in arrivo a te (solo da guardare: si risponde con Prepara e rinforzi)
  L := L || coalesce((select jsonb_agg(jsonb_build_object('tipo','arrivo','id',a.id,'ic','🚨','titolo','Attacco in arrivo da @' || coalesce(pp.nick,'?'),
      'meta', case when a.casa_vera then '❤️ Casa tua' else '🔑 Casa comprata' end, 'inizio', a.partenza, 'fine', a.impatto,
      'secondi', greatest(0, extract(epoch from a.impatto - now()))::int))
    from public.world_attacchi a left join public.profili_pubblici pp on pp.user_id = a.attaccante where a.vittima = me and a.stato = 'viaggio'), '[]'::jsonb);
  return json_build_object('ok', true, 'cfg', json_build_object('min_per_gemma', k->'min_per_gemma', 'subito_min', k->'subito_min'),
    'missioni', (select coalesce(jsonb_agg(x order by (x->>'pronto')::boolean desc nulls last, (x->>'fine')::timestamptz), '[]'::jsonb) from jsonb_array_elements(L) x));
end $$;

--
-- Name: world_my_defense(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_my_defense() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with me as (select auth.uid() as u), n as (select public.w_slot_id(public.w_next_slot(now())) as id),
  pr as (select w.user_id, coalesce((w.caps->>('prep:'||n.id))::int,0) = 1 as ok from public.world_wallet w, n),
  c as (select
      (case when coalesce((select ok from pr, me where pr.user_id = me.u), false) then 15 else 0 end) as prep,
      least(5, coalesce((select (caps->>'rs')::int from public.world_wallet, me where user_id = me.u),0)) as rs,
      (select count(*) from public.world_help_given, n, me where target = me.u and slot_id = n.id)::int as helps,
      (select coalesce(sum(pts),0) from public.world_help_given, n, me where target = me.u and slot_id = n.id)::int as helpv,
      (select count(*) from public.world_shields, n, me where target = me.u and slot_id = n.id)::int as sh,
      (select count(*) from me, public.w_allies_of(me.u) a(u) join pr on pr.user_id = a.u where pr.ok)::int as ap,
      (select count(*) from me, public.w_allies_of(me.u) a(u) join pr on pr.user_id = a.u where pr.ok and public.w_coinq(me.u, a.u))::int as cq,
      (select count(*) from public.world_attack_given, n, me where target = me.u and slot_id = n.id)::int as atk,
      (select coalesce(sum(pts),0) from public.world_attack_given, n, me where target = me.u and slot_id = n.id)::int as atkv,
      (select count(*) from public.world_curses, n, me where target = me.u and slot_id = n.id and kind = 'nebbia')::int as fog,
      (select count(*) from public.world_curses, n, me where target = me.u and slot_id = n.id and kind = 'sabotaggio')::int as sab,
      public.w_lvl_of(auth.uid()) as wl),
  b as (select c.*, least(35, least(30, atkv) + least(10, 5*fog) + (case when sab > 0 and prep > 0 then 15 else 0 end)) as malus,
      30 + 2 * least(greatest(wl,1),30) as amin, public.w_condo_bonus(auth.uid()) as cb from c),
  hs as (
    select h.building_id as bid, true as home, coalesce((select bb.level from public.world_buildings bb where bb.building_id = h.building_id),1) as lvl from public.world_homes h, me where h.user_id = me.u
    union all select bb.building_id, false, bb.level from public.world_buildings bb, me where bb.owner = me.u)
  select json_build_object(
    'prep', b.prep, 'realshield', b.rs, 'realshield_pts', 2*b.rs, 'helps', b.helps, 'helps_pts', least(24,b.helpv),
    'shields', b.sh, 'shields_pts', least(10,5*b.sh), 'squad', b.ap, 'squad_pts', case when b.ap >= 3 then 5 else 0 end,
    'coinq', b.cq, 'coinq_pts', least(9,3*b.cq), 'attacks', b.atk, 'attacks_pts', least(30, b.atkv), 'fog', b.fog, 'sab', b.sab, 'malus', b.malus,
    'bonus', b.prep + 2*b.rs + least(24,b.helpv) + least(10,5*b.sh) + (case when b.ap >= 3 then 5 else 0 end) + least(9,3*b.cq) - b.malus,
    'attack_min', b.amin, 'attack_max', b.amin + 49, 'condo', b.cb, 'wlevel', b.wl,
    'houses', coalesce((select json_agg(json_build_object('bid', hs.bid, 'home', hs.home, 'level', hs.lvl, 'pres', public.w_pres_bonus(hs.bid, (select id from n)), 'extra', public.w_casa_extra(hs.bid, (select id from n)),
        'total', 45 + 12*greatest(hs.lvl,1) + (case when hs.home then 5 + b.cb else 0 end) + public.w_pres_bonus(hs.bid, (select id from n)) + public.w_casa_extra(hs.bid, (select id from n)) + b.prep + 2*b.rs + least(24,b.helpv) + least(10,5*b.sh) + (case when b.ap >= 3 then 5 else 0 end) + least(9,3*b.cq) - b.malus)) from hs), '[]'::json))
  from b;
$$;

--
-- Name: world_my_effects(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_my_effects() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with n as (select public.w_slot_id(public.w_next_slot(now())) as id),
  e as (
    select c.target as u, c.kind as k from public.world_curses c, n where c.attacker = auth.uid() and c.slot_id = n.id
    union all select a.target, 'orda' from public.world_attack_given a, n where a.attacker = auth.uid() and a.slot_id = n.id
    union all select s.target, 'scudo' from public.world_shields s, n where s.giver = auth.uid() and s.slot_id = n.id
    union all select h.target, 'rinforzi' from public.world_help_given h, n where h.helper = auth.uid() and h.slot_id = n.id),
  hs as (select user_id as u, lat, lon from public.world_homes union all select owner, lat, lon from public.world_buildings where owner is not null)
  select coalesce(json_agg(json_build_object('user_id', e.u, 'nick', public.w_nick(e.u), 'kind', e.k,
    'lat', case when public.w_home_known(auth.uid(), e.u) then hs.lat else round(hs.lat::numeric * 500) / 500 end,
    'lon', case when public.w_home_known(auth.uid(), e.u) then hs.lon else round(hs.lon::numeric * 350) / 350 end)), '[]'::json)
  from e join hs on hs.u = e.u;
$$;

--
-- Name: world_near_survivors(double precision, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_near_survivors(p_lat double precision, p_lon double precision, p_km double precision DEFAULT 20) RETURNS TABLE(user_id uuid, nick text, wlevel integer, comune text, km numeric, ally text, fav boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with mie as (select lat, lon from public.world_homes where user_id = auth.uid()
               union all select lat, lon from public.world_buildings where owner = auth.uid()),
       ok as (select 1 from mie where public.w_km(mie.lat, mie.lon, p_lat, p_lon) <= 0.5 limit 1),
       r as (select least(20, greatest(1, coalesce(p_km, 20))) as km)
  select p.user_id, p.nick, public.w_lvl_of(p.user_id), p.comune,
         round(public.w_km(p_lat, p_lon, p.lat_r, p.lon_r)::numeric, 1),
         public.w_ally_state(auth.uid(), p.user_id),
         exists (select 1 from public.world_favs f where f.user_id = auth.uid() and f.fav = p.user_id)
  from public.profili_pubblici p, r
  where auth.uid() is not null and exists (select 1 from ok)
    and p.user_id <> auth.uid() and p.visibile and p.lat_r is not null and p.lon_r is not null
    and abs(p.lat_r - p_lat) < 0.2 and abs(p.lon_r - p_lon) < 0.3
    and public.w_km(p_lat, p_lon, p.lat_r, p.lon_r) <= r.km
    and not exists (select 1 from public.world_blocks b where (b.user_id = auth.uid() and b.blocked = p.user_id) or (b.user_id = p.user_id and b.blocked = auth.uid()))
  order by 5, p.nick
  limit 80; $$;

--
-- Name: world_orde_mie(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_orde_mie() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid();
begin
  if me is null then return json_build_object('ok', false); end if;
  perform public.w_orde_tick();
  return json_build_object('ok', true, 'orde', coalesce((select json_agg(json_build_object('slot', o.slot_id, 'quando', public.w_slot_t(o.slot_id), 'esito', o.esito,
      'scudo', o.scudo, 'loot', o.loot, 'case', o.case_cadute) order by o.created_at desc)
    from (select * from public.world_orde_esiti where user_id = me order by created_at desc limit 6) o), '[]'::json));
end $$;

--
-- Name: world_partenza_set(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_partenza_set(p_bid text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid();
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_wallet(me);
  if coalesce(p_bid, '') = '' then
    update public.world_wallet set caps = caps - 'partenza' where user_id = me;
    return json_build_object('ok', true, 'msg', '🏠 Partirai dalla casa più vicina');
  end if;
  if not exists (select 1 from public.world_homes where user_id = me and building_id = p_bid)
     and not exists (select 1 from public.world_buildings where owner = me and building_id = p_bid) then
    return json_build_object('ok', false, 'msg', 'Non è una tua casa'); end if;
  update public.world_wallet set caps = jsonb_set(caps, '{partenza}', jsonb_build_object('bid', p_bid, 'at', now())) where user_id = me;
  return json_build_object('ok', true, 'msg', '🏠 Parti da questa casa');
end $$;

--
-- Name: world_pista_info(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_pista_info() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); r public.world_pista; c jsonb := public.w_gioco_cfg();
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into r from public.world_pista where user_id = me and sett = public.w_settimana();
  return json_build_object('ok', true, 'sett', public.w_settimana(), 'piastrine', coalesce(r.piastrine, 0), 'presi', coalesce(r.presi, 0),
    'tappe', c->'tappe', 'gemme_oggi', public.w_gioco_oggi(me), 'gemme_max', (c->>'max_giorno')::int,
    'fine', (date_trunc('week', now() at time zone 'Europe/Rome') + interval '7 days') at time zone 'Europe/Rome');
end $$;

--
-- Name: world_pista_riscatta(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_pista_riscatta() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); r public.world_pista; c jsonb := public.w_gioco_cfg(); t jsonb; i int; n int := 0;
  gm int := 0; ci int := 0; le int := 0; ca int := 0; en int := 0; mt int := 0;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into r from public.world_pista where user_id = me and sett = public.w_settimana() for update;
  if r.user_id is null then return json_build_object('ok', false, 'msg', 'Gioca nel 🎮 Gioco per guadagnare piastrine'); end if;
  for i in r.presi .. jsonb_array_length(c->'tappe') - 1 loop
    t := c->'tappe'->i;
    exit when r.piastrine < (t->>'p')::int;
    n := n + 1;
    ci := ci + coalesce((t->>'cibo')::int, 0); le := le + coalesce((t->>'legno')::int, 0); ca := ca + coalesce((t->>'carb')::int, 0);
    en := en + coalesce((t->>'energia')::int, 0); mt := mt + coalesce((t->>'mattoni')::int, 0);
    if coalesce((t->>'gemme')::int, 0) > 0 then
      if public.w_gemme_add(me, (t->>'gemme')::int, 'Pista della settimana', r.sett, 'pista:' || me || ':' || r.sett || ':' || i) is not null then gm := gm + (t->>'gemme')::int; end if;
    end if;
  end loop;
  if n = 0 then return json_build_object('ok', false, 'msg', 'Nessuna tappa nuova: continua a giocare'); end if;
  update public.world_pista set presi = presi + n where user_id = me and sett = r.sett;
  if ci + le + ca > 0 then perform public.w_res(me, le, ci, ca); end if;
  if mt > 0 then perform public.w_pay(me, mt, 'Pista della settimana', 'pista:' || r.sett || ':' || r.presi); end if;
  if en > 0 then perform public.w_sup(me); update public.world_superstite set energia = energia + en where user_id = me; end if;
  return json_build_object('ok', true, 'tappe', n, 'gemme', gm, 'cibo', ci, 'legno', le, 'carb', ca, 'energia', en, 'mattoni', mt);
end $$;

--
-- Name: world_player(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_player(p_user uuid) RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with n as (select public.w_slot_id(public.w_next_slot(now())) as id),
  d as (select public.w_dist_km(auth.uid(), p_user) as km),
  m as (select public.w_mz_eff(auth.uid(), coalesce((select km from d), 0)) as mz, public.w_mezzo(auth.uid()) as mzp)
  select json_build_object(
    'user_id', p_user, 'nick', public.w_nick(p_user), 'wlevel', public.w_lvl_of(p_user),
    'comune', (select case when p.visibile then p.comune end from public.profili_pubblici p where p.user_id = p_user),
    'houses', (select count(*) from public.world_buildings b where b.owner = p_user),
    'home', exists (select 1 from public.world_homes h where h.user_id = p_user),
    'me', p_user = auth.uid(),
    'ally', case when public.w_are_allies(auth.uid(), p_user) then 'ok'
                 when exists (select 1 from public.world_allies x where x.requester = auth.uid() and x.target = p_user and x.status = 'pending') then 'out'
                 when exists (select 1 from public.world_allies x where x.requester = p_user and x.target = auth.uid() and x.status = 'pending') then 'in'
                 else 'none' end,
    'asked', exists (select 1 from public.world_help w, n where w.user_id = p_user and w.slot_id = n.id),
    'helped', exists (select 1 from public.world_help_given g, n where g.helper = auth.uid() and g.target = p_user and g.slot_id >= n.id),
    'attacked', exists (select 1 from public.world_attack_given a, n where a.attacker = auth.uid() and a.target = p_user and a.slot_id >= n.id),
    'dist_km', round((select km from d)::numeric, 1),
    'mezzo', (select mz from m), 'mezzo_pieno', (select mzp from m), 'range_km', public.w_mz_range((select mz from m)),
    'carb_cost', public.w_mz_carb((select mz from m), (select km from d)), 'carb_pieno', public.w_mz_carb((select mzp from m), (select km from d)),
    'carb', (select carb from public.world_wallet where user_id = auth.uid()),
    'eta_min', ceil((select km from d) / public.w_mz_speed((select mz from m)) * 60),
    'help_pts', public.w_mz_help((select mz from m)) + public.w_dot(auth.uid()),
    'atk_pts', greatest(3, round((6 + 0.5 * public.w_lvl_of(auth.uid())) * public.w_mz_atk((select mz from m))
         * (1 - least(0.6, 0.1 * coalesce((select public.w_fort(h.building_id) from public.world_homes h where h.user_id = p_user limit 1), 0)))))::int,
    'protected', public.w_lvl_of(p_user) < public.w_lvl_of(auth.uid()) - 3,
    'scudo', public.w_shielded(p_user),
    'custodita', public.w_custodita(p_user),
    'saccheggiabile', p_user <> auth.uid() and exists (select 1 from public.world_homes h where h.user_id = p_user and h.status = 'home') and not public.w_custodita(p_user)
      and not public.w_are_allies(auth.uid(), p_user) and not public.w_shielded(p_user))
  from n;
$$;

--
-- Name: world_player_extra(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_player_extra(p_user uuid) RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select case when auth.uid() is null then json_build_object('ok', false) else json_build_object('ok', true,
    'livello', public.w_lvl_of(p_user),
    'grado', coalesce((select public.w_grado(s.xp) from public.world_superstite s where s.user_id = p_user), 1),
    'combattente', coalesce((select public.w_ab(s.abil, 'combattente') from public.world_superstite s where s.user_id = p_user), 0),
    'casa_vera', exists (select 1 from public.world_homes h where h.user_id = p_user),
    'case', (select count(*) from public.world_buildings b where b.owner = p_user),
    'crollate', (select count(*) from public.world_buildings b where b.owner = p_user and b.caduta_at is not null),
    'alleanze', coalesce((select json_agg(json_build_object('nome', a.nome, 'emblema', a.emblema, 'membri', (select count(*) from public.world_alleanze_membri x where x.alleanza_id = a.id)) order by m.dal)
                 from public.world_alleanze_membri m join public.world_alleanze a on a.id = m.alleanza_id where m.user_id = p_user), '[]'::json),
    'scorte', (select json_build_object('legno', round(w.legno, -1), 'cibo', round(w.cibo, -1), 'carb', round(w.carb, -1), 'mattoni', round(w.mattoni, -1))
                 from public.world_wallet w where w.user_id = p_user),
    'vinti', (select count(*) from public.world_attacchi a where a.stato = 'risolto' and (a.esito->>'esito')::int > 0
                and (a.attaccante = p_user or p_user = any(coalesce(a.squadra, '{}')))),
    'subiti', (select count(*) from public.world_attacchi a where a.stato = 'risolto' and a.vittima = p_user and (a.esito->>'esito')::int > 0),
    'respinti', (select count(*) from public.world_attacchi a where a.stato = 'risolto' and a.vittima = p_user and (a.esito->>'esito')::int = 0)) end; $$;

--
-- Name: world_posizione_cancella(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_posizione_cancella() RETURNS json
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with d as (delete from public.world_posizioni where user_id = auth.uid() returning 1)
  select json_build_object('ok', true, 'tolta', (select count(*) from d)); $$;

--
-- Name: world_posizione_set(double precision, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_posizione_set(p_lat double precision, p_lon double precision, p_acc double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_posto_visita(text, text, double precision, double precision, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_posto_visita(p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_mylat double precision, p_mylon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); spid uuid; d numeric; ch text; s public.world_superstite; g int; b int; l int := 0; f int := 0; k int := 0; e int := 0;
  xp int; got json; oggi int; g0 int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_kind not in ('cibo','legno','carb','farmaco','misto','sponsor') then return json_build_object('ok', false, 'msg', 'Posto sconosciuto'); end if;
  if p_lat is null or p_mylat is null then return json_build_object('ok', false, 'msg', 'Serve la posizione: permetti il GPS'); end if;
  d := public.w_km(p_mylat, p_mylon, p_lat, p_lon);
  if d > 0.05 then return json_build_object('ok', false, 'msg', format('Avvicinati: sei a %s m (serve meno di 50 m)', round(d * 1000))); end if;
  if p_kind = 'sponsor' then
    select sp.id into spid from public.sponsors sp where sp.active and sp.lat is not null
      and public.w_km(p_lat, p_lon, sp.lat, sp.lon) < 0.06 order by public.w_km(p_lat, p_lon, sp.lat, sp.lon) limit 1;
    if spid is null then return json_build_object('ok', false, 'msg', 'Questa attività non è più sponsor'); end if;
  end if;
  ch := round(p_lat * 2500)::text || ':' || round(p_lon * 2000)::text;
  if exists (select 1 from public.world_posti_visite where user_id = me and chiave = ch and at > now() - interval '12 hours') then
    return json_build_object('ok', false, 'msg', 'Ci sei già passato: il posto si riempie di nuovo fra 12 ore');
  end if;
  select count(*) into oggi from public.world_posti_visite where user_id = me
    and (at at time zone 'Europe/Rome')::date = (now() at time zone 'Europe/Rome')::date;
  if oggi >= 12 then return json_build_object('ok', false, 'msg', 'Oggi hai già visitato 12 posti: torna domani'); end if;
  insert into public.world_posti_visite(user_id, chiave, kind, nome) values (me, ch, p_kind, left(coalesce(p_nome, ''), 60));
  s := public.w_sup(me); g0 := public.w_grado(s.xp); g := g0;
  b := 15 + least(15, g) + case when p_kind = 'sponsor' then 8 else 0 end;
  case p_kind
    when 'cibo' then f := b;
    when 'legno' then l := b;
    when 'carb' then k := round(b * 0.6);
    when 'farmaco' then f := b / 2; e := 2;
    when 'sponsor' then l := b / 2; f := b / 2; k := b / 3;
    else l := b / 3; f := b / 3; k := b / 3;
  end case;
  got := public.w_res(me, l, f, k);
  if e > 0 then perform public.w_en_add(me, e); end if;
  xp := 15 + case when p_kind = 'sponsor' then 5 else 0 end;
  perform public.w_xp(me, xp);
  if spid is not null then insert into public.sponsor_events(sponsor_id, kind) values (spid, 'visita'); end if;
  s := public.w_sup(me);
  return json_build_object('ok', true, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int, 'carb', (got->>'carb')::int, 'energia', e, 'xp', xp,
    'rimasti', 11 - oggi, 'salito', public.w_grado(s.xp) > g0, 'grado', public.w_grado(s.xp));
end $$;

--
-- Name: world_prepare(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_prepare() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); nid text := public.w_slot_id(public.w_next_slot(now()));
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  perform public.w_wallet(me);
  update public.world_wallet set caps = jsonb_set(caps, array['prep:'||nid], '1') where user_id = me;
  return json_build_object('ok',true,'msg','Case preparate per la prossima orda','next_id',nid);
end $$;

--
-- Name: world_pres_fortifica(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_pres_fortifica(p_id text, p_kind text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); p public.world_presidi; lv int; cost int; w public.world_wallet;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  if p_kind not in ('mura','torretta') then return json_build_object('ok',false,'msg','Fortificazione non valida'); end if;
  select * into p from public.world_presidi where id = p_id;
  if p.id is null then return json_build_object('ok',false,'msg','Presidio non trovato'); end if;
  if p.holder is null then return json_build_object('ok',false,'msg','Il presidio è libero: occupalo prima'); end if;
  if p.holder <> me and not public.w_are_allies(me, p.holder) then return json_build_object('ok',false,'msg','Lo fortificano solo chi lo tiene e i suoi alleati'); end if;
  lv := public.w_pres_liv(p_id, p_kind);
  if lv >= 3 then return json_build_object('ok',false,'msg','Già al massimo'); end if;
  cost := 100 * (lv + 1); w := public.w_wallet(me);
  if w.mattoni < cost then return json_build_object('ok',false,'msg','Servono 🧱 ' || cost); end if;
  update public.world_wallet set mattoni = mattoni - cost where user_id = me and mattoni >= cost;
  if not found then return json_build_object('ok',false,'msg','Servono 🧱 ' || cost); end if;
  insert into public.world_log(user_id, delta, reason, ref, seen) values (me, -cost, 'Presidio: ' || p_kind || ' livello ' || (lv + 1), p_id, true);
  insert into public.world_pres_defs(presidio_id, kind, level) values (p_id, p_kind, lv + 1)
    on conflict (presidio_id, kind) do update set level = excluded.level;
  if p.holder <> me then perform public.w_feed_add('assi', me, p.holder, p.lat, p.lon, 'pres'); end if;
  return json_build_object('ok',true,'level',lv + 1,'cost',cost,'msg',
    case p_kind when 'mura' then '🧱 Mura al livello ' || (lv + 1) || ': +' || 8 * (lv + 1) || ' di difesa, per sempre'
    else '🗼 Torretta al livello ' || (lv + 1) || ': −' || 20 * (lv + 1) || '% alla forza degli assalti dei rivali' end);
end $$;

--
-- Name: world_presenza(double precision, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_presenza(p_lat double precision, p_lon double precision, p_acc double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); h public.world_homes; d double precision; w public.world_wallet; k text := 'presenza:' || to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD'); r json; got int := 0;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  select * into h from public.world_homes where user_id = me;
  if h.user_id is null then return json_build_object('ok',false,'msg','Prima registra la tua casa'); end if;
  if p_lat is null or p_lon is null then return json_build_object('ok',false,'msg','Posizione non disponibile'); end if;
  d := public.w_km(h.lat, h.lon, p_lat, p_lon);
  if d > 0.2 + least(greatest(coalesce(p_acc,0),0),100) / 1000.0 then
    return json_build_object('ok',false,'lontano',true,'dist_m',round(d*1000),'msg','Sei a ' || case when d < 1 then round(d*1000) || ' m' else round(d::numeric,1) || ' km' end || ' da casa: la presenza vale entro 200 m'); end if;
  update public.world_homes set presente_at = now() where user_id = me;
  w := public.w_wallet(me);
  if coalesce((w.caps->>k)::int,0) = 0 then
    update public.world_wallet set caps = jsonb_set(caps, array[k], '1') where user_id = me;
    r := public.w_res(me, 0, 0, 10); got := coalesce((r->>'carb')::int,0);
  end if;
  return json_build_object('ok',true,'carb',got,'msg','📍 Sei a casa: rifugio intoccabile per 7 giorni' || case when got > 0 then '. Pieno a casa: ⛽ +' || got else '' end);
end $$;

--
-- Name: world_presidi_list(double precision, double precision, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_presidi_list(p_minlat double precision, p_minlon double precision, p_maxlat double precision, p_maxlon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); nid text := public.w_slot_id(public.w_next_slot(now())); res json; mine int := 0;
begin
  perform public.w_pres_tick();
  if me is not null then select count(*) into mine from public.world_presidi where holder = me; end if;
  select coalesce(json_agg(json_build_object(
      'id', p.id, 'name', p.name, 'kind', p.kind, 'lat', p.lat, 'lon', p.lon,
      'stato', case when p.holder is null then 'libero' when p.holder = me then 'mio' when me is not null and public.w_are_allies(me, p.holder) then 'alleato' else 'altro' end,
      'nick', case when p.holder is not null and me is not null and public.w_home_known(me, p.holder) then (select pp.nick from public.profili_pubblici pp where pp.user_id = p.holder) end,
      'record', p.record, 'dal', p.held_since,
      'perso', p.holder is null and p.perso_il is not null and p.perso_il > now() - interval '24 hours',
      'guardie', (select count(*) from public.world_presidi_guardie g where g.presidio_id = p.id and g.slot_id = nid),
      'io_guardia', me is not null and exists (select 1 from public.world_presidi_guardie g where g.presidio_id = p.id and g.slot_id = nid and g.user_id = me),
      'difesa', public.w_pres_def(p.id, nid),
      'mura', public.w_pres_liv(p.id, 'mura'), 'torretta', public.w_pres_liv(p.id, 'torretta'),
      'vicino', me is not null and public.w_pres_near(me, p.lat, p.lon, 1.0))), '[]'::json)
    into res
    from (select * from public.world_presidi where lat between p_minlat and p_maxlat and lon between p_minlon and p_maxlon order by id limit 150) p;
  return json_build_object('presidi', res, 'miei', mine, 'max', 3, 'slot', nid, 'attacco_min', 50, 'attacco_max', 99);
end $$;

--
-- Name: world_presidi_seed(jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_presidi_seed(p jsonb) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
declare me uuid := auth.uid(); e jsonb; n int := 0; c int; la double precision; lo double precision;
begin
  if me is null or jsonb_typeof(p) is distinct from 'array' then return json_build_object('ok', false, 'nuovi', 0); end if;
  for e in select value from jsonb_array_elements(p) limit 60 loop
    begin la := (e->>'lat')::double precision; lo := (e->>'lon')::double precision; exception when others then continue; end;
    if la is null or lo is null or coalesce(e->>'id', '') !~ '^osm:[nwr][0-9]{1,12}$'
       or coalesce(e->>'kind', '') not in ('parco','piazza','stazione','municipio','biblioteca','scuola','ospedale','pompieri','polizia','chiesa','centro','sport')
       or length(trim(coalesce(e->>'name', ''))) not between 2 and 80
       or not public.w_pres_near(me, la, lo, 5.0) then continue; end if;
    insert into public.world_presidi(id, name, kind, lat, lon, created_by)
    values (e->>'id', trim(e->>'name'), e->>'kind', la, lo, me) on conflict (id) do nothing;
    get diagnostics c = row_count; n := n + c;
  end loop;
  return json_build_object('ok', true, 'nuovi', n);
end $_$;

--
-- Name: world_presidio_guardia(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_presidio_guardia(p_id text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); p public.world_presidi; nid text := public.w_slot_id(public.w_next_slot(now())); n int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi per fare la guardia'); end if;
  perform public.w_pres_tick();
  select * into p from public.world_presidi where id = p_id;
  if p.id is null or p.holder is null then return json_build_object('ok', false, 'msg', 'Il presidio è libero: occupalo prima'); end if;
  if p.holder <> me and not public.w_are_allies(me, p.holder) then return json_build_object('ok', false, 'msg', 'Possono fare la guardia solo chi lo tiene e i suoi alleati'); end if;
  insert into public.world_presidi_guardie(presidio_id, user_id, slot_id) values (p_id, me, nid) on conflict do nothing;
  n := (select count(*) from public.world_presidi_guardie where presidio_id = p_id and slot_id = nid);
  return json_build_object('ok', true, 'guardie', n, 'difesa', public.w_pres_def(p_id, nid), 'msg', 'Sei di guardia per la prossima orda');
end $$;

--
-- Name: world_presidio_lascia(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_presidio_lascia(p_id text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid();
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  update public.world_presidi set holder = null, held_since = null, record = 0 where id = p_id and holder = me;
  if not found then return json_build_object('ok', false, 'msg', 'Non lo tieni tu'); end if;
  update public.world_presidi_tenute set al = now() where presidio_id = p_id and user_id = me and al is null;
  return json_build_object('ok', true, 'msg', 'Presidio lasciato');
end $$;

--
-- Name: world_presidio_occupa(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_presidio_occupa(p_id text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); p public.world_presidi; d double precision; mz text; mzp text; c int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi per occupare un presidio'); end if;
  perform public.w_pres_tick();
  select * into p from public.world_presidi where id = p_id for update;
  if p.id is null then return json_build_object('ok', false, 'msg', 'Presidio non trovato'); end if;
  if p.holder is not null then return json_build_object('ok', false, 'msg', case when p.holder = me then 'Lo tieni già tu' else 'È già tenuto: assaltalo, oppure aspetta che l''orda lo faccia cadere' end); end if;
  d := public.w_dist_pt(me, p.lat, p.lon);
  if d is null or d > 5 then return json_build_object('ok', false, 'msg', 'Serve una tua casa entro 5 km dal presidio'); end if;
  if not public.w_liberata(me, 'p:' || p_id) then
    return json_build_object('ok', false, 'guardiano', public.w_guardiano('p:' || p_id), 'target', 'p:' || p_id,
      'msg', '🧟 Il presidio è infestato: batti prima il suo guardiano'); end if;
  if (select count(*) from public.world_presidi where holder = me) >= 3 then return json_build_object('ok', false, 'msg', 'Tieni già 3 presidi: lasciane uno per occuparne un altro'); end if;
  mzp := public.w_mezzo(me); mz := public.w_mz_eff(me, d); c := public.w_mz_carb(mz, d);
  if d > public.w_mz_range(mz) then
    return json_build_object('ok', false, 'msg', 'È a ' || round(d::numeric,1) || ' km: ' || public.w_mz_nome(mz) || ' arrivi fino a ' || public.w_mz_range(mz) || ' km'
      || case when mz <> mzp then ' (per andare ' || public.w_mz_nome(mzp) || ' servono ⛽ ' || public.w_mz_carb(mzp, d) || ')' else '. Un mezzo più veloce in Bottega' end); end if;
  update public.world_wallet set carb = carb - c where user_id = me and carb >= c;
  if not found then return json_build_object('ok', false, 'msg', 'Servono ⛽ ' || c); end if;
  update public.world_presidi set holder = me, held_since = now(), record = 0, ultimo_slot = public.w_slot_id(public.w_prev_slot(now())) where id = p_id;
  insert into public.world_presidi_tenute(presidio_id, user_id, dal) values (p_id, me, now());
  return json_build_object('ok', true, 'msg', '🚩 Presidio occupato ' || public.w_mz_nome(mz) || case when c > 0 then ' (⛽ −' || c || ')' else '' end
    || '! Dalla prossima orda dà +3 di difesa alle case entro 500 m e a ogni orda retta ti dà la sua risorsa');
end $$;

--
-- Name: world_profilo_get(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_profilo_get(p_uid uuid) RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select json_build_object('ok', auth.uid() is not null, 'user_id', p_uid, 'nick', public.w_nick(p_uid),
    'bio', pr.bio, 'foto', public.w_m2_foto_di(p_uid, auth.uid()), 'online', public.w_m2_online(p_uid),
    'avatar', (select s.avatar from public.world_superstite s where s.user_id = p_uid),
    'contatto', public.w_m2_contatto(auth.uid(), p_uid),
    'puo_scrivere', coalesce(pr.dm_da, 'tutti') = 'tutti' or public.w_m2_contatto(auth.uid(), p_uid),
    'bloccato', exists (select 1 from public.world_blocks where user_id = auth.uid() and blocked = p_uid),
    'mio', case when p_uid = auth.uid() then json_build_object('foto', pr.foto, 'foto_vis', coalesce(pr.foto_vis, 'tutti'), 'dm_da', coalesce(pr.dm_da, 'tutti'),
       'foto_tolta', public.w_m2_tolta(pr.foto)) end)
  from (select 1) x left join public.world_profilo pr on pr.user_id = p_uid; $$;

--
-- Name: world_profilo_set(text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_profilo_set(p_bio text, p_foto text, p_foto_vis text, p_dm_da text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_quote(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_quote(p_bid text, p_lat double precision, p_lon double precision) RETURNS json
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

--
-- Name: world_raduno_annulla(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_raduno_annulla(p_raduno bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid();
begin
  update public.world_raduni set stato = 'annullato' where id = p_raduno and capo = me and stato = 'raduno';
  if not found then return json_build_object('ok', false, 'msg', 'Solo chi ha chiamato il raduno può annullarlo, prima della partenza'); end if;
  perform public.w_raduno_rimborsa(p_raduno, true);
  return json_build_object('ok', true, 'msg', '✖ Raduno annullato: a tutti abbiamo restituito 🥫 e ⛽');
end $$;

--
-- Name: world_raduno_crea(bigint, uuid, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_raduno_crea(p_alleanza bigint, p_user uuid, p_bid text, p_minuti integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); k jsonb := public.w_pvp_cfg(); t jsonb; why text; mins int; rid bigint; j json; u uuid; v_nome text;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if not exists (select 1 from public.world_alleanze_membri where alleanza_id = p_alleanza and user_id = me) then return json_build_object('ok', false, 'msg', 'Non sei in questa alleanza'); end if;
  t := public.w_bersaglio(p_user, p_bid); why := public.w_attacco_no(me, t);
  if why is not null then return json_build_object('ok', false, 'msg', why); end if;
  if exists (select 1 from public.world_alleanze_membri where alleanza_id = p_alleanza and user_id = (t->>'owner')::uuid) then
    return json_build_object('ok', false, 'msg', 'È nella tua alleanza: tra alleati non ci si attacca'); end if;
  if exists (select 1 from public.world_raduni where alleanza_id = p_alleanza and bid = t->>'bid' and stato = 'raduno') then
    return json_build_object('ok', false, 'msg', 'La tua alleanza ha già un raduno contro questa casa: unisciti'); end if;
  mins := case when p_minuti in (10, 20, 30) then p_minuti else 20 end;
  insert into public.world_raduni(alleanza_id, capo, vittima, bid, casa_vera, lat, lon, partenza)
    values (p_alleanza, me, (t->>'owner')::uuid, t->>'bid', (t->>'home')::boolean, (t->>'lat')::float, (t->>'lon')::float, now() + make_interval(mins => mins)) returning id into rid;
  j := public.w_raduno_entra(me, rid);
  if not (j->>'ok')::boolean then delete from public.world_raduni where id = rid; return j; end if;
  select al.nome into v_nome from public.world_alleanze al where al.id = p_alleanza;
  for u in select user_id from public.world_alleanze_membri where alleanza_id = p_alleanza and user_id <> me loop
    perform public.w_feed_add('raduno', me, u, null, null, rid || '|' || mins || '|' || public.w_nick((t->>'owner')::uuid) || '|' || coalesce(v_nome, ''));
  end loop;
  return json_build_object('ok', true, 'id', rid, 'minuti', mins,
    'msg', format('📯 Raduno chiamato: i membri di «%s» hanno %s min per unirsi, poi partite insieme', v_nome, mins));
end $$;

--
-- Name: world_raduno_parti(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_raduno_parti(p_raduno bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); a public.world_attacchi;
begin
  update public.world_raduni set partenza = now() where id = p_raduno and capo = me and stato = 'raduno';
  if not found then return json_build_object('ok', false, 'msg', 'Solo chi ha chiamato il raduno può farlo partire'); end if;
  perform public.w_raduni_tick();
  select * into a from public.world_attacchi where raduno_id = p_raduno;
  if a.id is null then return json_build_object('ok', false, 'msg', 'Raduno annullato: il bersaglio non è più attaccabile (scorte restituite)'); end if;
  return json_build_object('ok', true, 'minuti', a.minuti, 'msg', format('🚀 Partiti in %s: arrivate fra %s min', cardinality(a.squadra), a.minuti));
end $$;

--
-- Name: world_raduno_unisciti(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_raduno_unisciti(p_raduno bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin
  if auth.uid() is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  return public.w_raduno_entra(auth.uid(), p_raduno);
end $$;

--
-- Name: world_raid_claim(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_raid_claim() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; s json; pid text; r json;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  s := public.world_raid_status(); pid := s->>'prev_id';
  w := public.w_wallet(me);
  if coalesce((w.caps->>('raid:'||pid))::int,0) = 1 then return json_build_object('ok',false,'msg','Premi di questa orda già riscattati'); end if;
  if (s->>'total')::int = 0 and (s->>'bounty')::int = 0 then return json_build_object('ok',false,'msg','Nessuna tua casa era nel mondo durante questa orda'); end if;
  update public.world_wallet set caps = jsonb_set(caps, array['raid:'||pid], '1') where user_id = me;
  perform public.w_pay(me, (s->>'mattoni')::int, 'Orda del mondo: premi');
  r := public.w_res(me, coalesce((s->>'legno')::int,0), coalesce((s->>'cibo')::int,0), coalesce((s->>'carb')::int,0));
  update public.world_log set seen = true where user_id = me and reason = 'Orda del mondo: premi' and not seen;
  return json_build_object('ok',true,'held',(s->>'held')::int,'total',(s->>'total')::int,'mattoni',(s->>'mattoni')::int,'bounty',(s->>'bounty')::int,
    'legno',coalesce((r->>'legno')::int,0),'cibo',coalesce((r->>'cibo')::int,0),'carb',coalesce((r->>'carb')::int,0));
end $$;

--
-- Name: world_raid_status(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_raid_status() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; pt timestamptz := public.w_prev_slot(now()); nt timestamptz := public.w_next_slot(now());
  pid text := public.w_slot_id(pt); nid text := public.w_slot_id(nt); lvl int; bon int; cb int; res json; held int; tot int; matt int; bounty int;
begin
  perform public.w_assalti_tick();
  if me is null then return json_build_object('next_at', nt, 'prev_at', pt); end if;
  w := public.w_wallet(me); lvl := public.w_level(w.lifetime); bon := public.w_upower(me, pid); cb := public.w_condo_bonus(me);
  select coalesce(json_agg(json_build_object('bid',x.building_id,'lat',x.lat,'lon',x.lon,'level',x.level,'home',x.home,
           'attack',public.w_attack3(pid,x.building_id,lvl),'power',public.w_power3(x.level,bon + (case when x.home then cb else 0 end) + public.w_pres_bonus(x.building_id,pid) + public.w_casa_extra(x.building_id,pid),x.home),
           'held',public.w_power3(x.level,bon + (case when x.home then cb else 0 end) + public.w_pres_bonus(x.building_id,pid) + public.w_casa_extra(x.building_id,pid),x.home) >= public.w_attack3(pid,x.building_id,lvl))),'[]'::json),
         count(*) filter (where public.w_power3(x.level,bon + (case when x.home then cb else 0 end) + public.w_pres_bonus(x.building_id,pid) + public.w_casa_extra(x.building_id,pid),x.home) >= public.w_attack3(pid,x.building_id,lvl)), count(*),
         coalesce(sum(case when public.w_power3(x.level,bon + (case when x.home then cb else 0 end) + public.w_pres_bonus(x.building_id,pid) + public.w_casa_extra(x.building_id,pid),x.home) >= public.w_attack3(pid,x.building_id,lvl) then 10 + 6*x.level else 3 end),0)
    into res, held, tot, matt
    from public.w_raid_houses(me, pt) x;
  select 35 * count(*) into bounty from public.world_attack_given a where a.attacker = me and a.slot_id = pid and public.w_home_held(a.target, pid) = false;
  return json_build_object('next_at', nt, 'next_id', nid, 'prev_at', pt, 'prev_id', pid, 'wlevel', lvl,
    'prepared', coalesce((w.caps->>('prep:'||nid))::int,0) = 1, 'prev_prepared', coalesce((w.caps->>('prep:'||pid))::int,0) = 1,
    'claimed', coalesce((w.caps->>('raid:'||pid))::int,0) = 1, 'houses', res, 'held', held, 'total', tot,
    'mattoni', matt + coalesce(bounty,0), 'bounty', coalesce(bounty,0),
    'legno', 4*coalesce(held,0), 'cibo', 6*coalesce(held,0), 'carb', 10*(coalesce(bounty,0)/35),
    'asked', exists (select 1 from public.world_help where user_id = me and slot_id = nid),
    'helpers', (select count(*) from public.world_help_given where target = me and slot_id = nid),
    'attacks_in', (select count(*) from public.world_attack_given where target = me and slot_id = nid),
    'next_bonus', public.w_upower(me, nid),
    'presente_at', (select h.presente_at from public.world_homes h where h.user_id = me), 'custodita', public.w_custodita(me));
end $$;

--
-- Name: world_raid_view(double precision, double precision, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_raid_view(p_minlat double precision, p_minlon double precision, p_maxlat double precision, p_maxlon double precision) RETURNS TABLE(building_id text, lat double precision, lon double precision, held boolean, kind text, mine boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with s as (select public.w_prev_slot(now()) as t, public.w_slot_id(public.w_prev_slot(now())) as id),
  houses as (
    select b.building_id, b.lat, b.lon, b.level, 'owned'::text as kind, b.owner as who
      from public.world_buildings b, s
     where b.owner is not null and b.bought_at <= s.t
       and b.lat between p_minlat and p_maxlat and b.lon between p_minlon and p_maxlon
    union all
    select h.building_id, h.lat, h.lon, coalesce((select b.level from public.world_buildings b where b.building_id = h.building_id),1), 'home', h.user_id
      from public.world_homes h, s
     where h.first_at <= s.t and h.lat between p_minlat and p_maxlat and h.lon between p_minlon and p_maxlon)
  select x.building_id, x.lat, x.lon,
    public.w_power3(x.level, public.w_upower(x.who, s.id) + (case when x.kind = 'home' then public.w_condo_bonus(x.who) else 0 end) + public.w_pres_bonus(x.building_id,s.id) + public.w_casa_extra(x.building_id,s.id), x.kind = 'home') >= public.w_attack3(s.id, x.building_id, public.w_lvl_of(x.who)),
    x.kind, x.who = auth.uid()
  from houses x, s
  limit 600;
$$;

--
-- Name: world_rank(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_rank(p_scope text, p_period text) RETURNS TABLE(pos bigint, user_id uuid, nick text, wlevel integer, punti bigint, comune text, me boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with mh as (select lat, lon from public.world_homes where user_id = auth.uid()),
  base as (
    select w.user_id, (public.w_score(w.user_id, p_period = 'settimana')->>'tot')::bigint as punti
    from public.world_wallet w
    where p_scope <> 'zona' or exists (select 1 from public.world_homes h, mh where h.user_id = w.user_id and h.lat between mh.lat - 0.3 and mh.lat + 0.3 and h.lon between mh.lon - 0.4 and mh.lon + 0.4)),
  r as (select row_number() over (order by punti desc, user_id) as pos, user_id, punti from base)
  select r.pos, r.user_id, public.w_nick(r.user_id), public.w_lvl_of(r.user_id), r.punti,
    (select case when p.visibile then p.comune end from public.profili_pubblici p where p.user_id = r.user_id), r.user_id = auth.uid()
  from r where r.pos <= 20 or r.user_id = auth.uid() order by r.pos;
$$;

--
-- Name: world_rank_alleanze(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_rank_alleanze() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with p as (select m.alleanza_id, sum((public.w_score(m.user_id, true)->>'tot')::int) as punti, count(*) as membri
             from public.world_alleanze_membri m group by m.alleanza_id),
  r as (select row_number() over (order by p.punti desc, p.alleanza_id) as pos, p.* from p)
  select coalesce(json_agg(json_build_object('pos', r.pos, 'id', a.id, 'nome', a.nome, 'emblema', a.emblema, 'membri', r.membri, 'punti', r.punti,
      'mia', public.w_in_alleanza(auth.uid(), a.id)) order by r.pos), '[]'::json)
  from r join public.world_alleanze a on a.id = r.alleanza_id where r.pos <= 30 or public.w_in_alleanza(auth.uid(), a.id); $$;

--
-- Name: world_rank_lega(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_rank_lega(p_period text) RETURNS TABLE(pos bigint, user_id uuid, nick text, wlevel integer, punti bigint, comune text, me boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with lg as (select public.w_league(public.w_lvl_of(auth.uid())) as l),
  base as (
    select w.user_id, (public.w_score(w.user_id, p_period = 'settimana')->>'tot')::bigint as punti
    from public.world_wallet w, lg where public.w_league(public.w_level(w.lifetime)) = lg.l),
  r as (select row_number() over (order by punti desc, user_id) as pos, user_id, punti from base)
  select r.pos, r.user_id, public.w_nick(r.user_id), public.w_lvl_of(r.user_id), r.punti,
    (select case when p.visibile then p.comune end from public.profili_pubblici p where p.user_id = r.user_id), r.user_id = auth.uid()
  from r where r.pos <= 20 or r.user_id = auth.uid() order by r.pos;
$$;

--
-- Name: world_resources(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_resources() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD');
begin
  if me is null then return json_build_object('ok',false); end if;
  w := public.w_wallet(me);
  return json_build_object('ok',true,'mattoni',w.mattoni,'legno',w.legno,'cibo',w.cibo,'carb',w.carb,
    'mercato_left', 100 - coalesce((w.caps->>('mercato:'||day))::int,0));
end $$;

--
-- Name: world_reward(integer, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_reward(p_amount integer, p_reason text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; k text; n int; give int;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi','got',0); end if;
  w := public.w_wallet(me); k := 'premi:' || to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD'); n := coalesce((w.caps->>k)::int,0);
  give := least(greatest(coalesce(p_amount,0),0), 60, 300 - n);
  if give <= 0 then return json_build_object('ok',false,'msg','Hai già preso il massimo dei premi di oggi (300 Mattoni)','got',0); end if;
  update public.world_wallet set caps = jsonb_set(caps, array[k], to_jsonb(n + give)) where user_id = me;
  perform public.w_pay(me, give, 'Premio: ' || left(coalesce(p_reason,'fortuna'), 40));
  return json_build_object('ok',true,'got',give);
end $$;

--
-- Name: world_rinforza(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_rinforza(p_att bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); k jsonb := public.w_pvp_cfg(); a public.world_attacchi; why text; km double precision; mz text; c int; mins int; f numeric;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  why := public.w_rinf_no(me, p_att);
  if why is not null then return json_build_object('ok', false, 'msg', why); end if;
  select * into a from public.world_attacchi where id = p_att;
  km := public.w_dist_pt(me, a.lat, a.lon); mz := public.w_mz_eff(me, km); c := public.w_mz_carb(mz, km); mins := public.w_viaggio_min(km);
  perform public.w_wallet(me);
  update public.world_wallet set cibo = cibo - (k->>'rinf_cibo')::int, carb = carb - c where user_id = me and cibo >= (k->>'rinf_cibo')::int and carb >= c;
  if not found then return json_build_object('ok', false, 'msg', format('Servono 🥫 %s%s', k->>'rinf_cibo', case when c > 0 then ' e ⛽ ' || c else '' end)); end if;
  f := public.w_forza_att(me, mz);
  insert into public.world_attacchi_rinforzi(attacco_id, helper, forza, km, minuti, mezzo, arrivo)
    values (a.id, me, f, round(km::numeric, 2), mins, mz, now() + make_interval(mins => mins)) on conflict do nothing;
  if not found then return json_build_object('ok', false, 'msg', 'La tua squadra è già partita'); end if;
  perform public.w_feed_add('pvp_rinf', me, a.vittima, null, null, a.id || '|' || mins);
  return json_build_object('ok', true, 'minuti', mins, 'valore', round(f * (k->>'rinf_quota')::numeric),
    'msg', format('🛡️ Rinforzi partiti %s: arrivano fra %s min, prima dell’attacco · 🥫 −%s%s', public.w_mz_nome(mz), mins, k->>'rinf_cibo', case when c > 0 then ' ⛽ −' || c else '' end));
end $$;

--
-- Name: world_rinforzi_chiedi(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_rinforzi_chiedi(p_att bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); a public.world_attacchi; n int := 0; u uuid; left_min int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into a from public.world_attacchi where id = p_att and vittima = me;
  if a.id is null or a.stato <> 'viaggio' then return json_build_object('ok', false, 'msg', 'Questo attacco è già finito'); end if;
  if a.chiesto is not null then return json_build_object('ok', false, 'msg', 'Hai già chiesto rinforzi per questo attacco'); end if;
  left_min := greatest(1, ceil(extract(epoch from a.impatto - now()) / 60));
  for u in select x from (select distinct x from (select public.w_allies_of(me) as x) q) z
           where x <> a.attaccante and not public.w_are_allies(x, a.attaccante) and not public.w_coinq(x, a.attaccante)
           order by public.w_dist_pt(x, a.lat, a.lon) nulls last limit 30 loop
    perform public.w_feed_add('pvp_aiuto', me, u, null, null, a.id || '|' || left_min || '|' || public.w_nick(a.attaccante)); n := n + 1;
  end loop;
  update public.world_attacchi set chiesto = now() where id = a.id;
  return json_build_object('ok', true, 'n', n, 'msg', case when n = 0 then '📣 Non hai alleati da chiamare: fai alleanza con i vicini'
    else format('📣 Chiamati %s alleati: valgono le squadre che arrivano prima dell’impatto', n) end);
end $$;

--
-- Name: world_rinforzi_info(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_rinforzi_info(p_att bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); a public.world_attacchi;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into a from public.world_attacchi where id = p_att and vittima = me;
  if a.id is null then return json_build_object('ok', false, 'msg', 'Attacco non trovato'); end if;
  return json_build_object('ok', true, 'ora', now(), 'impatto', a.impatto, 'chiesto', a.chiesto is not null, 'rinf', public.w_rinf_tot(a.id, a.impatto),
    'alleati', coalesce((select json_agg(z.x order by z.km nulls last) from (
      select json_build_object('id', u, 'nick', public.w_nick(u), 'km', round(d::numeric, 1), 'minuti', public.w_viaggio_min(d),
        'in_tempo', d is not null and now() + make_interval(mins => public.w_viaggio_min(d)) <= a.impatto,
        'partito', r.arrivo is not null, 'arrivo', r.arrivo) as x, d as km
      from (select distinct u from (select public.w_allies_of(me) as u) q) al
      cross join lateral (select public.w_dist_pt(al.u, a.lat, a.lon) as d) dd
      left join public.world_attacchi_rinforzi r on r.attacco_id = a.id and r.helper = al.u
      where al.u <> a.attaccante and not public.w_are_allies(al.u, a.attaccante) and not public.w_coinq(al.u, a.attaccante)
      limit 40) z), '[]'::json));
end $$;

--
-- Name: world_ripara(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_ripara(p_bid text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); k jsonb := public.w_pvp_cfg(); d int; home boolean; b public.world_buildings; v_legno int; v_mat int := 0; mins int; hbid text; x public.world_cantieri;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_cantieri_tick(); perform public.w_cadute_tick();
  home := coalesce(p_bid, '') = '' or exists (select 1 from public.world_homes where user_id = me and building_id = p_bid);
  if home then
    select building_id, danno into hbid, d from public.world_homes where user_id = me;
    if d is null then return json_build_object('ok', false, 'msg', 'Non è casa tua'); end if;
    if d <= 0 then return json_build_object('ok', false, 'msg', 'Niente da riparare'); end if;
    v_legno := d * (k->>'riparo_legno')::int;
    mins := greatest((k->>'cant_min')::int, d * (k->>'cant_danno')::int);
  else
    select * into b from public.world_buildings where building_id = p_bid and owner = me for update;
    if b.building_id is null then return json_build_object('ok', false, 'msg', 'Non è casa tua (o l’hai già persa)'); end if;
    if b.danno <= 0 and b.integrita >= 100 and b.caduta_at is null then return json_build_object('ok', false, 'msg', 'Niente da riparare'); end if;
    v_legno := b.danno * (k->>'riparo_legno')::int + (100 - b.integrita) * (k->>'rip_integ_legno')::int;
    if b.caduta_at is not null then v_mat := (k->>'rip_caduta_mattoni')::int; end if;
    mins := greatest((k->>'cant_min')::int, b.danno * (k->>'cant_danno')::int + (100 - b.integrita) * (k->>'cant_integ')::int
      + case when b.caduta_at is not null then (k->>'cant_crollo')::int else 0 end);
    hbid := p_bid;
  end if;
  select * into x from public.world_cantieri where user_id = me and bid = hbid and tipo = 'ripara' and stato = 'lavori' limit 1;
  if x.id is not null then
    return json_build_object('ok', false, 'msg', format('🔨 Questa casa è già in riparazione: finisce fra %s min (⚡ accelera con 🧱)', greatest(1, ceil(extract(epoch from x.fine - now()) / 60)))); end if;
  update public.world_wallet w set legno = w.legno - v_legno, mattoni = w.mattoni - v_mat where w.user_id = me and w.legno >= v_legno and w.mattoni >= v_mat;
  if not found then return json_build_object('ok', false, 'msg', format('Servono 🪵 %s%s', v_legno, case when v_mat > 0 then ' e 🧱 ' || v_mat else '' end)); end if;
  if v_mat > 0 then insert into public.world_log(user_id, delta, reason, ref, seen) values (me, -v_mat, 'Cantiere: casa crollata da ricostruire', hbid, true); end if;
  insert into public.world_cantieri(user_id, bid, home, fine, legno, mattoni, tipo)
    values (me, hbid, home, greatest(now(), coalesce((select max(fine) from public.world_cantieri where bid = hbid and stato = 'lavori'), now())) + make_interval(mins => mins), v_legno, v_mat, 'ripara') returning * into x;
  mins := ceil(extract(epoch from x.fine - now()) / 60);
  return json_build_object('ok', true, 'id', x.id, 'minuti', mins, 'fine', x.fine,
    'msg', format('🔨 Cantiere aperto: lavori finiti fra %s · 🪵 −%s%s', case when mins >= 60 then (mins / 60) || ' h ' || (mins % 60) || ' min' else mins || ' min' end,
      v_legno, case when v_mat > 0 then ' 🧱 −' || v_mat else '' end));
end $$;

--
-- Name: world_rivals(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_rivals() RETURNS TABLE(user_id uuid, nick text, wlevel integer, dist_km numeric, attacked boolean, shield boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with n as (select public.w_slot_id(public.w_next_slot(now())) as id), me as (select * from public.world_homes where user_id = auth.uid()),
  ml as (select public.w_lvl_of(auth.uid()) as l)
  select h.user_id, public.w_nick(h.user_id), public.w_lvl_of(h.user_id),
    (select round(public.w_km(me.lat,me.lon,h.lat,h.lon)::numeric,0) from me),
    exists (select 1 from public.world_attack_given a where a.attacker = auth.uid() and a.target = h.user_id and a.slot_id = n.id),
    public.w_shielded(h.user_id)
  from public.world_homes h, n, ml
  where h.user_id <> coalesce(auth.uid(),'00000000-0000-0000-0000-000000000000'::uuid) and public.w_lvl_of(h.user_id) >= ml.l - 3 and not public.w_are_allies(auth.uid(), h.user_id)
  order by abs(public.w_lvl_of(h.user_id) - ml.l), h.changed_at desc limit 30;
$$;

--
-- Name: world_rubrica(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_rubrica() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_saccheggia(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_saccheggia(p_user uuid) RETURNS json
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select json_build_object('ok', false, 'nuovo', true, 'target', p_user, 'msg', 'Ora si attacca con ⚔️ Attacca: viaggio, bottino e difesa'); $$;

--
-- Name: world_scontri_miei(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_scontri_miei() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_scontro_fine(bigint, text, integer, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_scontro_fine(p_id bigint, p_esito text, p_colpi integer, p_zvita integer DEFAULT NULL::integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_scontro_info(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_scontro_info(p_zid text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_scontro_inizia(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_scontro_inizia(p_id bigint) RETURNS json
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

--
-- Name: world_scontro_parti(text, text, text, double precision, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_scontro_parti(p_zid text, p_modo text, p_diff text, p_lat double precision, p_lon double precision, p_acc double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_scontro_subito(bigint, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_scontro_subito(p_id bigint, p_costo_visto integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); sc public.world_scontri; g jsonb := public.w_gem_cfg(); costo int; r int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into sc from public.world_scontri where id = p_id and user_id = me for update;
  if sc.id is null or sc.stato <> 'viaggio' then return json_build_object('ok', false, 'msg', 'Il superstite è già arrivato'); end if;
  costo := greatest((g->>'subito_min')::int, ceil(extract(epoch from sc.arrivo - now()) / 60.0 / (g->>'min_per_gemma')::numeric)::int);
  if p_costo_visto is distinct from costo then return json_build_object('ok', false, 'cambiato', true, 'costo', costo, 'msg', 'Il costo è cambiato: ' || costo || ' 💎'); end if;
  r := public.w_gemme_add(me, -costo, 'Arrivo subito allo zombie', p_id::text, 'subito:scontro:' || p_id, false);
  if r is null then return json_build_object('ok', false, 'msg', 'Non hai abbastanza 💎'); end if;
  -- arrivato subito: pronto senza notifica (prima arrivava anche "Il superstite è arrivato" e sembrava doppio)
  update public.world_scontri set arrivo = now(), stato = 'pronto', scade = now() + make_interval(mins => (public.w_arena_cfg()->>'attesa_min')::int) where id = p_id;
  return json_build_object('ok', true, 'gemme', r, 'msg', '💎 Il superstite è arrivato!');
end $$;

--
-- Name: world_score(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_score(p_user uuid, p_period text) RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select case when auth.uid() is null then null else public.w_score(coalesce(p_user, auth.uid()), p_period = 'settimana') end;
$$;

--
-- Name: world_seen(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_seen() RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  update public.world_log set seen = true where user_id = auth.uid() and not seen;
$$;

--
-- Name: world_sell(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_sell(p_bid text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); b public.world_buildings; back int;
begin
  select * into b from public.world_buildings where building_id = p_bid for update;
  if me is null or b.owner is distinct from me then return json_build_object('ok',false,'msg','Non è tua'); end if;
  back := ((b.paid + b.upgrades) * 7) / 10;
  update public.world_buildings set owner = null, paid = 0, upgrades = 0, level = 1, bought_at = null where building_id = p_bid;
  perform public.w_pay(me, back, 'Casa venduta (70%)', p_bid);
  update public.world_log set seen = true where user_id = me and ref = p_bid and reason like 'Casa venduta%';
  return json_build_object('ok',true,'msg','Venduta','back',back);
end $$;

--
-- Name: world_send_attack(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_send_attack(p_target uuid) RETURNS json
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select json_build_object('ok', false, 'nuovo', true, 'target', p_target, 'msg', 'Ora si attacca con ⚔️ Attacca: viaggio, bottino e difesa'); $$;

--
-- Name: world_send_curse(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_send_curse(p_target uuid, p_kind text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); nid text := public.w_slot_id(public.w_next_slot(now())); lost boolean := false; g int;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  if p_target is null or p_target = me then return json_build_object('ok',false,'msg','Non puoi fare dispetti a te stesso'); end if;
  if p_kind not in ('nebbia','sabotaggio') then return json_build_object('ok',false,'msg','Dispetto non valido'); end if;
  if not exists (select 1 from public.world_homes where user_id = p_target) then return json_build_object('ok',false,'msg','Non ha una casa nel mondo'); end if;
  if public.w_shielded(p_target) then return json_build_object('ok',false,'msg','È appena arrivato: ha lo scudo del nuovo arrivato'); end if;
  if public.w_are_allies(me, p_target) then return json_build_object('ok',false,'msg','È un tuo alleato: niente dispetti'); end if;
  if public.w_lvl_of(p_target) < public.w_lvl_of(me) - 3 then return json_build_object('ok',false,'msg','È molto più debole di te: è protetto'); end if;
  if (select count(*) from public.world_curses where attacker = me and created_at > now() - interval '1 day') >= 3 then return json_build_object('ok',false,'msg','Oggi hai già fatto 3 dispetti'); end if;
  if exists (select 1 from public.world_curses where attacker = me and target = p_target and slot_id = nid and kind = p_kind) then return json_build_object('ok',false,'msg','Questo dispetto gliel’hai già fatto per la prossima orda'); end if;
  -- 💎 dal saldo del server: nebbia 15, sabotaggio 25
  g := public.w_gemme_add(me, -(public.w_gem_usi()->>p_kind)::int, case when p_kind = 'nebbia' then 'Nebbia' else 'Sabotaggio' end, p_target::text, 'dispetto:' || p_kind || ':' || p_target || ':' || nid);
  if g is null then return json_build_object('ok',false,'gemme_poche',true,'msg','Servono 💎 ' || (public.w_gem_usi()->>p_kind)); end if;
  insert into public.world_curses(attacker, target, slot_id, kind) values (me, p_target, nid, p_kind) on conflict do nothing;
  if public.w_shielded(me) then lost := true; perform public.w_wallet(me); update public.world_wallet set caps = jsonb_set(caps, '{scudo_off}', '1') where user_id = me; end if;
  return json_build_object('ok',true,'msg', (case when p_kind = 'nebbia' then 'Nebbia mandata: −5 alla sua difesa alla prossima orda' else 'Sabotaggio riuscito: se aveva preparato le case, perde il bonus (−15)' end) || case when lost then '. Hai perso il tuo scudo del nuovo arrivato' else '' end);
end $$;

--
-- Name: world_send_help(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_send_help(p_target uuid) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); nid text := public.w_slot_id(public.w_next_slot(now())); w public.world_wallet; k text; n int;
  mz text; mzp text; c int; d double precision; arr timestamptz; sid text; v int; eta int; quando text; co json;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  if p_target = me then return json_build_object('ok',false,'msg','Non puoi aiutare te stesso'); end if;
  if not exists (select 1 from public.world_help where user_id = p_target and slot_id = nid) and not public.w_are_allies(me, p_target) then
    return json_build_object('ok',false,'msg','Non ha chiesto aiuto e non è tuo alleato'); end if;
  d := public.w_dist_km(me, p_target);
  if d is null then return json_build_object('ok',false,'msg','Per aiutare serve che abbiate entrambi una casa nel mondo'); end if;
  mzp := public.w_mezzo(me); mz := public.w_mz_eff(me, d); c := public.w_mz_carb(mz, d);
  if d > public.w_mz_range(mz) then
    if public.w_are_allies(me, p_target) and d > public.w_mz_range(mzp) then
      co := public.w_lontano_costo(d);
      return json_build_object('ok',false,'lontano',true,'km',round(d),'costo',co,'target',p_target,
        'msg','È a ' || round(d::numeric) || ' km: troppo lontano per i rinforzi. Puoi mandargli un 📦 pacco da lontano (🥫 ' || (co->>'cibo') || ', ⛽ ' || (co->>'carb') || ', 🧱 ' || (co->>'mattoni') || ' → +' || (co->>'pts') || ' alla sua difesa)');
    end if;
    return json_build_object('ok',false,'msg','È a ' || round(d::numeric,1) || ' km: ' || public.w_mz_nome(mz) || ' arrivi fino a ' || public.w_mz_range(mz) || ' km'
      || case when mz <> mzp then ' (per andare ' || public.w_mz_nome(mzp) || ' servono ⛽ ' || public.w_mz_carb(mzp, d) || ')' when public.w_mz_range(mz) < 20 then '. Un mezzo più veloce in Bottega' else '' end); end if;
  if exists (select 1 from public.world_help_given where helper = me and target = p_target and slot_id >= nid) then return json_build_object('ok',false,'msg','I tuoi rinforzi sono già in viaggio'); end if;
  eta := ceil(d / public.w_mz_speed(mz) * 60); arr := now() + make_interval(mins => eta);
  sid := public.w_slot_id(public.w_next_slot(arr)); v := public.w_mz_help(mz) + public.w_dot(me);
  quando := case when sid = nid then 'in tempo per l’orda delle ' || right(sid,2) || ':00' else 'troppo tardi per questa orda: valgono per quella delle ' || right(sid,2) || ':00' end;
  update public.world_wallet set carb = carb - c where user_id = me and carb >= c;
  if not found then return json_build_object('ok',false,'msg','Carburante insufficiente'); end if;
  insert into public.world_help_given(helper, target, slot_id, pts) values (me, p_target, sid, v) on conflict do nothing;
  if not found then update public.world_wallet set carb = carb + c where user_id = me; return json_build_object('ok',false,'msg','Lo hai già aiutato per quella orda'); end if;
  w := public.w_wallet(me); k := 'aiuti:' || to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD'); n := coalesce((w.caps->>k)::int,0);
  if n < 5 then
    update public.world_wallet set caps = jsonb_set(caps, array[k], to_jsonb(n+1)) where user_id = me;
    perform public.w_pay(me, 10, 'Rinforzi mandati a un alleato');
    perform public.w_res(me, 0, 5, 0);
    update public.world_log set seen = true where user_id = me and reason = 'Rinforzi mandati a un alleato' and not seen;
  end if;
  return json_build_object('ok',true,'msg','Rinforzi in viaggio ' || public.w_mz_nome(mz) || ': arrivano tra ' || eta || ' min, ' || quando || '. +' || v || ' alla sua difesa'
    || case when c > 0 then ' · ⛽ −' || c else '' end || case when n < 5 then ', +10 Mattoni e 🥫 5 a te' else '' end,
    'got', case when n < 5 then 10 else 0 end, 'eta_min', eta, 'slot', sid, 'pts', v, 'carb', c);
end $$;

--
-- Name: world_set_home(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_set_home(p_kind text, p_unit text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); h public.world_homes; base text; u text; nid text; shared boolean; lv int;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  if p_kind not in ('casa','condominio','residence') then return json_build_object('ok',false,'msg','Tipo non valido'); end if;
  select * into h from public.world_homes where user_id = me;
  if h.user_id is null then return json_build_object('ok',false,'msg','Prima registra la tua casa'); end if;
  base := split_part(h.building_id,'#',1);
  u := left(regexp_replace(lower(coalesce(p_unit,'')), '[^a-z0-9]+', '', 'g'), 16);
  if p_kind = 'condominio' and u = '' then return json_build_object('ok',false,'msg','Scrivi scala e interno (per esempio: A 5)'); end if;
  nid := case when u <> '' and p_kind <> 'casa' then base || '#' || u else base end;
  shared := exists (select 1 from public.world_homes o where o.user_id <> me and o.building_id = h.building_id);
  if nid <> h.building_id then
    lv := coalesce((select level from public.world_buildings where building_id = h.building_id), 1);
    insert into public.world_buildings(building_id, lat, lon, level) values (nid, h.lat, h.lon, case when shared then 1 else lv end)
      on conflict (building_id) do nothing;
    if not shared then
      insert into public.world_defs(building_id, kind, level) select nid, d.kind, d.level from public.world_defs d where d.building_id = h.building_id
        on conflict (building_id, kind) do nothing;
    end if;
  end if;
  update public.world_homes set kind = p_kind, unit = nullif(btrim(p_unit),''), kind_set = true, building_id = nid,
    status = case when p_kind = 'residence' then 'home' else status end,
    confirmed_at = case when p_kind = 'residence' and status <> 'home' then now() else confirmed_at end
    where user_id = me;
  return json_build_object('ok',true,'building_id',nid,'msg',
    case p_kind when 'casa' then 'Casa singola salvata' when 'condominio' then 'Condominio salvato: '||coalesce(nullif(btrim(p_unit),''),'') else 'Residence salvato: casa temporanea' end);
end $$;

--
-- Name: world_set_mezzo_vero(text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_set_mezzo_vero(p_mezzo text, p_dot integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); m text;
begin
  if me is null then return json_build_object('ok', false); end if;
  m := case p_mezzo when 'bici' then 'bici' when 'moto' then 'moto' when 'auto' then 'auto' when 'fuori' then 'auto' else 'piedi' end;
  perform public.w_wallet(me);
  update public.world_wallet set caps = jsonb_set(jsonb_set(caps, '{mezzo_vero}', to_jsonb(m)), '{dotazioni}', to_jsonb(least(3, greatest(0, coalesce(p_dot, 0))))) where user_id = me;
  return json_build_object('ok', true, 'mezzo', public.w_mezzo(me));
end $$;

--
-- Name: world_set_realshield(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_set_realshield(p_lvl integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; old int; v int := greatest(0, least(5, coalesce(p_lvl,0)));
begin
  if me is null then return json_build_object('ok',false); end if;
  w := public.w_wallet(me); old := coalesce((w.caps->>'rs')::int, 0);
  if v = old then return json_build_object('ok',true,'rs',old); end if;
  if coalesce((w.caps->>'rs_at')::bigint,0) > extract(epoch from now())::bigint - 6*3600 and v > old then return json_build_object('ok',false,'rs',old,'msg','Lo Scudo si aggiorna ogni 6 ore'); end if;
  update public.world_wallet set caps = jsonb_set(jsonb_set(caps,'{rs}',to_jsonb(v)),'{rs_at}',to_jsonb(extract(epoch from now())::bigint)) where user_id = me;
  return json_build_object('ok',true,'rs',v);
end $$;

--
-- Name: world_sfida_quartiere(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_sfida_quartiere() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); h record; da timestamptz := public.w_settimana(now()); a timestamptz := public.w_settimana(now()) + interval '7 days';
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select lat, lon into h from public.world_homes where user_id = me;
  if h.lat is null then select lat, lon into h from public.world_buildings where owner = me limit 1; end if;
  if h.lat is null then return json_build_object('ok', false, 'msg', 'Ti serve una casa nel mondo per entrare nella sfida del quartiere'); end if;
  return (with v as (
      select hm.user_id, public.w_sfida_punti(hm.user_id, da, a) as punti from public.world_homes hm
      where public.w_km(h.lat, h.lon, hm.lat, hm.lon) <= 10),
    r as (select user_id, punti, rank() over (order by punti desc) as pos from v)
    select json_build_object('ok', true, 'fine', a, 'premi', json_build_array(150, 100, 50),
      'io', (select json_build_object('punti', punti, 'pos', pos) from r where user_id = me),
      'tot', (select count(*) from r),
      'top', (select coalesce(json_agg(json_build_object('user_id', user_id, 'nick', public.w_nick(user_id), 'punti', punti, 'pos', pos, 'io', user_id = me) order by pos, punti desc), '[]'::json)
              from (select * from r where punti > 0 or user_id = me order by pos limit 20) z),
      'ultimo', (select json_build_object('posto', posto, 'mattoni', mattoni) from public.world_sfide_premi where user_id = me and settimana = (da - interval '7 days')::date)));
end $$;

--
-- Name: world_shape_get(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_shape_get(p_k text, p_kind text) RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select case when s.k is null then null
              when s.val is null and s.updated_at < now() - interval '3 days' then null
              else json_build_object('found', s.val is not null, 'val', s.val) end
  from (select 1) x left join public.world_shapes s on s.k = p_k and s.kind = p_kind
  where auth.uid() is not null;
$$;

--
-- Name: world_shape_put(text, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_shape_put(p_k text, p_kind text, p_val jsonb) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
declare me uuid := auth.uid(); n int;
begin
  if me is null then return json_build_object('ok', false); end if;
  if p_kind not in ('geo','bt') or p_k !~ '^-?[0-9]{1,3}\.[0-9]{4,5}_-?[0-9]{1,3}\.[0-9]{4,5}$' then return json_build_object('ok', false, 'msg', 'chiave'); end if;
  if p_val is not null and octet_length(p_val::text) > 40000 then return json_build_object('ok', false, 'msg', 'troppo grande'); end if;
  select count(*) into n from public.world_shapes where by_user = me and updated_at > now() - interval '1 day';
  if n >= 400 then return json_build_object('ok', false, 'msg', 'limite di oggi'); end if;
  insert into public.world_shapes(k, kind, val, by_user, updated_at) values (p_k, p_kind, p_val, me, now())
  on conflict (k, kind) do update set val = excluded.val, by_user = excluded.by_user, updated_at = now()
    -- una forma trovata non viene sostituita da un "non trovato"; si aggiorna se è vecchia di 60 giorni
    where world_shapes.val is null or (excluded.val is not null and (world_shapes.updated_at < now() - interval '60 days'
          or (excluded.val ? 'v' and not world_shapes.val ? 'v')));  -- 067: la forma con civici e casette vicine (v) prende il posto di quella vecchia
  return json_build_object('ok', true);
end $_$;

--
-- Name: world_shout(uuid, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_shout(p_to uuid, p_code integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid();
begin
  if me is null or p_to is null or p_to = me then return json_build_object('ok',false,'msg','Non valido'); end if;
  if p_code < 1 or p_code > 12 then return json_build_object('ok',false,'msg','Frase non valida'); end if;
  if (select count(*) from public.world_shouts where from_u = me and created_at > now() - interval '1 day') >= 30 then return json_build_object('ok',false,'msg','Oggi hai già mandato 30 saluti'); end if;
  if exists (select 1 from public.world_shouts where from_u = me and to_u = p_to and created_at > now() - interval '2 minutes') then return json_build_object('ok',false,'msg','Aspetta un attimo prima di salutarlo di nuovo'); end if;
  insert into public.world_shouts(from_u, to_u, code) values (me, p_to, p_code);
  return json_build_object('ok',true,'msg','Saluto inviato');
end $$;

--
-- Name: world_sped_parti(text, text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_sped_parti(p_kind text, p_nome text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select public.w_sped_avvia(auth.uid(), p_kind, p_nome, p_lat, p_lon, null); $$;

--
-- Name: world_sped_parti_da(text, text, double precision, double precision, bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_sped_parti_da(p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint, p_casa text) RETURNS json
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select public.w_sped_avvia(auth.uid(), p_kind, p_nome, p_lat, p_lon, p_compagno, p_casa); $$;

--
-- Name: world_sped_parti_unita(text, text, double precision, double precision, bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_sped_parti_unita(p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint) RETURNS json
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select public.w_sped_avvia(auth.uid(), p_kind, p_nome, p_lat, p_lon, p_compagno); $$;

--
-- Name: world_sped_raccogli(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_sped_raccogli(p_id bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); x public.world_spedizioni; s public.world_superstite; w public.world_wallet; c jsonb; b int; ko boolean;
  cp public.world_compagni; kq jsonb := public.w_squadra_cfg(); fer numeric := 0;
  l int := 0; f int := 0; k int := 0; e int := 0; xp int; mt int := 0; got json; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD'); g0 int; tes int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into x from public.world_spedizioni where id = p_id and user_id = me for update;
  if x.id is null or x.stato <> 'via' then return json_build_object('ok', false, 'msg', 'Spedizione già raccolta'); end if;
  if x.end_at > now() then return json_build_object('ok', false, 'msg', 'Non è ancora tornato'); end if;
  s := public.w_sup(me); g0 := public.w_grado(s.xp); c := x.calc;
  ko := random() * 100 < x.rischio;
  b := round((c->>'bottino')::int * coalesce((c->>'cap')::numeric, 1)); if ko then b := b / 2; end if;
  case x.kind
    when 'cibo' then f := b;
    when 'legno' then l := b;
    when 'carb' then k := round(b * 0.6);
    when 'farmaco' then f := b / 2; e := case when ko then 1 else 2 end;
    when 'sponsor' then l := b / 2; f := b / 2; k := b / 3;
    else l := b / 3; f := b / 3; k := b / 3;
  end case;
  got := public.w_res(me, l, f, k);
  if e > 0 then perform public.w_en_add(me, e); end if;
  xp := (c->>'xp')::int + case when x.kind = 'sponsor' then 5 else 0 end; if ko then xp := xp / 2; end if;
  perform public.w_xp(me, xp);
  w := public.w_wallet(me); tes := coalesce((w.caps->>('tesori:' || day))::int, 0);
  if random() * 100 < (c->>'tesoro')::int and tes < 5 then
    mt := least(60, 15 + 5 * g0);
    update public.world_wallet set caps = jsonb_set(caps, array['tesori:' || day], to_jsonb(tes + 1)) where user_id = me;
    perform public.w_pay(me, mt, 'Spedizione: tesoro trovato');
  end if;
  update public.world_spedizioni set stato = 'raccolta', avvisato = true,
    esito = jsonb_build_object('ko', ko, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int, 'carb', (got->>'carb')::int, 'energia', e, 'xp', xp, 'mattoni', mt)
    where id = p_id;
  -- 🎒 l'Esploratore torna libero (ed eventualmente ferito se è andata male, secondo w_squadra_cfg.sped_ko_danno)
  if x.compagno_id is not null then
    fer := case when ko then coalesce((kq->>'sped_ko_danno')::numeric, 0) else 0 end;
    update public.world_compagni set sped_id = null, salute = greatest((kq->>'salute_min')::numeric, salute - fer)
     where id = x.compagno_id and sped_id = x.id returning * into cp;
    perform public.w_squadra_letti(me);   -- se nel frattempo aveva perso il letto, ne cerca uno (o se ne va)
  end if;
  s := public.w_sup(me);
  return json_build_object('ok', true, 'ko', ko, 'compagno', x.compagno_id, 'chi', coalesce(cp.nome, x.calc->>'chi'), 'ferita', fer, 'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int, 'carb', (got->>'carb')::int,
    'energia', e, 'xp', xp, 'mattoni', mt, 'grado', public.w_grado(s.xp), 'salito', public.w_grado(s.xp) > g0,
    'msg', case when ko then 'Gli zombie l’hanno inseguito: ha portato a casa metà' else 'Spedizione riuscita' end);
end $$;

--
-- Name: world_squadra_cura(bigint, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_squadra_cura(p_id bigint, p_punti integer DEFAULT NULL::integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); k jsonb := public.w_squadra_cfg(); c public.world_compagni; manca int; punti int; costo int; resta int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_squadra_sistema(me);
  select * into c from public.world_compagni where id = p_id and user_id = me for update;
  if c.id is null then return json_build_object('ok', false, 'msg', 'Compagno non trovato'); end if;
  if c.attacco_id is not null or c.sped_id is not null or c.sfollato then return json_build_object('ok', false, 'msg', 'È fuori in missione: lo curi quando torna'); end if;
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

--
-- Name: world_squadra_info(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_squadra_info() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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
        'salute', round(c.salute, 1), 'in_attacco', c.attacco_id is not null, 'in_sped', c.sped_id is not null, 'sfollato', c.sfollato,
        'cura', ceil((k->>'salute_max')::numeric - c.salute)::int * (k->>'cura_cibo')::int,
        'forza', case c.spec when 'difensore' then round(public.w_comp_val(c.salute, (k->>'forza_difensore')::numeric), 2)
                             when 'combattente' then round(public.w_comp_val(c.salute, (k->>'forza_combattente')::numeric), 2) else 0 end,
        'ferito_fino', null) order by c.id) from public.world_compagni c where c.user_id = me), '[]'::json),
    'case', coalesce((select json_agg(json_build_object('bid', l.bid, 'vera', l.vera, 'letti', (k->>'letti')::int,
        'dormono', (select count(*) from public.world_compagni c where c.user_id = me and c.bid = l.bid),
        'difesa', public.w_squadra_pts(l.bid)) order by l.vera desc, l.bid) from public.w_case_letti(me) l), '[]'::json));
end $$;

--
-- Name: world_squadra_porta(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_squadra_porta(p_n integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_squadra_recluta(bigint, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_squadra_recluta(p_offerta bigint, p_bid text, p_spec text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_squadra_rifiuta(bigint); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_squadra_rifiuta(p_offerta bigint) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid();
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  delete from public.world_reclute where id = p_offerta and user_id = me;
  return json_build_object('ok', true);
end $$;

--
-- Name: world_squadra_specializza(bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_squadra_specializza(p_id bigint, p_spec text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_squadra_sposta(bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_squadra_sposta(p_id bigint, p_bid text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); k jsonb := public.w_squadra_cfg(); c public.world_compagni;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_squadra_sistema(me);
  select * into c from public.world_compagni where id = p_id and user_id = me for update;
  if c.id is null then return json_build_object('ok', false, 'msg', 'Compagno non trovato'); end if;
  if c.attacco_id is not null or c.sped_id is not null or c.sfollato then return json_build_object('ok', false, 'msg', 'È fuori in missione'); end if;
  if c.bid is not distinct from p_bid then return json_build_object('ok', false, 'msg', 'Dorme già lì'); end if;
  if not exists (select 1 from public.w_case_letti(me) l where l.bid = p_bid) then return json_build_object('ok', false, 'msg', 'Non è una tua casa'); end if;
  if (select count(*) from public.world_compagni where user_id = me and bid = p_bid) >= (k->>'letti')::int then
    return json_build_object('ok', false, 'msg', 'Niente letti liberi in quella casa (4 per casa)'); end if;
  update public.world_compagni set bid = p_bid where id = p_id;
  return json_build_object('ok', true, 'msg', '🛏️ Spostato');
end $$;

--
-- Name: world_squadra_tieni(bigint[]); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_squadra_tieni(p_tieni bigint[]) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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
  if exists (select 1 from public.world_compagni c where c.user_id = me and (c.attacco_id is not null or c.sped_id is not null) and not (c.id = any(p_tieni))) then
    return json_build_object('ok', false, 'msg', 'Chi è fuori in missione resta per forza: sceglilo tra quelli da tenere');
  end if;
  for r in select id, nome from public.world_compagni where user_id = me and not (id = any(p_tieni)) order by id loop
    perform public.w_comp_perdi(r.id, 'scelta');
    persi := persi || r.nome;
  end loop;
  perform public.w_squadra_letti(me);
  return json_build_object('ok', true, 'persi', to_jsonb(persi), 'msg', '🛏️ Ora ogni compagno ha un letto');
end $$;

--
-- Name: world_status_extra(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_status_extra() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select json_build_object(
    'shield', public.w_shielded(auth.uid()),
    'shield_days', greatest(0, 14 - coalesce((select floor(extract(epoch from now() - created_at)/86400)::int from auth.users where id = auth.uid()), 99)),
    'boost', public.w_boost(auth.uid()),
    'median', public.w_median_near(auth.uid()),
    'wlevel', public.w_lvl_of(auth.uid()),
    'league', public.w_league(public.w_lvl_of(auth.uid())),
    'houses', (select count(*) from public.world_buildings where owner = auth.uid()));
$$;

--
-- Name: world_sup_abilita(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_sup_abilita(p_k text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); s public.world_superstite; a int; mx int := (public.w_prog_cfg()->>'abil_max')::int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_k not in ('esploratore','resistenza','combattente','cercatore','mercante') then return json_build_object('ok', false, 'msg', 'Abilità sconosciuta'); end if;
  perform public.w_sup_lavori_tick();
  perform public.w_sup(me);
  -- la riga resta bloccata fino alla fine: due richieste insieme non possono usare lo stesso punto
  select * into s from public.world_superstite where user_id = me for update;
  if public.w_punti_liberi(me) <= 0 then return json_build_object('ok', false, 'msg', 'Nessun punto libero: sali di grado con l’esperienza'); end if;
  a := public.w_ab_liv(s.abil, p_k);
  if a >= mx then return json_build_object('ok', false, 'msg', format('Questa abilità è già al massimo (%s)', mx)); end if;
  return public.w_sup_lavoro_secs(me, 'abil', p_k, a + 1,
    (public.w_prog_cfg()->'abil_secs'->>a)::int, jsonb_build_object('legno', (public.w_prog_cfg()->'abil_legno'->>a)::int));
end $$;

--
-- Name: world_sup_crea(text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_sup_crea(p_nome text, p_avatar jsonb) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); n text := btrim(regexp_replace(coalesce(p_nome, ''), '[<>"]', '', 'g'));
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if length(n) < 2 or length(n) > 20 then return json_build_object('ok', false, 'msg', 'Il nome va da 2 a 20 lettere'); end if;
  perform public.w_sup(me);
  update public.world_superstite set nome = n,
    avatar = jsonb_build_object('v', least(greatest(coalesce((p_avatar->>'v')::int, 0), 0), 7), 'c', least(greatest(coalesce((p_avatar->>'c')::int, 0), 0), 5),
                                'a', least(greatest(coalesce((p_avatar->>'a')::int, 0), 0), 5))
    where user_id = me;
  return json_build_object('ok', true, 'msg', '🧑 ' || n || ' è pronto a sopravvivere');
end $$;

--
-- Name: world_sup_equip(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_sup_equip(p_k text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); s public.world_superstite; lv int; req int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_k not in ('zaino','torcia','arma','radio') then return json_build_object('ok', false, 'msg', 'Oggetto sconosciuto'); end if;
  perform public.w_sup_lavori_tick();
  s := public.w_sup(me);
  lv := public.w_eq(s.equip, p_k) + 1;
  if lv > 3 then return json_build_object('ok', false, 'msg', 'È già al livello massimo (3)'); end if;
  req := (public.w_sup_cfg()->'equip_richiesto'->>(lv - 1))::int;
  if public.w_grado(s.xp) < req then return json_build_object('ok', false, 'msg', format('Serve il grado %s', req)); end if;
  return public.w_sup_lavoro_nuovo(me, 'equip', p_k, lv, (public.w_sup_cfg()->'equip_fascia'->>(lv - 1))::int, jsonb_build_object('legno', 30 * lv, 'mattoni', 50 * lv));
end $$;

--
-- Name: world_sup_extra(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_sup_extra() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); s public.world_superstite; w public.world_wallet; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD');
begin
  if me is null then return json_build_object('ok', false); end if;
  s := public.w_sup(me); w := public.w_wallet(me);
  return json_build_object('ok', true, 'bombe', s.bombe, 'scudi', s.scudi, 'energia', s.energia,
    'partite', coalesce((w.caps->>('partite:' || day))::int, 0), 'energia_comprata', coalesce((w.caps->>('energia_comprata:' || day))::int, 0),
    'record', coalesce((select max(uccisi) from public.world_partite where user_id = me), 0));
end $$;

--
-- Name: world_sup_info(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_sup_info() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); kq jsonb := public.w_squadra_cfg(); s public.world_superstite; inv json; g int; gb int; c jsonb := public.w_prog_cfg(); today date := (now() at time zone 'Europe/Rome')::date;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_wallet(me);
  inv := public.w_sup_inviti(me);
  s := public.w_sup(me);
  g := public.w_grado_pieno(s.xp); gb := public.w_grado(s.xp);
  return json_build_object('ok', true,
    'xp', s.xp, 'grado', g, 'grado_benefici', gb, 'grado_max', (c->>'grado_max')::int,
    'xp_da', public.w_grado_xp(g), 'xp_a', case when g >= (c->>'grado_max')::int then null else public.w_grado_xp(g + 1) end,
    'punti', public.w_punti_liberi(me),
    'abil', s.abil, 'equip', s.equip,
    'prog', jsonb_build_object('abil_max', c->'abil_max', 'abil_secs', c->'abil_secs', 'abil_legno', c->'abil_legno', 'esp_bottino', c->'esp_bottino',
              'esp_km', c->'esp_km', 'esp_reclut', c->'esp_reclut', 'res_energia', c->'res_energia', 'res_ric_min', c->'res_ric_min',
              'comb_pct', c->'comb_pct', 'cerc_pct', c->'cerc_pct', 'merc_comm', c->'merc_comm', 'grado_benefici', c->'grado_benefici'),
    'energia', s.energia, 'energia_max', public.w_en_max(s.abil), 'ricarica_min', public.w_en_ric(s.abil),
    'cibo_per_energia', (public.w_en_cfg()->>'cibo_per_energia')::int,
    'prossima_s', case when s.energia >= public.w_en_max(s.abil) then 0
                       else greatest(0, round(extract(epoch from (s.energia_at + make_interval(mins => public.w_en_ric(s.abil)) - now()))))::int end,
    'raggio_km', public.w_sup_raggio(s.xp, s.abil),
    -- 075: spedizioni insieme = Esploratori reclutati + 1 (il superstite principale); la Radio accorcia la durata
    'max_sped', 1 + (select count(*) from public.world_compagni c where c.user_id = me and c.spec = 'esploratore'),
    'radio', public.w_eq(s.equip, 'radio'), 'radio_pct', (kq->>'radio_pct')::int,
    'unita', (select json_agg(u0.u order by u0.o, u0.id) from (
        select 0 as o, 0::bigint as id, json_build_object('tipo', 'io', 'nome', coalesce(nullif(s.nome, ''), 'Il tuo superstite'),
          'libero', not exists (select 1 from public.world_spedizioni z where z.user_id = me and z.stato = 'via' and z.unita = 'io'),
          'end_at', (select z.end_at from public.world_spedizioni z where z.user_id = me and z.stato = 'via' and z.unita = 'io' limit 1),
          'sped', (select z.id from public.world_spedizioni z where z.user_id = me and z.stato = 'via' and z.unita = 'io' limit 1)) as u
        union all
        select 1, c.id, json_build_object('tipo', 'compagno', 'id', c.id, 'nome', c.nome, 'bid', c.bid, 'salute', round(c.salute, 1),
          'vera', exists (select 1 from public.world_homes h where h.user_id = me and h.building_id = c.bid and h.status in ('home','pending')),
          'cura', ceil((kq->>'salute_max')::numeric - c.salute)::int * (kq->>'cura_cibo')::int,
          'stato', case when c.sped_id is not null then 'in_sped' when c.attacco_id is not null or c.sfollato then 'fuori'
                        when c.bid is null then 'senza_letto' when c.salute < (kq->>'esploratore_salute_partenza')::numeric then 'ferito' else 'libero' end,
          'end_at', (select z.end_at from public.world_spedizioni z where z.id = c.sped_id), 'sped', c.sped_id,
          'lat', (select q.lat from public.w_casa_pt(me, c.bid) q), 'lon', (select q.lon from public.w_casa_pt(me, c.bid) q))
        from public.world_compagni c where c.user_id = me and c.spec = 'esploratore') u0(o, id, u)),
    'serie', case when s.serie_day >= today - 1 then s.serie else 0 end,
    'serie_oggi', coalesce(s.serie_day = today, false),
    'share_oggi', coalesce(s.share_day = today, false),
    'inviti', inv,
    'notte', extract(hour from now() at time zone 'Europe/Rome') >= 20 or extract(hour from now() at time zone 'Europe/Rome') < 7,
    'spedizioni', (select coalesce(json_agg(json_build_object('id', x.id, 'kind', x.kind, 'nome', x.nome, 'lat', x.lat, 'lon', x.lon, 'km', x.km,
                     'start_at', x.start_at, 'end_at', x.end_at, 'rischio', x.rischio, 'stato', x.stato, 'esito', x.esito,
                     'unita', x.unita, 'compagno', x.compagno_id, 'chi', x.calc->>'chi', 'radio', x.radio, 'durata_base', x.durata_base,
                     'casa', x.casa, 'casa_lat', x.casa_lat, 'casa_lon', x.casa_lon, 'casa_nome', x.casa_nome, 'cassa', x.calc->>'cassa') order by x.o, x.end_at desc), '[]'::json)
                   from (select a.*, 0 as o from public.world_spedizioni a where a.user_id = me and a.stato = 'via'
                         union all
                         select y.*, 1 from (select * from public.world_spedizioni b where b.user_id = me and b.stato <> 'via' and b.end_at > now() - interval '24 hours'
                                             order by b.end_at desc limit 8) y) x));
end $$;

--
-- Name: world_sup_potenzia(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_sup_potenzia(p_stat text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); s public.world_superstite; g int; prossimo int; req int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_stat not in ('vita','forza','difesa','agilita') then return json_build_object('ok', false, 'msg', 'Statistica sconosciuta'); end if;
  perform public.w_sup_lavori_tick();
  s := public.w_sup(me); g := public.w_grado(s.xp);
  prossimo := coalesce((s.stat->>p_stat)::int, 0) + 1;
  if prossimo > (public.w_sup_cfg()->>'stat_max')::int then return json_build_object('ok', false, 'msg', 'Già al massimo'); end if;
  req := public.w_sup_richiesto(prossimo);
  if g < req then return json_build_object('ok', false, 'msg', format('Serve il grado %s (sei al %s)', req, g)); end if;
  return public.w_sup_lavoro_nuovo(me, 'stat', p_stat, prossimo, prossimo, public.w_sup_costo_stat(prossimo));
end $$;

--
-- Name: world_sup_profilo(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_sup_profilo() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); s public.world_superstite; g int; k jsonb := public.w_sup_cfg();
begin
  if me is null then return json_build_object('ok', false); end if;
  perform public.w_sup_lavori_tick();
  s := public.w_sup(me); g := public.w_grado(s.xp);
  return json_build_object('ok', true, 'nome', s.nome, 'avatar', s.avatar, 'grado', g, 'xp', s.xp, 'xp_da', 50 * (g - 1) * (g - 1), 'xp_a', 50 * g * g,
    'stats', public.w_sup_stats(me), 'stat', s.stat, 'cfg', k, 'ora', now(),
    'prossimi', (select json_object_agg(z, json_build_object('grado', coalesce((s.stat->>z)::int, 0) + 1,
        'richiesto', public.w_sup_richiesto(coalesce((s.stat->>z)::int, 0) + 1), 'secondi', public.w_sup_durata(coalesce((s.stat->>z)::int, 0) + 1),
        'costo', public.w_sup_costo_stat(coalesce((s.stat->>z)::int, 0) + 1), 'beneficio', (k->'stat'->>z)::int,
        'max', coalesce((s.stat->>z)::int, 0) >= (k->>'stat_max')::int))
      from unnest(array['vita','forza','difesa','agilita']) z),
    'lavori', coalesce((select json_agg(json_build_object('id', l.id, 'tipo', l.tipo, 'chiave', l.chiave, 'grado', l.grado, 'inizio', l.inizio, 'fine', l.fine) order by l.fine)
      from public.world_sup_lavori l where l.user_id = me and l.stato = 'lavori'), '[]'::json));
end $$;

--
-- Name: world_sup_serie(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_sup_serie() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); s public.world_superstite; today date := (now() at time zone 'Europe/Rome')::date; n int; g int; mt int := 0;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_wallet(me);
  s := public.w_sup(me);
  if s.serie_day = today then return json_build_object('ok', false, 'msg', 'Premio della serie già preso oggi: torna domani'); end if;
  n := case when s.serie_day = today - 1 then s.serie + 1 else 1 end;
  g := ((n - 1) % 7) + 1;
  update public.world_superstite set serie = n, serie_day = today where user_id = me;
  perform public.w_res(me, 5 * g, 5 * g, 3 * g);
  perform public.w_xp(me, 10 * g);
  perform public.w_en_add(me, case when g = 7 then 3 else 1 end);
  if g = 7 then mt := 50; perform public.w_pay(me, 50, 'Serie di 7 giorni'); end if;
  return json_build_object('ok', true, 'serie', n, 'giorno', g, 'legno', 5 * g, 'cibo', 5 * g, 'carb', 3 * g, 'xp', 10 * g,
    'energia', case when g = 7 then 3 else 1 end, 'mattoni', mt);
end $$;

--
-- Name: world_sup_share(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_sup_share(p_dove text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); s public.world_superstite; today date := (now() at time zone 'Europe/Rome')::date;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  s := public.w_sup(me);
  if s.share_day = today then return json_build_object('ok', false, 'msg', 'Grazie! Il premio della condivisione è uno al giorno'); end if;
  update public.world_superstite set share_day = today where user_id = me;
  perform public.w_xp(me, 20);
  perform public.w_en_add(me, 1);
  return json_build_object('ok', true, 'xp', 20, 'energia', 1, 'msg', 'Grazie per la condivisione: ⭐ +20 e ⚡ +1');
end $$;

--
-- Name: world_team_bonus(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_team_bonus() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with n as (select public.w_slot_id(public.w_next_slot(now())) as id),
  al as (select a.u from public.w_allies_of(auth.uid()) a(u)),
  pr as (select al.u from al, n join public.world_wallet w on true where w.user_id = al.u and coalesce((w.caps->>('prep:'||n.id))::int,0) = 1)
  select json_build_object(
    'coinq', coalesce((select json_agg(public.w_nick(al.u)) from al where public.w_coinq(auth.uid(), al.u)), '[]'::json),
    'coinq_prep', (select count(*) from pr where public.w_coinq(auth.uid(), pr.u)),
    'allies', (select count(*) from al),
    'allies_prep', (select count(*) from pr),
    'shields_in', (select count(*) from public.world_shields s, n where s.target = auth.uid() and s.slot_id = n.id),
    'shields_out', coalesce((select json_agg(s.target) from public.world_shields s, n where s.giver = auth.uid() and s.slot_id = n.id), '[]'::json));
$$;

--
-- Name: world_threats(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_threats() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select public.w_threats_of(auth.uid());
$$;

--
-- Name: world_trade(text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_trade(p_kind text, p_n integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD');
  have int; done int; m int; n int; bon int;
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  if p_kind not in ('legno','cibo','carb') then return json_build_object('ok',false,'msg','Risorsa sconosciuta'); end if;
  w := public.w_wallet(me);
  have := case p_kind when 'legno' then w.legno when 'cibo' then w.cibo else w.carb end;
  done := coalesce((w.caps->>('mercato:'||day))::int,0);
  n := (least(greatest(coalesce(p_n,0),0), have) / 20) * 20;
  m := least(n / 2, 100 - done); n := m * 2;
  if n <= 0 then return json_build_object('ok',false,'msg', case when done >= 100 then 'Oggi hai già scambiato il massimo (100 Mattoni)' else 'Servono almeno 20 di quella risorsa' end); end if;
  update public.world_wallet set
    legno = legno - case when p_kind = 'legno' then n else 0 end,
    cibo  = cibo  - case when p_kind = 'cibo'  then n else 0 end,
    carb  = carb  - case when p_kind = 'carb'  then n else 0 end,
    caps = jsonb_set(caps, array['mercato:'||day], to_jsonb(done + m))
    where user_id = me;
  perform public.w_pay(me, m, 'Mercato: risorse scambiate');
  bon := (m / 10) * public.w_ab(coalesce((select abil from public.world_superstite where user_id = me), '{}'::jsonb), 'mercante');
  if bon > 0 then perform public.w_pay(me, bon, 'Mercante: bonus dello scambio'); end if;
  return json_build_object('ok',true,'dato',n,'mattoni',m + bon,'bonus',bon,'mercato_left',100 - done - m);
end $$;

--
-- Name: world_unita_osm(text, double precision, double precision, integer, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_unita_osm(p_bid text, p_lat double precision, p_lon double precision, p_n integer, p_tipo text, p_membri jsonb) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); bb text; u public.world_unita; m jsonb; la double precision; lo double precision; k int := 0; n int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_lat is null or p_lon is null or p_n is null then return json_build_object('ok', false, 'msg', 'Dati mancanti'); end if;
  bb := public.w_canon(split_part(p_bid, '~', 1), p_lat, p_lon);
  if exists (select 1 from public.world_buildings w where w.building_id = bb and w.owner is not null and position('~' in w.building_id) = 0)
     and not exists (select 1 from public.world_buildings w where w.building_id like bb || '~%') then
    return json_build_object('ok', false, 'msg', 'Casa già comprata intera'); end if;
  select * into u from public.world_unita where world_unita.base = bb;
  if u.fonte = 'abitante' then return json_build_object('ok', true, 'msg', 'Deciso da chi ci abita', 'n', u.n); end if;
  if (select count(*) from public.world_unita x where x.by_user = me and x.at > now() - interval '1 day') >= 40 then
    return json_build_object('ok', false, 'msg', 'limite di oggi'); end if;
  n := least(60, greatest(2, p_n));
  insert into public.world_complessi(base, lat, lon) values (bb, round(p_lat::numeric, 5), round(p_lon::numeric, 5)) on conflict do nothing;
  if jsonb_typeof(p_membri) = 'array' then
    for m in select * from jsonb_array_elements(p_membri) limit 20 loop
      la := round((m->>'lat')::numeric, 5); lo := round((m->>'lon')::numeric, 5);
      continue when la is null or lo is null or public.w_km(la, lo, p_lat, p_lon) > 0.15;
      -- fuori: le case già comprate intere e quelle che sono già di un altro complesso
      continue when exists (select 1 from public.world_buildings w where w.owner is not null and position('~' in w.building_id) = 0
                              and w.lat between la - 0.0001 and la + 0.0001 and w.lon between lo - 0.00014 and lo + 0.00014 and public.w_km(w.lat, w.lon, la, lo) <= 0.006);
      continue when coalesce(public.w_cx_base(la, lo), bb) <> bb;
      insert into public.world_complessi(base, lat, lon) values (bb, la, lo) on conflict do nothing; k := k + 1;
    end loop;
  end if;
  insert into public.world_unita(base, n, fonte, tipo, by_user, at) values (bb, n, 'mappa', coalesce(nullif(p_tipo, ''), 'condominio'), me, now())
    on conflict (base) do update set n = excluded.n, tipo = excluded.tipo, by_user = excluded.by_user, at = now() where world_unita.fonte = 'mappa';
  return json_build_object('ok', true, 'base', bb, 'n', n, 'membri', k + 1);
end $$;

--
-- Name: world_unita_set(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_unita_set(p_n integer) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); h public.world_homes; bb text; u public.world_unita; occ int; ab int; co int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into h from public.world_homes where user_id = me and status in ('home','pending');
  if h.user_id is null then return json_build_object('ok', false, 'msg', 'Prima registra la tua casa'); end if;
  bb := coalesce(public.w_cx_base(h.lat, h.lon), split_part(h.building_id, '#', 1));
  select count(distinct coalesce(nullif(lower(btrim(x.unit)), ''), x.user_id::text)) into ab from public.world_homes x
   where x.status in ('home','pending') and public.w_stesso(x.building_id, x.lat, x.lon, bb, h.lat, h.lon);
  select count(*) into co from public.w_appart(bb) a where a.building_id like bb || '~%';
  occ := ab + co;
  select * into u from public.world_unita where world_unita.base = bb;
  if p_n is null then
    return json_build_object('ok', true, 'base', bb, 'n', coalesce(u.n, (public.w_condo_griglia(bb, h.lat, h.lon)->>'n')::int), 'fonte', coalesce(u.fonte, 'stima'),
      'abitanti', ab, 'comprati', co, 'condo', public.w_condo_edif(bb, h.lat, h.lon));
  end if;
  if p_n < 1 or p_n > 60 then return json_build_object('ok', false, 'msg', 'Scegli un numero da 1 a 60'); end if;
  if p_n < occ then return json_build_object('ok', false, 'msg', format('Qui ci sono già %s case occupate (abitanti e comprate): non puoi scendere sotto', occ)); end if;
  insert into public.world_unita(base, n, fonte, tipo, by_user, at) values (bb, p_n, 'abitante', case when p_n = 1 then 'casa' else coalesce(u.tipo, 'condominio') end, me, now())
    on conflict (base) do update set n = excluded.n, fonte = 'abitante', tipo = excluded.tipo, by_user = me, at = now();
  return json_build_object('ok', true, 'n', p_n, 'msg', case when p_n = 1 then '🏠 Segnata come casa singola' else format('🏘️ Segnato: %s case in questo edificio', p_n) end);
end $$;

--
-- Name: world_upgrade(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_upgrade(p_bid text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); b public.world_buildings; cost int; mine boolean;
begin
  select * into b from public.world_buildings where building_id = p_bid for update;
  mine := coalesce(b.owner = me, false) or exists (select 1 from public.world_homes where user_id = me and building_id = p_bid and status = 'home');
  if me is null or b.building_id is null or not mine then return json_build_object('ok',false,'msg','Non è tua'); end if;
  if b.level >= 5 then return json_build_object('ok',false,'msg','Già al livello massimo'); end if;
  cost := 150 * b.level;
  update public.world_wallet set mattoni = mattoni - cost where user_id = me and mattoni >= cost;
  if not found then return json_build_object('ok',false,'msg','Mattoni insufficienti'); end if;
  update public.world_buildings set level = level + 1, upgrades = upgrades + cost where building_id = p_bid;
  insert into public.world_log(user_id, delta, reason, ref, seen) values (me, -cost, 'Casa potenziata', p_bid, true);
  return json_build_object('ok',true,'msg','Potenziata','level', b.level + 1);
end $$;

--
-- Name: world_view(double precision, double precision, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_view(p_minlat double precision, p_minlon double precision, p_maxlat double precision, p_maxlon double precision) RETURNS TABLE(building_id text, lat double precision, lon double precision, status text, nick text, level integer, residents text, pending boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with me as (select coalesce(auth.uid(), '00000000-0000-0000-0000-000000000000'::uuid) as id),
  hm as (select h.building_id, h.lat, h.lon, h.user_id, h.status,
                public.w_home_known(me.id, h.user_id) as known
         from public.world_homes h, me
         where h.status in ('home','pending') and h.lat between p_minlat - 0.001 and p_maxlat + 0.001 and h.lon between p_minlon - 0.001 and p_maxlon + 0.001),
  pts as (select b.building_id, b.lat, b.lon from public.world_buildings b
            where b.lat between p_minlat and p_maxlat and b.lon between p_minlon and p_maxlon and b.owner is not null
          union select hm.building_id, hm.lat, hm.lon from hm where hm.lat between p_minlat and p_maxlat and hm.lon between p_minlon and p_maxlon)
  select p.building_id, p.lat, p.lon,
    case when exists (select 1 from hm, me where hm.user_id = me.id and (split_part(hm.building_id,'#',1) = split_part(p.building_id,'#',1) or public.w_km(hm.lat,hm.lon,p.lat,p.lon) < 0.025)) then 'myhome'
         when exists (select 1 from hm where split_part(hm.building_id,'#',1) = split_part(p.building_id,'#',1) or public.w_km(hm.lat,hm.lon,p.lat,p.lon) < 0.025) then 'home'
         when bb.owner = (select id from me) then 'mine'
         when bb.owner is not null then 'owned' else 'free' end,
    coalesce(public.w_nick(bb.owner), (select public.w_nick(hm.user_id) from hm, me where hm.known and hm.user_id <> me.id
       and (split_part(hm.building_id,'#',1) = split_part(p.building_id,'#',1) or public.w_km(hm.lat,hm.lon,p.lat,p.lon) < 0.025) limit 1)),
    coalesce(bb.level, 1),
    (select string_agg(distinct public.w_nick(hm.user_id), ', ') from hm, me where hm.known and hm.user_id <> me.id
       and (split_part(hm.building_id,'#',1) = split_part(p.building_id,'#',1) or public.w_km(hm.lat,hm.lon,p.lat,p.lon) < 0.025)),
    coalesce((select bool_and(hm.status = 'pending') from hm where split_part(hm.building_id,'#',1) = split_part(p.building_id,'#',1) or public.w_km(hm.lat,hm.lon,p.lat,p.lon) < 0.025), false)
  from pts p left join public.world_buildings bb on bb.building_id = p.building_id
  limit 800;
$$;

--
-- Name: world_welcome(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_welcome() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet;
begin
  if me is null then return json_build_object('ok',false); end if;
  w := public.w_wallet(me);
  if coalesce((w.caps->>'benvenuto')::int,0) = 1 then return json_build_object('ok',false,'got',0); end if;
  update public.world_wallet set mattoni = mattoni + 300, caps = jsonb_set(caps, '{benvenuto}', '1') where user_id = me;
  insert into public.world_log(user_id, delta, reason, seen) values (me, 300, 'Kit di benvenuto', true);
  return json_build_object('ok',true,'got',300,'shield',public.w_shielded(me));
end $$;

--
-- Name: world_zombie_fine(bigint, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_zombie_fine(p_id bigint, p_vinto boolean) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); l public.world_zombie_lotte; t record; el numeric; v boolean; xp int := 0; q int := 0; mt int := 0; got json; nuovo boolean := false; g0 int; s public.world_superstite;
  z json; prot int := 0;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  select * into l from public.world_zombie_lotte where id = p_id and user_id = me for update;
  if l.id is null or l.fine_at is not null then return json_build_object('ok', false, 'msg', 'Lotta già chiusa'); end if;
  el := extract(epoch from (now() - l.start_at));
  v := coalesce(p_vinto, false) and el >= l.hp * 0.35 and el <= 300;
  select * into t from public.w_zm_tipi() x where x.k = l.tipo;
  update public.world_zombie_lotte set fine_at = now(), vinto = v where id = p_id;
  if v then
    nuovo := not exists (select 1 from public.world_zombie_presi where user_id = me and tipo = l.tipo);
    insert into public.world_zombie_presi(user_id, zid, tipo) values (me, l.zid, l.tipo) on conflict do nothing;
    s := public.w_sup(me); g0 := public.w_grado(s.xp);
    xp := case t.rar when 1 then 8 when 2 then 15 when 3 then 30 else 60 end + case when nuovo then 20 else 0 end;
    q := case t.rar when 1 then 4 when 2 then 7 when 3 then 12 else 20 end;
    got := public.w_res(me, q, q, q / 2); perform public.w_xp(me, xp);
    if t.rar >= 3 then mt := case t.rar when 3 then 10 else 30 end; perform public.w_pay(me, mt, 'Lente: ' || t.nome || ' abbattuto'); end if;
    -- 🛡️ i vicini: chi ha la casa a meno di 200 m dallo zombie riceve la novità (max una ogni 3 ore da te)
    z := public.w_zm_trova(l.zid);
    if z is not null then
      insert into public.world_feed(kind, actor, target, info)
        select distinct 'zm_aiuto', me, hm.user_id, t.ic || ' ' || t.nome || '|' || round(public.w_km((z->>'lat')::float, (z->>'lon')::float, hm.lat, hm.lon) * 1000)
        from public.world_homes hm
        where hm.user_id <> me and public.w_km((z->>'lat')::float, (z->>'lon')::float, hm.lat, hm.lon) < 0.2
          and not exists (select 1 from public.world_feed f where f.kind = 'zm_aiuto' and f.actor = me and f.target = hm.user_id and f.created_at > now() - interval '3 hours');
      get diagnostics prot = row_count;
    end if;
    s := public.w_sup(me);
    return json_build_object('ok', true, 'vinto', true, 'nome', t.nome, 'ic', t.ic, 'rar', t.rar, 'nuovo', nuovo, 'xp', xp, 'protetti', prot,
      'legno', (got->>'legno')::int, 'cibo', (got->>'cibo')::int, 'carb', (got->>'carb')::int, 'mattoni', mt, 'salito', public.w_grado(s.xp) > g0, 'grado', public.w_grado(s.xp));
  end if;
  return json_build_object('ok', true, 'vinto', false, 'nome', t.nome, 'msg', 'È scappato: riprova (resta lì fino alla fine dell’ora)');
end $$;

--
-- Name: world_zombie_lotta(text, double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_zombie_lotta(p_id text, p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); z json; s public.world_superstite; t record; nid bigint; w public.world_wallet; day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD'); n int;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  z := public.w_zm_trova(p_id);
  if z is null or z->>'k' <> 'zombie' then return json_build_object('ok', false, 'msg', 'Questo zombie è sparito'); end if;
  if exists (select 1 from public.world_zombie_presi where user_id = me and zid = p_id) then return json_build_object('ok', false, 'msg', 'L’hai già abbattuto'); end if;
  if p_lat is null or public.w_km(p_lat, p_lon, (z->>'lat')::float, (z->>'lon')::float) > 0.08 then return json_build_object('ok', false, 'msg', 'Avvicinati: devi essere a meno di 80 m'); end if;
  w := public.w_wallet(me); n := coalesce((w.caps->>('lotte:' || day))::int, 0);
  if n >= 40 then return json_build_object('ok', false, 'msg', 'Oggi hai già combattuto 40 volte: riposati'); end if;
  s := public.w_sup(me);
  if s.energia < 1 then return json_build_object('ok', false, 'msg', format('Serve 1 energia: si ricarica da sola (1 ogni %s min)', public.w_en_ric(s.abil))); end if;
  update public.world_superstite set energia = energia - 1, energia_at = case when energia >= public.w_en_max(abil) then now() else energia_at end where user_id = me;
  update public.world_wallet set caps = jsonb_set(caps, array['lotte:' || day], to_jsonb(n + 1)) where user_id = me;
  select * into t from public.w_zm_tipi() x where x.k = z->>'tipo';
  update public.world_zombie_lotte set fine_at = now(), vinto = false where user_id = me and fine_at is null;
  insert into public.world_zombie_lotte(user_id, zid, tipo, hp) values (me, p_id, t.k, t.hp + public.w_grado(s.xp) / 8) returning id into nid;
  return json_build_object('ok', true, 'id', nid, 'tipo', t.k, 'nome', t.nome, 'ic', t.ic, 'rar', t.rar, 'hp', t.hp + public.w_grado(s.xp) / 8,
    'danno', 1 + case when public.w_eq(s.equip,'arma') >= 2 then 1 else 0 end, 'cuori', 3 + public.w_ab(s.abil, 'combattente') / 2);
end $$;

--
-- Name: world_zombie_vicini(double precision, double precision); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_zombie_vicini(p_lat double precision, p_lon double precision) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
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

--
-- Name: world_zombipedia(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.world_zombipedia() RETURNS json
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select json_build_object('tipi', (select json_agg(json_build_object('k', t.k, 'nome', t.nome, 'ic', t.ic, 'rar', t.rar, 'hp', t.hp,
      'presi', (select count(*) from public.world_zombie_presi p where p.user_id = auth.uid() and p.tipo = t.k)) order by t.rar, t.k) from public.w_zm_tipi() t),
    'casse', (select count(*) from public.world_zombie_presi p where p.user_id = auth.uid() and p.tipo = 'cassa')); $$;

--
-- Name: zsh_stats(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.zsh_stats() RETURNS json
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  select json_build_object(
    'utenti', (select count(*) from auth.users),
    'online', (select count(*) from public.profili_pubblici where seen_at > now() - interval '5 minutes'),
    'visibili', (select count(*) from public.profili_pubblici where visibile and lat_r is not null));
$$;

--
-- Name: admins; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.admins (
    user_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now()
);

--
-- Name: coupons; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.coupons (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    code text NOT NULL,
    sponsor_id uuid NOT NULL,
    offer_id uuid,
    user_id uuid,
    created_at timestamp with time zone DEFAULT now(),
    expires_at timestamp with time zone DEFAULT (now() + '7 days'::interval),
    redeemed_at timestamp with time zone,
    amount_eur numeric(10,2)
);

--
-- Name: custom_pois; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.custom_pois (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    cat text NOT NULL,
    address text,
    lat double precision NOT NULL,
    lon double precision NOT NULL,
    phone text,
    website text,
    created_at timestamp with time zone DEFAULT now()
);

--
-- Name: hidden_pois; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.hidden_pois (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    lat double precision,
    lon double precision,
    created_at timestamp with time zone DEFAULT now()
);

--
-- Name: leads; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.leads (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    sponsor_id uuid NOT NULL,
    user_id uuid,
    name text NOT NULL,
    contact text NOT NULL,
    message text,
    consent boolean NOT NULL,
    house_index numeric(3,1),
    status text DEFAULT 'nuovo'::text,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT leads_consent_check CHECK ((consent = true)),
    CONSTRAINT leads_status_check CHECK ((status = ANY (ARRAY['nuovo'::text, 'contattato'::text, 'preventivo'::text, 'vinto'::text, 'perso'::text])))
);

--
-- Name: offers; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.offers (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    sponsor_id uuid NOT NULL,
    title text NOT NULL,
    details text,
    remedy_tags text[],
    active boolean DEFAULT true,
    valid_to date,
    created_at timestamp with time zone DEFAULT now()
);

--
-- Name: poi_reports; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.poi_reports (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    name text NOT NULL,
    lat double precision,
    lon double precision,
    motivo text,
    user_id uuid DEFAULT auth.uid(),
    created_at timestamp with time zone DEFAULT now()
);

--
-- Name: profili_pubblici; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.profili_pubblici (
    user_id uuid NOT NULL,
    nick text NOT NULL,
    lat_r double precision,
    lon_r double precision,
    comune text,
    indice numeric,
    livello integer,
    visibile boolean DEFAULT true,
    seen_at timestamp with time zone DEFAULT now(),
    updated_at timestamp with time zone DEFAULT now(),
    invitato_da text
);

--
-- Name: push_keys; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.push_keys (
    id integer DEFAULT 1 NOT NULL,
    public_key text NOT NULL,
    private_key text NOT NULL,
    cron_secret text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: push_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.push_log (
    slot text NOT NULL,
    kind text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: push_subs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.push_subs (
    endpoint text NOT NULL,
    user_id uuid,
    p256dh text NOT NULL,
    auth text NOT NULL,
    last_feed timestamp with time zone DEFAULT now() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    piazza text DEFAULT 'zona'::text NOT NULL,
    last_chat timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT push_subs_piazza_check CHECK ((piazza = ANY (ARRAY['no'::text, 'zona'::text, 'tutto'::text])))
);

--
-- Name: reviews; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.reviews (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    sponsor_id uuid NOT NULL,
    user_id uuid,
    coupon_id uuid,
    stars integer NOT NULL,
    text text,
    hidden boolean DEFAULT false,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT reviews_stars_check CHECK (((stars >= 1) AND (stars <= 5)))
);

--
-- Name: salvataggi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.salvataggi (
    user_id uuid NOT NULL,
    dati jsonb NOT NULL,
    updated_at timestamp with time zone DEFAULT now()
);

--
-- Name: sponsor_events; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sponsor_events (
    id bigint NOT NULL,
    sponsor_id uuid NOT NULL,
    kind text NOT NULL,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT sponsor_events_kind_check CHECK ((kind = ANY (ARRAY['vista_mappa'::text, 'vista_verdetto'::text, 'vista_gioco'::text, 'scheda'::text, 'chiama'::text, 'whatsapp'::text, 'indicazioni'::text, 'sito'::text, 'codice_creato'::text, 'codice_usato'::text, 'preventivo'::text, 'spedizione'::text, 'visita'::text])))
);

--
-- Name: sponsor_events_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.sponsor_events ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.sponsor_events_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

--
-- Name: sponsor_prezzi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sponsor_prezzi (
    package text NOT NULL,
    nome text NOT NULL,
    prezzo_eur numeric(10,2) NOT NULL,
    mesi integer DEFAULT 12 NOT NULL,
    evidenza boolean DEFAULT false NOT NULL,
    attivo boolean DEFAULT true NOT NULL,
    ordine integer DEFAULT 0 NOT NULL,
    CONSTRAINT sponsor_prezzi_mesi_check CHECK (((mesi >= 1) AND (mesi <= 36))),
    CONSTRAINT sponsor_prezzi_prezzo_eur_check CHECK ((prezzo_eur > (0)::numeric))
);

--
-- Name: sponsor_stats_month; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.sponsor_stats_month WITH (security_invoker='true') AS
 SELECT sponsor_id,
    count(*) FILTER (WHERE (kind ~~ 'vista_%'::text)) AS visualizzazioni,
    count(*) FILTER (WHERE (kind = 'scheda'::text)) AS schede_aperte,
    count(*) FILTER (WHERE (kind = 'codice_creato'::text)) AS codici_creati,
    count(*) FILTER (WHERE (kind = 'codice_usato'::text)) AS codici_usati,
    count(*) FILTER (WHERE (kind = 'preventivo'::text)) AS preventivi,
    count(*) FILTER (WHERE (kind ~~ 'clic_%'::text)) AS contatti
   FROM public.sponsor_events
  WHERE (created_at >= date_trunc('month'::text, now()))
  GROUP BY sponsor_id;

--
-- Name: sponsor_users; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sponsor_users (
    sponsor_id uuid NOT NULL,
    user_id uuid NOT NULL
);

--
-- Name: sponsors; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sponsors (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    slug text NOT NULL,
    name text NOT NULL,
    logo_text text,
    category text NOT NULL,
    package text NOT NULL,
    founder boolean DEFAULT false,
    address text,
    comune text,
    provincia text,
    lat double precision,
    lon double precision,
    phone text,
    whatsapp text,
    website text,
    instagram text,
    facebook text,
    active boolean DEFAULT false,
    valid_from date,
    valid_to date,
    created_at timestamp with time zone DEFAULT now(),
    stato text DEFAULT 'attivo'::text NOT NULL,
    visibility text DEFAULT 'normale'::text NOT NULL,
    google_url text,
    tiktok text,
    orari text,
    descrizione text,
    richiesto_da uuid,
    richiesto_il timestamp with time zone,
    CONSTRAINT sponsors_package_check CHECK ((package = ANY (ARRAY['vetrina'::text, 'vetrina_plus'::text, 'partner_categoria'::text, 'agenzia'::text, 'acchiappa'::text, 'nazionale'::text]))),
    CONSTRAINT sponsors_stato_check CHECK ((stato = ANY (ARRAY['in_attesa'::text, 'attivo'::text, 'rifiutato'::text]))),
    CONSTRAINT sponsors_visibility_check CHECK ((visibility = ANY (ARRAY['nascosto'::text, 'normale'::text, 'evidenza'::text])))
);

--
-- Name: subscriptions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.subscriptions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    sponsor_id uuid NOT NULL,
    package text NOT NULL,
    price_eur numeric(10,2) NOT NULL,
    period text DEFAULT 'annuale'::text,
    starts_on date,
    ends_on date,
    status text DEFAULT 'attivo'::text,
    invoice_ref text,
    stripe_id text,
    created_at timestamp with time zone DEFAULT now(),
    CONSTRAINT subscriptions_status_check CHECK ((status = ANY (ARRAY['attivo'::text, 'scaduto'::text, 'sospeso'::text])))
);

--
-- Name: world_alleanze; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_alleanze (
    id bigint NOT NULL,
    nome text NOT NULL,
    emblema text DEFAULT '🛡️'::text NOT NULL,
    capo uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_alleanze_chat; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_alleanze_chat (
    id bigint NOT NULL,
    alleanza_id bigint NOT NULL,
    user_id uuid NOT NULL,
    body text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_alleanze_chat_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_alleanze_chat_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_alleanze_chat_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_alleanze_chat_id_seq OWNED BY public.world_alleanze_chat.id;

--
-- Name: world_alleanze_domande; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_alleanze_domande (
    id bigint NOT NULL,
    alleanza_id bigint NOT NULL,
    user_id uuid NOT NULL,
    tipo text NOT NULL,
    da uuid,
    votanti uuid[] DEFAULT '{}'::uuid[] NOT NULL,
    si uuid[] DEFAULT '{}'::uuid[] NOT NULL,
    no uuid[] DEFAULT '{}'::uuid[] NOT NULL,
    candidato_ok boolean DEFAULT true NOT NULL,
    stato text DEFAULT 'aperta'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT world_alleanze_domande_stato_check CHECK ((stato = ANY (ARRAY['aperta'::text, 'accettata'::text, 'rifiutata'::text, 'scaduta'::text]))),
    CONSTRAINT world_alleanze_domande_tipo_check CHECK ((tipo = ANY (ARRAY['richiesta'::text, 'invito'::text])))
);

--
-- Name: world_alleanze_domande_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_alleanze_domande_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_alleanze_domande_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_alleanze_domande_id_seq OWNED BY public.world_alleanze_domande.id;

--
-- Name: world_alleanze_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_alleanze_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_alleanze_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_alleanze_id_seq OWNED BY public.world_alleanze.id;

--
-- Name: world_alleanze_membri; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_alleanze_membri (
    user_id uuid NOT NULL,
    alleanza_id bigint NOT NULL,
    dal timestamp with time zone DEFAULT now() NOT NULL,
    lat double precision,
    lon double precision
);

--
-- Name: world_allies; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_allies (
    requester uuid NOT NULL,
    target uuid NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_assalti; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_assalti (
    bid text NOT NULL,
    user_id uuid NOT NULL,
    slot_id text NOT NULL,
    kind text NOT NULL,
    pts integer NOT NULL,
    vittima uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT world_assalti_kind_check CHECK ((kind = ANY (ARRAY['atk'::text, 'aiuto'::text, 'assi'::text, 'gioco'::text])))
);

--
-- Name: world_assalti_esiti; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_assalti_esiti (
    bid text NOT NULL,
    slot_id text NOT NULL,
    held boolean NOT NULL,
    esito text NOT NULL,
    vincitore uuid,
    perdente uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_assedio_partite; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_assedio_partite (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    livello integer NOT NULL,
    start_at timestamp with time zone DEFAULT now() NOT NULL,
    piano jsonb NOT NULL,
    gratis boolean DEFAULT false NOT NULL,
    scudo boolean DEFAULT false NOT NULL,
    bombe integer DEFAULT 0 NOT NULL,
    fine_at timestamp with time zone,
    stelle integer,
    uccisi integer,
    esito jsonb
);

--
-- Name: world_assedio_partite_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_assedio_partite_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_assedio_partite_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_assedio_partite_id_seq OWNED BY public.world_assedio_partite.id;

--
-- Name: world_attacchi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_attacchi (
    id bigint NOT NULL,
    kind text DEFAULT 'pvp'::text NOT NULL,
    attaccante uuid,
    vittima uuid NOT NULL,
    bid text NOT NULL,
    casa_vera boolean NOT NULL,
    lat double precision,
    lon double precision,
    km numeric,
    minuti integer NOT NULL,
    mezzo text,
    forza numeric NOT NULL,
    partenza timestamp with time zone DEFAULT now() NOT NULL,
    impatto timestamp with time zone NOT NULL,
    stato text DEFAULT 'viaggio'::text NOT NULL,
    esito jsonb,
    chiesto timestamp with time zone,
    squadra uuid[],
    raduno_id bigint,
    alleanza_id bigint,
    CONSTRAINT world_attacchi_stato_check CHECK ((stato = ANY (ARRAY['viaggio'::text, 'risolto'::text, 'annullato'::text])))
);

--
-- Name: world_attacchi_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_attacchi_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_attacchi_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_attacchi_id_seq OWNED BY public.world_attacchi.id;

--
-- Name: world_attacchi_rinforzi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_attacchi_rinforzi (
    id bigint NOT NULL,
    attacco_id bigint NOT NULL,
    helper uuid NOT NULL,
    forza numeric NOT NULL,
    km numeric,
    minuti integer NOT NULL,
    mezzo text,
    partenza timestamp with time zone DEFAULT now() NOT NULL,
    arrivo timestamp with time zone NOT NULL
);

--
-- Name: world_attacchi_rinforzi_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_attacchi_rinforzi_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_attacchi_rinforzi_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_attacchi_rinforzi_id_seq OWNED BY public.world_attacchi_rinforzi.id;

--
-- Name: world_attack_given; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_attack_given (
    attacker uuid NOT NULL,
    target uuid NOT NULL,
    slot_id text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    pts integer DEFAULT 8 NOT NULL
);

--
-- Name: world_blocks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_blocks (
    user_id uuid NOT NULL,
    blocked uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_bonus; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_bonus (
    id bigint NOT NULL,
    owner uuid,
    claimant uuid,
    building_id text NOT NULL,
    amount integer NOT NULL,
    due_at timestamp with time zone NOT NULL,
    paid boolean DEFAULT false NOT NULL
);

--
-- Name: world_bonus_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_bonus_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_bonus_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_bonus_id_seq OWNED BY public.world_bonus.id;

--
-- Name: world_boss_colpi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_boss_colpi (
    id bigint NOT NULL,
    boss_id bigint NOT NULL,
    user_id uuid NOT NULL,
    start_at timestamp with time zone DEFAULT now() NOT NULL,
    base integer DEFAULT 1 NOT NULL,
    molt numeric DEFAULT 1 NOT NULL,
    fine_at timestamp with time zone,
    colpi integer,
    danno integer DEFAULT 0 NOT NULL
);

--
-- Name: world_boss_colpi_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_boss_colpi_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_boss_colpi_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_boss_colpi_id_seq OWNED BY public.world_boss_colpi.id;

--
-- Name: world_boss_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_boss_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_boss_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_boss_id_seq OWNED BY public.world_boss.id;

--
-- Name: world_cacce; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_cacce (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    start_at timestamp with time zone DEFAULT now() NOT NULL,
    n integer NOT NULL,
    zombie jsonb NOT NULL,
    uccisi integer,
    fine_at timestamp with time zone,
    esito jsonb
);

--
-- Name: world_cacce_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_cacce_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_cacce_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_cacce_id_seq OWNED BY public.world_cacce.id;

--
-- Name: world_cantieri; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_cantieri (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    bid text NOT NULL,
    home boolean NOT NULL,
    inizio timestamp with time zone DEFAULT now() NOT NULL,
    fine timestamp with time zone NOT NULL,
    legno integer DEFAULT 0 NOT NULL,
    mattoni integer DEFAULT 0 NOT NULL,
    stato text DEFAULT 'lavori'::text NOT NULL,
    tipo text DEFAULT 'ripara'::text NOT NULL,
    def_kind text,
    def_level integer,
    CONSTRAINT world_cantieri_stato_check CHECK ((stato = ANY (ARRAY['lavori'::text, 'finito'::text])))
);

--
-- Name: world_cantieri_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_cantieri_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_cantieri_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_cantieri_id_seq OWNED BY public.world_cantieri.id;

--
-- Name: world_case_nomi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_case_nomi (
    user_id uuid NOT NULL,
    bid text NOT NULL,
    nome text,
    localita text,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_chat; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_chat (
    id bigint NOT NULL,
    room text NOT NULL,
    user_id uuid,
    body text NOT NULL,
    hidden boolean DEFAULT false NOT NULL,
    reports integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT world_chat_body_check CHECK (((char_length(body) >= 1) AND (char_length(body) <= 280)))
);

--
-- Name: world_chat_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_chat_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_chat_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_chat_id_seq OWNED BY public.world_chat.id;

--
-- Name: world_chat_reports; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_chat_reports (
    chat_id bigint NOT NULL,
    reporter uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_compagni; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_compagni (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    nome text NOT NULL,
    bid text,
    fame integer DEFAULT 0 NOT NULL,
    ferito_fino timestamp with time zone,
    attacco_id bigint,
    creato_at timestamp with time zone DEFAULT now() NOT NULL,
    spec text,
    salute numeric(6,3) DEFAULT 100 NOT NULL,
    sfollato boolean DEFAULT false NOT NULL,
    sped_id bigint,
    CONSTRAINT world_compagni_salute_ok CHECK (((salute >= (0)::numeric) AND (salute <= (100)::numeric))),
    CONSTRAINT world_compagni_spec_ok CHECK (((spec IS NULL) OR (spec = ANY (ARRAY['difensore'::text, 'combattente'::text, 'esploratore'::text]))))
);

--
-- Name: world_compagni_bak_074; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_compagni_bak_074 (
    id bigint,
    user_id uuid,
    nome text,
    bid text,
    fame integer,
    ferito_fino timestamp with time zone,
    attacco_id bigint,
    creato_at timestamp with time zone,
    copiato_at timestamp with time zone
);

--
-- Name: world_compagni_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_compagni_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_compagni_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_compagni_id_seq OWNED BY public.world_compagni.id;

--
-- Name: world_compagni_persi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_compagni_persi (
    id bigint NOT NULL,
    compagno_id bigint NOT NULL,
    user_id uuid NOT NULL,
    motivo text NOT NULL,
    dati jsonb NOT NULL,
    at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_compagni_persi_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_compagni_persi_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_compagni_persi_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_compagni_persi_id_seq OWNED BY public.world_compagni_persi.id;

--
-- Name: world_complessi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_complessi (
    base text NOT NULL,
    lat double precision NOT NULL,
    lon double precision NOT NULL
);

--
-- Name: world_condo; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_condo (
    ckey text NOT NULL,
    kind text NOT NULL,
    level integer DEFAULT 0 NOT NULL,
    pot integer DEFAULT 0 NOT NULL,
    CONSTRAINT world_condo_kind_check CHECK ((kind = ANY (ARRAY['portone'::text, 'cancello'::text, 'telecamere'::text])))
);

--
-- Name: world_condo_gifts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_condo_gifts (
    id bigint NOT NULL,
    ckey text NOT NULL,
    kind text NOT NULL,
    user_id uuid,
    amount integer NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_condo_gifts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_condo_gifts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_condo_gifts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_condo_gifts_id_seq OWNED BY public.world_condo_gifts.id;

--
-- Name: world_condo_rifts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_condo_rifts (
    a uuid NOT NULL,
    b uuid NOT NULL,
    b_wants_peace boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_curses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_curses (
    attacker uuid NOT NULL,
    target uuid NOT NULL,
    slot_id text NOT NULL,
    kind text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT world_curses_kind_check CHECK ((kind = ANY (ARRAY['nebbia'::text, 'sabotaggio'::text])))
);

--
-- Name: world_defs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_defs (
    building_id text NOT NULL,
    kind text NOT NULL,
    level integer DEFAULT 0 NOT NULL,
    danno integer DEFAULT 0 NOT NULL,
    CONSTRAINT world_defs_danno_check CHECK (((danno >= 0) AND (danno <= 100))),
    CONSTRAINT world_defs_kind_check CHECK ((kind = ANY (ARRAY['fossato'::text, 'barricate'::text, 'sirena'::text, 'fondamenta'::text, 'fari'::text, 'trappole'::text, 'grate'::text, 'recinto'::text, 'cani'::text, 'pompa'::text])))
);

--
-- Name: world_difar; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_difar (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    start_at timestamp with time zone DEFAULT now() NOT NULL,
    n integer NOT NULL,
    ultimo numeric DEFAULT 0 NOT NULL,
    zombie jsonb NOT NULL,
    fine_at timestamp with time zone,
    uccisi integer,
    vinto boolean
);

--
-- Name: world_difar_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_difar_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_difar_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_difar_id_seq OWNED BY public.world_difar.id;

--
-- Name: world_dm; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_dm (
    id bigint NOT NULL,
    from_u uuid,
    to_u uuid,
    body text NOT NULL,
    read boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    foto text,
    chiave text,
    cancellato boolean DEFAULT false NOT NULL,
    read_at timestamp with time zone,
    CONSTRAINT world_dm_body_check CHECK (((char_length(body) <= 500) AND ((char_length(body) >= 1) OR (foto IS NOT NULL) OR cancellato)))
);

--
-- Name: world_dm_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_dm_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_dm_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_dm_id_seq OWNED BY public.world_dm.id;

--
-- Name: world_errori; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_errori (
    id bigint NOT NULL,
    giorno date DEFAULT ((now() AT TIME ZONE 'Europe/Rome'::text))::date NOT NULL,
    firma text NOT NULL,
    msg text NOT NULL,
    dove text,
    stack text,
    pagina text,
    ver text,
    ua text,
    n integer DEFAULT 1 NOT NULL,
    utenti integer DEFAULT 1 NOT NULL,
    ultimo_uid uuid,
    primo timestamp with time zone DEFAULT now() NOT NULL,
    ultimo timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_errori_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_errori_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_errori_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_errori_id_seq OWNED BY public.world_errori.id;

--
-- Name: world_esplora; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_esplora (
    user_id uuid NOT NULL,
    lat double precision NOT NULL,
    lon double precision NOT NULL,
    at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_esplorazioni; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_esplorazioni (
    user_id uuid NOT NULL,
    posto text NOT NULL,
    ciclo integer NOT NULL,
    at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_eventi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_eventi (
    id bigint NOT NULL,
    kind text NOT NULL,
    nome text NOT NULL,
    lat double precision NOT NULL,
    lon double precision NOT NULL,
    cella text NOT NULL,
    start_at timestamp with time zone DEFAULT now() NOT NULL,
    end_at timestamp with time zone NOT NULL,
    hp integer DEFAULT 0 NOT NULL,
    hp_max integer DEFAULT 0 NOT NULL,
    posti integer DEFAULT 1 NOT NULL,
    sponsor_id uuid,
    stato text DEFAULT 'attivo'::text NOT NULL,
    molt numeric DEFAULT 1 NOT NULL,
    CONSTRAINT world_eventi_kind_check CHECK ((kind = ANY (ARRAY['cassa'::text, 'salva'::text, 'nido'::text, 'sponsor'::text, 'lancio'::text, 'auto'::text, 'farmacia'::text, 'scorta'::text, 'cani'::text, 'orda'::text]))),
    CONSTRAINT world_eventi_stato_check CHECK ((stato = ANY (ARRAY['attivo'::text, 'finito'::text])))
);

--
-- Name: world_eventi_avvisi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_eventi_avvisi (
    user_id uuid NOT NULL,
    evento_id bigint NOT NULL,
    case_n integer DEFAULT 0 NOT NULL,
    vicino_m integer,
    at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_eventi_azioni; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_eventi_azioni (
    evento_id bigint NOT NULL,
    user_id uuid NOT NULL,
    colpi integer DEFAULT 0 NOT NULL,
    danno integer DEFAULT 0 NOT NULL,
    posto integer,
    premio jsonb,
    at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_eventi_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_eventi_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_eventi_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_eventi_id_seq OWNED BY public.world_eventi.id;

--
-- Name: world_excluded; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_excluded (
    building_id text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_favs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_favs (
    user_id uuid NOT NULL,
    fav uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_feed; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_feed (
    id bigint NOT NULL,
    kind text NOT NULL,
    actor uuid,
    target uuid,
    lat double precision,
    lon double precision,
    info text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_feed_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_feed_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_feed_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_feed_id_seq OWNED BY public.world_feed.id;

--
-- Name: world_feed_nascosti; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_feed_nascosti (
    user_id uuid NOT NULL,
    feed_id bigint NOT NULL,
    at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_foto_segnala; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_foto_segnala (
    path text NOT NULL,
    da uuid NOT NULL,
    motivo text,
    at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_foto_tolte; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_foto_tolte (
    path text NOT NULL,
    da uuid,
    auto boolean DEFAULT false NOT NULL,
    at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_gemme_legacy; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_gemme_legacy (
    user_id uuid NOT NULL,
    n integer NOT NULL,
    at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_gemme_mov; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_gemme_mov (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    delta integer NOT NULL,
    saldo integer NOT NULL,
    motivo text NOT NULL,
    ref text,
    chiave text,
    test boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_gemme_mov_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_gemme_mov_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_gemme_mov_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_gemme_mov_id_seq OWNED BY public.world_gemme_mov.id;

--
-- Name: world_gemme_ordini; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_gemme_ordini (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    pacchetto text NOT NULL,
    gemme integer NOT NULL,
    prezzo_cent integer NOT NULL,
    stato text DEFAULT 'creato'::text NOT NULL,
    rif_pagamento text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    pagato_at timestamp with time zone,
    CONSTRAINT world_gemme_ordini_stato_check CHECK ((stato = ANY (ARRAY['creato'::text, 'pagato'::text, 'annullato'::text])))
);

--
-- Name: world_gemme_ordini_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_gemme_ordini_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_gemme_ordini_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_gemme_ordini_id_seq OWNED BY public.world_gemme_ordini.id;

--
-- Name: world_gifts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_gifts (
    id bigint NOT NULL,
    from_u uuid,
    to_u uuid,
    kind text NOT NULL,
    amount integer NOT NULL,
    loan boolean DEFAULT false NOT NULL,
    due_at timestamp with time zone,
    left_due integer DEFAULT 0 NOT NULL,
    claimed boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT world_gifts_amount_check CHECK ((amount > 0))
);

--
-- Name: world_gifts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_gifts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_gifts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_gifts_id_seq OWNED BY public.world_gifts.id;

--
-- Name: world_gruppi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_gruppi (
    id bigint NOT NULL,
    nome text NOT NULL,
    creato_da uuid NOT NULL,
    creato_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT world_gruppi_nome_check CHECK (((char_length(nome) >= 1) AND (char_length(nome) <= 40)))
);

--
-- Name: world_gruppi_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_gruppi_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_gruppi_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_gruppi_id_seq OWNED BY public.world_gruppi.id;

--
-- Name: world_gruppi_membri; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_gruppi_membri (
    gruppo_id bigint NOT NULL,
    user_id uuid NOT NULL,
    dal timestamp with time zone DEFAULT now() NOT NULL,
    letto_fino bigint DEFAULT 0 NOT NULL
);

--
-- Name: world_gruppi_msg; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_gruppi_msg (
    id bigint NOT NULL,
    gruppo_id bigint NOT NULL,
    from_u uuid NOT NULL,
    body text DEFAULT ''::text NOT NULL,
    foto text,
    chiave text,
    cancellato boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT world_gruppi_msg_body_check CHECK ((char_length(body) <= 500))
);

--
-- Name: world_gruppi_msg_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_gruppi_msg_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_gruppi_msg_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_gruppi_msg_id_seq OWNED BY public.world_gruppi_msg.id;

--
-- Name: world_help; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_help (
    user_id uuid NOT NULL,
    slot_id text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_help_given; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_help_given (
    helper uuid NOT NULL,
    target uuid NOT NULL,
    slot_id text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    pts integer DEFAULT 5 NOT NULL
);

--
-- Name: world_homes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_homes (
    user_id uuid NOT NULL,
    building_id text NOT NULL,
    lat double precision NOT NULL,
    lon double precision NOT NULL,
    status text DEFAULT 'pending'::text NOT NULL,
    first_at timestamp with time zone DEFAULT now() NOT NULL,
    confirmed_at timestamp with time zone,
    changed_at timestamp with time zone DEFAULT now() NOT NULL,
    kind text DEFAULT 'casa'::text NOT NULL,
    unit text,
    kind_set boolean DEFAULT false NOT NULL,
    vis text DEFAULT 'alleati'::text NOT NULL,
    presente_at timestamp with time zone DEFAULT now(),
    danno integer DEFAULT 0 NOT NULL,
    CONSTRAINT world_homes_kind_check CHECK ((kind = ANY (ARRAY['casa'::text, 'condominio'::text, 'residence'::text]))),
    CONSTRAINT world_homes_vis_check CHECK ((vis = ANY (ARRAY['tutti'::text, 'alleati'::text])))
);

--
-- Name: world_house_req; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_house_req (
    from_u uuid NOT NULL,
    to_u uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_inf_punti; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_inf_punti (
    user_id uuid NOT NULL,
    posto text NOT NULL,
    lat double precision NOT NULL,
    lon double precision NOT NULL,
    at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_infestazioni; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_infestazioni (
    posto text NOT NULL,
    ciclo integer DEFAULT 0 NOT NULL,
    liberata_at timestamp with time zone,
    liberata_da uuid,
    provviste jsonb,
    prese_at timestamp with time zone,
    prese_da uuid
);

--
-- Name: world_liberate; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_liberate (
    user_id uuid NOT NULL,
    target text NOT NULL,
    at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_log (
    id bigint NOT NULL,
    user_id uuid,
    delta integer NOT NULL,
    reason text NOT NULL,
    ref text,
    seen boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_log_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_log_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_log_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_log_id_seq OWNED BY public.world_log.id;

--
-- Name: world_orde_avvio; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_orde_avvio (
    id integer DEFAULT 1 NOT NULL,
    t timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_orde_esiti; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_orde_esiti (
    slot_id text NOT NULL,
    user_id uuid NOT NULL,
    esito integer DEFAULT 0 NOT NULL,
    scudo boolean DEFAULT false NOT NULL,
    loot jsonb,
    case_cadute jsonb,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_partite; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_partite (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    start_at timestamp with time zone DEFAULT now() NOT NULL,
    vite integer NOT NULL,
    ondate integer NOT NULL,
    gratis boolean DEFAULT false NOT NULL,
    bombe integer DEFAULT 0 NOT NULL,
    scudo boolean DEFAULT false NOT NULL,
    uccisi integer,
    resistita boolean,
    fine_at timestamp with time zone,
    esito jsonb
);

--
-- Name: world_partite_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_partite_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_partite_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_partite_id_seq OWNED BY public.world_partite.id;

--
-- Name: world_pista; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_pista (
    user_id uuid NOT NULL,
    sett text NOT NULL,
    piastrine integer DEFAULT 0 NOT NULL,
    presi integer DEFAULT 0 NOT NULL
);

--
-- Name: world_posizioni; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_posizioni (
    user_id uuid NOT NULL,
    lat double precision NOT NULL,
    lon double precision NOT NULL,
    acc real NOT NULL,
    at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_posti_visite; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_posti_visite (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    chiave text NOT NULL,
    kind text NOT NULL,
    nome text,
    at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_posti_visite_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_posti_visite_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_posti_visite_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_posti_visite_id_seq OWNED BY public.world_posti_visite.id;

--
-- Name: world_pres_defs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_pres_defs (
    presidio_id text NOT NULL,
    kind text NOT NULL,
    level integer DEFAULT 0 NOT NULL,
    CONSTRAINT world_pres_defs_kind_check CHECK ((kind = ANY (ARRAY['mura'::text, 'torretta'::text]))),
    CONSTRAINT world_pres_defs_level_check CHECK (((level >= 0) AND (level <= 3)))
);

--
-- Name: world_presidi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_presidi (
    id text NOT NULL,
    name text NOT NULL,
    kind text NOT NULL,
    lat double precision NOT NULL,
    lon double precision NOT NULL,
    holder uuid,
    held_since timestamp with time zone,
    record integer DEFAULT 0 NOT NULL,
    ultimo_slot text,
    perso_da uuid,
    perso_il timestamp with time zone,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_presidi_guardie; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_presidi_guardie (
    presidio_id text NOT NULL,
    user_id uuid NOT NULL,
    slot_id text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_presidi_tenute; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_presidi_tenute (
    id bigint NOT NULL,
    presidio_id text NOT NULL,
    user_id uuid NOT NULL,
    dal timestamp with time zone DEFAULT now() NOT NULL,
    al timestamp with time zone
);

--
-- Name: world_presidi_tenute_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_presidi_tenute_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_presidi_tenute_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_presidi_tenute_id_seq OWNED BY public.world_presidi_tenute.id;

--
-- Name: world_profilo; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_profilo (
    user_id uuid NOT NULL,
    bio text,
    foto text,
    foto_vis text DEFAULT 'tutti'::text NOT NULL,
    dm_da text DEFAULT 'tutti'::text NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT world_profilo_bio_check CHECK ((char_length(bio) <= 160)),
    CONSTRAINT world_profilo_dm_da_check CHECK ((dm_da = ANY (ARRAY['tutti'::text, 'contatti'::text]))),
    CONSTRAINT world_profilo_foto_vis_check CHECK ((foto_vis = ANY (ARRAY['tutti'::text, 'contatti'::text])))
);

--
-- Name: world_raduni; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_raduni (
    id bigint NOT NULL,
    alleanza_id bigint NOT NULL,
    capo uuid NOT NULL,
    vittima uuid NOT NULL,
    bid text NOT NULL,
    casa_vera boolean NOT NULL,
    lat double precision,
    lon double precision,
    partenza timestamp with time zone NOT NULL,
    stato text DEFAULT 'raduno'::text NOT NULL,
    attacco_id bigint,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT world_raduni_stato_check CHECK ((stato = ANY (ARRAY['raduno'::text, 'partito'::text, 'annullato'::text])))
);

--
-- Name: world_raduni_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_raduni_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_raduni_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_raduni_id_seq OWNED BY public.world_raduni.id;

--
-- Name: world_raduni_membri; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_raduni_membri (
    raduno_id bigint NOT NULL,
    user_id uuid NOT NULL,
    forza numeric NOT NULL,
    mezzo text,
    km numeric,
    minuti integer NOT NULL,
    cibo integer NOT NULL,
    carb integer NOT NULL,
    joined_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_reclute; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_reclute (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    nome text NOT NULL,
    creato_at timestamp with time zone DEFAULT now() NOT NULL,
    scade_at timestamp with time zone NOT NULL
);

--
-- Name: world_reclute_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_reclute_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_reclute_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_reclute_id_seq OWNED BY public.world_reclute.id;

--
-- Name: world_scontri; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_scontri (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    zid text NOT NULL,
    tipo text NOT NULL,
    modo text NOT NULL,
    diff text NOT NULL,
    livello integer NOT NULL,
    zlat double precision NOT NULL,
    zlon double precision NOT NULL,
    km numeric,
    costo jsonb DEFAULT '{}'::jsonb NOT NULL,
    stato text DEFAULT 'pronto'::text NOT NULL,
    creato timestamp with time zone DEFAULT now() NOT NULL,
    arrivo timestamp with time zone DEFAULT now() NOT NULL,
    scade timestamp with time zone NOT NULL,
    inizio timestamp with time zone,
    fine timestamp with time zone,
    stats jsonb,
    zstats jsonb,
    premi jsonb,
    seq integer DEFAULT 1 NOT NULL,
    lista jsonb,
    inc text DEFAULT 'singolo'::text NOT NULL,
    CONSTRAINT world_scontri_diff_check CHECK ((diff = ANY (ARRAY['facile'::text, 'equilibrato'::text, 'difficile'::text]))),
    CONSTRAINT world_scontri_modo_check CHECK ((modo = ANY (ARRAY['persona'::text, 'superstite'::text, 'esplora'::text, 'guardiano'::text]))),
    CONSTRAINT world_scontri_stato_check CHECK ((stato = ANY (ARRAY['viaggio'::text, 'pronto'::text, 'lotta'::text, 'vinto'::text, 'perso'::text, 'abbandonato'::text, 'scaduto'::text])))
);

--
-- Name: world_scontri_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_scontri_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_scontri_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_scontri_id_seq OWNED BY public.world_scontri.id;

--
-- Name: world_sfide_fatte; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_sfide_fatte (
    settimana date NOT NULL,
    fatto_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_sfide_premi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_sfide_premi (
    settimana date NOT NULL,
    user_id uuid NOT NULL,
    posto integer NOT NULL,
    punti integer NOT NULL,
    mattoni integer NOT NULL
);

--
-- Name: world_shapes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_shapes (
    k text NOT NULL,
    kind text NOT NULL,
    val jsonb,
    by_user uuid DEFAULT auth.uid(),
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT world_shapes_kind_check CHECK ((kind = ANY (ARRAY['geo'::text, 'bt'::text])))
);

--
-- Name: world_shields; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_shields (
    giver uuid NOT NULL,
    target uuid NOT NULL,
    slot_id text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_shouts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_shouts (
    id bigint NOT NULL,
    from_u uuid,
    to_u uuid,
    code integer NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_shouts_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_shouts_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_shouts_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_shouts_id_seq OWNED BY public.world_shouts.id;

--
-- Name: world_spedizioni; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_spedizioni (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    kind text NOT NULL,
    nome text,
    lat double precision NOT NULL,
    lon double precision NOT NULL,
    km numeric NOT NULL,
    start_at timestamp with time zone DEFAULT now() NOT NULL,
    end_at timestamp with time zone NOT NULL,
    rischio integer NOT NULL,
    energia integer NOT NULL,
    calc jsonb DEFAULT '{}'::jsonb NOT NULL,
    stato text DEFAULT 'via'::text NOT NULL,
    esito jsonb,
    avvisato boolean DEFAULT false NOT NULL,
    unita text,
    compagno_id bigint,
    casa text,
    radio integer DEFAULT 0 NOT NULL,
    durata_base integer,
    casa_lat double precision,
    casa_lon double precision,
    casa_nome text,
    CONSTRAINT world_spedizioni_kind_check CHECK ((kind = ANY (ARRAY['cibo'::text, 'legno'::text, 'carb'::text, 'farmaco'::text, 'misto'::text, 'sponsor'::text]))),
    CONSTRAINT world_spedizioni_stato_check CHECK ((stato = ANY (ARRAY['via'::text, 'raccolta'::text]))),
    CONSTRAINT world_spedizioni_unita_ok CHECK (((unita IS NULL) OR (unita = ANY (ARRAY['io'::text, 'compagno'::text, 'vecchia'::text]))))
);

--
-- Name: world_spedizioni_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_spedizioni_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_spedizioni_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_spedizioni_id_seq OWNED BY public.world_spedizioni.id;

--
-- Name: world_squadra; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_squadra (
    user_id uuid NOT NULL,
    pasto date DEFAULT CURRENT_DATE NOT NULL,
    porta integer DEFAULT 0 NOT NULL,
    porta_at timestamp with time zone,
    via text[] DEFAULT '{}'::text[] NOT NULL,
    persi jsonb DEFAULT '[]'::jsonb NOT NULL
);

--
-- Name: world_sup_lavori; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_sup_lavori (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    tipo text NOT NULL,
    chiave text NOT NULL,
    grado integer NOT NULL,
    inizio timestamp with time zone DEFAULT now() NOT NULL,
    fine timestamp with time zone NOT NULL,
    costo jsonb DEFAULT '{}'::jsonb NOT NULL,
    stato text DEFAULT 'lavori'::text NOT NULL,
    CONSTRAINT world_sup_lavori_stato_check CHECK ((stato = ANY (ARRAY['lavori'::text, 'finito'::text]))),
    CONSTRAINT world_sup_lavori_tipo_check CHECK ((tipo = ANY (ARRAY['stat'::text, 'abil'::text, 'equip'::text])))
);

--
-- Name: world_sup_lavori_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_sup_lavori_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_sup_lavori_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_sup_lavori_id_seq OWNED BY public.world_sup_lavori.id;

--
-- Name: world_terrain; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_terrain (
    building_id text NOT NULL,
    elev double precision,
    slope double precision DEFAULT 0 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_unita; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_unita (
    base text NOT NULL,
    n integer NOT NULL,
    fonte text NOT NULL,
    tipo text DEFAULT 'condominio'::text NOT NULL,
    by_user uuid,
    at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT world_unita_fonte_check CHECK ((fonte = ANY (ARRAY['mappa'::text, 'abitante'::text]))),
    CONSTRAINT world_unita_n_check CHECK (((n >= 1) AND (n <= 120)))
);

--
-- Name: world_wx; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_wx (
    building_id text NOT NULL,
    slot_id text NOT NULL,
    ev text DEFAULT 'calma'::text NOT NULL,
    code integer,
    temp double precision,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_zombie_feriti; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_zombie_feriti (
    user_id uuid NOT NULL,
    zid text NOT NULL,
    vita integer NOT NULL,
    at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_zombie_lotte; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_zombie_lotte (
    id bigint NOT NULL,
    user_id uuid NOT NULL,
    zid text NOT NULL,
    tipo text NOT NULL,
    hp integer NOT NULL,
    start_at timestamp with time zone DEFAULT now() NOT NULL,
    fine_at timestamp with time zone,
    vinto boolean
);

--
-- Name: world_zombie_lotte_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.world_zombie_lotte_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: world_zombie_lotte_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.world_zombie_lotte_id_seq OWNED BY public.world_zombie_lotte.id;

--
-- Name: world_zombie_presi; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.world_zombie_presi (
    user_id uuid NOT NULL,
    zid text NOT NULL,
    tipo text NOT NULL,
    at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: world_alleanze id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_alleanze ALTER COLUMN id SET DEFAULT nextval('public.world_alleanze_id_seq'::regclass);

--
-- Name: world_alleanze_chat id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_alleanze_chat ALTER COLUMN id SET DEFAULT nextval('public.world_alleanze_chat_id_seq'::regclass);

--
-- Name: world_alleanze_domande id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_alleanze_domande ALTER COLUMN id SET DEFAULT nextval('public.world_alleanze_domande_id_seq'::regclass);

--
-- Name: world_assedio_partite id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_assedio_partite ALTER COLUMN id SET DEFAULT nextval('public.world_assedio_partite_id_seq'::regclass);

--
-- Name: world_attacchi id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_attacchi ALTER COLUMN id SET DEFAULT nextval('public.world_attacchi_id_seq'::regclass);

--
-- Name: world_attacchi_rinforzi id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_attacchi_rinforzi ALTER COLUMN id SET DEFAULT nextval('public.world_attacchi_rinforzi_id_seq'::regclass);

--
-- Name: world_bonus id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_bonus ALTER COLUMN id SET DEFAULT nextval('public.world_bonus_id_seq'::regclass);

--
-- Name: world_boss id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_boss ALTER COLUMN id SET DEFAULT nextval('public.world_boss_id_seq'::regclass);

--
-- Name: world_boss_colpi id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_boss_colpi ALTER COLUMN id SET DEFAULT nextval('public.world_boss_colpi_id_seq'::regclass);

--
-- Name: world_cacce id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_cacce ALTER COLUMN id SET DEFAULT nextval('public.world_cacce_id_seq'::regclass);

--
-- Name: world_cantieri id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_cantieri ALTER COLUMN id SET DEFAULT nextval('public.world_cantieri_id_seq'::regclass);

--
-- Name: world_chat id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_chat ALTER COLUMN id SET DEFAULT nextval('public.world_chat_id_seq'::regclass);

--
-- Name: world_compagni id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_compagni ALTER COLUMN id SET DEFAULT nextval('public.world_compagni_id_seq'::regclass);

--
-- Name: world_compagni_persi id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_compagni_persi ALTER COLUMN id SET DEFAULT nextval('public.world_compagni_persi_id_seq'::regclass);

--
-- Name: world_condo_gifts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_condo_gifts ALTER COLUMN id SET DEFAULT nextval('public.world_condo_gifts_id_seq'::regclass);

--
-- Name: world_difar id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_difar ALTER COLUMN id SET DEFAULT nextval('public.world_difar_id_seq'::regclass);

--
-- Name: world_dm id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_dm ALTER COLUMN id SET DEFAULT nextval('public.world_dm_id_seq'::regclass);

--
-- Name: world_errori id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_errori ALTER COLUMN id SET DEFAULT nextval('public.world_errori_id_seq'::regclass);

--
-- Name: world_eventi id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_eventi ALTER COLUMN id SET DEFAULT nextval('public.world_eventi_id_seq'::regclass);

--
-- Name: world_feed id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_feed ALTER COLUMN id SET DEFAULT nextval('public.world_feed_id_seq'::regclass);

--
-- Name: world_gemme_mov id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gemme_mov ALTER COLUMN id SET DEFAULT nextval('public.world_gemme_mov_id_seq'::regclass);

--
-- Name: world_gemme_ordini id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gemme_ordini ALTER COLUMN id SET DEFAULT nextval('public.world_gemme_ordini_id_seq'::regclass);

--
-- Name: world_gifts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gifts ALTER COLUMN id SET DEFAULT nextval('public.world_gifts_id_seq'::regclass);

--
-- Name: world_gruppi id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gruppi ALTER COLUMN id SET DEFAULT nextval('public.world_gruppi_id_seq'::regclass);

--
-- Name: world_gruppi_msg id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gruppi_msg ALTER COLUMN id SET DEFAULT nextval('public.world_gruppi_msg_id_seq'::regclass);

--
-- Name: world_log id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_log ALTER COLUMN id SET DEFAULT nextval('public.world_log_id_seq'::regclass);

--
-- Name: world_partite id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_partite ALTER COLUMN id SET DEFAULT nextval('public.world_partite_id_seq'::regclass);

--
-- Name: world_posti_visite id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_posti_visite ALTER COLUMN id SET DEFAULT nextval('public.world_posti_visite_id_seq'::regclass);

--
-- Name: world_presidi_tenute id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_presidi_tenute ALTER COLUMN id SET DEFAULT nextval('public.world_presidi_tenute_id_seq'::regclass);

--
-- Name: world_raduni id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_raduni ALTER COLUMN id SET DEFAULT nextval('public.world_raduni_id_seq'::regclass);

--
-- Name: world_reclute id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_reclute ALTER COLUMN id SET DEFAULT nextval('public.world_reclute_id_seq'::regclass);

--
-- Name: world_scontri id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_scontri ALTER COLUMN id SET DEFAULT nextval('public.world_scontri_id_seq'::regclass);

--
-- Name: world_shouts id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_shouts ALTER COLUMN id SET DEFAULT nextval('public.world_shouts_id_seq'::regclass);

--
-- Name: world_spedizioni id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_spedizioni ALTER COLUMN id SET DEFAULT nextval('public.world_spedizioni_id_seq'::regclass);

--
-- Name: world_sup_lavori id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_sup_lavori ALTER COLUMN id SET DEFAULT nextval('public.world_sup_lavori_id_seq'::regclass);

--
-- Name: world_zombie_lotte id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_zombie_lotte ALTER COLUMN id SET DEFAULT nextval('public.world_zombie_lotte_id_seq'::regclass);

--
-- Name: admins admins_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.admins
    ADD CONSTRAINT admins_pkey PRIMARY KEY (user_id);

--
-- Name: coupons coupons_code_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupons
    ADD CONSTRAINT coupons_code_key UNIQUE (code);

--
-- Name: coupons coupons_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupons
    ADD CONSTRAINT coupons_pkey PRIMARY KEY (id);

--
-- Name: custom_pois custom_pois_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.custom_pois
    ADD CONSTRAINT custom_pois_pkey PRIMARY KEY (id);

--
-- Name: hidden_pois hidden_pois_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.hidden_pois
    ADD CONSTRAINT hidden_pois_pkey PRIMARY KEY (id);

--
-- Name: leads leads_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leads
    ADD CONSTRAINT leads_pkey PRIMARY KEY (id);

--
-- Name: offers offers_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.offers
    ADD CONSTRAINT offers_pkey PRIMARY KEY (id);

--
-- Name: poi_reports poi_reports_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.poi_reports
    ADD CONSTRAINT poi_reports_pkey PRIMARY KEY (id);

--
-- Name: profili_pubblici profili_pubblici_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profili_pubblici
    ADD CONSTRAINT profili_pubblici_pkey PRIMARY KEY (user_id);

--
-- Name: push_keys push_keys_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.push_keys
    ADD CONSTRAINT push_keys_pkey PRIMARY KEY (id);

--
-- Name: push_log push_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.push_log
    ADD CONSTRAINT push_log_pkey PRIMARY KEY (slot, kind);

--
-- Name: push_subs push_subs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.push_subs
    ADD CONSTRAINT push_subs_pkey PRIMARY KEY (endpoint);

--
-- Name: reviews reviews_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reviews
    ADD CONSTRAINT reviews_pkey PRIMARY KEY (id);

--
-- Name: salvataggi salvataggi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.salvataggi
    ADD CONSTRAINT salvataggi_pkey PRIMARY KEY (user_id);

--
-- Name: sponsor_events sponsor_events_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sponsor_events
    ADD CONSTRAINT sponsor_events_pkey PRIMARY KEY (id);

--
-- Name: sponsor_prezzi sponsor_prezzi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sponsor_prezzi
    ADD CONSTRAINT sponsor_prezzi_pkey PRIMARY KEY (package);

--
-- Name: sponsor_users sponsor_users_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sponsor_users
    ADD CONSTRAINT sponsor_users_pkey PRIMARY KEY (sponsor_id, user_id);

--
-- Name: sponsors sponsors_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sponsors
    ADD CONSTRAINT sponsors_pkey PRIMARY KEY (id);

--
-- Name: sponsors sponsors_slug_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sponsors
    ADD CONSTRAINT sponsors_slug_key UNIQUE (slug);

--
-- Name: subscriptions subscriptions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscriptions
    ADD CONSTRAINT subscriptions_pkey PRIMARY KEY (id);

--
-- Name: world_alleanze_chat world_alleanze_chat_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_alleanze_chat
    ADD CONSTRAINT world_alleanze_chat_pkey PRIMARY KEY (id);

--
-- Name: world_alleanze_domande world_alleanze_domande_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_alleanze_domande
    ADD CONSTRAINT world_alleanze_domande_pkey PRIMARY KEY (id);

--
-- Name: world_alleanze_membri world_alleanze_membri_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_alleanze_membri
    ADD CONSTRAINT world_alleanze_membri_pkey PRIMARY KEY (user_id, alleanza_id);

--
-- Name: world_alleanze world_alleanze_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_alleanze
    ADD CONSTRAINT world_alleanze_pkey PRIMARY KEY (id);

--
-- Name: world_allies world_allies_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_allies
    ADD CONSTRAINT world_allies_pkey PRIMARY KEY (requester, target);

--
-- Name: world_assalti_esiti world_assalti_esiti_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_assalti_esiti
    ADD CONSTRAINT world_assalti_esiti_pkey PRIMARY KEY (bid, slot_id);

--
-- Name: world_assalti world_assalti_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_assalti
    ADD CONSTRAINT world_assalti_pkey PRIMARY KEY (bid, user_id, slot_id, kind);

--
-- Name: world_assedio_partite world_assedio_partite_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_assedio_partite
    ADD CONSTRAINT world_assedio_partite_pkey PRIMARY KEY (id);

--
-- Name: world_assedio world_assedio_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_assedio
    ADD CONSTRAINT world_assedio_pkey PRIMARY KEY (user_id);

--
-- Name: world_attacchi world_attacchi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_attacchi
    ADD CONSTRAINT world_attacchi_pkey PRIMARY KEY (id);

--
-- Name: world_attacchi_rinforzi world_attacchi_rinforzi_attacco_id_helper_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_attacchi_rinforzi
    ADD CONSTRAINT world_attacchi_rinforzi_attacco_id_helper_key UNIQUE (attacco_id, helper);

--
-- Name: world_attacchi_rinforzi world_attacchi_rinforzi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_attacchi_rinforzi
    ADD CONSTRAINT world_attacchi_rinforzi_pkey PRIMARY KEY (id);

--
-- Name: world_attack_given world_attack_given_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_attack_given
    ADD CONSTRAINT world_attack_given_pkey PRIMARY KEY (attacker, target, slot_id);

--
-- Name: world_blocks world_blocks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_blocks
    ADD CONSTRAINT world_blocks_pkey PRIMARY KEY (user_id, blocked);

--
-- Name: world_bonus world_bonus_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_bonus
    ADD CONSTRAINT world_bonus_pkey PRIMARY KEY (id);

--
-- Name: world_boss world_boss_cella_settimana_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_boss
    ADD CONSTRAINT world_boss_cella_settimana_key UNIQUE (cella, settimana);

--
-- Name: world_boss_colpi world_boss_colpi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_boss_colpi
    ADD CONSTRAINT world_boss_colpi_pkey PRIMARY KEY (id);

--
-- Name: world_boss world_boss_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_boss
    ADD CONSTRAINT world_boss_pkey PRIMARY KEY (id);

--
-- Name: world_buildings world_buildings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_buildings
    ADD CONSTRAINT world_buildings_pkey PRIMARY KEY (building_id);

--
-- Name: world_cacce world_cacce_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_cacce
    ADD CONSTRAINT world_cacce_pkey PRIMARY KEY (id);

--
-- Name: world_cantieri world_cantieri_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_cantieri
    ADD CONSTRAINT world_cantieri_pkey PRIMARY KEY (id);

--
-- Name: world_case_nomi world_case_nomi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_case_nomi
    ADD CONSTRAINT world_case_nomi_pkey PRIMARY KEY (user_id, bid);

--
-- Name: world_chat world_chat_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_chat
    ADD CONSTRAINT world_chat_pkey PRIMARY KEY (id);

--
-- Name: world_chat_reports world_chat_reports_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_chat_reports
    ADD CONSTRAINT world_chat_reports_pkey PRIMARY KEY (chat_id, reporter);

--
-- Name: world_compagni_persi world_compagni_persi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_compagni_persi
    ADD CONSTRAINT world_compagni_persi_pkey PRIMARY KEY (id);

--
-- Name: world_compagni world_compagni_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_compagni
    ADD CONSTRAINT world_compagni_pkey PRIMARY KEY (id);

--
-- Name: world_complessi world_complessi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_complessi
    ADD CONSTRAINT world_complessi_pkey PRIMARY KEY (base, lat, lon);

--
-- Name: world_condo_gifts world_condo_gifts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_condo_gifts
    ADD CONSTRAINT world_condo_gifts_pkey PRIMARY KEY (id);

--
-- Name: world_condo world_condo_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_condo
    ADD CONSTRAINT world_condo_pkey PRIMARY KEY (ckey, kind);

--
-- Name: world_condo_rifts world_condo_rifts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_condo_rifts
    ADD CONSTRAINT world_condo_rifts_pkey PRIMARY KEY (a, b);

--
-- Name: world_curses world_curses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_curses
    ADD CONSTRAINT world_curses_pkey PRIMARY KEY (attacker, target, slot_id, kind);

--
-- Name: world_defs world_defs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_defs
    ADD CONSTRAINT world_defs_pkey PRIMARY KEY (building_id, kind);

--
-- Name: world_difar world_difar_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_difar
    ADD CONSTRAINT world_difar_pkey PRIMARY KEY (id);

--
-- Name: world_dm world_dm_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_dm
    ADD CONSTRAINT world_dm_pkey PRIMARY KEY (id);

--
-- Name: world_errori world_errori_giorno_firma_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_errori
    ADD CONSTRAINT world_errori_giorno_firma_key UNIQUE (giorno, firma);

--
-- Name: world_errori world_errori_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_errori
    ADD CONSTRAINT world_errori_pkey PRIMARY KEY (id);

--
-- Name: world_esplora world_esplora_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_esplora
    ADD CONSTRAINT world_esplora_pkey PRIMARY KEY (user_id);

--
-- Name: world_esplorazioni world_esplorazioni_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_esplorazioni
    ADD CONSTRAINT world_esplorazioni_pkey PRIMARY KEY (user_id, posto);

--
-- Name: world_eventi_avvisi world_eventi_avvisi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_eventi_avvisi
    ADD CONSTRAINT world_eventi_avvisi_pkey PRIMARY KEY (user_id, evento_id);

--
-- Name: world_eventi_azioni world_eventi_azioni_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_eventi_azioni
    ADD CONSTRAINT world_eventi_azioni_pkey PRIMARY KEY (evento_id, user_id);

--
-- Name: world_eventi world_eventi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_eventi
    ADD CONSTRAINT world_eventi_pkey PRIMARY KEY (id);

--
-- Name: world_excluded world_excluded_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_excluded
    ADD CONSTRAINT world_excluded_pkey PRIMARY KEY (building_id);

--
-- Name: world_favs world_favs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_favs
    ADD CONSTRAINT world_favs_pkey PRIMARY KEY (user_id, fav);

--
-- Name: world_feed_nascosti world_feed_nascosti_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_feed_nascosti
    ADD CONSTRAINT world_feed_nascosti_pkey PRIMARY KEY (user_id, feed_id);

--
-- Name: world_feed world_feed_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_feed
    ADD CONSTRAINT world_feed_pkey PRIMARY KEY (id);

--
-- Name: world_foto_segnala world_foto_segnala_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_foto_segnala
    ADD CONSTRAINT world_foto_segnala_pkey PRIMARY KEY (path, da);

--
-- Name: world_foto_tolte world_foto_tolte_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_foto_tolte
    ADD CONSTRAINT world_foto_tolte_pkey PRIMARY KEY (path);

--
-- Name: world_gemme_legacy world_gemme_legacy_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gemme_legacy
    ADD CONSTRAINT world_gemme_legacy_pkey PRIMARY KEY (user_id);

--
-- Name: world_gemme_mov world_gemme_mov_chiave_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gemme_mov
    ADD CONSTRAINT world_gemme_mov_chiave_key UNIQUE (chiave);

--
-- Name: world_gemme_mov world_gemme_mov_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gemme_mov
    ADD CONSTRAINT world_gemme_mov_pkey PRIMARY KEY (id);

--
-- Name: world_gemme_ordini world_gemme_ordini_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gemme_ordini
    ADD CONSTRAINT world_gemme_ordini_pkey PRIMARY KEY (id);

--
-- Name: world_gemme_ordini world_gemme_ordini_rif_pagamento_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gemme_ordini
    ADD CONSTRAINT world_gemme_ordini_rif_pagamento_key UNIQUE (rif_pagamento);

--
-- Name: world_gifts world_gifts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gifts
    ADD CONSTRAINT world_gifts_pkey PRIMARY KEY (id);

--
-- Name: world_gruppi_membri world_gruppi_membri_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gruppi_membri
    ADD CONSTRAINT world_gruppi_membri_pkey PRIMARY KEY (gruppo_id, user_id);

--
-- Name: world_gruppi_msg world_gruppi_msg_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gruppi_msg
    ADD CONSTRAINT world_gruppi_msg_pkey PRIMARY KEY (id);

--
-- Name: world_gruppi world_gruppi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gruppi
    ADD CONSTRAINT world_gruppi_pkey PRIMARY KEY (id);

--
-- Name: world_help_given world_help_given_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_help_given
    ADD CONSTRAINT world_help_given_pkey PRIMARY KEY (helper, target, slot_id);

--
-- Name: world_help world_help_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_help
    ADD CONSTRAINT world_help_pkey PRIMARY KEY (user_id, slot_id);

--
-- Name: world_homes world_homes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_homes
    ADD CONSTRAINT world_homes_pkey PRIMARY KEY (user_id);

--
-- Name: world_house_req world_house_req_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_house_req
    ADD CONSTRAINT world_house_req_pkey PRIMARY KEY (from_u, to_u);

--
-- Name: world_inf_punti world_inf_punti_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_inf_punti
    ADD CONSTRAINT world_inf_punti_pkey PRIMARY KEY (user_id, posto);

--
-- Name: world_infestazioni world_infestazioni_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_infestazioni
    ADD CONSTRAINT world_infestazioni_pkey PRIMARY KEY (posto);

--
-- Name: world_liberate world_liberate_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_liberate
    ADD CONSTRAINT world_liberate_pkey PRIMARY KEY (user_id, target);

--
-- Name: world_log world_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_log
    ADD CONSTRAINT world_log_pkey PRIMARY KEY (id);

--
-- Name: world_orde_avvio world_orde_avvio_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_orde_avvio
    ADD CONSTRAINT world_orde_avvio_pkey PRIMARY KEY (id);

--
-- Name: world_orde_esiti world_orde_esiti_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_orde_esiti
    ADD CONSTRAINT world_orde_esiti_pkey PRIMARY KEY (slot_id, user_id);

--
-- Name: world_partite world_partite_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_partite
    ADD CONSTRAINT world_partite_pkey PRIMARY KEY (id);

--
-- Name: world_pista world_pista_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_pista
    ADD CONSTRAINT world_pista_pkey PRIMARY KEY (user_id, sett);

--
-- Name: world_posizioni world_posizioni_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_posizioni
    ADD CONSTRAINT world_posizioni_pkey PRIMARY KEY (user_id);

--
-- Name: world_posti_visite world_posti_visite_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_posti_visite
    ADD CONSTRAINT world_posti_visite_pkey PRIMARY KEY (id);

--
-- Name: world_pres_defs world_pres_defs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_pres_defs
    ADD CONSTRAINT world_pres_defs_pkey PRIMARY KEY (presidio_id, kind);

--
-- Name: world_presidi_guardie world_presidi_guardie_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_presidi_guardie
    ADD CONSTRAINT world_presidi_guardie_pkey PRIMARY KEY (presidio_id, slot_id, user_id);

--
-- Name: world_presidi world_presidi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_presidi
    ADD CONSTRAINT world_presidi_pkey PRIMARY KEY (id);

--
-- Name: world_presidi_tenute world_presidi_tenute_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_presidi_tenute
    ADD CONSTRAINT world_presidi_tenute_pkey PRIMARY KEY (id);

--
-- Name: world_profilo world_profilo_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_profilo
    ADD CONSTRAINT world_profilo_pkey PRIMARY KEY (user_id);

--
-- Name: world_raduni_membri world_raduni_membri_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_raduni_membri
    ADD CONSTRAINT world_raduni_membri_pkey PRIMARY KEY (raduno_id, user_id);

--
-- Name: world_raduni world_raduni_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_raduni
    ADD CONSTRAINT world_raduni_pkey PRIMARY KEY (id);

--
-- Name: world_reclute world_reclute_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_reclute
    ADD CONSTRAINT world_reclute_pkey PRIMARY KEY (id);

--
-- Name: world_scontri world_scontri_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_scontri
    ADD CONSTRAINT world_scontri_pkey PRIMARY KEY (id);

--
-- Name: world_sfide_fatte world_sfide_fatte_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_sfide_fatte
    ADD CONSTRAINT world_sfide_fatte_pkey PRIMARY KEY (settimana);

--
-- Name: world_sfide_premi world_sfide_premi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_sfide_premi
    ADD CONSTRAINT world_sfide_premi_pkey PRIMARY KEY (settimana, user_id);

--
-- Name: world_shapes world_shapes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_shapes
    ADD CONSTRAINT world_shapes_pkey PRIMARY KEY (k, kind);

--
-- Name: world_shields world_shields_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_shields
    ADD CONSTRAINT world_shields_pkey PRIMARY KEY (giver, target, slot_id);

--
-- Name: world_shouts world_shouts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_shouts
    ADD CONSTRAINT world_shouts_pkey PRIMARY KEY (id);

--
-- Name: world_spedizioni world_spedizioni_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_spedizioni
    ADD CONSTRAINT world_spedizioni_pkey PRIMARY KEY (id);

--
-- Name: world_squadra world_squadra_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_squadra
    ADD CONSTRAINT world_squadra_pkey PRIMARY KEY (user_id);

--
-- Name: world_sup_lavori world_sup_lavori_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_sup_lavori
    ADD CONSTRAINT world_sup_lavori_pkey PRIMARY KEY (id);

--
-- Name: world_superstite world_superstite_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_superstite
    ADD CONSTRAINT world_superstite_pkey PRIMARY KEY (user_id);

--
-- Name: world_terrain world_terrain_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_terrain
    ADD CONSTRAINT world_terrain_pkey PRIMARY KEY (building_id);

--
-- Name: world_unita world_unita_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_unita
    ADD CONSTRAINT world_unita_pkey PRIMARY KEY (base);

--
-- Name: world_wallet world_wallet_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_wallet
    ADD CONSTRAINT world_wallet_pkey PRIMARY KEY (user_id);

--
-- Name: world_wx world_wx_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_wx
    ADD CONSTRAINT world_wx_pkey PRIMARY KEY (building_id, slot_id);

--
-- Name: world_zombie_feriti world_zombie_feriti_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_zombie_feriti
    ADD CONSTRAINT world_zombie_feriti_pkey PRIMARY KEY (user_id, zid);

--
-- Name: world_zombie_lotte world_zombie_lotte_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_zombie_lotte
    ADD CONSTRAINT world_zombie_lotte_pkey PRIMARY KEY (id);

--
-- Name: world_zombie_presi world_zombie_presi_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_zombie_presi
    ADD CONSTRAINT world_zombie_presi_pkey PRIMARY KEY (user_id, zid);

--
-- Name: world_alleanze_chat_a; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_alleanze_chat_a ON public.world_alleanze_chat USING btree (alleanza_id, id);

--
-- Name: world_alleanze_domande_a; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_alleanze_domande_a ON public.world_alleanze_domande USING btree (alleanza_id, stato);

--
-- Name: world_alleanze_membri_a; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_alleanze_membri_a ON public.world_alleanze_membri USING btree (alleanza_id);

--
-- Name: world_alleanze_membri_u; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_alleanze_membri_u ON public.world_alleanze_membri USING btree (user_id);

--
-- Name: world_alleanze_nome; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX world_alleanze_nome ON public.world_alleanze USING btree (lower(nome));

--
-- Name: world_assalti_slot; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_assalti_slot ON public.world_assalti USING btree (slot_id, kind);

--
-- Name: world_assedio_partite_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_assedio_partite_user ON public.world_assedio_partite USING btree (user_id, start_at DESC);

--
-- Name: world_attacchi_att; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_attacchi_att ON public.world_attacchi USING btree (attaccante, partenza DESC);

--
-- Name: world_attacchi_rinforzi_helper; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_attacchi_rinforzi_helper ON public.world_attacchi_rinforzi USING btree (helper, partenza DESC);

--
-- Name: world_attacchi_stato; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_attacchi_stato ON public.world_attacchi USING btree (stato, impatto);

--
-- Name: world_attacchi_vittima; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_attacchi_vittima ON public.world_attacchi USING btree (vittima, partenza DESC);

--
-- Name: world_b_owner; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_b_owner ON public.world_buildings USING btree (owner);

--
-- Name: world_b_pos; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_b_pos ON public.world_buildings USING btree (lat, lon);

--
-- Name: world_boss_colpi_boss; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_boss_colpi_boss ON public.world_boss_colpi USING btree (boss_id, user_id);

--
-- Name: world_boss_colpi_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_boss_colpi_user ON public.world_boss_colpi USING btree (user_id, start_at DESC);

--
-- Name: world_cacce_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_cacce_user ON public.world_cacce USING btree (user_id, start_at DESC);

--
-- Name: world_cantieri_stato; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_cantieri_stato ON public.world_cantieri USING btree (stato, fine);

--
-- Name: world_cantieri_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_cantieri_user ON public.world_cantieri USING btree (user_id, stato);

--
-- Name: world_chat_room; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_chat_room ON public.world_chat USING btree (room, id DESC);

--
-- Name: world_compagni_bid; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_compagni_bid ON public.world_compagni USING btree (bid);

--
-- Name: world_compagni_persi_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_compagni_persi_user ON public.world_compagni_persi USING btree (user_id);

--
-- Name: world_compagni_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_compagni_user ON public.world_compagni USING btree (user_id);

--
-- Name: world_complessi_pos; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_complessi_pos ON public.world_complessi USING btree (lat, lon);

--
-- Name: world_difar_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_difar_user ON public.world_difar USING btree (user_id, start_at DESC);

--
-- Name: world_dm_chiave; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX world_dm_chiave ON public.world_dm USING btree (from_u, chiave) WHERE (chiave IS NOT NULL);

--
-- Name: world_dm_pair; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_dm_pair ON public.world_dm USING btree (LEAST(from_u, to_u), GREATEST(from_u, to_u), id DESC);

--
-- Name: world_dm_to; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_dm_to ON public.world_dm USING btree (to_u, read);

--
-- Name: world_errori_giorno; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_errori_giorno ON public.world_errori USING btree (giorno DESC);

--
-- Name: world_eventi_attivi; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_eventi_attivi ON public.world_eventi USING btree (stato, end_at);

--
-- Name: world_eventi_cella; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_eventi_cella ON public.world_eventi USING btree (cella, start_at DESC);

--
-- Name: world_feed_t; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_feed_t ON public.world_feed USING btree (created_at DESC);

--
-- Name: world_feed_tg; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_feed_tg ON public.world_feed USING btree (target, created_at DESC);

--
-- Name: world_gemme_mov_u; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_gemme_mov_u ON public.world_gemme_mov USING btree (user_id, created_at DESC);

--
-- Name: world_gifts_from; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_gifts_from ON public.world_gifts USING btree (from_u);

--
-- Name: world_gifts_to; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_gifts_to ON public.world_gifts USING btree (to_u, claimed);

--
-- Name: world_gruppi_membri_u; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_gruppi_membri_u ON public.world_gruppi_membri USING btree (user_id);

--
-- Name: world_gruppi_msg_chiave; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX world_gruppi_msg_chiave ON public.world_gruppi_msg USING btree (from_u, chiave) WHERE (chiave IS NOT NULL);

--
-- Name: world_gruppi_msg_g; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_gruppi_msg_g ON public.world_gruppi_msg USING btree (gruppo_id, id DESC);

--
-- Name: world_h_b; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_h_b ON public.world_homes USING btree (building_id, status);

--
-- Name: world_log_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_log_user ON public.world_log USING btree (user_id, seen);

--
-- Name: world_orde_esiti_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_orde_esiti_user ON public.world_orde_esiti USING btree (user_id, created_at DESC);

--
-- Name: world_partite_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_partite_user ON public.world_partite USING btree (user_id, start_at DESC);

--
-- Name: world_posti_visite_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_posti_visite_user ON public.world_posti_visite USING btree (user_id, at DESC);

--
-- Name: world_presidi_holder; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_presidi_holder ON public.world_presidi USING btree (holder);

--
-- Name: world_presidi_lat; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_presidi_lat ON public.world_presidi USING btree (lat, lon);

--
-- Name: world_presidi_tenute_p; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_presidi_tenute_p ON public.world_presidi_tenute USING btree (presidio_id, dal);

--
-- Name: world_raduni_membri_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_raduni_membri_user ON public.world_raduni_membri USING btree (user_id, joined_at DESC);

--
-- Name: world_raduni_stato; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_raduni_stato ON public.world_raduni USING btree (stato, partenza);

--
-- Name: world_reclute_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_reclute_user ON public.world_reclute USING btree (user_id);

--
-- Name: world_scontri_u; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_scontri_u ON public.world_scontri USING btree (user_id, stato);

--
-- Name: world_scontri_zid; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX world_scontri_zid ON public.world_scontri USING btree (user_id, zid);

--
-- Name: world_spedizioni_comp_una; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX world_spedizioni_comp_una ON public.world_spedizioni USING btree (compagno_id) WHERE ((stato = 'via'::text) AND (compagno_id IS NOT NULL));

--
-- Name: world_spedizioni_io_una; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX world_spedizioni_io_una ON public.world_spedizioni USING btree (user_id) WHERE ((stato = 'via'::text) AND (unita = 'io'::text));

--
-- Name: world_spedizioni_tick; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_spedizioni_tick ON public.world_spedizioni USING btree (end_at) WHERE ((stato = 'via'::text) AND (NOT avvisato));

--
-- Name: world_spedizioni_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_spedizioni_user ON public.world_spedizioni USING btree (user_id, stato);

--
-- Name: world_spedizioni_via; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_spedizioni_via ON public.world_spedizioni USING btree (user_id) WHERE (stato = 'via'::text);

--
-- Name: world_sup_lavori_u; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_sup_lavori_u ON public.world_sup_lavori USING btree (user_id, stato);

--
-- Name: world_sup_lavori_uno; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX world_sup_lavori_uno ON public.world_sup_lavori USING btree (user_id, tipo, chiave) WHERE (stato = 'lavori'::text);

--
-- Name: world_zombie_lotte_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_zombie_lotte_user ON public.world_zombie_lotte USING btree (user_id, start_at DESC);

--
-- Name: world_zombie_presi_tipo; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX world_zombie_presi_tipo ON public.world_zombie_presi USING btree (user_id, tipo);

--
-- Name: profili_pubblici profili_invite_join; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER profili_invite_join AFTER INSERT OR UPDATE OF invitato_da ON public.profili_pubblici FOR EACH ROW EXECUTE FUNCTION public.w_tr_invite_join();

--
-- Name: profili_pubblici profili_pos_casa; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER profili_pos_casa BEFORE INSERT OR UPDATE OF lat_r, lon_r ON public.profili_pubblici FOR EACH ROW EXECUTE FUNCTION public.w_tr_pos_casa();

--
-- Name: sponsors sponsors_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER sponsors_guard BEFORE UPDATE ON public.sponsors FOR EACH ROW EXECUTE FUNCTION public.sponsors_guard();

--
-- Name: world_dm tr_dm; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER tr_dm AFTER INSERT ON public.world_dm FOR EACH ROW EXECUTE FUNCTION public.w_tr_dm();

--
-- Name: world_allies tr_feed; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER tr_feed AFTER INSERT OR UPDATE ON public.world_allies FOR EACH ROW EXECUTE FUNCTION public.w_tr_feed();

--
-- Name: world_attack_given tr_feed; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER tr_feed AFTER INSERT ON public.world_attack_given FOR EACH ROW EXECUTE FUNCTION public.w_tr_feed();

--
-- Name: world_buildings tr_feed; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER tr_feed AFTER INSERT OR UPDATE ON public.world_buildings FOR EACH ROW EXECUTE FUNCTION public.w_tr_feed();

--
-- Name: world_curses tr_feed; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER tr_feed AFTER INSERT ON public.world_curses FOR EACH ROW EXECUTE FUNCTION public.w_tr_feed();

--
-- Name: world_gifts tr_feed; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER tr_feed AFTER INSERT ON public.world_gifts FOR EACH ROW EXECUTE FUNCTION public.w_tr_feed();

--
-- Name: world_help tr_feed; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER tr_feed AFTER INSERT ON public.world_help FOR EACH ROW EXECUTE FUNCTION public.w_tr_feed();

--
-- Name: world_help_given tr_feed; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER tr_feed AFTER INSERT ON public.world_help_given FOR EACH ROW EXECUTE FUNCTION public.w_tr_feed();

--
-- Name: world_homes tr_feed; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER tr_feed AFTER INSERT OR UPDATE ON public.world_homes FOR EACH ROW EXECUTE FUNCTION public.w_tr_feed();

--
-- Name: world_shields tr_feed; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER tr_feed AFTER INSERT ON public.world_shields FOR EACH ROW EXECUTE FUNCTION public.w_tr_feed();

--
-- Name: world_shouts tr_feed; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER tr_feed AFTER INSERT ON public.world_shouts FOR EACH ROW EXECUTE FUNCTION public.w_tr_feed();

--
-- Name: world_attacchi world_attacchi_feriti; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER world_attacchi_feriti BEFORE UPDATE OF stato ON public.world_attacchi FOR EACH ROW EXECUTE FUNCTION public.w_tr_att_feriti();

--
-- Name: world_attacchi world_attacchi_integ; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER world_attacchi_integ BEFORE UPDATE OF stato ON public.world_attacchi FOR EACH ROW EXECUTE FUNCTION public.w_attacchi_integ();

--
-- Name: world_attacchi world_attacchi_squadra; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER world_attacchi_squadra BEFORE INSERT ON public.world_attacchi FOR EACH ROW EXECUTE FUNCTION public.w_tr_att_squadra();

--
-- Name: world_attacchi world_attacchi_squadra_fine; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER world_attacchi_squadra_fine AFTER UPDATE OF stato ON public.world_attacchi FOR EACH ROW EXECUTE FUNCTION public.w_tr_att_fine();

--
-- Name: world_buildings world_buildings_letti; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER world_buildings_letti AFTER DELETE OR UPDATE OF owner ON public.world_buildings FOR EACH ROW EXECUTE FUNCTION public.w_tr_letti_casa();

--
-- Name: world_eventi_azioni world_eventi_salvato; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER world_eventi_salvato AFTER INSERT ON public.world_eventi_azioni FOR EACH ROW EXECUTE FUNCTION public.w_tr_salvato();

--
-- Name: world_feed world_feed_push; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER world_feed_push AFTER INSERT ON public.world_feed FOR EACH ROW EXECUTE FUNCTION public.w_tr_feed_push();

--
-- Name: world_gruppi_msg world_gruppi_msg_avviso; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER world_gruppi_msg_avviso AFTER INSERT ON public.world_gruppi_msg FOR EACH ROW EXECUTE FUNCTION public.w_tr_gruppo_msg();

--
-- Name: world_homes world_homes_pos; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER world_homes_pos AFTER INSERT OR UPDATE OF lat, lon, status ON public.world_homes FOR EACH ROW EXECUTE FUNCTION public.w_tr_casa_pos();

--
-- Name: world_orde_esiti world_orde_feriti; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER world_orde_feriti AFTER INSERT ON public.world_orde_esiti FOR EACH ROW EXECUTE FUNCTION public.w_tr_orda_feriti();

--
-- Name: admins admins_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.admins
    ADD CONSTRAINT admins_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: coupons coupons_offer_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupons
    ADD CONSTRAINT coupons_offer_id_fkey FOREIGN KEY (offer_id) REFERENCES public.offers(id) ON DELETE SET NULL;

--
-- Name: coupons coupons_sponsor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupons
    ADD CONSTRAINT coupons_sponsor_id_fkey FOREIGN KEY (sponsor_id) REFERENCES public.sponsors(id) ON DELETE CASCADE;

--
-- Name: coupons coupons_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coupons
    ADD CONSTRAINT coupons_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE SET NULL;

--
-- Name: leads leads_sponsor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leads
    ADD CONSTRAINT leads_sponsor_id_fkey FOREIGN KEY (sponsor_id) REFERENCES public.sponsors(id) ON DELETE CASCADE;

--
-- Name: leads leads_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.leads
    ADD CONSTRAINT leads_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE SET NULL;

--
-- Name: offers offers_sponsor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.offers
    ADD CONSTRAINT offers_sponsor_id_fkey FOREIGN KEY (sponsor_id) REFERENCES public.sponsors(id) ON DELETE CASCADE;

--
-- Name: poi_reports poi_reports_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.poi_reports
    ADD CONSTRAINT poi_reports_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE SET NULL;

--
-- Name: profili_pubblici profili_pubblici_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profili_pubblici
    ADD CONSTRAINT profili_pubblici_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: push_subs push_subs_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.push_subs
    ADD CONSTRAINT push_subs_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: reviews reviews_coupon_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reviews
    ADD CONSTRAINT reviews_coupon_id_fkey FOREIGN KEY (coupon_id) REFERENCES public.coupons(id);

--
-- Name: reviews reviews_sponsor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reviews
    ADD CONSTRAINT reviews_sponsor_id_fkey FOREIGN KEY (sponsor_id) REFERENCES public.sponsors(id) ON DELETE CASCADE;

--
-- Name: reviews reviews_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reviews
    ADD CONSTRAINT reviews_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE SET NULL;

--
-- Name: salvataggi salvataggi_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.salvataggi
    ADD CONSTRAINT salvataggi_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: sponsor_events sponsor_events_sponsor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sponsor_events
    ADD CONSTRAINT sponsor_events_sponsor_id_fkey FOREIGN KEY (sponsor_id) REFERENCES public.sponsors(id) ON DELETE CASCADE;

--
-- Name: sponsor_users sponsor_users_sponsor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sponsor_users
    ADD CONSTRAINT sponsor_users_sponsor_id_fkey FOREIGN KEY (sponsor_id) REFERENCES public.sponsors(id) ON DELETE CASCADE;

--
-- Name: sponsor_users sponsor_users_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sponsor_users
    ADD CONSTRAINT sponsor_users_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: subscriptions subscriptions_sponsor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.subscriptions
    ADD CONSTRAINT subscriptions_sponsor_id_fkey FOREIGN KEY (sponsor_id) REFERENCES public.sponsors(id) ON DELETE CASCADE;

--
-- Name: world_alleanze_chat world_alleanze_chat_alleanza_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_alleanze_chat
    ADD CONSTRAINT world_alleanze_chat_alleanza_id_fkey FOREIGN KEY (alleanza_id) REFERENCES public.world_alleanze(id) ON DELETE CASCADE;

--
-- Name: world_alleanze_domande world_alleanze_domande_alleanza_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_alleanze_domande
    ADD CONSTRAINT world_alleanze_domande_alleanza_id_fkey FOREIGN KEY (alleanza_id) REFERENCES public.world_alleanze(id) ON DELETE CASCADE;

--
-- Name: world_alleanze_membri world_alleanze_membri_alleanza_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_alleanze_membri
    ADD CONSTRAINT world_alleanze_membri_alleanza_id_fkey FOREIGN KEY (alleanza_id) REFERENCES public.world_alleanze(id) ON DELETE CASCADE;

--
-- Name: world_allies world_allies_requester_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_allies
    ADD CONSTRAINT world_allies_requester_fkey FOREIGN KEY (requester) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_allies world_allies_target_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_allies
    ADD CONSTRAINT world_allies_target_fkey FOREIGN KEY (target) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_assedio_partite world_assedio_partite_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_assedio_partite
    ADD CONSTRAINT world_assedio_partite_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_assedio world_assedio_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_assedio
    ADD CONSTRAINT world_assedio_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_attacchi world_attacchi_attaccante_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_attacchi
    ADD CONSTRAINT world_attacchi_attaccante_fkey FOREIGN KEY (attaccante) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_attacchi_rinforzi world_attacchi_rinforzi_attacco_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_attacchi_rinforzi
    ADD CONSTRAINT world_attacchi_rinforzi_attacco_id_fkey FOREIGN KEY (attacco_id) REFERENCES public.world_attacchi(id) ON DELETE CASCADE;

--
-- Name: world_attacchi_rinforzi world_attacchi_rinforzi_helper_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_attacchi_rinforzi
    ADD CONSTRAINT world_attacchi_rinforzi_helper_fkey FOREIGN KEY (helper) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_attacchi world_attacchi_vittima_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_attacchi
    ADD CONSTRAINT world_attacchi_vittima_fkey FOREIGN KEY (vittima) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_attack_given world_attack_given_attacker_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_attack_given
    ADD CONSTRAINT world_attack_given_attacker_fkey FOREIGN KEY (attacker) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_attack_given world_attack_given_target_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_attack_given
    ADD CONSTRAINT world_attack_given_target_fkey FOREIGN KEY (target) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_blocks world_blocks_blocked_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_blocks
    ADD CONSTRAINT world_blocks_blocked_fkey FOREIGN KEY (blocked) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_blocks world_blocks_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_blocks
    ADD CONSTRAINT world_blocks_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_bonus world_bonus_claimant_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_bonus
    ADD CONSTRAINT world_bonus_claimant_fkey FOREIGN KEY (claimant) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_bonus world_bonus_owner_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_bonus
    ADD CONSTRAINT world_bonus_owner_fkey FOREIGN KEY (owner) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_boss_colpi world_boss_colpi_boss_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_boss_colpi
    ADD CONSTRAINT world_boss_colpi_boss_id_fkey FOREIGN KEY (boss_id) REFERENCES public.world_boss(id) ON DELETE CASCADE;

--
-- Name: world_boss_colpi world_boss_colpi_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_boss_colpi
    ADD CONSTRAINT world_boss_colpi_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_buildings world_buildings_owner_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_buildings
    ADD CONSTRAINT world_buildings_owner_fkey FOREIGN KEY (owner) REFERENCES auth.users(id) ON DELETE SET NULL;

--
-- Name: world_cacce world_cacce_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_cacce
    ADD CONSTRAINT world_cacce_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_cantieri world_cantieri_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_cantieri
    ADD CONSTRAINT world_cantieri_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_chat_reports world_chat_reports_chat_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_chat_reports
    ADD CONSTRAINT world_chat_reports_chat_id_fkey FOREIGN KEY (chat_id) REFERENCES public.world_chat(id) ON DELETE CASCADE;

--
-- Name: world_chat_reports world_chat_reports_reporter_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_chat_reports
    ADD CONSTRAINT world_chat_reports_reporter_fkey FOREIGN KEY (reporter) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_chat world_chat_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_chat
    ADD CONSTRAINT world_chat_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_compagni world_compagni_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_compagni
    ADD CONSTRAINT world_compagni_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_condo_gifts world_condo_gifts_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_condo_gifts
    ADD CONSTRAINT world_condo_gifts_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_curses world_curses_attacker_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_curses
    ADD CONSTRAINT world_curses_attacker_fkey FOREIGN KEY (attacker) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_curses world_curses_target_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_curses
    ADD CONSTRAINT world_curses_target_fkey FOREIGN KEY (target) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_difar world_difar_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_difar
    ADD CONSTRAINT world_difar_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_dm world_dm_from_u_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_dm
    ADD CONSTRAINT world_dm_from_u_fkey FOREIGN KEY (from_u) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_dm world_dm_to_u_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_dm
    ADD CONSTRAINT world_dm_to_u_fkey FOREIGN KEY (to_u) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_esplora world_esplora_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_esplora
    ADD CONSTRAINT world_esplora_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_esplorazioni world_esplorazioni_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_esplorazioni
    ADD CONSTRAINT world_esplorazioni_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_eventi_azioni world_eventi_azioni_evento_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_eventi_azioni
    ADD CONSTRAINT world_eventi_azioni_evento_id_fkey FOREIGN KEY (evento_id) REFERENCES public.world_eventi(id) ON DELETE CASCADE;

--
-- Name: world_eventi_azioni world_eventi_azioni_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_eventi_azioni
    ADD CONSTRAINT world_eventi_azioni_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_feed world_feed_actor_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_feed
    ADD CONSTRAINT world_feed_actor_fkey FOREIGN KEY (actor) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_feed world_feed_target_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_feed
    ADD CONSTRAINT world_feed_target_fkey FOREIGN KEY (target) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_gemme_legacy world_gemme_legacy_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gemme_legacy
    ADD CONSTRAINT world_gemme_legacy_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_gemme_mov world_gemme_mov_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gemme_mov
    ADD CONSTRAINT world_gemme_mov_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_gemme_ordini world_gemme_ordini_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gemme_ordini
    ADD CONSTRAINT world_gemme_ordini_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_gifts world_gifts_from_u_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gifts
    ADD CONSTRAINT world_gifts_from_u_fkey FOREIGN KEY (from_u) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_gifts world_gifts_to_u_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gifts
    ADD CONSTRAINT world_gifts_to_u_fkey FOREIGN KEY (to_u) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_gruppi_membri world_gruppi_membri_gruppo_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gruppi_membri
    ADD CONSTRAINT world_gruppi_membri_gruppo_id_fkey FOREIGN KEY (gruppo_id) REFERENCES public.world_gruppi(id) ON DELETE CASCADE;

--
-- Name: world_gruppi_msg world_gruppi_msg_gruppo_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_gruppi_msg
    ADD CONSTRAINT world_gruppi_msg_gruppo_id_fkey FOREIGN KEY (gruppo_id) REFERENCES public.world_gruppi(id) ON DELETE CASCADE;

--
-- Name: world_help_given world_help_given_helper_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_help_given
    ADD CONSTRAINT world_help_given_helper_fkey FOREIGN KEY (helper) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_help_given world_help_given_target_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_help_given
    ADD CONSTRAINT world_help_given_target_fkey FOREIGN KEY (target) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_help world_help_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_help
    ADD CONSTRAINT world_help_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_homes world_homes_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_homes
    ADD CONSTRAINT world_homes_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_house_req world_house_req_from_u_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_house_req
    ADD CONSTRAINT world_house_req_from_u_fkey FOREIGN KEY (from_u) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_house_req world_house_req_to_u_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_house_req
    ADD CONSTRAINT world_house_req_to_u_fkey FOREIGN KEY (to_u) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_infestazioni world_infestazioni_liberata_da_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_infestazioni
    ADD CONSTRAINT world_infestazioni_liberata_da_fkey FOREIGN KEY (liberata_da) REFERENCES auth.users(id) ON DELETE SET NULL;

--
-- Name: world_infestazioni world_infestazioni_prese_da_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_infestazioni
    ADD CONSTRAINT world_infestazioni_prese_da_fkey FOREIGN KEY (prese_da) REFERENCES auth.users(id) ON DELETE SET NULL;

--
-- Name: world_liberate world_liberate_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_liberate
    ADD CONSTRAINT world_liberate_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_log world_log_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_log
    ADD CONSTRAINT world_log_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_orde_esiti world_orde_esiti_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_orde_esiti
    ADD CONSTRAINT world_orde_esiti_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_partite world_partite_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_partite
    ADD CONSTRAINT world_partite_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_pista world_pista_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_pista
    ADD CONSTRAINT world_pista_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_posti_visite world_posti_visite_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_posti_visite
    ADD CONSTRAINT world_posti_visite_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_pres_defs world_pres_defs_presidio_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_pres_defs
    ADD CONSTRAINT world_pres_defs_presidio_id_fkey FOREIGN KEY (presidio_id) REFERENCES public.world_presidi(id) ON DELETE CASCADE;

--
-- Name: world_presidi_guardie world_presidi_guardie_presidio_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_presidi_guardie
    ADD CONSTRAINT world_presidi_guardie_presidio_id_fkey FOREIGN KEY (presidio_id) REFERENCES public.world_presidi(id) ON DELETE CASCADE;

--
-- Name: world_presidi_tenute world_presidi_tenute_presidio_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_presidi_tenute
    ADD CONSTRAINT world_presidi_tenute_presidio_id_fkey FOREIGN KEY (presidio_id) REFERENCES public.world_presidi(id) ON DELETE CASCADE;

--
-- Name: world_raduni world_raduni_alleanza_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_raduni
    ADD CONSTRAINT world_raduni_alleanza_id_fkey FOREIGN KEY (alleanza_id) REFERENCES public.world_alleanze(id) ON DELETE CASCADE;

--
-- Name: world_raduni world_raduni_capo_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_raduni
    ADD CONSTRAINT world_raduni_capo_fkey FOREIGN KEY (capo) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_raduni_membri world_raduni_membri_raduno_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_raduni_membri
    ADD CONSTRAINT world_raduni_membri_raduno_id_fkey FOREIGN KEY (raduno_id) REFERENCES public.world_raduni(id) ON DELETE CASCADE;

--
-- Name: world_raduni_membri world_raduni_membri_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_raduni_membri
    ADD CONSTRAINT world_raduni_membri_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_raduni world_raduni_vittima_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_raduni
    ADD CONSTRAINT world_raduni_vittima_fkey FOREIGN KEY (vittima) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_reclute world_reclute_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_reclute
    ADD CONSTRAINT world_reclute_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_scontri world_scontri_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_scontri
    ADD CONSTRAINT world_scontri_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_sfide_premi world_sfide_premi_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_sfide_premi
    ADD CONSTRAINT world_sfide_premi_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_shields world_shields_giver_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_shields
    ADD CONSTRAINT world_shields_giver_fkey FOREIGN KEY (giver) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_shields world_shields_target_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_shields
    ADD CONSTRAINT world_shields_target_fkey FOREIGN KEY (target) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_shouts world_shouts_from_u_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_shouts
    ADD CONSTRAINT world_shouts_from_u_fkey FOREIGN KEY (from_u) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_shouts world_shouts_to_u_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_shouts
    ADD CONSTRAINT world_shouts_to_u_fkey FOREIGN KEY (to_u) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_spedizioni world_spedizioni_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_spedizioni
    ADD CONSTRAINT world_spedizioni_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_squadra world_squadra_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_squadra
    ADD CONSTRAINT world_squadra_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_sup_lavori world_sup_lavori_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_sup_lavori
    ADD CONSTRAINT world_sup_lavori_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_superstite world_superstite_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_superstite
    ADD CONSTRAINT world_superstite_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_unita world_unita_by_user_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_unita
    ADD CONSTRAINT world_unita_by_user_fkey FOREIGN KEY (by_user) REFERENCES auth.users(id) ON DELETE SET NULL;

--
-- Name: world_wallet world_wallet_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_wallet
    ADD CONSTRAINT world_wallet_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_zombie_feriti world_zombie_feriti_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_zombie_feriti
    ADD CONSTRAINT world_zombie_feriti_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_zombie_lotte world_zombie_lotte_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_zombie_lotte
    ADD CONSTRAINT world_zombie_lotte_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: world_zombie_presi world_zombie_presi_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.world_zombie_presi
    ADD CONSTRAINT world_zombie_presi_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: subscriptions admin gestisce abbonamenti; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin gestisce abbonamenti" ON public.subscriptions USING (public.is_admin()) WITH CHECK (public.is_admin());

--
-- Name: hidden_pois admin gestisce nascosti; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin gestisce nascosti" ON public.hidden_pois USING (public.is_admin()) WITH CHECK (public.is_admin());

--
-- Name: poi_reports admin gestisce segnalazioni; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin gestisce segnalazioni" ON public.poi_reports FOR DELETE USING (public.is_admin());

--
-- Name: sponsors admin gestisce sponsor; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin gestisce sponsor" ON public.sponsors USING (public.is_admin()) WITH CHECK (public.is_admin());

--
-- Name: sponsor_users admin gestisce utenti sponsor; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin gestisce utenti sponsor" ON public.sponsor_users USING (public.is_admin()) WITH CHECK (public.is_admin());

--
-- Name: poi_reports admin legge segnalazioni; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin legge segnalazioni" ON public.poi_reports FOR SELECT USING (public.is_admin());

--
-- Name: reviews admin modera recensioni; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin modera recensioni" ON public.reviews FOR UPDATE USING (public.is_admin());

--
-- Name: admins admin vede admin; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "admin vede admin" ON public.admins FOR SELECT USING (public.is_admin());

--
-- Name: admins; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.admins ENABLE ROW LEVEL SECURITY;

--
-- Name: offers app legge offerte attive; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "app legge offerte attive" ON public.offers FOR SELECT USING ((active OR public.is_admin() OR public.my_sponsor(sponsor_id)));

--
-- Name: reviews app legge recensioni; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "app legge recensioni" ON public.reviews FOR SELECT USING (((NOT hidden) OR public.is_admin()));

--
-- Name: sponsors app legge sponsor attivi; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "app legge sponsor attivi" ON public.sponsors FOR SELECT USING ((active OR public.is_admin() OR public.my_sponsor(id)));

--
-- Name: sponsor_events app registra eventi; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "app registra eventi" ON public.sponsor_events FOR INSERT WITH CHECK (true);

--
-- Name: coupons; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.coupons ENABLE ROW LEVEL SECURITY;

--
-- Name: custom_pois custom_admin; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY custom_admin ON public.custom_pois USING (public.is_admin()) WITH CHECK (public.is_admin());

--
-- Name: custom_pois; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.custom_pois ENABLE ROW LEVEL SECURITY;

--
-- Name: custom_pois custom_select; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY custom_select ON public.custom_pois FOR SELECT USING (true);

--
-- Name: world_gemme_mov gemme_mov_mie; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY gemme_mov_mie ON public.world_gemme_mov FOR SELECT USING ((user_id = auth.uid()));

--
-- Name: hidden_pois; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.hidden_pois ENABLE ROW LEVEL SECURITY;

--
-- Name: leads; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.leads ENABLE ROW LEVEL SECURITY;

--
-- Name: coupons lettura codici; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "lettura codici" ON public.coupons FOR SELECT USING (((user_id = auth.uid()) OR public.my_sponsor(sponsor_id) OR public.is_admin()));

--
-- Name: offers; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.offers ENABLE ROW LEVEL SECURITY;

--
-- Name: profili_pubblici ognuno aggiorna il suo profilo; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "ognuno aggiorna il suo profilo" ON public.profili_pubblici FOR UPDATE USING ((user_id = auth.uid()));

--
-- Name: salvataggi ognuno aggiorna il suo salvataggio; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "ognuno aggiorna il suo salvataggio" ON public.salvataggi FOR UPDATE USING ((user_id = auth.uid()));

--
-- Name: profili_pubblici ognuno cancella il suo profilo; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "ognuno cancella il suo profilo" ON public.profili_pubblici FOR DELETE USING ((user_id = auth.uid()));

--
-- Name: profili_pubblici ognuno crea il suo profilo; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "ognuno crea il suo profilo" ON public.profili_pubblici FOR INSERT WITH CHECK ((user_id = auth.uid()));

--
-- Name: salvataggi ognuno crea il suo salvataggio; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "ognuno crea il suo salvataggio" ON public.salvataggi FOR INSERT WITH CHECK ((user_id = auth.uid()));

--
-- Name: salvataggi ognuno legge il suo salvataggio; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "ognuno legge il suo salvataggio" ON public.salvataggi FOR SELECT USING ((user_id = auth.uid()));

--
-- Name: poi_reports; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.poi_reports ENABLE ROW LEVEL SECURITY;

--
-- Name: profili_pubblici; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.profili_pubblici ENABLE ROW LEVEL SECURITY;

--
-- Name: push_keys; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.push_keys ENABLE ROW LEVEL SECURITY;

--
-- Name: push_log; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.push_log ENABLE ROW LEVEL SECURITY;

--
-- Name: push_subs; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.push_subs ENABLE ROW LEVEL SECURITY;

--
-- Name: reviews recensione verificata; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "recensione verificata" ON public.reviews FOR INSERT WITH CHECK (((user_id = auth.uid()) AND (EXISTS ( SELECT 1
   FROM public.coupons c
  WHERE ((c.id = reviews.coupon_id) AND (c.user_id = auth.uid()) AND (c.redeemed_at IS NOT NULL) AND (c.sponsor_id = reviews.sponsor_id))))));

--
-- Name: reviews; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.reviews ENABLE ROW LEVEL SECURITY;

--
-- Name: salvataggi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.salvataggi ENABLE ROW LEVEL SECURITY;

--
-- Name: profili_pubblici si vedono i profili pubblici; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "si vedono i profili pubblici" ON public.profili_pubblici FOR SELECT USING ((visibile OR (user_id = auth.uid())));

--
-- Name: leads sponsor aggiorna stato preventivo; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "sponsor aggiorna stato preventivo" ON public.leads FOR UPDATE USING ((public.my_sponsor(sponsor_id) OR public.is_admin()));

--
-- Name: offers sponsor e admin gestiscono offerte; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "sponsor e admin gestiscono offerte" ON public.offers USING ((public.is_admin() OR public.my_sponsor(sponsor_id))) WITH CHECK ((public.is_admin() OR public.my_sponsor(sponsor_id)));

--
-- Name: leads sponsor legge i suoi preventivi; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "sponsor legge i suoi preventivi" ON public.leads FOR SELECT USING ((public.my_sponsor(sponsor_id) OR public.is_admin()));

--
-- Name: sponsor_events sponsor legge le sue statistiche; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "sponsor legge le sue statistiche" ON public.sponsor_events FOR SELECT USING ((public.my_sponsor(sponsor_id) OR public.is_admin()));

--
-- Name: sponsors sponsor modifica i propri contatti; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "sponsor modifica i propri contatti" ON public.sponsors FOR UPDATE USING (public.my_sponsor(id)) WITH CHECK (public.my_sponsor(id));

--
-- Name: subscriptions sponsor vede il suo abbonamento; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "sponsor vede il suo abbonamento" ON public.subscriptions FOR SELECT USING (public.my_sponsor(sponsor_id));

--
-- Name: sponsor_events; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.sponsor_events ENABLE ROW LEVEL SECURITY;

--
-- Name: sponsor_prezzi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.sponsor_prezzi ENABLE ROW LEVEL SECURITY;

--
-- Name: sponsor_users; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.sponsor_users ENABLE ROW LEVEL SECURITY;

--
-- Name: sponsors; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.sponsors ENABLE ROW LEVEL SECURITY;

--
-- Name: subscriptions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.subscriptions ENABLE ROW LEVEL SECURITY;

--
-- Name: world_sup_lavori sup_lavori_miei; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY sup_lavori_miei ON public.world_sup_lavori FOR SELECT USING ((user_id = auth.uid()));

--
-- Name: sponsor_prezzi tutti leggono il listino; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "tutti leggono il listino" ON public.sponsor_prezzi FOR SELECT USING (attivo);

--
-- Name: hidden_pois tutti leggono nascosti; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "tutti leggono nascosti" ON public.hidden_pois FOR SELECT USING (true);

--
-- Name: coupons utente crea i suoi codici; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "utente crea i suoi codici" ON public.coupons FOR INSERT WITH CHECK ((user_id = auth.uid()));

--
-- Name: leads utente invia preventivo; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "utente invia preventivo" ON public.leads FOR INSERT WITH CHECK ((user_id = auth.uid()));

--
-- Name: sponsor_users utente vede il proprio legame; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "utente vede il proprio legame" ON public.sponsor_users FOR SELECT USING ((user_id = auth.uid()));

--
-- Name: poi_reports utenti segnalano; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "utenti segnalano" ON public.poi_reports FOR INSERT WITH CHECK ((auth.uid() IS NOT NULL));

--
-- Name: world_buildings wb_sel; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY wb_sel ON public.world_buildings FOR SELECT USING (true);

--
-- Name: world_excluded we_adm; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY we_adm ON public.world_excluded USING (public.is_admin()) WITH CHECK (public.is_admin());

--
-- Name: world_excluded we_sel; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY we_sel ON public.world_excluded FOR SELECT USING (true);

--
-- Name: world_gifts wg_sel; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY wg_sel ON public.world_gifts FOR SELECT USING (((from_u = auth.uid()) OR (to_u = auth.uid())));

--
-- Name: world_homes wh_sel; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY wh_sel ON public.world_homes FOR SELECT USING ((user_id = auth.uid()));

--
-- Name: world_log wl_sel; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY wl_sel ON public.world_log FOR SELECT USING ((user_id = auth.uid()));

--
-- Name: world_alleanze; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_alleanze ENABLE ROW LEVEL SECURITY;

--
-- Name: world_alleanze_chat; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_alleanze_chat ENABLE ROW LEVEL SECURITY;

--
-- Name: world_alleanze_domande; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_alleanze_domande ENABLE ROW LEVEL SECURITY;

--
-- Name: world_alleanze_membri; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_alleanze_membri ENABLE ROW LEVEL SECURITY;

--
-- Name: world_allies; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_allies ENABLE ROW LEVEL SECURITY;

--
-- Name: world_assalti; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_assalti ENABLE ROW LEVEL SECURITY;

--
-- Name: world_assalti_esiti; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_assalti_esiti ENABLE ROW LEVEL SECURITY;

--
-- Name: world_assedio; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_assedio ENABLE ROW LEVEL SECURITY;

--
-- Name: world_assedio_partite; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_assedio_partite ENABLE ROW LEVEL SECURITY;

--
-- Name: world_attacchi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_attacchi ENABLE ROW LEVEL SECURITY;

--
-- Name: world_attacchi_rinforzi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_attacchi_rinforzi ENABLE ROW LEVEL SECURITY;

--
-- Name: world_attack_given; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_attack_given ENABLE ROW LEVEL SECURITY;

--
-- Name: world_blocks; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_blocks ENABLE ROW LEVEL SECURITY;

--
-- Name: world_bonus; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_bonus ENABLE ROW LEVEL SECURITY;

--
-- Name: world_boss; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_boss ENABLE ROW LEVEL SECURITY;

--
-- Name: world_boss_colpi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_boss_colpi ENABLE ROW LEVEL SECURITY;

--
-- Name: world_buildings; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_buildings ENABLE ROW LEVEL SECURITY;

--
-- Name: world_cacce; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_cacce ENABLE ROW LEVEL SECURITY;

--
-- Name: world_cantieri; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_cantieri ENABLE ROW LEVEL SECURITY;

--
-- Name: world_case_nomi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_case_nomi ENABLE ROW LEVEL SECURITY;

--
-- Name: world_chat; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_chat ENABLE ROW LEVEL SECURITY;

--
-- Name: world_chat_reports; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_chat_reports ENABLE ROW LEVEL SECURITY;

--
-- Name: world_compagni; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_compagni ENABLE ROW LEVEL SECURITY;

--
-- Name: world_compagni_bak_074; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_compagni_bak_074 ENABLE ROW LEVEL SECURITY;

--
-- Name: world_compagni_persi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_compagni_persi ENABLE ROW LEVEL SECURITY;

--
-- Name: world_complessi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_complessi ENABLE ROW LEVEL SECURITY;

--
-- Name: world_condo; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_condo ENABLE ROW LEVEL SECURITY;

--
-- Name: world_condo_gifts; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_condo_gifts ENABLE ROW LEVEL SECURITY;

--
-- Name: world_condo_rifts; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_condo_rifts ENABLE ROW LEVEL SECURITY;

--
-- Name: world_curses; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_curses ENABLE ROW LEVEL SECURITY;

--
-- Name: world_defs; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_defs ENABLE ROW LEVEL SECURITY;

--
-- Name: world_difar; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_difar ENABLE ROW LEVEL SECURITY;

--
-- Name: world_dm; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_dm ENABLE ROW LEVEL SECURITY;

--
-- Name: world_dm world_dm_miei; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY world_dm_miei ON public.world_dm FOR SELECT TO authenticated USING (((from_u = auth.uid()) OR (to_u = auth.uid())));

--
-- Name: world_errori; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_errori ENABLE ROW LEVEL SECURITY;

--
-- Name: world_esplora; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_esplora ENABLE ROW LEVEL SECURITY;

--
-- Name: world_esplora world_esplora_mia; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY world_esplora_mia ON public.world_esplora FOR SELECT USING ((user_id = auth.uid()));

--
-- Name: world_esplorazioni; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_esplorazioni ENABLE ROW LEVEL SECURITY;

--
-- Name: world_eventi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_eventi ENABLE ROW LEVEL SECURITY;

--
-- Name: world_eventi_avvisi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_eventi_avvisi ENABLE ROW LEVEL SECURITY;

--
-- Name: world_eventi_azioni; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_eventi_azioni ENABLE ROW LEVEL SECURITY;

--
-- Name: world_excluded; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_excluded ENABLE ROW LEVEL SECURITY;

--
-- Name: world_favs; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_favs ENABLE ROW LEVEL SECURITY;

--
-- Name: world_feed; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_feed ENABLE ROW LEVEL SECURITY;

--
-- Name: world_feed_nascosti; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_feed_nascosti ENABLE ROW LEVEL SECURITY;

--
-- Name: world_foto_segnala; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_foto_segnala ENABLE ROW LEVEL SECURITY;

--
-- Name: world_foto_tolte; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_foto_tolte ENABLE ROW LEVEL SECURITY;

--
-- Name: world_gemme_legacy; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_gemme_legacy ENABLE ROW LEVEL SECURITY;

--
-- Name: world_gemme_mov; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_gemme_mov ENABLE ROW LEVEL SECURITY;

--
-- Name: world_gemme_ordini; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_gemme_ordini ENABLE ROW LEVEL SECURITY;

--
-- Name: world_gifts; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_gifts ENABLE ROW LEVEL SECURITY;

--
-- Name: world_gruppi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_gruppi ENABLE ROW LEVEL SECURITY;

--
-- Name: world_gruppi_membri; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_gruppi_membri ENABLE ROW LEVEL SECURITY;

--
-- Name: world_gruppi_msg; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_gruppi_msg ENABLE ROW LEVEL SECURITY;

--
-- Name: world_gruppi_msg world_gruppi_msg_miei; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY world_gruppi_msg_miei ON public.world_gruppi_msg FOR SELECT TO authenticated USING (public.w_m2_sono_membro(gruppo_id));

--
-- Name: world_help; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_help ENABLE ROW LEVEL SECURITY;

--
-- Name: world_help_given; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_help_given ENABLE ROW LEVEL SECURITY;

--
-- Name: world_homes; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_homes ENABLE ROW LEVEL SECURITY;

--
-- Name: world_house_req; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_house_req ENABLE ROW LEVEL SECURITY;

--
-- Name: world_inf_punti; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_inf_punti ENABLE ROW LEVEL SECURITY;

--
-- Name: world_infestazioni; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_infestazioni ENABLE ROW LEVEL SECURITY;

--
-- Name: world_liberate; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_liberate ENABLE ROW LEVEL SECURITY;

--
-- Name: world_log; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_log ENABLE ROW LEVEL SECURITY;

--
-- Name: world_orde_avvio; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_orde_avvio ENABLE ROW LEVEL SECURITY;

--
-- Name: world_orde_esiti; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_orde_esiti ENABLE ROW LEVEL SECURITY;

--
-- Name: world_partite; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_partite ENABLE ROW LEVEL SECURITY;

--
-- Name: world_pista; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_pista ENABLE ROW LEVEL SECURITY;

--
-- Name: world_pista world_pista_mia; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY world_pista_mia ON public.world_pista FOR SELECT USING ((user_id = auth.uid()));

--
-- Name: world_posizioni; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_posizioni ENABLE ROW LEVEL SECURITY;

--
-- Name: world_posti_visite; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_posti_visite ENABLE ROW LEVEL SECURITY;

--
-- Name: world_pres_defs; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_pres_defs ENABLE ROW LEVEL SECURITY;

--
-- Name: world_presidi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_presidi ENABLE ROW LEVEL SECURITY;

--
-- Name: world_presidi_guardie; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_presidi_guardie ENABLE ROW LEVEL SECURITY;

--
-- Name: world_presidi_tenute; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_presidi_tenute ENABLE ROW LEVEL SECURITY;

--
-- Name: world_profilo; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_profilo ENABLE ROW LEVEL SECURITY;

--
-- Name: world_raduni; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_raduni ENABLE ROW LEVEL SECURITY;

--
-- Name: world_raduni_membri; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_raduni_membri ENABLE ROW LEVEL SECURITY;

--
-- Name: world_reclute; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_reclute ENABLE ROW LEVEL SECURITY;

--
-- Name: world_scontri; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_scontri ENABLE ROW LEVEL SECURITY;

--
-- Name: world_scontri world_scontri_mie; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY world_scontri_mie ON public.world_scontri FOR SELECT USING ((user_id = auth.uid()));

--
-- Name: world_sfide_fatte; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_sfide_fatte ENABLE ROW LEVEL SECURITY;

--
-- Name: world_sfide_premi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_sfide_premi ENABLE ROW LEVEL SECURITY;

--
-- Name: world_shapes; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_shapes ENABLE ROW LEVEL SECURITY;

--
-- Name: world_shields; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_shields ENABLE ROW LEVEL SECURITY;

--
-- Name: world_shouts; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_shouts ENABLE ROW LEVEL SECURITY;

--
-- Name: world_spedizioni; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_spedizioni ENABLE ROW LEVEL SECURITY;

--
-- Name: world_squadra; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_squadra ENABLE ROW LEVEL SECURITY;

--
-- Name: world_sup_lavori; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_sup_lavori ENABLE ROW LEVEL SECURITY;

--
-- Name: world_superstite; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_superstite ENABLE ROW LEVEL SECURITY;

--
-- Name: world_terrain; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_terrain ENABLE ROW LEVEL SECURITY;

--
-- Name: world_unita; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_unita ENABLE ROW LEVEL SECURITY;

--
-- Name: world_wallet; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_wallet ENABLE ROW LEVEL SECURITY;

--
-- Name: world_wx; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_wx ENABLE ROW LEVEL SECURITY;

--
-- Name: world_zombie_feriti; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_zombie_feriti ENABLE ROW LEVEL SECURITY;

--
-- Name: world_zombie_lotte; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_zombie_lotte ENABLE ROW LEVEL SECURITY;

--
-- Name: world_zombie_presi; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.world_zombie_presi ENABLE ROW LEVEL SECURITY;

--
-- Name: world_wallet ww_sel; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY ww_sel ON public.world_wallet FOR SELECT USING ((user_id = auth.uid()));

--
-- Name: SCHEMA public; Type: ACL; Schema: -; Owner: -
--

GRANT USAGE ON SCHEMA public TO anon;
GRANT USAGE ON SCHEMA public TO authenticated;
GRANT USAGE ON SCHEMA public TO service_role;

--
-- Name: FUNCTION admin_errori(p_giorni integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.admin_errori(p_giorni integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.admin_errori(p_giorni integer) TO authenticated;

--
-- Name: FUNCTION admin_foto_segnalate(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.admin_foto_segnalate() FROM PUBLIC;
GRANT ALL ON FUNCTION public.admin_foto_segnalate() TO authenticated;

--
-- Name: FUNCTION admin_foto_togli(p_path text, p_on boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.admin_foto_togli(p_path text, p_on boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.admin_foto_togli(p_path text, p_on boolean) TO authenticated;

--
-- Name: FUNCTION admin_link_sponsor(p_sponsor uuid, p_email text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.admin_link_sponsor(p_sponsor uuid, p_email text) TO authenticated;

--
-- Name: FUNCTION admin_sponsor_accounts(p_sponsor uuid); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.admin_sponsor_accounts(p_sponsor uuid) TO authenticated;

--
-- Name: FUNCTION admin_sponsor_set(p_id uuid, p_stato text, p_visibility text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.admin_sponsor_set(p_id uuid, p_stato text, p_visibility text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.admin_sponsor_set(p_id uuid, p_stato text, p_visibility text) TO authenticated;

--
-- Name: FUNCTION admin_world_exclude(p_bid text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.admin_world_exclude(p_bid text) TO authenticated;

--
-- Name: FUNCTION delete_my_account(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.delete_my_account() FROM PUBLIC;
GRANT ALL ON FUNCTION public.delete_my_account() TO authenticated;

--
-- Name: FUNCTION miei_invitati(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.miei_invitati() TO authenticated;

--
-- Name: FUNCTION push_piazza(p_endpoint text, p_mode text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.push_piazza(p_endpoint text, p_mode text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.push_piazza(p_endpoint text, p_mode text) TO authenticated;

--
-- Name: FUNCTION push_subscribe(p_endpoint text, p_p256dh text, p_auth text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.push_subscribe(p_endpoint text, p_p256dh text, p_auth text) TO authenticated;

--
-- Name: FUNCTION push_unsubscribe(p_endpoint text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.push_unsubscribe(p_endpoint text) TO authenticated;

--
-- Name: FUNCTION sponsor_pagato(p_sponsor uuid, p_package text, p_stripe_id text, p_eur numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.sponsor_pagato(p_sponsor uuid, p_package text, p_stripe_id text, p_eur numeric) FROM PUBLIC;

--
-- Name: FUNCTION sponsor_request(p jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.sponsor_request(p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.sponsor_request(p jsonb) TO authenticated;

--
-- Name: FUNCTION sponsor_scadenze(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.sponsor_scadenze() FROM PUBLIC;

--
-- Name: FUNCTION w_ab_liv(p_abil jsonb, p_k text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_ab_liv(p_abil jsonb, p_k text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_ab_liv(p_abil jsonb, p_k text) TO service_role;

--
-- Name: FUNCTION w_alleanza_chiudi(p_id bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_alleanza_chiudi(p_id bigint) FROM PUBLIC;

--
-- Name: FUNCTION w_alleanza_di(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_alleanza_di(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_alleati_veri(a uuid, b uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_alleati_veri(a uuid, b uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_allies_of(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_allies_of(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_ally_state(a uuid, b uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_ally_state(a uuid, b uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_ancora(p_user uuid, p_aid bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_ancora(p_user uuid, p_aid bigint) FROM PUBLIC;

--
-- Name: FUNCTION w_app_posto(p_user uuid, p_base text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_app_posto(p_user uuid, p_base text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_app_posto(p_user uuid, p_base text) TO service_role;

--
-- Name: FUNCTION w_appart(p_bid text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_appart(p_bid text) FROM PUBLIC;

--
-- Name: FUNCTION w_are_allies(a uuid, b uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_are_allies(a uuid, b uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_arena_viaggio(p_user uuid, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_arena_viaggio(p_user uuid, p_lat double precision, p_lon double precision) FROM PUBLIC;

--
-- Name: FUNCTION w_ass(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_ass(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_assalti_tick(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_assalti_tick() FROM PUBLIC;

--
-- Name: FUNCTION w_atk_b(p_user uuid, p_mz text, p_bid text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_atk_b(p_user uuid, p_mz text, p_bid text) FROM PUBLIC;

--
-- Name: FUNCTION w_attacchi_integ(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_attacchi_integ() FROM PUBLIC;

--
-- Name: FUNCTION w_attacchi_tick(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_attacchi_tick() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_attacchi_tick() TO service_role;

--
-- Name: FUNCTION w_attacco_no(p_me uuid, p_t jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_attacco_no(p_me uuid, p_t jsonb) FROM PUBLIC;

--
-- Name: FUNCTION w_attivita(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_attivita(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_azione(me uuid, p_bid text, p_lat double precision, p_lon double precision, p_kind text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_azione(me uuid, p_bid text, p_lat double precision, p_lon double precision, p_kind text) FROM PUBLIC;

--
-- Name: FUNCTION w_basi(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_basi(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_boost(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_boost(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_boss_di(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_boss_di(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_boss_molt(p_user uuid, p_boss bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_boss_molt(p_user uuid, p_boss bigint) FROM PUBLIC;

--
-- Name: FUNCTION w_bottino(p_vittima uuid, p_esito integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_bottino(p_vittima uuid, p_esito integer) FROM PUBLIC;

--
-- Name: FUNCTION w_cadute_tick(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_cadute_tick() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_cadute_tick() TO service_role;

--
-- Name: FUNCTION w_cambio_cfg(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_cambio_cfg() FROM PUBLIC;

--
-- Name: FUNCTION w_cambio_comm(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_cambio_comm(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_canon(p_bid text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.w_canon(p_bid text, p_lat double precision, p_lon double precision) TO anon;
GRANT ALL ON FUNCTION public.w_canon(p_bid text, p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION w_cantieri_tick(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_cantieri_tick() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_cantieri_tick() TO service_role;

--
-- Name: FUNCTION w_casa_etichetta(p_user uuid, p_bid text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_casa_etichetta(p_user uuid, p_bid text) FROM PUBLIC;

--
-- Name: FUNCTION w_casa_extra(p_bid text, p_slot text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_casa_extra(p_bid text, p_slot text) FROM PUBLIC;

--
-- Name: FUNCTION w_casa_manca_tick(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_casa_manca_tick() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_casa_manca_tick() TO service_role;

--
-- Name: FUNCTION w_casa_mia(p_user uuid, p_bid text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_casa_mia(p_user uuid, p_bid text) FROM PUBLIC;

--
-- Name: FUNCTION w_casa_pt(p_user uuid, p_bid text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_casa_pt(p_user uuid, p_bid text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_casa_pt(p_user uuid, p_bid text) TO service_role;

--
-- Name: FUNCTION w_casa_vicina_km(p_user uuid, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_casa_vicina_km(p_user uuid, p_lat double precision, p_lon double precision) FROM PUBLIC;

--
-- Name: FUNCTION w_case_letti(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_case_letti(p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_case_letti(p_user uuid) TO service_role;

--
-- Name: FUNCTION w_case_possedute(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_case_possedute(p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_case_possedute(p_user uuid) TO service_role;

--
-- Name: FUNCTION w_case_tutte(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_case_tutte() FROM PUBLIC;

--
-- Name: FUNCTION w_cleanup(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_cleanup() FROM PUBLIC;

--
-- Name: FUNCTION w_coinq(p_a uuid, p_b uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_coinq(p_a uuid, p_b uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_comp_forza(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_comp_forza(p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_comp_forza(p_user uuid) TO service_role;

--
-- Name: FUNCTION w_comp_perdi(p_id bigint, p_motivo text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_comp_perdi(p_id bigint, p_motivo text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_comp_perdi(p_id bigint, p_motivo text) TO service_role;

--
-- Name: FUNCTION w_comp_val(p_salute numeric, p_forza numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_comp_val(p_salute numeric, p_forza numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_comp_val(p_salute numeric, p_forza numeric) TO service_role;

--
-- Name: FUNCTION w_compagno_nuovo(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_compagno_nuovo(p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_compagno_nuovo(p_user uuid) TO service_role;

--
-- Name: FUNCTION w_condo_admin(p_ckey text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_condo_admin(p_ckey text) FROM PUBLIC;

--
-- Name: FUNCTION w_condo_bonus(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_condo_bonus(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_condo_edif(p_bid text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_condo_edif(p_bid text, p_lat double precision, p_lon double precision) FROM PUBLIC;

--
-- Name: FUNCTION w_condo_griglia(p_bid text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_condo_griglia(p_bid text, p_lat double precision, p_lon double precision) FROM PUBLIC;

--
-- Name: FUNCTION w_condo_key(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_condo_key(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_condo_vicini(p_a uuid, p_b uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_condo_vicini(p_a uuid, p_b uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_cuori(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_cuori(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_cuori_usa(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_cuori_usa(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_custodita(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_custodita(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_def(p_bid text, p_kind text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_def(p_bid text, p_kind text) FROM PUBLIC;

--
-- Name: FUNCTION w_defe(p_bid text, p_kind text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_defe(p_bid text, p_kind text) FROM PUBLIC;

--
-- Name: FUNCTION w_difese_pct(p_bid text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_difese_pct(p_bid text) FROM PUBLIC;

--
-- Name: FUNCTION w_difese_stato(p_bid text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_difese_stato(p_bid text) FROM PUBLIC;

--
-- Name: FUNCTION w_dist_alleanza(p_aid bigint, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_dist_alleanza(p_aid bigint, p_lat double precision, p_lon double precision) FROM PUBLIC;

--
-- Name: FUNCTION w_dist_pt(p_user uuid, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_dist_pt(p_user uuid, p_lat double precision, p_lon double precision) FROM PUBLIC;

--
-- Name: FUNCTION w_en_add(p_user uuid, p_n integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_en_add(p_user uuid, p_n integer) FROM PUBLIC;

--
-- Name: FUNCTION w_en_cfg(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_en_cfg() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_en_cfg() TO service_role;

--
-- Name: FUNCTION w_esploratori_max(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_esploratori_max(p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_esploratori_max(p_user uuid) TO service_role;

--
-- Name: FUNCTION w_eventi_avvisa(p_evento bigint, p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_eventi_avvisa(p_evento bigint, p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_eventi_tick(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_eventi_tick() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_eventi_tick() TO service_role;

--
-- Name: FUNCTION w_evento_crea(p_lat double precision, p_lon double precision, p_rmin numeric, p_rmax numeric, p_gente integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_evento_crea(p_lat double precision, p_lon double precision, p_rmin numeric, p_rmax numeric, p_gente integer) FROM PUBLIC;

--
-- Name: FUNCTION w_evento_esegui(p_me uuid, p_id bigint, p_persona boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_evento_esegui(p_me uuid, p_id bigint, p_persona boolean) FROM PUBLIC;

--
-- Name: FUNCTION w_evento_nuovo(p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_evento_nuovo(p_lat double precision, p_lon double precision) FROM PUBLIC;

--
-- Name: FUNCTION w_evt_scegli(p_cella text, p_sponsor boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_evt_scegli(p_cella text, p_sponsor boolean) FROM PUBLIC;

--
-- Name: FUNCTION w_feed_add(p_kind text, p_actor uuid, p_target uuid, p_lat double precision, p_lon double precision, p_info text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_feed_add(p_kind text, p_actor uuid, p_target uuid, p_lat double precision, p_lon double precision, p_info text) FROM PUBLIC;

--
-- Name: FUNCTION w_forza_dif(p_owner uuid, p_bid text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_forza_dif(p_owner uuid, p_bid text) FROM PUBLIC;

--
-- Name: FUNCTION w_gemme_add(p_user uuid, p_delta integer, p_motivo text, p_ref text, p_chiave text, p_test boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_gemme_add(p_user uuid, p_delta integer, p_motivo text, p_ref text, p_chiave text, p_test boolean) FROM PUBLIC;

--
-- Name: FUNCTION w_gemme_livello(p_user uuid, p_da integer, p_a integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_gemme_livello(p_user uuid, p_da integer, p_a integer) FROM PUBLIC;

--
-- Name: FUNCTION w_gemme_pagato(p_ordine bigint, p_rif text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_gemme_pagato(p_ordine bigint, p_rif text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_gemme_pagato(p_ordine bigint, p_rif text) TO service_role;

--
-- Name: FUNCTION w_gioco_gemme(p_user uuid, p_n integer, p_motivo text, p_ref text, p_chiave text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_gioco_gemme(p_user uuid, p_n integer, p_motivo text, p_ref text, p_chiave text) FROM PUBLIC;

--
-- Name: FUNCTION w_gioco_oggi(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_gioco_oggi(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_grado_pieno(p_xp integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_grado_pieno(p_xp integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_grado_pieno(p_xp integer) TO service_role;

--
-- Name: FUNCTION w_home_held(p_user uuid, p_slot text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_home_held(p_user uuid, p_slot text) FROM PUBLIC;

--
-- Name: FUNCTION w_home_known(p_me uuid, p_u uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_home_known(p_me uuid, p_u uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_in_alleanza(p_user uuid, p_aid bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_in_alleanza(p_user uuid, p_aid bigint) FROM PUBLIC;

--
-- Name: FUNCTION w_inf_cfg(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_inf_cfg() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_inf_cfg() TO service_role;

--
-- Name: FUNCTION w_inf_disponibile(p_user uuid, p_posto text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_inf_disponibile(p_user uuid, p_posto text, p_lat double precision, p_lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_inf_disponibile(p_user uuid, p_posto text, p_lat double precision, p_lon double precision) TO service_role;

--
-- Name: FUNCTION w_inf_molt(p_q json); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_inf_molt(p_q json) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_inf_molt(p_q json) TO service_role;

--
-- Name: FUNCTION w_inf_posto(p_user uuid, p_bid text, p_q json); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_inf_posto(p_user uuid, p_bid text, p_q json) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_inf_posto(p_user uuid, p_bid text, p_q json) TO service_role;

--
-- Name: FUNCTION w_inf_segna(p_user uuid, p_posto text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_inf_segna(p_user uuid, p_posto text, p_lat double precision, p_lon double precision) FROM PUBLIC;

--
-- Name: FUNCTION w_inf_stato(p_posto text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_inf_stato(p_posto text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_inf_stato(p_posto text) TO service_role;

--
-- Name: FUNCTION w_is_npc(p_bid text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.w_is_npc(p_bid text) TO anon;
GRANT ALL ON FUNCTION public.w_is_npc(p_bid text) TO authenticated;

--
-- Name: FUNCTION w_lente_tick(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_lente_tick() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_lente_tick() TO service_role;

--
-- Name: FUNCTION w_letto_libero(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_letto_libero(p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_letto_libero(p_user uuid) TO service_role;

--
-- Name: FUNCTION w_liberata(p_user uuid, p_target text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_liberata(p_user uuid, p_target text) FROM PUBLIC;

--
-- Name: FUNCTION w_m2_cfg(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_m2_cfg() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_m2_cfg() TO service_role;

--
-- Name: FUNCTION w_m2_contatto(a uuid, b uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_m2_contatto(a uuid, b uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_m2_contatto(a uuid, b uuid) TO service_role;

--
-- Name: FUNCTION w_m2_foto_di(p_user uuid, p_me uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_m2_foto_di(p_user uuid, p_me uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_m2_foto_di(p_user uuid, p_me uuid) TO service_role;

--
-- Name: FUNCTION w_m2_foto_ok(p_path text, p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_m2_foto_ok(p_path text, p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_m2_foto_ok(p_path text, p_user uuid) TO service_role;

--
-- Name: FUNCTION w_m2_foto_vedo(p_name text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_m2_foto_vedo(p_name text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_m2_foto_vedo(p_name text) TO authenticated;

--
-- Name: FUNCTION w_m2_membro(p_gid bigint, p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_m2_membro(p_gid bigint, p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_m2_membro(p_gid bigint, p_user uuid) TO service_role;

--
-- Name: FUNCTION w_m2_online(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_m2_online(p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_m2_online(p_user uuid) TO service_role;

--
-- Name: FUNCTION w_m2_sono_membro(p_gid bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_m2_sono_membro(p_gid bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_m2_sono_membro(p_gid bigint) TO authenticated;

--
-- Name: FUNCTION w_m2_tolta(p_path text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_m2_tolta(p_path text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_m2_tolta(p_path text) TO service_role;

--
-- Name: FUNCTION w_median_near(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_median_near(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_mz_eff(p_user uuid, p_km double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_mz_eff(p_user uuid, p_km double precision) FROM PUBLIC;

--
-- Name: FUNCTION w_orde_tick(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_orde_tick() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_orde_tick() TO service_role;

--
-- Name: FUNCTION w_partenza(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_partenza(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_pay(p_user uuid, p_delta integer, p_reason text, p_ref text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_pay(p_user uuid, p_delta integer, p_reason text, p_ref text) FROM PUBLIC;

--
-- Name: FUNCTION w_perche_no(p_user uuid, p_aid bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_perche_no(p_user uuid, p_aid bigint) FROM PUBLIC;

--
-- Name: FUNCTION w_piastrine(p_user uuid, p_n integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_piastrine(p_user uuid, p_n integer) FROM PUBLIC;

--
-- Name: FUNCTION w_piazza_nuovi(p_user uuid, p_since timestamp with time zone, p_mode text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_piazza_nuovi(p_user uuid, p_since timestamp with time zone, p_mode text) FROM PUBLIC;

--
-- Name: FUNCTION w_pres_rendita(p_user uuid, p_kind text, p_record integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_pres_rendita(p_user uuid, p_kind text, p_record integer) FROM PUBLIC;

--
-- Name: FUNCTION w_pres_tick(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_pres_tick() FROM PUBLIC;

--
-- Name: FUNCTION w_prog_cfg(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_prog_cfg() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_prog_cfg() TO service_role;

--
-- Name: FUNCTION w_prog_tab(p_k text, p_liv integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_prog_tab(p_k text, p_liv integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_prog_tab(p_k text, p_liv integer) TO service_role;

--
-- Name: FUNCTION w_prov_scala(p jsonb, m numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_prov_scala(p jsonb, m numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_prov_scala(p jsonb, m numeric) TO service_role;

--
-- Name: FUNCTION w_punti_liberi(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_punti_liberi(p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_punti_liberi(p_user uuid) TO service_role;

--
-- Name: FUNCTION w_radio_durata(p_min integer, p_radio integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_radio_durata(p_min integer, p_radio integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_radio_durata(p_min integer, p_radio integer) TO service_role;

--
-- Name: FUNCTION w_raduni_tick(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_raduni_tick() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_raduni_tick() TO service_role;

--
-- Name: FUNCTION w_raduno_entra(p_me uuid, p_raduno bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_raduno_entra(p_me uuid, p_raduno bigint) FROM PUBLIC;

--
-- Name: FUNCTION w_raduno_no(p_me uuid, p_raduno bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_raduno_no(p_me uuid, p_raduno bigint) FROM PUBLIC;

--
-- Name: FUNCTION w_raduno_rimborsa(p_raduno bigint, p_carb boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_raduno_rimborsa(p_raduno bigint, p_carb boolean) FROM PUBLIC;

--
-- Name: FUNCTION w_raid_houses(p_user uuid, p_slot_t timestamp with time zone); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_raid_houses(p_user uuid, p_slot_t timestamp with time zone) FROM PUBLIC;

--
-- Name: FUNCTION w_res(p_user uuid, p_legno integer, p_cibo integer, p_carb integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_res(p_user uuid, p_legno integer, p_cibo integer, p_carb integer) FROM PUBLIC;

--
-- Name: FUNCTION w_rift(p_a uuid, p_b uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_rift(p_a uuid, p_b uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_rinf_no(p_me uuid, p_att bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_rinf_no(p_me uuid, p_att bigint) FROM PUBLIC;

--
-- Name: FUNCTION w_rinf_tot(p_att bigint, p_impatto timestamp with time zone); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_rinf_tot(p_att bigint, p_impatto timestamp with time zone) FROM PUBLIC;

--
-- Name: FUNCTION w_scontri_tick(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_scontri_tick() FROM PUBLIC;

--
-- Name: FUNCTION w_score(p_user uuid, p_week boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_score(p_user uuid, p_week boolean) FROM PUBLIC;

--
-- Name: FUNCTION w_scudo_pvp(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_scudo_pvp(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_settle(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_settle(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_settle_loans(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_settle_loans(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_sfida_premi(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_sfida_premi() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_sfida_premi() TO service_role;

--
-- Name: FUNCTION w_sfida_punti(p_user uuid, p_da timestamp with time zone, p_a timestamp with time zone); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_sfida_punti(p_user uuid, p_da timestamp with time zone, p_a timestamp with time zone) FROM PUBLIC;

--
-- Name: FUNCTION w_shielded(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_shielded(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_slope(p_bid text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_slope(p_bid text) FROM PUBLIC;

--
-- Name: FUNCTION w_sorpresa(p_posto text, p_ciclo integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_sorpresa(p_posto text, p_ciclo integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_sorpresa(p_posto text, p_ciclo integer) TO service_role;

--
-- Name: FUNCTION w_sped_avvia(me uuid, p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_sped_avvia(me uuid, p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_sped_avvia(me uuid, p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint) TO service_role;

--
-- Name: FUNCTION w_sped_avvia(me uuid, p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint, p_casa text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_sped_avvia(me uuid, p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint, p_casa text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_sped_avvia(me uuid, p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint, p_casa text) TO service_role;

--
-- Name: FUNCTION w_sped_km(p_user uuid, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_sped_km(p_user uuid, p_lat double precision, p_lon double precision) FROM PUBLIC;

--
-- Name: FUNCTION w_sped_origine(p_user uuid, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_sped_origine(p_user uuid, p_lat double precision, p_lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_sped_origine(p_user uuid, p_lat double precision, p_lon double precision) TO service_role;

--
-- Name: FUNCTION w_sped_tick(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_sped_tick() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_sped_tick() TO service_role;

--
-- Name: FUNCTION w_squadra(p_raduno bigint, p_vittima uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_squadra(p_raduno bigint, p_vittima uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_squadra_cfg(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_squadra_cfg() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_squadra_cfg() TO service_role;

--
-- Name: FUNCTION w_squadra_feriti(p_user uuid, p_bid text, p_attacco bigint, p_grav integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_squadra_feriti(p_user uuid, p_bid text, p_attacco bigint, p_grav integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_squadra_feriti(p_user uuid, p_bid text, p_attacco bigint, p_grav integer) TO service_role;

--
-- Name: FUNCTION w_squadra_letti(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_squadra_letti(p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_squadra_letti(p_user uuid) TO service_role;

--
-- Name: FUNCTION w_squadra_pts(p_bid text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_squadra_pts(p_bid text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_squadra_pts(p_bid text) TO service_role;

--
-- Name: FUNCTION w_squadra_sistema(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_squadra_sistema(p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_squadra_sistema(p_user uuid) TO service_role;

--
-- Name: FUNCTION w_squadra_tick(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_squadra_tick() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_squadra_tick() TO service_role;

--
-- Name: FUNCTION w_sup(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_sup(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_sup_inviti(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_sup_inviti(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_sup_lavori_tick(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_sup_lavori_tick() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_sup_lavori_tick() TO service_role;

--
-- Name: FUNCTION w_sup_lavoro_nuovo(p_user uuid, p_tipo text, p_chiave text, p_grado integer, p_fascia integer, p_costo jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_sup_lavoro_nuovo(p_user uuid, p_tipo text, p_chiave text, p_grado integer, p_fascia integer, p_costo jsonb) FROM PUBLIC;

--
-- Name: FUNCTION w_sup_lavoro_secs(p_user uuid, p_tipo text, p_chiave text, p_grado integer, p_secs integer, p_costo jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_sup_lavoro_secs(p_user uuid, p_tipo text, p_chiave text, p_grado integer, p_secs integer, p_costo jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_sup_lavoro_secs(p_user uuid, p_tipo text, p_chiave text, p_grado integer, p_secs integer, p_costo jsonb) TO service_role;

--
-- Name: FUNCTION w_sup_stats(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_sup_stats(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_target(p_bid text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_target(p_bid text, p_lat double precision, p_lon double precision) FROM PUBLIC;

--
-- Name: FUNCTION w_threats_of(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_threats_of(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_tr_att_feriti(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_tr_att_feriti() FROM PUBLIC;

--
-- Name: FUNCTION w_tr_casa_pos(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_tr_casa_pos() FROM PUBLIC;

--
-- Name: FUNCTION w_tr_feed_push(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_tr_feed_push() FROM PUBLIC;

--
-- Name: FUNCTION w_tr_gruppo_msg(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_tr_gruppo_msg() FROM PUBLIC;
GRANT ALL ON FUNCTION public.w_tr_gruppo_msg() TO service_role;

--
-- Name: FUNCTION w_tr_invite_join(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_tr_invite_join() FROM PUBLIC;

--
-- Name: FUNCTION w_tr_letti_casa(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_tr_letti_casa() FROM PUBLIC;

--
-- Name: FUNCTION w_tr_pos_casa(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_tr_pos_casa() FROM PUBLIC;

--
-- Name: FUNCTION w_upower(p_user uuid, p_slot text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_upower(p_user uuid, p_slot text) FROM PUBLIC;

--
-- Name: FUNCTION w_usura_difese(p_bid text, p_slot text, p_lvl integer, p_r numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_usura_difese(p_bid text, p_slot text, p_lvl integer, p_r numeric) FROM PUBLIC;

--
-- Name: FUNCTION w_vicino_alleanza(p_user uuid, p_aid bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_vicino_alleanza(p_user uuid, p_aid bigint) FROM PUBLIC;

--
-- Name: FUNCTION w_votanti(p_aid bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_votanti(p_aid bigint) FROM PUBLIC;

--
-- Name: FUNCTION w_wallet(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_wallet(p_user uuid) FROM PUBLIC;

--
-- Name: FUNCTION w_wxev(p_bid text, p_slot text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_wxev(p_bid text, p_slot text) FROM PUBLIC;

--
-- Name: FUNCTION w_xp(p_user uuid, p_n integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_xp(p_user uuid, p_n integer) FROM PUBLIC;

--
-- Name: FUNCTION w_zona_libera(p_user uuid, p_lat double precision, p_lon double precision, p_aid bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.w_zona_libera(p_user uuid, p_lat double precision, p_lon double precision, p_aid bigint) FROM PUBLIC;

--
-- Name: FUNCTION world_aiuto_lontano(p_target uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_aiuto_lontano(p_target uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_aiuto_lontano(p_target uuid) TO authenticated;

--
-- Name: FUNCTION world_alleanza_chat(p_after bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_alleanza_chat(p_after bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_alleanza_chat(p_after bigint) TO authenticated;

--
-- Name: FUNCTION world_alleanza_chat2(p_aid bigint, p_after bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_alleanza_chat2(p_aid bigint, p_after bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_alleanza_chat2(p_aid bigint, p_after bigint) TO authenticated;

--
-- Name: FUNCTION world_alleanza_chiedi(p_aid bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_alleanza_chiedi(p_aid bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_alleanza_chiedi(p_aid bigint) TO authenticated;

--
-- Name: FUNCTION world_alleanza_crea(p_nome text, p_emblema text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_alleanza_crea(p_nome text, p_emblema text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_alleanza_crea(p_nome text, p_emblema text) TO authenticated;

--
-- Name: FUNCTION world_alleanza_esci(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_alleanza_esci() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_alleanza_esci() TO authenticated;

--
-- Name: FUNCTION world_alleanza_esci2(p_aid bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_alleanza_esci2(p_aid bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_alleanza_esci2(p_aid bigint) TO authenticated;

--
-- Name: FUNCTION world_alleanza_fonda(p_nome text, p_emblema text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_alleanza_fonda(p_nome text, p_emblema text, p_lat double precision, p_lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_alleanza_fonda(p_nome text, p_emblema text, p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_alleanza_info(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_alleanza_info() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_alleanza_info() TO authenticated;

--
-- Name: FUNCTION world_alleanza_invita(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_alleanza_invita(p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_alleanza_invita(p_user uuid) TO authenticated;

--
-- Name: FUNCTION world_alleanza_invita2(p_user uuid, p_aid bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_alleanza_invita2(p_user uuid, p_aid bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_alleanza_invita2(p_user uuid, p_aid bigint) TO authenticated;

--
-- Name: FUNCTION world_alleanza_risposta(p_id bigint, p_si boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_alleanza_risposta(p_id bigint, p_si boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_alleanza_risposta(p_id bigint, p_si boolean) TO authenticated;

--
-- Name: FUNCTION world_alleanza_scrivi(p_body text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_alleanza_scrivi(p_body text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_alleanza_scrivi(p_body text) TO authenticated;

--
-- Name: FUNCTION world_alleanza_scrivi2(p_aid bigint, p_body text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_alleanza_scrivi2(p_aid bigint, p_body text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_alleanza_scrivi2(p_aid bigint, p_body text) TO authenticated;

--
-- Name: FUNCTION world_alleanza_vota(p_id bigint, p_si boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_alleanza_vota(p_id bigint, p_si boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_alleanza_vota(p_id bigint, p_si boolean) TO authenticated;

--
-- Name: FUNCTION world_alleanze_mie(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_alleanze_mie() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_alleanze_mie() TO authenticated;

--
-- Name: FUNCTION world_alleanze_vicine(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_alleanze_vicine() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_alleanze_vicine() TO authenticated;

--
-- Name: FUNCTION world_allies(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_allies() TO authenticated;

--
-- Name: FUNCTION world_allies_status(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_allies_status() TO authenticated;

--
-- Name: FUNCTION world_ally_answer(p_requester uuid, p_yes boolean); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_ally_answer(p_requester uuid, p_yes boolean) TO authenticated;

--
-- Name: FUNCTION world_ally_pending(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_ally_pending() TO authenticated;

--
-- Name: FUNCTION world_ally_request(p_target uuid); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_ally_request(p_target uuid) TO authenticated;

--
-- Name: FUNCTION world_ally_rompi(p_target uuid); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_ally_rompi(p_target uuid) TO authenticated;

--
-- Name: FUNCTION world_ally_shield(p_target uuid); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_ally_shield(p_target uuid) TO authenticated;

--
-- Name: FUNCTION world_ally_view(p_user uuid); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_ally_view(p_user uuid) TO authenticated;

--
-- Name: FUNCTION world_ask_help(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_ask_help() TO authenticated;

--
-- Name: FUNCTION world_assalta(p_bid text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_assalta(p_bid text, p_lat double precision, p_lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_assalta(p_bid text, p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_assedio_bomba(p_id bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_assedio_bomba(p_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_assedio_bomba(p_id bigint) TO authenticated;

--
-- Name: FUNCTION world_assedio_fine(p_id bigint, p_vinto boolean, p_stelle integer, p_uccisi integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_assedio_fine(p_id bigint, p_vinto boolean, p_stelle integer, p_uccisi integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_assedio_fine(p_id bigint, p_vinto boolean, p_stelle integer, p_uccisi integer) TO authenticated;

--
-- Name: FUNCTION world_assedio_info(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_assedio_info() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_assedio_info() TO authenticated;

--
-- Name: FUNCTION world_assedio_inizia(p_liv integer, p_scudo boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_assedio_inizia(p_liv integer, p_scudo boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_assedio_inizia(p_liv integer, p_scudo boolean) TO authenticated;

--
-- Name: FUNCTION world_assedio_potenzia(p_k text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_assedio_potenzia(p_k text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_assedio_potenzia(p_k text) TO authenticated;

--
-- Name: FUNCTION world_assi(p_bid text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_assi(p_bid text, p_lat double precision, p_lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_assi(p_bid text, p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_attacca(p_user uuid, p_bid text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_attacca(p_user uuid, p_bid text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_attacca(p_user uuid, p_bid text) TO authenticated;

--
-- Name: FUNCTION world_attacchi_miei(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_attacchi_miei() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_attacchi_miei() TO authenticated;

--
-- Name: FUNCTION world_attacco_info(p_user uuid, p_bid text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_attacco_info(p_user uuid, p_bid text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_attacco_info(p_user uuid, p_bid text) TO authenticated;

--
-- Name: FUNCTION world_block(p_user uuid, p_on boolean); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_block(p_user uuid, p_on boolean) TO authenticated;

--
-- Name: FUNCTION world_boss_fine(p_id bigint, p_colpi integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_boss_fine(p_id bigint, p_colpi integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_boss_fine(p_id bigint, p_colpi integer) TO authenticated;

--
-- Name: FUNCTION world_boss_info(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_boss_info() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_boss_info() TO authenticated;

--
-- Name: FUNCTION world_boss_inizia(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_boss_inizia() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_boss_inizia() TO authenticated;

--
-- Name: FUNCTION world_bottega_compra(p_item text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_bottega_compra(p_item text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_bottega_compra(p_item text) TO authenticated;

--
-- Name: FUNCTION world_buy(p_bid text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_buy(p_bid text, p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_buy_mezzo(p_mezzo text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_buy_mezzo(p_mezzo text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_buy_mezzo(p_mezzo text) TO authenticated;

--
-- Name: FUNCTION world_caccia_fine(p_id bigint, p_uccisi integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_caccia_fine(p_id bigint, p_uccisi integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_caccia_fine(p_id bigint, p_uccisi integer) TO authenticated;

--
-- Name: FUNCTION world_caccia_inizia(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_caccia_inizia() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_caccia_inizia() TO authenticated;

--
-- Name: FUNCTION world_cambio(p_da text, p_a text, p_n integer, p_chiave text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_cambio(p_da text, p_a text, p_n integer, p_chiave text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_cambio(p_da text, p_a text, p_n integer, p_chiave text) TO authenticated;

--
-- Name: FUNCTION world_cambio_info(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_cambio_info() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_cambio_info() TO authenticated;

--
-- Name: FUNCTION world_cantiere_accelera(p_id bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_cantiere_accelera(p_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_cantiere_accelera(p_id bigint) TO authenticated;

--
-- Name: FUNCTION world_cantieri_miei(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_cantieri_miei() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_cantieri_miei() TO authenticated;

--
-- Name: FUNCTION world_casa_entra(p_bid text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_casa_entra(p_bid text, p_lat double precision, p_lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_casa_entra(p_bid text, p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_casa_info(p_bid text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_casa_info(p_bid text, p_lat double precision, p_lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_casa_info(p_bid text, p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_casa_provviste(p_posto text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_casa_provviste(p_posto text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_casa_provviste(p_posto text) TO authenticated;

--
-- Name: FUNCTION world_case_integrita(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_case_integrita() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_case_integrita() TO authenticated;

--
-- Name: FUNCTION world_case_stato(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_case_stato() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_case_stato() TO authenticated;

--
-- Name: FUNCTION world_cassa_apri(p_id text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_cassa_apri(p_id text, p_lat double precision, p_lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_cassa_apri(p_id text, p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_cassa_manda(p_id text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_cassa_manda(p_id text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_cassa_manda(p_id text) TO authenticated;

--
-- Name: FUNCTION world_cassa_manda2(p_id text, p_compagno bigint, p_casa text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_cassa_manda2(p_id text, p_compagno bigint, p_casa text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_cassa_manda2(p_id text, p_compagno bigint, p_casa text) TO authenticated;

--
-- Name: FUNCTION world_chat_list(p_room text, p_after bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_chat_list(p_room text, p_after bigint) TO authenticated;

--
-- Name: FUNCTION world_chat_report(p_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_chat_report(p_id bigint) TO authenticated;

--
-- Name: FUNCTION world_chat_send(p_room text, p_body text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_chat_send(p_room text, p_body text) TO authenticated;

--
-- Name: FUNCTION world_claim_home(p_bid text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_claim_home(p_bid text, p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_coinq(p_target uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_coinq(p_target uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_coinq(p_target uuid) TO authenticated;

--
-- Name: FUNCTION world_collect(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_collect() TO authenticated;

--
-- Name: FUNCTION world_completa_subito(p_tipo text, p_id bigint, p_costo_visto integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_completa_subito(p_tipo text, p_id bigint, p_costo_visto integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_completa_subito(p_tipo text, p_id bigint, p_costo_visto integer) TO authenticated;

--
-- Name: FUNCTION world_condo_break(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_condo_break(p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_condo_break(p_user uuid) TO authenticated;

--
-- Name: FUNCTION world_condo_give(p_kind text, p_amount integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_condo_give(p_kind text, p_amount integer) TO authenticated;

--
-- Name: FUNCTION world_condo_info(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_condo_info() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_condo_info() TO authenticated;

--
-- Name: FUNCTION world_condo_peace(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_condo_peace(p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_condo_peace(p_user uuid) TO authenticated;

--
-- Name: FUNCTION world_condo_segnala(p_bid text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_condo_segnala(p_bid text, p_lat double precision, p_lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_condo_segnala(p_bid text, p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_consigli(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_consigli() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_consigli() TO authenticated;

--
-- Name: FUNCTION world_coresidents(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_coresidents() TO authenticated;

--
-- Name: FUNCTION world_cuori_info(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_cuori_info() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_cuori_info() TO authenticated;

--
-- Name: FUNCTION world_cuori_ricarica(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_cuori_ricarica() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_cuori_ricarica() TO authenticated;

--
-- Name: FUNCTION world_def_restaura(p_bid text, p_kind text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_def_restaura(p_bid text, p_kind text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_def_restaura(p_bid text, p_kind text) TO authenticated;

--
-- Name: FUNCTION world_def_upgrade(p_bid text, p_kind text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_def_upgrade(p_bid text, p_kind text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_def_upgrade(p_bid text, p_kind text) TO authenticated;

--
-- Name: FUNCTION world_difar_fine(p_id bigint, p_uccisi integer, p_casa integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_difar_fine(p_id bigint, p_uccisi integer, p_casa integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_difar_fine(p_id bigint, p_uccisi integer, p_casa integer) TO authenticated;

--
-- Name: FUNCTION world_difar_inizia(p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_difar_inizia(p_lat double precision, p_lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_difar_inizia(p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_difendi(p_bid text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_difendi(p_bid text, p_lat double precision, p_lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_difendi(p_bid text, p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_difesa_bomba(p_id bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_difesa_bomba(p_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_difesa_bomba(p_id bigint) TO authenticated;

--
-- Name: FUNCTION world_difesa_fine(p_id bigint, p_uccisi integer, p_resistita boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_difesa_fine(p_id bigint, p_uccisi integer, p_resistita boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_difesa_fine(p_id bigint, p_uccisi integer, p_resistita boolean) TO authenticated;

--
-- Name: FUNCTION world_difesa_inizia(p_scudo boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_difesa_inizia(p_scudo boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_difesa_inizia(p_scudo boolean) TO authenticated;

--
-- Name: FUNCTION world_dm_cancella(p_id bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_dm_cancella(p_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_dm_cancella(p_id bigint) TO authenticated;

--
-- Name: FUNCTION world_dm_invia(p_to uuid, p_body text, p_foto text, p_chiave text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_dm_invia(p_to uuid, p_body text, p_foto text, p_chiave text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_dm_invia(p_to uuid, p_body text, p_foto text, p_chiave text) TO authenticated;

--
-- Name: FUNCTION world_dm_list(p_with uuid); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_dm_list(p_with uuid) TO authenticated;

--
-- Name: FUNCTION world_dm_list2(p_with uuid, p_dopo bigint, p_prima bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_dm_list2(p_with uuid, p_dopo bigint, p_prima bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_dm_list2(p_with uuid, p_dopo bigint, p_prima bigint) TO authenticated;

--
-- Name: FUNCTION world_dm_send(p_to uuid, p_body text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_dm_send(p_to uuid, p_body text) TO authenticated;

--
-- Name: FUNCTION world_dm_threads(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_dm_threads() TO authenticated;

--
-- Name: FUNCTION world_dm_threads2(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_dm_threads2() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_dm_threads2() TO authenticated;

--
-- Name: FUNCTION world_earn(p_reason text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_earn(p_reason text) TO authenticated;

--
-- Name: FUNCTION world_edificio_info(p_bid text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_edificio_info(p_bid text, p_lat double precision, p_lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_edificio_info(p_bid text, p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_energia_compra(p_n integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_energia_compra(p_n integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_energia_compra(p_n integer) TO authenticated;

--
-- Name: FUNCTION world_energia_info(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_energia_info() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_energia_info() TO authenticated;

--
-- Name: FUNCTION world_errore(p_msg text, p_dove text, p_stack text, p_pagina text, p_ver text, p_ua text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_errore(p_msg text, p_dove text, p_stack text, p_pagina text, p_ver text, p_ua text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_errore(p_msg text, p_dove text, p_stack text, p_pagina text, p_ver text, p_ua text) TO anon;
GRANT ALL ON FUNCTION public.world_errore(p_msg text, p_dove text, p_stack text, p_pagina text, p_ver text, p_ua text) TO authenticated;

--
-- Name: FUNCTION world_esplora_casa(p_bid text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_esplora_casa(p_bid text, p_lat double precision, p_lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_esplora_casa(p_bid text, p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_esplora_dove(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_esplora_dove() TO authenticated;

--
-- Name: FUNCTION world_esplora_muovi(p_lat double precision, p_lon double precision, p_casa boolean); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_esplora_muovi(p_lat double precision, p_lon double precision, p_casa boolean) TO authenticated;

--
-- Name: FUNCTION world_eventi_qui(p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_eventi_qui(p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_eventi_vicini(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_eventi_vicini() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_eventi_vicini() TO authenticated;

--
-- Name: FUNCTION world_evento_azione(p_id bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_evento_azione(p_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_evento_azione(p_id bigint) TO authenticated;

--
-- Name: FUNCTION world_evento_qui(p_id bigint, p_lat double precision, p_lon double precision, p_acc double precision); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_evento_qui(p_id bigint, p_lat double precision, p_lon double precision, p_acc double precision) TO authenticated;

--
-- Name: FUNCTION world_fav_set(p_user uuid, p_on boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_fav_set(p_user uuid, p_on boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_fav_set(p_user uuid, p_on boolean) TO authenticated;

--
-- Name: FUNCTION world_favs_list(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_favs_list() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_favs_list() TO authenticated;

--
-- Name: FUNCTION world_feed_list(p_scope text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_feed_list(p_scope text) TO authenticated;

--
-- Name: FUNCTION world_find(p_q text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_find(p_q text) TO authenticated;

--
-- Name: FUNCTION world_fortezze(p_minlat double precision, p_minlon double precision, p_maxlat double precision, p_maxlon double precision); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_fortezze(p_minlat double precision, p_minlon double precision, p_maxlat double precision, p_maxlon double precision) TO authenticated;

--
-- Name: FUNCTION world_foto_segnala(p_path text, p_motivo text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_foto_segnala(p_path text, p_motivo text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_foto_segnala(p_path text, p_motivo text) TO authenticated;

--
-- Name: FUNCTION world_gemme_converti(p_ris text, p_gemme integer, p_chiave text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_gemme_converti(p_ris text, p_gemme integer, p_chiave text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_gemme_converti(p_ris text, p_gemme integer, p_chiave text) TO authenticated;

--
-- Name: FUNCTION world_gemme_info(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_gemme_info() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_gemme_info() TO authenticated;

--
-- Name: FUNCTION world_gemme_legacy_segna(p_n integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_gemme_legacy_segna(p_n integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_gemme_legacy_segna(p_n integer) TO authenticated;

--
-- Name: FUNCTION world_gemme_prova(p_pacchetto text, p_chiave text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_gemme_prova(p_pacchetto text, p_chiave text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_gemme_prova(p_pacchetto text, p_chiave text) TO authenticated;

--
-- Name: FUNCTION world_gift_claim(p_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_gift_claim(p_id bigint) TO authenticated;

--
-- Name: FUNCTION world_gifts_in(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_gifts_in() TO authenticated;

--
-- Name: FUNCTION world_gioco_sequenza(p_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_gioco_sequenza(p_id bigint) TO authenticated;

--
-- Name: FUNCTION world_give(p_to uuid, p_kind text, p_amount integer, p_loan boolean); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_give(p_to uuid, p_kind text, p_amount integer, p_loan boolean) TO authenticated;

--
-- Name: FUNCTION world_gruppi_miei(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_gruppi_miei() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_gruppi_miei() TO authenticated;

--
-- Name: FUNCTION world_gruppo_aggiungi(p_id bigint, p_uid uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_gruppo_aggiungi(p_id bigint, p_uid uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_gruppo_aggiungi(p_id bigint, p_uid uuid) TO authenticated;

--
-- Name: FUNCTION world_gruppo_cancella(p_mid bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_gruppo_cancella(p_mid bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_gruppo_cancella(p_mid bigint) TO authenticated;

--
-- Name: FUNCTION world_gruppo_crea(p_nome text, p_membri uuid[]); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_gruppo_crea(p_nome text, p_membri uuid[]) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_gruppo_crea(p_nome text, p_membri uuid[]) TO authenticated;

--
-- Name: FUNCTION world_gruppo_esci(p_id bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_gruppo_esci(p_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_gruppo_esci(p_id bigint) TO authenticated;

--
-- Name: FUNCTION world_gruppo_msgs(p_id bigint, p_dopo bigint, p_prima bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_gruppo_msgs(p_id bigint, p_dopo bigint, p_prima bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_gruppo_msgs(p_id bigint, p_dopo bigint, p_prima bigint) TO authenticated;

--
-- Name: FUNCTION world_gruppo_rinomina(p_id bigint, p_nome text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_gruppo_rinomina(p_id bigint, p_nome text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_gruppo_rinomina(p_id bigint, p_nome text) TO authenticated;

--
-- Name: FUNCTION world_gruppo_scrivi(p_id bigint, p_body text, p_foto text, p_chiave text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_gruppo_scrivi(p_id bigint, p_body text, p_foto text, p_chiave text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_gruppo_scrivi(p_id bigint, p_body text, p_foto text, p_chiave text) TO authenticated;

--
-- Name: FUNCTION world_guardiano(p_target text, p_diff text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_guardiano(p_target text, p_diff text, p_lat double precision, p_lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_guardiano(p_target text, p_diff text, p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_help_list(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_help_list() TO authenticated;

--
-- Name: FUNCTION world_home_vis(p_vis text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_home_vis(p_vis text) TO authenticated;

--
-- Name: FUNCTION world_house_answer(p_from uuid, p_yes boolean); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_house_answer(p_from uuid, p_yes boolean) TO authenticated;

--
-- Name: FUNCTION world_house_info(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_house_info() TO authenticated;

--
-- Name: FUNCTION world_house_invite(p_to uuid); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_house_invite(p_to uuid) TO authenticated;

--
-- Name: FUNCTION world_house_leave(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_house_leave() TO authenticated;

--
-- Name: FUNCTION world_house_log(p_bid text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_house_log(p_bid text) TO authenticated;

--
-- Name: FUNCTION world_incontro_fuggi(p_id bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_incontro_fuggi(p_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_incontro_fuggi(p_id bigint) TO authenticated;

--
-- Name: FUNCTION world_integrita(p_bid text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_integrita(p_bid text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_integrita(p_bid text) TO authenticated;

--
-- Name: FUNCTION world_inviter(p_code text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_inviter(p_code text) TO anon;
GRANT ALL ON FUNCTION public.world_inviter(p_code text) TO authenticated;

--
-- Name: FUNCTION world_loans(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_loans() TO authenticated;

--
-- Name: FUNCTION world_m2_cfg(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_m2_cfg() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_m2_cfg() TO authenticated;

--
-- Name: FUNCTION world_mezzi_info(p_km numeric); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_mezzi_info(p_km numeric) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_mezzi_info(p_km numeric) TO authenticated;

--
-- Name: FUNCTION world_mezzo(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_mezzo() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_mezzo() TO authenticated;

--
-- Name: FUNCTION world_mezzo_scegli(p_mz text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_mezzo_scegli(p_mz text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_mezzo_scegli(p_mz text) TO authenticated;

--
-- Name: FUNCTION world_mine(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_mine() TO authenticated;

--
-- Name: FUNCTION world_mine2(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_mine2() TO authenticated;

--
-- Name: FUNCTION world_missioni(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_missioni() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_missioni() TO authenticated;

--
-- Name: FUNCTION world_my_defense(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_my_defense() TO authenticated;

--
-- Name: FUNCTION world_my_effects(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_my_effects() TO authenticated;

--
-- Name: FUNCTION world_near_survivors(p_lat double precision, p_lon double precision, p_km double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_near_survivors(p_lat double precision, p_lon double precision, p_km double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_near_survivors(p_lat double precision, p_lon double precision, p_km double precision) TO authenticated;

--
-- Name: FUNCTION world_orde_mie(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_orde_mie() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_orde_mie() TO authenticated;

--
-- Name: FUNCTION world_partenza_set(p_bid text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_partenza_set(p_bid text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_partenza_set(p_bid text) TO authenticated;

--
-- Name: FUNCTION world_pista_info(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_pista_info() TO authenticated;

--
-- Name: FUNCTION world_pista_riscatta(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_pista_riscatta() TO authenticated;

--
-- Name: FUNCTION world_player(p_user uuid); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_player(p_user uuid) TO authenticated;

--
-- Name: FUNCTION world_player_extra(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_player_extra(p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_player_extra(p_user uuid) TO authenticated;

--
-- Name: FUNCTION world_posto_visita(p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_mylat double precision, p_mylon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_posto_visita(p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_mylat double precision, p_mylon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_posto_visita(p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_mylat double precision, p_mylon double precision) TO authenticated;

--
-- Name: FUNCTION world_prepare(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_prepare() TO authenticated;

--
-- Name: FUNCTION world_pres_fortifica(p_id text, p_kind text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_pres_fortifica(p_id text, p_kind text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_pres_fortifica(p_id text, p_kind text) TO authenticated;

--
-- Name: FUNCTION world_presenza(p_lat double precision, p_lon double precision, p_acc double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_presenza(p_lat double precision, p_lon double precision, p_acc double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_presenza(p_lat double precision, p_lon double precision, p_acc double precision) TO authenticated;

--
-- Name: FUNCTION world_presidi_list(p_minlat double precision, p_minlon double precision, p_maxlat double precision, p_maxlon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_presidi_list(p_minlat double precision, p_minlon double precision, p_maxlat double precision, p_maxlon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_presidi_list(p_minlat double precision, p_minlon double precision, p_maxlat double precision, p_maxlon double precision) TO anon;
GRANT ALL ON FUNCTION public.world_presidi_list(p_minlat double precision, p_minlon double precision, p_maxlat double precision, p_maxlon double precision) TO authenticated;

--
-- Name: FUNCTION world_presidi_seed(p jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_presidi_seed(p jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_presidi_seed(p jsonb) TO authenticated;

--
-- Name: FUNCTION world_presidio_guardia(p_id text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_presidio_guardia(p_id text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_presidio_guardia(p_id text) TO authenticated;

--
-- Name: FUNCTION world_presidio_lascia(p_id text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_presidio_lascia(p_id text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_presidio_lascia(p_id text) TO authenticated;

--
-- Name: FUNCTION world_presidio_occupa(p_id text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_presidio_occupa(p_id text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_presidio_occupa(p_id text) TO authenticated;

--
-- Name: FUNCTION world_profilo_get(p_uid uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_profilo_get(p_uid uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_profilo_get(p_uid uuid) TO authenticated;

--
-- Name: FUNCTION world_profilo_set(p_bio text, p_foto text, p_foto_vis text, p_dm_da text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_profilo_set(p_bio text, p_foto text, p_foto_vis text, p_dm_da text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_profilo_set(p_bio text, p_foto text, p_foto_vis text, p_dm_da text) TO authenticated;

--
-- Name: FUNCTION world_quote(p_bid text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_quote(p_bid text, p_lat double precision, p_lon double precision) TO anon;
GRANT ALL ON FUNCTION public.world_quote(p_bid text, p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_raduno_annulla(p_raduno bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_raduno_annulla(p_raduno bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_raduno_annulla(p_raduno bigint) TO authenticated;

--
-- Name: FUNCTION world_raduno_crea(p_alleanza bigint, p_user uuid, p_bid text, p_minuti integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_raduno_crea(p_alleanza bigint, p_user uuid, p_bid text, p_minuti integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_raduno_crea(p_alleanza bigint, p_user uuid, p_bid text, p_minuti integer) TO authenticated;

--
-- Name: FUNCTION world_raduno_parti(p_raduno bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_raduno_parti(p_raduno bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_raduno_parti(p_raduno bigint) TO authenticated;

--
-- Name: FUNCTION world_raduno_unisciti(p_raduno bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_raduno_unisciti(p_raduno bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_raduno_unisciti(p_raduno bigint) TO authenticated;

--
-- Name: FUNCTION world_raid_claim(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_raid_claim() TO authenticated;

--
-- Name: FUNCTION world_raid_status(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_raid_status() TO anon;
GRANT ALL ON FUNCTION public.world_raid_status() TO authenticated;

--
-- Name: FUNCTION world_raid_view(p_minlat double precision, p_minlon double precision, p_maxlat double precision, p_maxlon double precision); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_raid_view(p_minlat double precision, p_minlon double precision, p_maxlat double precision, p_maxlon double precision) TO anon;
GRANT ALL ON FUNCTION public.world_raid_view(p_minlat double precision, p_minlon double precision, p_maxlat double precision, p_maxlon double precision) TO authenticated;

--
-- Name: FUNCTION world_rank(p_scope text, p_period text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_rank(p_scope text, p_period text) TO authenticated;

--
-- Name: FUNCTION world_rank_alleanze(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_rank_alleanze() TO authenticated;
GRANT ALL ON FUNCTION public.world_rank_alleanze() TO anon;

--
-- Name: FUNCTION world_rank_lega(p_period text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_rank_lega(p_period text) TO authenticated;

--
-- Name: FUNCTION world_resources(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_resources() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_resources() TO authenticated;

--
-- Name: FUNCTION world_reward(p_amount integer, p_reason text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_reward(p_amount integer, p_reason text) TO authenticated;

--
-- Name: FUNCTION world_rinforza(p_att bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_rinforza(p_att bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_rinforza(p_att bigint) TO authenticated;

--
-- Name: FUNCTION world_rinforzi_chiedi(p_att bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_rinforzi_chiedi(p_att bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_rinforzi_chiedi(p_att bigint) TO authenticated;

--
-- Name: FUNCTION world_rinforzi_info(p_att bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_rinforzi_info(p_att bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_rinforzi_info(p_att bigint) TO authenticated;

--
-- Name: FUNCTION world_ripara(p_bid text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_ripara(p_bid text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_ripara(p_bid text) TO authenticated;

--
-- Name: FUNCTION world_rivals(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_rivals() TO authenticated;

--
-- Name: FUNCTION world_rubrica(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_rubrica() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_rubrica() TO authenticated;

--
-- Name: FUNCTION world_saccheggia(p_user uuid); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_saccheggia(p_user uuid) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_saccheggia(p_user uuid) TO authenticated;

--
-- Name: FUNCTION world_scontri_miei(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_scontri_miei() TO authenticated;

--
-- Name: FUNCTION world_scontro_fine(p_id bigint, p_esito text, p_colpi integer, p_zvita integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_scontro_fine(p_id bigint, p_esito text, p_colpi integer, p_zvita integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_scontro_fine(p_id bigint, p_esito text, p_colpi integer, p_zvita integer) TO authenticated;

--
-- Name: FUNCTION world_scontro_info(p_zid text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_scontro_info(p_zid text) TO authenticated;

--
-- Name: FUNCTION world_scontro_inizia(p_id bigint); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_scontro_inizia(p_id bigint) TO authenticated;

--
-- Name: FUNCTION world_scontro_parti(p_zid text, p_modo text, p_diff text, p_lat double precision, p_lon double precision, p_acc double precision); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_scontro_parti(p_zid text, p_modo text, p_diff text, p_lat double precision, p_lon double precision, p_acc double precision) TO authenticated;

--
-- Name: FUNCTION world_scontro_subito(p_id bigint, p_costo_visto integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_scontro_subito(p_id bigint, p_costo_visto integer) TO authenticated;

--
-- Name: FUNCTION world_score(p_user uuid, p_period text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_score(p_user uuid, p_period text) TO authenticated;

--
-- Name: FUNCTION world_seen(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_seen() TO authenticated;

--
-- Name: FUNCTION world_sell(p_bid text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_sell(p_bid text) TO authenticated;

--
-- Name: FUNCTION world_send_attack(p_target uuid); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_send_attack(p_target uuid) TO authenticated;

--
-- Name: FUNCTION world_send_curse(p_target uuid, p_kind text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_send_curse(p_target uuid, p_kind text) TO authenticated;

--
-- Name: FUNCTION world_send_help(p_target uuid); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_send_help(p_target uuid) TO authenticated;

--
-- Name: FUNCTION world_set_home(p_kind text, p_unit text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_set_home(p_kind text, p_unit text) TO authenticated;

--
-- Name: FUNCTION world_set_mezzo_vero(p_mezzo text, p_dot integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_set_mezzo_vero(p_mezzo text, p_dot integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_set_mezzo_vero(p_mezzo text, p_dot integer) TO authenticated;

--
-- Name: FUNCTION world_set_realshield(p_lvl integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_set_realshield(p_lvl integer) TO authenticated;

--
-- Name: FUNCTION world_sfida_quartiere(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_sfida_quartiere() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_sfida_quartiere() TO authenticated;

--
-- Name: FUNCTION world_shape_get(p_k text, p_kind text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_shape_get(p_k text, p_kind text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_shape_get(p_k text, p_kind text) TO authenticated;

--
-- Name: FUNCTION world_shape_put(p_k text, p_kind text, p_val jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_shape_put(p_k text, p_kind text, p_val jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_shape_put(p_k text, p_kind text, p_val jsonb) TO authenticated;

--
-- Name: FUNCTION world_shout(p_to uuid, p_code integer); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_shout(p_to uuid, p_code integer) TO authenticated;

--
-- Name: FUNCTION world_sped_parti(p_kind text, p_nome text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_sped_parti(p_kind text, p_nome text, p_lat double precision, p_lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_sped_parti(p_kind text, p_nome text, p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_sped_parti_da(p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint, p_casa text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_sped_parti_da(p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint, p_casa text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_sped_parti_da(p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint, p_casa text) TO authenticated;

--
-- Name: FUNCTION world_sped_parti_unita(p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_sped_parti_unita(p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_sped_parti_unita(p_kind text, p_nome text, p_lat double precision, p_lon double precision, p_compagno bigint) TO authenticated;

--
-- Name: FUNCTION world_sped_raccogli(p_id bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_sped_raccogli(p_id bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_sped_raccogli(p_id bigint) TO authenticated;

--
-- Name: FUNCTION world_squadra_cura(p_id bigint, p_punti integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_squadra_cura(p_id bigint, p_punti integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_squadra_cura(p_id bigint, p_punti integer) TO authenticated;

--
-- Name: FUNCTION world_squadra_info(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_squadra_info() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_squadra_info() TO authenticated;

--
-- Name: FUNCTION world_squadra_porta(p_n integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_squadra_porta(p_n integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_squadra_porta(p_n integer) TO authenticated;

--
-- Name: FUNCTION world_squadra_recluta(p_offerta bigint, p_bid text, p_spec text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_squadra_recluta(p_offerta bigint, p_bid text, p_spec text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_squadra_recluta(p_offerta bigint, p_bid text, p_spec text) TO authenticated;

--
-- Name: FUNCTION world_squadra_rifiuta(p_offerta bigint); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_squadra_rifiuta(p_offerta bigint) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_squadra_rifiuta(p_offerta bigint) TO authenticated;

--
-- Name: FUNCTION world_squadra_specializza(p_id bigint, p_spec text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_squadra_specializza(p_id bigint, p_spec text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_squadra_specializza(p_id bigint, p_spec text) TO authenticated;

--
-- Name: FUNCTION world_squadra_sposta(p_id bigint, p_bid text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_squadra_sposta(p_id bigint, p_bid text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_squadra_sposta(p_id bigint, p_bid text) TO authenticated;

--
-- Name: FUNCTION world_squadra_tieni(p_tieni bigint[]); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_squadra_tieni(p_tieni bigint[]) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_squadra_tieni(p_tieni bigint[]) TO authenticated;

--
-- Name: FUNCTION world_status_extra(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_status_extra() TO authenticated;

--
-- Name: FUNCTION world_sup_abilita(p_k text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_sup_abilita(p_k text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_sup_abilita(p_k text) TO authenticated;

--
-- Name: FUNCTION world_sup_crea(p_nome text, p_avatar jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_sup_crea(p_nome text, p_avatar jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_sup_crea(p_nome text, p_avatar jsonb) TO authenticated;

--
-- Name: FUNCTION world_sup_equip(p_k text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_sup_equip(p_k text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_sup_equip(p_k text) TO authenticated;

--
-- Name: FUNCTION world_sup_extra(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_sup_extra() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_sup_extra() TO authenticated;

--
-- Name: FUNCTION world_sup_info(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_sup_info() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_sup_info() TO authenticated;

--
-- Name: FUNCTION world_sup_potenzia(p_stat text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_sup_potenzia(p_stat text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_sup_potenzia(p_stat text) TO authenticated;

--
-- Name: FUNCTION world_sup_profilo(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_sup_profilo() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_sup_profilo() TO authenticated;

--
-- Name: FUNCTION world_sup_serie(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_sup_serie() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_sup_serie() TO authenticated;

--
-- Name: FUNCTION world_sup_share(p_dove text); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_sup_share(p_dove text) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_sup_share(p_dove text) TO authenticated;

--
-- Name: FUNCTION world_team_bonus(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_team_bonus() TO authenticated;

--
-- Name: FUNCTION world_threats(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_threats() TO authenticated;

--
-- Name: FUNCTION world_trade(p_kind text, p_n integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_trade(p_kind text, p_n integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_trade(p_kind text, p_n integer) TO authenticated;

--
-- Name: FUNCTION world_unita_osm(p_bid text, p_lat double precision, p_lon double precision, p_n integer, p_tipo text, p_membri jsonb); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_unita_osm(p_bid text, p_lat double precision, p_lon double precision, p_n integer, p_tipo text, p_membri jsonb) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_unita_osm(p_bid text, p_lat double precision, p_lon double precision, p_n integer, p_tipo text, p_membri jsonb) TO authenticated;

--
-- Name: FUNCTION world_unita_set(p_n integer); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_unita_set(p_n integer) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_unita_set(p_n integer) TO authenticated;

--
-- Name: FUNCTION world_upgrade(p_bid text); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_upgrade(p_bid text) TO authenticated;

--
-- Name: FUNCTION world_view(p_minlat double precision, p_minlon double precision, p_maxlat double precision, p_maxlon double precision); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_view(p_minlat double precision, p_minlon double precision, p_maxlat double precision, p_maxlon double precision) TO anon;
GRANT ALL ON FUNCTION public.world_view(p_minlat double precision, p_minlon double precision, p_maxlat double precision, p_maxlon double precision) TO authenticated;

--
-- Name: FUNCTION world_welcome(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.world_welcome() TO authenticated;

--
-- Name: FUNCTION world_zombie_fine(p_id bigint, p_vinto boolean); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_zombie_fine(p_id bigint, p_vinto boolean) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_zombie_fine(p_id bigint, p_vinto boolean) TO authenticated;

--
-- Name: FUNCTION world_zombie_lotta(p_id text, p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_zombie_lotta(p_id text, p_lat double precision, p_lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_zombie_lotta(p_id text, p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_zombie_vicini(p_lat double precision, p_lon double precision); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_zombie_vicini(p_lat double precision, p_lon double precision) FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_zombie_vicini(p_lat double precision, p_lon double precision) TO authenticated;

--
-- Name: FUNCTION world_zombipedia(); Type: ACL; Schema: public; Owner: -
--

REVOKE ALL ON FUNCTION public.world_zombipedia() FROM PUBLIC;
GRANT ALL ON FUNCTION public.world_zombipedia() TO authenticated;

--
-- Name: FUNCTION zsh_stats(); Type: ACL; Schema: public; Owner: -
--

GRANT ALL ON FUNCTION public.zsh_stats() TO anon;
GRANT ALL ON FUNCTION public.zsh_stats() TO authenticated;

--
-- Name: TABLE world_dm; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT ON TABLE public.world_dm TO authenticated;

--
-- Name: TABLE world_gruppi_msg; Type: ACL; Schema: public; Owner: -
--

GRANT SELECT ON TABLE public.world_gruppi_msg TO authenticated;

--
-- PostgreSQL database dump complete
--

