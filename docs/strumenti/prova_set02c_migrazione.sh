#!/bin/bash
# Prova del passaggio delle spedizioni di prima (SET-02c, migrazione 075) e del ritorno indietro, sul Postgres di prova:
# ritorno indietro → database come prima della 075 (colonne nuove tolte) → due spedizioni in viaggio con la Radio (sistema
# di prima) → migrazione 075 → controlli. Tutto in una transazione annullata.
# Lancio: bash docs/strumenti/prova_set02c_migrazione.sh <cartella di db_locale.sh> → "MIGRAZIONE ESPLORAZIONI OK".
set -e
D="${1:?cartella del database di prova}"
R="$(cd "$(dirname "$0")/../.." && pwd)"
psql -h "$D" -p 5499 -U postgres -d zsh -v ON_ERROR_STOP=1 -q -At <<SQL 2>&1 | grep -E "ok:|FALLITA|ERROR|OK$" | sed 's/^psql:[^ ]* //'
begin;
\o /dev/null
\i $R/supabase/ripristino/075_indietro.sql
alter table public.world_spedizioni drop column unita, drop column compagno_id, drop column casa, drop column radio, drop column durata_base;
alter table public.world_compagni drop column sped_id;
create or replace function pg_temp.ok(c boolean, t text) returns void language plpgsql as \$\$ begin if not coalesce(c,false) then raise exception 'FALLITA: %', t; end if; raise notice 'ok: %', t; end \$\$;
insert into auth.users(id) values ('d3333333-3333-3333-3333-333333333333') on conflict do nothing;
select public.w_wallet('d3333333-3333-3333-3333-333333333333'), public.w_sup('d3333333-3333-3333-3333-333333333333');
update world_wallet set cibo = 500, carb = 500 where user_id = 'd3333333-3333-3333-3333-333333333333';
update world_superstite set energia = 20, abil = '{"resistenza": 20}', equip = '{"radio": 1}' where user_id = 'd3333333-3333-3333-3333-333333333333';
insert into world_homes(user_id, building_id, lat, lon, status) values ('d3333333-3333-3333-3333-333333333333','mgS1',42.0,12.0,'home') on conflict do nothing;
select set_config('request.jwt.claim.sub', 'd3333333-3333-3333-3333-333333333333', false);
-- regole di prima: con la Radio 1 partono 2 spedizioni insieme
select public.world_sped_parti('legno', 'Vecchia1', 42.003, 12.002);
select public.world_sped_parti('cibo', 'Vecchia2', 42.005, 12.004);
\o
select pg_temp.ok((select count(*) from world_spedizioni where user_id = 'd3333333-3333-3333-3333-333333333333' and stato = 'via') = 2, 'prima della 075: due spedizioni in viaggio con la Radio');
select end_at as e1 from world_spedizioni where user_id = 'd3333333-3333-3333-3333-333333333333' and nome = 'Vecchia1' \gset
\o /dev/null
\i $R/supabase/migrazioni/075_set02c_esplorazioni.sql
\o
select pg_temp.ok((select count(*) from world_spedizioni where user_id = 'd3333333-3333-3333-3333-333333333333' and stato = 'via' and unita = 'vecchia') = 2, 'dopo la 075: le due spedizioni restano, segnate come "vecchia"');
select pg_temp.ok((select end_at from world_spedizioni where user_id = 'd3333333-3333-3333-3333-333333333333' and nome = 'Vecchia1') = :'e1'::timestamptz, 'durata e scadenza non cambiano');
select pg_temp.ok((public.world_sped_parti('misto', 'Nuova', 42.007, 12.006)::jsonb->>'ok')::boolean, 'le spedizioni di prima non occupano il superstite: ne parte una personale');
update world_spedizioni set end_at = now() - interval '1 minute' where user_id = 'd3333333-3333-3333-3333-333333333333' and unita = 'vecchia';
select pg_temp.ok((select bool_and((public.world_sped_raccogli(id)::jsonb->>'ok')::boolean) from world_spedizioni where user_id = 'd3333333-3333-3333-3333-333333333333' and unita = 'vecchia'),
  'le spedizioni di prima si raccolgono come prima');
select pg_temp.ok((select count(*) from world_spedizioni where user_id = 'd3333333-3333-3333-3333-333333333333' and unita = 'vecchia' and stato = 'raccolta') = 2, 'una volta sola, e lo storico resta');
select 'MIGRAZIONE ESPLORAZIONI OK';
rollback;
SQL
