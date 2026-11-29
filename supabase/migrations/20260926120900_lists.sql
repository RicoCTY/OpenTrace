-- Later A: want-to-go lists, list items with tombstones, openrice_links.

create table public.lists (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users (id) on delete cascade,
  group_id uuid references public.groups (id) on delete cascade,
  title text not null,
  visibility text not null default 'private'
    check (visibility in ('private', 'group')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz
);

create index lists_owner_idx on public.lists (owner_id) where deleted_at is null;

alter table public.lists enable row level security;

create policy lists_select
  on public.lists for select to authenticated
  using (
    deleted_at is null
    and (
      owner_id = (select auth.uid())
      or (
        visibility = 'group'
        and group_id is not null
        and public.is_group_member(group_id)
      )
    )
  );

create policy lists_insert_own
  on public.lists for insert to authenticated
  with check (owner_id = (select auth.uid()));

create policy lists_update_own
  on public.lists for update to authenticated
  using (owner_id = (select auth.uid()))
  with check (owner_id = (select auth.uid()));

create table public.list_items (
  id uuid primary key default gen_random_uuid(),
  list_id uuid not null references public.lists (id) on delete cascade,
  kind text not null check (kind in ('poi', 'amenity', 'openrice', 'apple_place', 'note')),
  ref_id text,
  title text not null,
  subtitle text,
  geom extensions.geography(Point, 4326),
  attrs jsonb not null default '{}'::jsonb,
  sort_order int not null default 0,
  created_by uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  -- Tombstone for offline sync: soft-delete instead of hard delete
  deleted_at timestamptz
);

create index list_items_list_idx on public.list_items (list_id) where deleted_at is null;
create index list_items_updated_idx on public.list_items (list_id, updated_at);

alter table public.list_items enable row level security;

create policy list_items_select
  on public.list_items for select to authenticated
  using (
    exists (
      select 1 from public.lists l
      where l.id = list_id
        and l.deleted_at is null
        and (
          l.owner_id = (select auth.uid())
          or (
            l.visibility = 'group'
            and l.group_id is not null
            and public.is_group_member(l.group_id)
          )
        )
    )
  );

create policy list_items_mutate
  on public.list_items for all to authenticated
  using (
    exists (
      select 1 from public.lists l
      where l.id = list_id
        and (
          l.owner_id = (select auth.uid())
          or (
            l.visibility = 'group'
            and l.group_id is not null
            and public.is_group_member(l.group_id)
          )
        )
    )
  )
  with check (
    created_by = (select auth.uid())
    and exists (
      select 1 from public.lists l
      where l.id = list_id
        and (
          l.owner_id = (select auth.uid())
          or (
            l.visibility = 'group'
            and l.group_id is not null
            and public.is_group_member(l.group_id)
          )
        )
    )
  );

-- OpenRice links: user-pasted only; never fetched server-side
create table public.openrice_links (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  openrice_id text,
  url text not null,
  name text not null,
  apple_place_id text,
  geom extensions.geography(Point, 4326),
  created_at timestamptz not null default now(),
  unique (user_id, url)
);

alter table public.openrice_links enable row level security;

create policy openrice_links_own
  on public.openrice_links for all to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));
