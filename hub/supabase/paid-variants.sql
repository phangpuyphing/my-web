-- IPUY HUB paid script variant pool (tahap 2).
-- Source polos tidak pernah disimpan di bucket atau repo publik; get-script hanya
-- melayani file_name yang terdaftar aktif di script_variants.

create table if not exists public.script_variants (
  script_id text not null,
  variant_no int not null check (variant_no between 1 and 16),
  file_name text not null unique,
  sha256 text not null,
  size int not null,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  primary key (script_id, variant_no)
);

create table if not exists public.user_script_variants (
  user_id uuid not null,
  script_id text not null,
  variant_no int not null,
  assigned_at timestamptz not null default now(),
  primary key (user_id, script_id),
  foreign key (script_id, variant_no)
    references public.script_variants (script_id, variant_no) on delete cascade
);

create table if not exists public.paid_ticket_events (
  id bigserial primary key,
  user_id uuid not null,
  script_id text not null,
  created_at timestamptz not null default now()
);

create index if not exists paid_ticket_events_user_time
  on public.paid_ticket_events (user_id, created_at desc);
create index if not exists paid_ticket_events_user_script_time
  on public.paid_ticket_events (user_id, script_id, created_at desc);

alter table public.script_variants enable row level security;
alter table public.user_script_variants enable row level security;
alter table public.paid_ticket_events enable row level security;

revoke all on public.script_variants from anon, authenticated;
revoke all on public.user_script_variants from anon, authenticated;
revoke all on public.paid_ticket_events from anon, authenticated;
grant select, insert, update, delete on public.script_variants to service_role;
grant select, insert, update, delete on public.user_script_variants to service_role;
grant select, insert, delete on public.paid_ticket_events to service_role;

-- Sticky + balanced variant assignment, serialized per (user, script).
create or replace function public.pick_paid_variant(p_uid uuid, p_script text)
returns table (variant_no int, file_name text)
language plpgsql
security definer
set search_path = public
as $$
declare
  v_no int;
  v_file text;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_uid::text || ':' || p_script, 0));

  select sv.variant_no, sv.file_name into v_no, v_file
  from public.user_script_variants usv
  join public.script_variants sv
    on sv.script_id = usv.script_id and sv.variant_no = usv.variant_no
  where usv.user_id = p_uid and usv.script_id = p_script and sv.active
  limit 1;

  if v_no is null then
    select sv.variant_no, sv.file_name into v_no, v_file
    from public.script_variants sv
    where sv.script_id = p_script and sv.active
    order by (
      select count(*) from public.user_script_variants usv
      where usv.script_id = sv.script_id and usv.variant_no = sv.variant_no
    ) asc, random()
    limit 1;

    if v_no is null then
      return;
    end if;

    insert into public.user_script_variants (user_id, script_id, variant_no)
    values (p_uid, p_script, v_no)
    on conflict (user_id, script_id) do update
      set variant_no = excluded.variant_no, assigned_at = now();
  end if;

  return query select v_no, v_file;
end;
$$;

-- Rate limit ticket minting: 4s spacing, 100/hour user, 25/hour per script, 400/day.
create or replace function public.check_paid_ticket_rate(p_uid uuid, p_script text)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_last timestamptz;
  v_hour int;
  v_script_hour int;
  v_day int;
begin
  perform pg_advisory_xact_lock(hashtextextended('rate:' || p_uid::text, 0));

  select max(created_at) into v_last from public.paid_ticket_events where user_id = p_uid;
  if v_last is not null and now() - v_last < interval '4 seconds' then
    return false;
  end if;

  select count(*) into v_hour from public.paid_ticket_events
  where user_id = p_uid and created_at > now() - interval '1 hour';
  if v_hour >= 100 then return false; end if;

  select count(*) into v_script_hour from public.paid_ticket_events
  where user_id = p_uid and script_id = p_script and created_at > now() - interval '1 hour';
  if v_script_hour >= 25 then return false; end if;

  select count(*) into v_day from public.paid_ticket_events
  where user_id = p_uid and created_at > now() - interval '1 day';
  if v_day >= 400 then return false; end if;

  insert into public.paid_ticket_events (user_id, script_id) values (p_uid, p_script);
  delete from public.paid_ticket_events where created_at < now() - interval '2 days';
  return true;
end;
$$;

revoke all on function public.pick_paid_variant(uuid, text) from public, anon, authenticated;
revoke all on function public.check_paid_ticket_rate(uuid, text) from public, anon, authenticated;
grant execute on function public.pick_paid_variant(uuid, text) to service_role;
grant execute on function public.check_paid_ticket_rate(uuid, text) to service_role;

notify pgrst, 'reload schema';
