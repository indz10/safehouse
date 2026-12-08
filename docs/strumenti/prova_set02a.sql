-- Prova SET-02a (migrazione 073) sul Postgres di prova: abilità fino a 20, tempi e costi, grado fino a 101, punti,
-- benefici limitati al grado 50, tabelle delle abilità, formule vecchie invariate, permessi.
-- Lancio: psql -h <cartella di db_locale.sh> -p 5499 -U postgres -d zsh -f docs/strumenti/prova_set02a.sql → "PROGRESSIONE OK".
-- Tutto in una transazione annullata alla fine: non lascia dati.
\set ON_ERROR_STOP 1
\set QUIET 1
begin;
create or replace function pg_temp.ok(c boolean, t text) returns void language plpgsql as $$ begin if not coalesce(c,false) then raise exception 'FALLITA: %', t; end if; raise notice 'ok: %', t; end $$;
create or replace function pg_temp.io(u text) returns void language plpgsql as $$ begin perform set_config('request.jwt.claim.sub', u, false); end $$;
\set U '''e1111111-1111-1111-1111-111111111111'''
\set V '''e2222222-2222-2222-2222-222222222222'''
insert into auth.users(id) values (:U), (:V) on conflict do nothing;
select pg_temp.io(:U);
do $$ begin perform public.w_wallet('e1111111-1111-1111-1111-111111111111'), public.w_sup('e1111111-1111-1111-1111-111111111111'),
  public.w_wallet('e2222222-2222-2222-2222-222222222222'), public.w_sup('e2222222-2222-2222-2222-222222222222'); end $$;
update world_wallet set legno = 100000 where user_id in (:U, :V);
-- ===== grado e punti
select pg_temp.ok(array[public.w_grado_pieno(0), public.w_grado_pieno(50), public.w_grado_pieno(800), public.w_grado_pieno(4050), public.w_grado_pieno(18050),
  public.w_grado_pieno(120050), public.w_grado_pieno(396050), public.w_grado_pieno(499999), public.w_grado_pieno(500000), public.w_grado_pieno(99999999)]
  = array[1, 2, 5, 10, 20, 50, 90, 100, 101, 101], 'grado vero: 1, 2, 5, 10, 20, 50, 90, 100, 101 e mai oltre 101');
select pg_temp.ok(public.w_grado(500000) = 50 and public.w_grado(120050) = 50 and public.w_grado(119999) = 49, 'grado dei benefici fermo a 50');
update world_superstite set xp = 500000 where user_id = :U;
select pg_temp.ok(public.w_punti_liberi(:U) = 100, '100 punti al grado 101');
select public.world_sup_info()::jsonb si \gset
select pg_temp.ok((:'si'::jsonb->>'grado')::int = 101 and (:'si'::jsonb->>'grado_benefici')::int = 50 and (:'si'::jsonb->>'punti')::int = 100
  and :'si'::jsonb->'xp_a' = 'null'::jsonb and (:'si'::jsonb->'prog'->>'abil_max')::int = 20, 'scheda: grado 101, benefici 50, 100 punti, tabelle per l’app');
