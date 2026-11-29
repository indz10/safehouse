-- =====================================================================
-- ZombieSafeHouse · MIGRAZIONE 061 — FASE 77: CORREZIONI (29/11)
-- 1) 🧟 L'orda non toglie più le provviste: rompe solo le case e le difese (w_orde_tick; esito.loot a zero).
-- 2) 🧠 Punti abilità: world_sup_info conta già come usati quelli dei potenziamenti in corso, così il saldo
--    scende subito all'avvio (il server non permetteva comunque di usarli due volte).
-- Si può eseguire più volte.
-- =====================================================================

create or replace function public.w_orde_tick() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare k jsonb := public.w_pvp_cfg(); pt timestamptz := public.w_prev_slot(now()); pid text := public.w_slot_id(public.w_prev_slot(now()));
  u uuid; x record; lvl int; bon int; cb int; comb numeric; p int; a int; e int; emax int; cad jsonb; loot jsonb; sc boolean; resta int; n int := 0; zt record; wl int; dd jsonb; dm int;
begin
  -- solo le orde arrivate dopo l'installazione, e al massimo 12 ore fa
  if pt <= coalesce((select t from public.world_orde_avvio where id = 1), now()) or pt < now() - interval '12 hours' then return 0; end if;
  for u in select z.uid from (select h.user_id as uid from public.world_homes h where h.first_at <= pt
                              union select b.owner from public.world_buildings b where b.owner is not null and b.bought_at <= pt) z
           where not exists (select 1 from public.world_orde_esiti o where o.slot_id = pid and o.user_id = z.uid) limit 300 loop
    lvl := public.w_lvl_of(u); bon := public.w_upower(u, pid); cb := public.w_condo_bonus(u); comb := public.w_comb_bonus(u);
    emax := 0; cad := '[]'::jsonb; sc := public.w_shielded(u);
    for x in select * from public.w_raid_houses(u, pt) loop
      p := public.w_power3(x.level, bon + (case when x.home then cb else 0 end) + public.w_pres_bonus(x.building_id, pid) + public.w_casa_extra(x.building_id, pid), x.home);
      a := public.w_attack3(pid, x.building_id, lvl);
      if p >= a then
        -- 🛡️ la casa ha tenuto: ogni difesa si consuma secondo gli zombie che l'hanno colpita (w_usura_difese)
        if not sc then perform public.w_usura_difese(x.building_id, pid, lvl, a::numeric / greatest(1, p)); end if;
        continue;
      end if;
      e := public.w_esito(round(a::numeric / greatest(1, p * (1 + comb)), 3));
      dd := '{}'::jsonb;
      if not sc and e > 0 then
        -- ogni tipo di zombie dell'orda rovina le difese che lo fermano: la principale 10 + 10 × esito, la seconda la metà;
        -- i vaganti consumano le trappole (5 × esito). Una difesa rovinata va restaurata prima di salire di livello.
        wl := least(greatest(lvl, 1), 30);
        dm := 5 * e;
        update public.world_defs set danno = least(100, danno + dm) where building_id = x.building_id and kind = 'trappole' and level > 0;
        if found then dd := dd || jsonb_build_object('trappole', dm); end if;
        for zt in select * from public.w_ztypes() z where wl >= z.minl loop
          dm := 10 + 10 * e;
          update public.world_defs set danno = least(100, danno + dm) where building_id = x.building_id and kind = zt.dk and level > 0;
          if found then dd := dd || jsonb_build_object(zt.dk, coalesce((dd->>zt.dk)::int, 0) + dm); end if;
          dm := 5 + 5 * e;
          update public.world_defs set danno = least(100, danno + dm) where building_id = x.building_id and kind = zt.dk2 and level > 0;
          if found then dd := dd || jsonb_build_object(zt.dk2, coalesce((dd->>zt.dk2)::int, 0) + dm); end if;
        end loop;
      end if;
      cad := cad || jsonb_build_object('bid', x.building_id, 'home', x.home, 'attacco', a, 'difesa', p, 'esito', e, 'difese', dd);
      if sc or e <= 0 then continue; end if;
      emax := greatest(emax, e);
      if x.home then
        update public.world_homes set danno = least((k->>'danni_max')::int, danno + (k->'danni'->>e)::int) where user_id = u;
      else
        update public.world_buildings set danno = least((k->>'danni_max')::int, danno + (k->'danni'->>e)::int),
          integrita = greatest(0, integrita - (k->'integ'->>e)::int),
          caduta_at = case when caduta_at is null and integrita - (k->'integ'->>e)::int <= 0 then now() else caduta_at end
          where building_id = x.building_id and owner = u and caduta_at is null returning integrita into resta;
        if resta is not null and resta <= 0 then
          perform public.w_feed_add('casa_crollata', u, u, x.lat, x.lon, x.building_id || '|' || (k->>'caduta_ore') || '|orda');
        end if;
        resta := null;
      end if;
    end loop;
    loot := jsonb_build_object('legno', 0, 'cibo', 0, 'carb', 0, 'mattoni', 0);   -- 061: l'orda non toglie più le provviste, rompe solo case e difese
    insert into public.world_orde_esiti(slot_id, user_id, esito, scudo, loot, case_cadute) values (pid, u, emax, sc, loot, cad) on conflict do nothing;
    if emax > 0 then
      perform public.w_feed_add('orda_perdite', u, u, null, null,
        pid || '|' || emax || '|' || (loot->>'legno') || ',' || (loot->>'cibo') || ',' || (loot->>'carb') || ',' || (loot->>'mattoni'));
    end if;
    n := n + 1;
  end loop;
  return n;
