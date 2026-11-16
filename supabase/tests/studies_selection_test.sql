-- Sign-up selection (curriculum / grade / subjects) and book recommendations.
-- Run after all migrations: psql -v ON_ERROR_STOP=1 -f supabase/tests/studies_selection_test.sql
\set ON_ERROR_STOP on
begin;
create temp table results(name text, ok boolean);
grant all on results to anon, authenticated;

create function pg_temp.id_of(kind text, nm text) returns int language sql as $$
  select case kind
    when 'cur'   then (select id from public.curriculums where name::text = nm)
    when 'grade' then (select id from public.grade_levels where name = nm)
    else (select id from public.subjects where code = nm) end
$$;
create function pg_temp.as_user(uid uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', format('{"sub":"%s","role":"authenticated"}', uid), true);
end $$;

insert into auth.users (id, email, raw_user_meta_data) values
  -- 1. valid selection (KCSE, Form 4, Physics + Maths, plus a junk id and a non-number)
  ('bbbbbbbb-0000-0000-0000-000000000001', 'k@x.test', jsonb_build_object(
     'full_name', 'Kamau',
     'curriculum_id', pg_temp.id_of('cur', 'KCSE'),
     'grade_level_id', pg_temp.id_of('grade', 'Form 4 (KCSE 8-4-4 Candidate)'),
     'subject_ids', jsonb_build_array(pg_temp.id_of('sub', 'KCSE-232'), pg_temp.id_of('sub', 'KCSE-121'), 99999, 'x'))),
  -- 2. a grade and subject from another curriculum are dropped
  ('bbbbbbbb-0000-0000-0000-000000000002', 'c@x.test', jsonb_build_object(
     'curriculum_id', pg_temp.id_of('cur', 'CBC'),
     'grade_level_id', pg_temp.id_of('grade', 'Form 4 (KCSE 8-4-4 Candidate)'),
     'subject_ids', jsonb_build_array(pg_temp.id_of('sub', 'KCSE-232')))),
  -- 3. garbage metadata never blocks signup
  ('bbbbbbbb-0000-0000-0000-000000000003', 'g@x.test', '{"curriculum_id":"abc","grade_level_id":{"a":1},"subject_ids":"not an array"}'),
  -- 4. non-existent curriculum
  ('bbbbbbbb-0000-0000-0000-000000000004', 'n@x.test', '{"curriculum_id":9999,"grade_level_id":9999,"subject_ids":[1,2]}'),
  -- 5. CBC Grade 9, no subjects chosen
  ('bbbbbbbb-0000-0000-0000-000000000005', 'g9@x.test', jsonb_build_object(
     'curriculum_id', pg_temp.id_of('cur', 'CBC'),
     'grade_level_id', pg_temp.id_of('grade', 'Grade 9 (Junior School)'))),
  -- 6. nothing chosen
  ('bbbbbbbb-0000-0000-0000-000000000006', 'none@x.test', '{}'),
  -- 7. CBC Grade 10 senior + CBC Physics
  ('bbbbbbbb-0000-0000-0000-000000000007', 'p@x.test', jsonb_build_object(
     'curriculum_id', pg_temp.id_of('cur', 'CBC'),
     'grade_level_id', pg_temp.id_of('grade', 'Grade 10 (Senior School)'),
     'subject_ids', jsonb_build_array(pg_temp.id_of('sub', 'CBC-PHY')))),
  -- 8. CBC Grade 1: a valid selection, but the catalog has no Grade 1 books
  ('bbbbbbbb-0000-0000-0000-000000000008', 'g1@x.test', jsonb_build_object(
     'curriculum_id', pg_temp.id_of('cur', 'CBC'),
     'grade_level_id', pg_temp.id_of('grade', 'Grade 1')));

insert into results select 'valid selection is stored and junk subjects are dropped',
  (select curriculum_id = pg_temp.id_of('cur','KCSE')
      and grade_level_id = pg_temp.id_of('grade','Form 4 (KCSE 8-4-4 Candidate)')
      and subject_ids = array[pg_temp.id_of('sub','KCSE-121'), pg_temp.id_of('sub','KCSE-232')]::int[]
   from public.profiles where id = 'bbbbbbbb-0000-0000-0000-000000000001');
insert into results select 'older text columns are kept in step',
  (select curriculum = 'KCSE' and education_level like 'Form 4%' and subjects like '%Physics%'
   from public.profiles where id = 'bbbbbbbb-0000-0000-0000-000000000001');
insert into results select 'a grade or subject from another curriculum is rejected',
  (select curriculum_id = pg_temp.id_of('cur','CBC') and grade_level_id is null and subject_ids = '{}'
   from public.profiles where id = 'bbbbbbbb-0000-0000-0000-000000000002');
insert into results select 'garbage metadata still creates a profile with no selection',
  (select curriculum_id is null and grade_level_id is null and subject_ids = '{}'
   from public.profiles where id = 'bbbbbbbb-0000-0000-0000-000000000003');
insert into results select 'unknown curriculum/grade ids are ignored',
  (select curriculum_id is null and grade_level_id is null and subject_ids = '{}'
   from public.profiles where id = 'bbbbbbbb-0000-0000-0000-000000000004');
insert into results select 'the CBC Physics book now has a Physics subject',
  (select s.code = 'CBC-PHY' from public.curriculum_books b join public.subjects s on s.id = b.subject_id
   where b.id = '11111111-1111-4000-8000-000000000003');

-- recommendations (as each signed-in student)
set local role authenticated;
select pg_temp.as_user('bbbbbbbb-0000-0000-0000-000000000001');
insert into results select 'KCSE Form 4 Physics+Maths sees exactly the 2 KCSE Form 4 books',
  (select count(*) = 2 and bool_and(grade_name like 'Form 4%') from public.recommended_books());
select pg_temp.as_user('bbbbbbbb-0000-0000-0000-000000000005');
insert into results select 'CBC Grade 9 (any subject) sees only Grade 9 CBC books',
  (select count(*) = 2 and bool_and(grade_name like 'Grade 9%') from public.recommended_books());
select pg_temp.as_user('bbbbbbbb-0000-0000-0000-000000000007');
insert into results select 'CBC Grade 10 Physics sees only the CBC Physics book',
  (select count(*) = 1 and min(title) like '%Physics%' from public.recommended_books());
select pg_temp.as_user('bbbbbbbb-0000-0000-0000-000000000006');
insert into results select 'no selection means no recommendations (nothing unrelated)',
  (select count(*) = 0 from public.recommended_books());
select pg_temp.as_user('bbbbbbbb-0000-0000-0000-000000000002');
insert into results select 'a curriculum chosen without a grade shows that curriculum only (3 CBC books)',
  (select count(*) = 3 and bool_and(grade_name not like 'Form%') from public.recommended_books());
select pg_temp.as_user('bbbbbbbb-0000-0000-0000-000000000008');
insert into results select 'a grade with no books gives none (never unrelated books)',
  (select count(*) = 0 from public.recommended_books());

-- a student can change their own selection; the trigger still cleans it
select pg_temp.as_user('bbbbbbbb-0000-0000-0000-000000000005');
update public.profiles set subject_ids = array[pg_temp.id_of('sub','CBC-MATH'), pg_temp.id_of('sub','KCSE-232'), 4]
  where id = 'bbbbbbbb-0000-0000-0000-000000000005';
insert into results select 'editing keeps only subjects of the same curriculum',
  (select subject_ids = array[1,4]::int[] from public.profiles where id = 'bbbbbbbb-0000-0000-0000-000000000005');
insert into results select 'after choosing Maths + Integrated Science, both Grade 9 books still match',
  (select count(*) = 2 from public.recommended_books());
update public.profiles set subject_ids = array[pg_temp.id_of('sub','CBC-MATH')] where id = 'bbbbbbbb-0000-0000-0000-000000000005';
insert into results select 'choosing only Maths narrows the list to the Maths book',
  (select count(*) = 1 and min(subject_name) = 'Mathematics' from public.recommended_books());
reset role;

-- anonymous visitors cannot call it
set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);
do $$ begin
  begin perform public.recommended_books();
    insert into results values ('anon cannot call recommended_books', false);
  exception when insufficient_privilege then insert into results values ('anon cannot call recommended_books', true); end;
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
