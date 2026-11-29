-- تحديثات إضافية: أيقونات الأوسمة وجوائزها، شرط مبسط، وإعادة الطلب بعد الاعتماد

alter table public.badges add column if not exists icon text not null default 'Star';
alter table public.badges add column if not exists reward text not null default '';

-- لإتاحة طلب العنصر نفسه مرة أخرى بعد اعتماده، مع منع تكرار المعلّق/المرفوض
drop index if exists public.requests_task_unique;
drop index if exists public.requests_daily_unique;
drop index if exists public.requests_challenge_unique;
create unique index requests_task_open_unique on public.requests(member_id, ref_id, day)
  where kind = 'task' and status <> 'approved';
create unique index requests_daily_open_unique on public.requests(member_id, kind, day)
  where kind in ('sleep', 'food') and status <> 'approved';
create unique index requests_challenge_open_unique on public.requests(member_id, ref_id, day)
  where kind = 'challenge' and status <> 'approved';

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
      'week_final', public._today() > wk + 6 + 3,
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

create or replace function public.get_admin_data(p_token text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare m public.members;
begin
  m := public._admin(p_token);
  return jsonb_build_object(
    'members', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name,
      'is_admin', is_admin, 'active', active, 'locked', locked_until > now()) order by name), '[]'::jsonb)
      from public.members),
    'pending', (select coalesce(jsonb_agg(jsonb_build_object(
      'id', r.id, 'member_id', r.member_id, 'member_name', mb.name,
      'kind', r.kind, 'name', public._item_label(r.kind, r.ref_id),
      'day', r.day, 'points', r.points, 'created_at', r.created_at)
      order by r.created_at), '[]'::jsonb)
      from public.requests r join public.members mb on mb.id = r.member_id where r.status = 'pending'),
    'requests', (select coalesce(jsonb_agg(jsonb_build_object(
      'id', r.id, 'member_name', mb.name, 'kind', r.kind,
      'name', public._item_label(r.kind, r.ref_id), 'day', r.day,
      'points', r.points, 'status', r.status, 'reason', r.reason) order by r.created_at desc), '[]'::jsonb)
      from (select * from public.requests order by created_at desc limit 150) r
      join public.members mb on mb.id = r.member_id),
    'categories', (select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'name', c.name,
      'active', c.active, 'tasks',
      (select coalesce(jsonb_agg(jsonb_build_object('id', t.id, 'name', t.name, 'points', t.points,
        'sort', t.sort, 'active', t.active,
        'days', (select coalesce(jsonb_agg(td.day order by td.day), '[]'::jsonb) from public.task_days td where td.task_id = t.id),
        'weeks', (select coalesce(jsonb_agg(tw.week_start order by tw.week_start), '[]'::jsonb) from public.task_tw tw where tw.task_id = t.id)) order by t.sort), '[]'::jsonb)
       from public.tasks t where t.category_id = c.id)) order by c.sort), '[]'::jsonb)
      from public.categories c),
    'challenges', (select coalesce(jsonb_agg(jsonb_build_object('id', ch.id, 'title', ch.title,
      'description', ch.description, 'points', ch.points, 'sort', ch.sort, 'active', ch.active,
      'days', (select coalesce(jsonb_agg(cd.day order by cd.day), '[]'::jsonb)
               from public.challenge_days cd where cd.challenge_id = ch.id)) order by ch.sort), '[]'::jsonb)
      from public.challenges ch),
    'sleep_levels', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'points', points,
      'cutoff', cutoff_time, 'sort', sort, 'active', active) order by sort), '[]'::jsonb) from public.sleep_levels),
    'food_levels', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'points', points,
      'cutoff', cutoff_time, 'sort', sort, 'active', active) order by sort), '[]'::jsonb) from public.food_levels),
    'settings', coalesce((select jsonb_object_agg(key, value) from public.settings), '{}'::jsonb),
    'card_rewards', (select coalesce(jsonb_agg(jsonb_build_object('position', position, 'name', name, 'reward', reward)
      order by position), '[]'::jsonb) from public.card_rewards),
    'badges', (select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name, 'symbol', symbol,
      'condition_type', condition_type, 'condition_value', condition_value,
      'condition_ref', condition_ref, 'icon', icon, 'reward', reward,
      'sort', sort, 'active', active) order by sort), '[]'::jsonb) from public.badges),
    'seasons', (select coalesce(jsonb_agg(jsonb_build_object('key', key, 'start', start_date, 'end', end_date,
      'label', label, 'archived', archived, 'champion',
      (select name from public.members where id = champion_id), 'snapshot', snapshot)
      order by start_date desc), '[]'::jsonb) from public.seasons)
  );
end $$;

-- حفظ الوسام مع الأيقونة والجائزة البسيطة
revoke all on function public.admin_save_badge(text, uuid, text, text, text, integer, uuid, integer, boolean) from public, anon, authenticated;
drop function if exists public.admin_save_badge(text, uuid, text, text, text, integer, uuid, integer, boolean);

create or replace function public.admin_save_badge(
  p_token text, p_id uuid, p_name text, p_symbol text, p_condition_type text,
  p_condition_value integer, p_condition_ref uuid, p_sort integer, p_active boolean,
  p_icon text, p_reward text
) returns uuid language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members; v uuid;
begin
  adm := public._admin(p_token);
  if p_name is null or btrim(p_name) = '' or p_condition_value is null or p_condition_value <= 0 then
    raise exception 'أكمل بيانات الوسام';
  end if;
  if p_condition_type not in ('category_count','task_count','sleep_early_days','food_healthy_days',
                             'challenge_count','total_points','highest_card') then
    raise exception 'نوع شرط الوسام غير صحيح';
  end if;
  if p_id is null then
    insert into badges(name, symbol, condition_type, condition_value, condition_ref, sort, active, icon, reward)
    values (btrim(p_name), coalesce(p_symbol, p_icon, '★'), p_condition_type, p_condition_value,
            p_condition_ref, coalesce(p_sort, 0), coalesce(p_active, true),
            coalesce(p_icon, 'Star'), coalesce(p_reward, '')) returning id into v;
  else
    update badges set name = btrim(p_name), symbol = coalesce(p_symbol, p_icon, '★'),
      condition_type = p_condition_type, condition_value = p_condition_value,
      condition_ref = p_condition_ref, sort = coalesce(p_sort, 0),
      active = coalesce(p_active, true), icon = coalesce(p_icon, 'Star'),
      reward = coalesce(p_reward, '')
    where id = p_id returning id into v;
  end if;
  return v;
end $$;
revoke all on function public.admin_save_badge(text, uuid, text, text, text, integer, uuid, integer, boolean, text, text) from public, anon, authenticated;
grant execute on function public.admin_save_badge(text, uuid, text, text, text, integer, uuid, integer, boolean, text, text) to anon;
