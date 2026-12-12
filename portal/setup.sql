-- Munawar Institute portal: database setup (v0.2). Run in Supabase > SQL Editor. Safe to run again.

create extension if not exists pgcrypto with schema extensions;

-- people who can log in (admin, teachers; students later)
create table if not exists public.profiles(
  id uuid primary key references auth.users(id) on delete cascade,
  login text unique not null,
  name text not null default '',
  role text not null default 'pending' check (role in ('admin','teacher','student','pending')),
  active boolean not null default true,
  created_at timestamptz not null default now());

create table if not exists public.classes(
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  created_at timestamptz not null default now());

create table if not exists public.teacher_classes(
  teacher_id uuid not null references public.profiles(id) on delete cascade,
  class_id uuid not null references public.classes(id) on delete cascade,
  primary key (teacher_id, class_id));

create table if not exists public.students(
  id uuid primary key default gen_random_uuid(),
  name text not null,
  class_id uuid references public.classes(id) on delete set null,
  active boolean not null default true,
  created_at timestamptz not null default now());

-- one row per student per day; no row = not marked
create table if not exists public.attendance(
  date date not null,
  student_id uuid not null references public.students(id) on delete cascade,
  class_id uuid not null references public.classes(id) on delete cascade,
  status text not null check (status in ('p','a')),
  marked_by uuid references public.profiles(id) on delete set null,
  updated_at timestamptz not null default now(),
  primary key (date, student_id));

-- helpers used by the access rules
create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from profiles where id = auth.uid() and role = 'admin' and active) $$;

create or replace function public.teaches(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from teacher_classes tc join profiles p on p.id = tc.teacher_id
    where tc.teacher_id = auth.uid() and tc.class_id = c and p.role = 'teacher' and p.active) $$;

create or replace function public.has_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from profiles where role = 'admin') $$;

-- every new login gets a profile; the very first one becomes the admin, later ones wait for the admin
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into profiles(id, login, name, role) values (
    new.id,
    lower(coalesce(new.raw_user_meta_data->>'login', split_part(new.email, '@', 1))),
    coalesce(new.raw_user_meta_data->>'name', ''),
    case when exists(select 1 from profiles where role = 'admin') then 'pending' else 'admin' end);
  return new;
end $$;
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- lets the admin set a new password for a teacher
create or replace function public.admin_set_password(uid uuid, pass text) returns void
language plpgsql security definer set search_path = public, extensions as $$
begin
  if not is_admin() then raise exception 'Only the admin can do this'; end if;
  if length(coalesce(pass, '')) < 6 then raise exception 'Password must be at least 6 characters'; end if;
  update auth.users set encrypted_password = crypt(pass, gen_salt('bf')), updated_at = now() where id = uid;
end $$;

-- access rules
alter table public.profiles enable row level security;
alter table public.classes enable row level security;
alter table public.teacher_classes enable row level security;
alter table public.students enable row level security;
alter table public.attendance enable row level security;

drop policy if exists "see self or admin" on public.profiles;
drop policy if exists "admin edits" on public.profiles;
create policy "see self or admin" on public.profiles for select to authenticated using (id = auth.uid() or is_admin());
create policy "admin edits" on public.profiles for update to authenticated using (is_admin()) with check (is_admin());

drop policy if exists "see own classes" on public.classes;
drop policy if exists "admin manages" on public.classes;
create policy "see own classes" on public.classes for select to authenticated using (is_admin() or teaches(id));
create policy "admin manages" on public.classes for all to authenticated using (is_admin()) with check (is_admin());

drop policy if exists "see own links" on public.teacher_classes;
drop policy if exists "admin manages" on public.teacher_classes;
create policy "see own links" on public.teacher_classes for select to authenticated using (is_admin() or teacher_id = auth.uid());
create policy "admin manages" on public.teacher_classes for all to authenticated using (is_admin()) with check (is_admin());

drop policy if exists "see own students" on public.students;
drop policy if exists "admin manages" on public.students;
create policy "see own students" on public.students for select to authenticated using (is_admin() or (active and teaches(class_id)));
create policy "admin manages" on public.students for all to authenticated using (is_admin()) with check (is_admin());

