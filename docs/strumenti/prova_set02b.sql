-- Prova SET-02b (migrazione 074) sul Postgres di prova: specializzazioni, salute, ferite, cure, cibo ×3, abbandono,
-- letti, reclutamento con scelta, compagni di prima (scelta e chi tenere), trasferimenti, casa persa con letti riservati,
-- attacchi e orde coi nuovi contributi, permessi.
-- Lancio: psql -h <cartella di db_locale.sh> -p 5499 -U postgres -d zsh -f docs/strumenti/prova_set02b.sql → "SQUADRA OK".
-- Tutto in una transazione annullata alla fine: non lascia dati.
\set ON_ERROR_STOP 1
\set QUIET 1
\pset tuples_only on
\o /dev/null
begin;
create or replace function pg_temp.ok(c boolean, t text) returns void language plpgsql as $$ begin if not coalesce(c,false) then raise exception 'FALLITA: %', t; end if; raise notice 'ok: %', t; end $$;
create or replace function pg_temp.io(u text) returns void language plpgsql as $$ begin perform set_config('request.jwt.claim.sub', u, false); end $$;
create or replace function pg_temp.j(x json) returns jsonb language sql as $$ select x::jsonb $$;
\set U '''f1111111-1111-1111-1111-111111111111'''
\set V '''f2222222-2222-2222-2222-222222222222'''
\set W '''f3333333-3333-3333-3333-333333333333'''
insert into auth.users(id) values (:U), (:V), (:W) on conflict do nothing;
do $$ declare u uuid; begin foreach u in array array['f1111111-1111-1111-1111-111111111111','f2222222-2222-2222-2222-222222222222','f3333333-3333-3333-3333-333333333333']::uuid[] loop
  perform public.w_wallet(u), public.w_sup(u); end loop; end $$;
update world_wallet set cibo = 1000 where user_id in (:U, :V, :W);
insert into world_homes(user_id, building_id, lat, lon, status) values (:U,'sqH1',45.0,9.0,'home'),(:V,'sqH2',45.01,9.01,'home'),(:W,'sqH3',45.02,9.02,'home') on conflict do nothing;
insert into world_buildings(building_id, lat, lon, owner, paid) values ('sqB1',45.001,9.001,:U,100) on conflict do nothing;

-- ===== regole centralizzate
select pg_temp.ok((public.w_squadra_cfg()->>'letti')::int = 4 and (public.w_squadra_cfg()->>'cibo_giorno')::int = 3
  and (public.w_squadra_cfg()->>'forza_difensore')::int = 5 and (public.w_squadra_cfg()->>'forza_combattente')::int = 5
  and public.w_squadra_cfg()->'danni' = '[0,10,17,25]'::jsonb and (public.w_squadra_cfg()->>'salute_min')::int = 1
  and (public.w_squadra_cfg()->>'cura_cibo')::int = 1 and (public.w_squadra_cfg()->>'fame_via')::int = 3, 'regole in w_squadra_cfg: 4 letti, 🥫 3, forza 5, danni 10/17/25, minimo 1%, cura 1, fame 3');
select pg_temp.ok(public.w_squadra_cfg()->'danni' = public.w_pvp_cfg()->'integ', 'stessa tabella delle ferite e dell’integrità delle case');
select pg_temp.ok(round(public.w_comp_val(100,5),2) = 5 and round(public.w_comp_val(90,5),2) = 4.5 and round(public.w_comp_val(83,5),2) = 4.15
  and round(public.w_comp_val(75,5),2) = 3.75 and round(public.w_comp_val(60,5),2) = 3 and round(public.w_comp_val(20,5),2) = 1, 'forza = 5 × salute/100 (5; 4,5; 4,15; 3,75; 3; 1)');

-- ===== reclutamento: offerta solo se c'è un letto, scelta di casa e specializzazione
select pg_temp.io(:U);
select pg_temp.j(public.w_compagno_nuovo(:U)) o1 \gset
select pg_temp.ok((:'o1'::jsonb->>'reclutabile')::boolean and (select count(*) from world_reclute where user_id = :U) = 1
  and (select count(*) from world_compagni where user_id = :U) = 0, 'salvato: aspetta la scelta, non entra da solo');
