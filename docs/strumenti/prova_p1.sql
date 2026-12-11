-- Prova della prima passata (migrazione 078) sul Postgres di prova: nomi delle case, avvisi degli eventi per casa e
-- per posizione (Volta Mantovana e Tokyo), un avviso per evento, azione dalla casa scelta, Lente sul posto, bacheca.
-- Lancio: psql -h <cartella di db_locale.sh> -p 5499 -U postgres -d zsh -f docs/strumenti/prova_p1.sql → "PRIMA PASSATA OK".
-- Tutto in una transazione annullata alla fine: non lascia dati.
\set ON_ERROR_STOP 1
\set QUIET 1
\pset tuples_only on
\o /dev/null
begin;
create or replace function pg_temp.ok(c boolean, t text) returns void language plpgsql as $$ begin if not coalesce(c,false) then raise exception 'FALLITA: %', t; end if; raise notice 'ok: %', t; end $$;
create or replace function pg_temp.io(u text) returns void language plpgsql as $$ begin perform set_config('request.jwt.claim.sub', u, false); end $$;
create or replace function pg_temp.j(x json) returns jsonb language sql as $$ select x::jsonb $$;
-- evento finto in un punto preciso
create or replace function pg_temp.evt(k text, la double precision, lo double precision) returns bigint language sql as $$
  insert into public.world_eventi(kind, nome, lat, lon, cella, end_at, hp, hp_max, posti)
  values (k, k, la, lo, public.w_cella(la, lo), now() + interval '30 minutes', case when public.w_evt_stile(k) = 'nido' then 30 else 0 end,
          case when public.w_evt_stile(k) = 'nido' then 30 else 0 end, 3) returning id $$;
-- punto a m metri a nord
create or replace function pg_temp.nord(la double precision, m double precision) returns double precision language sql as $$ select la + m / (public.w_km(0, 0, 1, 0) * 1000) $$;
create or replace function pg_temp.feed(u uuid, e bigint) returns setof public.world_feed language sql as $$
  select * from public.world_feed where target = u and kind = 'evento' and split_part(info, '|', 2) = e::text $$;
\set U '''a0000000-0000-0000-0000-0000000a7001'''
\set V '''a0000000-0000-0000-0000-0000000a7002'''
insert into auth.users(id) values (:U), (:V) on conflict do nothing;
select public.w_wallet(:U), public.w_sup(:U), public.w_wallet(:V), public.w_sup(:V);
update world_wallet set cibo = 500, carb = 500 where user_id in (:U, :V);
update world_superstite set energia = 20 where user_id in (:U, :V);
-- tutto il resto del mondo spento, così contano solo gli eventi della prova
update world_eventi set stato = 'finito' where stato = 'attivo';
delete from world_posizioni;
-- U: casa vera a Volta Mantovana e casa comprata a Shibuya (Tokyo); V: nessuna casa
insert into world_homes(user_id, building_id, lat, lon, status) values (:U, 'pVolta', 45.3203, 10.6587, 'home') on conflict do nothing;
insert into world_buildings(building_id, lat, lon, owner, paid) values ('pShibuya', 35.6595, 139.7005, :U, 100) on conflict do nothing;
select pg_temp.io(:U);

-- ===== nomi delle case
select pg_temp.ok((pg_temp.j(public.world_casa_nome_set('pShibuya', '  Rifugio  Shibuya|<b> '))->>'ok')::boolean, 'nome alla casa di Tokyo');
select pg_temp.ok((select nome from world_case_nomi where user_id = :U and bid = 'pShibuya') = 'Rifugio Shibuya b', 'nome pulito (spazi, | e < > tolti)');
select pg_temp.ok((pg_temp.j(public.world_casa_localita_set('pShibuya', 'Tokyo'))->>'ok')::boolean, 'località della casa di Tokyo');
select public.world_casa_nome_set('pShibuya', 'Rifugio Shibuya');
select pg_temp.ok(public.w_casa_etichetta(:U, 'pShibuya') = 'Rifugio Shibuya · Tokyo', 'etichetta negli avvisi: «Rifugio Shibuya · Tokyo»');
select pg_temp.ok(public.w_casa_etichetta(:U, 'pVolta') = 'Casa tua', 'casa senza nome: «Casa tua»');
select pg_temp.ok(not (pg_temp.j(public.world_casa_nome_set('nonmia', 'X'))->>'ok')::boolean, 'non si rinomina una casa non tua');
select pg_temp.ok((select (x->'houses'->0->>'nome') from (select pg_temp.j(public.world_mine()) x) y) = 'Rifugio Shibuya', 'world_mine dà il nome');
select pg_temp.ok((select count(*) from json_array_elements(public.world_case_nomi())) = 1, 'world_case_nomi: solo le mie case con nome');

