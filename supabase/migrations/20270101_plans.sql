-- The launch: anyone can make an account, and a plan gives room in Samut's cloud.
-- Run after 20261230_cloud_space.sql. Nothing already in the cloud is touched, and nobody loses anything.
-- * public.plans              what an account has bought, written only by the server function "plan"
-- * public.my_cloud_space()   20 GB with a plan or the cloud add-on, 20 GB for a year for the first testers, else 0
-- * private.on_auth_user()    a new account is let in at once (it waited for the admin before)

create table if not exists public.plans (
  user_id        uuid        not null references auth.users (id) on delete cascade,
  product        text        not null,
  -- Apple's number for this purchase: one purchase counts for one account. Going from Monthly to Yearly keeps it,
  -- so the row then changes its product
  original_id    text        not null primary key,
  expires_at     timestamptz,
  revoked        boolean     not null default false,
  sandbox        boolean     not null default false,
  checked_at     timestamptz not null default now()
);
create index if not exists plans_user on public.plans (user_id);
alter table public.plans enable row level security;
drop policy if exists "Users see their own plan" on public.plans;
create policy "Users see their own plan" on public.plans for select to authenticated using ((select auth.uid()) = user_id);
revoke insert, update, delete on public.plans from anon, authenticated;

-- room by plan. A plan that ended keeps its room 90 days (what is there can be read; new files wait on the device
-- after 16 days, Apple's time to try the card again)
create or replace function public.my_cloud_space()
returns table (used bigint, cap bigint)
language sql stable security definer
set search_path = ''
as $$
  select
    coalesce((select sum((o.metadata ->> 'size')::bigint) from storage.objects o
              where o.bucket_id = 'files' and o.name like auth.uid()::text || '/%'), 0)::bigint,
    coalesce(
      (select s.cap_bytes from public.cloud_space s where s.user_id = auth.uid()),
      case
        when exists (select 1 from public.plans p where p.user_id = auth.uid() and not p.revoked
                     and p.product in ('com.samutnotes.app.yearly', 'com.samutnotes.app.monthly', 'com.samutnotes.app.cloud.yearly')
                     and p.expires_at > now() - interval '16 days')
          then 20::bigint * 1024 * 1024 * 1024
        when exists (select 1 from auth.users u where u.id = auth.uid() and u.created_at < timestamptz '2026-12-27 00:00+07')
             and now() < timestamptz '2028-02-01 00:00+07'
          then 20::bigint * 1024 * 1024 * 1024
        else 0
      end)
$$;
revoke all on function public.my_cloud_space() from public, anon;
grant execute on function public.my_cloud_space() to authenticated;

create or replace function private.on_auth_user()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
begin
  if new.email_confirmed_at is not null then
    insert into public.access (user_id, email, status, decided_at)
    values (new.id, new.email, 'approved', now())
    on conflict (user_id) do nothing;
  end if;
  return new;
end;
$$;
