-- AI: itineraries, credits, usage, weather cache, consents.

create table public.ai_consents (
  user_id uuid primary key references auth.users (id) on delete cascade,
  consented_at timestamptz not null default now(),
  revoked_at timestamptz,
  version text not null default 'ai-v1'
);

alter table public.ai_consents enable row level security;

create policy ai_consents_select_own
  on public.ai_consents for select to authenticated
  using (user_id = (select auth.uid()));

create policy ai_consents_insert_own
  on public.ai_consents for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy ai_consents_update_own
  on public.ai_consents for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create table public.ai_credit_ledger (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  kind text not null check (kind in (
    'free_monthly_grant',
    'purchase',
    'reserve',
    'commit',
    'refund',
    'refund_debit',
    'admin_adjust'
  )),
  amount int not null,
  balance_bucket text not null check (balance_bucket in ('free_monthly', 'purchased')),
  idempotency_key text not null,
  ref_type text,
  ref_id text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  unique (user_id, idempotency_key)
);

create index ai_credit_ledger_user_idx on public.ai_credit_ledger (user_id, created_at desc);

alter table public.ai_credit_ledger enable row level security;

create policy ai_credit_ledger_select_own
  on public.ai_credit_ledger for select to authenticated
  using (user_id = (select auth.uid()));

create or replace view public.ai_wallets
with (security_invoker = true)
as
select
  u.id as user_id,
  coalesce((
    select sum(l.amount)::int
    from public.ai_credit_ledger l
    where l.user_id = u.id
      and l.balance_bucket = 'free_monthly'
      and l.created_at >= date_trunc('month', now() at time zone 'Asia/Hong_Kong')
        at time zone 'Asia/Hong_Kong'
  ), 0) as free_monthly_balance,
  coalesce((
    select sum(l.amount)::int
    from public.ai_credit_ledger l
    where l.user_id = u.id
      and l.balance_bucket = 'purchased'
  ), 0) as purchased_balance,
  coalesce((
    select sum(l.amount)::int
    from public.ai_credit_ledger l
    where l.user_id = u.id
      and l.balance_bucket = 'free_monthly'
      and l.created_at >= date_trunc('month', now() at time zone 'Asia/Hong_Kong')
        at time zone 'Asia/Hong_Kong'
  ), 0)
  + coalesce((
    select sum(l.amount)::int
    from public.ai_credit_ledger l
    where l.user_id = u.id
      and l.balance_bucket = 'purchased'
  ), 0) as total_balance
from auth.users u;

grant select on public.ai_wallets to authenticated;

