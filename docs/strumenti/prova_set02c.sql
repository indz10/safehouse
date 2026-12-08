-- Prova SET-02c (migrazione 075) sul Postgres di prova: esplorazioni individuali (scenari A–N del documento SET-02, 6.5),
-- Radio che accorcia la durata, partenza dalla casa dell'Esploratore, Raccogli che libera l'unità, spedizioni di prima.
-- Lancio: psql -h <cartella di db_locale.sh> -p 5499 -U postgres -d zsh -f docs/strumenti/prova_set02c.sql → "ESPLORAZIONI OK".
-- Tutto in una transazione annullata alla fine: non lascia dati.
\set ON_ERROR_STOP 1
\set QUIET 1
\pset tuples_only on
\o /dev/null
begin;
create or replace function pg_temp.ok(c boolean, t text) returns void language plpgsql as $$ begin if not coalesce(c,false) then raise exception 'FALLITA: %', t; end if; raise notice 'ok: %', t; end $$;
create or replace function pg_temp.io(u text) returns void language plpgsql as $$ begin perform set_config('request.jwt.claim.sub', u, false); end $$;
create or replace function pg_temp.j(x json) returns jsonb language sql as $$ select x::jsonb $$;
-- parte verso un punto a ~m metri a nord-est della casa h (sempre diverso, per la regola delle 12 ore)
create or replace function pg_temp.parti(u uuid, n int, comp bigint, lat0 double precision default 44.5, lon0 double precision default 11.3) returns jsonb language sql as $$
  select public.w_sped_avvia(u, 'legno', 'Posto ' || n, lat0 + 0.002 + n * 0.0011, lon0 + 0.001 + n * 0.0009, comp)::jsonb $$;
\set A '''a0000000-0000-0000-0000-00000000c0a1'''
\set B '''a0000000-0000-0000-0000-00000000c0b2'''
insert into auth.users(id) values (:A), (:B) on conflict do nothing;
do $$ declare u uuid; begin foreach u in array array['a0000000-0000-0000-0000-00000000c0a1','a0000000-0000-0000-0000-00000000c0b2']::uuid[] loop
  perform public.w_wallet(u), public.w_sup(u); end loop; end $$;
update world_wallet set cibo = 1000, carb = 1000, legno = 1000 where user_id in (:A, :B);
update world_superstite set energia = 20, abil = '{"resistenza": 20}' where user_id in (:A, :B);
insert into world_homes(user_id, building_id, lat, lon, status) values (:A,'esH1',44.5,11.3,'home'),(:B,'esH2',44.5,11.3,'home') on conflict do nothing;

-- ===== regole
select pg_temp.ok((public.w_squadra_cfg()->>'radio_pct')::int = 5 and (public.w_squadra_cfg()->>'radio_max')::int = 3 and (public.w_squadra_cfg()->>'sped_personali')::int = 1
  and (public.w_squadra_cfg()->>'esploratore_salute_partenza')::int = 100, 'regole in w_squadra_cfg: Radio 5% fino a 3, una spedizione personale, Esploratori al 100%');
-- K. Radio 0–3
select pg_temp.ok(array[public.w_radio_durata(120,0), public.w_radio_durata(120,1), public.w_radio_durata(120,2), public.w_radio_durata(120,3), public.w_radio_durata(120,9)]
  = array[120,114,108,102,102], 'K. Radio: 120 min → 120, 114, 108, 102 (mai oltre il livello 3)');

-- ===== A. livello 0, nessun compagno: una spedizione personale
select pg_temp.io(:A);
select pg_temp.j(public.world_sup_info()) ia \gset
select pg_temp.ok((:'ia'::jsonb->>'max_sped')::int = 1 and jsonb_array_length(:'ia'::jsonb->'unita') = 1 and (:'ia'::jsonb->'unita'->0->>'libero')::boolean, 'A. livello 0: una sola unità (il superstite principale), libera');
select pg_temp.j(public.world_sped_parti('legno', 'Bosco', 44.503, 11.302)) a1 \gset
select pg_temp.ok((:'a1'::jsonb->>'ok')::boolean and (select unita from world_spedizioni where id = (:'a1'::jsonb->>'id')::bigint) = 'io', 'A. spedizione personale partita (anche con l’app di prima)');
select pg_temp.j(public.world_sped_parti('cibo', 'Orto', 44.505, 11.305)) a2 \gset
select pg_temp.ok(not (:'a2'::jsonb->>'ok')::boolean and (:'a2'::jsonb->>'occupato')::boolean, 'A. una seconda spedizione personale no');
update world_superstite set equip = '{"radio": 3}' where user_id = :A;
select pg_temp.ok(not (pg_temp.j(public.world_sped_parti('cibo', 'Orto', 44.505, 11.305))->>'ok')::boolean, 'la Radio non dà più spedizioni in più');

