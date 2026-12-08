#!/bin/bash
# SET-02b: richieste contemporanee sulla squadra.
#  1) un letto libero e 4 reclutamenti insieme → ne entra uno solo;
#  2) Esploratore livello 1 e 3 specializzazioni "esploratore" insieme → un solo Esploratore;
#  3) 5 cure insieme sullo stesso compagno al 75% → una sola cura, 🥫 25 una volta;
#  4) trasferimento e reclutamento insieme verso l'ultimo letto → mai più di 4 letti.
# Uso: bash docs/strumenti/prova_set02b_concorrenza.sh <cartella di db_locale.sh> → "CONCORRENZA SQUADRA OK".
set -e
H=${1:?cartella del database di prova}; P="psql -h $H -p 5499 -U postgres -d zsh -At -v ON_ERROR_STOP=1"
U=c0c0c0c0-0000-0000-0000-00000000e0b1
pulisci(){ $P -q -c "delete from world_compagni_persi where user_id='$U'; delete from world_compagni where user_id='$U'; delete from world_reclute where user_id='$U'; delete from world_squadra where user_id='$U';
  delete from world_buildings where owner='$U'; delete from world_homes where user_id='$U'; delete from world_feed where actor='$U' or target='$U';
  delete from world_superstite where user_id='$U'; delete from world_wallet where user_id='$U'; delete from auth.users where id='$U';" >/dev/null 2>&1 || true; }
pulisci; trap pulisci EXIT
io="select set_config('request.jwt.claim.sub','$U',false) is null;"
$P -q -c "insert into auth.users(id) values ('$U'); select public.w_wallet('$U'), public.w_sup('$U'); update world_wallet set cibo = 1000 where user_id = '$U';
  insert into world_homes(user_id, building_id, lat, lon, status) values ('$U','ccH1',43.0,7.0,'home');
  insert into world_compagni(user_id, nome, bid, spec) values ('$U','A','ccH1','difensore'),('$U','B','ccH1','difensore'),('$U','C','ccH1','difensore');" >/dev/null
T=$(mktemp -d); FALLITO=0
# 1) quattro offerte, un letto
O=$($P -c "select string_agg((public.w_compagno_nuovo('$U')->>'offerta'), ' ') from generate_series(1,1); " ); 
O="$O $($P -q -c "insert into world_reclute(user_id, nome, scade_at) select '$U', 'R'||g, now() + interval '1 hour' from generate_series(1,3) g returning id" | tr '\n' ' ')"
for o in $O; do $P -c "$io select public.world_squadra_recluta($o, 'ccH1', 'combattente')->>'ok'" > $T/r$o & done; wait
N=$($P -c "select count(*) from world_compagni where user_id='$U' and bid='ccH1'"); OK=$(cat $T/r* | grep -c '^true$' || true)
echo "1) reclutamenti riusciti: $OK · letti occupati: $N/4"; [ "$OK" = "1" ] && [ "$N" = "4" ] || { echo "FALLITA 1"; FALLITO=1; }
# 2) tre specializzazioni Esploratore con il livello 1
$P -q -c "update world_superstite set abil = '{\"esploratore\": 1}' where user_id = '$U';
  insert into world_buildings(building_id, lat, lon, owner, paid) values ('ccB1',43.001,7.001,'$U',100);
  insert into world_compagni(user_id, nome, bid) values ('$U','X1','ccB1'),('$U','X2','ccB1'),('$U','X3','ccB1');" >/dev/null
for id in $($P -c "select id from world_compagni where user_id='$U' and spec is null"); do $P -c "$io select public.world_squadra_specializza($id, 'esploratore')->>'ok'" > $T/e$id & done; wait
E=$($P -c "select count(*) from world_compagni where user_id='$U' and spec='esploratore'")
echo "2) Esploratori: $E (massimo 1)"; [ "$E" = "1" ] || { echo "FALLITA 2"; FALLITO=1; }
# 3) cinque cure insieme
C=$($P -q -c "update world_compagni set salute = 75 where user_id='$U' and nome='A' returning id")
for i in 1 2 3 4 5; do $P -c "$io select public.world_squadra_cura($C)->>'ok'" > $T/c$i & done; wait
S=$($P -c "select salute::int from world_compagni where id=$C"); CB=$($P -c "select cibo from world_wallet where user_id='$U'"); OK=$(cat $T/c* | grep -c '^true$' || true)
echo "3) cure riuscite: $OK · salute: $S · cibo: $CB"; [ "$OK" = "1" ] && [ "$S" = "100" ] && [ "$CB" = "975" ] || { echo "FALLITA 3"; FALLITO=1; }
# 4) ccB1 ha 3 posti occupati e 1 libero: un trasferimento da ccH1 e due reclutamenti insieme
O2=$($P -q -c "insert into world_reclute(user_id, nome, scade_at) select '$U', 'S'||g, now() + interval '1 hour' from generate_series(1,2) g returning id" | tr '\n' ' ')
M=$($P -c "select id from world_compagni where user_id='$U' and nome='B'")
$P -c "$io select public.world_squadra_sposta($M, 'ccB1')->>'ok'" > $T/m1 &
for o in $O2; do $P -c "$io select public.world_squadra_recluta($o, 'ccB1', 'difensore')->>'ok'" > $T/s$o & done; wait
N2=$($P -c "select count(*) from world_compagni where user_id='$U' and bid='ccB1'")
echo "4) letti occupati in ccB1: $N2/4"; [ "$N2" = "4" ] || { echo "FALLITA 4"; FALLITO=1; }
rm -rf $T
[ "$FALLITO" = "0" ] && echo CONCORRENZA SQUADRA OK || exit 1
