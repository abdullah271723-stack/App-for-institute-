-- Munawar Institute portal: database setup. Run once in Supabase > SQL Editor. Safe to run again.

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

select 'Setup complete' as result;
