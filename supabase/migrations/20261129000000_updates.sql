-- تحديثات 29 نوفمبر 2026: أعمال سلبية، جدولة المهام، اعتماد المرفوض، أرقام/عرض أفضل

alter table public.tasks drop constraint if exists tasks_points_check;
alter table public.tasks add constraint tasks_points_check check (points between -1000 and 1000);

create table public.task_days (
  task_id uuid not null references public.tasks(id) on delete cascade,
  day date not null,
  primary key (task_id, day)
);
create table public.task_tw (
  task_id uuid not null references public.tasks(id) on delete cascade,
  week_start date not null,
  primary key (task_id, week_start)
);
alter table public.task_days enable row level security;
alter table public.task_tw enable row level security;
revoke all on all tables in schema public from anon, authenticated;

create or replace function public.admin_set_task_schedule(
  p_token text, p_task_id uuid, p_mode text, p_day date, p_week_start date
) returns jsonb language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members;
begin
  adm := public._admin(p_token);
  if p_mode not in ('always','day','week') then raise exception 'نوع التحديد غير صحيح'; end if;
  delete from public.task_days where task_id = p_task_id;
  delete from public.task_tw where task_id = p_task_id;
  if p_mode = 'day' then
    if p_day is null then raise exception 'اختر اليوم'; end if;
    insert into public.task_days(task_id, day) values (p_task_id, p_day);
  elsif p_mode = 'week' then
    if p_week_start is null then raise exception 'اختر الأسبوع'; end if;
    insert into public.task_tw(task_id, week_start) values (p_task_id, p_week_start);
  end if;
  return jsonb_build_object('ok', true);
end $$;
drop function if exists public.get_dashboard(text, jsonb);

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
    'id', b.id, 'name', b.name, 'symbol', b.symbol, 'condition_type', b.condition_type,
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
    'name', nb.value->>'name', 'symbol', nb.value->>'symbol'))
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

-- ---------------------------------------------------------- لوحة الإدارة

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
      'condition_ref', condition_ref, 'sort', sort, 'active', active) order by sort), '[]'::jsonb) from public.badges),
    'seasons', (select coalesce(jsonb_agg(jsonb_build_object('key', key, 'start', start_date, 'end', end_date,
      'label', label, 'archived', archived, 'champion',
      (select name from public.members where id = champion_id), 'snapshot', snapshot)
      order by start_date desc), '[]'::jsonb) from public.seasons)
  );
end $$;

-- ----------------------------------------------------------- دورة الإنجاز

create or replace function public.submit_request(p_token text, p_kind text, p_ref_id uuid, p_day date default null)
returns jsonb language plpgsql security definer set search_path = public, pg_temp
as $$
declare m public.members; d date; pts integer;
begin
  m := public._auth(p_token);
  d := coalesce(p_day, public._today());
  if d > public._today() or d < public._today() - 3 then
    raise exception 'يمكن تسجيل إنجاز اليوم أو آخر 3 أيام فقط';
  end if;
  if p_kind not in ('task','sleep','food','challenge') or p_ref_id is null then
    raise exception 'اختر إنجازًا صحيحًا';
  end if;

  if p_kind = 'task' then
    select points into pts from public.tasks where id = p_ref_id and active;
    if pts is not null and (
      exists (select 1 from public.task_days td where td.task_id = p_ref_id)
      or exists (select 1 from public.task_tw tw where tw.task_id = p_ref_id)
    ) and not (
      exists (select 1 from public.task_days td where td.task_id = p_ref_id and td.day = d)
      or exists (select 1 from public.task_tw tw where tw.task_id = p_ref_id and tw.week_start = d - (extract(dow from d)::integer))
    ) then pts := null; end if;
  elsif p_kind = 'sleep' then
    select points into pts from public.sleep_levels where id = p_ref_id and active;
  elsif p_kind = 'food' then
    select points into pts from public.food_levels where id = p_ref_id and active;
  else
    select points into pts from public.challenges where id = p_ref_id and active;
    if pts is not null and exists (select 1 from public.challenge_days where day = d)
       and not exists (select 1 from public.challenge_days where day = d and challenge_id = p_ref_id) then
      pts := null;
    end if;
  end if;
  if pts is null then raise exception 'هذا العنصر غير متاح لهذا اليوم'; end if;

  begin
    insert into public.requests(member_id, kind, ref_id, day, points)
    values (m.id, p_kind, p_ref_id, d, pts);
  exception when unique_violation then
    raise exception 'تم تسجيل هذا العنصر لهذا اليوم مسبقًا';
  end;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.review_request(p_token text, p_request_id uuid, p_approve boolean, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members; r public.requests; label text;
begin
  adm := public._admin(p_token);
  select * into r from public.requests where id = p_request_id;
  if not found then raise exception 'الطلب غير موجود'; end if;
  if r.status not in ('pending','rejected') then raise exception 'تمت مراجعة هذا الطلب مسبقًا'; end if;
  if not p_approve and r.status = 'rejected' then raise exception 'الطلب مرفوض مسبقًا'; end if;
  label := public._item_label(r.kind, r.ref_id);

  if p_approve then
    update public.requests set status = 'approved', reviewed_at = now(), reviewed_by = adm.id, reason = null
    where id = r.id;
    insert into public.point_log(member_id, day, delta, reason, kind, request_id, created_by)
    values (r.member_id, r.day, r.points, 'اعتماد: ' || label, 'request_add', r.id, adm.id);
  else
    if p_reason is null or btrim(p_reason) = '' then
      raise exception 'سبب الرفض مطلوب';
    end if;
    update public.requests set status = 'rejected', reviewed_at = now(), reviewed_by = adm.id, reason = btrim(p_reason)
    where id = r.id;
    insert into public.point_log(member_id, day, delta, reason, kind, request_id, created_by)
    values (r.member_id, r.day, 0, 'رفض: ' || btrim(p_reason), 'reject', r.id, adm.id);
  end if;
  return jsonb_build_object('ok', true);
end $$;
revoke all on function public.admin_set_task_schedule(text, uuid, text, date, date) from public, anon, authenticated;
grant execute on function public.admin_set_task_schedule(text, uuid, text, date, date) to anon;
grant execute on function public.get_dashboard(text, jsonb, date) to anon;

insert into public.categories(name, sort) values ('أعمال سلبية', 6)
on conflict (name) do update set active = true;

insert into public.tasks(category_id, name, points, sort)
select c.id, v.name, v.points, v.sort
from public.categories c
join (values
  ('إهمال الحفظ وعدم مراجعته', -30, 1),
  ('سبّ أو كلمة سيئة', -40, 2),
  ('رفع الصوت', -25, 3),
  ('تجاهل طلباتي', -20, 4)
) as v(name, points, sort) on true
where c.name = 'أعمال سلبية'
  and not exists (select 1 from public.tasks t where t.category_id = c.id and t.name = v.name);
