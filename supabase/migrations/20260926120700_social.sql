-- Social: routes, likes, saves, follows, blocks, rankings, feed RPCs.

create table public.routes (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users (id) on delete cascade,
  visibility text not null default 'private'
    check (visibility in ('public', 'unlisted', 'group', 'private')),
  group_id uuid references public.groups (id) on delete set null,
  status text not null default 'draft'
    check (status in ('draft', 'published', 'hidden', 'removed')),
  current_version_id uuid,
  root_route_id uuid references public.routes (id) on delete set null,
  remixed_from_version_id uuid,
  like_count int not null default 0,
  save_count int not null default 0,
  remix_count int not null default 0,
  walk_count int not null default 0,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index routes_owner_idx on public.routes (owner_id);
create index routes_status_visibility_idx on public.routes (status, visibility, published_at desc);

create table public.route_versions (
  id uuid primary key default gen_random_uuid(),
  route_id uuid not null references public.routes (id) on delete cascade,
  version_no int not null,
  title text not null,
  description text,
  stops jsonb not null default '[]'::jsonb,
  legs jsonb not null default '[]'::jsonb,
  path jsonb,
  distance_m int,
  duration_min int,
  districts text[] not null default '{}',
  tags text[] not null default '{}',
  cover_path text,
  moderation_status text not null default 'pending'
    check (moderation_status in ('pending', 'approved', 'rejected', 'review')),
  moderation_reason text,
  created_by uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (route_id, version_no)
);

alter table public.routes
  add constraint routes_current_version_fk
  foreign key (current_version_id) references public.route_versions (id)
  on delete set null deferrable initially deferred;

alter table public.routes
  add constraint routes_remixed_from_fk
  foreign key (remixed_from_version_id) references public.route_versions (id)
  on delete set null;

create index route_versions_route_idx on public.route_versions (route_id);

create table public.route_likes (
  route_id uuid not null references public.routes (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (route_id, user_id)
);

create table public.route_saves (
  route_id uuid not null references public.routes (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (route_id, user_id)
);

create table public.follows (
  follower_id uuid not null references auth.users (id) on delete cascade,
  following_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (follower_id, following_id),
  check (follower_id <> following_id)
);

create table public.blocks (
  blocker_id uuid not null references auth.users (id) on delete cascade,
  blocked_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);

alter table public.routes enable row level security;
alter table public.route_versions enable row level security;
alter table public.route_likes enable row level security;
alter table public.route_saves enable row level security;
alter table public.follows enable row level security;
alter table public.blocks enable row level security;

create or replace function private.is_blocked(a uuid, b uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.blocks
    where (blocker_id = a and blocked_id = b)
       or (blocker_id = b and blocked_id = a)
  );
$$;

-- Route visibility
create policy routes_select
  on public.routes for select to anon, authenticated
  using (
    (
      status = 'published'
      and visibility = 'public'
      and (
        (select auth.uid()) is null
        or not private.is_blocked((select auth.uid()), owner_id)
      )
    )
    or owner_id = (select auth.uid())
    or (
      visibility = 'group'
      and group_id is not null
      and public.is_group_member(group_id)
    )
  );

create policy routes_insert_own
  on public.routes for insert to authenticated
  with check (owner_id = (select auth.uid()));

create policy routes_update_own
  on public.routes for update to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));

create policy route_versions_select
  on public.route_versions for select to anon, authenticated
  using (
    exists (
      select 1 from public.routes r
      where r.id = route_id
        and (
          (
            r.status = 'published'
            and r.visibility = 'public'
            and moderation_status = 'approved'
            and (
              (select auth.uid()) is null
              or not private.is_blocked((select auth.uid()), r.owner_id)
            )
          )
          or r.owner_id = (select auth.uid())
          or (
            r.visibility = 'group'
            and r.group_id is not null
            and public.is_group_member(r.group_id)
          )
        )
    )
  );

create policy route_versions_insert_own
  on public.route_versions for insert to authenticated
  with check (
    created_by = (select auth.uid())
    and exists (
      select 1 from public.routes r
      where r.id = route_id and r.owner_id = (select auth.uid())
    )
  );

create policy route_likes_select
  on public.route_likes for select to authenticated
  using (true);

create policy route_likes_mutate_own
  on public.route_likes for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy route_saves_select_own
  on public.route_saves for select to authenticated
  using (user_id = (select auth.uid()));

create policy route_saves_mutate_own
  on public.route_saves for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy follows_select
  on public.follows for select to authenticated
  using (true);

create policy follows_mutate_own
  on public.follows for all to authenticated
  using (follower_id = (select auth.uid()))
  with check (follower_id = (select auth.uid()));

create policy blocks_select_own
  on public.blocks for select to authenticated
  using (blocker_id = (select auth.uid()));

create policy blocks_mutate_own
  on public.blocks for all to authenticated
  using (blocker_id = (select auth.uid()))
  with check (blocker_id = (select auth.uid()));

-- Counter triggers
create or replace function private.bump_route_like()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    update public.routes set like_count = like_count + 1 where id = new.route_id;
  elsif tg_op = 'DELETE' then
    update public.routes set like_count = greatest(0, like_count - 1) where id = old.route_id;
  end if;
  return null;
end;
$$;

create trigger route_likes_count after insert or delete on public.route_likes
  for each row execute function private.bump_route_like();

create or replace function private.bump_route_save()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    update public.routes set save_count = save_count + 1 where id = new.route_id;
  elsif tg_op = 'DELETE' then
    update public.routes set save_count = greatest(0, save_count - 1) where id = old.route_id;
  end if;
  return null;
end;
$$;

create trigger route_saves_count after insert or delete on public.route_saves
  for each row execute function private.bump_route_save();

-- Rankings materialized view
create materialized view public.route_rankings as
select
  r.id as route_id,
  r.owner_id,
  r.published_at,
  r.like_count,
  r.save_count,
  r.remix_count,
  r.walk_count,
  (
    r.like_count * 3.0
    + r.save_count * 4.0
    + r.remix_count * 5.0
    + r.walk_count * 2.0
  ) * exp(
    -extract(epoch from (now() - coalesce(r.published_at, r.created_at))) / 86400.0 / 14.0
  ) as score
from public.routes r
where r.status = 'published' and r.visibility = 'public';

create unique index route_rankings_pk on public.route_rankings (route_id);
create index route_rankings_score_idx on public.route_rankings (score desc);

-- Publish rate-limit helper
create or replace function public.check_publish_rate_limit()
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_age_days numeric;
  v_max int;
begin
  if v_uid is null then return false; end if;

  select extract(epoch from (now() - created_at)) / 86400.0
  into v_age_days
  from auth.users where id = v_uid;

  v_max := case when coalesce(v_age_days, 0) < 7 then 3 else 10 end;

  return public.check_rate_limit('publish_route', v_uid, v_max, 86400);
end;
$$;

revoke all on function public.check_publish_rate_limit() from public;
grant execute on function public.check_publish_rate_limit() to authenticated;

-- Feed
create or replace function public.get_feed(
  p_mode text,
  p_district text,
  p_tags text[],
  p_cursor timestamptz
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_rows jsonb;
begin
  if p_mode not in ('discover', 'following', 'saved') then
    raise exception 'invalid mode';
  end if;

  with base as (
    select
      r.id,
      r.owner_id,
      r.published_at,
      r.like_count,
      r.save_count,
      r.remix_count,
      r.walk_count,
      v.title,
      v.description,
      v.districts,
      v.tags,
      v.cover_path,
      v.duration_min,
      v.distance_m,
      coalesce(rr.score, 0) as score
    from public.routes r
    join public.route_versions v on v.id = r.current_version_id
    left join public.route_rankings rr on rr.route_id = r.id
    where r.status = 'published'
      and r.visibility = 'public'
      and v.moderation_status = 'approved'
      and (p_cursor is null or r.published_at < p_cursor)
      and (
        p_district is null
        or p_district = any (v.districts)
      )
      and (
        p_tags is null
        or cardinality(p_tags) = 0
        or v.tags && p_tags
      )
      and (
        v_uid is null
        or not private.is_blocked(v_uid, r.owner_id)
      )
      and not exists (
        select 1 from public.user_restrictions ur
        where ur.user_id = r.owner_id
          and ur.kind in ('publish_ban', 'reduced_reach')
          and (ur.expires_at is null or ur.expires_at > now())
          and ur.kind = 'publish_ban'
      )
      and (
        p_mode <> 'following'
        or (
          v_uid is not null
          and exists (
            select 1 from public.follows f
            where f.follower_id = v_uid and f.following_id = r.owner_id
          )
        )
      )
      and (
        p_mode <> 'saved'
        or (
          v_uid is not null
          and exists (
            select 1 from public.route_saves s
            where s.user_id = v_uid and s.route_id = r.id
          )
        )
      )
    order by
      case when p_mode = 'discover' then coalesce(rr.score, 0) else 0 end desc,
      r.published_at desc
    limit 30
  )
  select coalesce(jsonb_agg(to_jsonb(base)), '[]'::jsonb) into v_rows from base;

  return jsonb_build_object(
    'items', v_rows,
    'next_cursor', (
      select min(published_at) from jsonb_to_recordset(v_rows)
        as x(published_at timestamptz)
    )
  );
end;
$$;

-- user_restrictions referenced before moderation migration — create stub table
create table if not exists public.user_restrictions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null,
  reason text,
  expires_at timestamptz,
  created_by uuid references auth.users (id) on delete set null,
  created_at timestamptz not null default now()
);

alter table public.user_restrictions enable row level security;

revoke all on function public.get_feed(text, text, text[], timestamptz) from public;
grant execute on function public.get_feed(text, text, text[], timestamptz) to anon, authenticated;

create or replace function public.toggle_like(p_route_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  if exists (select 1 from public.route_likes where route_id = p_route_id and user_id = v_uid) then
    delete from public.route_likes where route_id = p_route_id and user_id = v_uid;
    return false;
  else
    insert into public.route_likes (route_id, user_id) values (p_route_id, v_uid);
    return true;
  end if;
end;
$$;

create or replace function public.toggle_save(p_route_id uuid)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  if exists (select 1 from public.route_saves where route_id = p_route_id and user_id = v_uid) then
    delete from public.route_saves where route_id = p_route_id and user_id = v_uid;
    return false;
  else
    insert into public.route_saves (route_id, user_id) values (p_route_id, v_uid);
    return true;
  end if;
end;
$$;

create or replace function public.follow_user(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  if private.is_blocked(v_uid, p_user_id) then raise exception 'blocked'; end if;
  insert into public.follows (follower_id, following_id)
  values (v_uid, p_user_id) on conflict do nothing;
end;
$$;

create or replace function public.block_user(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  insert into public.blocks (blocker_id, blocked_id)
  values (v_uid, p_user_id) on conflict do nothing;
  delete from public.follows
  where (follower_id = v_uid and following_id = p_user_id)
     or (follower_id = p_user_id and following_id = v_uid);
end;
$$;

create or replace function public.record_route_walk(p_route_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null then raise exception 'not authenticated'; end if;
  update public.routes set walk_count = walk_count + 1 where id = p_route_id;
end;
$$;

revoke all on function public.toggle_like(uuid) from public;
revoke all on function public.toggle_save(uuid) from public;
revoke all on function public.follow_user(uuid) from public;
revoke all on function public.block_user(uuid) from public;
revoke all on function public.record_route_walk(uuid) from public;

grant execute on function public.toggle_like(uuid) to authenticated;
grant execute on function public.toggle_save(uuid) to authenticated;
grant execute on function public.follow_user(uuid) to authenticated;
grant execute on function public.block_user(uuid) to authenticated;
grant execute on function public.record_route_walk(uuid) to authenticated;

-- Storage bucket route-covers
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'route-covers',
  'route-covers',
  true,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do nothing;

create policy route_covers_select
  on storage.objects for select to anon, authenticated
  using (bucket_id = 'route-covers');

create policy route_covers_insert_own
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'route-covers'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy route_covers_update_own
  on storage.objects for update to authenticated
  using (
    bucket_id = 'route-covers'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'route-covers'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create policy route_covers_delete_own
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'route-covers'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );
