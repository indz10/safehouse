-- Prova dei Messaggi 2.0 (migrazione 072) sul Postgres di prova: chat, rubrica, profilo, foto, gruppi, privacy, permessi.
-- Lancio: psql -h <cartella di db_locale.sh> -p 5499 -U postgres -d zsh -f docs/strumenti/prova_messaggi2.sql → "MESSAGGI 2.0 OK".
-- Tutto in una transazione annullata alla fine: non lascia dati.
\set ON_ERROR_STOP 1
\set QUIET 1
begin;
create or replace function pg_temp.ok(c boolean, t text) returns void language plpgsql as $$ begin if not coalesce(c,false) then raise exception 'FALLITA: %', t; end if; raise notice 'ok: %', t; end $$;
create or replace function pg_temp.io(u text) returns void language plpgsql as $$ begin perform set_config('request.jwt.claim.sub', u, false); end $$;
-- quattro superstiti: m1 (ale), m2 (gia), m3 (tony), m4 (sconosciuto)
insert into auth.users(id) values ('d1111111-1111-1111-1111-111111111111'),('d2222222-2222-2222-2222-222222222222'),('d3333333-3333-3333-3333-333333333333'),('d4444444-4444-4444-4444-444444444444') on conflict do nothing;
insert into profili_pubblici(user_id, nick, visibile, seen_at) values ('d1111111-1111-1111-1111-111111111111','m2ale',true,now()),('d2222222-2222-2222-2222-222222222222','m2gia',true,now()),
  ('d3333333-3333-3333-3333-333333333333','m2tony',true,now() - interval '1 hour'),('d4444444-4444-4444-4444-444444444444','m2sco',true,now()) on conflict do nothing;
