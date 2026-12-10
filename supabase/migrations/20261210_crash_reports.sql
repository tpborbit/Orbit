-- Automatic crash reports from the iPad app (Settings › Data & privacy › Send crash reports automatically).
-- Anyone running the app may add a report; nobody can read them through the API (read them in the dashboard).
create table if not exists public.crash_reports (
  id bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  build text,
  os text,
  device text,
  report text not null check (length(report) <= 60000)
);
alter table public.crash_reports enable row level security;
drop policy if exists "anyone can send a crash report" on public.crash_reports;
create policy "anyone can send a crash report" on public.crash_reports
  for insert to anon, authenticated with check (true);
revoke all on public.crash_reports from anon, authenticated;
grant insert (build, os, device, report) on public.crash_reports to anon, authenticated;