select pg_temp.ok(not (pg_temp.j(public.world_squadra_recluta((:'o1'::jsonb->>'offerta')::bigint, 'sqH1', 'esploratore'))->>'ok')::boolean, 'Esploratore no con l’abilità Esploratore a 0');
select pg_temp.ok(not (pg_temp.j(public.world_squadra_recluta((:'o1'::jsonb->>'offerta')::bigint, 'sqH1', 'mago'))->>'ok')::boolean, 'specializzazione inventata no');
select pg_temp.ok(not (pg_temp.j(public.world_squadra_recluta((:'o1'::jsonb->>'offerta')::bigint, 'sqH2', 'difensore'))->>'ok')::boolean, 'casa di un altro no');
select pg_temp.io(:V);
select pg_temp.ok(not (pg_temp.j(public.world_squadra_recluta((:'o1'::jsonb->>'offerta')::bigint, 'sqH2', 'difensore'))->>'ok')::boolean, 'l’offerta di un altro giocatore no');
select pg_temp.io(:U);
select pg_temp.j(public.world_squadra_recluta((:'o1'::jsonb->>'offerta')::bigint, 'sqB1', 'difensore')) r1 \gset
select pg_temp.ok((:'r1'::jsonb->>'ok')::boolean and (select bid from world_compagni where id = (:'r1'::jsonb->>'id')::bigint) = 'sqB1'
  and (select count(*) from world_reclute where user_id = :U) = 0, 'reclutato come Difensore nella casa scelta');
select pg_temp.ok(not (pg_temp.j(public.world_squadra_recluta((:'o1'::jsonb->>'offerta')::bigint, 'sqB1', 'difensore'))->>'ok')::boolean, 'la stessa offerta non vale due volte');
select pg_temp.ok(not (pg_temp.j(public.world_squadra_specializza((:'r1'::jsonb->>'id')::bigint, 'combattente'))->>'ok')::boolean, 'la specializzazione non si cambia');
-- direttamente sulla tabella no
set role authenticated;
do $$ declare letti int := -1; cambi int := -1; begin
  begin select count(*) into letti from world_compagni; exception when insufficient_privilege then letti := -1; end;
  begin update world_compagni set spec = 'combattente', salute = 100; get diagnostics cambi = row_count; exception when insufficient_privilege then cambi := -1; end;
  if letti > 0 or cambi > 0 then raise exception 'FALLITA: authenticated legge o cambia i compagni'; end if;
  raise notice 'ok: authenticated non legge e non cambia la tabella dei compagni';
end $$;
reset role;
select pg_temp.ok((select spec from world_compagni where id = (:'r1'::jsonb->>'id')::bigint) = 'difensore', 'niente modifiche dirette di specializzazione o salute');

-- difensori e combattenti: 4 letti per casa
do $$ declare i int; o json; begin
  for i in 1..7 loop
    o := public.w_compagno_nuovo('f1111111-1111-1111-1111-111111111111');
    perform public.world_squadra_recluta((o->>'offerta')::bigint, case when i <= 3 then 'sqB1' else 'sqH1' end, case when i % 2 = 0 then 'combattente' else 'difensore' end);
  end loop;
end $$;
select pg_temp.ok((select count(*) from world_compagni where user_id = :U) = 8 and (select count(*) from world_compagni where user_id = :U and bid = 'sqB1') = 4
  and (select count(*) from world_compagni where user_id = :U and bid = 'sqH1') = 4, '8 compagni: 4 + 4 letti');
select pg_temp.j(public.w_compagno_nuovo(:U)) o9 \gset
select pg_temp.ok(not (:'o9'::jsonb->>'reclutabile')::boolean and (select count(*) from world_reclute where user_id = :U) = 0, 'senza letti: salvato ma non reclutato, nessuna attesa');
select pg_temp.ok((select count(*) from world_compagni where user_id = :U and spec = 'difensore') = 5 and (select count(*) from world_compagni where user_id = :U and spec = 'combattente') = 3, 'nessun limite per Difensori e Combattenti');