-- ===== (1) sono a Volta con casa a Tokyo: boss/nido vicino a Rifugio Shibuya
select pg_temp.ok((pg_temp.j(public.world_posizione_set(45.3210, 10.6590, 20))->>'ok')::boolean, 'posizione a Volta registrata');
update world_eventi set stato = 'finito' where stato = 'attivo';   -- l'evento nato vicino a Volta non serve qui
select pg_temp.evt('nido', pg_temp.nord(35.6595, 1200), 139.7005) as e1 \gset
select public.w_eventi_avvisa(null, null);
select pg_temp.ok((select count(*) from pg_temp.feed(:U, :e1)) = 1, '(1) un avviso del nido di Tokyo');
select pg_temp.ok((select split_part(info, '|', 4) || '/' || split_part(info, '|', 5) from pg_temp.feed(:U, :e1)) = 'Rifugio Shibuya · Tokyo/',
  '(1) l’avviso nomina «Rifugio Shibuya · Tokyo» e non dice «vicino a te»');
select public.w_eventi_avvisa(null, null);
select pg_temp.ok((select count(*) from pg_temp.feed(:U, :e1)) = 1, 'un avviso solo anche al secondo giro (niente doppioni)');
select pg_temp.j(public.world_evento_info(:e1, 45.3210, 10.6590, 20)) i1 \gset
select pg_temp.ok(not (:'i1'::jsonb->>'qui_ok')::boolean and (:'i1'::jsonb->'case'->0->>'bid') = 'pShibuya' and (:'i1'::jsonb->'case'->0->>'copre')::boolean,
  '(1) scheda: la Lente no (sono a Volta), la casa di Tokyo copre l’evento');
select pg_temp.ok(not (pg_temp.j(public.world_evento_azione_da(:e1, 'pVolta'))->>'ok')::boolean, '(1) dalla casa di Volta no (fuori raggio)');
select pg_temp.ok(not (pg_temp.j(public.world_evento_qui(:e1, 45.3210, 10.6590, 10))->>'ok')::boolean, '(1) di persona da Volta no');
select pg_temp.j(public.world_evento_azione_da(:e1, 'pShibuya')) a1 \gset
select pg_temp.ok((:'a1'::jsonb->>'ok')::boolean, '(1) il superstite parte da Rifugio Shibuya e colpisce');
select pg_temp.ok((select energia from world_superstite where user_id = :U) = 19, '(1) costa 1 energia');

-- ===== (2) V a Tokyo senza case: cassa a 950 m sì, a 1.050 m no
select pg_temp.io(:V);
select pg_temp.evt('cassa', pg_temp.nord(35.6800, 950), 139.7600) as c950 \gset
select pg_temp.evt('cassa', pg_temp.nord(35.6800, 1050), 139.7600) as c1050 \gset
select pg_temp.evt('cassa', pg_temp.nord(35.6800, 998), 139.7600) as c998 \gset
select pg_temp.ok(not (pg_temp.j(public.world_posizione_set(35.6800, 139.7600, 150))->>'ok')::boolean, '(2) posizione imprecisa (150 m) rifiutata');
select pg_temp.ok((pg_temp.j(public.world_posizione_set(35.6800, 139.7600, 15))->>'ok')::boolean, '(2) posizione a Tokyo registrata');
select pg_temp.ok((select count(*) from pg_temp.feed(:V, :c950)) = 1 and (select split_part(info, '|', 5) from pg_temp.feed(:V, :c950)) = '950',
  '(2) avviso della cassa a 950 m con la distanza');
