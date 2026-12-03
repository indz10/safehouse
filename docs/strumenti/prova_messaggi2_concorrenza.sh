#!/bin/bash
# Messaggi 2.0: lo stesso messaggio mandato 4 volte insieme (stessa chiave, come un tocco ripetuto con la rete lenta)
# deve finire in una riga sola. Uso: bash docs/strumenti/prova_messaggi2_concorrenza.sh <cartella di db_locale.sh> → "CONCORRENZA MESSAGGI OK".
set -e
H=${1:?cartella del database di prova}; P="psql -h $H -p 5499 -U postgres -d zsh -At -v ON_ERROR_STOP=1"
A=c0c0c0c0-0000-0000-0000-00000000d001; B=c0c0c0c0-0000-0000-0000-00000000d002
pulisci(){ $P -q -c "delete from world_feed where actor in ('$A','$B') or target in ('$A','$B'); delete from world_dm where from_u in ('$A','$B'); delete from profili_pubblici where user_id in ('$A','$B'); delete from auth.users where id in ('$A','$B');" >/dev/null 2>&1 || true; }
pulisci; trap pulisci EXIT
$P -q -c "insert into auth.users(id) values ('$A'),('$B'); insert into profili_pubblici(user_id, nick, visibile) values ('$A','concA',true),('$B','concB',true);" >/dev/null
T=$(mktemp -d)
for i in 1 2 3 4; do $P -c "select set_config('request.jwt.claim.sub','$A',false) is null; select public.world_dm_invia('$B','una volta sola',null,'chiave-unica')->>'id'" > $T/r$i & done
wait
ID=$(cat $T/r* | grep -E '^[0-9]+$' | sort -u | wc -l); N=$($P -c "select count(*) from world_dm where from_u='$A'")
rm -rf $T
echo "id diversi restituiti: $ID · righe nel database: $N"
[ "$ID" = "1" ] && [ "$N" = "1" ] || { echo "FALLITA: lo stesso messaggio mandato insieme 4 volte deve essere una riga sola"; exit 1; }
echo CONCORRENZA MESSAGGI OK