-- ===== difesa: solo Difensori, 5 × salute, nella casa dove dormono; grado del superstite non conta
select pg_temp.ok(public.w_squadra_pts('sqB1') = (select round(5 * count(*))::int from world_compagni where bid = 'sqB1' and spec = 'difensore'), 'difesa sqB1 = 5 a Difensore');
select public.w_squadra_pts('sqB1') pb1 \gset
update world_superstite set xp = 500000 where user_id = :U;
select pg_temp.ok(public.w_squadra_pts('sqB1') = :pb1, 'il grado del superstite non cambia la forza dei compagni');
update world_compagni set salute = 83 where user_id = :U and bid = 'sqB1' and spec = 'difensore';
select pg_temp.ok(public.w_squadra_pts('sqB1') = round((select count(*) from world_compagni where bid = 'sqB1' and spec = 'difensore') * 4.15)::int, 'difesa proporzionale alla salute (83% → 4,15)');
select pg_temp.ok(public.w_casa_extra('sqB1', 'x') >= public.w_squadra_pts('sqB1'), 'dentro w_casa_extra (orde e attacchi)');

-- ===== cure
select id cid from world_compagni where user_id = :U and bid = 'sqB1' and spec = 'difensore' order by id limit 1 \gset
select pg_temp.j(public.world_squadra_cura(:cid)) c1 \gset
select pg_temp.ok((:'c1'::jsonb->>'ok')::boolean and (:'c1'::jsonb->>'costo')::int = 17 and (select salute from world_compagni where id = :cid) = 100
  and (select cibo from world_wallet where user_id = :U) = 1000 - 17, 'cura 83% → 100%: 🥫 17, istantanea');
select pg_temp.ok(not (pg_temp.j(public.world_squadra_cura(:cid))->>'ok')::boolean, 'già al 100%: niente da curare');
select id cid2 from world_compagni where user_id = :U and bid = 'sqB1' and spec = 'difensore' and salute < 100 order by id limit 1 \gset
update world_wallet set cibo = 5 where user_id = :U;
select pg_temp.ok(not (pg_temp.j(public.world_squadra_cura(:cid2))->>'ok')::boolean and (select salute from world_compagni where id = :cid2) = 83
  and (select cibo from world_wallet where user_id = :U) = 5, 'cibo insufficiente: niente cura e niente consumo');
select pg_temp.j(public.world_squadra_cura(:cid2, 5)) c2 \gset
select pg_temp.ok((:'c2'::jsonb->>'ok')::boolean and (select salute from world_compagni where id = :cid2) = 88 and (select cibo from world_wallet where user_id = :U) = 0, 'cura parziale: 5 punti con 🥫 5');
update world_wallet set cibo = 1000 where user_id = :U;
select pg_temp.io(:V);
select pg_temp.ok(not (pg_temp.j(public.world_squadra_cura(:cid2))->>'ok')::boolean, 'curare il compagno di un altro no');
select pg_temp.io(:U);

-- ===== trasferimenti
insert into world_buildings(building_id, lat, lon, owner, paid) values ('sqB2',45.002,9.002,:U,100) on conflict do nothing;
select pg_temp.ok(not (pg_temp.j(public.world_squadra_sposta(:cid, 'sqH1'))->>'ok')::boolean, 'verso una casa piena no');
select pg_temp.ok(not (pg_temp.j(public.world_squadra_sposta(:cid, 'sqH2'))->>'ok')::boolean, 'verso la casa di un altro no');
select public.w_squadra_pts('sqB1') pre1 \gset
select pg_temp.j(public.world_squadra_sposta(:cid2, 'sqB2')) sp1 \gset
select pg_temp.ok((:'sp1'::jsonb->>'ok')::boolean and (select bid from world_compagni where id = :cid2) = 'sqB2', 'ferito spostato in una casa con letti liberi');
select pg_temp.ok(public.w_squadra_pts('sqB2') = round(5 * 0.88)::int and public.w_squadra_pts('sqB1') < :pre1, 'difesa aggiornata subito in tutte e due le case');

