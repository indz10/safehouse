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

-- ===================== SET-01 completo (02/12): prove in più =====================
-- ===== BUG-014: fortificazione completata, difese e potenziamenti indipendenti
select pg_temp.io('a1111111-1111-1111-1111-111111111111');
update world_cantieri set fine = now() - interval '1 second' where bid = 'kC'||:c and stato = 'lavori';
select public.w_cantieri_tick() n_cant \gset
select pg_temp.ok((select level from world_defs where building_id='kC'||:c and kind='barricate')=1, 'fortificazione completata sul mio appartamento (barricate 1)');
select pg_temp.ok(not exists(select 1 from world_defs where building_id='kC'||:c||'~a2'), 'l’appartamento del vicino non riceve la mia fortificazione');
select pg_temp.ok((select level from world_buildings where building_id='kC'||:c)=2, 'il mio appartamento è al livello 2');
select pg_temp.io('a2222222-2222-2222-2222-222222222222');
select pg_temp.ok(not (public.world_def_upgrade('kC'||:c, 'fossato')::jsonb->>'ok')::boolean, 'il vicino non può fortificare il mio appartamento');
select pg_temp.ok(not coalesce((public.world_upgrade('kC'||:c)::jsonb->>'ok')::boolean, false), 'il vicino non può potenziare il mio appartamento');
select pg_temp.ok((public.world_def_upgrade('kC'||:c||'~a2', 'fossato')::jsonb->>'ok')::boolean, 'il vicino fortifica il suo appartamento');
update world_cantieri set fine = now() - interval '1 second' where bid = 'kC'||:c||'~a2' and stato = 'lavori';
select public.w_cantieri_tick() n_cant2 \gset
select pg_temp.ok((select level from world_defs where building_id='kC'||:c||'~a2' and kind='fossato')=1 and not exists(select 1 from world_defs where building_id='kC'||:c and kind='fossato'), 'difese separate: fossato solo sul suo');
select public.world_quote('kC'||:c, 46.05, 10.05)::jsonb q5 \gset
select pg_temp.ok((:'q5'::jsonb->>'condo')::boolean and (:'q5'::jsonb->>'appart_mio')::boolean and (:'q5'::jsonb->>'base')='kC'||:c, 'il vicino, dopo i lavori, vede ancora la griglia con la sua casella');
select pg_temp.ok((select count(*) from world_buildings where building_id like 'kC'||:c||'%' and owner is not null)=2, 'nel database: 2 appartamenti, 2 proprietari, nessun altro');
-- condominio completamente libero: griglia, comprabile, primo acquisto = riga base
select min(i) cl from generate_series(3000,3400) i where public.w_sorpresa('b:kL'||i,0)->>'sorpresa'='vuota' \gset
insert into world_unita(base,n,fonte) values ('kL'||:cl, 5, 'mappa') on conflict do nothing;
select pg_temp.io('a1111111-1111-1111-1111-111111111111');
select public.world_quote('kL'||:cl, 46.55, 10.55)::jsonb ql \gset
select pg_temp.ok((:'ql'::jsonb->>'status')='free' and (:'ql'::jsonb->>'condo')::boolean and (:'ql'::jsonb->'griglia'->>'n')::int=5 and (:'ql'::jsonb->>'appart_n')::int=0, 'condominio libero: griglia di 5, nessuno comprato');
-- complessi, bifamiliari, villette
insert into world_unita(base,n,fonte,tipo) values ('kX1',3,'mappa','villette'),('kX2',2,'mappa','bifamiliare'),('kX3',5,'mappa','complesso') on conflict do nothing;
select pg_temp.ok((public.world_quote('kX1',46.61,10.61)::jsonb->'griglia'->>'tipo')='villette' and (public.world_quote('kX1',46.61,10.61)::jsonb->>'condo')::boolean, 'villette: griglia di 3');
select pg_temp.ok((public.world_quote('kX2',46.62,10.62)::jsonb->'griglia'->>'n')::int=2 and (public.world_quote('kX2',46.62,10.62)::jsonb->'griglia'->>'tipo')='bifamiliare', 'bifamiliare: griglia di 2');
select pg_temp.ok((public.world_quote('kX3',46.63,10.63)::jsonb->'griglia'->>'n')::int=5 and (public.world_quote('kX3',46.63,10.63)::jsonb->'griglia'->>'tipo')='complesso', 'complesso: griglia di 5');
-- edificio diverso a pochi metri dal mio condominio: è suo, non mio
select pg_temp.ok((public.world_quote('kNear1', 46.0501, 10.0501)::jsonb->>'status')='free' and public.world_quote('kNear1', 46.0501, 10.0501)::jsonb->>'base'='kNear1', 'edificio vicino ma diverso: libero, non “mio”');

