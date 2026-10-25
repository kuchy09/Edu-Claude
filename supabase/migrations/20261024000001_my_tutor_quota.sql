-- Lets a signed-in user read their OWN monthly AI-tutor allowance (for the app's
-- home screen). check_tutor_quota itself stays restricted to the service role.
create or replace function public.my_tutor_quota()
returns table (
  tokens_used   bigint,
  tokens_limit  integer,
  is_over_limit boolean
)
language sql stable security definer
set search_path = public, pg_temp
as $$
  select * from public.check_tutor_quota(auth.uid());
$$;

revoke all on function public.my_tutor_quota() from public, anon;
grant execute on function public.my_tutor_quota() to authenticated;
