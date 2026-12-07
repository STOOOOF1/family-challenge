-- ????? ???? 3 ????: ????? ???????/??????? ??? ????? ???? ???????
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
        -- ??????? ??????? ????? ???????
        if public._today() > wk.w + 6 then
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

create or replace function public.get_dashboard(p_token text, p_seasons jsonb default '[]'::jsonb, p_day date default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  m public.members; s record; new_badges jsonb; today date; d date; wk date;
  today_pts integer; week_pts integer; season_pts integer; daily_goal integer; weekly_goal integer;
  lit integer; podium jsonb; badges_json jsonb; just_json jsonb; cards_json jsonb;
  cats jsonb; sleeps jsonb; foods jsonb; challenges_json jsonb; reqs jsonb; logs jsonb;
  pending integer;
begin
  m := public._auth(p_token);
  new_badges := public._sync(p_seasons);
  today := public._today();
  d := coalesce(p_day, today);

  select * into s from public.seasons
  where start_date <= today and end_date >= today order by start_date desc limit 1;
  if not found then
    raise exception 'لم يُحدد الموسم الحالي، أعد فتح التطبيق';
  end if;

  select w.w into wk from generate_series(s.start_date::timestamp, s.end_date::timestamp, interval '7 days') w(w)
  where w.w::date <= today and (w.w::date + 6) >= today limit 1;
  if wk is null then wk := s.start_date; end if;

  today_pts := coalesce((select sum(delta) from public.point_log where member_id = m.id and day = today), 0);
  week_pts := coalesce((select sum(delta) from public.point_log
                       where member_id = m.id and day between wk and least(today, wk + 6)), 0);
  season_pts := coalesce((select sum(delta) from public.point_log
                         where member_id = m.id and day between s.start_date and least(today, s.end_date)), 0);
  daily_goal := coalesce((select (value->>'daily_goal')::integer from public.settings where key = 'goals'), 150);
  weekly_goal := coalesce((select (value->>'weekly_goal')::integer from public.settings where key = 'goals'), 1000);
  lit := coalesce((select lit_count from public.card_progress
                   where member_id = m.id and season_key = s.key), 0);

  with totals as (
    select mb.id, mb.name, coalesce(sum(pl.delta), 0)::integer as pts
    from public.members mb
    left join public.point_log pl on pl.member_id = mb.id and pl.day between s.start_date and s.end_date
    where mb.active
    group by mb.id, mb.name
  ), ranked as (
    select t.*, 1 + (select count(*) from totals t2 where t2.pts > t.pts) as rnk from totals t
  )
  select coalesce(jsonb_agg(jsonb_build_object('member_id', id, 'name', name, 'points', pts, 'rank', rnk)
                            order by pts desc, name), '[]'::jsonb) into podium from ranked;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', b.id, 'name', b.name, 'symbol', b.symbol, 'icon', b.icon, 'reward', b.reward,
    'condition_type', b.condition_type,
    'condition_text', case b.condition_type
      when 'category_count' then b.condition_value::text || ' مهمة من ' || coalesce((select name from public.categories where id = b.condition_ref), 'تصنيف')
      when 'task_count' then b.condition_value::text || ' مرة: ' || coalesce((select name from public.tasks where id = b.condition_ref), 'مهمة')
      when 'sleep_early_days' then b.condition_value::text || ' يوم نوم مبكر'
      when 'food_healthy_days' then b.condition_value::text || ' يوم أكل صحي'
      when 'challenge_count' then b.condition_value::text || ' تحدٍ'
      when 'total_points' then b.condition_value::text || ' نقطة'
      when 'highest_card' then b.condition_value::text || ' بطاقة مضيئة'
      else b.condition_value::text end,
    'target', b.condition_value,
    'progress', case b.condition_type
      when 'category_count' then (select count(*) from public.requests r join public.tasks t on t.id = r.ref_id
        where r.member_id = m.id and r.status = 'approved' and t.category_id = b.condition_ref)
      when 'task_count' then (select count(*) from public.requests r
        where r.member_id = m.id and r.status = 'approved' and r.ref_id = b.condition_ref)
      when 'sleep_early_days' then (select count(*) from public.requests r
        where r.member_id = m.id and r.status = 'approved' and r.kind = 'sleep'
          and r.ref_id in (select id from public.sleep_levels where sort = 1))
      when 'food_healthy_days' then (select count(*) from public.requests r
        where r.member_id = m.id and r.status = 'approved' and r.kind = 'food'
          and r.ref_id in (select id from public.food_levels where sort = 1))
      when 'challenge_count' then (select count(*) from public.requests r
        where r.member_id = m.id and r.status = 'approved' and r.kind = 'challenge')
      when 'total_points' then greatest((select coalesce(sum(delta), 0) from public.point_log where member_id = m.id), 0)
      when 'highest_card' then (select coalesce(max(lit_count), 0) from public.card_progress where member_id = m.id)
      else 0 end,
    'unlocked', exists(select 1 from public.member_badges mb where mb.member_id = m.id and mb.badge_id = b.id)
  ) order by b.sort), '[]'::jsonb) into badges_json from public.badges b where b.active;

  select coalesce(jsonb_agg(jsonb_build_object('id', nb.value->>'badge_id',
    'name', nb.value->>'name', 'symbol', nb.value->>'symbol', 'icon', nb.value->>'icon'))
    filter (where (nb.value->>'member_id')::uuid = m.id), '[]'::jsonb)
  into just_json from jsonb_array_elements(new_badges) nb;

  select coalesce(jsonb_agg(jsonb_build_object('position', position, 'name', name, 'reward', reward)
                            order by position), '[]'::jsonb) into cards_json from public.card_rewards;

  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name, 'tasks',
    (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'points', t.points) order by t.sort), '[]'::jsonb)
     from public.tasks t where t.category_id = c.id and t.active and (
       (not exists (select 1 from public.task_days td where td.task_id = t.id)
        and not exists (select 1 from public.task_tw tw where tw.task_id = t.id))
       or exists (select 1 from public.task_days td where td.task_id = t.id and td.day = d)
       or exists (select 1 from public.task_tw tw where tw.task_id = t.id and tw.week_start = d - (extract(dow from d)::integer))
     ))) order by c.sort), '[]'::jsonb)
  into cats from public.categories c where c.active;

  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'points', points, 'cutoff', cutoff_time)
                            order by sort), '[]'::jsonb) into sleeps from public.sleep_levels where active;
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'points', points, 'cutoff', cutoff_time)
                            order by sort), '[]'::jsonb) into foods from public.food_levels where active;

  select coalesce(jsonb_agg(jsonb_build_object('id', ch.id, 'title', ch.title,
    'description', ch.description, 'points', ch.points) order by ch.sort), '[]'::jsonb)
  into challenges_json
  from public.challenges ch
  where ch.active and (
    exists (select 1 from public.challenge_days cd where cd.challenge_id = ch.id and cd.day = today)
    or not exists (select 1 from public.challenge_days cd where cd.day = today)
  );

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', r.id, 'kind', r.kind, 'name', public._item_label(r.kind, r.ref_id),
    'day', r.day, 'points', r.points, 'status', r.status, 'reason', r.reason,
    'created_at', r.created_at) order by r.created_at desc), '[]'::jsonb)
  into reqs
  from (select * from public.requests where member_id = m.id order by created_at desc limit 60) r;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', l.id, 'day', l.day, 'delta', l.delta, 'reason', l.reason,
    'kind', l.kind, 'created_at', l.created_at) order by l.created_at desc), '[]'::jsonb)
  into logs
  from (select * from public.point_log where member_id = m.id order by created_at desc limit 60) l;

  select count(*) into pending from public.requests where status = 'pending';

  return jsonb_build_object(
    'me', jsonb_build_object('id', m.id, 'name', m.name, 'is_admin', m.is_admin),
    'today', today,
    'settings', coalesce((select jsonb_object_agg(key, value) from public.settings), '{}'::jsonb),
    'cards', cards_json,
    'lit_count', lit,
    'badges', badges_json,
    'just_unlocked', just_json,
    'podium', podium,
    'totals', jsonb_build_object(
      'today', today_pts, 'week', week_pts, 'season', season_pts,
      'daily_goal', daily_goal, 'weekly_goal', weekly_goal,
      'remaining_day', greatest(daily_goal - today_pts, 0),
      'remaining_week', greatest(weekly_goal - week_pts, 0),
      'week_start', wk, 'week_end', wk + 6,
      'week_final', public._today() > wk + 6,
      'season_start', s.start_date, 'season_end', s.end_date, 'season_label', s.label),
    'categories', cats,
    'sleep_levels', sleeps,
    'food_levels', foods,
    'challenges', challenges_json,
    'requests', reqs,
    'point_log', logs,
    'pending_count', pending
  );
end $$;
