-- Progress: areas, area_cells, user_cells, stats, record_cells.

create table public.areas (
  id uuid primary key default gen_random_uuid(),
  kind text not null check (kind in ('district', 'neighbourhood', 'city')),
  parent_id uuid references public.areas (id) on delete set null,
  code text not null unique,
  name_en text not null,
  name_zh text not null,
  geom extensions.geometry(MultiPolygon, 4326) not null,
  cell_count int not null default 0,
  version int not null default 1,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index areas_geom_idx on public.areas using gist (geom);
create index areas_parent_idx on public.areas (parent_id);
create index areas_kind_idx on public.areas (kind);

alter table public.areas enable row level security;

create policy areas_select
  on public.areas for select to anon, authenticated
  using (true);

create table public.area_cells (
  cell text not null,
  area_id uuid not null references public.areas (id) on delete cascade,
  primary key (cell, area_id)
);

create index area_cells_area_idx on public.area_cells (area_id);
create index area_cells_cell_idx on public.area_cells (cell);

alter table public.area_cells enable row level security;

create policy area_cells_select
  on public.area_cells for select to anon, authenticated
  using (true);

create table public.user_cells (
  user_id uuid not null references auth.users (id) on delete cascade,
  cell text not null,
  first_visited_on date not null,
  created_at timestamptz not null default now(),
  primary key (user_id, cell)
);

create index user_cells_user_day on public.user_cells (user_id, first_visited_on);
create index user_cells_cell on public.user_cells (cell);

alter table public.user_cells enable row level security;

create policy user_cells_select_own
  on public.user_cells for select to authenticated
  using (user_id = (select auth.uid()));

create policy user_cells_insert_own
  on public.user_cells for insert to authenticated
  with check (user_id = (select auth.uid()));

create table public.user_area_stats (
  user_id uuid not null references auth.users (id) on delete cascade,
  area_id uuid not null references public.areas (id) on delete cascade,
  visited_cells int not null default 0,
  updated_at timestamptz not null default now(),
  primary key (user_id, area_id)
);

alter table public.user_area_stats enable row level security;

create policy user_area_stats_select_own
  on public.user_area_stats for select to authenticated
  using (user_id = (select auth.uid()));

create or replace function private.refresh_user_area_stats()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.user_area_stats (user_id, area_id, visited_cells, updated_at)
  select
    i.user_id,
    ac.area_id,
    count(*)::int,
    now()
  from new_cells i
  join public.area_cells ac on ac.cell = i.cell
  group by i.user_id, ac.area_id
  on conflict (user_id, area_id) do update
    set visited_cells = public.user_area_stats.visited_cells + excluded.visited_cells,
        updated_at = now();
  return null;
end;
$$;

create trigger user_cells_stats_insert
  after insert on public.user_cells
  referencing new table as new_cells
  for each statement
  execute function private.refresh_user_area_stats();

create table public.user_cell_anomalies (
  id bigserial primary key,
  user_id uuid not null references auth.users (id) on delete cascade,
  day date not null,
  cell_count int not null,
  flagged_at timestamptz not null default now(),
  unique (user_id, day)
);

alter table public.user_cell_anomalies enable row level security;

-- Plan-exact insert logic (text[] cells, cap 2000, only known area_cells,
-- on conflict do nothing) plus auth check and >1000 cells/day anomaly flag.
create or replace function public.record_cells(p_cells text[], p_day date)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_inserted int;
  v_day_count int;
begin
  if v_uid is null then
    raise exception 'not authenticated';
  end if;

  with ins as (
    insert into public.user_cells (user_id, cell, first_visited_on)
    select v_uid, c, p_day
    from unnest(p_cells[1:2000]) as c
    where exists (select 1 from public.area_cells a where a.cell = c)
    on conflict do nothing
    returning 1
  )
  select count(*)::int into v_inserted from ins;

  select count(*)::int into v_day_count
  from public.user_cells
  where user_id = v_uid and first_visited_on = p_day;

  if v_day_count > 1000 then
    insert into public.user_cell_anomalies (user_id, day, cell_count)
    values (v_uid, p_day, v_day_count)
    on conflict (user_id, day) do update
      set cell_count = excluded.cell_count,
          flagged_at = now();
  end if;

  return coalesce(v_inserted, 0);
end;
$$;

revoke all on function public.record_cells(text[], date) from public;
grant execute on function public.record_cells(text[], date) to authenticated;

comment on function public.record_cells(text[], date) is
  'Accepts only known area_cells, caps at 2000, on conflict do nothing; flags >1000 cells/day.';
