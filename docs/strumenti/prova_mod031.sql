-- Prova MOD-031 (migrazione 076) sul Postgres di prova: Cambio della Bottega senza limiti giornalieri.
-- Lancio: psql -h <cartella di db_locale.sh> -p 5499 -U postgres -d zsh -f docs/strumenti/prova_mod031.sql → "CAMBIO OK".
-- Tutto in una transazione annullata alla fine: non lascia dati.
\set ON_ERROR_STOP 1
\set QUIET 1
\pset tuples_only on
\o /dev/null
begin;
create or replace function pg_temp.ok(c boolean, t text) returns void language plpgsql as $$ begin if not coalesce(c,false) then raise exception 'FALLITA: %', t; end if; raise notice 'ok: %', t; end $$;
create or replace function pg_temp.io(u text) returns void language plpgsql as $$ begin perform set_config('request.jwt.claim.sub', u, false); end $$;
create or replace function pg_temp.c(da text, a text, n int, k text default null) returns jsonb language sql as $$ select public.world_cambio(da, a, n, k)::jsonb $$;
-- valore totale in punti delle scorte (💎 300 · 🥫 30 · 🪵 30 · ⛽ 36 · 🧱 20)
create or replace function pg_temp.val(u uuid) returns bigint language sql as $$ select gemme * 300 + cibo * 30 + legno * 30 + carb * 36 + mattoni::bigint * 20 from world_wallet where user_id = u $$;
\set U '''b0000000-0000-0000-0000-0000000c0031'''
insert into auth.users(id) values (:U) on conflict do nothing;
select public.w_wallet(:U), public.w_sup(:U);
update world_wallet set mattoni = 100000, cibo = 5000, legno = 5000, carb = 5000, gemme = 100 where user_id = :U;
select pg_temp.io(:U);

select pg_temp.ok(not (public.w_cambio_cfg() ? 'tetto'), 'nessun tetto giornaliero nelle regole (w_cambio_cfg)');
select pg_temp.ok((public.world_cambio_info()::jsonb->>'senza_tetto')::boolean and not (public.world_cambio_info()::jsonb ? 'resta'), 'la scheda non manda più le quote del giorno');
-- 1–3. più di 300 al giorno di 🪵, 🥫, ⛽ (tre cambi da 🧱 2.000 ciascuno = 933 a testa col 30%)
select pg_temp.c('mattoni','legno',2000) x \gset
select pg_temp.c('mattoni','legno',2000) x \gset
select pg_temp.ok((select legno from world_wallet where user_id = :U) = 5000 + 2 * 933, '1. 🪵 ricevuti oggi 1.866 (> 300)');
select pg_temp.c('mattoni','cibo',2000) x \gset
select pg_temp.c('mattoni','cibo',2000) x \gset
select pg_temp.ok((select cibo from world_wallet where user_id = :U) = 5000 + 2 * 933, '2. 🥫 ricevuti oggi 1.866 (> 300)');
select pg_temp.c('mattoni','carb',2000) x \gset
select pg_temp.c('mattoni','carb',2000) x \gset
select pg_temp.ok((select carb from world_wallet where user_id = :U) = 5000 + 2 * 777, '3. ⛽ ricevuti oggi 1.554 (> 300)');
-- 4. 🧱 ricevuti e dati più volte
select mattoni m0 from world_wallet where user_id = :U \gset
select pg_temp.c('legno','mattoni',3000) x \gset
select pg_temp.c('legno','mattoni',600) x \gset
select pg_temp.ok((select mattoni from world_wallet where user_id = :U) = :m0 + 3150 + 630, '4. 🧱 ricevuti due volte senza quota (3.150 + 630)');
-- 5. dieci cambi di fila nello stesso giorno
do $$ declare i int; r jsonb; begin
  for i in 1..10 loop
    r := public.world_cambio('mattoni', 'cibo', 500, 'k5-' || i)::jsonb;
    if not (r->>'ok')::boolean then raise exception 'FALLITA: cambio % rifiutato: %', i, r->>'msg'; end if;
  end loop; raise notice 'ok: 5. dieci cambi di fila nello stesso giorno, tutti accettati';
