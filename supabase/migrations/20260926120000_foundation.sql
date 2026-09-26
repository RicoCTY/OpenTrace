-- Foundation: extensions, profiles, config, flags, rate limits, helpers.

create extension if not exists postgis with schema extensions;
create extension if not exists pg_cron with schema pg_catalog;
create extension if not exists pg_net with schema extensions;
create extension if not exists citext with schema extensions;
create extension if not exists pg_trgm with schema extensions;
create extension if not exists pgtap with schema extensions;
create extension if not exists supabase_vault with schema vault;

create schema if not exists private;

-- ---------------------------------------------------------------------------
-- profiles
-- ---------------------------------------------------------------------------
create table public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  handle extensions.citext unique,
  display_name text,
  avatar_preset text,
  bio text,
  locale text not null default 'en' check (locale in ('en', 'zh-HK')),
  show_exploration_stats boolean not null default true,
  default_share_progress boolean not null default true,
  guidelines_accepted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_handle_format check (
    handle is null
    or handle ~ '^[a-z0-9_]{3,20}$'
  ),
  constraint profiles_bio_len check (bio is null or char_length(bio) <= 280)
);

create index profiles_handle_trgm on public.profiles using gin (handle extensions.gin_trgm_ops);

alter table public.profiles enable row level security;

create policy profiles_select_own
  on public.profiles for select to authenticated
  using (id = (select auth.uid()));

create policy profiles_select_public
  on public.profiles for select to anon, authenticated
  using (true);

create policy profiles_update_own
  on public.profiles for update to authenticated
  using (id = (select auth.uid()))
  with check (id = (select auth.uid()));

create policy profiles_insert_own
  on public.profiles for insert to authenticated
  with check (id = (select auth.uid()));

-- Auto-create profile on signup
create or replace function private.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, display_name)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'full_name', new.raw_user_meta_data->>'name', split_part(new.email, '@', 1))
  );
  return new;
end;
$$;

create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function private.handle_new_user();

-- ---------------------------------------------------------------------------
-- app_config (public vs server-only)
-- ---------------------------------------------------------------------------
create table public.app_config (
  key text primary key,
  value jsonb not null,
  is_public boolean not null default false,
  description text,
  updated_at timestamptz not null default now()
);

alter table public.app_config enable row level security;

create policy app_config_select_public
  on public.app_config for select to anon, authenticated
  using (is_public = true);

-- service role bypasses RLS for writes

-- ---------------------------------------------------------------------------
-- feature_flags (percentage rollout by install_id)
-- ---------------------------------------------------------------------------
create table public.feature_flags (
  key text primary key,
  enabled boolean not null default false,
  rollout_percent int not null default 100 check (rollout_percent between 0 and 100),
  description text,
  updated_at timestamptz not null default now()
);

alter table public.feature_flags enable row level security;

create policy feature_flags_select
  on public.feature_flags for select to anon, authenticated
  using (true);

-- ---------------------------------------------------------------------------
-- rate_limits
-- ---------------------------------------------------------------------------
create table public.rate_limits (
  bucket text not null,
  subject uuid not null,
  window_start timestamptz not null,
  count int not null default 0,
  primary key (bucket, subject, window_start)
);

create index rate_limits_lookup on public.rate_limits (bucket, subject, window_start desc);

alter table public.rate_limits enable row level security;
-- no policies: only security definer / service role touch this

create or replace function public.check_rate_limit(
  bucket text,
  subject uuid,
  max_count int,
  window_seconds int
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_window_start timestamptz;
  v_count int;
begin
  if subject is null then
    return false;
  end if;

  v_window_start := to_timestamp(
    floor(extract(epoch from now()) / window_seconds) * window_seconds
  );

  insert into public.rate_limits (bucket, subject, window_start, count)
  values (bucket, subject, v_window_start, 1)
  on conflict (bucket, subject, window_start)
  do update set count = public.rate_limits.count + 1
  returning count into v_count;

  return v_count <= max_count;
end;
$$;

revoke all on function public.check_rate_limit(text, uuid, int, int) from public;
grant execute on function public.check_rate_limit(text, uuid, int, int) to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- is_moderator
-- ---------------------------------------------------------------------------
create or replace function public.is_moderator()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(
    (select auth.jwt() -> 'app_metadata' ->> 'role') = 'moderator',
    false
  );
$$;

revoke all on function public.is_moderator() from public;
grant execute on function public.is_moderator() to authenticated, anon, service_role;

-- ---------------------------------------------------------------------------
-- get_client_config
-- ---------------------------------------------------------------------------
create or replace function public.get_client_config(
  app_version text,
  install_id text
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_config jsonb := '{}'::jsonb;
  v_flags jsonb := '{}'::jsonb;
  r record;
  v_bucket int;
begin
  for r in
    select key, value from public.app_config where is_public = true
  loop
    v_config := v_config || jsonb_build_object(r.key, r.value);
  end loop;

  for r in
    select key, enabled, rollout_percent from public.feature_flags
  loop
    if not r.enabled then
      v_flags := v_flags || jsonb_build_object(r.key, false);
    elsif install_id is null or install_id = '' then
      v_flags := v_flags || jsonb_build_object(r.key, r.rollout_percent >= 100);
    else
      v_bucket := abs(hashtext(install_id || r.key)) % 100;
      v_flags := v_flags || jsonb_build_object(r.key, v_bucket < r.rollout_percent);
    end if;
  end loop;

  return jsonb_build_object(
    'config', v_config,
    'flags', v_flags,
    'app_version', app_version
  );
end;
$$;

revoke all on function public.get_client_config(text, text) from public;
grant execute on function public.get_client_config(text, text) to anon, authenticated, service_role;

-- updated_at helper
create or replace function private.set_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

create trigger profiles_set_updated_at
  before update on public.profiles
  for each row execute function private.set_updated_at();
