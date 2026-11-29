-- Transit stops, routes, MTR, plan_transit_leg.

create table public.transit_stops (
  id text primary key,
  operator text not null,
  name_en text not null,
  name_zh text,
  geom extensions.geography(Point, 4326) not null,
  attrs jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

create index transit_stops_geom_idx on public.transit_stops using gist (geom);

alter table public.transit_stops enable row level security;
create policy transit_stops_select on public.transit_stops
  for select to anon, authenticated using (true);

create table public.transit_routes (
  id text primary key,
  operator text not null,
  route_short_name text not null,
  route_long_name_en text,
  route_long_name_zh text,
  mode text not null check (mode in ('bus', 'minibus', 'tram', 'ferry', 'other')),
  direction text,
  attrs jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);

alter table public.transit_routes enable row level security;
create policy transit_routes_select on public.transit_routes
  for select to anon, authenticated using (true);

create table public.transit_route_stops (
  route_id text not null references public.transit_routes (id) on delete cascade,
  stop_id text not null references public.transit_stops (id) on delete cascade,
  stop_sequence int not null,
  primary key (route_id, stop_sequence),
  unique (route_id, stop_id, stop_sequence)
);

create index transit_route_stops_stop_idx on public.transit_route_stops (stop_id);

alter table public.transit_route_stops enable row level security;
create policy transit_route_stops_select on public.transit_route_stops
  for select to anon, authenticated using (true);

create table public.transit_headways (
  route_id text not null references public.transit_routes (id) on delete cascade,
  day_type text not null default 'weekday',
  start_time time not null,
  end_time time not null,
  headway_sec int not null,
  primary key (route_id, day_type, start_time)
);

alter table public.transit_headways enable row level security;
create policy transit_headways_select on public.transit_headways
  for select to anon, authenticated using (true);

create table public.mtr_stations (
  id text primary key,
  line_code text not null,
  name_en text not null,
  name_zh text,
  geom extensions.geography(Point, 4326) not null,
  sequence int,
  updated_at timestamptz not null default now()
);

create index mtr_stations_geom_idx on public.mtr_stations using gist (geom);

alter table public.mtr_stations enable row level security;
create policy mtr_stations_select on public.mtr_stations
  for select to anon, authenticated using (true);

create table public.mtr_exits (
  id text primary key,
  station_id text not null references public.mtr_stations (id) on delete cascade,
  exit_label text,
  geom extensions.geography(Point, 4326) not null,
  updated_at timestamptz not null default now()
);

create index mtr_exits_geom_idx on public.mtr_exits using gist (geom);
create index mtr_exits_station_idx on public.mtr_exits (station_id);

alter table public.mtr_exits enable row level security;
create policy mtr_exits_select on public.mtr_exits
  for select to anon, authenticated using (true);

create table public.mtr_travel_times (
  from_station_id text not null references public.mtr_stations (id) on delete cascade,
  to_station_id text not null references public.mtr_stations (id) on delete cascade,
  duration_sec int not null,
  interchange boolean not null default false,
  primary key (from_station_id, to_station_id)
);

alter table public.mtr_travel_times enable row level security;
create policy mtr_travel_times_select on public.mtr_travel_times
  for select to anon, authenticated using (true);

create or replace function public.plan_transit_leg(
  p_from_lat double precision,
  p_from_lon double precision,
  p_to_lat double precision,
  p_to_lon double precision,
  p_depart_at timestamptz,
  p_modes text[]
)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_from extensions.geography :=
    extensions.st_setsrid(extensions.st_makepoint(p_from_lon, p_from_lat), 4326)::extensions.geography;
  v_to extensions.geography :=
    extensions.st_setsrid(extensions.st_makepoint(p_to_lon, p_to_lat), 4326)::extensions.geography;
  v_options jsonb := '[]'::jsonb;
  v_walk_speed_m_per_min constant double precision := 80.0; -- ~4.8 km/h
  r record;
  v_score double precision;
  v_walk_to int;
  v_walk_from int;
  v_ride int;
  v_wait int;
  v_headway int;
begin
  -- MTR: exits within 800 m of both ends
  if p_modes is null or 'mtr' = any (p_modes) or 'any' = any (p_modes) then
    for r in
      select
        e1.id as from_exit_id,
        e1.station_id as from_station_id,
        e2.id as to_exit_id,
        e2.station_id as to_station_id,
        extensions.st_distance(e1.geom, v_from) as walk_to_m,
        extensions.st_distance(e2.geom, v_to) as walk_from_m,
        coalesce(tt.duration_sec, 600) as ride_sec,
        coalesce(h.headway_sec, 240) as headway_sec,
        s1.name_en as from_name,
        s2.name_en as to_name,
        s1.line_code
      from public.mtr_exits e1
      join public.mtr_stations s1 on s1.id = e1.station_id
      join public.mtr_exits e2 on true
      join public.mtr_stations s2 on s2.id = e2.station_id
      left join public.mtr_travel_times tt
        on tt.from_station_id = e1.station_id and tt.to_station_id = e2.station_id
      left join lateral (
        select 240 as headway_sec
      ) h on true
      where extensions.st_dwithin(e1.geom, v_from, 800)
        and extensions.st_dwithin(e2.geom, v_to, 800)
        and e1.station_id <> e2.station_id
      order by
        extensions.st_distance(e1.geom, v_from)
        + coalesce(tt.duration_sec, 600)
        + extensions.st_distance(e2.geom, v_to)
        + coalesce(h.headway_sec, 240) / 2.0
      limit 5
    loop
      v_walk_to := greatest(1, ceil(r.walk_to_m / v_walk_speed_m_per_min)::int);
      v_walk_from := greatest(1, ceil(r.walk_from_m / v_walk_speed_m_per_min)::int);
      v_ride := ceil(r.ride_sec / 60.0)::int;
      v_wait := ceil(r.headway_sec / 120.0)::int; -- half headway in minutes
      v_score := v_walk_to + v_wait + v_ride + v_walk_from;

      v_options := v_options || jsonb_build_array(jsonb_build_object(
        'mode', 'mtr',
        'score_min', v_score,
        'walk_to_min', v_walk_to,
        'wait_min', v_wait,
        'ride_min', v_ride,
        'walk_from_min', v_walk_from,
        'from_exit_id', r.from_exit_id,
        'to_exit_id', r.to_exit_id,
        'from_station_id', r.from_station_id,
        'to_station_id', r.to_station_id,
        'from_name', r.from_name,
        'to_name', r.to_name,
        'line_code', r.line_code,
        'depart_at', p_depart_at
      ));
    end loop;
  end if;

  -- Direct bus: stops within 400 m on same route in order
  if p_modes is null or 'bus' = any (p_modes) or 'any' = any (p_modes) then
    for r in
      select
        rs1.route_id,
        rs1.stop_id as from_stop_id,
        rs2.stop_id as to_stop_id,
        rs1.stop_sequence as from_seq,
        rs2.stop_sequence as to_seq,
        extensions.st_distance(s1.geom, v_from) as walk_to_m,
        extensions.st_distance(s2.geom, v_to) as walk_from_m,
        coalesce(th.headway_sec, 600) as headway_sec,
        tr.route_short_name,
        tr.operator,
        greatest(1, (rs2.stop_sequence - rs1.stop_sequence) * 2) as ride_min_est,
        s1.name_en as from_name,
        s2.name_en as to_name
      from public.transit_stops s1
      join public.transit_route_stops rs1 on rs1.stop_id = s1.id
      join public.transit_route_stops rs2
        on rs2.route_id = rs1.route_id and rs2.stop_sequence > rs1.stop_sequence
      join public.transit_stops s2 on s2.id = rs2.stop_id
      join public.transit_routes tr on tr.id = rs1.route_id and tr.mode = 'bus'
      left join lateral (
        select h.headway_sec
        from public.transit_headways h
        where h.route_id = rs1.route_id
        order by h.start_time
        limit 1
      ) th on true
      where extensions.st_dwithin(s1.geom, v_from, 400)
        and extensions.st_dwithin(s2.geom, v_to, 400)
      order by
        extensions.st_distance(s1.geom, v_from)
        + coalesce(th.headway_sec, 600) / 2.0
        + greatest(1, (rs2.stop_sequence - rs1.stop_sequence) * 2) * 60
        + extensions.st_distance(s2.geom, v_to)
      limit 5
    loop
      v_walk_to := greatest(1, ceil(r.walk_to_m / v_walk_speed_m_per_min)::int);
      v_walk_from := greatest(1, ceil(r.walk_from_m / v_walk_speed_m_per_min)::int);
      v_ride := r.ride_min_est;
      v_wait := ceil(r.headway_sec / 120.0)::int;
      v_score := v_walk_to + v_wait + v_ride + v_walk_from;

      v_options := v_options || jsonb_build_array(jsonb_build_object(
        'mode', 'bus',
        'score_min', v_score,
        'walk_to_min', v_walk_to,
        'wait_min', v_wait,
        'ride_min', v_ride,
        'walk_from_min', v_walk_from,
        'route_id', r.route_id,
        'route_short_name', r.route_short_name,
        'operator', r.operator,
        'from_stop_id', r.from_stop_id,
        'to_stop_id', r.to_stop_id,
        'from_name', r.from_name,
        'to_name', r.to_name,
        'depart_at', p_depart_at
      ));
    end loop;
  end if;

  return coalesce(
    (
      select jsonb_agg(opt order by (opt->>'score_min')::double precision)
      from (
        select value as opt
        from jsonb_array_elements(v_options) with ordinality as t(value, ord)
        order by (value->>'score_min')::double precision
        limit 3
      ) top
    ),
    '[]'::jsonb
  );
end;
$$;

revoke all on function public.plan_transit_leg(double precision, double precision, double precision, double precision, timestamptz, text[]) from public;
grant execute on function public.plan_transit_leg(double precision, double precision, double precision, double precision, timestamptz, text[]) to anon, authenticated, service_role;
