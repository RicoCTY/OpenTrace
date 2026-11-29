-- App content served from the database: place catalog with photos, bilingual guide routes,
-- restaurants from FEHD open data, and the RPCs the iOS app reads and writes through.

-- ---------------------------------------------------------------------------
-- Places: stable slug for the app, Wikimedia photo with its credit
-- ---------------------------------------------------------------------------
alter table public.pois add column if not exists slug text;
alter table public.pois add column if not exists photo jsonb;
create unique index if not exists pois_slug_key on public.pois (slug) where slug is not null;

comment on column public.pois.photo is
  'Freely licensed Wikimedia Commons photo: {small, large, author, license, page}.';

-- ---------------------------------------------------------------------------
-- Profiles: guides, Chinese bio, avatar colour
-- ---------------------------------------------------------------------------
alter table public.profiles add column if not exists bio_zh text;
alter table public.profiles add column if not exists avatar_tint text;
alter table public.profiles add column if not exists is_guide boolean not null default false;

-- ---------------------------------------------------------------------------
-- Routes: Chinese title and description, primary topic
-- ---------------------------------------------------------------------------
alter table public.route_versions add column if not exists title_zh text;
alter table public.route_versions add column if not exists description_zh text;

-- ---------------------------------------------------------------------------
-- Restaurants live in amenities
-- ---------------------------------------------------------------------------
alter table public.amenities drop constraint if exists amenities_kind_check;
alter table public.amenities add constraint amenities_kind_check
  check (kind in ('toilet', 'seating', 'ac_indoor', 'market', 'restaurant', 'other'));

insert into public.data_sources (id, name_en, name_zh, licence, attribution_en, attribution_zh, expected_interval_hours)
values (
  'fehd_restaurants',
  'FEHD restaurant licences',
  '食物環境衞生署食肆牌照',
  'DATA.GOV.HK terms of use',
  'Restaurant licences from the Food and Environmental Hygiene Department, via the Common Spatial Data Infrastructure.',
  '食肆牌照資料由食物環境衞生署提供，經空間數據共享平台發布。',
  168
)
on conflict (id) do update
  set name_en = excluded.name_en,
      name_zh = excluded.name_zh,
      attribution_en = excluded.attribution_en,
      attribution_zh = excluded.attribution_zh,
      updated_at = now();

create index if not exists amenities_kind_geom_idx on public.amenities using gist (geom) where retired_at is null;

-- ---------------------------------------------------------------------------
-- Read RPCs
-- ---------------------------------------------------------------------------

create or replace function public.get_place_catalog()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', p.slug,
    'nameEn', p.name_en,
    'nameZh', coalesce(p.name_zh, ''),
    'category', p.category,
    'latitude', extensions.st_y(p.geom::extensions.geometry),
    'longitude', extensions.st_x(p.geom::extensions.geometry),
    'photo', p.photo
  ) order by p.name_en), '[]'::jsonb)
  from public.pois p
  where p.retired_at is null and p.slug is not null;
$$;

-- One route row as the app's JSON shape, with its author and the caller's like/save state.
create or replace function private.route_json(p_route_id uuid, p_uid uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', r.id,
    'ownerID', r.owner_id,
    'visibility', r.visibility,
    'status', r.status,
    'publishedAt', r.published_at,
    'updatedAt', r.updated_at,
    'likeCount', r.like_count,
    'saveCount', r.save_count,
    'title', v.title,
    'titleZh', coalesce(v.title_zh, ''),
    'description', coalesce(v.description, ''),
    'descriptionZh', coalesce(v.description_zh, ''),
    'tags', to_jsonb(v.tags),
    'stops', v.stops,
    'legs', v.legs,
    'distanceM', v.distance_m,
    'durationMin', v.duration_min,
    'liked', p_uid is not null and exists (select 1 from public.route_likes l where l.route_id = r.id and l.user_id = p_uid),
    'saved', p_uid is not null and exists (select 1 from public.route_saves s where s.route_id = r.id and s.user_id = p_uid),
    'author', jsonb_build_object(
      'id', pr.id,
      'handle', pr.handle,
      'displayName', coalesce(pr.display_name, ''),
      'avatarTint', pr.avatar_tint
    )
  )
  from public.routes r
  join public.route_versions v on v.id = r.current_version_id
  join public.profiles pr on pr.id = r.owner_id
  where r.id = p_route_id;
$$;

revoke all on function private.route_json(uuid, uuid) from public;

