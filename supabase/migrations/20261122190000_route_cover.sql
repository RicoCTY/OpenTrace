-- A published route keeps the cover it was given. Demo posts store the first stop's
-- catalog photo here, and publishing a route snapshots the same photo, so the post
-- image comes back from the database instead of being chosen again on the device.

alter table public.route_versions add column if not exists cover jsonb;

comment on column public.route_versions.cover is
  'Published cover, same shape as pois.photo: {small, large, author, license, page}.';

update public.route_versions v
set cover = p.photo
from public.pois p
where v.cover is null
  and p.photo is not null
  and p.retired_at is null
  and p.slug = v.stops->0->>'id';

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
    'cover', coalesce(
      v.cover,
      (
        select p.photo
        from public.pois p
        where p.slug = v.stops->0->>'id'
          and p.retired_at is null
      )
    ),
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
