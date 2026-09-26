-- Groups: members, invites, group_cells union, RPCs, realtime broadcast.

create table public.groups (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('couple', 'family', 'friends')),
  name text not null,
  created_by uuid not null references auth.users (id) on delete cascade,
  max_members int not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint groups_max_members_by_kind check (
    (kind = 'couple' and max_members = 2)
    or (kind in ('family', 'friends') and max_members = 10)
  )
);

alter table public.groups enable row level security;

create table public.group_members (
  group_id uuid not null references public.groups (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  role text not null default 'member' check (role in ('owner', 'admin', 'member')),
  share_progress boolean not null default true,
  joined_at timestamptz not null default now(),
  primary key (group_id, user_id)
);

create index group_members_user_idx on public.group_members (user_id);

alter table public.group_members enable row level security;

create table public.group_invites (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.groups (id) on delete cascade,
  code text not null unique,
  created_by uuid not null references auth.users (id) on delete cascade,
  expires_at timestamptz not null,
  max_uses int not null default 10,
  use_count int not null default 0,
  revoked_at timestamptz,
  created_at timestamptz not null default now()
);

create index group_invites_code_idx on public.group_invites (code) where revoked_at is null;

alter table public.group_invites enable row level security;

create table public.group_cells (
  group_id uuid not null references public.groups (id) on delete cascade,
  cell text not null,
  first_visited_on date not null,
  first_user_id uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (group_id, cell)
);

create index group_cells_group_idx on public.group_cells (group_id);

alter table public.group_cells enable row level security;

create table public.group_area_stats (
  group_id uuid not null references public.groups (id) on delete cascade,
  area_id uuid not null references public.areas (id) on delete cascade,
  visited_cells int not null default 0,
  updated_at timestamptz not null default now(),
  primary key (group_id, area_id)
);

alter table public.group_area_stats enable row level security;

-- Membership helper
create or replace function public.is_group_member(p_group_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.group_members m
    where m.group_id = p_group_id and m.user_id = auth.uid()
  );
$$;

revoke all on function public.is_group_member(uuid) from public;
grant execute on function public.is_group_member(uuid) to authenticated;

-- RLS policies
create policy groups_select_member
  on public.groups for select to authenticated
  using (public.is_group_member(id));

create policy group_members_select_member
  on public.group_members for select to authenticated
  using (public.is_group_member(group_id));

create policy group_invites_select_member
  on public.group_invites for select to authenticated
  using (public.is_group_member(group_id));

create policy group_cells_select_member
  on public.group_cells for select to authenticated
  using (public.is_group_member(group_id));

create policy group_area_stats_select_member
  on public.group_area_stats for select to authenticated
  using (public.is_group_member(group_id));

-- Fan-out user_cells -> group_cells
create or replace function private.fanout_user_cells_to_groups()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.group_cells (group_id, cell, first_visited_on, first_user_id)
  select gm.group_id, nc.cell, nc.first_visited_on, nc.user_id
  from new_cells nc
  join public.group_members gm
    on gm.user_id = nc.user_id and gm.share_progress = true
  on conflict do nothing;
  return null;
end;
$$;

create trigger user_cells_fanout_groups
  after insert on public.user_cells
  referencing new table as new_cells
  for each statement
  execute function private.fanout_user_cells_to_groups();

-- group_area_stats from group_cells
create or replace function private.refresh_group_area_stats()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.group_area_stats (group_id, area_id, visited_cells, updated_at)
  select
    i.group_id,
    ac.area_id,
    count(*)::int,
    now()
  from new_group_cells i
  join public.area_cells ac on ac.cell = i.cell
  group by i.group_id, ac.area_id
  on conflict (group_id, area_id) do update
    set visited_cells = public.group_area_stats.visited_cells + excluded.visited_cells,
        updated_at = now();
  return null;
end;
$$;

create trigger group_cells_stats_insert
  after insert on public.group_cells
  referencing new table as new_group_cells
  for each statement
  execute function private.refresh_group_area_stats();

-- Realtime broadcast on group_cells insert (failure-safe)
create or replace function private.broadcast_group_cell()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  begin
    perform realtime.send(
      jsonb_build_object(
        'cell', new.cell,
        'first_visited_on', new.first_visited_on,
        'first_user_id', new.first_user_id
      ),
      'cell_unlocked',
      'group:' || new.group_id::text,
      true
    );
  exception when others then
    -- Never abort the insert if broadcast fails (e.g. missing realtime partition).
    null;
  end;
  return new;
end;
$$;

create trigger group_cells_broadcast
  after insert on public.group_cells
  for each row
  execute function private.broadcast_group_cell();

-- realtime.messages is owned by supabase_admin on hosted projects, so a
-- migration cannot attach RLS here (SQLSTATE 42501). Apply
-- supabase/manual/realtime_messages_rls.sql in the SQL editor instead.
-- Group cell inserts still broadcast; clients also catch up via sync.

-- rebuild_group_cells
create or replace function public.rebuild_group_cells(p_group_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if auth.uid() is null and (select auth.role()) <> 'service_role' then
    raise exception 'not authenticated';
  end if;

  if (select auth.role()) <> 'service_role'
     and not exists (
       select 1 from public.group_members
       where group_id = p_group_id and user_id = auth.uid() and role in ('owner', 'admin')
     )
  then
    raise exception 'not authorized';
  end if;

  delete from public.group_cells where group_id = p_group_id;
  delete from public.group_area_stats where group_id = p_group_id;

  insert into public.group_cells (group_id, cell, first_visited_on, first_user_id)
  select p_group_id, uc.cell, min(uc.first_visited_on), (array_agg(uc.user_id order by uc.first_visited_on))[1]
  from public.user_cells uc
  join public.group_members gm
    on gm.user_id = uc.user_id
   and gm.group_id = p_group_id
   and gm.share_progress = true
  group by uc.cell;
end;
$$;

revoke all on function public.rebuild_group_cells(uuid) from public;
grant execute on function public.rebuild_group_cells(uuid) to authenticated, service_role;

-- RPCs
create or replace function public.create_group(p_kind text, p_name text)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_id uuid;
  v_max int;
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  if p_kind not in ('couple', 'family', 'friends') then
    raise exception 'invalid kind';
  end if;

  if p_kind = 'couple' then
    if exists (
      select 1 from public.group_members gm
      join public.groups g on g.id = gm.group_id
      where gm.user_id = v_uid and g.kind = 'couple'
    ) then
      raise exception 'already in a couple group';
    end if;
    v_max := 2;
  else
    v_max := 10;
  end if;

  insert into public.groups (kind, name, created_by, max_members)
  values (p_kind, left(trim(p_name), 80), v_uid, v_max)
  returning id into v_id;

  insert into public.group_members (group_id, user_id, role, share_progress)
  values (v_id, v_uid, 'owner', true);

  return v_id;
end;
$$;

create or replace function public.create_invite(p_group_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_code text;
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  if not exists (
    select 1 from public.group_members
    where group_id = p_group_id and user_id = v_uid
  ) then
    raise exception 'not a member';
  end if;

  v_code := lower(substr(replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''), 1, 12));

  insert into public.group_invites (group_id, code, created_by, expires_at, max_uses)
  values (p_group_id, v_code, v_uid, now() + interval '7 days', 10);

  return v_code;
end;
$$;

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

  -- backfill this member's cells
  insert into public.group_cells (group_id, cell, first_visited_on, first_user_id)
  select v_group.id, uc.cell, uc.first_visited_on, uc.user_id
  from public.user_cells uc
  where uc.user_id = v_uid
  on conflict do nothing;

  return v_group.id;
end;
$$;

create or replace function public.leave_group(p_group_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  delete from public.group_members where group_id = p_group_id and user_id = v_uid;
  perform public.rebuild_group_cells(p_group_id);
end;
$$;

create or replace function public.remove_member(p_group_id uuid, p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  if not exists (
    select 1 from public.group_members
    where group_id = p_group_id and user_id = v_uid and role in ('owner', 'admin')
  ) then
    raise exception 'not authorized';
  end if;
  delete from public.group_members where group_id = p_group_id and user_id = p_user_id;
  perform public.rebuild_group_cells(p_group_id);
end;
$$;

create or replace function public.set_share_progress(p_group_id uuid, p_share boolean)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  update public.group_members
  set share_progress = p_share
  where group_id = p_group_id and user_id = v_uid;

  if not found then raise exception 'not a member'; end if;

  if p_share then
    insert into public.group_cells (group_id, cell, first_visited_on, first_user_id)
    select p_group_id, uc.cell, uc.first_visited_on, uc.user_id
    from public.user_cells uc
    where uc.user_id = v_uid
    on conflict do nothing;
  else
    perform public.rebuild_group_cells(p_group_id);
  end if;
end;
$$;

revoke all on function public.create_group(text, text) from public;
revoke all on function public.create_invite(uuid) from public;
revoke all on function public.accept_invite(text) from public;
revoke all on function public.leave_group(uuid) from public;
revoke all on function public.remove_member(uuid, uuid) from public;
revoke all on function public.set_share_progress(uuid, boolean) from public;

grant execute on function public.create_group(text, text) to authenticated;
grant execute on function public.create_invite(uuid) to authenticated;
grant execute on function public.accept_invite(text) to authenticated;
grant execute on function public.leave_group(uuid) to authenticated;
grant execute on function public.remove_member(uuid, uuid) to authenticated;
grant execute on function public.set_share_progress(uuid, boolean) to authenticated;
