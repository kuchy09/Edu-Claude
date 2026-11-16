-- What a student studies (curriculum, grade, subjects) is chosen at sign-up, stored on the
-- profile, and drives which books are recommended.

-- ── Profile columns ──────────────────────────────────────────────────────────
alter table public.profiles
  add column if not exists curriculum_id  int references public.curriculums(id)  on delete set null,
  add column if not exists grade_level_id int references public.grade_levels(id) on delete set null,
  add column if not exists subject_ids    int[] not null default '{}';

-- Always keep the selection consistent, however it was written (signup, app, SQL):
-- the grade must belong to the curriculum, subjects must belong to it (max 12), and the
-- older free-text columns used by the web prototype are kept in step.
create or replace function public.sanitize_profile_studies()
returns trigger
language plpgsql
set search_path = public, pg_temp
as $$
begin
  new.subject_ids := coalesce(new.subject_ids, '{}');

  if new.curriculum_id is null then
    new.grade_level_id := null;
    new.subject_ids := '{}';
    return new;
  end if;

  if new.grade_level_id is not null and not exists (
    select 1 from public.grade_levels g
    where g.id = new.grade_level_id and g.curriculum_id = new.curriculum_id
  ) then
    new.grade_level_id := null;
  end if;

  new.subject_ids := coalesce((
    select array_agg(x.id order by x.id)
    from (
      select s.id from public.subjects s
      where s.curriculum_id = new.curriculum_id and s.id = any(new.subject_ids)
      order by s.id
      limit 12
    ) x
  ), '{}');

  new.curriculum := (select c.name::text from public.curriculums c where c.id = new.curriculum_id);
  if new.grade_level_id is not null then
    new.education_level := (select g.name from public.grade_levels g where g.id = new.grade_level_id);
  end if;
  if cardinality(new.subject_ids) > 0 then
    new.subjects := (select string_agg(s.name, ', ' order by s.name)
                     from public.subjects s where s.id = any(new.subject_ids));
  end if;
  return new;
end;
$$;

drop trigger if exists sanitize_profile_studies on public.profiles;
create trigger sanitize_profile_studies
  before insert or update on public.profiles
  for each row execute function public.sanitize_profile_studies();

-- ── Signup: copy the selection from the sign-up metadata ─────────────────────
-- Bad or missing selection data must never block a signup, so it is parsed defensively.
create or replace function public.handle_new_user()
returns trigger
language plpgsql security definer
set search_path = public, pg_temp
as $$
declare
  meta       jsonb := coalesce(new.raw_user_meta_data, '{}'::jsonb);
  v_cur      int;
  v_grade    int;
  v_subjects int[] := '{}';
begin
  begin
    if meta ->> 'curriculum_id' ~ '^[0-9]{1,6}$' then
      v_cur := (meta ->> 'curriculum_id')::int;
    end if;
    if meta ->> 'grade_level_id' ~ '^[0-9]{1,6}$' then
      v_grade := (meta ->> 'grade_level_id')::int;
    end if;
    if jsonb_typeof(meta -> 'subject_ids') = 'array' then
      select coalesce(array_agg(distinct e::int), '{}') into v_subjects
      from jsonb_array_elements_text(meta -> 'subject_ids') e
      where e ~ '^[0-9]{1,6}$';
    end if;
    if v_cur is not null and not exists (select 1 from public.curriculums where id = v_cur) then
      v_cur := null;
    end if;
    if v_grade is not null and not exists (select 1 from public.grade_levels where id = v_grade) then
      v_grade := null;
    end if;
  exception when others then
    v_cur := null; v_grade := null; v_subjects := '{}';
  end;

  insert into public.profiles (id, full_name, email, role, curriculum_id, grade_level_id, subject_ids)
  values (
    new.id,
    nullif(trim(coalesce(meta ->> 'full_name', '')), ''),
    new.email,
    'student',
    v_cur,
    v_grade,
    coalesce(v_subjects, '{}')
  )
  on conflict (id) do nothing;
  return new;
end;
$$;
revoke all on function public.handle_new_user() from public, anon, authenticated;

-- ── Books for the signed-in student ──────────────────────────────────────────
-- Only books of the student's curriculum, of their grade (if chosen) and of their
-- subjects (if chosen). Best matches first. Runs with the caller's rights.
create or replace function public.recommended_books(p_limit int default 12)
returns table (
  id              uuid,
  title           text,
  publisher       text,
  cover_image_url text,
  category        text,
  subject_name    text,
  grade_name      text,
  match_score     int
)
language sql stable
set search_path = public, pg_temp
as $$
  select b.id,
         b.title::text,
         b.publisher::text,
         b.cover_image_url,
         b.category::text,
         s.name::text,
         g.name::text,
         ((case when me.grade_level_id is not null and b.grade_level_id = me.grade_level_id then 2 else 0 end)
          + (case when b.subject_id = any(me.subject_ids) then 1 else 0 end))::int as match_score
  from public.profiles me
  join public.grade_levels g on g.curriculum_id = me.curriculum_id
  join public.curriculum_books b on b.grade_level_id = g.id
  join public.subjects s on s.id = b.subject_id
  where me.id = auth.uid()
    and me.curriculum_id is not null
    and (me.grade_level_id is null or b.grade_level_id = me.grade_level_id)
    and (cardinality(me.subject_ids) = 0 or b.subject_id = any(me.subject_ids))
  order by match_score desc, b.is_kicd_approved desc, b.created_at desc
  limit least(greatest(coalesce(p_limit, 12), 1), 50);
$$;
revoke all on function public.recommended_books(int) from public, anon;
grant execute on function public.recommended_books(int) to authenticated;

-- ── Catalog data fix: the CBC Grade 10 Physics book was filed under Computer Science ──
insert into public.subjects (curriculum_id, name, code, department) values
  (1, 'Physics', 'CBC-PHY', 'Sciences'),
  (1, 'Chemistry', 'CBC-CHEM', 'Sciences'),
  (1, 'Biology', 'CBC-BIO', 'Sciences')
on conflict (code) do nothing;

update public.curriculum_books
set subject_id = (select id from public.subjects where code = 'CBC-PHY')
where id = '11111111-1111-4000-8000-000000000003'::uuid
  and exists (select 1 from public.subjects where code = 'CBC-PHY');
