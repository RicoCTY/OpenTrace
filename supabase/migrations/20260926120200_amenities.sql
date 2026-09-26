-- Amenities: data sources, amenities, feedback, amenities_since.

create table public.data_sources (
  id text primary key,
  name_en text not null,
  name_zh text,
  licence text,
  attribution_en text not null,
  attribution_zh text,
  expected_interval_hours int not null default 168,
  last_success_at timestamptz,
  last_row_count int,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.data_sources enable row level security;

create policy data_sources_select
  on public.data_sources for select to anon, authenticated
  using (true);

create table public.amenities (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('toilet', 'seating', 'ac_indoor', 'market', 'other')),
  subkind text,
  name_en text not null,
  name_zh text,
  address_en text,
  address_zh text,
  geom extensions.geometry(Point, 4326) not null,
  district_code text,
  attrs jsonb not null default '{}'::jsonb,
  source_id text not null references public.data_sources (id),
  source_ref text not null,
  source_updated_at timestamptz,
  fetched_at timestamptz not null default now(),
  content_hash text,
  retired_at timestamptz,
  updated_at timestamptz not null default now(),
  unique (source_id, source_ref)
);

create index amenities_geom_idx on public.amenities using gist (geom);
create index amenities_kind_idx on public.amenities (kind) where retired_at is null;
create index amenities_updated_idx on public.amenities (updated_at);
create index amenities_district_idx on public.amenities (district_code);

alter table public.amenities enable row level security;

create policy amenities_select
  on public.amenities for select to anon, authenticated
  using (retired_at is null or (select auth.role()) = 'service_role');

create table public.amenity_feedback (
  id uuid primary key default gen_random_uuid(),
  amenity_id uuid not null references public.amenities (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in ('closed', 'wrong_location', 'inaccessible', 'other')),
  note text,
  created_at timestamptz not null default now(),
  unique (amenity_id, user_id, kind)
);

alter table public.amenity_feedback enable row level security;

create policy amenity_feedback_select_own
  on public.amenity_feedback for select to authenticated
  using (user_id = (select auth.uid()));

create policy amenity_feedback_insert_own
  on public.amenity_feedback for insert to authenticated
  with check (user_id = (select auth.uid()));

create or replace function public.amenities_since(p_cursor timestamptz default null)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_cursor timestamptz := coalesce(p_cursor, '-infinity'::timestamptz);
  v_changes jsonb;
  v_retired jsonb;
begin
  select coalesce(jsonb_agg(to_jsonb(a) order by a.updated_at), '[]'::jsonb)
  into v_changes
  from public.amenities a
  where a.updated_at > v_cursor
    and a.retired_at is null;

  select coalesce(jsonb_agg(a.id), '[]'::jsonb)
  into v_retired
  from public.amenities a
  where a.updated_at > v_cursor
    and a.retired_at is not null;

  return jsonb_build_object(
    'changes', v_changes,
    'retired_ids', v_retired,
    'cursor', now()
  );
end;
$$;

revoke all on function public.amenities_since(timestamptz) from public;
grant execute on function public.amenities_since(timestamptz) to anon, authenticated;