-- benefici automatici del grado fermi a 50
select pg_temp.ok(public.w_sup_stats(:U) = (select public.w_sup_stats(:U) from (select 1) x) and (public.w_sup_stats(:U)->>'grado')::int = 50, 'statistiche col grado 50');
select pg_temp.ok(public.w_sup_raggio(500000, '{}') = 30 and public.w_sup_raggio(120050, '{}') = 30, 'raggio: il grado oltre 50 non aggiunge niente');
-- più gradi con una ricompensa sola: punti giusti, gemme solo fino al grado 50
select pg_temp.io(:V);
select public.w_xp(:V, 200000) x \gset
select pg_temp.ok(public.w_grado_pieno(200000) = 64 and public.w_punti_liberi(:V) = 63, 'una ricompensa grande: dal grado 1 al 64, 63 punti');
select pg_temp.ok((select count(*) from world_gemme_mov where user_id = :V and chiave like 'liv:%') = 49, 'gemme a ogni grado solo fino al 50 (49 gradi)');
select public.w_xp(:V, 100) x \gset
select pg_temp.ok((select count(*) from world_gemme_mov where user_id = :V and chiave like 'liv:%') = 49, 'nessun doppione delle gemme');
-- ===== sviluppo delle abilità: tempi, costi, massimo 20, due insieme, punto definitivo
select pg_temp.io(:U);
select public.world_sup_abilita('esploratore')::jsonb a1 \gset
select pg_temp.ok((:'a1'::jsonb->>'ok')::boolean, 'esploratore: sviluppo avviato');
select pg_temp.ok((select extract(epoch from fine - now())::int = 90 and (costo->>'legno')::int = 10 and grado = 1 from world_sup_lavori where user_id = :U and chiave = 'esploratore'), 'livello 1: 90 secondi e 🪵 10');
select pg_temp.ok((select legno from world_wallet where user_id = :U) = 99990, 'legno scalato 10');
select pg_temp.ok(public.w_punti_liberi(:U) = 99, 'il punto in corso è già usato');
select pg_temp.ok(not (public.world_sup_abilita('esploratore')::jsonb->>'ok')::boolean, 'la stessa abilità due volte insieme no');
select public.world_sup_abilita('mercante')::jsonb x \gset
select pg_temp.ok(not (public.world_sup_abilita('cercatore')::jsonb->>'ok')::boolean, 'massimo 2 sviluppi insieme');
select pg_temp.ok((select count(*) from world_sup_lavori where user_id = :U and stato = 'lavori') = 2, '… restano 2');
-- livello 20: tempo e costo dell'ultimo gradino, poi basta
update world_sup_lavori set fine = now() - interval '1 second' where user_id = :U;
select public.w_sup_lavori_tick() x \gset
update world_superstite set abil = abil || '{"combattente": 19}' where user_id = :U;
select public.world_sup_abilita('combattente')::jsonb a20 \gset
select pg_temp.ok((select extract(epoch from fine - now())::int = 1036800 and (costo->>'legno')::int = 800 and grado = 20 from world_sup_lavori where user_id = :U and chiave = 'combattente' and stato = 'lavori'), 'livello 20: 288 ore e 🪵 800');
update world_sup_lavori set fine = now() - interval '1 second' where user_id = :U and stato = 'lavori';
select public.w_sup_lavori_tick() x \gset
select pg_temp.ok((select (abil->>'combattente')::int from world_superstite where user_id = :U) = 20, 'Combattente al livello 20');
select pg_temp.ok(not (public.world_sup_abilita('combattente')::jsonb->>'ok')::boolean and public.world_sup_abilita('combattente')::jsonb->>'msg' like '%(20)%', 'oltre 20 no');
-- tutte le cinque arrivano a 20 (tabella completa) e i punti tornano a zero
update world_superstite set abil = '{"esploratore": 20, "resistenza": 20, "combattente": 20, "cercatore": 20, "mercante": 20}' where user_id = :U;
select pg_temp.ok(public.w_punti_liberi(:U) = 0, 'tutte e cinque al 20: 100 punti usati');
select pg_temp.ok(not (public.world_sup_abilita('resistenza')::jsonb->>'ok')::boolean, 'senza punti niente sviluppo');
select pg_temp.ok(jsonb_array_length(public.w_prog_cfg()->'abil_secs') = 20 and jsonb_array_length(public.w_prog_cfg()->'abil_legno') = 20
  and (select bool_and(jsonb_array_length(public.w_prog_cfg()->k) = 21) from unnest(array['esp_bottino','esp_km','esp_reclut','res_energia','res_ric_min','comb_pct','cerc_pct','merc_comm']) k),
  'tabelle complete: 20 gradini e livelli 0–20');
-- niente punti senza grado
update world_superstite set xp = 0, abil = '{}' where user_id = :U;
select pg_temp.ok(not (public.world_sup_abilita('cercatore')::jsonb->>'ok')::boolean, 'grado 1: nessun punto');
-- ===== benefici delle abilità (livelli 0, 5, 10, 15, 20)
select pg_temp.ok(array(select public.w_en_max(jsonb_build_object('resistenza', l)) from unnest(array[0,5,10,15,20]) l) = array[10,15,16,18,20], 'Resistenza: energia 10, 15, 16, 18, 20');
select pg_temp.ok(array(select public.w_en_ric(jsonb_build_object('resistenza', l)) from unnest(array[0,5,10,15,20]) l) = array[120,70,60,50,40], 'Resistenza: ricarica 120, 70, 60, 50, 40 minuti');
select pg_temp.ok((select bool_and(public.w_en_ric(jsonb_build_object('resistenza', l)) > 0 and public.w_en_max(jsonb_build_object('resistenza', l)) <= 20
  and public.w_en_max(jsonb_build_object('resistenza', l)) >= public.w_en_max(jsonb_build_object('resistenza', greatest(0, l - 1)))) from generate_series(0, 25) l), 'energia sempre crescente, mai oltre 20, ricarica mai a zero');
