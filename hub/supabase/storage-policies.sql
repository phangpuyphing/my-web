-- ============================================================
-- Bucket private untuk script berbayar (paid-scripts)
-- Semua unduhan user (paid maupun free) lewat Edge Function
-- service-role: get-script (tiket sekali pakai) dan free-gate.
-- Karena itu SELECT langsung ke Storage dikunci admin-only:
-- member VIP/VVIP biasa pun tidak bisa list/download bucket langsung.
-- ============================================================

insert into storage.buckets (id, name, public)
values ('paid-scripts', 'paid-scripts', false)
on conflict (id) do update set public = false;

-- Bersihkan policy SELECT lama yang pernah membuka akses anon/entitlement.
drop policy if exists "free window anon read" on storage.objects;
drop policy if exists "paid scripts entitlement read" on storage.objects;
drop policy if exists "paid scripts member read" on storage.objects;
drop policy if exists "paid scripts public read" on storage.objects;

drop policy if exists "paid scripts read" on storage.objects;
create policy "paid scripts read"
on storage.objects for select
to authenticated
using (
  bucket_id = 'paid-scripts'
  and public.is_admin(auth.uid())
);

drop policy if exists "paid scripts admin insert" on storage.objects;
create policy "paid scripts admin insert"
on storage.objects for insert
to authenticated
with check (bucket_id = 'paid-scripts' and public.is_admin(auth.uid()));

drop policy if exists "paid scripts admin update" on storage.objects;
create policy "paid scripts admin update"
on storage.objects for update
to authenticated
using (bucket_id = 'paid-scripts' and public.is_admin(auth.uid()))
with check (bucket_id = 'paid-scripts' and public.is_admin(auth.uid()));

drop policy if exists "paid scripts admin delete" on storage.objects;
create policy "paid scripts admin delete"
on storage.objects for delete
to authenticated
using (bucket_id = 'paid-scripts' and public.is_admin(auth.uid()));