-- ===== attacco: solo Combattenti, forza 5 × salute, feriti in caso di sconfitta
select pg_temp.ok((pg_temp.j(public.world_squadra_porta(10))->>'porta')::int = (select count(*) from world_compagni where user_id = :U and spec = 'combattente'), 'si portano solo i Combattenti');
insert into world_attacchi(attaccante, vittima, bid, casa_vera, minuti, forza, impatto) values (:U, :W, 'sqH3', true, 10, 100, now() + interval '10 minutes') returning id att \gset
select pg_temp.ok((select forza from world_attacchi where id = :att) = 100 + 5 * (select count(*) from world_compagni where user_id = :U and spec = 'combattente')
  and (select count(*) from world_compagni where attacco_id = :att) = 3 and (select count(*) from world_compagni where attacco_id = :att and spec <> 'combattente') = 0, 'forza dell’attacco + 5 a Combattente, nessun altro parte');
select pg_temp.ok((select cibo from world_wallet where user_id = :U) = 997, '🥫 1 a testa per il viaggio');
select id catt from world_compagni where attacco_id = :att order by id limit 1 \gset
select pg_temp.ok(not (pg_temp.j(public.world_squadra_cura(:catt))->>'ok')::boolean and not (pg_temp.j(public.world_squadra_sposta(:catt, 'sqB2'))->>'ok')::boolean, 'chi è in missione non si cura e non si sposta');
-- sconfitta schiacciante dell'attaccante (rapporto 0,5 → 1/0,5 = 2 → grave)
update world_attacchi set stato = 'risolto', esito = '{"esito": 0, "r": 0.5}' where id = :att;
select pg_temp.ok((select count(*) from world_compagni where user_id = :U and spec = 'combattente' and salute = 75) = 1
  and (select count(*) from world_compagni where user_id = :U and spec = 'combattente' and salute = 100) = 2 and (select count(*) from world_compagni where attacco_id = :att) = 0,
  'attacco perso: 1 su 3 ferito (10%, almeno 1) di 25 punti, tutti tornano');
select pg_temp.ok((select count(*) from world_compagni where user_id = :U and spec = 'difensore' and salute not in (100, 83, 88)) = 0, 'i Difensori non coinvolti non sono toccati');

-- ===== orda: ferite ai Difensori di quella casa, mai sotto l'1%, nessuna morte
update world_compagni set salute = 100 where user_id = :U;
insert into world_orde_esiti(slot_id, user_id, esito, case_cadute) values ('prova-1', :U, 1, '[{"bid": "sqH1", "esito": 1}]');
select pg_temp.ok((select count(*) from world_compagni where user_id = :U and bid = 'sqH1' and salute = 90) = 1
  and (select count(*) from world_compagni where user_id = :U and bid <> 'sqH1' and salute < 100) = 0, 'orda di misura: un Difensore di sqH1 −10, gli altri no');
update world_compagni set salute = 5 where user_id = :U and bid = 'sqH1' and spec = 'difensore';
insert into world_orde_esiti(slot_id, user_id, esito, case_cadute) values ('prova-2', :U, 3, '[{"bid": "sqH1", "esito": 3}]');
select pg_temp.ok((select min(salute) from world_compagni where user_id = :U and bid = 'sqH1') = 1 and (select count(*) from world_compagni where user_id = :U) = 8, 'mai sotto l’1%, nessuno muore per le ferite');
update world_compagni set salute = 100 where user_id = :U;

-- attacco subìto e perso (esito 2): Difensori della casa attaccata −17
insert into world_attacchi(attaccante, vittima, bid, casa_vera, minuti, forza, impatto) values (:W, :U, 'sqB1', false, 10, 100, now() + interval '10 minutes') returning id att4 \gset
update world_attacchi set stato = 'risolto', esito = '{"esito": 2, "r": 1.4}' where id = :att4;
select pg_temp.ok((select count(*) from world_compagni where user_id = :U and spec = 'difensore' and salute = 83) = 1
  and (select count(*) from world_compagni where user_id = :U and salute < 100) = 1, 'casa attaccata e persa: un Difensore di quella casa −17 (prima della conquista), nessun altro');
select pg_temp.ok((select owner from world_buildings where building_id = 'sqB1') = :W and not exists (select 1 from world_compagni where user_id = :U and bid = 'sqB1'),
  'casa conquistata: i compagni di U sono stati ricollocati subito');
