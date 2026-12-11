-- ============================================================
-- Storage policy untuk script berbayar
-- Jalankan di Supabase -> SQL Editor -> Run
-- Bucket harus sudah dibuat dulu:
--   Storage -> New bucket -> nama: paid-scripts -> Private
-- ============================================================

drop policy if exists "paid scripts read" on storage.objects;
create policy "paid scripts read"
on storage.objects for select
to authenticated
using (
  bucket_id = 'paid-scripts'
  and (
    public.is_admin(auth.uid())
    or exists (
      select 1
      from public.entitlements e
      where e.user_id = auth.uid()
        and e.script_id = split_part(storage.objects.name, '.', 1)
    )
  )
);
