-- ============================================================
-- IPUY HUB - VIP access role
-- Jalankan di Supabase -> SQL Editor -> Run
-- ============================================================

alter table public.profiles
  add column if not exists is_vip boolean not null default false;

-- Hanya admin yang dapat menandai atau mencabut VIP.
-- VIP = akses otomatis ke semua script berbayar (dicek juga oleh get-script).
create or replace function public.admin_set_vip(
  p_user_id uuid,
  p_is_vip boolean default true
) returns public.profiles
language plpgsql
security definer
set search_path = public
as $$
declare
  r public.profiles;
begin
  if not public.is_admin(auth.uid()) then
    raise exception 'Bukan admin';
  end if;

  update public.profiles
     set is_vip = coalesce(p_is_vip, false)
   where id = p_user_id
   returning * into r;

  if r.id is null then
    raise exception 'Pengguna tidak ditemukan';
  end if;

  return r;
end;
$$;

grant execute on function public.admin_set_vip(uuid, boolean) to authenticated;

-- Cek daftar user VIP.
select id, email, is_admin, is_vip
from public.profiles
where is_vip = true;