select pg_temp.ok((select count(*) from pg_temp.feed(:V, :c998)) = 1, '(2) cassa a 998 m (dentro i 1.000 m) avvisata');
select pg_temp.ok((select count(*) from pg_temp.feed(:V, :c1050)) = 0, '(2) cassa a 1.050 m fuori dagli avvisi personali');
select pg_temp.ok((select split_part(info, '|', 4) from pg_temp.feed(:V, :c950)) = '', '(2) senza case: nessuna casa nell’avviso');
select pg_temp.ok(not (pg_temp.j(public.world_evento_azione(:c950))->>'ok')::boolean, '(2) senza case non si manda il superstite');
select pg_temp.ok(not (pg_temp.j(public.world_evento_qui(:c950, 35.6800, 139.7600, 15))->>'ok')::boolean, '(2) a 950 m non si ritira (bisogna avvicinarsi)');
select pg_temp.ok(not (pg_temp.j(public.world_evento_qui(:c950, pg_temp.nord(35.6800, 870), 139.7600, 15))->>'ok')::boolean, '(2) a 80 m (oltre 60 + 15) no');
select pg_temp.ok((pg_temp.j(public.world_evento_qui(:c950, pg_temp.nord(35.6800, 900), 139.7600, 15))->>'ok')::boolean, '(2) a 50 m con la Lente: ritirata');
select pg_temp.ok(not (pg_temp.j(public.world_evento_qui(:c950, pg_temp.nord(35.6800, 900), 139.7600, 15))->>'ok')::boolean, '(2) una volta sola');
select pg_temp.ok((select count(*) from world_eventi_azioni where evento_id = :c950 and user_id = :V) = 1, '(2) un solo accredito registrato');
-- posizione vecchia: niente avvisi personali
select pg_temp.evt('cassa', pg_temp.nord(35.6800, 300), 139.7600) as cvecchia \gset
update world_posizioni set at = now() - interval '40 minutes' where user_id = :V;
select public.w_eventi_avvisa(null, null);
select pg_temp.ok((select count(*) from pg_temp.feed(:V, :cvecchia)) = 0, '(2) con una posizione di 40 minuti fa gli avvisi personali si fermano');

-- ===== (3) a Tokyo con due case che coprono la stessa cassa: un avviso con entrambe e «vicino a te»
select pg_temp.io(:U);
insert into world_buildings(building_id, lat, lon, owner, paid) values ('pShibuya2', 35.6600, 139.7050, :U, 100) on conflict do nothing;
select public.world_casa_nome_set('pShibuya2', 'Base Dogenzaka');
select public.world_posizione_set(35.6610, 139.7030, 20);
select pg_temp.evt('cassa', 35.6620, 139.7030) as c3 \gset
select public.w_eventi_avvisa(null, null);
select pg_temp.ok((select count(*) from pg_temp.feed(:U, :c3)) = 1, '(3) un avviso solo per la cassa coperta da due case');
select pg_temp.ok((select split_part(info, '|', 4) like '%Rifugio Shibuya · Tokyo%' and split_part(info, '|', 4) like '%Base Dogenzaka%'
  and split_part(info, '|', 5) <> '' from pg_temp.feed(:U, :c3)), '(3) l’avviso nomina le due case e dice anche «vicino a te»');
select pg_temp.ok((pg_temp.j(public.world_evento_qui(:c3, 35.6620, 139.7031, 10))->>'ok')::boolean, '(3) ritiro con la Lente sul posto');
-- due eventi diversi = due avvisi
select pg_temp.evt('farmacia', 35.6630, 139.7030) as c3b \gset
select public.w_eventi_avvisa(null, null);
select pg_temp.ok((select count(*) from pg_temp.feed(:U, :c3b)) = 1, '(3) un altro evento ha il suo avviso');

-- ===== (5) rinomino una casa: il prossimo avviso ha il nome nuovo
select public.world_casa_nome_set('pShibuya2', 'Covo Hachiko');
select pg_temp.evt('auto', 35.6610, 139.7100) as c5 \gset
select public.w_eventi_avvisa(null, null);
select pg_temp.ok((select split_part(info, '|', 4) like '%Covo Hachiko%' from pg_temp.feed(:U, :c5)), '(5) il prossimo avviso usa il nome nuovo');