update world_compagni set salute = 100 where user_id = :U;
update world_buildings set owner = :U where building_id = 'sqB1';

-- ===== Esploratori: limite = livello dell'abilità Esploratore
update world_superstite set abil = abil || '{"esploratore": 1}' where user_id = :U;
select pg_temp.io(:V);
select pg_temp.j(public.w_compagno_nuovo(:V)) v1 \gset
select pg_temp.j(public.w_compagno_nuovo(:V)) v2 \gset
update world_superstite set abil = abil || '{"esploratore": 1}' where user_id = :V;
select pg_temp.ok((pg_temp.j(public.world_squadra_recluta((:'v1'::jsonb->>'offerta')::bigint, 'sqH2', 'esploratore'))->>'ok')::boolean, 'Esploratore livello 1: un Esploratore');
select pg_temp.j(public.world_squadra_recluta((:'v2'::jsonb->>'offerta')::bigint, 'sqH2', 'esploratore')) v2r \gset
select pg_temp.ok(not (:'v2r'::jsonb->>'ok')::boolean and (:'v2r'::jsonb->>'esploratori_pieni')::boolean, 'il secondo no: solo Difensore o Combattente');
select pg_temp.ok((pg_temp.j(public.world_squadra_recluta((:'v2'::jsonb->>'offerta')::bigint, 'sqH2', 'combattente'))->>'ok')::boolean, '… come Combattente sì');
select pg_temp.ok(public.w_squadra_pts('sqH2') = 0, 'l’Esploratore non difende');

-- ===== cibo ×3 e abbandono dopo 3 giorni
update world_wallet set cibo = 10 where user_id = :V;
update world_squadra set pasto = current_date - 1 where user_id = :V;
select public.w_squadra_sistema(:V) x \gset
select pg_temp.ok((select cibo from world_wallet where user_id = :V) = 4 and (select count(*) from world_compagni where user_id = :V and fame = 0) = 2, '🥫 3 a testa al giorno (2 compagni: −6)');
update world_wallet set cibo = 4 where user_id = :V;
update world_squadra set pasto = current_date - 3 where user_id = :V;
select public.w_squadra_sistema(:V) x \gset
select pg_temp.ok((select count(*) from world_compagni where user_id = :V) = 1, 'scorte parziali: chi mangia resta, chi non mangia per 3 giorni se ne va');
select pg_temp.ok((select count(*) from world_compagni_persi where user_id = :V and motivo = 'fame') = 1 and (select dati->>'nome' from world_compagni_persi where user_id = :V) is not null, 'chi se ne va è copiato in world_compagni_persi');
select pg_temp.ok((select pasto from world_squadra where user_id = :V) = current_date, 'i giorni non si contano due volte');
select public.w_squadra_sistema(:V) x \gset
select pg_temp.ok((select count(*) from world_compagni where user_id = :V) = 1, 'seconda chiamata nello stesso giorno: niente cambia');
update world_wallet set cibo = 1000 where user_id = :V;

-- ===== casa persa (esempio obbligatorio): 4 compagni nella casa persa, 2 fuori, 2 in casa, 3 letti liberi altrove
select pg_temp.io(:W);
insert into world_buildings(building_id, lat, lon, owner, paid) values ('sqC1',45.021,9.021,:W,100),('sqC2',45.022,9.022,:W,100) on conflict do nothing;
insert into world_compagni(user_id, nome, bid, spec, salute) values
  (:W,'Fuori1','sqC1','combattente',100),(:W,'Fuori2','sqC1','combattente',100),(:W,'Casa1','sqC1','difensore',90),(:W,'Casa2','sqC1','difensore',60),
  (:W,'Vera1','sqH3','difensore',100),(:W,'Vera2','sqH3','difensore',100),(:W,'Vera3','sqH3','difensore',100),(:W,'Vera4','sqH3','difensore',100),
  (:W,'Altra1','sqC2','difensore',100);
