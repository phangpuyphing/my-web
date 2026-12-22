-- Discord ↔ Roblox verification (Edge Function discord-verify, service_role only).
-- Kedua tabel cuma diakses oleh Edge Function pakai service role; RLS on tanpa policy publik.

create table if not exists public.discord_links (
  discord_id text primary key,
  guild_id text not null,
  roblox_id text not null unique,
  roblox_username text not null,
  roblox_display_name text,
  avatar_url text,
  linked_at timestamptz not null default now()
);

create table if not exists public.discord_verifications (
  state text primary key,
  discord_id text not null,
  guild_id text not null,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  used_at timestamptz
);

create index if not exists discord_verifications_expires_idx
  on public.discord_verifications (expires_at);

alter table public.discord_links enable row level security;
alter table public.discord_verifications enable row level security;

-- Tidak ada policy SELECT/INSERT/UPDATE/DELETE untuk anon/authenticated:
-- akses hanya lewat service role di Edge Function (dan SQL Editor/admin).
revoke all on public.discord_links from anon, authenticated;
revoke all on public.discord_verifications from anon, authenticated;
