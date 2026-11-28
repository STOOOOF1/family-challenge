-- تحدي العائلة — المخطط الكامل
create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------- الجداول
create table public.members (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  pin_hash text not null,
  is_admin boolean not null default false,
  active boolean not null default true,
  failed_attempts integer not null default 0,
  locked_until timestamptz,
  created_at timestamptz not null default now()
);

create table public.sessions (
  token text primary key,
  member_id uuid not null references public.members(id) on delete cascade,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null
);
create index sessions_member_idx on public.sessions(member_id);

create table public.categories (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  sort integer not null default 0,
  active boolean not null default true
);

create table public.tasks (
  id uuid primary key default gen_random_uuid(),
  category_id uuid not null references public.categories(id) on delete cascade,
  name text not null,
  points integer not null default 0 check (points >= 0),
  sort integer not null default 0,
  active boolean not null default true
);
create index tasks_category_idx on public.tasks(category_id);

create table public.sleep_levels (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  points integer not null default 0 check (points >= 0),
  cutoff_time time,
  sort integer not null default 0,
  active boolean not null default true
);

create table public.food_levels (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  points integer not null default 0 check (points >= 0),
  cutoff_time time,
  sort integer not null default 0,
  active boolean not null default true
);

create table public.challenges (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  description text not null default '',
  points integer not null default 0 check (points >= 0),
  sort integer not null default 0,
  active boolean not null default true
);

create table public.challenge_days (
  challenge_id uuid not null references public.challenges(id) on delete cascade,
  day date not null,
  primary key (challenge_id, day)
);

create table public.requests (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.members(id) on delete cascade,
  kind text not null check (kind in ('task','sleep','food','challenge')),
  ref_id uuid not null,
  day date not null,
  points integer not null default 0,
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reason text,
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  reviewed_by uuid references public.members(id)
);
create unique index requests_task_unique on public.requests(member_id, ref_id, day) where kind = 'task';
create unique index requests_daily_unique on public.requests(member_id, kind, day) where kind in ('sleep','food');
create unique index requests_challenge_unique on public.requests(member_id, ref_id, day) where kind = 'challenge';
create index requests_status_idx on public.requests(status);
create index requests_member_idx on public.requests(member_id, day);

create table public.point_log (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.members(id) on delete cascade,
  day date not null,
  delta integer not null,
  reason text not null,
  kind text not null check (kind in ('request_add','manual_add','manual_deduct','reject')),
  request_id uuid references public.requests(id) on delete set null,
  created_by uuid references public.members(id),
  created_at timestamptz not null default now()
);
create index point_log_member_day_idx on public.point_log(member_id, day);

create table public.settings (
  key text primary key,
  value jsonb not null
);

create table public.card_rewards (
  position integer primary key check (position between 1 and 4),
  name text not null,
  reward text not null
);

create table public.badges (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  symbol text not null default '★',
  condition_type text not null check (condition_type in
    ('category_count','task_count','sleep_early_days','food_healthy_days','challenge_count','total_points','highest_card')),
  condition_value integer not null check (condition_value > 0),
  condition_ref uuid,
  sort integer not null default 0,
  active boolean not null default true
);

create table public.member_badges (
  member_id uuid not null references public.members(id) on delete cascade,
  badge_id uuid not null references public.badges(id) on delete cascade,
  unlocked_at timestamptz not null default now(),
  primary key (member_id, badge_id)
);

create table public.seasons (
  key text primary key,
  start_date date not null,
  end_date date not null,
  label text not null,
  archived boolean not null default false,
  champion_id uuid references public.members(id),
  snapshot jsonb,
  updated_at timestamptz not null default now()
);

create table public.card_progress (
  member_id uuid not null references public.members(id) on delete cascade,
  season_key text not null references public.seasons(key) on delete cascade,
  lit_count integer not null default 0 check (lit_count between 0 and 4),
  updated_at timestamptz not null default now(),
  primary key (member_id, season_key)
);