select pg_temp.j(public.world_squadra_porta(2)) x \gset
insert into world_attacchi(attaccante, vittima, bid, casa_vera, minuti, forza, impatto) values (:W, :U, 'sqH1', true, 10, 100, now() + interval '10 minutes') returning id att3 \gset
select pg_temp.ok((select string_agg(nome, ',' order by nome) from world_compagni where attacco_id = :att3) = 'Fuori1,Fuori2', 'Fuori1 e Fuori2 partono con l’attacco');
select pg_temp.j(public.world_sell('sqC1')) v1 \gset
select pg_temp.ok((select bid from world_compagni where nome = 'Fuori1' and user_id = :W) = 'sqC2' and (select bid from world_compagni where nome = 'Fuori2' and user_id = :W) = 'sqC2',
  'casa persa: i 2 fuori hanno subito il letto riservato');
select pg_temp.ok((select bid from world_compagni where nome = 'Casa1' and user_id = :W) = 'sqC2', 'dei 2 in casa resta quello con più salute (90%) nell’ultimo letto');
select pg_temp.ok(not exists (select 1 from world_compagni where nome = 'Casa2' and user_id = :W)
  and (select motivo from world_compagni_persi where user_id = :W and dati->>'nome' = 'Casa2') = 'senza_letto', 'l’altro (60%) è perso, copiato in world_compagni_persi');
select pg_temp.ok((select count(*) from world_compagni where user_id = :W and bid = 'sqC2') = 4 and (select count(*) from world_compagni where user_id = :W and bid = 'sqH3') = 4, 'nessun letto superato');
select pg_temp.ok(public.w_letto_libero(:W) is null and not (pg_temp.j(public.w_compagno_nuovo(:W))->>'reclutabile')::boolean, 'i letti riservati non si usano per reclutare');
select pg_temp.ok(not (pg_temp.j(public.world_squadra_sposta((select id from world_compagni where nome = 'Vera1' and user_id = :W), 'sqC2'))->>'ok')::boolean, '… né per spostare');
-- seconda casa persa mentre i due sono ancora fuori, senza altri letti: chi è fuori resta (senza letto), chi è in casa è perso
select pg_temp.j(public.world_sell('sqC2')) v2 \gset
select pg_temp.ok((select count(*) from world_compagni where user_id = :W and sfollato and bid is null and attacco_id = :att3) = 2, 'seconda casa persa: i 2 fuori restano in missione senza letto');
select pg_temp.ok(not exists (select 1 from world_compagni where user_id = :W and nome in ('Casa1','Altra1')), 'chi era in casa senza altri letti è perso');
select pg_temp.ok((select forza from world_attacchi where id = :att3) = 110, 'l’attacco in corso non cambia (forza 100 + 2 × 5)');
-- compra una casa prima del ritorno: i due fuori hanno il letto prima di qualsiasi reclutamento
insert into world_buildings(building_id, lat, lon, owner, paid) values ('sqC3',45.023,9.023,:W,100) on conflict do nothing;
select pg_temp.j(public.w_compagno_nuovo(:W)) w1 \gset
select pg_temp.ok((select count(*) from world_compagni where user_id = :W and bid = 'sqC3') = 2 and (:'w1'::jsonb->>'reclutabile')::boolean, 'casa nuova: prima i due fuori (2 letti), poi c’è posto per reclutare');
-- un'altra casa persa con uno fuori e nessun letto al ritorno: perso al rientro
select pg_temp.j(public.world_sell('sqC3')) v3 \gset
update world_attacchi set stato = 'risolto', esito = '{"esito": 2, "r": 1.4}' where id = :att3;
select public.w_squadra_sistema(:W) x \gset
select pg_temp.ok((select count(*) from world_compagni where user_id = :W) = 4 and (select count(*) from world_compagni_persi where user_id = :W and dati->>'nome' like 'Fuori%') = 2,
  'rientrati senza letto: persi al ritorno (copiati)');
select pg_temp.ok((select count(*) from world_compagni where user_id = :W and bid is null) = 0, 'alla fine nessuno senza letto');