drop policy if exists "see own attendance" on public.attendance;
drop policy if exists "mark own classes" on public.attendance;
drop policy if exists "change own classes" on public.attendance;
drop policy if exists "clear own classes" on public.attendance;
create policy "see own attendance" on public.attendance for select to authenticated using (is_admin() or teaches(class_id));
create policy "mark own classes" on public.attendance for insert to authenticated with check (is_admin() or
  (teaches(class_id) and exists(select 1 from public.students s where s.id = student_id and s.class_id = attendance.class_id and s.active)));
create policy "change own classes" on public.attendance for update to authenticated using (is_admin() or teaches(class_id)) with check (is_admin() or
  (teaches(class_id) and exists(select 1 from public.students s where s.id = student_id and s.class_id = attendance.class_id and s.active)));
create policy "clear own classes" on public.attendance for delete to authenticated using (is_admin() or teaches(class_id));

grant usage on schema public to anon, authenticated;
grant select, insert, update, delete on public.profiles, public.classes, public.teacher_classes, public.students, public.attendance to authenticated;
revoke all on public.profiles, public.classes, public.teacher_classes, public.students, public.attendance from anon;
grant execute on function public.has_admin() to anon, authenticated;
grant execute on function public.is_admin(), public.teaches(uuid), public.admin_set_password(uuid, text) to authenticated;
revoke execute on function public.admin_set_password(uuid, text) from anon, public;

-- ================= v0.2: student logins and library =================

alter table public.students add column if not exists user_id uuid unique references public.profiles(id) on delete set null;

create table if not exists public.subjects(
  id uuid primary key default gen_random_uuid(),
  class_id uuid not null references public.classes(id) on delete cascade,
  name text not null,
  sort int not null default 0,
  created_at timestamptz not null default now());

create table if not exists public.chapters(
  id uuid primary key default gen_random_uuid(),
  subject_id uuid not null references public.subjects(id) on delete cascade,
  name text not null,
  sort int not null default 0,
  created_at timestamptz not null default now());

create table if not exists public.items(
  id uuid primary key default gen_random_uuid(),
  chapter_id uuid not null references public.chapters(id) on delete cascade,
  kind text not null check (kind in ('pdf','video','text')),
  title text not null,
  body text,          -- important questions (kind = text)
  url text,           -- YouTube link (kind = video)
  file_path text,     -- file in the private 'library' storage (kind = pdf)
  file_size int,
  sort int not null default 0,
  created_at timestamptz not null default now());

-- is the logged-in person an active student of this class?
create or replace function public.is_student_of(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from students s join profiles p on p.id = s.user_id
    where s.user_id = auth.uid() and s.class_id = c and s.active and p.active and p.role = 'student') $$;
create or replace function public.is_student_of_text(c text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from students s join profiles p on p.id = s.user_id
    where s.user_id = auth.uid() and s.class_id::text = c and s.active and p.active and p.role = 'student') $$;
