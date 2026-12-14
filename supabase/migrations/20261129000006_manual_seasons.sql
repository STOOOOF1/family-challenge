-- ?????? A: ????? ????? ??? (?? ????? ??????). ???? ????? ???? ????? ??? ??????.

-- 1) ????? ??????? ????????? ??????? (??? ??????? ?? ???? ?? ??? ??????? ??????)
insert into public.card_progress(member_id, season_key, lit_count)
select cp.member_id, '1448-5', cp.lit_count
from public.card_progress cp
where cp.season_key = '1448-????? ??????'
on conflict (member_id, season_key) do nothing;
delete from public.card_progress where season_key = '1448-????? ??????';
delete from public.seasons where key = '1448-????? ??????';

insert into public.card_progress(member_id, season_key, lit_count)
select cp.member_id, '1448-6', cp.lit_count
from public.card_progress cp
where cp.season_key = '1448-????? ??????'
on conflict (member_id, season_key) do nothing;
delete from public.card_progress where season_key = '1448-????? ??????';
delete from public.seasons where key = '1448-????? ??????';

insert into public.card_progress(member_id, season_key, lit_count)
select cp.member_id, '1448-7', cp.lit_count
from public.card_progress cp
where cp.season_key = '1448-???'
on conflict (member_id, season_key) do nothing;
delete from public.card_progress where season_key = '1448-???';
delete from public.seasons where key = '1448-???';

-- 2) ????? ?????? ????????? (?? ????) ??? ?? ?????? ????????
delete from public.card_progress where season_key = '1448-8';
delete from public.seasons where key = '1448-8';

-- 3) ????? ???? ????? ?????? ??? "???? ?????" ???? ???? ??? ????? ??? ???? (????? ??? ??????)
update public.seasons
set label = '?????? ???????', start_date = '2026-11-08', end_date = '2099-12-31',
    archived = false, champion_id = null, snapshot = null, updated_at = now()
where key = '1448-6';

-- ???? ???? ???? card_progress ??????? ?? ?????? ???????
insert into public.card_progress(member_id, season_key, lit_count)
select m.id, '1448-6', 0 from public.members m
on conflict (member_id, season_key) do nothing;

-- 4) _sync: ?? ???? ????? ???????? ?????? ??? ???? ???? ????????/??????? ??????? ????????
create or replace function public._sync(p_seasons jsonb) returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  s record; mem record; wk record; b record;
  lit integer; wk_pts integer; progress integer;
  new_badges jsonb := '[]'::jsonb;
  weekly_goal integer;
begin
  weekly_goal := coalesce((select (value->>'weekly_goal')::integer from public.settings where key = 'goals'), 1000);

  -- ?? ?????/?? ????? ??????? ?? ??????. ??????? ????? ???.

  -- ????? ???? ???? ???????? ?? ??? ?????? ??? ??????? ????????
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

  -- ??? ??????? ????????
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

-- 5) ???? ??????: ????? ?????? ?????? ???? ???? ???? (????)
create or replace function public.admin_start_new_season(p_token text, p_label text, p_start date)
returns jsonb
language plpgsql security definer set search_path = public, pg_temp
as $$
declare
  adm public.members;
  cur public.seasons;
  snap jsonb; champ uuid;
  new_key text;
  n integer;
begin
  adm := public._admin(p_token);
  if p_label is null or btrim(p_label) = '' then raise exception '??? ?????? ?????'; end if;
  if p_start is null then p_start := public._today(); end if;

  select * into cur from public.seasons where archived = false order by start_date desc limit 1;
  if not found then raise exception '?? ???? ???? ???'; end if;
  if p_start <= cur.start_date then raise exception '????? ????? ?????? ?????? ??? ?? ???? ??? ????? ?????? ??????'; end if;

  -- ????? ?????? ??????
  with totals as (
    select mb.id, mb.name, coalesce(sum(pl.delta), 0)::integer as pts
    from public.members mb
    left join public.point_log pl on pl.member_id = mb.id and pl.day between cur.start_date and (p_start - 1)
    where mb.active
    group by mb.id, mb.name
  ), ranked as (
    select t.*, 1 + (select count(*) from totals t2 where t2.pts > t.pts) as rnk from totals t
  )
  select jsonb_agg(jsonb_build_object('member_id', id, 'name', name, 'points', pts, 'rank', rnk)
                   order by pts desc, name),
         (select id from ranked order by pts desc, name limit 1)
  into snap, champ from ranked;

  update public.seasons
  set end_date = p_start - 1, archived = true, champion_id = champ,
      snapshot = coalesce(snap, '[]'::jsonb), updated_at = now()
  where key = cur.key;

  -- ????? ???? ???? ???
  new_key := 'manual-' || to_char(p_start, 'YYYYMMDD');
  n := 0;
  while exists(select 1 from public.seasons where key = new_key) loop
    n := n + 1; new_key := 'manual-' || to_char(p_start, 'YYYYMMDD') || '-' || n::text;
  end loop;

  insert into public.seasons(key, start_date, end_date, label, archived)
  values (new_key, p_start, '2099-12-31', btrim(p_label), false);

  insert into public.card_progress(member_id, season_key, lit_count)
  select m.id, new_key, 0 from public.members m
  on conflict (member_id, season_key) do nothing;

  return jsonb_build_object('ok', true, 'season_key', new_key);
end $$;

revoke all on function public.admin_start_new_season(text, text, date) from public, anon, authenticated;
grant execute on function public.admin_start_new_season(text, text, date) to anon;
