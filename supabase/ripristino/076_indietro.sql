-- =====================================================================
-- ZombieSafeHouse · RITORNO INDIETRO dalla migrazione 076 (MOD-031)
-- Rimette il tetto giornaliero del Cambio (🥫/🪵/⛽ 300, 🧱 1.000.000) come nella 056. Non tocca saldi né storico.
-- Limite: i cambi fatti oggi dopo la 076 non sono nei contatori, quindi oggi si può ricevere ancora fino al tetto intero.
-- Eseguire in un foglio nuovo dell'SQL Editor. In fondo deve comparire "ritorno 076 fatto".
-- =====================================================================

create or replace function public.w_cambio_cfg() RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    AS $$
  select jsonb_build_object(
    'valori', jsonb_build_object('gemme', 300, 'cibo', 30, 'legno', 30, 'carb', 36, 'mattoni', 20),
    'comm', 30, 'comm_mercante', 4, 'comm_min', 10,
    'tetto', jsonb_build_object('mattoni', 1000000, 'cibo', 300, 'legno', 300, 'carb', 300),
    'max_gemme', 200, 'max_altro', 5000); $$;

create or replace function public.world_cambio(p_da text, p_a text, p_n integer, p_chiave text) RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; k jsonb := public.w_cambio_cfg(); day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD');
  vd int; va int; cm int; n int; r int; fatti int; resta int; hav int; s int; mx int;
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
  if p_da <> 'gemme' then
    fatti := coalesce((w.caps->>('cambio:' || p_a || ':' || day))::int, 0);
    resta := (k->'tetto'->>p_a)::int - fatti;
    if resta <= 0 then return json_build_object('ok', false, 'msg', 'Oggi hai già ricevuto il massimo di ' || (ic->>p_a) || ' dai cambi: riprova domani'); end if;
    if r > resta then n := ceil(resta::numeric * va * 100 / (vd * (100 - cm))); r := least(resta, floor(n::numeric * vd * (100 - cm) / 100 / va)::int); end if;
  end if;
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
  update public.world_wallet set caps = caps || jsonb_build_object('cambio_ultimo', coalesce(p_chiave, ''))
      || case when p_da <> 'gemme' then jsonb_build_object('cambio:' || p_a || ':' || day, fatti + r) else '{}'::jsonb end
    where user_id = me;
  return json_build_object('ok', true, 'dato', n, 'ricevi', r, 'da', p_da, 'a', p_a, 'comm', cm,
    'msg', format('%s −%s → %s +%s', ic->>p_da, n, ic->>p_a, r));
end $$;

create or replace function public.world_cambio_info() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); w public.world_wallet; k jsonb := public.w_cambio_cfg(); day text := to_char(now() at time zone 'Europe/Rome','YYYY-MM-DD');
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  w := public.w_wallet(me);
  return json_build_object('ok', true, 'valori', k->'valori', 'comm', public.w_cambio_comm(me), 'max_gemme', (k->>'max_gemme')::int, 'max_altro', (k->>'max_altro')::int,
    'saldo', json_build_object('gemme', w.gemme, 'cibo', w.cibo, 'legno', w.legno, 'carb', w.carb, 'mattoni', w.mattoni),
    'resta', json_build_object(
      'mattoni', greatest(0, (k->'tetto'->>'mattoni')::int - coalesce((w.caps->>('cambio:mattoni:' || day))::int, 0)),
      'cibo', greatest(0, (k->'tetto'->>'cibo')::int - coalesce((w.caps->>('cambio:cibo:' || day))::int, 0)),
      'legno', greatest(0, (k->'tetto'->>'legno')::int - coalesce((w.caps->>('cambio:legno:' || day))::int, 0)),
      'carb', greatest(0, (k->'tetto'->>'carb')::int - coalesce((w.caps->>('cambio:carb:' || day))::int, 0))));
end $$;

select 'ritorno 076 fatto' as controllo;
