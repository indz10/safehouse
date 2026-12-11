-- Prova delle correzioni SET-02c (migrazione 077) sul Postgres di prova: casse con chi parte e da dove (BUG-026),
-- casa di partenza vera e controllata (BUG-027), origine registrata e mostrata (BUG-028), stati e disponibilità (BUG-029),
-- spedizioni di prima, tentativi di aggirare i controlli.
-- Lancio: psql -h <cartella di db_locale.sh> -p 5499 -U postgres -d zsh -f docs/strumenti/prova_set02c_fix.sql → "PARTENZE OK".
-- Tutto in una transazione annullata alla fine: non lascia dati.
\set ON_ERROR_STOP 1
\set QUIET 1
\pset tuples_only on
\o /dev/null
begin;
create or replace function pg_temp.ok(c boolean, t text) returns void language plpgsql as $$ begin if not coalesce(c,false) then raise exception 'FALLITA: %', t; end if; raise notice 'ok: %', t; end $$;
create or replace function pg_temp.io(u text) returns void language plpgsql as $$ begin perform set_config('request.jwt.claim.sub', u, false); end $$;
create or replace function pg_temp.j(x json) returns jsonb language sql as $$ select x::jsonb $$;
\set U '''a0000000-0000-0000-0000-00000000f001'''
\set V '''a0000000-0000-0000-0000-00000000f002'''
insert into auth.users(id) values (:U), (:V) on conflict do nothing;
select public.w_wallet(:U), public.w_sup(:U), public.w_wallet(:V), public.w_sup(:V);
update world_wallet set cibo = 2000, carb = 2000 where user_id in (:U, :V);
update world_superstite set energia = 20, abil = '{"resistenza": 20, "esploratore": 3}' where user_id in (:U, :V);
-- U: casa vera fH1 e casa comprata fH2 a ~1,6 km; V: casa vera fV1
insert into world_homes(user_id, building_id, lat, lon, status) values (:U,'fH1',44.5,11.3,'home'),(:V,'fV1',44.5,11.31,'home') on conflict do nothing;
insert into world_buildings(building_id, lat, lon, owner, paid) values ('fH2',44.5,11.32,:U,100) on conflict do nothing;
insert into world_compagni(user_id, nome, bid, spec, salute) values (:U,'EspUno','fH1','esploratore',100),(:U,'EspDue','fH2','esploratore',100),(:V,'EspV','fV1','esploratore',100);
select id e1 from world_compagni where nome = 'EspUno' \gset
select id e2 from world_compagni where nome = 'EspDue' \gset
select id ev from world_compagni where nome = 'EspV' \gset
select pg_temp.io(:U);
-- tre casse vere del gioco vicino a fH1 (quelle di world_zombie_vicini, decise dal server)
-- casse diverse tra loro (i quadretti vicini restituiscono a volte la stessa cassa due volte)
create temp table casse as select id, lat, lon, row_number() over (order by id) as n from (
  select distinct on (x->>'id') x->>'id' as id, (x->>'lat')::float as lat, (x->>'lon')::float as lon
  from (select json_array_elements(public.world_zombie_vicini(44.5 + g * 0.003, 11.3)->'L') x from generate_series(0, 6) g) y where x->>'k' = 'cassa') z;
select pg_temp.ok((select count(*) from casse) >= 3, 'ci sono almeno 3 casse vicino a casa per la prova');
select id c1 from casse where n = 1 \gset
select id c2 from casse where n = 2 \gset
select id c3 from casse where n = 3 \gset

-- ===== 1. superstite principale verso una cassa, dalla casa scelta
select pg_temp.j(public.world_cassa_manda2(:'c1', null, 'fH1')) r1 \gset
select pg_temp.ok((:'r1'::jsonb->>'ok')::boolean and (select unita || ':' || casa || ':' || (calc->>'cassa') from world_spedizioni where id = (:'r1'::jsonb->>'id')::bigint) = 'io:fH1:' || :'c1',
  '1. il superstite parte da fH1 verso la cassa (prenotata nella spedizione)');
select pg_temp.ok(exists (select 1 from world_zombie_presi where user_id = :U and zid = :'c1'), '1. cassa prenotata (nessun altro la prende)');
-- ===== 3. la stessa cassa due volte no
select pg_temp.ok(not (pg_temp.j(public.world_cassa_manda2(:'c1', :e1, 'fH1'))->>'ok')::boolean, '3. la stessa cassa una seconda volta no (nemmeno con un Esploratore)');
select pg_temp.ok((select count(*) from world_spedizioni where user_id = :U and calc->>'cassa' = :'c1') = 1, '3. una sola spedizione per quella cassa');
-- ===== 2. un Esploratore verso un'altra cassa
select pg_temp.j(public.world_cassa_manda2(:'c2', :e1, 'fH1')) r2 \gset
select pg_temp.ok((:'r2'::jsonb->>'ok')::boolean and (select compagno_id from world_spedizioni where id = (:'r2'::jsonb->>'id')::bigint) = :e1
  and (select sped_id from world_compagni where id = :e1) = (:'r2'::jsonb->>'id')::bigint, '2. EspUno parte da fH1 verso un’altra cassa');