-- ===== casa coperta, giocatore lontano (Volta): avviso solo per la casa e azione dalla casa
select public.world_posizione_set(45.3210, 10.6590, 20);
select pg_temp.evt('cani', 35.6610, 139.7200) as c6 \gset
select public.w_eventi_avvisa(null, null);
select pg_temp.ok((select split_part(info, '|', 5) = '' and split_part(info, '|', 4) <> '' from pg_temp.feed(:U, :c6)), 'casa in raggio, io lontano: avviso solo per la casa');
select pg_temp.ok((pg_temp.j(public.world_evento_azione_da(:c6, 'pShibuya2'))->>'ok')::boolean, 'casa in raggio, io lontano: azione dalla casa');
-- nessuna delle due: evento a 20 km da tutto
select pg_temp.evt('nido', 35.85, 139.95) as c7 \gset
select public.w_eventi_avvisa(null, null);
select pg_temp.ok((select count(*) from pg_temp.feed(:U, :c7)) = 0, 'nessuna condizione: nessun avviso');
select pg_temp.ok(not (pg_temp.j(public.world_evento_azione(:c7))->>'ok')::boolean, 'nessuna condizione: nessuna azione dalla casa');
select pg_temp.ok(not (pg_temp.j(public.world_evento_qui(:c7, 45.3210, 10.6590, 10))->>'ok')::boolean, 'nessuna condizione: nessuna azione con la Lente');

-- ===== eventi diversi per zona e premi
select pg_temp.ok((select count(distinct public.w_evt_tema(g || ':' || g)) from generate_series(1, 60) g) >= 3, 'temi diversi da zona a zona');
select pg_temp.ok((select count(distinct k) from (select public.w_evt_scegli('1:1', false) k from generate_series(1, 200)) x) >= 4, 'eventi di tipi diversi nella stessa zona');
select public.w_evento_crea(10.0, 10.0, 0.3, 1.5, 2);
select pg_temp.ok((select bool_and(molt between 0.8 and 1.4) from world_eventi where cella = public.w_cella(10.0, 10.0)), 'premi della zona fra ×0,8 e ×1,4');
select pg_temp.ok(public.w_evento_crea(10.0, 10.0, 0.3, 1.5, 2) is null, 'nella stessa cella al massimo un evento ogni 40 minuti');
-- il giro crea eventi intorno a una casa anche se il proprietario non apre l'app da giorni
update world_eventi set stato = 'finito' where stato = 'attivo';
update world_eventi set start_at = now() - interval '2 hours' where cella = public.w_cella(45.3203, 10.6587);
select public.w_eventi_tick();
select pg_temp.ok(exists (select 1 from world_eventi where stato = 'attivo' and public.w_km(lat, lon, 45.3203, 10.6587) < 1.6), 'il giro crea un evento vicino alla casa di Volta');

-- ===== bacheca: togli una, togli le vecchie, le azioni da fare restano
insert into world_feed(kind, actor, target, info, created_at) values ('ally_req', :V, :U, '', now() - interval '1 hour'), ('regalo', :V, :U, '', now() - interval '3 days');
select id fda from world_feed where target = :U and kind = 'ally_req' order by id desc limit 1 \gset
select pg_temp.ok(not (pg_temp.j(public.world_feed_nascondi(:fda))->>'ok')::boolean, 'una richiesta da fare non si toglie');
select pg_temp.ok((pg_temp.j(public.world_feed_nascondi(:c3::bigint * 0 + (select max(id) from pg_temp.feed(:U, :c3))))->>'ok')::boolean, 'togli una notifica');
select pg_temp.ok(not exists (select 1 from public.world_feed_list('pervoi') where id = (select max(id) from pg_temp.feed(:U, :c3))), 'non compare più nell’elenco');
select pg_temp.j(public.world_feed_pulisci(2, 1000)) p1 \gset
select pg_temp.ok((:'p1'::jsonb->>'tolte')::int >= 1 and not exists (select 1 from public.world_feed_list('pervoi') where kind = 'regalo'), 'togli le più vecchie di 2 giorni');
select pg_temp.j(public.world_feed_pulisci(30, 0)) p2 \gset
select pg_temp.ok((select count(*) from public.world_feed_list('pervoi')) = 1 and exists (select 1 from public.world_feed_list('pervoi') where kind = 'ally_req'),
  'togli tutto tranne le azioni da fare');

-- ===== privilegi
select pg_temp.ok(not has_function_privilege('authenticated', 'public.w_eventi_avvisa(bigint,uuid)', 'execute'), 'w_eventi_avvisa non si chiama dall’app');
select pg_temp.ok(not has_table_privilege('authenticated', 'public.world_posizioni', 'select'), 'le posizioni non si leggono dall’app');
select pg_temp.ok((pg_temp.j(public.world_posizione_cancella())->>'ok')::boolean, 'cancella la posizione');
select pg_temp.ok(not exists (select 1 from world_posizioni where user_id = :U), 'posizione cancellata a richiesta');

\o
select 'PRIMA PASSATA OK';
rollback;