\set A '''d1111111-1111-1111-1111-111111111111'''
\set B '''d2222222-2222-2222-2222-222222222222'''
\set C '''d3333333-3333-3333-3333-333333333333'''
\set Q '''d4444444-4444-4444-4444-444444444444'''
-- ===== chat affidabile
select pg_temp.io(:A);
select public.world_dm_invia(:B, 'ciao', null, 'k1')::jsonb r1 \gset
select pg_temp.ok((:'r1'::jsonb->>'ok')::boolean and (:'r1'::jsonb->>'id') is not null, 'messaggio inviato con id');
select public.world_dm_invia(:B, 'ciao', null, 'k1')::jsonb r1b \gset
select pg_temp.ok((:'r1b'::jsonb->>'doppio')::boolean and :'r1b'::jsonb->>'id' = :'r1'::jsonb->>'id', 'stessa chiave: nessun doppione');
select pg_temp.ok((select count(*) from world_dm where from_u = :A and chiave = 'k1') = 1, 'una riga sola nel database');
select pg_temp.ok((public.world_dm_invia(:B, 'ancora', null, 'k2')::jsonb->>'piano')::boolean, 'un messaggio al secondo');
update world_dm set created_at = created_at - interval '5 seconds' where from_u = :A;
select pg_temp.ok(not (public.world_dm_invia(:B, '', null, 'k3')::jsonb->>'ok')::boolean, 'messaggio vuoto rifiutato');
select pg_temp.ok(not (public.world_dm_invia(:B, repeat('x', 501), null, 'k3')::jsonb->>'ok')::boolean, 'oltre 500 caratteri rifiutato');
select pg_temp.ok(not (public.world_dm_invia(:A, 'io', null, 'k3')::jsonb->>'ok')::boolean, 'a sé stessi no');
select pg_temp.ok(not (public.world_dm_invia(:B, '', 'd2222222-2222-2222-2222-222222222222/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa.jpg', 'k3')::jsonb->>'ok')::boolean, 'foto di un altro rifiutata');
select pg_temp.ok((public.world_dm_invia(:B, '', 'd1111111-1111-1111-1111-111111111111/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa.jpg', 'k4')::jsonb->>'ok')::boolean, 'solo foto, senza testo: inviata');
-- oltre 60 messaggi (prima la chat si fermava a 60 e i nuovi non comparivano)
insert into world_dm(from_u, to_u, body, created_at) select :A, :B, 'n' || g, now() - interval '1 hour' + (g || ' seconds')::interval from generate_series(1, 70) g;
select max(id) mx from world_dm where from_u = :A \gset
select public.world_dm_list2(:B, null, null)::jsonb l1 \gset
select pg_temp.ok(json_array_length((:'l1')::json->'msgs') = 40 and (:'l1'::jsonb->>'altri')::boolean, 'prima pagina: 40 messaggi, ce ne sono altri');
select pg_temp.ok((:'l1'::jsonb->'msgs'->39->>'id')::bigint = (select max(id) from world_dm where (from_u = :A and to_u = :B) or (from_u = :B and to_u = :A)), 'l’ultimo è il più recente');
select public.world_dm_list2(:B, null, (:'l1'::jsonb->'msgs'->0->>'id')::bigint)::jsonb l2 \gset
select pg_temp.ok(json_array_length((:'l2')::json->'msgs') = 32 and not (:'l2'::jsonb->>'altri')::boolean, 'messaggi precedenti: gli altri 32 (72 in tutto)');
update world_dm set created_at = created_at - interval '5 seconds' where from_u = :A;
select public.world_dm_invia(:B, 'il 73esimo', null, 'k5')::jsonb->>'id' id73 \gset
select public.world_dm_list2(:B, :mx, null)::jsonb l3 \gset
select pg_temp.ok(json_array_length((:'l3')::json->'msgs') = 1 and :'l3'::jsonb->'msgs'->0->>'body' = 'il 73esimo', 'dopo 72 messaggi il nuovo arriva (solo i nuovi con p_dopo)');
-- letto
select pg_temp.ok((public.world_dm_list2(:B, null, null)::jsonb->>'letto_fino')::bigint = 0, 'non ancora letti');
select pg_temp.io(:B);
select public.world_dm_list2(:A, null, null)::jsonb lb \gset
select pg_temp.io(:A);
select pg_temp.ok((public.world_dm_list2(:B, null, null)::jsonb->>'letto_fino')::bigint = :id73, '✓✓ letto fino all’ultimo');
-- elimina
select pg_temp.ok((public.world_dm_cancella(:id73)::jsonb->>'ok')::boolean, 'elimina il proprio messaggio entro un’ora');
select pg_temp.ok((select cancellato and body = '' from world_dm where id = :id73), '… sparisce per tutti');
select pg_temp.io(:B);
select pg_temp.ok(not (public.world_dm_cancella((:'r1'::jsonb->>'id')::bigint)::jsonb->>'ok')::boolean, 'non si elimina il messaggio di un altro');
select pg_temp.io(:A);
select pg_temp.ok(not (public.world_dm_cancella((select min(id) from world_dm where from_u = :A and body = 'n1'))::jsonb->>'ok')::boolean, 'dopo un’ora non si elimina');
-- conversazioni
select public.world_dm_threads2()::jsonb t1 \gset
select pg_temp.ok(:'t1'::jsonb->0->>'nick' = 'm2gia' and :'t1'::jsonb->0->>'last_body' = '🗑️ Messaggio eliminato' and (:'t1'::jsonb->0->>'online')::boolean, 'conversazioni: ultima riga, online');
-- vecchia app
update world_dm set created_at = created_at - interval '5 seconds' where from_u = :A;
select pg_temp.ok((public.world_dm_send(:B, 'dalla vecchia app')::jsonb->>'ok')::boolean, 'world_dm_send (vecchie app) funziona ancora');
-- blocco
select pg_temp.io(:B);
select public.world_block(:A, true) x \gset
select pg_temp.io(:A);
update world_dm set created_at = created_at - interval '5 seconds' where from_u = :A;
select pg_temp.ok(not (public.world_dm_invia(:B, 'ci sei?', null, 'k6')::jsonb->>'ok')::boolean, 'bloccato: non si scrive');
select pg_temp.io(:B);
select public.world_block(:A, false) x \gset
-- ===== chi può scrivermi: solo contatti
select pg_temp.io(:C);
select pg_temp.ok((public.world_profilo_set('Difendo il quartiere', null, 'contatti', 'contatti')::jsonb->>'ok')::boolean, 'profilo: solo contatti');
select pg_temp.io(:Q);
select pg_temp.ok(not (public.world_dm_invia(:C, 'ciao tony', null, 'q1')::jsonb->>'ok')::boolean, 'uno sconosciuto non scrive a chi vuole solo contatti');
insert into world_favs(user_id, fav) values (:C, :A);
select pg_temp.io(:A);
select pg_temp.ok((public.world_dm_invia(:C, 'ciao tony', null, 'a1')::jsonb->>'ok')::boolean, 'un contatto (preferito) sì');
-- ===== profilo e foto
select pg_temp.ok(not (public.world_profilo_set('porco dio', null, null, null)::jsonb->>'ok')::boolean, 'presentazione volgare rifiutata');
select pg_temp.ok(not (public.world_profilo_set(repeat('a', 161), null, null, null)::jsonb->>'ok')::boolean, 'oltre 160 caratteri rifiutata');
select pg_temp.ok(not (public.world_profilo_set(null, 'd2222222-2222-2222-2222-222222222222/bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb.jpg', null, null)::jsonb->>'ok')::boolean, 'foto di un altro rifiutata');
select pg_temp.io(:C);
select pg_temp.ok((public.world_profilo_set(null, 'd3333333-3333-3333-3333-333333333333/cccccccc-cccc-cccc-cccc-cccccccccccc.jpg', null, null)::jsonb->>'ok')::boolean, 'foto profilo salvata');
select pg_temp.io(:Q);
select public.world_profilo_get(:C)::jsonb pq \gset
select pg_temp.ok(:'pq'::jsonb->>'foto' is null and :'pq'::jsonb->>'bio' = 'Difendo il quartiere' and not (:'pq'::jsonb->>'puo_scrivere')::boolean, 'foto "solo contatti": lo sconosciuto non la vede');
select pg_temp.io(:A);
select public.world_profilo_get(:C)::jsonb pa \gset
select pg_temp.ok(:'pa'::jsonb->>'foto' like 'd3333333%' and (:'pa'::jsonb->>'contatto')::boolean and not (:'pa'::jsonb->>'online')::boolean, 'il contatto vede la foto; non è online da un’ora');
select pg_temp.ok((public.world_profilo_get(:A)::jsonb->'mio'->>'dm_da') = 'tutti', 'il proprio profilo ha le impostazioni');
-- ===== rubrica
select public.world_rubrica()::jsonb rb \gset
select pg_temp.ok(exists (select 1 from jsonb_array_elements(:'rb'::jsonb) e where e->>'nick' = 'm2gia' and e->'rel' ? 'chat')
  and exists (select 1 from jsonb_array_elements(:'rb'::jsonb) e where e->>'nick' = 'm2tony')
  and not exists (select 1 from jsonb_array_elements(:'rb'::jsonb) e where e->>'nick' = 'm2sco'), 'rubrica: chi ti ha scritto e i preferiti, non gli sconosciuti');
