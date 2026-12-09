#!/bin/bash
# SET-02c: richieste contemporanee sulle esplorazioni.
#  M) 5 partenze insieme con lo stesso Esploratore → ne parte una sola;
#  M bis) 5 partenze personali insieme → una sola;
#  J bis) 5 "Raccogli" insieme sulla stessa spedizione → premi una volta sola.
# Uso: bash docs/strumenti/prova_set02c_concorrenza.sh <cartella di db_locale.sh> → "CONCORRENZA ESPLORAZIONI OK".
set -e
H=${1:?cartella del database di prova}; P="psql -h $H -p 5499 -U postgres -d zsh -At -v ON_ERROR_STOP=1"
U=c0c0c0c0-0000-0000-0000-00000000e0c3
pulisci(){ $P -q -c "delete from world_zombie_presi where user_id='$U'; delete from world_spedizioni where user_id='$U'; delete from world_compagni where user_id='$U'; delete from world_reclute where user_id='$U';
  delete from world_squadra where user_id='$U'; delete from world_homes where user_id='$U'; delete from world_feed where actor='$U' or target='$U';
  delete from world_log where user_id='$U'; delete from world_superstite where user_id='$U'; delete from world_wallet where user_id='$U'; delete from auth.users where id='$U';" >/dev/null 2>&1 || true; }
pulisci; trap pulisci EXIT
io="select set_config('request.jwt.claim.sub','$U',false) is null;"
$P -q -c "insert into auth.users(id) values ('$U'); select public.w_wallet('$U'), public.w_sup('$U'); update world_wallet set cibo = 1000, carb = 1000 where user_id = '$U';
  update world_superstite set energia = 20, abil = '{\"resistenza\": 20, \"esploratore\": 1}' where user_id = '$U';
  insert into world_homes(user_id, building_id, lat, lon, status) values ('$U','ccE1',43.5,7.5,'home');
  insert into world_compagni(user_id, nome, bid, spec, salute) values ('$U','Corri','ccE1','esploratore',100);" >/dev/null
C=$($P -c "select id from world_compagni where user_id='$U'")
T=$(mktemp -d); FALLITO=0
for i in 1 2 3 4 5; do $P -c "$io select public.world_sped_parti_unita('legno','P$i',43.50$i,7.50$i,$C)->>'ok'" > $T/c$i 2>/dev/null & done; wait
N=$($P -c "select count(*) from world_spedizioni where user_id='$U' and compagno_id=$C and stato='via'"); OK=$(cat $T/c* | grep -c '^true$' || true)
echo "M) stesso Esploratore: partite $OK · in viaggio $N"; [ "$OK" = "1" ] && [ "$N" = "1" ] || { echo "FALLITA M"; FALLITO=1; }
for i in 1 2 3 4 5; do $P -c "$io select public.world_sped_parti('cibo','Q$i',43.49$i,7.49$i)->>'ok'" > $T/p$i 2>/dev/null & done; wait
N=$($P -c "select count(*) from world_spedizioni where user_id='$U' and unita='io' and stato='via'"); OK=$(cat $T/p* | grep -c '^true$' || true)
echo "M bis) personali: partite $OK · in viaggio $N"; [ "$OK" = "1" ] && [ "$N" = "1" ] || { echo "FALLITA M bis"; FALLITO=1; }
SP=$($P -q -c "update world_spedizioni set end_at = now() - interval '1 minute' where user_id='$U' and compagno_id=$C returning id")
L0=$($P -c "select legno from world_wallet where user_id='$U'"); X0=$($P -c "select xp from world_superstite where user_id='$U'")
for i in 1 2 3 4 5; do $P -c "$io select public.world_sped_raccogli($SP)->>'ok'" > $T/r$i 2>/dev/null & done; wait
OK=$(cat $T/r* | grep -c '^true$' || true); L1=$($P -c "select legno from world_wallet where user_id='$U'"); X1=$($P -c "select xp from world_superstite where user_id='$U'")
LOG=$($P -c "select count(*) from world_spedizioni where id=$SP and stato='raccolta'")
echo "J bis) Raccogli riusciti: $OK · legno $L0 → $L1 · XP $X0 → $X1"; [ "$OK" = "1" ] && [ "$LOG" = "1" ] && [ "$L1" -gt "$L0" ] || { echo "FALLITA J bis"; FALLITO=1; }
# 077) la stessa cassa mandata 5 volte insieme (superstite ed Esploratore, case diverse) → una sola spedizione
$P -q -c "delete from world_zombie_presi where user_id='$U'; update world_spedizioni set stato='raccolta' where user_id='$U'; update world_compagni set sped_id=null where user_id='$U';" >/dev/null
CS=$($P -c "$io select x->>'id' from (select json_array_elements(public.world_zombie_vicini(43.5 + g * 0.003, 7.5)->'L') x from generate_series(0,6) g) y where x->>'k'='cassa' limit 1" | tail -1)
for i in 1 2 3; do $P -c "$io select public.world_cassa_manda2('$CS', null, 'ccE1')->>'ok'" > $T/k$i 2>/dev/null & done
for i in 4 5; do $P -c "$io select public.world_cassa_manda2('$CS', $C, 'ccE1')->>'ok'" > $T/k$i 2>/dev/null & done; wait
OK=$(cat $T/k* | grep -c '^true$' || true); N=$($P -c "select count(*) from world_spedizioni where user_id='$U' and calc->>'cassa'='$CS'")
echo "cassa $CS: partite $OK · spedizioni $N"; [ "$OK" = "1" ] && [ "$N" = "1" ] || { echo "FALLITA cassa"; FALLITO=1; }
rm -rf $T
[ "$FALLITO" = "0" ] && echo CONCORRENZA ESPLORAZIONI OK || exit 1
