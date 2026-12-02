-- Prova SET-01 (migrazione 071) sul Postgres di prova: condominio, case infestate, spedizioni, cibo → energia.
-- Lancio: psql -h <cartella di db_locale.sh> -p 5499 -U postgres -d zsh -f docs/strumenti/prova_set01.sql → "TUTTE LE PROVE SQL OK".
-- Tutto in una transazione annullata alla fine: non lascia dati.
\set ON_ERROR_STOP 1
\set QUIET 1
begin;
insert into auth.users(id) values ('a1111111-1111-1111-1111-111111111111'),('a2222222-2222-2222-2222-222222222222'),('a3333333-3333-3333-3333-333333333333') on conflict do nothing;
insert into world_homes(user_id, building_id, lat, lon, status) values ('a1111111-1111-1111-1111-111111111111','hA1',46.0,10.0,'home'),('a2222222-2222-2222-2222-222222222222','hA2',46.001,10.001,'home'),('a3333333-3333-3333-3333-333333333333','hA3',46.002,10.002,'home') on conflict do nothing;
create or replace function pg_temp.ok(c boolean, t text) returns void language plpgsql as $$ begin if not coalesce(c,false) then raise exception 'FALLITA: %', t; end if; raise notice 'ok: %', t; end $$;
create or replace function pg_temp.io(u text) returns void language plpgsql as $$ begin perform set_config('request.jwt.claim.sub', u, false); end $$;
select pg_temp.io('a1111111-1111-1111-1111-111111111111');
do $$ begin perform public.w_wallet(u::uuid), public.w_sup(u::uuid) from unnest(array['a1111111-1111-1111-1111-111111111111','a2222222-2222-2222-2222-222222222222','a3333333-3333-3333-3333-333333333333']) u; end $$;
update world_wallet set mattoni = 100000 where user_id::text like 'a%';
-- condominio libero, edificio e appartamenti 2..3 vuoti
select min(i) c from generate_series(1,400) i where public.w_sorpresa('b:kC'||i,0)->>'sorpresa'='vuota' and public.w_sorpresa('b:kC'||i||'~a2',0)->>'sorpresa'='vuota' and public.w_sorpresa('b:kC'||i||'~a3',0)->>'sorpresa'='vuota' \gset
insert into world_unita(base,n,fonte) values ('kC'||:c, 4, 'mappa') on conflict do nothing;
-- ===== BUG-014
select (public.world_buy('kC'||:c, 46.05, 10.05)->>'ok')::boolean b1 \gset
select pg_temp.ok(:'b1'::boolean, 'primo appartamento comprato (palazzo)');
select public.world_quote('kC'||:c, 46.05, 10.05)::jsonb q \gset
select pg_temp.ok((:'q'::jsonb->>'status')='mine' and (:'q'::jsonb->>'condo')::boolean and (:'q'::jsonb->'griglia'->>'n')::int=4, 'chi ha il primo appartamento vede ancora la griglia (mine + condo)');
select pg_temp.ok((:'q'::jsonb->>'appart_mio')::boolean and :'q'::jsonb->>'base'='kC'||:c and exists(select 1 from jsonb_array_elements(:'q'::jsonb->'celle') e where (e->>'mio')::boolean), 'la sua casella è segnata come sua, campo base');
select pg_temp.ok(not (:'q'::jsonb->>'can')::boolean, 'non può comprare un secondo appartamento qui');
-- potenzia e fortifica il suo appartamento
select public.world_upgrade('kC'||:c)->>'ok' up \gset
select public.world_def_upgrade('kC'||:c, 'barricate')->>'ok' def \gset
\echo potenzia :up fortifica :def
select pg_temp.ok((public.world_quote('kC'||:c, 46.05, 10.05)::jsonb->>'condo')::boolean, 'dopo potenziamento e fortificazione è ancora un condominio');
-- secondo giocatore: compra il suo appartamento
select pg_temp.io('a2222222-2222-2222-2222-222222222222');
select public.world_quote('kC'||:c, 46.05, 10.05)::jsonb q2 \gset
select pg_temp.ok((:'q2'::jsonb->>'status')='owned' and (:'q2'::jsonb->>'appart')::boolean and (:'q2'::jsonb->>'can')::boolean, 'il secondo giocatore vede la griglia e può comprare');
select public.world_buy('kC'||:c, 46.05, 10.05)::jsonb r2 \gset
select pg_temp.ok((:'r2'::jsonb->>'ok')::boolean and :'r2'::jsonb->>'bid'='kC'||:c||'~a2', 'secondo appartamento = riga ~a2');
select pg_temp.ok((select owner from world_buildings where building_id='kC'||:c)='a1111111-1111-1111-1111-111111111111' and (select owner from world_buildings where building_id='kC'||:c||'~a2')='a2222222-2222-2222-2222-222222222222', 'proprietà separate nel database');
select pg_temp.ok((select level from world_buildings where building_id='kC'||:c||'~a2')=1, 'il potenziamento del primo non tocca il secondo');
select pg_temp.io('a1111111-1111-1111-1111-111111111111');
select public.world_quote('kC'||:c, 46.05, 10.05)::jsonb q3 \gset
select pg_temp.ok((select count(*) from jsonb_array_elements(:'q3'::jsonb->'celle') e where (e->>'mio')::boolean)=1 and (:'q3'::jsonb->>'appart_n')::int=2, 'riaperta: 2 comprati, 1 mio');
-- condominio con la casa vera dentro
select min(i) c2 from generate_series(500,900) i where public.w_sorpresa('b:kC'||i,0)->>'sorpresa'='vuota' \gset
insert into world_unita(base,n,fonte) values ('kC'||:c2, 6, 'mappa') on conflict do nothing;
update world_homes set building_id='kC'||:c2, lat=46.07, lon=10.07 where user_id='a3333333-3333-3333-3333-333333333333';
select pg_temp.io('a3333333-3333-3333-3333-333333333333');
select public.world_quote('kC'||:c2, 46.07, 10.07)::jsonb q4 \gset
select pg_temp.ok((:'q4'::jsonb->>'status')='myhome' and (:'q4'::jsonb->>'condo')::boolean, 'chi abita nel condominio vede la griglia (myhome + condo)');
-- casa singola: niente griglia
insert into world_unita(base,n,fonte) values ('kS1', 1, 'abitante') on conflict do nothing;
insert into world_buildings(building_id, lat, lon, owner, paid) values ('kS1', 46.09, 10.09, 'a3333333-3333-3333-3333-333333333333', 100) on conflict do nothing;
select pg_temp.ok(not (public.world_quote('kS1', 46.09, 10.09)::jsonb->>'condo')::boolean and public.world_quote('kS1', 46.09, 10.09)::jsonb->>'status'='mine', 'casa singola comprata: niente griglia');
update world_homes set building_id='hA3', lat=46.002, lon=10.002 where user_id='a3333333-3333-3333-3333-333333333333';
-- ===== BUG-001: entrare senza comprare (0 mattoni)
select pg_temp.io('a3333333-3333-3333-3333-333333333333');
update world_wallet set mattoni = 0 where user_id='a3333333-3333-3333-3333-333333333333';
update world_superstite set energia = 10 where user_id='a3333333-3333-3333-3333-333333333333';
select min(i) g from generate_series(1000,1400) i where public.w_sorpresa('b:kG'||i,0)->>'sorpresa'='guardiano' \gset
select public.world_casa_entra('kG'||:g, 46.11, 10.11)::jsonb e \gset
select pg_temp.ok((:'e'::jsonb->>'ok')::boolean and :'e'::jsonb->>'target'='b:kG'||:g and :'e'::jsonb ? 'guardiano', 'Entra senza mattoni: dice chi c''è');
select pg_temp.ok(not exists(select 1 from world_buildings where building_id='kG'||:g and owner is not null), 'Entra non compra');
select pg_temp.ok((select lat from world_infestazioni where posto='b:kG'||:g)=46.11, 'il server ricorda il punto');
select public.world_guardiano('b:kG'||:g, 'facile', 1, 1)::jsonb gg \gset
select pg_temp.ok((:'gg'::jsonb->>'ok')::boolean and (:'gg'::jsonb->>'id') is not null, 'combatte con 0 mattoni (coordinate del client ignorate)');
select pg_temp.ok((select zlat from world_scontri where id=(:'gg'::jsonb->>'id')::bigint)=46.11, 'scontro sul punto vero');
select pg_temp.ok((select energia from world_superstite where user_id='a3333333-3333-3333-3333-333333333333')=9, 'costa 1 energia come prima');
-- casa vuota: Entra dice che non serve combattere, la compra resta diretta
select min(i) v from generate_series(1000,1400) i where public.w_sorpresa('b:kV'||i,0)->>'sorpresa'='vuota' \gset
select pg_temp.ok((public.world_casa_entra('kV'||:v, 46.12, 10.12)::jsonb->>'vuota')::boolean, 'casa vuota: niente combattimento');
select pg_temp.ok(not exists(select 1 from world_buildings where building_id='kV'||:v and owner is not null), 'la casa vuota non viene comprata per sbaglio');
-- ===== BUG-002: bersagli non validi
select pg_temp.ok(not (public.world_guardiano('b:kZ999~a7', 'facile', 46.2, 10.2)::jsonb->>'ok')::boolean, 'appartamento inventato rifiutato');
select pg_temp.ok(not (public.world_guardiano('b:x#1', 'facile', 46.2, 10.2)::jsonb->>'ok')::boolean, 'posto malformato rifiutato');
select pg_temp.ok(not (public.world_guardiano('b:hA1', 'facile', 46.0, 10.0)::jsonb->>'ok')::boolean, 'casa abitata rifiutata');
select pg_temp.ok(not (public.world_guardiano('b:kC'||:c, 'facile', 46.05, 10.05)::jsonb->>'ok')::boolean, 'casa comprata rifiutata');
select pg_temp.ok(not (public.world_guardiano('b:kC'||:c||'~a2', 'facile', 46.05, 10.05)::jsonb->>'ok')::boolean, 'appartamento comprato rifiutato');
select pg_temp.ok(not (public.world_guardiano('b:kC'||:c||'~a9', 'facile', 46.05, 10.05)::jsonb->>'ok')::boolean, 'appartamento diverso da quello mostrato rifiutato');
-- ===== BUG-004: l'appartamento esplorato resta quello
select min(i) c3 from generate_series(2000,2600) i where public.w_sorpresa('b:kE'||i||'~a3',0)->>'sorpresa'<>'vuota' \gset
insert into world_unita(base,n,fonte) values ('kE'||:c3, 6, 'mappa') on conflict do nothing;
insert into world_buildings(building_id, lat, lon, owner, paid) values ('kE'||:c3, 46.3, 10.3, 'a1111111-1111-1111-1111-111111111111', 100),('kE'||:c3||'~a2', 46.3, 10.3, 'a2222222-2222-2222-2222-222222222222', 100) on conflict do nothing;
select public.world_esplora_casa('kE'||:c3, 46.3, 10.3)::jsonb->>'posto' p1 \gset
select pg_temp.ok(:'p1'='b:kE'||:c3||'~a3', 'esplora l''appartamento 3');
update world_buildings set owner=null where building_id='kE'||:c3||'~a2';
select pg_temp.ok(public.world_casa_info('kE'||:c3, 46.3, 10.3)::jsonb->>'posto'=:'p1', 'si libera il 2 ma resta il 3 esplorato');
select pg_temp.ok(public.world_casa_entra('kE'||:c3, 46.3, 10.3)::jsonb->>'target'=:'p1', 'Entra va sul 3');
-- condominio pieno: niente da esplorare
insert into world_unita(base,n,fonte) values ('kF1', 2, 'mappa') on conflict do nothing;
insert into world_buildings(building_id, lat, lon, owner, paid) values ('kF1', 46.4, 10.4, 'a1111111-1111-1111-1111-111111111111', 100),('kF1~a2', 46.4, 10.4, 'a2222222-2222-2222-2222-222222222222', 100) on conflict do nothing;
select pg_temp.ok(not (public.world_casa_entra('kF1', 46.4, 10.4)::jsonb->>'ok')::boolean and not (public.world_casa_info('kF1', 46.4, 10.4)::jsonb->>'conta')::boolean, 'condominio pieno: niente Entra né esplora');
-- ===== BUG-013 spedizioni
insert into world_spedizioni(user_id, kind, lat, lon, km, start_at, end_at, rischio, energia, stato)
  select 'a3333333-3333-3333-3333-333333333333', 'cibo', 46, 10, 1, now() - interval '3 hours', now() - (g || ' minutes')::interval, 0, 1, 'raccolta' from generate_series(1,10) g;
