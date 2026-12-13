-- Online backup for the Student Directory app (the offline app at the top of this site).
-- Run once in Supabase > SQL Editor. Safe to run again.
-- The app encrypts every backup on the phone with your PIN / recovery code before uploading,
-- so the files stored here cannot be read without them. Only the portal admin can read or write.

insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values ('app-backups', 'app-backups', false, 52428800, array['application/json'])
on conflict (id) do update set public = false, file_size_limit = 52428800, allowed_mime_types = array['application/json'];

drop policy if exists "app backups read" on storage.objects;
drop policy if exists "app backups add" on storage.objects;
drop policy if exists "app backups change" on storage.objects;
drop policy if exists "app backups remove" on storage.objects;
create policy "app backups read" on storage.objects for select to authenticated
  using (bucket_id = 'app-backups' and public.is_admin());
create policy "app backups add" on storage.objects for insert to authenticated
  with check (bucket_id = 'app-backups' and public.is_admin());
create policy "app backups change" on storage.objects for update to authenticated
  using (bucket_id = 'app-backups' and public.is_admin()) with check (bucket_id = 'app-backups' and public.is_admin());
create policy "app backups remove" on storage.objects for delete to authenticated
  using (bucket_id = 'app-backups' and public.is_admin());