-- ------------------------------------------------------------ الأمان/RLS
alter table public.members enable row level security;
alter table public.sessions enable row level security;
alter table public.categories enable row level security;
alter table public.tasks enable row level security;
alter table public.sleep_levels enable row level security;
alter table public.food_levels enable row level security;
alter table public.challenges enable row level security;
alter table public.challenge_days enable row level security;
alter table public.requests enable row level security;
alter table public.point_log enable row level security;
alter table public.settings enable row level security;
alter table public.card_rewards enable row level security;
alter table public.badges enable row level security;
alter table public.member_badges enable row level security;
alter table public.seasons enable row level security;
alter table public.card_progress enable row level security;

revoke all on all tables in schema public from anon, authenticated;

-- ----------------------------------------------------------- دوال مساعدة
create or replace function public._today() returns date
language sql stable
as $$ select (now() at time zone 'Asia/Riyadh')::date $$;

create or replace function public._auth(p_token text) returns public.members
language plpgsql security definer set search_path = public, pg_temp
as $$
declare m public.members;
begin
  if p_token is null or p_token = '' then
    raise exception 'يرجى تسجيل الدخول' using errcode = '42501';
  end if;
  select mb.* into m
  from public.sessions s join public.members mb on mb.id = s.member_id
  where s.token = p_token and s.expires_at > now();
  if not found then
    raise exception 'انتهت الجلسة، سجّل الدخول من جديد' using errcode = '42501';
  end if;
  if not m.active then
    raise exception 'تم إيقاف هذا الحساب' using errcode = '42501';
  end if;
  return m;
end $$;

create or replace function public._admin(p_token text) returns public.members
language plpgsql security definer set search_path = public, pg_temp
as $$
declare m public.members;
begin
  m := public._auth(p_token);
  if not m.is_admin then
    raise exception 'هذه العملية مخصصة للإدارة فقط' using errcode = '42501';
  end if;
  return m;
end $$;

create or replace function public._item_label(p_kind text, p_ref_id uuid) returns text
language sql stable set search_path = public, pg_temp
as $$
  select case p_kind
    when 'task' then coalesce((select name from public.tasks where id = p_ref_id), 'مهمة')
    when 'challenge' then coalesce((select title from public.challenges where id = p_ref_id), 'تحدٍ')
    when 'sleep' then coalesce((select name from public.sleep_levels where id = p_ref_id), 'نوم')
    when 'food' then coalesce((select name from public.food_levels where id = p_ref_id), 'أكل')
    else p_kind end
$$;