-- ===== BUG-001/004 e controlli delle infestazioni: sconfitta, fuga, vittoria, provviste, precedenza
select pg_temp.io('a3333333-3333-3333-3333-333333333333');
update world_superstite set energia = 10, energia_at = now() where user_id='a3333333-3333-3333-3333-333333333333';
select public.world_scontro_inizia((:'gg'::jsonb->>'id')::bigint)::jsonb->>'ok' i1 \gset
select pg_temp.ok(:'i1'::boolean, 'lo scontro col guardiano comincia');
select pg_temp.ok(not (public.world_scontro_fine((:'gg'::jsonb->>'id')::bigint, 'perso', 0)::jsonb->>'vinto')::boolean, 'sconfitta registrata');
select pg_temp.ok(not (public.w_inf_stato('b:kG'||:g)->>'liberata')::boolean, 'sconfitta: la casa resta infestata');
select public.world_guardiano('b:kG'||:g, 'facile', 1, 1)::jsonb gg2 \gset
select public.world_scontro_inizia((:'gg2'::jsonb->>'id')::bigint)::jsonb->>'ok' i2 \gset
select pg_temp.ok(not (public.world_scontro_fine((:'gg2'::jsonb->>'id')::bigint, 'abbandonato', 0)::jsonb->>'vinto')::boolean and not (public.w_inf_stato('b:kG'||:g)->>'liberata')::boolean, 'fuga: la casa resta infestata');
select public.world_guardiano('b:kG'||:g, 'facile', 1, 1)::jsonb gg3 \gset
select public.world_scontro_inizia((:'gg3'::jsonb->>'id')::bigint)::jsonb->>'ok' i3 \gset
update world_scontri set inizio = now() - interval '300 seconds' where id = (:'gg3'::jsonb->>'id')::bigint;
select public.world_scontro_fine((:'gg3'::jsonb->>'id')::bigint, 'vinto', 999)::jsonb fv \gset
select pg_temp.ok((:'fv'::jsonb->>'vinto')::boolean and :'fv'::jsonb->>'liberata'='b:kG'||:g, 'vittoria: liberata proprio quella casa');
select pg_temp.ok((public.w_inf_stato('b:kG'||:g)->>'liberata')::boolean and (select count(*) from world_infestazioni where liberata_da='a3333333-3333-3333-3333-333333333333')=1, 'liberata solo quella');
select pg_temp.ok(not exists(select 1 from world_buildings where building_id='kG'||:g and owner is not null), 'vincere non compra');
select energia en0 from world_superstite where user_id='a3333333-3333-3333-3333-333333333333' \gset
select pg_temp.ok((public.world_guardiano('b:kG'||:g, 'facile', 1, 1)::jsonb->>'liberata')::boolean, 'liberata: niente secondo combattimento');
select pg_temp.ok((select energia from world_superstite where user_id='a3333333-3333-3333-3333-333333333333')=:en0, '… e niente energia spesa');
select pg_temp.ok((public.world_casa_entra('kG'||:g, 46.11, 10.11)::jsonb->>'mia')::boolean, 'Entra dice che l’hai liberata tu');
-- provviste: senza comprare, una volta sola, solo chi ha liberato
select pg_temp.io('a1111111-1111-1111-1111-111111111111');
select pg_temp.ok(not (public.world_casa_provviste('b:kG'||:g)::jsonb->>'ok')::boolean, 'le provviste non le prende chi non ha liberato');
select pg_temp.io('a3333333-3333-3333-3333-333333333333');
select cibo c0 from world_wallet where user_id='a3333333-3333-3333-3333-333333333333' \gset
select pg_temp.ok((public.world_casa_provviste('b:kG'||:g)::jsonb->>'ok')::boolean, 'provviste prese senza comprare');
select cibo c1 from world_wallet where user_id='a3333333-3333-3333-3333-333333333333' \gset
select pg_temp.ok(:c1 > :c0, 'il cibo arriva nel portafoglio');
select pg_temp.ok(not (public.world_casa_provviste('b:kG'||:g)::jsonb->>'ok')::boolean and (select cibo from world_wallet where user_id='a3333333-3333-3333-3333-333333333333')=:c1, 'provviste una volta sola');
-- precedenza: un altro non la compra nelle 24 ore
select pg_temp.io('a1111111-1111-1111-1111-111111111111');
select public.world_buy('kG'||:g, 46.11, 10.11)::jsonb pb \gset
select pg_temp.ok(not (:'pb'::jsonb->>'ok')::boolean and :'pb'::jsonb->>'msg' like '%precedenza%', 'precedenza: un altro deve aspettare');
-- chi l'ha liberata la compra (con i mattoni)
select pg_temp.io('a3333333-3333-3333-3333-333333333333');
select pg_temp.ok(not (public.world_buy('kG'||:g, 46.11, 10.11)::jsonb->>'ok')::boolean, 'senza mattoni non la compra (ma l’ha liberata)');
update world_wallet set mattoni = 100000 where user_id='a3333333-3333-3333-3333-333333333333';
delete from world_buildings where building_id='kS1';
select pg_temp.ok((public.world_buy('kG'||:g, 46.11, 10.11)::jsonb->>'ok')::boolean, 'con i mattoni la compra: acquisto a parte');
select pg_temp.ok((select owner from world_buildings where building_id='kG'||:g)='a3333333-3333-3333-3333-333333333333', '… ed è sua nel database');
-- casa vuota: si compra subito
select pg_temp.ok((public.world_buy('kV'||:v, 46.12, 10.12)::jsonb->>'ok')::boolean, 'casa vuota: acquisto diretto');
-- casa infestata: non si compra prima di liberarla
select min(i) g2 from generate_series(4000,4400) i where public.w_sorpresa('b:kH'||i,0)->>'sorpresa'='guardiano' \gset
select public.world_buy('kH'||:g2, 46.7, 10.7)::jsonb bh \gset
select pg_temp.ok(not (:'bh'::jsonb->>'ok')::boolean and :'bh'::jsonb ? 'guardiano' and not exists(select 1 from world_buildings where building_id='kH'||:g2 and owner is not null), 'casa infestata: niente acquisto prima della liberazione');
-- niente informazioni nascoste: la scheda non dice chi c'è dentro finché non esplori o entri
select min(i) g3 from generate_series(4500,4900) i where public.w_sorpresa('b:kJ'||i,0)->>'sorpresa'<>'vuota' \gset
select public.world_quote('kJ'||:g3, 46.8, 10.8)::jsonb qj \gset
select pg_temp.ok(not (:'qj'::jsonb ? 'sorpresa') and not (:'qj'::jsonb ? 'guardiano') and not (:'qj'::jsonb ? 'lista'), 'world_quote non rivela l’infestazione');
select pg_temp.ok(public.world_casa_info('kJ'||:g3, 46.8, 10.8)::jsonb->'esplorata' = 'null'::jsonb, 'world_casa_info non rivela l’infestazione prima di esplorare');
-- nidiata: battere il primo non libera la casa, la fuga neppure
select min(i) nd from generate_series(5000,5600) i where public.w_sorpresa('b:kD'||i,0)->>'sorpresa'='nidiata' \gset
select public.world_casa_entra('kD'||:nd, 46.9, 10.9)::jsonb->>'target' tnd \gset
select public.world_guardiano(:'tnd', 'facile', 1, 1)::jsonb gn \gset
select public.world_scontro_inizia((:'gn'::jsonb->>'id')::bigint)::jsonb->>'ok' i4 \gset
update world_scontri set inizio = now() - interval '300 seconds' where id = (:'gn'::jsonb->>'id')::bigint;
select public.world_scontro_fine((:'gn'::jsonb->>'id')::bigint, 'vinto', 999)::jsonb fn \gset
select pg_temp.ok(:'fn'::jsonb->'avanti' <> 'null'::jsonb and (:'fn'::jsonb->>'liberata') is null and not (public.w_inf_stato(:'tnd')->>'liberata')::boolean, 'nidiata: dopo il primo zombie non è ancora liberata');
select pg_temp.ok((public.world_incontro_fuggi((:'gn'::jsonb->>'id')::bigint)::jsonb->>'ok')::boolean and not (public.w_inf_stato(:'tnd')->>'liberata')::boolean, 'nidiata: la fuga non la libera');
-- reinfestazione: liberata e non comprata da più di 3 giorni → torna nel ciclo dopo; comprata → resta
insert into world_infestazioni(posto, ciclo, liberata_at, liberata_da, provviste) values ('b:kR1', 0, now() - interval '4 days', 'a3333333-3333-3333-3333-333333333333', '{"cibo":1}');
select pg_temp.ok((public.w_inf_stato('b:kR1')->>'ciclo')::int=1 and not (public.w_inf_stato('b:kR1')->>'liberata')::boolean, 'reinfestazione dopo 3 giorni');
update world_infestazioni set liberata_at = now() - interval '4 days' where posto = 'b:kG'||:g;
select pg_temp.ok((public.w_inf_stato('b:kG'||:g)->>'liberata')::boolean and (public.w_inf_stato('b:kG'||:g)->>'ciclo')::int=0, 'comprata: non si reinfesta');
-- attività senza energia: risposta con il segnale per la ricarica
update world_superstite set energia = 0, energia_at = now() where user_id='a3333333-3333-3333-3333-333333333333';
select public.world_esplora_casa('kJ'||:g3, 46.8, 10.8)::jsonb ee \gset
select pg_temp.ok(not (:'ee'::jsonb->>'ok')::boolean and :'ee'::jsonb->>'msg' like 'Serve%energia%', 'esplora senza energia: “Serve … energia”');
select pg_temp.ok(not exists(select 1 from world_esplorazioni where user_id='a3333333-3333-3333-3333-333333333333' and posto like 'b:kJ%'), 'esplora senza energia: niente esplorazione regalata');
select public.world_casa_entra('kJ'||:g3, 46.8, 10.8)::jsonb->>'target' tj \gset
select public.world_guardiano(:'tj', 'facile', 1, 1)::jsonb ge \gset
select pg_temp.ok(not (:'ge'::jsonb->>'ok')::boolean and (:'ge'::jsonb->>'energia')::boolean, 'combattimento senza energia: segnale energia');

