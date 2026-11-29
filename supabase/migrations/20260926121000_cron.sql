-- Cron schedules: Vault-backed URLs, at most 8 jobs, each under 10 minutes.

-- Expect vault secrets:
--   edge_functions_url  e.g. https://<ref>.supabase.co/functions/v1
--   edge_functions_key  service / secret key for cron invocations

create or replace function private.cron_post(p_path text)
returns bigint
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_base text;
  v_key text;
  v_request_id bigint;
begin
  select decrypted_secret into v_base
  from vault.decrypted_secrets where name = 'edge_functions_url' limit 1;

  select decrypted_secret into v_key
  from vault.decrypted_secrets where name = 'edge_functions_key' limit 1;

  if v_base is null or v_key is null then
    raise warning 'cron secrets missing; skip %', p_path;
    return null;
  end if;

  select net.http_post(
    url := rtrim(v_base, '/') || p_path,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || v_key
    ),
    body := '{}'::jsonb,
    timeout_milliseconds := 540000
  ) into v_request_id;

  return v_request_id;
end;
$$;

-- Refresh route rankings every 10 minutes
create or replace function private.refresh_route_rankings()
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  refresh materialized view concurrently public.route_rankings;
exception when others then
  -- Concurrent refresh needs unique index; fall back
  refresh materialized view public.route_rankings;
end;
$$;

do $$
begin
  -- Unschedule prior jobs if re-running
  perform cron.unschedule(j.jobid)
  from cron.job j
  where j.jobname in (
    'refresh-route-rankings',
    'ingest-amenities-daily',
    'data-source-freshness',
    'ai-budget-snapshot'
  );
exception when others then
  null;
end;
$$;

select cron.schedule(
  'refresh-route-rankings',
  '*/10 * * * *',
  $$select private.refresh_route_rankings()$$
);

select cron.schedule(
  'ingest-amenities-daily',
  '15 2 * * *',
  $$select private.cron_post('/ingest-amenities')$$
);

select cron.schedule(
  'data-source-freshness',
  '0 */6 * * *',
  $$
  insert into public.moderation_events (actor_id, action, target_type, target_id, details)
  select
    null,
    'stale_source',
    'data_source',
    '00000000-0000-0000-0000-000000000000'::uuid,
    jsonb_build_object('source_id', ds.id, 'last_success_at', ds.last_success_at)
  from public.data_sources ds
  where ds.last_success_at is null
     or ds.last_success_at < now() - make_interval(hours => ds.expected_interval_hours * 2);
  $$
);

select cron.schedule(
  'ai-budget-snapshot',
  '5 * * * *',
  $$
  insert into public.app_config (key, value, is_public, description)
  values (
    'ai_spend_today_usd',
    to_jsonb(coalesce((
      select sum(estimated_cost_usd)
      from public.ai_usage
      where created_at::date = (now() at time zone 'Asia/Hong_Kong')::date
    ), 0)),
    false,
    'Rolling AI spend for today (HKT)'
  )
  on conflict (key) do update
    set value = excluded.value, updated_at = now();
  $$
);
