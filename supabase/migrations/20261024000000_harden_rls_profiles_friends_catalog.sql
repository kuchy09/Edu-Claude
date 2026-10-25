-- Row-level-security hardening.
--
-- Found while auditing the existing policies:
--   * profiles: anyone (even signed-out) could read every profile incl. email,
--     INSERT or UPDATE any row, and set their own role to 'admin'.
--   * friend_requests: anyone could read, create, change and delete any request.
--   * books / curriculum_books: any signed-in user could insert and edit the catalog.
--   * profiles were only created by client code; there was no signup trigger.

-- ── Helpers ──────────────────────────────────────────────────────────────────
create or replace function public.is_staff()
returns boolean
language sql stable security definer
set search_path = public, pg_temp
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role in ('admin', 'teacher', 'educator')
  );
$$;
revoke all on function public.is_staff() from public, anon;
grant execute on function public.is_staff() to authenticated, service_role;

-- Users can never change their own role; only the service role / DB owner can.
create or replace function public.protect_profile_role()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  if coalesce(auth.role(), '') = 'service_role' or current_user in ('postgres', 'supabase_admin') then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.role := 'student';
  elsif new.role is distinct from old.role then
    new.role := old.role;
  end if;
  return new;
end;
$$;

drop trigger if exists protect_profile_role on public.profiles;
create trigger protect_profile_role
  before insert or update on public.profiles
  for each row execute function public.protect_profile_role();

-- ── Profiles ─────────────────────────────────────────────────────────────────
drop policy if exists "Public profiles are viewable by everyone." on public.profiles;
drop policy if exists "Users can insert their own profile." on public.profiles;
drop policy if exists "Users can update own profile." on public.profiles;

create policy "Signed-in users can view profiles" on public.profiles
  for select to authenticated using (true);
create policy "Users can insert own profile" on public.profiles
  for insert to authenticated with check (auth.uid() = id);
create policy "Users can update own profile" on public.profiles
  for update to authenticated using (auth.uid() = id) with check (auth.uid() = id);

-- Create the profile automatically at signup (always a student; the role is never
-- taken from user-supplied metadata).
create or replace function public.handle_new_user()
returns trigger
language plpgsql security definer
set search_path = public, pg_temp
as $$
begin
  insert into public.profiles (id, full_name, email, role)
  values (
    new.id,
    nullif(trim(coalesce(new.raw_user_meta_data ->> 'full_name', '')), ''),
    new.email,
    'student'
  )
  on conflict (id) do nothing;
  return new;
end;
$$;
revoke all on function public.handle_new_user() from public, anon, authenticated;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- Backfill profiles for existing accounts that never got one.
insert into public.profiles (id, full_name, email, role)
select u.id,
       nullif(trim(coalesce(u.raw_user_meta_data ->> 'full_name', '')), ''),
       u.email,
       'student'
from auth.users u
where not exists (select 1 from public.profiles p where p.id = u.id);

-- Remove demo profiles that an earlier migration seeded (they have no auth user).
delete from public.profiles p
where p.id::text like 'e2b4f681-3c99-4781-b519-86f3801230%'
  and not exists (select 1 from auth.users u where u.id = p.id);

-- ── Friend requests ──────────────────────────────────────────────────────────
drop policy if exists "Users can view relevant friend requests." on public.friend_requests;
drop policy if exists "Users can send friend requests." on public.friend_requests;
drop policy if exists "Users can update friend requests." on public.friend_requests;
drop policy if exists "Users can delete friend requests." on public.friend_requests;

create policy "View own friend requests" on public.friend_requests
  for select to authenticated
  using (auth.uid()::text in (sender_id, receiver_id));
create policy "Send friend requests as yourself" on public.friend_requests
  for insert to authenticated
  with check (auth.uid()::text = sender_id and sender_id <> receiver_id and status = 'pending');
create policy "Receiver answers a pending request" on public.friend_requests
  for update to authenticated
  using (auth.uid()::text = receiver_id and status = 'pending')
  with check (auth.uid()::text = receiver_id and status in ('accepted', 'declined'));
create policy "Sender cancels a pending request" on public.friend_requests
  for update to authenticated
  using (auth.uid()::text = sender_id and status = 'pending')
  with check (auth.uid()::text = sender_id and status = 'cancelled');
create policy "Delete own friend requests" on public.friend_requests
  for delete to authenticated
  using (auth.uid()::text in (sender_id, receiver_id));

-- Only the status can change; who the request is between cannot be rewritten.
revoke update on public.friend_requests from anon, authenticated;
grant update (status, updated_at) on public.friend_requests to authenticated;

-- ── Catalogs: staff only may write ───────────────────────────────────────────
drop policy if exists "Authenticated users can insert books" on public.books;
drop policy if exists "Authenticated users can update books" on public.books;
create policy "Staff can insert books" on public.books
  for insert to authenticated with check (public.is_staff());
create policy "Staff can update books" on public.books
  for update to authenticated using (public.is_staff()) with check (public.is_staff());

drop policy if exists "Authenticated users can insert curriculum_books" on public.curriculum_books;
drop policy if exists "Authenticated users can update curriculum_books" on public.curriculum_books;
create policy "Staff can insert curriculum_books" on public.curriculum_books
  for insert to authenticated with check (public.is_staff());
create policy "Staff can update curriculum_books" on public.curriculum_books
  for update to authenticated using (public.is_staff()) with check (public.is_staff());
