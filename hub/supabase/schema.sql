-- ============================================================
-- Phangpuyphing Hub - Supabase schema
-- Jalankan di Supabase -> SQL Editor -> New query -> Run
-- ============================================================

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text,
  display_name text,
  is_admin boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.entitlements (
  user_id uuid not null references auth.users(id) on delete cascade,
  script_id text not null,
  granted_at timestamptz not null default now(),
  granted_by uuid,
  primary key (user_id, script_id)
);

create or replace function public.is_admin(uid uuid)
returns boolean
language sql stable security definer set search_path = public
as $$
  select coalesce((select is_admin from public.profiles where id = uid), false);
$$;

create or replace function public.handle_new_user()
returns trigger
language plpgsql security definer set search_path = public
as $$
begin
  insert into public.profiles (id, email, display_name)
  values (
    new.id,
    new.email,
    coalesce(new.raw_user_meta_data->>'display_name', split_part(new.email, '@', 1))
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

alter table public.profiles enable row level security;
alter table public.entitlements enable row level security;

drop policy if exists "profiles select" on public.profiles;
create policy "profiles select" on public.profiles
  for select using (id = auth.uid() or public.is_admin(auth.uid()));

drop policy if exists "profiles update self" on public.profiles;
create policy "profiles update self" on public.profiles
  for update using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists "profiles admin update" on public.profiles;
create policy "profiles admin update" on public.profiles
  for update using (public.is_admin(auth.uid()));

drop policy if exists "entitlements select" on public.entitlements;
create policy "entitlements select" on public.entitlements
  for select using (user_id = auth.uid() or public.is_admin(auth.uid()));

drop policy if exists "entitlements admin insert" on public.entitlements;
create policy "entitlements admin insert" on public.entitlements
  for insert with check (public.is_admin(auth.uid()));

drop policy if exists "entitlements admin update" on public.entitlements;
create policy "entitlements admin update" on public.entitlements
  for update using (public.is_admin(auth.uid()));

drop policy if exists "entitlements admin delete" on public.entitlements;
create policy "entitlements admin delete" on public.entitlements
  for delete using (public.is_admin(auth.uid()));

-- ============================================================
-- SETELAH KAMU DAFTAR AKUN DI WEBSITE:
-- jadikan akunmu admin (ganti email di bawah, lalu Run).
-- ============================================================
-- update public.profiles set is_admin = true where email = 'emailkamu@contoh.com';
