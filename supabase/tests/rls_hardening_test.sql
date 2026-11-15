-- Behavioural test for 20261024000000_harden_rls_profiles_friends_catalog.sql.
-- Run against a scratch database after applying all migrations:
--   psql -v ON_ERROR_STOP=1 -f supabase/tests/rls_hardening_test.sql
-- Needs Supabase's `auth` schema (auth.users, auth.uid(), auth.role()) and roles.
\set ON_ERROR_STOP on
begin;
create temp table results(name text, ok boolean);
grant all on results to anon, authenticated;

-- fixtures (as owner)
insert into auth.users (id, email, raw_user_meta_data) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'a@x.test', '{"full_name":"Amina"}'),
  ('aaaaaaaa-0000-0000-0000-000000000002', 'b@x.test', '{"full_name":"Brian","role":"admin"}'),
  ('aaaaaaaa-0000-0000-0000-000000000003', 'c@x.test', '{}');
insert into public.profiles (id, role) values ('aaaaaaaa-0000-0000-0000-000000000003', 'admin') on conflict (id) do update set role='admin';
insert into public.messages (content, user_id, user_email) values ('hello', 'aaaaaaaa-0000-0000-0000-000000000001', 'a@x.test');
insert into public.book_content_chunks (book_id, page_number, content_text)
  select id, 1, 'chunk' from public.curriculum_books limit 1;

create function pg_temp.as_user(uid text) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claim.sub', uid, true);
  perform set_config('request.jwt.claim.role', 'authenticated', true);
end $$;

-- 1. signup trigger created profiles, ignoring role in user metadata
insert into results select 'signup trigger makes a student even if metadata says admin',
  (select role = 'student' and full_name = 'Brian' from public.profiles where id = 'aaaaaaaa-0000-0000-0000-000000000002');

-- 2. anon can read nothing and write nothing
set local role anon;
select set_config('request.jwt.claim.role', 'anon', true);
select set_config('request.jwt.claim.sub', '', true);
insert into results select 'anon cannot read profiles', (select count(*) = 0 from public.profiles);
do $$ declare n int; begin
  update public.profiles set full_name = 'hacked'; get diagnostics n = row_count;
  insert into results values ('anon cannot update profiles', n = 0);
end $$;
do $$ begin
  begin insert into public.profiles (id, role) values (gen_random_uuid(), 'admin');
    insert into results values ('anon cannot insert profiles', false);
  exception when insufficient_privilege then insert into results values ('anon cannot insert profiles', true); end;
end $$;
insert into results select 'anon cannot read messages', (select count(*) = 0 from public.messages);
insert into results select 'anon cannot read textbook chunks', (select count(*) = 0 from public.book_content_chunks);
insert into results select 'anon can still browse the catalog', (select count(*) > 0 from public.curriculum_books);
reset role;

-- 3. signed-in user A
set local role authenticated;
select pg_temp.as_user('aaaaaaaa-0000-0000-0000-000000000001');
insert into results select 'user can read other profiles', (select count(*) >= 3 from public.profiles);
do $$ declare n int; begin
  update public.profiles set full_name = 'x' where id = 'aaaaaaaa-0000-0000-0000-000000000002'; get diagnostics n = row_count;
  insert into results values ('user cannot edit someone else''s profile', n = 0);
end $$;
update public.profiles set full_name = 'Amina K', role = 'admin' where id = 'aaaaaaaa-0000-0000-0000-000000000001';
insert into results select 'user can edit own name but role stays student',
  (select full_name = 'Amina K' and role = 'student' from public.profiles where id = 'aaaaaaaa-0000-0000-0000-000000000001');
do $$ begin
  begin insert into public.profiles (id) values ('aaaaaaaa-0000-0000-0000-0000000000ff');
    insert into results values ('user cannot insert a profile for another id', false);
  exception when insufficient_privilege then insert into results values ('user cannot insert a profile for another id', true); end;
end $$;

insert into results select 'signed-in user can read messages and chunks',
  (select count(*) > 0 from public.messages) and (select count(*) > 0 from public.book_content_chunks);

-- 4. friend requests
do $$ begin
  begin insert into public.friend_requests (sender_id, receiver_id) values ('aaaaaaaa-0000-0000-0000-000000000002', 'aaaaaaaa-0000-0000-0000-000000000001');
    insert into results values ('cannot send a request as someone else', false);
  exception when insufficient_privilege then insert into results values ('cannot send a request as someone else', true); end;
end $$;
insert into public.friend_requests (sender_id, receiver_id) values ('aaaaaaaa-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000002');
do $$ declare n int; begin
  begin
    update public.friend_requests set status = 'accepted' where sender_id = 'aaaaaaaa-0000-0000-0000-000000000001'; get diagnostics n = row_count;
    insert into results values ('sender cannot accept their own request', n = 0);
  exception when insufficient_privilege then insert into results values ('sender cannot accept their own request', true); end;
end $$;
do $$ begin
  begin update public.friend_requests set receiver_id = 'aaaaaaaa-0000-0000-0000-000000000003';
    insert into results values ('cannot rewrite request participants', false);
  exception when insufficient_privilege then insert into results values ('cannot rewrite request participants', true); end;
end $$;
select pg_temp.as_user('aaaaaaaa-0000-0000-0000-000000000003');
insert into results select 'stranger cannot see others'' requests', (select count(*) = 0 from public.friend_requests);
select pg_temp.as_user('aaaaaaaa-0000-0000-0000-000000000002');
do $$ declare n int; begin
  update public.friend_requests set status = 'accepted' where receiver_id = 'aaaaaaaa-0000-0000-0000-000000000002'; get diagnostics n = row_count;
  insert into results values ('receiver can accept', n = 1);
end $$;

-- 5. catalogs
select pg_temp.as_user('aaaaaaaa-0000-0000-0000-000000000001');
do $$ begin
  begin insert into public.books (id, title, author) values (gen_random_uuid(), 'x', 'x');
    insert into results values ('student cannot add books', false);
  exception when insufficient_privilege then insert into results values ('student cannot add books', true); end;
end $$;
select pg_temp.as_user('aaaaaaaa-0000-0000-0000-000000000003');
do $$ begin
  begin insert into public.books (id, title, author) values (gen_random_uuid(), 'Official', 'Staff');
    insert into results values ('admin can add books', true);
  exception when others then insert into results values ('admin can add books', false); end;
end $$;
reset role;

select name, case when ok then 'PASS' else 'FAIL' end as result from results order by ok, name;
do $$
begin
  if exists (select 1 from results where not coalesce(ok, false)) then
    raise exception 'SQL tests failed: % check(s)', (select count(*) from results where not coalesce(ok, false));
  end if;
end $$;
rollback;
