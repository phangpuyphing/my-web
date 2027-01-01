-- Profil member: nama tampilan + foto profil (data URL / path storage)
alter table public.profiles
  add column if not exists display_name text,
  add column if not exists avatar_url text;

-- Pastikan pemilik profil bisa update nama & foto sendiri
do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'profiles'
      and policyname = 'Members update own display name and avatar'
  ) then
    create policy "Members update own display name and avatar"
      on public.profiles for update
      using (auth.uid() = id)
      with check (auth.uid() = id);
  end if;
end $$;

grant select, update on public.profiles to authenticated;
