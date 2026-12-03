#!/bin/bash
# SET-01: richieste contemporanee sul Postgres di prova (mai quello vero).
# Uso: bash docs/strumenti/prova_set01_concorrenza.sh <cartella di db_locale.sh> → "CONCORRENZA OK".
# Scrive dati di prova veri (servono più connessioni) e li cancella alla fine.
set -e
H=${1:?cartella del database di prova}; P="psql -h $H -p 5499 -U postgres -d zsh -At -v ON_ERROR_STOP=1"
U=c0c0c0c0-0000-0000-0000-00000000c001; V=c0c0c0c0-0000-0000-0000-00000000c002
pulisci(){ $P -q -c "delete from world_spedizioni where user_id in ('$U','$V'); delete from world_infestazioni where posto='b:kConc1' or posto like 'b:kConcL%'; delete from world_liberate where user_id in ('$U','$V'); delete from world_inf_punti where user_id in ('$U','$V'); delete from world_scontri where user_id in ('$U','$V'); delete from world_zombie_presi where user_id in ('$U','$V'); delete from world_assalti where user_id in ('$U','$V'); delete from world_gemme_mov where user_id in ('$U','$V'); delete from world_log where user_id in ('$U','$V'); delete from world_pista where user_id in ('$U','$V'); delete from world_superstite where user_id in ('$U','$V'); delete from world_wallet where user_id in ('$U','$V'); delete from world_homes where user_id in ('$U','$V'); delete from auth.users where id in ('$U','$V');" >/dev/null 2>&1 || true; }
pulisci; trap pulisci EXIT
$P -q <<SQL >/dev/null
insert into auth.users(id) values ('$U');
insert into world_homes(user_id, building_id, lat, lon, status) values ('$U','hConc',47.0,11.0,'home');
select public.w_wallet('$U'), public.w_sup('$U');
update world_wallet set cibo = 50 where user_id = '$U';
update world_superstite set energia = 0, energia_at = now() where user_id = '$U';
insert into world_spedizioni(user_id, kind, lat, lon, km, start_at, end_at, rischio, energia, stato, calc)
  values ('$U','cibo',47,11,1, now() - interval '1 hour', now() - interval '1 minute', 0, 1, 'via', '{"bottino":10,"xp":5,"tesoro":0}');
insert into world_infestazioni(posto, ciclo, liberata_at, liberata_da, provviste) values ('b:kConc1', 0, now(), '$U', '{"cibo":5,"legno":5,"carb":1}');
SQL
SP=$($P -c "select id from world_spedizioni where user_id='$U'")
chi="select set_config('request.jwt.claim.sub','$U',false);"
T=$(mktemp -d)
for i in 1 2 3 4; do $P -c "$chi select public.world_energia_compra(5)->>'n'" > $T/e$i & done
wait
R=$($P -c "select energia || ' ' || (select cibo from world_wallet where user_id='$U') from world_superstite where user_id='$U'")
for i in 1 2 3; do $P -c "$chi select public.world_sped_raccogli($SP)->>'ok'" > $T/s$i & done
for i in 1 2 3; do $P -c "$chi select public.world_casa_provviste('b:kConc1')->>'ok'" > $T/p$i & done
wait
EN=$(cat $T/e* | grep -v -- '-' | grep -E '^[0-9]+$' | awk '{s+=$1} END{print s+0}')
SOK=$(cat $T/s* | grep -c '^true$' || true); POK=$(cat $T/p* | grep -c '^true$' || true)
# due superstiti battono il guardiano della stessa casa nello stesso istante: la libera uno solo
$P -q <<SQL >/dev/null
insert into auth.users(id) values ('$V');
insert into world_homes(user_id, building_id, lat, lon, status) values ('$V','hConc2',47.001,11.001,'home');
select public.w_wallet('$V'), public.w_sup('$V');
update world_superstite set energia = 10, energia_at = now() where user_id in ('$U','$V');
SQL
G=$($P -c "select min(i) from generate_series(1,400) i where public.w_sorpresa('b:kConcL'||i,0)->>'sorpresa'='guardiano'")
for u in $U $V; do
  $P -q -c "select set_config('request.jwt.claim.sub','$u',false); select public.world_casa_entra('kConcL$G', 47.2, 11.2); select public.world_scontro_inizia((public.world_guardiano('b:kConcL$G','facile',0,0)->>'id')::bigint);" >/dev/null
done
$P -q -c "update world_scontri set inizio = now() - interval '300 seconds' where user_id in ('$U','$V') and zid = 'g:b:kConcL$G'" >/dev/null
for u in $U $V; do id=$($P -c "select id from world_scontri where user_id='$u' and zid='g:b:kConcL$G'"); $P -c "select set_config('request.jwt.claim.sub','$u',false) is null; select public.world_scontro_fine($id,'vinto',999)->>'liberata'" > $T/l_$u & done
wait
LOK=$(cat $T/l_* | grep -c '^b:kConcL' || true); NLIB=$($P -c "select count(*) from world_infestazioni where posto='b:kConcL$G' and liberata_at is not null"); NLR=$($P -c "select count(*) from world_liberate where target='b:kConcL$G'")
echo "energia data in totale: $EN · energia e cibo dopo: $R · raccolte riuscite: $SOK · provviste prese: $POK"
[ "$EN" = "5" ] || { echo "FALLITA: 4 conversioni contemporanee da 5 con 50 cibo devono dare 5 energia in tutto"; exit 1; }
[ "$R" = "5 0" ] || { echo "FALLITA: dopo le conversioni energia e cibo devono essere 5 e 0"; exit 1; }
[ "$SOK" = "1" ] || { echo "FALLITA: la stessa spedizione raccolta $SOK volte"; exit 1; }
[ "$POK" = "1" ] || { echo "FALLITA: provviste prese $POK volte"; exit 1; }
echo "due vincitori insieme: liberata per $LOK · righe liberate $NLIB · registro $NLR"
rm -rf $T
[ "$LOK" = "1" ] && [ "$NLIB" = "1" ] && [ "$NLR" = "1" ] || { echo "FALLITA: due vincitori contemporanei devono liberare la casa una volta sola"; exit 1; }
echo CONCORRENZA OK
