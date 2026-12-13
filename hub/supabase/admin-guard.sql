-- ============================================================
-- Kunci admin: hanya email di tabel admin_emails yang boleh is_admin=true
-- Jalankan di Supabase -> SQL Editor -> Run (sekali saja)
-- ============================================================

create table if not exists public.admin_emails (
  email text primary key
);

alter table public.admin_emails enable row level security;
-- sengaja tidak ada policy: hanya SQL Editor / service role yang bisa baca-tulis.

insert into public.admin_emails (email)
values (lower('firmansyahyusuf26112006@gmail.com'))
on conflict (email) do nothing;

-- Bersihkan admin yang tidak ada di allowlist (mis. akun 332).
update public.profiles p
set is_admin = false
where p.is_admin = true
  and not exists (
    select 1 from public.admin_emails a
    where a.email = lower(p.email)
  );

-- Paksa is_admin hanya true untuk email allowlist.
create or replace function public.enforce_admin_allowlist()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.is_admin = true and not exists (
    select 1 from public.admin_emails a
    where a.email = lower(new.email)
  ) then
    new.is_admin := false;
  end if;
  return new;
end;
$$;

drop trigger if exists enforce_admin_allowlist on public.profiles;
create trigger enforce_admin_allowlist
before insert or update of is_admin, email on public.profiles
for each row execute function public.enforce_admin_allowlist();

-- Cek hasil: hanya email allowlist yang boleh is_admin = true.
select p.id, p.email, p.is_admin
from public.profiles p
where p.is_admin = true;

select email from public.admin_emails;
