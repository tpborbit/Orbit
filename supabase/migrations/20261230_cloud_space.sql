-- Room in Samut's cloud: 20 GB of files for each account (PDFs, pictures, recordings).
-- * public.cloud_space        an account with another size than the 20 GB (none needs a row)
-- * public.my_cloud_space()   what the app shows in Settings › Sync & backup
-- * uploads                   refused by the database once an account is full; reading and deleting always work
-- Nothing already in the cloud is touched.

create table if not exists public.cloud_space (
  user_id   uuid   primary key references auth.users (id) on delete cascade,
  cap_bytes bigint not null check (cap_bytes >= 0)
);
alter table public.cloud_space enable row level security; -- no policies: only the functions below read it

create or replace function public.my_cloud_space()
returns table (used bigint, cap bigint)
language sql stable security definer
set search_path = ''
as $$
  select
    coalesce((select sum((o.metadata ->> 'size')::bigint) from storage.objects o
              where o.bucket_id = 'files' and o.name like auth.uid()::text || '/%'), 0)::bigint,
    coalesce((select s.cap_bytes from public.cloud_space s where s.user_id = auth.uid()), 20::bigint * 1024 * 1024 * 1024)
$$;
revoke all on function public.my_cloud_space() from public, anon;
grant execute on function public.my_cloud_space() to authenticated;

create or replace function public.cloud_has_room()
returns boolean
language sql stable security definer
set search_path = ''
as $$ select s.used < s.cap from public.my_cloud_space() s $$;
revoke all on function public.cloud_has_room() from public, anon;
grant execute on function public.cloud_has_room() to authenticated;

drop policy if exists "Approved users upload their own files" on storage.objects;
create policy "Approved users upload their own files" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'files' and (storage.foldername(name))[1] = (select auth.uid())::text
              and (select public.is_approved()) and (select public.cloud_has_room()));

drop policy if exists "Approved users replace their own files" on storage.objects;
create policy "Approved users replace their own files" on storage.objects
  for update to authenticated
  using (bucket_id = 'files' and (storage.foldername(name))[1] = (select auth.uid())::text and (select public.is_approved()))
  with check (bucket_id = 'files' and (storage.foldername(name))[1] = (select auth.uid())::text
              and (select public.is_approved()) and (select public.cloud_has_room()));