-- ---------------------------------------------------------------- الدخول
create or replace function public.setup_admin(p_name text, p_pin text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  if exists (select 1 from public.members) then
    raise exception 'تم إنشاء حساب الإدارة مسبقًا';
  end if;
  if p_name is null or length(btrim(p_name)) < 2 then
    raise exception 'اكتب اسمًا صحيحًا';
  end if;
  if p_pin is null or p_pin !~ '^[0-9]{4}$' then
    raise exception 'الرقم السري يجب أن يكون 4 أرقام';
  end if;
  insert into public.members(name, pin_hash, is_admin, active)
  values (btrim(p_name), extensions.crypt(p_pin, extensions.gen_salt('bf')), true, true);
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.login(p_name text, p_pin text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare m public.members; token text;
begin
  if p_name is null or p_pin is null then
    raise exception 'أدخل الاسم والرقم السري';
  end if;
  select * into m from public.members where name = btrim(p_name);
  if not found then
    raise exception 'الاسم أو الرقم السري غير صحيح';
  end if;
  if m.locked_until is not null and m.locked_until > now() then
    raise exception 'الحساب مقفل 15 دقيقة بعد محاولات خاطئة';
  end if;
  if not m.active then
    raise exception 'تم إيقاف هذا الحساب';
  end if;
  if extensions.crypt(p_pin, m.pin_hash) is distinct from m.pin_hash then
    update public.members
    set failed_attempts = failed_attempts + 1,
        locked_until = case when failed_attempts + 1 >= 5
                            then now() + interval '15 minutes' else locked_until end
    where id = m.id;
    raise exception 'الاسم أو الرقم السري غير صحيح';
  end if;
  update public.members set failed_attempts = 0, locked_until = null where id = m.id;
  delete from public.sessions where member_id = m.id and expires_at <= now();
  token := encode(extensions.gen_random_bytes(32), 'hex');
  insert into public.sessions(token, member_id, expires_at)
  values (token, m.id, now() + interval '90 days');
  return jsonb_build_object('token', token, 'member', jsonb_build_object(
    'id', m.id, 'name', m.name, 'is_admin', m.is_admin));
end $$;

create or replace function public.logout(p_token text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
begin
  delete from public.sessions where token = p_token;
  return jsonb_build_object('ok', true);
end $$;

-- ---------------------------------------------------- مزامنة المواسم/البطاقات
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
create or replace function public.get_dashboard(p_token text, p_seasons jsonb default '[]'::jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  m public.members; s record; new_badges jsonb; today date; wk date;
  today_pts integer; week_pts integer; season_pts integer; daily_goal integer; weekly_goal integer;
  lit integer; podium jsonb; badges_json jsonb; just_json jsonb; cards_json jsonb;
  cats jsonb; sleeps jsonb; foods jsonb; challenges_json jsonb; reqs jsonb; logs jsonb;
  pending integer;
begin
  m := public._auth(p_token);
  new_badges := public._sync(p_seasons);
  today := public._today();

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
     from public.tasks t where t.category_id = c.id and t.active)) order by c.sort), '[]'::jsonb)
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
        'sort', t.sort, 'active', t.active) order by t.sort), '[]'::jsonb)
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
  if r.status <> 'pending' then raise exception 'تمت مراجعة هذا الطلب مسبقًا'; end if;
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

