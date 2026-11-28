-- Buyer ↔ seller chat, and Facebook-style comment replies and likes.
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.
--
-- Chat is the one place the apps read tables directly: they subscribe to
-- new messages through Supabase Realtime, so these two tables get read-only
-- policies limited to the two people in a conversation. Sending still goes
-- through the FastAPI backend (no insert/update/delete policies).

-- One conversation per buyer and store.
create table if not exists public.conversations (
  id                    uuid primary key default gen_random_uuid(),
  buyer_user_id         uuid not null references auth.users (id) on delete cascade,
  -- sellers.id is the seller's auth user id.
  seller_id             uuid not null references public.sellers (id) on delete cascade,
  created_at            timestamptz not null default now(),
  last_message_at       timestamptz,
  last_message_preview  text,
  buyer_unread          integer not null default 0,
  seller_unread         integer not null default 0,
  unique (buyer_user_id, seller_id)
);

create index if not exists conversations_buyer_recent_idx on public.conversations (buyer_user_id, last_message_at desc);
create index if not exists conversations_seller_recent_idx on public.conversations (seller_id, last_message_at desc);

create table if not exists public.messages (
  id               uuid primary key default gen_random_uuid(),
  conversation_id  uuid not null references public.conversations (id) on delete cascade,
  sender_id        uuid not null references auth.users (id) on delete cascade,
  sender_role      text not null check (sender_role in ('buyer', 'seller')),
  body             text check (body is null or char_length(body) between 1 and 2000),
  image_url        text,
  -- Optional cards. No foreign keys: a deleted product/order just shows as
  -- unavailable instead of breaking the message.
  product_id       uuid,
  order_id         uuid,
  created_at       timestamptz not null default now(),
  constraint messages_not_empty
    check (body is not null or image_url is not null or product_id is not null or order_id is not null)
);

create index if not exists messages_conversation_created_idx on public.messages (conversation_id, created_at desc);

alter table public.conversations enable row level security;
alter table public.messages      enable row level security;

-- Read-only access for the two participants (used by Realtime subscriptions).
drop policy if exists "participants read conversations" on public.conversations;
create policy "participants read conversations" on public.conversations
  for select to authenticated
  using (auth.uid() = buyer_user_id or auth.uid() = seller_id);

drop policy if exists "participants read messages" on public.messages;
create policy "participants read messages" on public.messages
  for select to authenticated
  using (exists (
    select 1 from public.conversations c
    where c.id = messages.conversation_id
      and (auth.uid() = c.buyer_user_id or auth.uid() = c.seller_id)
  ));

-- Send inserts/updates of these tables to Realtime subscribers.
do $$
begin
  if not exists (select 1 from pg_publication_tables
                 where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'messages') then
    alter publication supabase_realtime add table public.messages;
  end if;
  if not exists (select 1 from pg_publication_tables
                 where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = 'conversations') then
    alter publication supabase_realtime add table public.conversations;
  end if;
end $$;

-- Comment replies: a reply points at its top-level comment.
alter table public.post_comments
  add column if not exists parent_id uuid references public.post_comments (id) on delete cascade;

create index if not exists post_comments_parent_created_idx on public.post_comments (parent_id, created_at);

-- One like per user per comment.
create table if not exists public.post_comment_likes (
  comment_id  uuid not null references public.post_comments (id) on delete cascade,
  user_id     uuid not null references auth.users (id) on delete cascade,
  created_at  timestamptz not null default now(),
  primary key (comment_id, user_id)
);

alter table public.post_comment_likes enable row level security;
