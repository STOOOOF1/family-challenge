-- Patch: safe delete and unambiguous pts
create or replace function public._sync(p_seasons jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  item jsonb; s record; mem record; wk record; b record; top record;
  lit integer; wk_pts integer; progress integer; champ uuid; snap jsonb;
  new_badges jsonb := '[]'::jsonb;
  weekly_goal integer;
begin
  weekly_goal := coalesce((select (value->>'weekly_goal')::integer from public.settings where key = 'goals'), 1000);

  for item in select * from jsonb_array_elements(coalesce(p_seasons, '[]'::jsonb)) loop
    insert into public.seasons(key, start_date, end_date, label)
    values (item->>'key', (item->>'start')::date, (item->>'end')::date,
            coalesce(item->>'label', item->>'key'))
    on conflict (key) do update set
      start_date = excluded.start_date, end_date = excluded.end_date,
      label = excluded.label, updated_at = now();
  end loop;

  -- إعادة حساب البطاقات من الصفر لكل عضو وكل موسم (بما لا يتغير مع الوقت)
  delete from public.card_progress where true;
  for mem in select id from public.members loop
    for s in select * from public.seasons order by start_date loop
      lit := 0;
      for wk in
        select gs::date as w from generate_series(s.start_date::timestamp, s.end_date::timestamp, interval '7 days') gs
      loop
        -- الأسبوع يُقيَّم نهائيًا بعد انتهائه و3 أيام مهلة التسجيل
        if public._today() > wk.w + 6 + 3 then
          wk_pts := coalesce((select sum(delta) from public.point_log
                              where member_id = mem.id and day between wk.w and wk.w + 6), 0);
          if wk_pts >= weekly_goal then
            lit := least(4, lit + 1);
          else
            lit := greatest(0, lit - 1);
          end if;
        end if;
      end loop;
      insert into public.card_progress(member_id, season_key, lit_count)
      values (mem.id, s.key, lit);
    end loop;
  end loop;

  -- أرشفة المواسم المنتهية
  for s in select * from public.seasons where end_date < public._today() loop
    with totals as (
      select mb.id, mb.name, coalesce(sum(pl.delta), 0)::integer as pts
      from public.members mb
      left join public.point_log pl on pl.member_id = mb.id and pl.day between s.start_date and s.end_date
      group by mb.id, mb.name
    ), ranked as (
      select t.*, 1 + (select count(*) from totals t2 where t2.pts > t.pts) as rnk from totals t
    )
    select jsonb_agg(jsonb_build_object('member_id', id, 'name', name, 'points', pts, 'rank', rnk)
                     order by pts desc, name),
           (select id from ranked order by pts desc, name limit 1)
    into snap, champ from ranked;
    update public.seasons
    set archived = true, champion_id = champ, snapshot = coalesce(snap, '[]'::jsonb), updated_at = now()
    where key = s.key;
  end loop;

  -- الأوسمة تُفتح تلقائيًا ولا تُسحب ولا تتصفّر
  for mem in select id from public.members loop
    for b in select * from public.badges where active loop
      progress := case b.condition_type
        when 'category_count' then (
          select count(*) from public.requests r join public.tasks t on t.id = r.ref_id
          where r.member_id = mem.id and r.status = 'approved' and t.category_id = b.condition_ref)
        when 'task_count' then (
          select count(*) from public.requests r
          where r.member_id = mem.id and r.status = 'approved' and r.ref_id = b.condition_ref)
        when 'sleep_early_days' then (
          select count(*) from public.requests r
          where r.member_id = mem.id and r.status = 'approved' and r.kind = 'sleep'
            and r.ref_id in (select id from public.sleep_levels where sort = 1))
        when 'food_healthy_days' then (
          select count(*) from public.requests r
          where r.member_id = mem.id and r.status = 'approved' and r.kind = 'food'
            and r.ref_id in (select id from public.food_levels where sort = 1))
        when 'challenge_count' then (
          select count(*) from public.requests r
          where r.member_id = mem.id and r.status = 'approved' and r.kind = 'challenge')
        when 'total_points' then (
          select greatest(coalesce(sum(delta), 0), 0) from public.point_log where member_id = mem.id)
        when 'highest_card' then (
          select coalesce(max(lit_count), 0) from public.card_progress where member_id = mem.id)
        else 0 end;
      if progress >= b.condition_value
         and not exists (select 1 from public.member_badges mb
                         where mb.member_id = mem.id and mb.badge_id = b.id) then
        insert into public.member_badges(member_id, badge_id) values (mem.id, b.id);
        new_badges := new_badges || jsonb_build_array(jsonb_build_object(
          'member_id', mem.id, 'badge_id', b.id, 'name', b.name, 'symbol', b.symbol));
      end if;
    end loop;
  end loop;

  return new_badges;
end $$;

-- ------------------------------------------------------------ لوحة الفرد

