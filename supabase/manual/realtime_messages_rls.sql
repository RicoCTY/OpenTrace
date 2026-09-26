-- Run once in the Supabase SQL editor (role supabase_admin).
-- Hosted migrations cannot own realtime.messages (SQLSTATE 42501).

alter table realtime.messages enable row level security;

drop policy if exists realtime_group_members on realtime.messages;
create policy realtime_group_members
  on realtime.messages
  for select
  to authenticated
  using (
    topic like 'group:%'
    and public.is_group_member((split_part(topic, ':', 2))::uuid)
  );
