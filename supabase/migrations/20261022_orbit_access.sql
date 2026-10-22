-- Orbit is invite-only: a new account waits until an admin approves it.
-- * public.app_admins     emails that approve requests (and are approved automatically)
-- * public.access         one row per confirmed account: pending / approved / denied
-- * records + files       readable/writable only by approved accounts (enforced by the database)
-- * new request           emails the admins through Resend (API key kept in Supabase Vault as 'resend_api_key')

create extension if not exists pg_net;

create schema if not exists private;
revoke all on schema private from public, anon, authenticated;

create table if not exists public.app_admins (
  email text primary key
);
alter table public.app_admins enable row level security; -- no policies: not readable from the app
insert into public.app_admins (email) values ('tatchtapong.b@gmail.com') on conflict do nothing;

create table if not exists public.access (
  user_id      uuid        primary key references auth.users (id) on delete cascade,
  email        text,
  status       text        not null default 'pending' check (status in ('pending', 'approved', 'denied')),
  token        uuid        not null unique default gen_random_uuid(),
  requested_at timestamptz not null default now(),
  decided_at   timestamptz
);
alter table public.access enable row level security;
create policy "Users see their own access" on public.access
  for select to authenticated using ((select auth.uid()) = user_id);
-- no insert/update/delete policies: only the functions below change it

-- ---------------------------------------------------------------- helpers
create or replace function public.is_approved()
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (select 1 from public.access a where a.user_id = auth.uid() and a.status = 'approved')
$$;

create or replace function public.is_admin()
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (
    select 1 from auth.users u join public.app_admins ad on lower(ad.email) = lower(u.email)
    where u.id = auth.uid() and u.email_confirmed_at is not null
  )
$$;

-- ---------------------------------------------------------------- new accounts
-- A request is made once the email is confirmed (email sign-up) or straight away (Google/Apple/magic link).
create or replace function private.on_auth_user()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  if new.email_confirmed_at is not null then
    insert into public.access (user_id, email, status, decided_at)
    select new.id, new.email,
           case when exists (select 1 from public.app_admins ad where lower(ad.email) = lower(new.email)) then 'approved' else 'pending' end,
           case when exists (select 1 from public.app_admins ad where lower(ad.email) = lower(new.email)) then now() end
    on conflict (user_id) do nothing;
  end if;
  return new;
end;
$$;

drop trigger if exists orbit_access_request on auth.users;
create trigger orbit_access_request
after insert or update of email_confirmed_at on auth.users
for each row execute function private.on_auth_user();

-- existing accounts: admins approved, everyone else pending
insert into public.access (user_id, email, status, decided_at)
select u.id, u.email,
       case when exists (select 1 from public.app_admins ad where lower(ad.email) = lower(u.email)) then 'approved' else 'pending' end,
       case when exists (select 1 from public.app_admins ad where lower(ad.email) = lower(u.email)) then now() end
from auth.users u
where u.email_confirmed_at is not null
on conflict (user_id) do nothing;

-- ---------------------------------------------------------------- email to admins
create or replace function private.notify_admins()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
declare
  api_key text;
  admins  jsonb;
  link    text := 'https://orbit-app-pb-e2c0.vercel.app/#/approve?t=' || new.token::text;
  who     text := coalesce(new.email, 'Someone');
begin
  if new.status <> 'pending' then return new; end if;
  select decrypted_secret into api_key from vault.decrypted_secrets where name = 'resend_api_key' limit 1;
  select jsonb_agg(email) into admins from public.app_admins;
  if api_key is null or admins is null then return new; end if;
  perform net.http_post(
    url     := 'https://api.resend.com/emails',
    headers := jsonb_build_object('Authorization', 'Bearer ' || api_key, 'Content-Type', 'application/json'),
    body    := jsonb_build_object(
      'from', 'Orbit <onboarding@resend.dev>',
      'to', admins,
      'subject', 'Orbit: ' || who || ' wants to join',
      'html',
        '<div style="font-family:-apple-system,Segoe UI,sans-serif;font-size:15px;line-height:1.5">'
        || '<p><b>' || replace(replace(who, '<', '&lt;'), '>', '&gt;') || '</b> created an Orbit account and is waiting for your approval.</p>'
        || '<p><a href="' || link || '" style="display:inline-block;background:#0a84ff;color:#fff;padding:10px 18px;border-radius:10px;text-decoration:none">Review request</a></p>'
        || '<p style="color:#888;font-size:13px">The link opens Orbit; sign in as the admin to approve or decline.</p></div>'
    )
  );
  return new;
