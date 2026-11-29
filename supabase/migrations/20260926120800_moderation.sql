-- Moderation: reports, events, restrictions, moderator RPCs.

-- user_restrictions may already exist from social migration
do $$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'user_restrictions' and column_name = 'kind'
  ) then
    create table public.user_restrictions (
      id uuid primary key default gen_random_uuid(),
      user_id uuid not null references auth.users (id) on delete cascade,
      kind text not null,
      reason text,
      expires_at timestamptz,
      created_by uuid references auth.users (id) on delete set null,
      created_at timestamptz not null default now()
    );
  end if;
end;
$$;

alter table public.user_restrictions
  drop constraint if exists user_restrictions_kind_check;

alter table public.user_restrictions
  add constraint user_restrictions_kind_check
  check (kind in ('publish_ban', 'reduced_reach', 'comment_ban'));

create index if not exists user_restrictions_user_idx
  on public.user_restrictions (user_id, expires_at);

create table public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references auth.users (id) on delete cascade,
  target_type text not null check (target_type in ('route', 'profile', 'amenity', 'group')),
  target_id uuid not null,
  reason text not null check (reason in (
    'spam', 'harassment', 'hate', 'sexual', 'misinfo', 'other'
  )),
  details text,
  status text not null default 'open'
    check (status in ('open', 'reviewing', 'resolved', 'dismissed')),
  created_at timestamptz not null default now(),
  resolved_at timestamptz,
  unique (reporter_id, target_type, target_id)
);

create index reports_target_idx on public.reports (target_type, target_id, status);
create index reports_status_idx on public.reports (status, created_at);

alter table public.reports enable row level security;

create policy reports_insert_own
  on public.reports for insert to authenticated
  with check (reporter_id = (select auth.uid()));

create policy reports_select_own
  on public.reports for select to authenticated
  using (reporter_id = (select auth.uid()) or public.is_moderator());

