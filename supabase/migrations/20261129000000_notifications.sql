-- Notifications for buyers and sellers (shown in the apps' notification
-- list, delivered live through Supabase Realtime, and as phone push once
-- Firebase is set up), plus the devices to push to.
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.

create table if not exists public.notifications (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users (id) on delete cascade,
  -- Which app it belongs to: one account can be both a buyer and a seller.
  audience    text not null check (audience in ('buyer', 'seller')),
  -- e.g. order_status, new_order, order_cancelled, message, comment_reply,
  -- comment_like, post_comment, post_interest, new_post, incomplete_checkout
  type        text not null check (char_length(type) <= 40),
  title       text not null check (char_length(title) <= 120),
  body        text check (body is null or char_length(body) <= 300),
  -- Where tapping it goes: order_id, conversation_id, post_id, comment_id, ...
  data        jsonb not null default '{}'::jsonb,
  -- Repeated events (more messages in the same chat, more likes on a comment)
  -- update one unread notification instead of adding many.
  group_key   text,
  is_read     boolean not null default false,
  created_at  timestamptz not null default now()
);

create index if not exists notifications_user_recent_idx
  on public.notifications (user_id, audience, created_at desc);
create index if not exists notifications_group_idx
  on public.notifications (user_id, audience, group_key) where is_read = false;

alter table public.notifications enable row level security;

-- Read-only access to your own notifications (for Realtime).
drop policy if exists "owners read notifications" on public.notifications;
create policy "owners read notifications" on public.notifications
  for select to authenticated
  using (auth.uid() = user_id);

do $$
begin
  if not exists (select 1 from pg_publication_tables
                 where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'notifications') then
    alter publication supabase_realtime add table public.notifications;
  end if;
end $$;

-- Phones/browsers to send push notifications to (Firebase Cloud Messaging).
create table if not exists public.device_tokens (
  token       text primary key check (char_length(token) <= 4096),
  user_id     uuid not null references auth.users (id) on delete cascade,
  audience    text not null check (audience in ('buyer', 'seller')),
  platform    text check (platform is null or char_length(platform) <= 20),
  updated_at  timestamptz not null default now()
);

create index if not exists device_tokens_user_idx on public.device_tokens (user_id, audience);

alter table public.device_tokens enable row level security;

-- Incomplete checkouts: when the seller was told about it (once).
alter table public.checkouts add column if not exists notified_at timestamptz;