create table public.ai_usage (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users (id) on delete set null,
  itinerary_id uuid,
  model text,
  prompt_tokens int,
  completion_tokens int,
  estimated_cost_usd numeric(10, 6),
  latency_ms int,
  status text not null,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index ai_usage_created_idx on public.ai_usage (created_at);
create index ai_usage_user_idx on public.ai_usage (user_id, created_at desc);

alter table public.ai_usage enable row level security;

create policy ai_usage_select_own
  on public.ai_usage for select to authenticated
  using (user_id = (select auth.uid()));

create table public.weather_cache (
  cache_key text primary key,
  payload jsonb not null,
  fetched_at timestamptz not null default now(),
  expires_at timestamptz not null
);

alter table public.weather_cache enable row level security;
-- service role / security definer only

create table public.itineraries (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  title text not null,
  summary text,
  language text not null default 'en',
  request jsonb not null,
  result jsonb not null,
  source text not null check (source in ('azure', 'fallback', 'classic')),
  credit_reserved boolean not null default false,
  credit_committed boolean not null default false,
  created_at timestamptz not null default now()
);

create index itineraries_user_idx on public.itineraries (user_id, created_at desc);

alter table public.itineraries enable row level security;

create policy itineraries_select_own
  on public.itineraries for select to authenticated
  using (user_id = (select auth.uid()));

create policy itineraries_insert_own
  on public.itineraries for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy itineraries_delete_own
  on public.itineraries for delete to authenticated
  using (user_id = (select auth.uid()));

-- Ensure free monthly grant exists for the current HK month
create or replace function private.ensure_free_monthly_grant(p_user_id uuid)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_quota int;
  v_month text;
begin
  select coalesce((value #>> '{}')::int, (value->>'amount')::int, 10)
  into v_quota
  from public.app_config
  where key = 'free_monthly_ai_plans';

  v_quota := coalesce(v_quota, 10);
  v_month := to_char(now() at time zone 'Asia/Hong_Kong', 'YYYY-MM');

  insert into public.ai_credit_ledger (
    user_id, kind, amount, balance_bucket, idempotency_key, ref_type, ref_id
  )
  values (
    p_user_id,
    'free_monthly_grant',
    v_quota,
    'free_monthly',
    'free_monthly:' || v_month,
    'month',
    v_month
  )
  on conflict (user_id, idempotency_key) do nothing;
end;
$$;

create or replace function public.reserve_ai_credit(p_idempotency_key text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_existing public.ai_credit_ledger%rowtype;
  v_free int;
  v_purchased int;
  v_bucket text;
begin
  if v_uid is null then raise exception 'not authenticated'; end if;
  if p_idempotency_key is null or length(trim(p_idempotency_key)) = 0 then
    raise exception 'idempotency_key required';
  end if;

  select * into v_existing
  from public.ai_credit_ledger
  where user_id = v_uid and idempotency_key = p_idempotency_key;

  if found then
    return jsonb_build_object(
      'ok', true,
      'idempotent', true,
      'bucket', v_existing.balance_bucket,
      'ledger_id', v_existing.id
    );
  end if;

  perform private.ensure_free_monthly_grant(v_uid);

  select coalesce(sum(amount), 0)::int into v_free
  from public.ai_credit_ledger
  where user_id = v_uid
    and balance_bucket = 'free_monthly'
    and created_at >= date_trunc('month', now() at time zone 'Asia/Hong_Kong')
      at time zone 'Asia/Hong_Kong';

  select coalesce(sum(amount), 0)::int into v_purchased
  from public.ai_credit_ledger
  where user_id = v_uid and balance_bucket = 'purchased';

  if v_free > 0 then
    v_bucket := 'free_monthly';
  elsif v_purchased > 0 then
    v_bucket := 'purchased';
  else
    return jsonb_build_object('ok', false, 'reason', 'insufficient_credits');
  end if;

  insert into public.ai_credit_ledger (
    user_id, kind, amount, balance_bucket, idempotency_key
  )
  values (v_uid, 'reserve', -1, v_bucket, p_idempotency_key)
  on conflict (user_id, idempotency_key) do nothing
  returning * into v_existing;

  if v_existing.id is null then
    select * into v_existing
    from public.ai_credit_ledger
    where user_id = v_uid and idempotency_key = p_idempotency_key;
  end if;

  return jsonb_build_object(
    'ok', true,
    'idempotent', false,
    'bucket', v_existing.balance_bucket,
    'ledger_id', v_existing.id
  );
end;
$$;

create or replace function public.refund_ai_credit(p_idempotency_key text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_reserve public.ai_credit_ledger%rowtype;
  v_refund_key text;
  v_existing public.ai_credit_ledger%rowtype;
begin
  if v_uid is null then raise exception 'not authenticated'; end if;

  v_refund_key := 'refund:' || p_idempotency_key;

  select * into v_existing
  from public.ai_credit_ledger
  where user_id = v_uid and idempotency_key = v_refund_key;

  if found then
    return jsonb_build_object('ok', true, 'idempotent', true, 'ledger_id', v_existing.id);
  end if;

  select * into v_reserve
  from public.ai_credit_ledger
  where user_id = v_uid
    and idempotency_key = p_idempotency_key
    and kind = 'reserve';

  if not found then
    return jsonb_build_object('ok', false, 'reason', 'reserve_not_found');
  end if;

  insert into public.ai_credit_ledger (
    user_id, kind, amount, balance_bucket, idempotency_key, ref_type, ref_id
  )
  values (
    v_uid, 'refund', 1, v_reserve.balance_bucket, v_refund_key, 'reserve', v_reserve.id::text
  )
  on conflict (user_id, idempotency_key) do nothing
  returning * into v_existing;

  if v_existing.id is null then
    select * into v_existing
    from public.ai_credit_ledger
    where user_id = v_uid and idempotency_key = v_refund_key;
  end if;

  return jsonb_build_object('ok', true, 'idempotent', false, 'ledger_id', v_existing.id);
end;
$$;

revoke all on function public.reserve_ai_credit(text) from public;
revoke all on function public.refund_ai_credit(text) from public;
grant execute on function public.reserve_ai_credit(text) to authenticated, service_role;
grant execute on function public.refund_ai_credit(text) to authenticated, service_role;
