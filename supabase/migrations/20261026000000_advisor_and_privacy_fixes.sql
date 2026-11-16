-- Fixes from the Supabase security advisor plus two privacy gaps found in the audit.

-- 1. RAG search function: pin the search_path (the vector operators live in `extensions`).
alter function public.match_book_content_chunks(extensions.vector, double precision, integer, uuid, integer, integer)
  set search_path = public, extensions, pg_temp;

-- 2. Platform helper (RLS auto-enable event trigger, present on hosted Supabase) must not be
--    callable through the API. Guarded so the migration also runs on a plain PostgreSQL.
do $$
begin
  if to_regprocedure('public.rls_auto_enable()') is not null then
    execute 'revoke all on function public.rls_auto_enable() from public, anon, authenticated';
  end if;
end $$;

-- 3. messages: only signed-in users may read or post. Anonymous visitors could read every
--    message together with the author's email address.
drop policy if exists "Users can view all messages." on public.messages;
drop policy if exists "Users can insert their own messages." on public.messages;
create policy "Signed-in users can read messages" on public.messages
  for select to authenticated using (true);
create policy "Users can insert own messages" on public.messages
  for insert to authenticated with check (auth.uid() = user_id);

-- 4. Textbook text chunks (RAG source material) are not for anonymous download.
drop policy if exists "Public read access for book_content_chunks" on public.book_content_chunks;
create policy "Signed-in users can read book_content_chunks" on public.book_content_chunks
  for select to authenticated using (true);