end $$;
-- 6. scorte insufficienti: rifiutato, niente cambia
update world_wallet set carb = 40 where user_id = :U;
select pg_temp.val(:U::uuid) v0 \gset
select pg_temp.c('carb','legno',41) r6 \gset
select pg_temp.ok(not (:'r6'::jsonb->>'ok')::boolean and (select carb from world_wallet where user_id = :U) = 40 and pg_temp.val(:U::uuid) = :v0, '6. ⛽ 41 con ⛽ 40: rifiutato, scorte invariate');
-- limiti per singola operazione invariati
select pg_temp.ok(not (pg_temp.c('mattoni','cibo',5001)->>'ok')::boolean and not (pg_temp.c('gemme','cibo',201)->>'ok')::boolean, 'limiti per operazione invariati (5.000; 💎 200)');
select pg_temp.ok(not (pg_temp.c('cibo','gemme',100)->>'ok')::boolean, 'le 💎 non si ottengono dalle risorse');
-- 7. commissioni e Mercante
select pg_temp.ok((pg_temp.c('cibo','legno',100)->>'ricevi')::int = 70, '7. Mercante 0: commissione 30% (🥫 100 → 🪵 70)');
update world_superstite set abil = '{"mercante": 5}' where user_id = :U;
select pg_temp.ok((pg_temp.c('cibo','legno',100)->>'ricevi')::int = 90, '7. Mercante 5: 10% (🥫 100 → 🪵 90)');
update world_superstite set abil = '{"mercante": 20}' where user_id = :U;
select pg_temp.ok((pg_temp.c('cibo','legno',100)->>'ricevi')::int = 95 and (public.world_cambio_info()::jsonb->>'comm')::int = 5, '7. Mercante 20: 5% (🥫 100 → 🪵 95)');
select pg_temp.ok((pg_temp.c('gemme','cibo',1)->>'ricevi')::int = 10, '7. dalle 💎 senza commissione (1 💎 → 🥫 10)');
-- 8. niente risorse dal nulla: cambi in giro (🥫 → 🪵 → ⛽ → 🧱 → 🥫) cento volte, il valore totale scende sempre
select pg_temp.val(:U::uuid) v8 \gset
do $$ declare i int; begin
  for i in 1..100 loop
    perform public.world_cambio('cibo', 'legno', 200, null); perform public.world_cambio('legno', 'carb', 150, null);
    perform public.world_cambio('carb', 'mattoni', 100, null); perform public.world_cambio('mattoni', 'cibo', 150, null);
  end loop;
end $$;
select pg_temp.ok(pg_temp.val(:U::uuid) < :v8, '8. 400 cambi in giro: il valore totale delle scorte scende (niente risorse dal nulla)');
select pg_temp.ok((select least(cibo, legno, carb, mattoni, gemme) from world_wallet where user_id = :U) >= 0, '8. nessun saldo negativo');
-- chiave anti-doppio
select pg_temp.c('mattoni','legno',100,'unica') x \gset
select legno l1 from world_wallet where user_id = :U \gset
select pg_temp.ok((pg_temp.c('mattoni','legno',100,'unica')->>'gia')::boolean and (select legno from world_wallet where user_id = :U) = :l1, 'stessa richiesta mandata due volte: un cambio solo');
-- 9. 🥫 → 🔋 della SET-01 invariato
update world_superstite set energia = 0 where user_id = :U;
select public.world_energia_compra(2)::jsonb e9 \gset
select pg_temp.ok((:'e9'::jsonb->>'ok')::boolean and (select energia from world_superstite where user_id = :U) = 2, '9. 🥫 → 🔋 funziona come prima');
-- storico: i contatori di prima restano, i nuovi non si scrivono
select pg_temp.ok(not exists (select 1 from world_wallet, jsonb_object_keys(caps) k where user_id = :U and k like 'cambio:%:%'), 'niente più contatori giornalieri scritti');

\o
select 'CAMBIO OK' as risultato;
rollback;