-- ===== B. Esploratore 4 e quattro Esploratori: 5 spedizioni insieme
select pg_temp.io(:B);
update world_superstite set abil = abil || '{"esploratore": 4}' where user_id = :B;
insert into world_buildings(building_id, lat, lon, owner, paid) values ('esB2', 44.52, 11.33, :B, 100) on conflict do nothing;
insert into world_compagni(user_id, nome, bid, spec, salute) values (:B,'Esp1','esH2','esploratore',100),(:B,'Esp2','esH2','esploratore',100),
  (:B,'Esp3','esH2','esploratore',100),(:B,'Esp4','esB2','esploratore',100),(:B,'Dif1','esH2','difensore',100);
select pg_temp.j(public.world_sup_info()) ib \gset
select pg_temp.ok((:'ib'::jsonb->>'max_sped')::int = 5 and jsonb_array_length(:'ib'::jsonb->'unita') = 5, 'B. spedizioni teoriche = 4 Esploratori + 1 = 5 unità');
select pg_temp.ok((pg_temp.parti(:B::uuid, 1, null)->>'ok')::boolean, 'B. 1/5: il superstite principale');
do $$ declare r record; n int := 2; x jsonb; begin
  for r in select id from world_compagni where user_id = 'a0000000-0000-0000-0000-00000000c0b2' and spec = 'esploratore' and bid = 'esH2' order by id loop
    x := pg_temp.parti('a0000000-0000-0000-0000-00000000c0b2', n, r.id);
    if not (x->>'ok')::boolean then raise exception 'FALLITA: Esploratore % non parte: %', n, x->>'msg'; end if; n := n + 1;
  end loop;
end $$;
select id esp4 from world_compagni where user_id = :B and nome = 'Esp4' \gset
-- G. l'Esploratore di esB2 parte da esB2: un posto vicino a esB2 e lontano da casa
select pg_temp.parti(:B::uuid, 1, :esp4, 44.52, 11.33) g1 \gset
select pg_temp.ok((:'g1'::jsonb->>'ok')::boolean, 'B. 5/5: anche il quarto Esploratore parte');
select pg_temp.ok((select casa from world_spedizioni where id = (:'g1'::jsonb->>'id')::bigint) = 'esB2'
  and (select km from world_spedizioni where id = (:'g1'::jsonb->>'id')::bigint) < 1
  and public.w_km(44.5, 11.3, (select lat from world_spedizioni where id = (:'g1'::jsonb->>'id')::bigint), (select lon from world_spedizioni where id = (:'g1'::jsonb->>'id')::bigint)) > 3,
  'G. distanza calcolata dalla casa dell’Esploratore (esB2), non dalla casa vera');
select pg_temp.ok((select count(*) from world_spedizioni where user_id = :B and stato = 'via') = 5, 'B. cinque spedizioni insieme');
select pg_temp.ok(not (pg_temp.parti(:B::uuid, 40, (select id from world_compagni where user_id = :B and nome = 'Dif1'))->>'ok')::boolean, 'un Difensore non fa spedizioni');
-- G bis. raggio: l'Esploratore di casa non arriva a un posto vicino solo a esB2 se oltre il raggio
select pg_temp.ok((select calc->>'chi' from world_spedizioni where id = (:'g1'::jsonb->>'id')::bigint) = 'Esp4', 'si registra chi è partito');

-- ===== C. quinto Esploratore con abilità 4: no
select pg_temp.j(public.w_compagno_nuovo(:B)) c1 \gset
select pg_temp.ok(not (pg_temp.j(public.world_squadra_recluta((:'c1'::jsonb->>'offerta')::bigint, 'esB2', 'esploratore'))->>'ok')::boolean, 'C. quinto Esploratore con abilità 4: vietato');

-- ===== D. Esploratore già fuori: niente seconda spedizione, niente cura, niente spostamento
select pg_temp.ok(not (pg_temp.parti(:B::uuid, 41, :esp4)->>'ok')::boolean, 'D. Esploratore già fuori: seconda spedizione no');
update world_compagni set salute = 90 where id = :esp4;
select pg_temp.ok(not (pg_temp.j(public.world_squadra_cura(:esp4))->>'ok')::boolean and not (pg_temp.j(public.world_squadra_sposta(:esp4, 'esH2'))->>'ok')::boolean, 'D. fuori in spedizione: niente cura né spostamento');
update world_compagni set salute = 100 where id = :esp4;
select pg_temp.ok((select (u->>'stato') from json_array_elements((public.world_sup_info())->'unita') u where (u->>'id')::bigint = :esp4) = 'in_sped', 'D. la scheda lo mostra fuori in spedizione');

