-- Uploading a route to the community goes through the publish-route function, which checks the text
-- with Content Safety and records the result with the service role. A client writing straight to
-- route_versions can only create pending versions, so nobody can approve their own route.

create or replace function private.route_versions_force_pending()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if current_user in ('authenticated', 'anon') then
    new.moderation_status := 'pending';
    new.moderation_reason := null;
  end if;
  return new;
end;
$$;

drop trigger if exists route_versions_force_pending on public.route_versions;
create trigger route_versions_force_pending
  before insert on public.route_versions
  for each row execute function private.route_versions_force_pending();

-- Same shape as before, plus the current version's moderation result so the owner can see
-- whether an uploaded route is live on Home or still in review.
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
    'moderationStatus', case when r.owner_id = p_uid then v.moderation_status end,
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