create or replace function public.subject_class(sid uuid) returns uuid
language sql stable security definer set search_path = public as $$ select class_id from subjects where id = sid $$;
create or replace function public.chapter_class(cid uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select s.class_id from chapters c join subjects s on s.id = c.subject_id where c.id = cid $$;

-- admin creates a student login (no email, no sign-up limits)
create or replace function public.admin_create_login(p_student uuid, p_login text, p_pass text) returns uuid
language plpgsql security definer set search_path = public, extensions, auth as $$
declare uid uuid := gen_random_uuid(); st record; em text;
begin
  if not is_admin() then raise exception 'Only the admin can do this'; end if;
  select * into st from public.students where id = p_student;
  if st is null then raise exception 'Student not found'; end if;
  if st.user_id is not null then raise exception 'This student already has a login'; end if;
  p_login := lower(trim(p_login));
  if p_login !~ '^[a-z0-9][a-z0-9._-]{2,29}$' then raise exception 'Login ID: 3-30 letters or numbers, no spaces'; end if;
  if length(coalesce(p_pass, '')) < 6 then raise exception 'Password must be at least 6 characters'; end if;
  em := p_login || '@portal.munawar.app';
  if exists(select 1 from auth.users where email = em) then raise exception 'That ID is already used'; end if;
  insert into auth.users(instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, recovery_token, email_change_token_new, email_change)
  values ('00000000-0000-0000-0000-000000000000', uid, 'authenticated', 'authenticated', em, crypt(p_pass, gen_salt('bf')), now(),
    '{"provider":"email","providers":["email"]}'::jsonb, jsonb_build_object('login', p_login, 'name', st.name), now(), now(), '', '', '', '');
  insert into auth.identities(id, provider_id, user_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (gen_random_uuid(), uid::text, uid, jsonb_build_object('sub', uid::text, 'email', em, 'email_verified', true), 'email', now(), now(), now());
  update public.profiles set role = 'student', name = st.name where id = uid;
  update public.students set user_id = uid where id = p_student;
  return uid;
end $$;

-- admin removes a login completely (never the admin's own)
create or replace function public.admin_delete_login(uid uuid) returns void
language plpgsql security definer set search_path = public, auth as $$
begin
  if not is_admin() then raise exception 'Only the admin can do this'; end if;
  if exists(select 1 from public.profiles where id = uid and role = 'admin') then raise exception 'The admin login cannot be removed here'; end if;
  delete from auth.users where id = uid;
end $$;

alter table public.subjects enable row level security;
alter table public.chapters enable row level security;
alter table public.items enable row level security;

drop policy if exists "student sees own row" on public.students;
create policy "student sees own row" on public.students for select to authenticated using (user_id = auth.uid() and active);
drop policy if exists "student sees own class" on public.classes;
create policy "student sees own class" on public.classes for select to authenticated using (is_student_of(id));

drop policy if exists "see class subjects" on public.subjects;
drop policy if exists "admin manages" on public.subjects;
create policy "see class subjects" on public.subjects for select to authenticated using (is_admin() or is_student_of(class_id));
create policy "admin manages" on public.subjects for all to authenticated using (is_admin()) with check (is_admin());

drop policy if exists "see class chapters" on public.chapters;
drop policy if exists "admin manages" on public.chapters;
create policy "see class chapters" on public.chapters for select to authenticated using (is_admin() or is_student_of(subject_class(subject_id)));
create policy "admin manages" on public.chapters for all to authenticated using (is_admin()) with check (is_admin());

drop policy if exists "see class items" on public.items;
drop policy if exists "admin manages" on public.items;
create policy "see class items" on public.items for select to authenticated using (is_admin() or is_student_of(chapter_class(chapter_id)));
create policy "admin manages" on public.items for all to authenticated using (is_admin()) with check (is_admin());

-- private file storage for PDFs: files live at <class id>/<file>.pdf
insert into storage.buckets(id, name, public, file_size_limit, allowed_mime_types)
values ('library', 'library', false, 26214400, array['application/pdf'])
on conflict (id) do update set public = false, file_size_limit = 26214400, allowed_mime_types = array['application/pdf'];

drop policy if exists "library read" on storage.objects;
drop policy if exists "library add" on storage.objects;
drop policy if exists "library change" on storage.objects;
drop policy if exists "library remove" on storage.objects;
create policy "library read" on storage.objects for select to authenticated
  using (bucket_id = 'library' and (public.is_admin() or public.is_student_of_text((storage.foldername(name))[1])));
create policy "library add" on storage.objects for insert to authenticated with check (bucket_id = 'library' and public.is_admin());
create policy "library change" on storage.objects for update to authenticated using (bucket_id = 'library' and public.is_admin()) with check (bucket_id = 'library' and public.is_admin());
create policy "library remove" on storage.objects for delete to authenticated using (bucket_id = 'library' and public.is_admin());

grant select, insert, update, delete on public.subjects, public.chapters, public.items to authenticated;
revoke all on public.subjects, public.chapters, public.items from anon;
grant execute on function public.is_student_of(uuid), public.is_student_of_text(text), public.subject_class(uuid), public.chapter_class(uuid) to authenticated;
revoke execute on function public.admin_create_login(uuid, text, text), public.admin_delete_login(uuid) from anon, public;
grant execute on function public.admin_create_login(uuid, text, text), public.admin_delete_login(uuid) to authenticated;

select 'Setup complete (v0.2)' as result;
