-- ============================================================
-- Phangpuyphing Hub - Override harga & visibilitas script
-- Jalankan di Supabase -> SQL Editor -> New query -> Run
-- ============================================================

create table if not exists public.script_overrides (
  script_id text primary key,
  price integer,
  hidden boolean not null default false,
  free_from timestamptz,
  free_until timestamptz,
  updated_at timestamptz not null default now()
);

alter table public.script_overrides
  add column if not exists free_from timestamptz,
  add column if not exists free_until timestamptz;

alter table public.script_overrides enable row level security;

-- Semua orang boleh membaca override (harga & hidden)
drop policy if exists "script overrides read" on public.script_overrides;
create policy "script overrides read" on public.script_overrides
  for select using (true);

-- Hanya admin yang boleh menulis
drop policy if exists "script overrides admin insert" on public.script_overrides;
create policy "script overrides admin insert" on public.script_overrides
  for insert with check (public.is_admin(auth.uid()));

drop policy if exists "script overrides admin update" on public.script_overrides;
create policy "script overrides admin update" on public.script_overrides
  for update using (public.is_admin(auth.uid()));

drop policy if exists "script overrides admin delete" on public.script_overrides;
create policy "script overrides admin delete" on public.script_overrides
  for delete using (public.is_admin(auth.uid()));


-- ============================================================
-- Admin panel: tentukan email admin
-- Ganti/set email admin yang boleh mengatur harga & free window
-- ============================================================
update public.profiles
set is_admin = true
where email = 'firmansyahyusuf26112006@gmail.com';
