-- السماح للإدارة بحفظ مهام بنقاط سالبة (الأعمال السلبية)
create or replace function public.admin_save_task(p_token text, p_id uuid, p_category_id uuid, p_name text,
  p_points integer, p_sort integer, p_active boolean) returns uuid
language plpgsql security definer set search_path = public, pg_temp
as $$
declare adm public.members; v uuid;
begin
  adm := public._admin(p_token);
  if p_category_id is null or p_name is null or btrim(p_name) = '' then raise exception 'أكمل بيانات المهمة'; end if;
  if p_points is null or not (p_points between -1000 and 1000) then
    raise exception 'النقاط يجب أن تكون بين -1000 و 1000';
  end if;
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
