-- Per-user documents the app keeps in sync across devices (AI chats, saved links).
-- Last write wins on updated_at; deletes are soft so other devices learn about them.

create table public.user_items (
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  collection text not null check (collection in ('chats', 'saved_links')),
  item_id text not null,
  payload jsonb not null,
  deleted boolean not null default false,
  updated_at timestamptz not null default now(),
  primary key (user_id, collection, item_id),
  constraint user_items_payload_size check (pg_column_size(payload) < 262144)
);

create index user_items_sync_idx on public.user_items (user_id, collection, updated_at desc);

alter table public.user_items enable row level security;

create policy user_items_select_own
  on public.user_items for select to authenticated
  using (user_id = (select auth.uid()));

create policy user_items_insert_own
  on public.user_items for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy user_items_update_own
  on public.user_items for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

create policy user_items_delete_own
  on public.user_items for delete to authenticated
  using (user_id = (select auth.uid()));
