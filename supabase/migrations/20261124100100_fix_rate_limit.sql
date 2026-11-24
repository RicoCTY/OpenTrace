-- check_rate_limit's parameters share names with rate_limits columns, so its insert failed with
-- "column reference bucket is ambiguous" on every call. Same signature; parameters are now
-- qualified with the function name.

create or replace function public.check_rate_limit(
  bucket text,
  subject uuid,
  max_count int,
  window_seconds int
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_window_start timestamptz;
  v_count int;
begin
  if check_rate_limit.subject is null then
    return false;
  end if;

  v_window_start := to_timestamp(
    floor(extract(epoch from now()) / check_rate_limit.window_seconds) * check_rate_limit.window_seconds
  );

  insert into public.rate_limits as rl (bucket, subject, window_start, count)
  values (check_rate_limit.bucket, check_rate_limit.subject, v_window_start, 1)
  on conflict on constraint rate_limits_pkey
  do update set count = rl.count + 1
  returning rl.count into v_count;

  return v_count <= check_rate_limit.max_count;
end;
$$;

revoke all on function public.check_rate_limit(text, uuid, int, int) from public;
grant execute on function public.check_rate_limit(text, uuid, int, int) to authenticated, service_role;