insert into world_spedizioni(user_id, kind, lat, lon, km, start_at, end_at, rischio, energia, stato)
  select 'a3333333-3333-3333-3333-333333333333', 'legno', 46, 10, 1, now() - interval '2 hours', now() + (g || ' minutes')::interval * case when g%2=0 then -1 else 1 end, 0, 1, 'via' from generate_series(1,4) g;
select public.world_sup_info()::jsonb si \gset
select pg_temp.ok((select count(*) from jsonb_array_elements(:'si'::jsonb->'spedizioni') e where e->>'stato'='via')=4, 'tutte le 4 spedizioni in corso o da raccogliere');
select pg_temp.ok((select count(*) from jsonb_array_elements(:'si'::jsonb->'spedizioni') e where e->>'stato'='raccolta')=8, 'storico limitato a 8');
select pg_temp.ok((:'si'::jsonb->'spedizioni'->0->>'stato')='via' and (:'si'::jsonb->>'cibo_per_energia')::int=10, 'in corso prima, rapporto 10');
-- ===== cibo → energia
update world_wallet set cibo = 1000 where user_id='a3333333-3333-3333-3333-333333333333';
update world_superstite set energia = 0, energia_at = now() where user_id='a3333333-3333-3333-3333-333333333333';
select pg_temp.ok((public.world_energia_compra(10)::jsonb->>'n')::int=10, 'prima conversione 10');
update world_superstite set energia = 0, energia_at = now() where user_id='a3333333-3333-3333-3333-333333333333';
select pg_temp.ok((public.world_energia_compra(10)::jsonb->>'n')::int=10, 'seconda conversione 10 nello stesso giorno (niente tetto)');
select pg_temp.ok((select cibo from world_wallet where user_id='a3333333-3333-3333-3333-333333333333')=800, 'cibo scalato 200');
select pg_temp.ok((public.world_energia_compra(5)::jsonb->>'pieno')::boolean, 'energia piena: rifiutata');
select pg_temp.ok((select cibo from world_wallet where user_id='a3333333-3333-3333-3333-333333333333')=800, 'energia piena: cibo non toccato');
update world_superstite set energia = 8, energia_at = now() where user_id='a3333333-3333-3333-3333-333333333333';
select pg_temp.ok((public.world_energia_compra(5)::jsonb->>'n')::int=2, 'carica solo fino al massimo e scala solo quello');
select pg_temp.ok((select cibo from world_wallet where user_id='a3333333-3333-3333-3333-333333333333')=780 and (select energia from world_superstite where user_id='a3333333-3333-3333-3333-333333333333')=10, 'cibo 780, energia 10');
update world_superstite set energia = 0, energia_at = now() where user_id='a3333333-3333-3333-3333-333333333333';
update world_wallet set cibo = 25 where user_id='a3333333-3333-3333-3333-333333333333';
select pg_temp.ok((public.world_energia_compra(5)::jsonb->>'n')::int=2, 'cibo 25 → 2 energia');
select pg_temp.ok((select cibo from world_wallet where user_id='a3333333-3333-3333-3333-333333333333')=5, 'cibo 5');
select pg_temp.ok(not (public.world_energia_compra(1)::jsonb->>'ok')::boolean, 'cibo insufficiente: rifiutata');
select pg_temp.ok((select cibo from world_wallet where user_id='a3333333-3333-3333-3333-333333333333')=5, 'cibo insufficiente: niente negativo');
select pg_temp.ok((public.world_energia_info()::jsonb->>'cibo_per_energia')::int=10, 'world_energia_info');
\echo TUTTE LE PROVE SQL OK
rollback;