exception when others then
  return new; -- never block a sign-up because the email failed
end;
$$;

drop trigger if exists orbit_access_notify on public.access;
create trigger orbit_access_notify
after insert on public.access
for each row execute function private.notify_admins();

-- ---------------------------------------------------------------- admin actions
create or replace function public.access_requests()
returns table (user_id uuid, email text, status text, token uuid, requested_at timestamptz, decided_at timestamptz)
language plpgsql stable security definer
set search_path = ''
as $$
begin
  if not public.is_admin() then raise exception 'Only the Orbit admin can see requests'; end if;
  return query select a.user_id, a.email, a.status, a.token, a.requested_at, a.decided_at
               from public.access a order by (a.status = 'pending') desc, a.requested_at desc;
end;
$$;

create or replace function public.review_access(t uuid, approve boolean)
returns text
language plpgsql security definer
set search_path = ''
as $$
declare r public.access;
begin
  if not public.is_admin() then raise exception 'Only the Orbit admin can approve requests'; end if;
  update public.access set status = case when approve then 'approved' else 'denied' end, decided_at = now()
  where token = t returning * into r;
  if r.user_id is null then raise exception 'Request not found'; end if;
  return r.status;
end;
$$;

revoke execute on function public.is_approved(), public.is_admin(), public.access_requests(), public.review_access(uuid, boolean) from public, anon;
grant execute on function public.is_approved(), public.is_admin(), public.access_requests(), public.review_access(uuid, boolean) to authenticated;

-- ---------------------------------------------------------------- only approved accounts reach data
drop policy if exists "Users read their own records" on public.records;
drop policy if exists "Users add their own records" on public.records;
drop policy if exists "Users change their own records" on public.records;
drop policy if exists "Users remove their own records" on public.records;
create policy "Approved users read their own records" on public.records
  for select to authenticated using ((select auth.uid()) = user_id and (select public.is_approved()));
create policy "Approved users add their own records" on public.records
  for insert to authenticated with check ((select auth.uid()) = user_id and (select public.is_approved()));
create policy "Approved users change their own records" on public.records
  for update to authenticated
  using ((select auth.uid()) = user_id and (select public.is_approved()))
  with check ((select auth.uid()) = user_id and (select public.is_approved()));
create policy "Approved users remove their own records" on public.records
  for delete to authenticated using ((select auth.uid()) = user_id and (select public.is_approved()));

drop policy if exists "Users read their own files" on storage.objects;
drop policy if exists "Users upload their own files" on storage.objects;
drop policy if exists "Users replace their own files" on storage.objects;
drop policy if exists "Users delete their own files" on storage.objects;
create policy "Approved users read their own files" on storage.objects
  for select to authenticated
  using (bucket_id = 'files' and (storage.foldername(name))[1] = (select auth.uid())::text and (select public.is_approved()));
create policy "Approved users upload their own files" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'files' and (storage.foldername(name))[1] = (select auth.uid())::text and (select public.is_approved()));
create policy "Approved users replace their own files" on storage.objects
  for update to authenticated
  using (bucket_id = 'files' and (storage.foldername(name))[1] = (select auth.uid())::text and (select public.is_approved()))
  with check (bucket_id = 'files' and (storage.foldername(name))[1] = (select auth.uid())::text and (select public.is_approved()));
create policy "Approved users delete their own files" on storage.objects
  for delete to authenticated
  using (bucket_id = 'files' and (storage.foldername(name))[1] = (select auth.uid())::text and (select public.is_approved()));
