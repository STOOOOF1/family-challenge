create or replace function public.setup_state() returns jsonb
language sql security definer set search_path = public, pg_temp
as $$
  select jsonb_build_object('setup_needed', not exists (select 1 from public.members));
$$;

revoke all on function public.setup_state() from public, anon, authenticated;
grant execute on function public.setup_state() to anon;
