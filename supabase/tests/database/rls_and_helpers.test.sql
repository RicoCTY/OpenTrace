-- pgTAP: RLS and helper coverage for WalkTogether.

begin;
create schema if not exists tests;
select plan(12);

create or replace function tests.create_user(p_id uuid, p_email text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into auth.users (
    id, instance_id, aud, role, email,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
    created_at, updated_at
  )
  values (
    p_id,
    '00000000-0000-0000-0000-000000000000',
    'authenticated',
    'authenticated',
    p_email,
    now(),
    '{"provider":"email","providers":["email"]}'::jsonb,
    '{}'::jsonb,
    now(),
    now()
  )
  on conflict (id) do nothing;
end;
$$;

select tests.create_user('11111111-1111-1111-1111-111111111111', 'alice@example.com');
select tests.create_user('22222222-2222-2222-2222-222222222222', 'bob@example.com');
select tests.create_user('33333333-3333-3333-3333-333333333333', 'carol@example.com');

insert into public.areas (id, kind, code, name_en, name_zh, geom, cell_count)
values (
  'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
  'district',
  'SSP',
  'Sham Shui Po',
  '深水埗',
  extensions.st_geomfromtext('MULTIPOLYGON(((114.15 22.32,114.17 22.32,114.17 22.34,114.15 22.34,114.15 22.32)))', 4326),
  1
)
on conflict (code) do nothing;

insert into public.area_cells (cell, area_id)
values ('wecn0p1', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa')
on conflict do nothing;

insert into public.user_cells (user_id, cell, first_visited_on)
values ('11111111-1111-1111-1111-111111111111', 'wecn0p1', current_date)
on conflict do nothing;

-- 1) User cannot read another user's user_cells
set local role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', true);
select set_config(
  'request.jwt.claims',
  '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}',
  true
);

select is(
  (select count(*)::int from public.user_cells where user_id = '11111111-1111-1111-1111-111111111111'),
  0,
  'user cannot read another users user_cells'
);

-- 2) Non-member cannot read group_cells
reset role;
set local role postgres;

insert into public.groups (id, kind, name, created_by, max_members)
values (
  'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
  'friends',
  'Test Group',
  '11111111-1111-1111-1111-111111111111',
  10
)
on conflict do nothing;

insert into public.group_members (group_id, user_id, role)
values (
  'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
  '11111111-1111-1111-1111-111111111111',
  'owner'
)
on conflict do nothing;

insert into public.group_cells (group_id, cell, first_visited_on, first_user_id)
values (
  'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
  'wecn0p1',
  current_date,
  '11111111-1111-1111-1111-111111111111'
)
on conflict do nothing;

set local role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', true);
select set_config(
  'request.jwt.claims',
  '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}',
  true
);

select is(
  (select count(*)::int from public.group_cells where group_id = 'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'),
  0,
  'non-member cannot read group_cells'
);

-- 3) Anon can read public approved routes but not drafts
reset role;
set local role postgres;

insert into public.routes (id, owner_id, visibility, status, published_at)
values
  (
    'cccccccc-cccc-cccc-cccc-cccccccccccc',
    '11111111-1111-1111-1111-111111111111',
    'public',
    'published',
    now()
  ),
  (
    'dddddddd-dddd-dddd-dddd-dddddddddddd',
    '11111111-1111-1111-1111-111111111111',
    'private',
    'draft',
    null
  )
on conflict do nothing;

insert into public.route_versions (
  id, route_id, version_no, title, description, created_by, moderation_status
)
values
  (
    'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee',
    'cccccccc-cccc-cccc-cccc-cccccccccccc',
    1,
    'Public Walk',
    'A nice walk',
    '11111111-1111-1111-1111-111111111111',
    'approved'
  ),
  (
    'ffffffff-ffff-ffff-ffff-ffffffffffff',
    'dddddddd-dddd-dddd-dddd-dddddddddddd',
    1,
    'Draft Walk',
    'Secret',
    '11111111-1111-1111-1111-111111111111',
    'pending'
  )
on conflict do nothing;

update public.routes
set current_version_id = 'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee'
where id = 'cccccccc-cccc-cccc-cccc-cccccccccccc';

update public.routes
set current_version_id = 'ffffffff-ffff-ffff-ffff-ffffffffffff'
where id = 'dddddddd-dddd-dddd-dddd-dddddddddddd';

set local role anon;
select set_config('request.jwt.claims', '{"role":"anon"}', true);

select ok(
  exists (select 1 from public.routes where id = 'cccccccc-cccc-cccc-cccc-cccccccccccc'),
  'anon can read public approved routes'
);

select is(
  (select count(*)::int from public.routes where id = 'dddddddd-dddd-dddd-dddd-dddddddddddd'),
  0,
  'anon cannot read draft routes'
);

-- 4) Blocked users hidden
reset role;
set local role postgres;

insert into public.blocks (blocker_id, blocked_id)
values ('22222222-2222-2222-2222-222222222222', '11111111-1111-1111-1111-111111111111')
on conflict do nothing;

set local role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-2222-2222-222222222222', true);
select set_config(
  'request.jwt.claims',
  '{"sub":"22222222-2222-2222-2222-222222222222","role":"authenticated"}',
  true
);

select is(
  (select count(*)::int from public.routes where id = 'cccccccc-cccc-cccc-cccc-cccccccccccc'),
  0,
  'blocked users content hidden'
);

-- 5) record_cells rejects unknown cells
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);
select set_config(
  'request.jwt.claims',
  '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}',
  true
);

select is(
  public.record_cells(array['unknowncellxxx'], current_date),
  0,
  'record_cells rejects unknown cells'
);

select is(
  public.record_cells(array['wecn0p1'], current_date),
  0,
  'record_cells on conflict do nothing for existing cell'
);

reset role;
set local role postgres;
insert into public.area_cells (cell, area_id)
values ('wecn0p2', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa')
on conflict do nothing;

set local role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);
select set_config(
  'request.jwt.claims',
  '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}',
  true
);

select is(
  public.record_cells(array['wecn0p2'], current_date),
  1,
  'record_cells inserts known new cell'
);

-- 6) reserve_ai_credit is idempotent
reset role;
set local role postgres;
insert into public.app_config (key, value, is_public)
values ('free_monthly_ai_plans', '10'::jsonb, true)
on conflict (key) do update set value = excluded.value;

set local role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-1111-1111-111111111111', true);
select set_config(
  'request.jwt.claims',
  '{"sub":"11111111-1111-1111-1111-111111111111","role":"authenticated"}',
  true
);

select ok(
  (public.reserve_ai_credit('test-reserve-1')->>'ok')::boolean,
  'reserve_ai_credit succeeds'
);

select is(
  public.reserve_ai_credit('test-reserve-1')->>'idempotent',
  'true',
  'reserve_ai_credit is idempotent'
);

-- 7) Moderator-only RPCs reject normal users
select throws_ok(
  $$select public.mod_approve_route('cccccccc-cccc-cccc-cccc-cccccccccccc')$$,
  'P0001',
  'moderator only',
  'mod_approve_route rejects normal users'
);

select throws_ok(
  $$select public.mod_queue(10)$$,
  'P0001',
  'moderator only',
  'mod_queue rejects normal users'
);

select * from finish();
rollback;
