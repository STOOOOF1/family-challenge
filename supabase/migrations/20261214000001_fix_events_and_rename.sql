-- إصلاح الفعاليات وتغيير الأسماء: إضافة نوع الفعالية ورسائل عربية صحيحة

alter table public.seasonal_events
  add column if not exists event_type text not null default 'vote';

alter table public.seasonal_events drop constraint if exists seasonal_events_event_type_check;
alter table public.seasonal_events add constraint seasonal_events_event_type_check
  check (event_type in ('vote', 'info'));

update public.seasonal_events set event_type = 'vote' where event_type is null;

-- حفظ الفعالية: نوعها إما تصويت لعضو أو معلومة للعائلة
drop function if exists public.admin_save_event(text, uuid, text, text, integer, boolean);
create or replace function public.admin_save_event(
  p_token text, p_id uuid, p_title text, p_description text,
  p_sort integer, p_active boolean, p_event_type text default 'vote'
) returns uuid
language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members; v uuid; v_type text;
begin
  adm := public._admin(p_token);
  if p_title is null or btrim(p_title) = '' then raise exception 'اكتب عنوان الفعالية'; end if;
  v_type := case when p_event_type in ('vote', 'info') then p_event_type else 'vote' end;
  if p_id is null then
    insert into public.seasonal_events(title, description, sort, active, event_type)
    values (btrim(p_title), coalesce(btrim(p_description), ''), coalesce(p_sort, 0),
            coalesce(p_active, true), v_type)
    returning id into v;
  else
    update public.seasonal_events
      set title = btrim(p_title), description = coalesce(btrim(p_description), ''),
          sort = coalesce(p_sort, 0), active = coalesce(p_active, true), event_type = v_type
    where id = p_id returning id into v;
    if v is null then raise exception 'الفعالية غير موجودة'; end if;
  end if;
  return v;
end $$;

-- تصويت الأعضاء: صوت واحد لكل عضو في كل فعالية، ويمكن تغييره
create or replace function public.vote_season_event(p_token text, p_event_id uuid, p_nominee_id uuid)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare m public.members; e public.seasonal_events; n public.members;
begin
  m := public._auth(p_token);
  select * into e from public.seasonal_events where id = p_event_id and active = true;
  if not found then raise exception 'الفعالية غير موجودة أو موقوفة'; end if;
  select * into n from public.members where id = p_nominee_id and active = true;
  if not found then raise exception 'العضو المرشح غير موجود أو موقوف'; end if;
  insert into public.seasonal_event_votes(event_id, voter_id, nominee_id)
  values (p_event_id, m.id, p_nominee_id)
  on conflict (event_id, voter_id) do update
    set nominee_id = excluded.nominee_id, created_at = now();
  return jsonb_build_object('ok', true);
end $$;

-- تغيير اسم العضو من لوحة الإدارة
create or replace function public.admin_rename_member(p_token text, p_member_id uuid, p_name text)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members; target public.members;
begin
  adm := public._admin(p_token);
  if p_name is null or length(btrim(p_name)) < 2 then raise exception 'الاسم يجب أن يكون حرفين على الأقل'; end if;
  select * into target from public.members where id = p_member_id;
  if not found then raise exception 'العضو غير موجود'; end if;
  update public.members set name = btrim(p_name) where id = p_member_id;
  return jsonb_build_object('ok', true);
end $$;

-- لوحة العضو: إرسال نوع الفعالية مع العنوان والوصف والأصوات
create or replace function public.get_dashboard(p_token text, p_seasons jsonb default '[]'::jsonb, p_day date default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  m public.members; s record; new_badges jsonb; today date; d date; wk date;
  today_pts integer; week_pts integer; season_pts integer; daily_goal integer; weekly_goal integer;
  lit integer; podium jsonb; badges_json jsonb; just_json jsonb; cards_json jsonb;
  cats jsonb; sleeps jsonb; foods jsonb; challenges_json jsonb; reqs jsonb; logs jsonb;
  pending integer; members_json jsonb; events_json jsonb;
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

  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'name', name) order by name), '[]'::jsonb)
  into members_json from public.members where active;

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

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', e.id, 'title', e.title, 'description', e.description,
    'event_type', coalesce(e.event_type, 'vote'), 'sort', e.sort,
    'my_vote', (select v.nominee_id from public.seasonal_event_votes v where v.event_id = e.id and v.voter_id = m.id),
    'votes', (
      select coalesce(jsonb_agg(jsonb_build_object('member_id', mb.id, 'name', mb.name, 'votes', coalesce(vc.cnt, 0))
        order by coalesce(vc.cnt, 0) desc, mb.name), '[]'::jsonb)
      from public.members mb
      left join (
        select nominee_id, count(*)::integer as cnt from public.seasonal_event_votes
        where event_id = e.id group by nominee_id
      ) vc on vc.nominee_id = mb.id
      where mb.active
    )
  ) order by e.sort, e.created_at desc), '[]'::jsonb)
  into events_json
  from public.seasonal_events e
  where e.active;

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
    'pending_count', pending,
    'active_members', members_json,
    'season_events', events_json
  );
end $$;

-- لوحة الإدارة: إرسال نوع الفعالية مع بياناتها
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
      order by start_date desc), '[]'::jsonb) from public.seasons),
    'season_events', (select coalesce(jsonb_agg(jsonb_build_object(
      'id', id, 'title', title, 'description', description,
      'event_type', coalesce(event_type, 'vote'), 'sort', sort, 'active', active)
      order by sort, created_at desc), '[]'::jsonb) from public.seasonal_events)
  );
end $$;

revoke all on function public.admin_save_event(text, uuid, text, text, integer, boolean, text) from public, anon, authenticated;
grant execute on function public.admin_save_event(text, uuid, text, text, integer, boolean, text) to anon;

revoke all on function public.vote_season_event(text, uuid, uuid) from public, anon, authenticated;
grant execute on function public.vote_season_event(text, uuid, uuid) to anon;

revoke all on function public.admin_rename_member(text, uuid, text) from public, anon, authenticated;
grant execute on function public.admin_rename_member(text, uuid, text) to anon;

notify pgrst, 'reload schema';
