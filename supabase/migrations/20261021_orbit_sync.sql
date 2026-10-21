-- Orbit cloud sync: one row per synced record, private file storage.
-- Every user can only see and change their own data (Row Level Security).

create sequence if not exists public.records_rev_seq;

create table if not exists public.records (
  user_id    uuid        not null references auth.users (id) on delete cascade,
  tbl        text        not null,
  key        text        not null,
  data       jsonb,
  deleted    boolean     not null default false,
  rev        bigint      not null default nextval('public.records_rev_seq'),
  updated_at timestamptz not null default now(),
  primary key (user_id, tbl, key)
);

-- devices download "everything after revision N"
create index if not exists records_user_rev_idx on public.records (user_id, rev);

-- every write gets a new revision (the sync cursor) and timestamp
create or replace function public.records_bump()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.rev := nextval('public.records_rev_seq');
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists records_bump on public.records;
create trigger records_bump
before insert or update on public.records
for each row execute function public.records_bump();

alter table public.records enable row level security;

create policy "Users read their own records" on public.records
  for select to authenticated using ((select auth.uid()) = user_id);
create policy "Users add their own records" on public.records
  for insert to authenticated with check ((select auth.uid()) = user_id);
create policy "Users change their own records" on public.records
  for update to authenticated using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "Users remove their own records" on public.records
  for delete to authenticated using ((select auth.uid()) = user_id);

-- Private bucket for PDFs, images and recordings: files/<user id>/<file id>
insert into storage.buckets (id, name, public, file_size_limit)
values ('files', 'files', false, 52428800)
on conflict (id) do nothing;

create policy "Users read their own files" on storage.objects
  for select to authenticated
  using (bucket_id = 'files' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "Users upload their own files" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'files' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "Users replace their own files" on storage.objects
  for update to authenticated
  using (bucket_id = 'files' and (storage.foldername(name))[1] = (select auth.uid())::text)
  with check (bucket_id = 'files' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "Users delete their own files" on storage.objects
  for delete to authenticated
  using (bucket_id = 'files' and (storage.foldername(name))[1] = (select auth.uid())::text);
