-- =====================================================================
-- ZombieSafeHouse · MIGRAZIONE 060 — 🐞 RACCOGLITORE DEGLI ERRORI (28/11)
-- Al posto di Sentry: gli errori che succedono sui telefoni veri arrivano qui.
-- • world_errore(...) la chiama l'app (anche senza account): un errore uguale (stessa "firma" = messaggio + punto del
--   codice + versione) nello stesso giorno non crea righe nuove, aumenta solo il contatore n.
-- • Limiti: testi tagliati, al massimo 3.000 errori diversi al giorno; righe più vecchie di 60 giorni cancellate.
-- • Niente dati personali: solo pagina, versione, tipo di telefono/browser, messaggio e punto del codice.
-- • admin_errori(giorni) per la pagina admin (solo amministratori): elenco con i più frequenti in cima.
-- Si può eseguire più volte.
-- =====================================================================

create table if not exists public.world_errori(
  id bigserial primary key,
  giorno date not null default (now() at time zone 'Europe/Rome')::date,
  firma text not null,
  msg text not null,
  dove text,
  stack text,
  pagina text,
  ver text,
  ua text,
  n integer not null default 1,
  utenti integer not null default 1,
  ultimo_uid uuid,
  primo timestamptz not null default now(),
  ultimo timestamptz not null default now(),
  unique (giorno, firma));
alter table public.world_errori enable row level security;
create index if not exists world_errori_giorno on public.world_errori(giorno desc);

create or replace function public.world_errore(p_msg text, p_dove text, p_stack text, p_pagina text, p_ver text, p_ua text) returns boolean
  language plpgsql security definer set search_path to 'public' as $$
declare g date := (now() at time zone 'Europe/Rome')::date; m text; d text; v text; f text; me uuid := auth.uid();
begin
  m := left(coalesce(nullif(btrim(p_msg), ''), '?'), 300);
  d := left(coalesce(p_dove, ''), 200);
  v := left(coalesce(p_ver, ''), 20);
  f := md5(m || '|' || d || '|' || v);
  update public.world_errori set n = least(n + 1, 1000000), ultimo = now(),
      utenti = utenti + case when me is not null and ultimo_uid is distinct from me then 1 else 0 end,
      ultimo_uid = coalesce(me, ultimo_uid)
    where giorno = g and firma = f;
  if found then return true; end if;
  if (select count(*) from public.world_errori where giorno = g) >= 3000 then return false; end if;
  insert into public.world_errori(giorno, firma, msg, dove, stack, pagina, ver, ua, ultimo_uid)
    values (g, f, m, d, left(coalesce(p_stack, ''), 2000), left(coalesce(p_pagina, ''), 120), v, left(coalesce(p_ua, ''), 200), me)
    on conflict (giorno, firma) do update set n = public.world_errori.n + 1, ultimo = now();
  if random() < 0.01 then delete from public.world_errori where giorno < g - 60; end if;
  return true;
end $$;
revoke all on function public.world_errore(text, text, text, text, text, text) from public;
grant execute on function public.world_errore(text, text, text, text, text, text) to anon, authenticated;

create or replace function public.admin_errori(p_giorni integer default 7) returns json
  language plpgsql stable security definer set search_path to 'public' as $$
begin
  if not public.is_admin() then return json_build_object('ok', false, 'msg', 'Solo per amministratori'); end if;
  return json_build_object('ok', true, 'righe', coalesce((select json_agg(r order by r.tot desc, r.ultimo desc) from (
    select e.firma, max(e.msg) as msg, max(e.dove) as dove, max(e.stack) as stack, max(e.pagina) as pagina, max(e.ver) as ver,
           max(e.ua) as ua, sum(e.n)::int as tot, sum(e.utenti)::int as utenti, count(*)::int as giorni, min(e.primo) as primo, max(e.ultimo) as ultimo
      from public.world_errori e
     where e.giorno >= (now() at time zone 'Europe/Rome')::date - greatest(1, least(coalesce(p_giorni, 7), 60))
     group by e.firma limit 200) r), '[]'::json));
end $$;
revoke all on function public.admin_errori(integer) from public, anon;
grant execute on function public.admin_errori(integer) to authenticated;

-- controllo: deve comparire "errori pronto"
select 'errori pronto' as controllo;
