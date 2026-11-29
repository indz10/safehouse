-- ZombieSafeHouse · CONTROLLO CONDOMINI (solo lettura, non cambia niente) — Fase 79d
-- 1) la migrazione 064 è stata eseguita?  2) che forma hanno salvato i palazzi toccati di recente?
select 'migrazione 064 eseguita' as cosa, (to_regprocedure('public.world_condo_segnala(text,double precision,double precision)') is not null)::text as valore
union all select 'forme di palazzi salvate nelle ultime 24 ore', count(*)::text from public.world_shapes where kind = 'geo' and updated_at > now() - interval '1 day'
union all select 'condomini segnalati a mano', count(*)::text from public.world_shapes where kind = 'bt' and val #>> '{}' = 'condo';
-- ultimi 15 palazzi toccati: tipo sulla mappa, piani, superficie, se il gioco li vede come condominio
select s.k as punto, s.updated_at::timestamp(0) as quando, s.val->'main'->>'b' as tipo_mappa, nullif(s.val->'main'->>'lv','') as piani,
       round(public.w_geo_area(s.val)) as m2,
       public.w_condo_edif('?', split_part(s.k,'_',1)::float8, split_part(s.k,'_',2)::float8) as condominio
  from public.world_shapes s where s.kind = 'geo' and s.val ? 'main' order by s.updated_at desc limit 15;
