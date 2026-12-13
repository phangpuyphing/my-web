-- ============================================================
-- Phangpuyphing Hub - Override harga & visibilitas script
-- Jalankan di Supabase -> SQL Editor -> New query -> Run
-- ============================================================

create table if not exists public.script_overrides (
  script_id text primary key,
  price integer,
  hidden boolean not null default false,
  file text,
  free_from timestamptz,
  free_until timestamptz,
  updated_at timestamptz not null default now()
);

alter table public.script_overrides
  add column if not exists file text,
  add column if not exists free_from timestamptz,
  add column if not exists free_until timestamptz;

-- Mapping file Supabase untuk free window
insert into public.script_overrides (script_id, file)
values ('ipuy-xmas', 'ipuy-seasols.lua')
on conflict (script_id) do update set file = excluded.file;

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
  for update using (public.is_admin(auth.uid()))
  with check (public.is_admin(auth.uid()));

drop policy if exists "script overrides admin delete" on public.script_overrides;
create policy "script overrides admin delete" on public.script_overrides
  for delete using (public.is_admin(auth.uid()));


-- ============================================================
-- Admin panel: tentukan email admin
-- Ganti/set email admin yang boleh mengatur harga & free window
-- ============================================================
update public.profiles
set is_admin = true
where lower(email) = lower('firmansyahyusuf26112006@gmail.com');

-- Cek hasilnya. Kalau baris ini kosong / is_admin = false,
-- berarti akun itu belum terdaftar di website (daftar dulu, lalu jalankan ulang SQL ini).
select id, email, is_admin
from public.profiles
where lower(email) = lower('firmansyahyusuf26112006@gmail.com');


-- ============================================================
-- Izinkan user login (walau belum punya entitlement) menyalin
-- file yang sedang dalam free window.
-- File tetap private; hanya boleh select/signed URL saat free_until aktif.
-- ============================================================
drop policy if exists "paid scripts free window read" on storage.objects;
create policy "paid scripts free window read" on storage.objects
  for select using (
    bucket_id = 'paid-scripts'
    and auth.uid() is not null
    and exists (
      select 1
      from public.script_overrides o
      where o.file = storage.objects.name
        and o.free_until is not null
        and o.free_until > now()
        and (o.free_from is null or o.free_from <= now())
    )
  );


-- ============================================================
-- Free window TANPA LOGIN (anon)
-- Hanya file yang free_until-nya aktif yang bisa diakses.
-- ============================================================
drop policy if exists "paid scripts free window anon read" on storage.objects;
create policy "paid scripts free window anon read" on storage.objects
  for select using (
    bucket_id = 'paid-scripts'
    and exists (
      select 1
      from public.script_overrides o
      where o.file = storage.objects.name
        and o.free_until is not null
        and o.free_until > now()
        and (o.free_from is null or o.free_from <= now())
    )
  );


-- ============================================================
-- RPC simpan override (bypass RLS, tetap cek admin)
-- Dipakai web admin supaya simpan tidak pernah gagal diam-diam.
-- ============================================================
create or replace function public.admin_save_override(
  p_script_id text,
  p_price integer default null,
  p_hidden boolean default false,
  p_file text default null,
  p_free_from timestamptz default null,
  p_free_until timestamptz default null
) returns public.script_overrides
language plpgsql
security definer
set search_path = public
as $$
declare
  r public.script_overrides;
begin
  if not public.is_admin(auth.uid()) then
    raise exception 'Bukan admin';
  end if;

  insert into public.script_overrides (script_id, price, hidden, file, free_from, free_until, updated_at)
  values (p_script_id, p_price, p_hidden, p_file, p_free_from, p_free_until, now())
  on conflict (script_id) do update set
    price = excluded.price,
    hidden = excluded.hidden,
    file = coalesce(excluded.file, public.script_overrides.file),
    free_from = excluded.free_from,
    free_until = excluded.free_until,
    updated_at = now()
  returning * into r;

  return r;
end;
$$;

grant execute on function public.admin_save_override(text, integer, boolean, text, timestamptz, timestamptz) to authenticated;
