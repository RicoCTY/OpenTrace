-- Points of interest for AI itinerary grounding.

create table public.pois (
  id uuid primary key default gen_random_uuid(),
  category text not null,
  tags text[] not null default '{}',
  name_en text not null,
  name_zh text,
  blurb_en text,
  blurb_zh text,
  geom extensions.geography(Point, 4326) not null,
  district_code text,
  indoor boolean not null default false,
  kid_friendly boolean not null default false,
  step_free boolean not null default false,
  typical_dwell_min int not null default 20,
  opening_hours jsonb,
  apple_place_id text,
  source text not null,
  quality_score numeric(4, 2) not null default 0.5,
  retired_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index pois_geom_idx on public.pois using gist (geom);
create index pois_category_idx on public.pois (category) where retired_at is null;
create index pois_tags_idx on public.pois using gin (tags);
create index pois_district_idx on public.pois (district_code);
create index pois_apple_place_idx on public.pois (apple_place_id) where apple_place_id is not null;

alter table public.pois enable row level security;

create policy pois_select
  on public.pois for select to anon, authenticated
  using (retired_at is null);

-- Candidate set for generate-itinerary (PostGIS distance + interest tags)
create or replace function public.ai_candidate_pois(
  p_lat double precision,
  p_lon double precision,
  p_radius_m double precision default 3500,
  p_limit int default 40,
  p_interests text[] default '{}',
  p_step_free boolean default false,
  p_kid_friendly boolean default false,
  p_prefer_indoor boolean default false
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with origin as (
    select extensions.st_setsrid(extensions.st_makepoint(p_lon, p_lat), 4326)::extensions.geography as g
  ),
  ranked as (
    select
      p.id::text as id,
      'poi'::text as kind,
      p.category,
      p.name_en,
      p.name_zh,
      p.tags,
      extensions.st_y(p.geom::extensions.geometry) as lat,
      extensions.st_x(p.geom::extensions.geometry) as lon,
      p.indoor,
      p.kid_friendly,
      p.step_free,
      p.typical_dwell_min,
      p.district_code,
      p.quality_score,
      extensions.st_distance(p.geom, origin.g) as dist_m
    from public.pois p, origin
    where p.retired_at is null
      and extensions.st_dwithin(p.geom, origin.g, p_radius_m)
      and (not p_step_free or p.step_free)
      and (not p_kid_friendly or p.kid_friendly)
      and (not p_prefer_indoor or p.indoor)
    order by
      case when p.tags && p_interests then 0 else 1 end,
      p.quality_score desc,
      dist_m
    limit greatest(1, least(p_limit, 60))
  )
  select coalesce(jsonb_agg(to_jsonb(ranked)), '[]'::jsonb) from ranked;
$$;

revoke all on function public.ai_candidate_pois(double precision, double precision, double precision, int, text[], boolean, boolean, boolean) from public;
grant execute on function public.ai_candidate_pois(double precision, double precision, double precision, int, text[], boolean, boolean, boolean) to authenticated, service_role;