-- ===== gruppi
select public.world_gruppo_crea('Quartiere nord', array[:B, :C, :Q]::uuid[])::jsonb g1 \gset
select pg_temp.ok((:'g1'::jsonb->>'ok')::boolean and (:'g1'::jsonb->>'membri')::int = 3, 'gruppo creato: tu + 2 contatti (lo sconosciuto non entra)');
\set G '(' :'g1' '::jsonb->>''id'')::bigint'
select pg_temp.ok(exists (select 1 from world_feed where kind = 'gruppo_add' and target = :B), 'avviso a chi è aggiunto');
select pg_temp.io(:B);
select pg_temp.ok((public.world_gruppo_scrivi(:G, 'ci vediamo stasera', null, 'g1')::jsonb->>'ok')::boolean, 'messaggio nel gruppo');
select pg_temp.ok((select count(*) from world_feed where kind = 'gruppo_msg' and actor = :B) = 2, 'avviso agli altri 2 membri');
update world_gruppi_msg set created_at = created_at - interval '5 seconds' where from_u = :B;
select public.world_gruppo_scrivi(:G, 'e porta le assi', null, 'g2')::jsonb x \gset
select pg_temp.ok((select count(*) from world_feed where kind = 'gruppo_msg' and actor = :B) = 2, 'secondo messaggio: niente avviso nuovo (max 1 ogni 30 minuti)');
select pg_temp.io(:A);
select pg_temp.ok((select (e->>'unread')::int from jsonb_array_elements(public.world_gruppi_miei()::jsonb) e where e->>'nome' = 'Quartiere nord') = 2, 'i miei gruppi: 2 da leggere');
select public.world_gruppo_msgs(:G, null, null)::jsonb gm \gset
select pg_temp.ok(json_array_length((:'gm')::json->'msgs') = 2 and json_array_length((:'gm')::json->'gruppo'->'membri') = 3, 'messaggi e membri del gruppo');
select pg_temp.ok((select (e->>'unread')::int from jsonb_array_elements(public.world_gruppi_miei()::jsonb) e where e->>'nome' = 'Quartiere nord') = 0, 'letti dopo averli aperti');
select pg_temp.io(:Q);
select pg_temp.ok(not (public.world_gruppo_msgs(:G, null, null)::jsonb->>'ok')::boolean and not (public.world_gruppo_scrivi(:G, 'entro', null, 'q2')::jsonb->>'ok')::boolean, 'chi non è nel gruppo non legge e non scrive');
select pg_temp.io(:A);
select pg_temp.ok(not (public.world_gruppo_aggiungi(:G, :Q)::jsonb->>'ok')::boolean, 'non si aggiunge uno sconosciuto');
select pg_temp.io(:C);
select pg_temp.ok((public.world_gruppo_esci(:G)::jsonb->>'ok')::boolean, 'uscire dal gruppo');
select pg_temp.ok(not exists (select 1 from world_gruppi_membri where gruppo_id = :G and user_id = :C), '… non è più nel gruppo');
-- ===== privacy della bacheca: i messaggi privati non si vedono più nel Mondo
select pg_temp.io(:Q);
select pg_temp.ok(not exists (select 1 from public.world_feed_list('mondo') f where f.kind in ('dm','gruppo_msg','gruppo_add','all_msg')), 'bacheca Mondo: niente messaggi privati degli altri');
select pg_temp.io(:B);
select pg_temp.ok(exists (select 1 from public.world_feed_list('pervoi') f where f.kind = 'dm'), 'chi riceve il messaggio lo vede nelle sue novità');
-- ===== foto segnalate
select pg_temp.io(:A);
select pg_temp.ok(not (public.world_foto_segnala('d3333333-3333-3333-3333-333333333333/ffffffff-ffff-ffff-ffff-ffffffffffff.jpg', 'x')::jsonb->>'ok')::boolean, 'non si segnala una foto che non esiste');
select pg_temp.ok((public.world_foto_segnala('d3333333-3333-3333-3333-333333333333/cccccccc-cccc-cccc-cccc-cccccccccccc.jpg', 'brutta')::jsonb->>'ok')::boolean, 'foto segnalata');
select pg_temp.io(:B);
select public.world_foto_segnala('d3333333-3333-3333-3333-333333333333/cccccccc-cccc-cccc-cccc-cccccccccccc.jpg', null) x \gset
select pg_temp.io(:Q);
select public.world_foto_segnala('d3333333-3333-3333-3333-333333333333/cccccccc-cccc-cccc-cccc-cccccccccccc.jpg', null) x \gset
select pg_temp.io(:A);
select pg_temp.ok(public.world_profilo_get(:C)::jsonb->>'foto' is null, '3 segnalazioni: la foto sparisce per tutti');
select pg_temp.ok(not (public.admin_foto_segnalate()::jsonb->>'ok')::boolean and not (public.admin_foto_togli('x', true)::jsonb->>'ok')::boolean, 'solo l’admin vede e toglie le foto segnalate');
-- ===== permessi e lettura diretta
select pg_temp.ok(bool_and(not has_function_privilege('anon', f, 'execute') and has_function_privilege('authenticated', f, 'execute')), 'funzioni dei messaggi solo ai giocatori')
  from unnest(array['public.world_dm_invia(uuid, text, text, text)','public.world_dm_list2(uuid, bigint, bigint)','public.world_rubrica()','public.world_gruppo_scrivi(bigint, text, text, text)']::regprocedure[]) f;
select pg_temp.ok(bool_and(not has_function_privilege('authenticated', f, 'execute')), 'funzioni interne chiuse ai giocatori')
  from unnest(array['public.w_m2_contatto(uuid, uuid)','public.w_m2_foto_di(uuid, uuid)','public.w_m2_membro(bigint, uuid)','public.w_m2_online(uuid)']::regprocedure[]) f;
select pg_temp.io(:Q);
set role authenticated;
select count(*) dq from world_dm \gset
select count(*) gq from world_gruppi_msg \gset
reset role;
select pg_temp.ok(:dq = 0 and :gq = 0, 'lettura diretta (tempo reale): uno sconosciuto non vede i messaggi degli altri');
select pg_temp.io(:B);
set role authenticated;
select count(*) db from world_dm \gset
reset role;
select pg_temp.ok(:db > 70, 'chi è nella conversazione riceve i suoi messaggi');
\echo MESSAGGI 2.0 OK
rollback;