-- ===== 4. partenza fallita: la cassa resta da prendere
select pg_temp.j(public.world_cassa_manda2(:'c3', :e2, 'fH1')) r4 \gset
select pg_temp.ok(not (:'r4'::jsonb->>'ok')::boolean and (:'r4'::jsonb->>'casa_sbagliata')::boolean and not exists (select 1 from world_zombie_presi where user_id = :U and zid = :'c3'),
  '4. EspDue dalla casa sbagliata: rifiutato e la cassa non è persa');
update world_superstite set energia = 0 where user_id = :U;
select pg_temp.j(public.world_cassa_manda2(:'c3', :e2, 'fH2')) r4b \gset
select pg_temp.ok(not (:'r4b'::jsonb->>'ok')::boolean and not exists (select 1 from world_zombie_presi where user_id = :U and zid = :'c3'), '4. senza energia: rifiutato e la cassa resta da prendere');
update world_superstite set energia = 20 where user_id = :U;
select pg_temp.ok((pg_temp.j(public.world_cassa_manda2(:'c3', :e2, 'fH2'))->>'ok')::boolean, '4. poi parte davvero (EspDue da fH2)');

-- ===== 5–6. Esploratori in case diverse: ognuno solo dalla sua
update world_spedizioni set end_at = now() - interval '1 minute' where user_id = :U and stato = 'via';
do $$ declare r record; begin for r in select id from world_spedizioni where user_id = 'a0000000-0000-0000-0000-00000000f001' and stato = 'via' loop perform public.world_sped_raccogli(r.id); end loop; end $$;
select pg_temp.ok((select count(*) from world_compagni where user_id = :U and sped_id is not null) = 0, 'dopo il Raccogli tutti liberi');
select pg_temp.ok((pg_temp.j(public.world_sped_parti_da('legno','Bosco A',44.505,11.305,:e2,'fH1'))->>'casa_sbagliata')::boolean, '6. EspDue (dorme in fH2) da fH1: no');
select pg_temp.ok((pg_temp.j(public.world_sped_parti_da('legno','Bosco A',44.505,11.305,:e1,'fH2'))->>'casa_sbagliata')::boolean, '6. EspUno (dorme in fH1) da fH2: no');
-- ===== 7. costi e distanza dalla casa scelta (stessa meta, due case)
select pg_temp.j(public.world_sped_parti_da('legno','Bosco A',44.505,11.305,:e1,'fH1')) a \gset
select pg_temp.j(public.world_sped_parti_da('legno','Bosco B',44.506,11.325,:e2,'fH2')) b \gset
select pg_temp.ok((select casa from world_spedizioni where id = (:'a'::jsonb->>'id')::bigint) = 'fH1' and (select casa from world_spedizioni where id = (:'b'::jsonb->>'id')::bigint) = 'fH2', '5. due Esploratori partiti dalle loro due case');
select pg_temp.ok((select km = greatest(0.2, round(public.w_km(44.5, 11.32, 44.506, 11.325)::numeric, 2)) from world_spedizioni where id = (:'b'::jsonb->>'id')::bigint)
  and (select (calc->>'cibo')::int = (public.w_sped_costo(km)->>'cibo')::int from world_spedizioni where id = (:'b'::jsonb->>'id')::bigint),
  '7. distanza e cibo calcolati da fH2 (la casa scelta)');
-- il superstite principale dalla casa comprata, verso una meta vicina alla casa vera: la distanza è da fH2, non dalla più vicina
select pg_temp.j(public.world_sped_parti_da('cibo','Orto',44.5005,11.3005,null,'fH2')) c \gset
select pg_temp.ok((:'c'::jsonb->>'ok')::boolean and (select km from world_spedizioni where id = (:'c'::jsonb->>'id')::bigint) > 1
  and (select casa || ':' || casa_nome from world_spedizioni where id = (:'c'::jsonb->>'id')::bigint) = 'fH2:Casa comprata',
  '7. il superstite da fH2: distanza da fH2 (> 1 km), non dalla casa più vicina alla meta');
select pg_temp.ok((select durata_base from world_spedizioni where id = (:'c'::jsonb->>'id')::bigint) > (select durata_base from world_spedizioni where id = (:'a'::jsonb->>'id')::bigint),
  '7. durata più lunga dalla casa più lontana');
-- ===== 8. origine mostrata (scheda del superstite e missioni)
select pg_temp.j(public.world_sup_info()) si \gset
select pg_temp.ok((select bool_and(s->>'casa' is not null and s->>'chi' is not null and s->>'casa_lat' is not null) from jsonb_array_elements(:'si'::jsonb->'spedizioni') s where s->>'stato' = 'via'),
  '8. ogni spedizione in viaggio ha chi, casa e coordinate di partenza');
select pg_temp.ok((select count(*) from jsonb_array_elements(public.world_missioni()::jsonb->'missioni') m where m->>'tipo' = 'spedizione' and m->>'meta' like '%da casa comprata%' and m->>'chi' = 'EspDue') = 1,
  '8. Missioni in corso: "EspDue → Bosco B · … · da casa comprata"');