-- ===== BUG-013: raccolta una volta sola, anche con uno sviluppo in corso
insert into world_sup_lavori(user_id, tipo, chiave, grado, inizio, fine) values ('a3333333-3333-3333-3333-333333333333','stat','forza',1, now(), now() + interval '1 hour');
select min(id) sp1 from world_spedizioni where user_id='a3333333-3333-3333-3333-333333333333' and stato='via' and end_at <= now() \gset
select pg_temp.ok((public.world_sped_raccogli(:sp1)::jsonb->>'ok')::boolean, 'raccolta con uno sviluppo in corso');
select xp x1 from world_superstite where user_id='a3333333-3333-3333-3333-333333333333' \gset
select pg_temp.ok(not (public.world_sped_raccogli(:sp1)::jsonb->>'ok')::boolean and (select xp from world_superstite where user_id='a3333333-3333-3333-3333-333333333333')=:x1, 'seconda raccolta rifiutata, niente premio doppio');
select max(id) sp2 from world_spedizioni where user_id='a3333333-3333-3333-3333-333333333333' and stato='via' and end_at > now() \gset
select pg_temp.ok(not (public.world_sped_raccogli(:sp2)::jsonb->>'ok')::boolean, 'non ancora tornata: niente raccolta');
select public.world_sup_info()::jsonb si2 \gset
select pg_temp.ok((select count(*) from jsonb_array_elements(:'si2'::jsonb->'spedizioni') e where e->>'stato'='via')=3, 'dopo la raccolta restano 3 da seguire');
select public.world_missioni()::jsonb mi \gset
select pg_temp.ok((select count(*) from jsonb_array_elements(:'mi'::jsonb->'missioni') e where e->>'tipo'='spedizione')=3 and (select count(*) from jsonb_array_elements(:'mi'::jsonb->'missioni') e where e->>'tipo'='sup')>=1, 'Missioni: 3 spedizioni e lo sviluppo insieme');

-- ===== cibo → energia: il rapporto si cambia in un posto solo
create or replace function public.w_en_cfg() returns jsonb language sql immutable as $f$ select jsonb_build_object('cibo_per_energia', 20) $f$;
update world_wallet set cibo = 200 where user_id='a3333333-3333-3333-3333-333333333333';
update world_superstite set energia = 0, energia_at = now() where user_id='a3333333-3333-3333-3333-333333333333';
select pg_temp.ok((public.world_energia_compra(5)::jsonb->>'n')::int=5, 'rapporto 20: 5 energia');
select pg_temp.ok((select cibo from world_wallet where user_id='a3333333-3333-3333-3333-333333333333')=100, 'rapporto 20: costano 100 cibo');
select pg_temp.ok((public.world_energia_info()::jsonb->>'cibo_per_energia')::int=20 and (public.world_sup_info()::jsonb->>'cibo_per_energia')::int=20, 'l’app riceve il rapporto nuovo dal server');
\echo TUTTE LE PROVE SQL OK
rollback;