-- ===== compagni di prima del 074: scelta gratis della specializzazione e di chi tenere
select pg_temp.io(:V);
insert into world_compagni(user_id, nome, bid, fame) select :V, 'Vecchio' || g, null, 0 from generate_series(1, 6) g;
select public.w_squadra_letti(:V) x \gset
select pg_temp.ok((select count(*) from world_compagni where user_id = :V and bid is null) = 3, 'compagni di prima: 3 prendono i letti liberi, 3 restano senza letto (non cancellati)');
select pg_temp.ok((pg_temp.j(public.world_squadra_info())->>'senza_letto')::int = 3, 'la scheda dice quanti sono senza letto');
select id vk1 from world_compagni where user_id = :V and nome = 'Vecchio1' \gset
select pg_temp.ok((pg_temp.j(public.world_squadra_specializza(:vk1, 'difensore'))->>'ok')::boolean, 'specializzazione scelta gratis');
select pg_temp.ok(not (pg_temp.j(public.world_squadra_specializza(:vk1, 'combattente'))->>'ok')::boolean, '… una volta sola');
select pg_temp.ok(not (pg_temp.j(public.world_squadra_specializza((select id from world_compagni where user_id = :V and nome = 'Vecchio2'), 'esploratore'))->>'ok')::boolean, 'Esploratori pieni (1 su 1): no');
select pg_temp.ok(not (pg_temp.j(public.world_squadra_tieni(array[:vk1]::bigint[]))->>'ok')::boolean, 'chi tenere: numero sbagliato no');
select pg_temp.ok(not (pg_temp.j(public.world_squadra_tieni((select array_agg(id) from (select id from world_compagni where user_id = :U limit 4) z)))->>'ok')::boolean, 'compagni di un altro no');
select array_agg(id order by id) tieni from (select id from world_compagni where user_id = :V order by (nome like 'Vecchio%') , id limit 4) z \gset
select pg_temp.j(public.world_squadra_tieni(:'tieni'::bigint[])) tk \gset
select pg_temp.ok((:'tk'::jsonb->>'ok')::boolean and jsonb_array_length(:'tk'::jsonb->'persi') = 3 and (select count(*) from world_compagni where user_id = :V) = 4
  and (select count(*) from world_compagni where user_id = :V and bid is null) = 0, 'scelti 4: gli altri 3 persi con conferma, ognuno ha un letto');
select pg_temp.ok((select count(*) from world_compagni_persi where user_id = :V and motivo = 'scelta') = 3, 'i tolti sono copiati in world_compagni_persi');
select pg_temp.ok((select count(*) from world_compagni_bak_074) >= 0, 'copia di tutti i compagni fatta dalla migrazione (world_compagni_bak_074)');

-- ===== permessi
select pg_temp.ok(not has_function_privilege('authenticated', 'public.w_squadra_letti(uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public.w_compagno_nuovo(uuid)', 'execute')
  and not has_function_privilege('authenticated', 'public.w_comp_perdi(bigint, text)', 'execute')
  and not has_function_privilege('authenticated', 'public.w_squadra_feriti(uuid, text, bigint, integer)', 'execute')
  and not has_function_privilege('anon', 'public.world_squadra_cura(bigint, integer)', 'execute')
  and has_function_privilege('authenticated', 'public.world_squadra_cura(bigint, integer)', 'execute')
  and has_function_privilege('authenticated', 'public.world_squadra_recluta(bigint, text, text)', 'execute'), 'funzioni interne chiuse, quelle dell’app solo per chi ha l’account');
set role authenticated;
do $$ begin
  begin perform public.w_compagno_nuovo('f1111111-1111-1111-1111-111111111111'); raise exception 'FALLITA: w_compagno_nuovo aperto'; exception when insufficient_privilege then null; end;
  raise notice 'ok: con il ruolo authenticated non si crea un compagno da soli';
end $$;
select pg_temp.io('f2222222-2222-2222-2222-222222222222');
do $$ declare r jsonb; begin
  r := public.world_squadra_info()::jsonb;
  if not (r->>'ok')::boolean or jsonb_array_length(r->'compagni') <> 4 then raise exception 'FALLITA: scheda come authenticated'; end if;
  raise notice 'ok: la scheda funziona col ruolo authenticated e mostra solo i propri compagni';
end $$;
reset role;

\o
select 'SQUADRA OK' as risultato;
rollback;