-- ===== 9–10. chi è fuori non riparte
select pg_temp.ok((pg_temp.j(public.world_sped_parti_da('legno','Altro',44.507,11.307,:e1,'fH1'))->>'occupato')::boolean, '10. EspUno già fuori: no');
select pg_temp.ok((pg_temp.j(public.world_sped_parti_da('legno','Altro',44.507,11.307,null,'fH1'))->>'occupato')::boolean, '9. il superstite già fuori: no');
select pg_temp.ok((select string_agg(u->>'stato', ',') from jsonb_array_elements(public.world_sup_info()::jsonb->'unita') u where u->>'tipo' = 'compagno') = 'in_sped,in_sped', '9. la scheda li dà entrambi in spedizione');
-- ===== origine conservata anche se la casa viene persa
select pg_temp.j(public.world_sell('fH2')) x \gset
select pg_temp.ok((select casa || ':' || casa_lon from world_spedizioni where id = (:'b'::jsonb->>'id')::bigint) = 'fH2:11.32', 'casa venduta: la spedizione ricorda da dove è partita');
-- ===== 11. dopo il Raccogli di nuovo disponibile
update world_spedizioni set end_at = now() - interval '1 minute' where id = (:'a'::jsonb->>'id')::bigint;
select pg_temp.j(public.world_sped_raccogli((:'a'::jsonb->>'id')::bigint)) x \gset
select pg_temp.ok((select u->>'stato' from jsonb_array_elements(public.world_sup_info()::jsonb->'unita') u where (u->>'id')::bigint = :e1) = 'libero', '11. EspUno libero dopo il Raccogli');
-- ===== 14. spedizioni di prima: nessuna origine inventata, si raccolgono
insert into world_spedizioni(user_id, kind, nome, lat, lon, km, start_at, end_at, rischio, energia, calc, unita)
  values (:U, 'cibo', 'Vecchia', 44.51, 11.31, 1, now() - interval '1 hour', now() - interval '1 minute', 0, 1, '{"bottino": 10, "xp": 5, "tesoro": 0}', 'vecchia') returning id vid \gset
select pg_temp.ok((select s->>'casa' is null and s->>'casa_lat' is null from jsonb_array_elements(public.world_sup_info()::jsonb->'spedizioni') s where (s->>'id')::bigint = :vid), '14. spedizione di prima: nessuna casa inventata');
select pg_temp.ok((pg_temp.j(public.world_sped_raccogli(:vid))->>'ok')::boolean, '14. e si raccoglie come prima');
-- ===== 15. tentativi di aggirare i controlli
select pg_temp.ok((pg_temp.j(public.world_sped_parti_da('legno','X',44.508,11.308,null,'fV1'))->>'casa_no')::boolean, '15. partire dalla casa di un altro giocatore: no');
select pg_temp.ok((pg_temp.j(public.world_sped_parti_da('legno','X',44.508,11.308,null,'inventata'))->>'casa_no')::boolean, '15. partire da una casa inventata: no');
select pg_temp.ok(not (pg_temp.j(public.world_sped_parti_da('legno','X',44.508,11.308,:ev,'fV1'))->>'ok')::boolean, '15. usare l’Esploratore di un altro giocatore: no');
select pg_temp.ok(not has_function_privilege('authenticated', 'public.w_sped_avvia(uuid, text, text, double precision, double precision, bigint, text)', 'execute')
  and has_function_privilege('authenticated', 'public.world_cassa_manda2(text, bigint, text)', 'execute')
  and not has_function_privilege('anon', 'public.world_sped_parti_da(text, text, double precision, double precision, bigint, text)', 'execute'), '15. permessi: motore chiuso, funzioni dell’app solo con l’account');
-- app di prima: world_cassa_manda e world_sped_parti funzionano ancora (superstite principale)
update world_spedizioni set end_at = now() - interval '1 minute' where user_id = :U and stato = 'via';
do $$ declare r record; begin for r in select id from world_spedizioni where user_id = 'a0000000-0000-0000-0000-00000000f001' and stato = 'via' loop perform public.world_sped_raccogli(r.id); end loop; end $$;
select id c4 from casse where n = 4 \gset
select pg_temp.j(public.world_cassa_manda(:'c4')) r5 \gset
select pg_temp.ok((:'r5'::jsonb->>'ok')::boolean and (select unita from world_spedizioni where id = (:'r5'::jsonb->>'id')::bigint) = 'io'
  and (select casa from world_spedizioni where id = (:'r5'::jsonb->>'id')::bigint) is not null, 'app di prima: world_cassa_manda parte col superstite e registra la casa');
set role authenticated;
do $$ declare r jsonb; begin
  r := public.world_sped_parti_da('legno', 'Y', 44.509, 11.309, (select id from public.world_compagni where nome = 'EspUno' limit 1), 'fH1')::jsonb;
  raise exception 'FALLITA: authenticated legge world_compagni';
exception when insufficient_privilege then raise notice 'ok: col ruolo authenticated niente accesso diretto ai compagni';
end $$;
reset role;

\o
select 'PARTENZE OK' as risultato;
rollback;
