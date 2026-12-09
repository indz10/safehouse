-- =====================================================================
-- ZombieSafeHouse · MIGRAZIONE 076 — MOD-031: 🔄 Cambio della Bottega senza limiti giornalieri
-- Tolto il tetto giornaliero di quanto si riceve dai cambi (prima 🥫/🪵/⛽ 300 al giorno, 🧱 1.000.000 dalla 056).
-- Restano uguali: valori (💎 300 · 🥫 30 · 🪵 30 · ⛽ 36 · 🧱 20), commissioni (0 dalle 💎, tabella di 🤝 Mercante tra
-- risorse e mattoni), limiti per singola operazione (💎 200, altre 5.000), controllo delle scorte, divieto di ottenere
-- 💎 dalle risorse, chiave anti-doppio, 🥫 → 🔋 (world_energia_compra, SET-01, non toccato).
-- I contatori giornalieri già scritti in world_wallet.caps ('cambio:<risorsa>:<giorno>') restano come storico e non si
-- scrivono più; world_trade e world_gemme_converti (vecchie app) restano come erano.
-- Si può eseguire più volte.
-- =====================================================================

create or replace function public.w_cambio_cfg() RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object(
    'valori', jsonb_build_object('gemme', 300, 'cibo', 30, 'legno', 30, 'carb', 36, 'mattoni', 20),
    'comm', 30, 'comm_mercante', 4, 'comm_min', 10,
    'max_gemme', 200, 'max_altro', 5000); $$;

create or replace function public.world_cambio(p_da text, p_a text, p_n integer, p_chiave text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; k jsonb := public.w_cambio_cfg();
  vd int; va int; cm int; n int; r int; hav int; s int; mx int;
  ic jsonb := '{"gemme":"💎","cibo":"🥫","legno":"🪵","carb":"⛽","mattoni":"🧱"}'::jsonb;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  if p_da not in ('gemme','cibo','legno','carb','mattoni') or p_a not in ('cibo','legno','carb','mattoni') or p_da = p_a then
    return json_build_object('ok', false, 'msg', 'Cambio non valido (le gemme non si ottengono dalle risorse)'); end if;
  perform public.w_wallet(me);
  select * into w from public.world_wallet where user_id = me for update;
  if coalesce(p_chiave, '') <> '' and w.caps->>'cambio_ultimo' = p_chiave then return json_build_object('ok', true, 'gia', true, 'msg', 'Cambio già fatto'); end if;
  n := coalesce(p_n, 0);
  mx := (k->>(case when p_da = 'gemme' then 'max_gemme' else 'max_altro' end))::int;
  if n < 1 or n > mx then return json_build_object('ok', false, 'msg', 'Quantità da 1 a ' || mx); end if;
  vd := (k->'valori'->>p_da)::int; va := (k->'valori'->>p_a)::int;
  cm := case when p_da = 'gemme' then 0 else public.w_cambio_comm(me) end;
  r := floor(n::numeric * vd * (100 - cm) / 100 / va);
  if r < 1 then return json_build_object('ok', false, 'msg', 'Troppo poco: aumenta la quantità'); end if;
  hav := case p_da when 'gemme' then w.gemme when 'cibo' then w.cibo when 'legno' then w.legno when 'carb' then w.carb else w.mattoni end;
  if hav < n then return json_build_object('ok', false, 'msg', 'Non ne hai abbastanza: hai ' || (ic->>p_da) || ' ' || hav); end if;
  -- toglie
  if p_da = 'gemme' then
    s := public.w_gemme_add(me, -n, 'Cambio in ' || p_a, p_a, case when coalesce(p_chiave,'') <> '' then 'cmb:' || me || ':' || p_chiave end);
    if s = -1 then return json_build_object('ok', true, 'gia', true, 'msg', 'Cambio già fatto'); end if;
    if s is null then return json_build_object('ok', false, 'msg', 'Gemme insufficienti'); end if;
  elsif p_da = 'mattoni' then
    update public.world_wallet set mattoni = mattoni - n where user_id = me;
    insert into public.world_log(user_id, delta, reason, ref, seen) values (me, -n, 'Cambio in ' || p_a, 'cambio', true);
  else
    update public.world_wallet set cibo = cibo - case when p_da = 'cibo' then n else 0 end, legno = legno - case when p_da = 'legno' then n else 0 end,
      carb = carb - case when p_da = 'carb' then n else 0 end where user_id = me;
  end if;
  -- dà
  if p_a = 'mattoni' then perform public.w_pay(me, r, 'Cambio: ' || (ic->>p_da) || ' ' || n);
  else update public.world_wallet set cibo = cibo + case when p_a = 'cibo' then r else 0 end, legno = legno + case when p_a = 'legno' then r else 0 end,
      carb = carb + case when p_a = 'carb' then r else 0 end where user_id = me; end if;
  update public.world_wallet set caps = caps || jsonb_build_object('cambio_ultimo', coalesce(p_chiave, '')) where user_id = me;
  return json_build_object('ok', true, 'dato', n, 'ricevi', r, 'da', p_da, 'a', p_a, 'comm', cm,
    'msg', format('%s −%s → %s +%s', ic->>p_da, n, ic->>p_a, r));
end $$;

create or replace function public.world_cambio_info() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; k jsonb := public.w_cambio_cfg();
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  w := public.w_wallet(me);
  return json_build_object('ok', true, 'valori', k->'valori', 'comm', public.w_cambio_comm(me), 'max_gemme', (k->>'max_gemme')::int, 'max_altro', (k->>'max_altro')::int,
    'saldo', json_build_object('gemme', w.gemme, 'cibo', w.cibo, 'legno', w.legno, 'carb', w.carb, 'mattoni', w.mattoni),
    'senza_tetto', true);
end $$;

-- permessi come prima
revoke all on function public.w_cambio_cfg() from public, anon, authenticated;
revoke all on function public.world_cambio(text, text, integer, text) from public, anon;
grant execute on function public.world_cambio(text, text, integer, text) to authenticated;
revoke all on function public.world_cambio_info() from public, anon;
grant execute on function public.world_cambio_info() to authenticated;

-- controllo: deve comparire "cambio senza limiti pronto"
select 'cambio senza limiti pronto' as controllo;