create or replace function public.approve_all(p_token text, p_member_id uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members; r record; n integer := 0;
begin
  adm := public._admin(p_token);
  for r in select id from public.requests where member_id = p_member_id and status = 'pending' loop
    perform public.review_request(p_token, r.id, true, null);
    n := n + 1;
  end loop;
  return jsonb_build_object('ok', true, 'count', n);
end $$;

create or replace function public.manual_points(p_token text, p_member_id uuid, p_delta integer,
  p_reason text, p_day date default null) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members; d date;
begin
  adm := public._admin(p_token);
  if p_delta is null or p_delta = 0 then raise exception 'اكتب قيمة صحيحة غير صفر'; end if;
  if p_reason is null or btrim(p_reason) = '' then raise exception 'السبب مطلوب للإضافة أو الخصم'; end if;
  d := coalesce(p_day, public._today());
  if d > public._today() then raise exception 'لا يمكن تعديل نقاط يوم في المستقبل'; end if;
  if not exists (select 1 from public.members where id = p_member_id) then raise exception 'العضو غير موجود'; end if;
  insert into public.point_log(member_id, day, delta, reason, kind, created_by)
  values (p_member_id, d, p_delta, btrim(p_reason),
          case when p_delta > 0 then 'manual_add' else 'manual_deduct' end, adm.id);
  return jsonb_build_object('ok', true);
end $$;

-- --------------------------------------------------------- إدارة المحتوى
create or replace function public.admin_save_category(p_token text, p_id uuid, p_name text,
  p_sort integer, p_active boolean) returns uuid
language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members; v uuid;
begin
  adm := public._admin(p_token);
  if p_name is null or btrim(p_name) = '' then raise exception 'اسم التصنيف مطلوب'; end if;
  if p_id is null then
    insert into public.categories(name, sort, active) values (btrim(p_name), coalesce(p_sort, 0), coalesce(p_active, true))
    on conflict (name) do update set sort = excluded.sort, active = excluded.active returning id into v;
  else
    update public.categories set name = btrim(p_name), sort = coalesce(p_sort, 0), active = coalesce(p_active, true)
    where id = p_id returning id into v;
  end if;
  return v;
end $$;

create or replace function public.admin_save_task(p_token text, p_id uuid, p_category_id uuid, p_name text,
  p_points integer, p_sort integer, p_active boolean) returns uuid
language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members; v uuid;
begin
  adm := public._admin(p_token);
  if p_category_id is null or p_name is null or btrim(p_name) = '' then raise exception 'أكمل بيانات المهمة'; end if;
  if p_points is null or p_points < 0 then raise exception 'النقاط يجب أن تكون صفرًا أو أكثر'; end if;
  if p_id is null then
    insert into public.tasks(category_id, name, points, sort, active)
    values (p_category_id, btrim(p_name), p_points, coalesce(p_sort, 0), coalesce(p_active, true)) returning id into v;
  else
    update public.tasks set category_id = p_category_id, name = btrim(p_name), points = p_points,
      sort = coalesce(p_sort, 0), active = coalesce(p_active, true)
    where id = p_id returning id into v;
  end if;
  return v;
end $$;

create or replace function public.admin_save_level(p_token text, p_kind text, p_id uuid, p_name text,
  p_points integer, p_cutoff time, p_sort integer, p_active boolean) returns uuid
language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members; v uuid;
begin
  adm := public._admin(p_token);
  if p_kind not in ('sleep','food') then raise exception 'نوع المستوى غير صحيح'; end if;
  if p_name is null or btrim(p_name) = '' or p_points is null or p_points < 0 then raise exception 'أكمل بيانات المستوى'; end if;
  if p_kind = 'sleep' then
    if p_id is null then
      insert into sleep_levels(name, points, cutoff_time, sort, active)
      values (btrim(p_name), p_points, p_cutoff, coalesce(p_sort, 0), coalesce(p_active, true)) returning id into v;
    else
      update sleep_levels set name = btrim(p_name), points = p_points, cutoff_time = p_cutoff,
        sort = coalesce(p_sort, 0), active = coalesce(p_active, true) where id = p_id returning id into v;
    end if;
  else
    if p_id is null then
      insert into food_levels(name, points, cutoff_time, sort, active)
      values (btrim(p_name), p_points, p_cutoff, coalesce(p_sort, 0), coalesce(p_active, true)) returning id into v;
    else
      update food_levels set name = btrim(p_name), points = p_points, cutoff_time = p_cutoff,
        sort = coalesce(p_sort, 0), active = coalesce(p_active, true) where id = p_id returning id into v;
    end if;
  end if;
  return v;
end $$;

create or replace function public.admin_save_challenge(p_token text, p_id uuid, p_title text,
  p_description text, p_points integer, p_sort integer, p_active boolean) returns uuid
language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members; v uuid;
begin
  adm := public._admin(p_token);
  if p_title is null or btrim(p_title) = '' or p_points is null or p_points < 0 then raise exception 'أكمل بيانات التحدي'; end if;
  if p_id is null then
    insert into challenges(title, description, points, sort, active)
    values (btrim(p_title), coalesce(p_description, ''), p_points, coalesce(p_sort, 0), coalesce(p_active, true))
    returning id into v;
  else
    update challenges set title = btrim(p_title), description = coalesce(p_description, ''), points = p_points,
      sort = coalesce(p_sort, 0), active = coalesce(p_active, true) where id = p_id returning id into v;
  end if;
  return v;
end $$;

create or replace function public.admin_set_challenge_day(p_token text, p_challenge_id uuid,
  p_day date, p_enabled boolean) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members;
begin
  adm := public._admin(p_token);
  if p_enabled then
    insert into challenge_days(challenge_id, day) values (p_challenge_id, p_day)
    on conflict do nothing;
  else
    delete from challenge_days where challenge_id = p_challenge_id and day = p_day;
  end if;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.admin_save_setting(p_token text, p_key text, p_value jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members;
begin
  adm := public._admin(p_token);
  if p_key is null or p_value is null then raise exception 'بيانات غير صحيحة'; end if;
  insert into settings(key, value) values (p_key, p_value)
  on conflict (key) do update set value = excluded.value;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.admin_save_card_reward(p_token text, p_position integer, p_reward text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members;
begin
  adm := public._admin(p_token);
  if p_position is null or p_position not between 1 and 4 then raise exception 'موضع البطاقة غير صحيح'; end if;
  insert into card_rewards(position, name, reward)
  values (p_position, (select name from card_rewards where position = p_position), coalesce(p_reward, ''))
  on conflict (position) do update set reward = coalesce(excluded.reward, '');
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.admin_save_badge(p_token text, p_id uuid, p_name text, p_symbol text,
  p_condition_type text, p_condition_value integer, p_condition_ref uuid, p_sort integer, p_active boolean) returns uuid
language plpgsql security definer set search_path = public, pg_temp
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
    insert into badges(name, symbol, condition_type, condition_value, condition_ref, sort, active)
    values (btrim(p_name), coalesce(p_symbol, '★'), p_condition_type, p_condition_value,
            p_condition_ref, coalesce(p_sort, 0), coalesce(p_active, true)) returning id into v;
  else
    update badges set name = btrim(p_name), symbol = coalesce(p_symbol, '★'), condition_type = p_condition_type,
      condition_value = p_condition_value, condition_ref = p_condition_ref,
      sort = coalesce(p_sort, 0), active = coalesce(p_active, true)
    where id = p_id returning id into v;
  end if;
  return v;
end $$;

create or replace function public.admin_delete_badge(p_token text, p_id uuid) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members;
begin
  adm := public._admin(p_token);
  update badges set active = false where id = p_id;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.admin_add_member(p_token text, p_name text, p_pin text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members;
begin
  adm := public._admin(p_token);
  if p_name is null or length(btrim(p_name)) < 2 then raise exception 'اسم العضو قصير'; end if;
  if p_pin is null or p_pin !~ '^[0-9]{4}$' then raise exception 'الرقم السري يجب أن يكون 4 أرقام'; end if;
  insert into members(name, pin_hash, is_admin, active)
  values (btrim(p_name), extensions.crypt(p_pin, extensions.gen_salt('bf')), false, true);
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.admin_toggle_member(p_token text, p_member_id uuid, p_active boolean) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members; target public.members;
begin
  adm := public._admin(p_token);
  select * into target from members where id = p_member_id;
  if not found then raise exception 'العضو غير موجود'; end if;
  if target.is_admin and not p_active then raise exception 'لا يمكن إيقاف حساب الإدارة'; end if;
  update members set active = p_active where id = p_member_id;
  return jsonb_build_object('ok', true);
end $$;

create or replace function public.admin_reset_pin(p_token text, p_member_id uuid, p_pin text) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members;
begin
  adm := public._admin(p_token);
  if p_pin is null or p_pin !~ '^[0-9]{4}$' then raise exception 'الرقم السري يجب أن يكون 4 أرقام'; end if;
  update members set pin_hash = extensions.crypt(p_pin, extensions.gen_salt('bf')),
    failed_attempts = 0, locked_until = null where id = p_member_id;
  delete from sessions where member_id = p_member_id;
  return jsonb_build_object('ok', true);
end $$;

-- --------------------------------------------------- الصلاحيات على الدوال
revoke all on all functions in schema public from public, anon, authenticated;
grant usage on schema public to anon, authenticated;
grant execute on function public.setup_admin(text, text) to anon;
grant execute on function public.login(text, text) to anon;
grant execute on function public.logout(text) to anon;
grant execute on function public.get_dashboard(text, jsonb) to anon;
grant execute on function public.get_admin_data(text) to anon;
grant execute on function public.submit_request(text, text, uuid, date) to anon;
grant execute on function public.review_request(text, uuid, boolean, text) to anon;
grant execute on function public.approve_all(text, uuid) to anon;
grant execute on function public.manual_points(text, uuid, integer, text, date) to anon;
grant execute on function public.admin_save_category(text, uuid, text, integer, boolean) to anon;
grant execute on function public.admin_save_task(text, uuid, uuid, text, integer, integer, boolean) to anon;
grant execute on function public.admin_save_level(text, text, uuid, text, integer, time, integer, boolean) to anon;
grant execute on function public.admin_save_challenge(text, uuid, text, text, integer, integer, boolean) to anon;
grant execute on function public.admin_set_challenge_day(text, uuid, date, boolean) to anon;
grant execute on function public.admin_save_setting(text, text, jsonb) to anon;
grant execute on function public.admin_save_card_reward(text, integer, text) to anon;
grant execute on function public.admin_save_badge(text, uuid, text, text, text, integer, uuid, integer, boolean) to anon;
grant execute on function public.admin_delete_badge(text, uuid) to anon;
grant execute on function public.admin_add_member(text, text, text) to anon;
grant execute on function public.admin_toggle_member(text, uuid, boolean) to anon;
grant execute on function public.admin_reset_pin(text, uuid, text) to anon;

-- ------------------------------------------------------------ بيانات أولية
insert into public.settings(key, value) values
  ('goals', '{"daily_goal":150,"weekly_goal":1000}'::jsonb);

insert into public.card_rewards(position, name, reward) values
  (1, 'الخشبية', 'اختيار عشاء يوم الجمعة'),
  (2, 'الفضية', 'ساعة إضافية في وقت الترفيه'),
  (3, 'الذهبية', 'اختيار مكان طلعة العائلة'),
  (4, 'الألماسية', 'مكافأة كبرى تحددها الإدارة');

insert into public.categories(name, sort) values
  ('دينية', 1), ('صحية', 2), ('ثقافية', 3), ('عائلية', 4), ('أخرى', 5);

insert into public.tasks(category_id, name, points, sort)
select c.id, t.name, t.points, t.sort
from public.categories c
join (values
  ('دينية', 'الصلوات في وقتها', 40, 1),
  ('دينية', 'ورد القرآن', 30, 2),
  ('دينية', 'أذكار الصباح والمساء', 25, 3),
  ('صحية', 'تنظيف الأسنان', 25, 1),
  ('صحية', 'ترك الحلويات', 35, 2),
  ('صحية', 'المشي 30 دقيقة', 40, 3),
  ('ثقافية', 'قراءة 20 دقيقة', 35, 1),
  ('ثقافية', 'تعلّم مهارة', 40, 2),
  ('ثقافية', 'تقليل الشاشات', 30, 3),
  ('عائلية', 'المساعدة في البيت', 35, 1),
  ('عائلية', 'جلسة عائلية بلا جوالات', 40, 2),
  ('أخرى', 'مهمة من الإدارة', 20, 1)
) as t(cat, name, points, sort) on c.name = t.cat;

insert into public.sleep_levels(name, points, cutoff_time, sort) values
  ('مبكر', 50, '22:00', 1),
  ('متوسط', 30, '00:00', 2),
  ('متأخر', 10, '02:00', 3);

insert into public.food_levels(name, points, cutoff_time, sort) values
  ('صحي', 50, null, 1),
  ('مقبول', 30, null, 2),
  ('وجبات سريعة', 10, null, 3);

insert into public.challenges(title, description, points, sort) values
  ('الاستيقاظ للفجر وعدم العودة للنوم', 'استيقظ للفجر واستمر مستيقظًا', 150, 1),
  ('يوم بلا شاشات', 'لا جوالات بعد العصر حتى النوم', 120, 2),
  ('إكمال ورد القرآن كاملًا', 'ختم ورد اليوم دون تأخير', 130, 3);

insert into public.badges(name, symbol, condition_type, condition_value, condition_ref, sort) values
  ('القلب العامر', '♥', 'category_count', 30, (select id from categories where name = 'دينية'), 1),
  ('المثابر', '✦', 'task_count', 20, (select id from tasks where name = 'الصلوات في وقتها' limit 1), 2),
  ('النوم الهادئ', '☾', 'sleep_early_days', 10, null, 3),
  ('الصحة أولًا', '✿', 'food_healthy_days', 10, null, 4),
  ('المتحدي', '⚡', 'challenge_count', 5, null, 5),
  ('ألف نقطة', '★', 'total_points', 1000, null, 6),
  ('حامل الذهب', '◆', 'highest_card', 3, null, 7);