-- Public routes for the home feed, newest first, keyset-paginated by published_at.
create or replace function public.get_home_feed(p_before timestamptz default null, p_limit int default 20)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(private.route_json(x.id, auth.uid()) order by x.published_at desc), '[]'::jsonb)
  from (
    select r.id, r.published_at
    from public.routes r
    join public.route_versions v on v.id = r.current_version_id
    where r.status = 'published'
      and r.visibility = 'public'
      and v.moderation_status = 'approved'
      and (p_before is null or r.published_at < p_before)
      and (auth.uid() is null or not private.is_blocked(auth.uid(), r.owner_id))
    order by r.published_at desc
    limit greatest(1, least(coalesce(p_limit, 20), 50))
  ) x;
$$;

create or replace function public.get_guides()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', p.id,
    'handle', p.handle,
    'displayName', coalesce(p.display_name, ''),
    'bio', coalesce(p.bio, ''),
    'bioZh', coalesce(p.bio_zh, ''),
    'avatarTint', p.avatar_tint,
    'following', auth.uid() is not null and exists (
      select 1 from public.follows f where f.follower_id = auth.uid() and f.following_id = p.id
    ),
    'followerCount', (select count(*) from public.follows f where f.following_id = p.id),
    'routeCount', (select count(*) from public.routes r where r.owner_id = p.id and r.status = 'published' and r.visibility = 'public'),
    'likeCount', (select coalesce(sum(r.like_count), 0) from public.routes r where r.owner_id = p.id and r.status = 'published' and r.visibility = 'public'),
    'saveCount', (select coalesce(sum(r.save_count), 0) from public.routes r where r.owner_id = p.id and r.status = 'published' and r.visibility = 'public')
  ) order by p.display_name), '[]'::jsonb)
  from public.profiles p
  where p.is_guide
    and (auth.uid() is null or not private.is_blocked(auth.uid(), p.id));
$$;

create or replace function public.get_profile_routes(p_user_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(private.route_json(r.id, auth.uid()) order by r.published_at desc), '[]'::jsonb)
  from public.routes r
  join public.route_versions v on v.id = r.current_version_id
  where r.owner_id = p_user_id
    and r.status = 'published'
    and r.visibility = 'public'
    and v.moderation_status = 'approved'
    and (auth.uid() is null or not private.is_blocked(auth.uid(), r.owner_id));
$$;

-- The caller's own routes plus the public routes they saved.
create or replace function public.get_my_routes()
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce(jsonb_agg(private.route_json(x.id, auth.uid()) || jsonb_build_object('mine', x.mine, 'savedAt', x.saved_at)
                            order by x.saved_at desc), '[]'::jsonb)
  from (
    select r.id, true as mine, r.updated_at as saved_at
    from public.routes r
    where r.owner_id = auth.uid() and r.status <> 'removed' and r.current_version_id is not null
    union all
    select s.route_id, false, s.created_at
    from public.route_saves s
    join public.routes r on r.id = s.route_id
    where s.user_id = auth.uid() and r.owner_id <> auth.uid() and r.current_version_id is not null
  ) x;
$$;

create or replace function public.amenities_near(
  p_lat double precision,
  p_lon double precision,
  p_kind text,
  p_radius_m double precision default 800,
  p_limit int default 40
)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  with origin as (
    select extensions.st_setsrid(extensions.st_makepoint(p_lon, p_lat), 4326) as g
  )
  select coalesce(jsonb_agg(row_to_json(x)::jsonb order by x.distance_m), '[]'::jsonb)
  from (
    select
      a.id,
      a.kind,
      a.name_en as "nameEn",
      coalesce(a.name_zh, '') as "nameZh",
      coalesce(a.address_en, '') as "addressEn",
      coalesce(a.address_zh, '') as "addressZh",
      extensions.st_y(a.geom) as latitude,
      extensions.st_x(a.geom) as longitude,
      round(extensions.st_distance(a.geom::extensions.geography, origin.g::extensions.geography))::int as distance_m
    from public.amenities a, origin
    where a.retired_at is null
      and a.kind = p_kind
      -- Bounding box first so the geometry index is used, then the exact distance in metres.
      and a.geom operator(extensions.&&) extensions.st_expand(origin.g, least(p_radius_m, 3000) / 100000.0)
      and extensions.st_dwithin(a.geom::extensions.geography, origin.g::extensions.geography, least(p_radius_m, 3000))
    order by a.geom operator(extensions.<->) origin.g
    limit greatest(1, least(coalesce(p_limit, 40), 100))
  ) x;
$$;

-- ---------------------------------------------------------------------------
-- Write RPCs (signed-in users only)
-- ---------------------------------------------------------------------------

