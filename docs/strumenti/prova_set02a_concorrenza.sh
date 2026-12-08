#!/bin/bash
# SET-02a: un solo punto abilità libero e 4 richieste insieme su abilità diverse → un solo sviluppo parte.
# Uso: bash docs/strumenti/prova_set02a_concorrenza.sh <cartella di db_locale.sh> → "CONCORRENZA PUNTI OK".
set -e
H=${1:?cartella del database di prova}; P="psql -h $H -p 5499 -U postgres -d zsh -At -v ON_ERROR_STOP=1"
U=c0c0c0c0-0000-0000-0000-00000000e001
pulisci(){ $P -q -c "delete from world_feed where actor='$U' or target='$U'; delete from world_sup_lavori where user_id='$U'; delete from world_superstite where user_id='$U'; delete from world_wallet where user_id='$U'; delete from auth.users where id='$U';" >/dev/null 2>&1 || true; }
pulisci; trap pulisci EXIT
$P -q -c "insert into auth.users(id) values ('$U'); select public.w_wallet('$U'), public.w_sup('$U'); update world_wallet set legno = 1000 where user_id = '$U'; update world_superstite set xp = 50, abil = '{}' where user_id = '$U';" >/dev/null
T=$(mktemp -d)
for k in esploratore resistenza cercatore mercante; do $P -c "select set_config('request.jwt.claim.sub','$U',false) is null; select public.world_sup_abilita('$k')->>'ok'" > $T/$k & done
wait
OK=$(cat $T/* | grep -c '^true$' || true); N=$($P -c "select count(*) from world_sup_lavori where user_id='$U' and tipo='abil'"); L=$($P -c "select legno from world_wallet where user_id='$U'")
rm -rf $T
echo "riusciti: $OK · sviluppi registrati: $N · legno rimasto: $L"
[ "$OK" = "1" ] && [ "$N" = "1" ] && [ "$L" = "990" ] || { echo "FALLITA: con un punto solo deve partire un solo sviluppo"; exit 1; }
echo CONCORRENZA PUNTI OK
