-- Store both English and Traditional Chinese route titles, descriptions and stop tips so posts and
-- saved routes automatically display in the reader's current app language.

drop function if exists public.upsert_my_route(uuid, text, text, jsonb, jsonb, int, int, text[]);

create or replace function public.upsert_my_route(
  p_id uuid,
  p_title text,
  p_description text,
  p_stops jsonb,
  p_legs jsonb,
  p_distance_m int,
  p_duration_min int,
  p_tags text[] default '{}',
  p_title_zh text default '',
  p_description_zh text default ''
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
  v_title text := left(btrim(coalesce(p_title, '')), 120);
  v_title_zh text := left(btrim(coalesce(p_title_zh, '')), 120);
  v_description text := left(coalesce(p_description, ''), 2000);
  v_description_zh text := left(coalesce(p_description_zh, ''), 2000);
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  if char_length(v_title) = 0 then
    v_title := v_title_zh;
  end if;
  if char_length(v_title) = 0 then raise exception 'invalid title'; end if;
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
    route_id, version_no, title, title_zh, description, description_zh,
    stops, legs, distance_m, duration_min, tags, created_by
  ) values (
    p_id, v_next, v_title, nullif(v_title_zh, ''), v_description, nullif(v_description_zh, ''),
    p_stops, coalesce(p_legs, '[]'::jsonb), p_distance_m, p_duration_min, coalesce(p_tags, '{}'), v_uid
  )
  returning id into v_version_id;

  update public.routes set current_version_id = v_version_id, updated_at = now() where id = p_id;
  return private.route_json(p_id, v_uid) || jsonb_build_object('mine', true, 'savedAt', now());
end;
$$;

drop function if exists public.publish_route(uuid, text, text, jsonb, jsonb, int, int, text[]);

create or replace function public.publish_route(
  p_id uuid,
  p_title text,
  p_description text,
  p_stops jsonb,
  p_legs jsonb,
  p_distance_m int,
  p_duration_min int,
  p_tags text[] default '{}',
  p_title_zh text default '',
  p_description_zh text default ''
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_owner uuid;
  v_title text := left(private.clean_post_text(p_title), 120);
  v_title_zh text := left(private.clean_post_text(p_title_zh), 120);
  v_description text := left(private.clean_post_text(p_description), 2000);
  v_description_zh text := left(private.clean_post_text(p_description_zh), 2000);
  v_tags text[];
  v_stops jsonb;
  v_stop_ids text;
  v_tips text;
  v_status text := 'approved';
  v_reason text;
  v_cover jsonb;
  v_version_id uuid;
  v_next int;
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  if char_length(v_title) = 0 then
    v_title := v_title_zh;
  end if;
  if char_length(v_title) = 0 then raise exception 'invalid_title'; end if;
  if jsonb_typeof(p_stops) <> 'array' or jsonb_array_length(p_stops) = 0 or jsonb_array_length(p_stops) > 20 then
    raise exception 'invalid_stops';
  end if;

  select owner_id into v_owner from public.routes where id = p_id;
  if v_owner is not null and v_owner <> v_uid then raise exception 'not_your_route'; end if;

  if not public.check_publish_rate_limit() then raise exception 'rate_limited'; end if;

  -- Clean both English and Chinese tip fields while preserving every other field on each stop.
  select coalesce(jsonb_agg(
           s
             || jsonb_build_object('tip', left(private.clean_post_text(s->>'tip'), 280))
             || case when s ? 'tipZh' then jsonb_build_object('tipZh', left(private.clean_post_text(s->>'tipZh'), 280)) else '{}'::jsonb end
           order by ord), '[]'::jsonb),
         string_agg(s->>'id', ',' order by ord),
         string_agg(concat_ws(E'\n', nullif(s->>'tip', ''), nullif(s->>'tipZh', '')), E'\n' order by ord)
    into v_stops, v_stop_ids, v_tips
  from jsonb_array_elements(p_stops) with ordinality as t(s, ord);

  -- The same stops already live on Home from another of this person's routes.
  if exists (
    select 1
    from public.routes r
    join public.route_versions v on v.id = r.current_version_id
    where r.owner_id = v_uid
      and r.id <> p_id
      and r.status = 'published'
      and r.visibility = 'public'
      and (select string_agg(x->>'id', ',' order by o) from jsonb_array_elements(v.stops) with ordinality as e(x, o)) = v_stop_ids
  ) then
    raise exception 'duplicate_route';
  end if;

  select coalesce(array_agg(distinct tag), '{}')
    into v_tags
  from (
    select left(lower(btrim(private.clean_post_text(t), ' #')), 24) as tag
    from unnest(coalesce(p_tags, '{}')) as t
  ) cleaned
  where char_length(tag) > 0;
  v_tags := v_tags[1:6];

  if private.post_needs_review(concat_ws(E'\n', v_title, v_title_zh, v_description, v_description_zh, v_tips, array_to_string(v_tags, ' '))) then
    v_status := 'review';
    v_reason := 'Flagged words';
  end if;

  if v_owner is null then
    insert into public.routes (id, owner_id, visibility, status)
    values (p_id, v_uid, 'private', 'draft');
  end if;

  select p.photo into v_cover
  from public.pois p
  where p.slug = v_stops->0->>'id' and p.retired_at is null;

  select coalesce(max(version_no), 0) + 1 into v_next from public.route_versions where route_id = p_id;
  insert into public.route_versions (
    route_id, version_no, title, title_zh, description, description_zh,
    stops, legs, distance_m, duration_min, tags,
    cover, moderation_status, moderation_reason, created_by
  ) values (
    p_id, v_next, v_title, nullif(v_title_zh, ''), v_description, nullif(v_description_zh, ''),
    v_stops, coalesce(p_legs, '[]'::jsonb), p_distance_m, p_duration_min, v_tags,
    v_cover, v_status, v_reason, v_uid
  )
  returning id into v_version_id;

  update public.routes
  set current_version_id = v_version_id,
      status = 'published',
      visibility = 'public',
      published_at = now(),
      updated_at = now()
  where id = p_id and owner_id = v_uid;

  update public.profiles set guidelines_accepted_at = coalesce(guidelines_accepted_at, now()) where id = v_uid;

  return jsonb_build_object(
    'moderation_status', v_status,
    'route', private.route_json(p_id, v_uid) || jsonb_build_object('mine', true, 'savedAt', now())
  );
end;
$$;

revoke all on function public.upsert_my_route(uuid, text, text, jsonb, jsonb, int, int, text[], text, text) from public;
grant execute on function public.upsert_my_route(uuid, text, text, jsonb, jsonb, int, int, text[], text, text) to authenticated;
revoke all on function public.publish_route(uuid, text, text, jsonb, jsonb, int, int, text[], text, text) from public;
grant execute on function public.publish_route(uuid, text, text, jsonb, jsonb, int, int, text[], text, text) to authenticated;