-- ===== H. finita ma non raccolta: l'unità resta impegnata
update world_spedizioni set end_at = now() - interval '1 minute' where user_id = :B and stato = 'via';
select pg_temp.ok(not (pg_temp.parti(:B::uuid, 42, :esp4)->>'ok')::boolean and (select sped_id from world_compagni where id = :esp4) is not null, 'H. tornata ma non raccolta: Esp4 ancora impegnato');
select pg_temp.ok(not (pg_temp.parti(:B::uuid, 43, null)->>'ok')::boolean, 'H. anche il superstite principale finché non raccoglie');

-- ===== I. Raccogli: libero; J. doppio Raccogli: niente doppioni
select id sp4 from world_spedizioni where compagno_id = :esp4 and stato = 'via' \gset
select legno l0 from world_wallet where user_id = :B \gset
select xp x0 from world_superstite where user_id = :B \gset
select pg_temp.j(public.world_sped_raccogli(:sp4)) r1 \gset
select pg_temp.ok((:'r1'::jsonb->>'ok')::boolean and (select sped_id from world_compagni where id = :esp4) is null and (:'r1'::jsonb->>'chi') = 'Esp4', 'I. raccolta: Esp4 torna libero');
select legno l1 from world_wallet where user_id = :B \gset
select xp x1 from world_superstite where user_id = :B \gset
select pg_temp.ok(:l1 > :l0 and :x1 > :x0, 'I. premi al giocatore e XP al superstite principale');
select pg_temp.ok(not (pg_temp.j(public.world_sped_raccogli(:sp4))->>'ok')::boolean and (select legno from world_wallet where user_id = :B) = :l1
  and (select xp from world_superstite where user_id = :B) = :x1, 'J. secondo Raccogli: rifiutato, niente risorse né XP in più');
select pg_temp.ok((select salute from world_compagni where id = :esp4) = 100, 'nessuna ferita nuova (sped_ko_danno = 0, come prima)');
select pg_temp.ok((pg_temp.parti(:B::uuid, 44, :esp4, 44.52, 11.33)->>'ok')::boolean, 'I. dopo il Raccogli Esp4 riparte');

-- ===== E. ferito: non parte; F. curato al 100%: parte
select id esp1 from world_compagni where user_id = :B and nome = 'Esp1' \gset
select id sp1 from world_spedizioni where compagno_id = :esp1 and stato = 'via' \gset
select pg_temp.j(public.world_sped_raccogli(:sp1)) x \gset
update world_compagni set salute = 75 where id = :esp1;
select pg_temp.parti(:B::uuid, 45, :esp1) e1 \gset
select pg_temp.ok(not (:'e1'::jsonb->>'ok')::boolean and (:'e1'::jsonb->>'ferito')::boolean and (:'e1'::jsonb->>'cura')::int = 25, 'E. Esploratore al 75%: non parte, cura 🥫 25');
select pg_temp.ok((select (u->>'stato') || ':' || (u->>'cura') from json_array_elements((public.world_sup_info())->'unita') u where (u->>'id')::bigint = :esp1) = 'ferito:25', 'E. la scheda mostra ferito e il costo della cura');
select pg_temp.j(public.world_squadra_cura(:esp1)) x \gset
select pg_temp.ok((pg_temp.parti(:B::uuid, 46, :esp1)->>'ok')::boolean, 'F. curato al 100%: riparte');

-- ===== K bis. la Radio accorcia davvero la spedizione
update world_superstite set equip = '{"radio": 2}' where user_id = :B;
select id sp0 from world_spedizioni where user_id = :B and unita = 'io' and stato = 'via' \gset
select pg_temp.j(public.world_sped_raccogli(:sp0)) x \gset
select pg_temp.parti(:B::uuid, 47, null) k1 \gset
select pg_temp.ok((:'k1'::jsonb->>'ok')::boolean and (:'k1'::jsonb->>'radio')::int = 2 and (:'k1'::jsonb->>'min')::int = public.w_radio_durata((:'k1'::jsonb->>'min_base')::int, 2)
  and (select radio from world_spedizioni where id = (:'k1'::jsonb->>'id')::bigint) = 2
  and (select durata_base from world_spedizioni where id = (:'k1'::jsonb->>'id')::bigint) = (:'k1'::jsonb->>'min_base')::int, 'K. Radio 2: durata −10% registrata (durata ordinaria e livello della Radio)');
-- la durata di una spedizione già partita non cambia se la Radio sale
select end_at e0 from world_spedizioni where id = (:'k1'::jsonb->>'id')::bigint \gset
update world_superstite set equip = '{"radio": 3}' where user_id = :B;
select pg_temp.ok((select end_at from world_spedizioni where id = (:'k1'::jsonb->>'id')::bigint) = :'e0'::timestamptz, 'K. nessun cambio retroattivo sulle spedizioni partite');