end $$;


create or replace function public.world_sup_info() RETURNS json
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
declare me uuid := auth.uid(); s public.world_superstite; inv json; g int; today date := (now() at time zone 'Europe/Rome')::date;
begin
  if me is null then return json_build_object('ok', false, 'msg', 'Accedi'); end if;
  perform public.w_wallet(me);
  inv := public.w_sup_inviti(me);
  s := public.w_sup(me);
  g := public.w_grado(s.xp);
  return json_build_object('ok', true,
    'xp', s.xp, 'grado', g, 'xp_da', public.w_grado_xp(g), 'xp_a', public.w_grado_xp(g + 1),
    'punti', greatest(0, (g - 1) - (select coalesce(sum(public.w_ab(s.abil, k)), 0) from unnest(array['esploratore','resistenza','combattente','cercatore','mercante']) k)
                        - (select count(*) from public.world_sup_lavori l where l.user_id = me and l.tipo = 'abil' and l.stato = 'lavori')),
    'abil', s.abil, 'equip', s.equip,
    'energia', s.energia, 'energia_max', public.w_en_max(s.abil), 'ricarica_min', public.w_en_ric(s.abil),
    'prossima_s', case when s.energia >= public.w_en_max(s.abil) then 0
                       else greatest(0, round(extract(epoch from (s.energia_at + make_interval(mins => public.w_en_ric(s.abil)) - now()))))::int end,
    'raggio_km', public.w_sup_raggio(s.xp, s.abil),
    'max_sped', 1 + public.w_eq(s.equip, 'radio'),
    'serie', case when s.serie_day >= today - 1 then s.serie else 0 end,
    'serie_oggi', coalesce(s.serie_day = today, false),
    'share_oggi', coalesce(s.share_day = today, false),
    'inviti', inv,
    'notte', extract(hour from now() at time zone 'Europe/Rome') >= 20 or extract(hour from now() at time zone 'Europe/Rome') < 7,
    'spedizioni', (select coalesce(json_agg(json_build_object('id', x.id, 'kind', x.kind, 'nome', x.nome, 'lat', x.lat, 'lon', x.lon, 'km', x.km,
                     'start_at', x.start_at, 'end_at', x.end_at, 'rischio', x.rischio, 'stato', x.stato, 'esito', x.esito) order by x.stato, x.end_at desc), '[]'::json)
                   from (select * from public.world_spedizioni where user_id = me and (stato = 'via' or end_at > now() - interval '24 hours')
                         order by stato, end_at desc limit 8) x));
end $$;


-- controllo: deve comparire "correzioni pronte"
select 'correzioni pronte' as controllo;
