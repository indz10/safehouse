-- =====================================================================
-- ZombieSafeHouse · RITORNO INDIETRO dalla migrazione 072 (Messaggi 2.0)
-- Solo se si decide di annullare i Messaggi 2.0 (dopo il Revert della PR). Non tocca i dati.
-- Rimette come prima: world_dm_send, l'avviso dei messaggi (w_tr_dm) e la bacheca (world_feed_list: ATTENZIONE, torna
-- a mostrare a tutti l'inizio dei messaggi privati come prima della 072).
-- Restano (innocue, non usate dall'app di prima): tabelle e funzioni nuove (profilo, gruppi, foto), le colonne nuove di
-- world_dm, la regola che consente messaggi con sola foto o eliminati, la lettura "solo i propri messaggi" e il tempo reale.
-- Eseguire in un foglio nuovo dell'SQL Editor. In fondo deve comparire "ritorno 072 fatto".
-- =====================================================================


create or replace function public.world_dm_send(p_to uuid, p_body text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); b text := btrim(coalesce(p_body,''));
begin
  if me is null then return json_build_object('ok',false,'msg','Accedi'); end if;
  if p_to is null or p_to = me then return json_build_object('ok',false,'msg','Destinatario non valido'); end if;
  if char_length(b) < 1 or char_length(b) > 500 then return json_build_object('ok',false,'msg','Da 1 a 500 caratteri'); end if;
  if public.w_bad(b) then return json_build_object('ok',false,'msg','Non inviato: niente bestemmie, insulti pesanti o minacce.'); end if;
  if exists (select 1 from public.world_blocks where user_id = p_to and blocked = me) then return json_build_object('ok',false,'msg','Non puoi scrivere a questo giocatore'); end if;
  if exists (select 1 from public.world_dm where from_u = me and created_at > now() - interval '3 seconds') then return json_build_object('ok',false,'msg','Piano: un messaggio ogni 3 secondi'); end if;
  if (select count(*) from public.world_dm where from_u = me and created_at > now() - interval '1 day') >= 300 then return json_build_object('ok',false,'msg','Hai raggiunto il limite di oggi'); end if;
  insert into public.world_dm(from_u, to_u, body) values (me, p_to, b);
  return json_build_object('ok',true);
end $$;

create or replace function public.w_tr_dm() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
begin perform public.w_feed_add('dm', new.from_u, new.to_u, null, null, left(new.body, 60)); return new; end $$;

create or replace function public.world_feed_list(p_scope text) RETURNS TABLE(id bigint, kind text, actor uuid, actor_nick text, target uuid, target_nick text, comune text, info text, created_at timestamp with time zone)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with me as (select lat, lon from public.world_homes where user_id = auth.uid())
  select f.id, f.kind, f.actor, public.w_nick(f.actor), f.target, case when f.target is not null then public.w_nick(f.target) end,
    (select case when p.visibile then p.comune end from public.profili_pubblici p where p.user_id = f.actor), f.info, f.created_at
  from public.world_feed f
  where f.created_at > now() - interval '7 days'
    and (p_scope = 'mondo'
      or (p_scope = 'zona' and exists (select 1 from me where f.lat between me.lat - 0.3 and me.lat + 0.3 and f.lon between me.lon - 0.4 and me.lon + 0.4))
      or (p_scope = 'alleati' and (f.actor = auth.uid() or f.target = auth.uid() or public.w_are_allies(auth.uid(), f.actor)))
      or (p_scope = 'pervoi' and f.target = auth.uid()))
  order by f.id desc limit 40;
$$;

select 'ritorno 072 fatto' as controllo;