create table public.moderation_events (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid references auth.users (id) on delete set null,
  action text not null,
  target_type text not null,
  target_id uuid not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index moderation_events_created_idx on public.moderation_events (created_at desc);

alter table public.moderation_events enable row level security;

create policy moderation_events_select_mod
  on public.moderation_events for select to authenticated
  using (public.is_moderator());

-- Auto-hide route after 3 distinct reports
create or replace function private.auto_hide_on_reports()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count int;
begin
  if new.target_type = 'route' then
    select count(distinct reporter_id) into v_count
    from public.reports
    where target_type = 'route' and target_id = new.target_id and status = 'open';

    if v_count >= 3 then
      update public.routes set status = 'hidden', updated_at = now()
      where id = new.target_id and status = 'published';

      insert into public.moderation_events (actor_id, action, target_type, target_id, details)
      values (
        new.reporter_id,
        'auto_hide',
        'route',
        new.target_id,
        jsonb_build_object('report_count', v_count)
      );
    end if;
  end if;
  return new;
end;
$$;

create trigger reports_auto_hide
  after insert on public.reports
  for each row execute function private.auto_hide_on_reports();

create or replace function public.report_content(
  p_target_type text,
  p_target_id uuid,
  p_reason text,
  p_details text default null
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
begin
  if v_uid is null then raise exception 'not authenticated'; end if;

  insert into public.reports (reporter_id, target_type, target_id, reason, details)
  values (v_uid, p_target_type, p_target_id, p_reason, p_details)
  on conflict (reporter_id, target_type, target_id) do update
    set details = excluded.details
  returning id into v_id;

  return v_id;
end;
$$;

create or replace function public.mod_approve_route(p_route_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_moderator() then raise exception 'moderator only'; end if;

  update public.route_versions
  set moderation_status = 'approved', moderation_reason = null
  where id = (select current_version_id from public.routes where id = p_route_id);

  update public.routes
  set status = 'published', updated_at = now()
  where id = p_route_id;

  insert into public.moderation_events (actor_id, action, target_type, target_id)
  values (auth.uid(), 'approve', 'route', p_route_id);
end;
$$;

create or replace function public.mod_hide_route(p_route_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_moderator() then raise exception 'moderator only'; end if;

  update public.routes set status = 'hidden', updated_at = now() where id = p_route_id;

  update public.route_versions
  set moderation_status = 'rejected', moderation_reason = p_reason
  where id = (select current_version_id from public.routes where id = p_route_id);

  insert into public.moderation_events (actor_id, action, target_type, target_id, details)
  values (auth.uid(), 'hide', 'route', p_route_id, jsonb_build_object('reason', p_reason));
end;
$$;

create or replace function public.mod_remove_route(p_route_id uuid, p_reason text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_moderator() then raise exception 'moderator only'; end if;

  update public.routes set status = 'removed', updated_at = now() where id = p_route_id;

  insert into public.moderation_events (actor_id, action, target_type, target_id, details)
  values (auth.uid(), 'remove', 'route', p_route_id, jsonb_build_object('reason', p_reason));
end;
$$;

create or replace function public.mod_restrict_user(
  p_user_id uuid,
  p_kind text,
  p_days int,
  p_reason text
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id uuid;
begin
  if not public.is_moderator() then raise exception 'moderator only'; end if;

  insert into public.user_restrictions (user_id, kind, reason, expires_at, created_by)
  values (
    p_user_id,
    p_kind,
    p_reason,
    case when p_days is null then null else now() + make_interval(days => p_days) end,
    auth.uid()
  )
  returning id into v_id;

  insert into public.moderation_events (actor_id, action, target_type, target_id, details)
  values (
    auth.uid(),
    'restrict',
    'user',
    p_user_id,
    jsonb_build_object('kind', p_kind, 'days', p_days, 'reason', p_reason)
  );

  return v_id;
end;
$$;

create or replace function public.mod_queue(p_limit int default 50)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not public.is_moderator() then raise exception 'moderator only'; end if;

  return coalesce((
    select jsonb_agg(row_to_json(q)::jsonb)
    from (
      select
        r.id as route_id,
        r.status,
        v.title,
        v.moderation_status,
        v.moderation_reason,
        (
          select count(*) from public.reports rp
          where rp.target_type = 'route' and rp.target_id = r.id and rp.status = 'open'
        ) as open_reports,
        r.updated_at
      from public.routes r
      join public.route_versions v on v.id = r.current_version_id
      where v.moderation_status in ('pending', 'review')
         or r.status = 'hidden'
         or exists (
           select 1 from public.reports rp
           where rp.target_type = 'route' and rp.target_id = r.id and rp.status = 'open'
         )
      order by r.updated_at desc
      limit greatest(1, least(coalesce(p_limit, 50), 200))
    ) q
  ), '[]'::jsonb);
end;
$$;

revoke all on function public.report_content(text, uuid, text, text) from public;
revoke all on function public.mod_approve_route(uuid) from public;
revoke all on function public.mod_hide_route(uuid, text) from public;
revoke all on function public.mod_remove_route(uuid, text) from public;
revoke all on function public.mod_restrict_user(uuid, text, int, text) from public;
revoke all on function public.mod_queue(int) from public;

grant execute on function public.report_content(text, uuid, text, text) to authenticated;
grant execute on function public.mod_approve_route(uuid) to authenticated;
grant execute on function public.mod_hide_route(uuid, text) to authenticated;
grant execute on function public.mod_remove_route(uuid, text) to authenticated;
grant execute on function public.mod_restrict_user(uuid, text, int, text) to authenticated;
grant execute on function public.mod_queue(int) to authenticated;

-- Patch accept_invite to check blocks now that blocks exists
create or replace function public.accept_invite(p_code text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_inv public.group_invites%rowtype;
  v_group public.groups%rowtype;
  v_member_count int;
begin
  if v_uid is null then raise exception 'not authenticated'; end if;

  select * into v_inv from public.group_invites
  where code = p_code and revoked_at is null
  for update;

  if not found then raise exception 'invalid invite'; end if;
  if v_inv.expires_at < now() then raise exception 'invite expired'; end if;
  if v_inv.use_count >= v_inv.max_uses then raise exception 'invite exhausted'; end if;

  select * into v_group from public.groups where id = v_inv.group_id;

  if private.is_blocked(v_uid, v_group.created_by) then
    raise exception 'blocked';
  end if;

  select count(*) into v_member_count from public.group_members where group_id = v_group.id;
  if v_member_count >= v_group.max_members then raise exception 'group full'; end if;

  if v_group.kind = 'couple' and exists (
    select 1 from public.group_members gm
    join public.groups g on g.id = gm.group_id
    where gm.user_id = v_uid and g.kind = 'couple'
  ) then
    raise exception 'already in a couple group';
  end if;

  insert into public.group_members (group_id, user_id, role, share_progress)
  values (v_group.id, v_uid, 'member', true)
  on conflict do nothing;

  update public.group_invites set use_count = use_count + 1 where id = v_inv.id;

  insert into public.group_cells (group_id, cell, first_visited_on, first_user_id)
  select v_group.id, uc.cell, uc.first_visited_on, uc.user_id
  from public.user_cells uc
  where uc.user_id = v_uid
  on conflict do nothing;

  return v_group.id;
end;
$$;