-- ===== L. spedizioni partite prima della 075
insert into world_spedizioni(user_id, kind, nome, lat, lon, km, start_at, end_at, rischio, energia, calc, unita)
  values (:A, 'cibo', 'Vecchia', 44.51, 11.31, 1, now() - interval '1 hour', now() - interval '1 minute', 0, 1, '{"bottino": 10, "xp": 5, "tesoro": 0}', 'vecchia') returning id vid \gset
select pg_temp.io(:A);
select pg_temp.ok((select count(*) from world_spedizioni where user_id = :A and stato = 'via') = 2, 'L. la spedizione di prima resta insieme a quella personale (non occupa nessuno)');
select pg_temp.j(public.world_sped_raccogli(:vid)) v1 \gset
select pg_temp.ok((:'v1'::jsonb->>'ok')::boolean and not (pg_temp.j(public.world_sped_raccogli(:vid))->>'ok')::boolean, 'L. si raccoglie come prima, una volta sola');

-- ===== casa persa mentre l'Esploratore è fuori: letto riservato con priorità
select pg_temp.io(:B);
select id esp2 from world_compagni where user_id = :B and nome = 'Esp2' \gset
update world_compagni set bid = 'esB2' where id = :esp2;
select pg_temp.j(public.world_sell('esB2')) x \gset
select pg_temp.ok((select bid from world_compagni where id = :esp2) = 'esH2' and not (select sfollato from world_compagni where id = :esp2)
  and (select bid is null and sfollato from world_compagni where id = :esp4), 'casa persa con 2 Esploratori fuori e 1 letto libero: Esp2 ha il letto riservato, Esp4 resta fuori senza letto');
select pg_temp.ok((select count(*) from world_compagni where user_id = :B and bid = 'esH2') = 4, 'nessun letto superato');
select pg_temp.ok((select stato from world_spedizioni where id = (select sped_id from world_compagni where id = :esp2)) = 'via', 'casa persa: la spedizione in corso non si interrompe');

-- ===== N. Esploratore 20: 21 unità al massimo
update world_superstite set abil = abil || '{"esploratore": 20}' where user_id = :B;
select pg_temp.ok(public.w_esploratori_max(:B) = 20, 'N. livello 20: fino a 20 Esploratori');
insert into world_buildings(building_id, lat, lon, owner, paid) select 'esN' || g, 44.5 + g * 0.0001, 11.3, :B, 100 from generate_series(1, 5) g on conflict do nothing;
insert into world_compagni(user_id, nome, bid, spec, salute) select :B, 'EspN' || g, 'esN' || (1 + (g - 1) / 4), 'esploratore', 100 from generate_series(1, 16) g;
select pg_temp.ok((select count(*) from world_compagni where user_id = :B and spec = 'esploratore') = 20 and (pg_temp.j(public.world_sup_info())->>'max_sped')::int = 21, 'N. 20 Esploratori + il superstite = 21 spedizioni insieme');
select pg_temp.j(public.w_compagno_nuovo(:B)) n1 \gset
select pg_temp.ok(not (pg_temp.j(public.world_squadra_recluta((:'n1'::jsonb->>'offerta')::bigint, null, 'esploratore'))->>'ok')::boolean, 'N. il 21° Esploratore no');

-- ===== permessi
select pg_temp.ok(not has_function_privilege('authenticated', 'public.w_sped_avvia(uuid, text, text, double precision, double precision, bigint)', 'execute')
  and has_function_privilege('authenticated', 'public.world_sped_parti_unita(text, text, double precision, double precision, bigint)', 'execute')
  and not has_function_privilege('anon', 'public.world_sped_parti_unita(text, text, double precision, double precision, bigint)', 'execute'), 'funzione interna chiusa, quella dell’app solo con l’account');
select pg_temp.io(:A);
select pg_temp.ok(not (pg_temp.j(public.world_sped_parti_unita('legno', 'X', 44.52, 11.33, :esp4))->>'ok')::boolean, 'l’Esploratore di un altro giocatore no');
set role authenticated;
do $$ declare r jsonb; begin
  perform set_config('request.jwt.claim.sub', 'a0000000-0000-0000-0000-00000000c0b2', false);
  r := public.world_sup_info()::jsonb;
  if (r->>'max_sped')::int <> 21 then raise exception 'FALLITA: scheda come authenticated'; end if;
  begin perform public.w_sped_avvia('a0000000-0000-0000-0000-00000000c0b2', 'legno', 'x', 44.5, 11.3, null); raise exception 'FALLITA: w_sped_avvia aperta';
  exception when insufficient_privilege then null; end;
  raise notice 'ok: col ruolo authenticated la scheda funziona e w_sped_avvia è chiusa';
end $$;
reset role;

\o
select 'ESPLORAZIONI OK' as risultato;
rollback;