select pg_temp.ok(array(select public.w_sup_raggio(500000, jsonb_build_object('esploratore', l)) from unnest(array[0,5,10,20]) l) = array[30,35,40,50]::numeric[], 'Esploratore: tetto del raggio 30 km + livello');
select pg_temp.ok(public.w_sup_raggio(0, '{"esploratore": 5}') = 8, 'raggio a grado 1 con Esploratore 5: 3 + 5');
select pg_temp.ok(array(select (public.w_sped_calc(2, jsonb_build_object('esploratore', l), '{}', false)->>'bottino')::int from unnest(array[0,5,10,15,20]) l) = array[22,33,35,37,40],
  'bottino di una spedizione da 2 km: +0, +50, +60, +70, +80%');
select pg_temp.ok((public.w_sped_calc(10, '{"esploratore": 20}', '{}', false)->>'bottino')::int = 45, 'bonus dopo il tetto del trasporto (25 → 45)');
select pg_temp.ok(array(select (public.w_sped_calc(1, jsonb_build_object('cercatore', l), '{}', false)->>'tesoro')::int from unnest(array[0,5,10,15,20]) l) = array[5,20,25,30,35], 'Cercatore: tesori 5, 20, 25, 30, 35%');
select pg_temp.ok((public.w_sped_calc(1, '{"cercatore": 20}', '{"torcia": 3}', false)->>'tesoro')::int = 41, 'Cercatore + Torcia 3: 41%');
-- Combattente: bonus negli attacchi dalla tabella, rischio delle spedizioni fermo al 9
select pg_temp.ok((public.w_sped_calc(5, '{"combattente": 20}', '{}', false)->>'rischio') = (public.w_sped_calc(5, '{"combattente": 9}', '{}', false)->>'rischio'), 'rischio delle spedizioni: Combattente conta fino a 9 come prima');
update world_superstite set abil = '{"combattente": 20}' where user_id = :U;
select pg_temp.ok(public.w_comb_bonus(:U) = 0.56, 'Combattente 20: +56%');
update world_superstite set abil = '{"combattente": 9}' where user_id = :U;
select pg_temp.ok(public.w_comb_bonus(:U) = 0.45, 'Combattente 9: +45% come prima');
-- Mercante: mai peggio di prima
select pg_temp.ok(array(select public.w_prog_tab('merc_comm', l)::int from unnest(array[0,1,5,10,15,20]) l) = array[30,26,10,8,7,5], 'Mercante: 30, 26, 10, 8, 7, 5%');
update world_superstite set abil = '{"mercante": 5}' where user_id = :U;
select pg_temp.ok(public.w_cambio_comm(:U) = 10, 'Mercante 5: 10% come prima (non peggiora)');
update world_superstite set abil = '{"mercante": 20}' where user_id = :U;
select pg_temp.ok(public.w_cambio_comm(:U) = 5 and (public.world_cambio_info()::jsonb->>'comm')::int = 5, 'Mercante 20: 5% anche nel cambio della Bottega');
-- formule vecchie: oltre 5 (9) non cambiano niente
select pg_temp.ok(public.w_ab('{"cercatore": 20}', 'cercatore') = 5 and public.w_ab('{"combattente": 20}', 'combattente') = 9, 'formule vecchie (eventi, boss, caccia, Mercato): livello contato fino a 5 / 9');
-- energia: la conversione col cibo arriva fino al nuovo massimo
update world_superstite set abil = '{"resistenza": 20}', energia = 0, energia_at = now() where user_id = :U;
update world_wallet set cibo = 1000 where user_id = :U;
select pg_temp.ok((public.world_energia_compra(50)::jsonb->>'n')::int = 20, 'Bottega: cibo → energia fino a 20 con Resistenza 20');
-- ===== permessi
select pg_temp.ok(bool_and(not has_function_privilege('authenticated', f, 'execute') and not has_function_privilege('anon', f, 'execute')), 'funzioni interne chiuse ai giocatori')
  from unnest(array['public.w_prog_cfg()','public.w_prog_tab(text, integer)','public.w_ab_liv(jsonb, text)','public.w_grado_pieno(integer)','public.w_punti_liberi(uuid)',
    'public.w_sup_lavoro_secs(uuid, text, text, integer, integer, jsonb)']::regprocedure[]) f;
update world_superstite set xp = 800, abil = '{}' where user_id = :U;
set role authenticated;
select public.world_sup_abilita('cercatore')::jsonb ra \gset
select public.world_sup_info()::jsonb ri \gset
reset role;
select pg_temp.ok((:'ra'::jsonb->>'ok')::boolean and (:'ri'::jsonb->>'punti')::int = 3, 'da giocatore vero: sviluppo e scheda funzionano (grado 5: 4 punti, 1 in corso)');
\echo PROGRESSIONE OK
rollback;
