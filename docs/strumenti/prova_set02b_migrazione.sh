#!/bin/bash
# Prova del passaggio dei compagni di prima (SET-02b, migrazione 074) e del ritorno indietro, sul Postgres di prova:
# ritorno indietro → database come prima della 074 (colonne nuove tolte) → compagni "vecchi" (feriti, senza letto, fuori
# con un attacco, pasti arretrati) → migrazione 074 → controlli. Tutto in una transazione annullata.
# Lancio: bash docs/strumenti/prova_set02b_migrazione.sh <cartella di db_locale.sh> → "MIGRAZIONE SQUADRA OK".
set -e
D="${1:?cartella del database di prova}"
R="$(cd "$(dirname "$0")/../.." && pwd)"
psql -h "$D" -p 5499 -U postgres -d zsh -v ON_ERROR_STOP=1 -q -At <<SQL 2>&1 | grep -E "ok:|FALLITA|ERROR|OK$" | sed 's/^psql:[^ ]* //'
begin;
\o /dev/null
\i $R/supabase/ripristino/074_indietro.sql
-- com'era il database prima della 074
alter table public.world_compagni drop column spec, drop column salute, drop column sfollato;
alter table public.world_squadra drop column persi;
drop table public.world_compagni_bak_074, public.world_reclute, public.world_compagni_persi;
create or replace function pg_temp.ok(c boolean, t text) returns void language plpgsql as \$\$ begin if not coalesce(c,false) then raise exception 'FALLITA: %', t; end if; raise notice 'ok: %', t; end \$\$;
insert into auth.users(id) values ('d1111111-1111-1111-1111-111111111111'), ('d2222222-2222-2222-2222-222222222222') on conflict do nothing;
select public.w_wallet('d1111111-1111-1111-1111-111111111111'), public.w_wallet('d2222222-2222-2222-2222-222222222222');
update world_wallet set cibo = 100 where user_id in ('d1111111-1111-1111-1111-111111111111', 'd2222222-2222-2222-2222-222222222222');
insert into world_homes(user_id, building_id, lat, lon, status) values ('d1111111-1111-1111-1111-111111111111','mgH1',44.0,8.0,'home') on conflict do nothing;
-- 6 compagni con un letto solo da 4: 1 ferito, 1 fuori con un attacco, 2 senza letto
insert into world_compagni(user_id, nome, bid, ferito_fino) values
  ('d1111111-1111-1111-1111-111111111111','Ada','mgH1', now() + interval '5 hours'),
  ('d1111111-1111-1111-1111-111111111111','Bruno','mgH1', null),
  ('d1111111-1111-1111-1111-111111111111','Carlo','mgH1', null),
  ('d1111111-1111-1111-1111-111111111111','Dario','mgH1', now() - interval '1 hour'),
  ('d1111111-1111-1111-1111-111111111111','Elsa',null, null),
  ('d1111111-1111-1111-1111-111111111111','Franco',null, null);
insert into world_attacchi(attaccante, vittima, bid, casa_vera, minuti, forza, impatto)
  values ('d1111111-1111-1111-1111-111111111111','d2222222-2222-2222-2222-222222222222','mgX',true,10,50, now() + interval '10 minutes');
update world_compagni set attacco_id = (select max(id) from world_attacchi) where nome = 'Bruno' and user_id = 'd1111111-1111-1111-1111-111111111111';
-- pasti arretrati di 2 giorni da pagare con le regole di prima (🥫 1 a testa)
insert into world_squadra(user_id, pasto) values ('d1111111-1111-1111-1111-111111111111', current_date - 2)
  on conflict (user_id) do update set pasto = excluded.pasto;
\i $R/supabase/migrazioni/074_set02b_squadra.sql
\o
select pg_temp.ok((select count(*) from world_compagni where user_id = 'd1111111-1111-1111-1111-111111111111') = 6, 'nessun compagno cancellato dalla migrazione');
select pg_temp.ok((select count(*) from world_compagni_bak_074 where user_id = 'd1111111-1111-1111-1111-111111111111') = 6, 'copia completa fatta prima del cambio');
select pg_temp.ok((select cibo from world_wallet where user_id = 'd1111111-1111-1111-1111-111111111111') = 100 - 2 * 6, 'pasti arretrati pagati con le regole di prima (2 giorni × 6 × 🥫 1), non ×3');
select pg_temp.ok((select pasto from world_squadra where user_id = 'd1111111-1111-1111-1111-111111111111') = current_date, 'da oggi si paga con le regole nuove');
select pg_temp.ok((select salute from world_compagni where nome = 'Ada' and user_id = 'd1111111-1111-1111-1111-111111111111') = 83
  and (select salute from world_compagni where nome = 'Dario' and user_id = 'd1111111-1111-1111-1111-111111111111') = 100
  and not exists (select 1 from world_compagni where ferito_fino is not null and user_id = 'd1111111-1111-1111-1111-111111111111'), 'ferito di prima → 83%, guarito → 100%, niente più attese');
select pg_temp.ok((select count(*) from world_compagni where spec is not null and user_id = 'd1111111-1111-1111-1111-111111111111') = 0, 'nessuna specializzazione data a caso');
select pg_temp.ok((select attacco_id is not null from world_compagni where nome = 'Bruno' and user_id = 'd1111111-1111-1111-1111-111111111111'), 'la missione in corso è conservata');
select pg_temp.ok((select count(*) from world_compagni where bid is null and user_id = 'd1111111-1111-1111-1111-111111111111') = 2, 'i 2 senza letto restano in attesa della scelta del giocatore');
select pg_temp.ok(public.w_squadra_pts('mgH1') = 0, 'finché non si sceglie la specializzazione non difendono');
select 'MIGRAZIONE SQUADRA OK';
rollback;
SQL
