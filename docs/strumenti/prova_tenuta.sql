-- Prova della tenuta di una casa (punto 6 della prima passata), sul Postgres di prova:
-- casa molto fortificata → sfondata dall'orda (danni alle difese) → assi → potenziamenti → livello.
-- Stampa una tabella con difesa, attacco e % per ogni passo, e controlla le regole del calcolo.
-- Lancio: psql -h <cartella di db_locale.sh> -p 5499 -U postgres -d zsh -f docs/strumenti/prova_tenuta.sql → tabella + "TENUTA OK".
-- Tutto in una transazione annullata alla fine: non lascia dati.
\set ON_ERROR_STOP 1
\set QUIET 1
begin;
create or replace function pg_temp.ok(c boolean, t text) returns void language plpgsql as $$ begin if not coalesce(c,false) then raise exception 'FALLITA: %', t; end if; end $$;
\set T '''a0000000-0000-0000-0000-0000000a7101'''
insert into auth.users(id) values (:T) on conflict do nothing;
select public.w_wallet(:T) \g /dev/null
-- giocatore di livello 8 (tutti i tipi di zombie), casa comprata di livello 3 in pianura, meteo normale
update world_wallet set lifetime = 4900, legno = 500 where user_id = :T;
insert into world_buildings(building_id, lat, lon, owner, paid, level) values ('tT', 44.9, 10.9, :T, 100, 3) on conflict do nothing;
insert into world_defs(building_id, kind, level)
  select 'tT', k, 3 from unnest(array['fossato','barricate','sirena','fondamenta','fari','trappole','grate','recinto','cani','pompa']) k;
create temp table passi(n int, passo text, liv_g int, liv_casa int, difesa int, att_min int, att_max int, perc int, specials numeric, nota text);
create or replace function pg_temp.foto(n int, passo text, nota text) returns void language plpgsql as $$
declare x json; begin
  select h into x from json_array_elements(public.w_threats_of('a0000000-0000-0000-0000-0000000a7101')) h where h->>'bid' = 'tT';
  insert into passi values (n, passo, (x->>'wl')::int, (x->>'level')::int, (x->>'def')::int, (x->>'atk_min')::int, (x->>'atk_max')::int, (x->>'chance')::int,
    (select round(sum((s->>'p')::numeric), 1) from json_array_elements(x->'specials') s), nota);
end $$;
select pg_temp.foto(1, 'Molto fortificata (10 difese al livello 3)', '') \g /dev/null
-- l'orda sfonda con esito 2 (w_orde_tick): ogni tipo di zombie toglie 10+10·2 = 30% alla difesa principale, 15% alla seconda; trappole 10%
update world_defs d set danno = least(100, coalesce((select sum(case when d.kind = t.dk then 30 else 0 end + case when d.kind = t.dk2 then 15 else 0 end)
  from public.w_ztypes() t where 8 >= t.minl), 0) + case when d.kind = 'trappole' then 10 else 0 end) where building_id = 'tT';
select pg_temp.foto(2, 'Dopo lo sfondamento (difese danneggiate)', (select string_agg(kind || ' −' || danno || '%', ', ' order by danno desc) from world_defs where building_id = 'tT' and danno > 0)) \g /dev/null
-- A) assi: 🪵 20 = +6 per la prossima orda (massimo +18)
insert into world_assalti(bid, user_id, slot_id, kind, pts) values ('tT', :T, public.w_slot_id(public.w_next_slot(now())), 'assi', 6);
select pg_temp.foto(3, 'A) + una volta le assi (🪵 20)', '+6 alla difesa, solo per la prossima orda') \g /dev/null
update world_assalti set pts = 18 where bid = 'tT' and kind = 'assi';
select pg_temp.foto(4, 'A) assi al massimo (3 volte)', 'tetto +18') \g /dev/null
delete from world_assalti where bid = 'tT';
-- B) un potenziamento: barricate 3 → 4 (con i danni il server non lo permette: prima si restaura)
update world_defs set danno = 0 where building_id = 'tT' and kind = 'barricate';
select pg_temp.foto(5, 'B0) barricate restaurate (danno 0)', 'restauro: a tempo, in 🪵') \g /dev/null
update world_defs set level = 4 where building_id = 'tT' and kind = 'barricate';
select pg_temp.foto(6, 'B) + barricate al livello 4', 'oltre il livello 3 le fortificazioni non contano più') \g /dev/null
update world_defs set level = 3 where building_id = 'tT' and kind = 'barricate';
update world_defs set danno = 0 where building_id = 'tT' and kind = 'fossato';
select pg_temp.foto(7, 'B1) fossato restaurato (danno 0)', 'ferma i corridori') \g /dev/null
-- C) livello della casa 3 → 4
update world_buildings set level = 4 where building_id = 'tT';
select pg_temp.foto(8, 'C) + livello della casa (3 → 4)', '+12 alla difesa, sempre') \g /dev/null
update world_buildings set level = 3 where building_id = 'tT';
-- D) livello del giocatore 8 → 9: l'orda diventa più forte
update world_wallet set lifetime = 6400 where user_id = :T;
select pg_temp.foto(9, 'D) + livello del GIOCATORE (8 → 9)', 'attacco +2 e zombie speciali +3%') \g /dev/null
update world_wallet set lifetime = 4900 where user_id = :T;

select n as "#", passo, liv_g as "liv. giocatore", liv_casa as "liv. casa", difesa, att_min as "attacco min", att_max as "attacco max", specials as "di cui speciali", perc as "% tenere", nota from passi order by n;

-- controlli
select pg_temp.ok((select perc from passi where n = 2) < (select perc from passi where n = 1), 'lo sfondamento abbassa la % (difese danneggiate)');
select pg_temp.ok((select difesa from passi where n = 3) = (select difesa from passi where n = 2) + 6, 'assi: +6 alla difesa');
select pg_temp.ok((select difesa from passi where n = 4) = (select difesa from passi where n = 2) + 18, 'assi: massimo +18');
select pg_temp.ok((select att_min from passi where n = 6) = (select att_min from passi where n = 5), 'barricate oltre il livello 3: nessun effetto (tetto del calcolo)');
select pg_temp.ok((select difesa from passi where n = 8) = (select difesa from passi where n = 7) + 12, 'livello della casa: +12');
select pg_temp.ok((select att_min from passi where n = 9) > (select att_min from passi where n = 1), 'livello del giocatore: attacco più forte');

select 'TENUTA OK';
rollback;
