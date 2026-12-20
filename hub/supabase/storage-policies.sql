-- ============================================================
-- Bucket private untuk script berbayar
-- Jalankan di Supabase -> SQL Editor -> Run
-- File di-upload lewat supabase/upload-paid.py atau Dashboard Storage.
-- ============================================================

insert into storage.buckets (id, name, public)
values ('paid-scripts', 'paid-scripts', false)
on conflict (id) do update set public = false;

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
      left join public.script_overrides o on o.script_id = e.script_id
      where e.user_id = auth.uid()
        and (
          e.script_id = split_part(storage.objects.name, '.', 1)
          or o.file = storage.objects.name
        )
    )
  )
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