create or replace function public.toggle_follow(p_user_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  if v_uid = p_user_id then raise exception 'cannot follow yourself'; end if;
  if exists (select 1 from public.follows where follower_id = v_uid and following_id = p_user_id) then
    delete from public.follows where follower_id = v_uid and following_id = p_user_id;
    return false;
  end if;
  if private.is_blocked(v_uid, p_user_id) then raise exception 'blocked'; end if;
  insert into public.follows (follower_id, following_id) values (v_uid, p_user_id);
  return true;
end;
$$;

-- Creates or updates one of the caller's routes. Each change adds a version; the route points at the newest.
create or replace function public.upsert_my_route(
  p_id uuid,
  p_title text,
  p_description text,
  p_stops jsonb,
  p_legs jsonb,
  p_distance_m int,
  p_duration_min int,
  p_tags text[] default '{}'
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_owner uuid;
  v_version_id uuid;
  v_next int;
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  if char_length(coalesce(p_title, '')) = 0 or char_length(p_title) > 120 then raise exception 'invalid title'; end if;
  if jsonb_typeof(p_stops) <> 'array' or jsonb_array_length(p_stops) = 0 or jsonb_array_length(p_stops) > 20 then
    raise exception 'invalid stops';
  end if;

  select owner_id into v_owner from public.routes where id = p_id;
  if v_owner is null then
    insert into public.routes (id, owner_id, visibility, status)
    values (p_id, v_uid, 'private', 'draft');
  elsif v_owner <> v_uid then
    raise exception 'not your route';
  end if;

  select coalesce(max(version_no), 0) + 1 into v_next from public.route_versions where route_id = p_id;
  insert into public.route_versions (
    route_id, version_no, title, description, stops, legs, distance_m, duration_min, tags, created_by
  ) values (
    p_id, v_next, p_title, left(p_description, 2000), p_stops, coalesce(p_legs, '[]'::jsonb),
    p_distance_m, p_duration_min, coalesce(p_tags, '{}'), v_uid
  )
  returning id into v_version_id;

  update public.routes set current_version_id = v_version_id, updated_at = now() where id = p_id;
  return private.route_json(p_id, v_uid) || jsonb_build_object('mine', true, 'savedAt', now());
end;
$$;

create or replace function public.delete_my_route(p_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  if exists (select 1 from public.routes where id = p_id and owner_id = v_uid) then
    delete from public.routes where id = p_id and owner_id = v_uid;
  else
    delete from public.route_saves where route_id = p_id and user_id = v_uid;
  end if;
end;
$$;

-- Sharing sends the route to moderation; it reaches the public feed once a moderator approves it.
create or replace function public.set_route_shared(p_id uuid, p_shared boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  if p_shared and not public.check_publish_rate_limit() then raise exception 'rate limited'; end if;
  update public.routes
  set visibility = case when p_shared then 'public' else 'private' end,
      status = case when p_shared then 'published' else 'draft' end,
      published_at = case when p_shared then coalesce(published_at, now()) else published_at end,
      updated_at = now()
  where id = p_id and owner_id = v_uid;
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------
revoke all on function public.get_place_catalog() from public;
revoke all on function public.get_home_feed(timestamptz, int) from public;
revoke all on function public.get_guides() from public;
revoke all on function public.get_profile_routes(uuid) from public;
revoke all on function public.get_my_routes() from public;
revoke all on function public.amenities_near(double precision, double precision, text, double precision, int) from public;
revoke all on function public.toggle_follow(uuid) from public;
revoke all on function public.upsert_my_route(uuid, text, text, jsonb, jsonb, int, int, text[]) from public;
revoke all on function public.delete_my_route(uuid) from public;
revoke all on function public.set_route_shared(uuid, boolean) from public;

grant execute on function public.get_place_catalog() to anon, authenticated;
grant execute on function public.get_home_feed(timestamptz, int) to anon, authenticated;
grant execute on function public.get_guides() to anon, authenticated;
grant execute on function public.get_profile_routes(uuid) to anon, authenticated;
grant execute on function public.get_my_routes() to authenticated;
grant execute on function public.amenities_near(double precision, double precision, text, double precision, int) to anon, authenticated;
grant execute on function public.toggle_follow(uuid) to authenticated;
grant execute on function public.upsert_my_route(uuid, text, text, jsonb, jsonb, int, int, text[]) to authenticated;
grant execute on function public.delete_my_route(uuid) to authenticated;
grant execute on function public.set_route_shared(uuid, boolean) to authenticated;
