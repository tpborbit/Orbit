-- Settings › Account › Delete my account (Apple asks for it inside the app). The app removes the account's files
-- through the Storage API first; this removes the account, and with it every record and its access row (cascade).
create or replace function public.delete_my_account()
returns void
language plpgsql security definer
set search_path = ''
as $$
declare me uuid := auth.uid();
begin
  if me is null then raise exception 'Not signed in'; end if;
  if public.is_admin() then raise exception 'The admin account can''t be deleted from the app'; end if;
  if exists (select 1 from storage.objects where bucket_id = 'files' and (storage.foldername(name))[1] = me::text) then
    raise exception 'Some files are still there. Please try again';
  end if;
  delete from auth.users where id = me;
end
$$;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
