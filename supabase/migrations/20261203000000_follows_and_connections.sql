-- Follow and Connect.
-- Follow: anyone (buyer or seller) follows a store, one-way, no approval.
-- Connect: like "Add friend" — one person requests, the other accepts.
-- Only the FastAPI backend reads/writes these tables (RLS on, no policies).
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.

create table if not exists public.follows (
  follower_id  uuid not null references auth.users (id) on delete cascade,
  -- sellers.id is the store owner's auth user id.
  seller_id    uuid not null references public.sellers (id) on delete cascade,
  created_at   timestamptz not null default now(),
  primary key (follower_id, seller_id),
  check (follower_id <> seller_id)
);

create index if not exists follows_seller_idx on public.follows (seller_id, created_at desc);

create table if not exists public.connections (
  id            uuid primary key default gen_random_uuid(),
  requester_id  uuid not null references auth.users (id) on delete cascade,
  addressee_id  uuid not null references auth.users (id) on delete cascade,
  status        text not null default 'pending' check (status in ('pending', 'accepted')),
  created_at    timestamptz not null default now(),
  accepted_at   timestamptz,
  check (requester_id <> addressee_id)
);

-- One connection (or request) per pair, whichever side asked.
create unique index if not exists connections_pair_idx
  on public.connections (least(requester_id, addressee_id), greatest(requester_id, addressee_id));
create index if not exists connections_addressee_idx on public.connections (addressee_id, status);
create index if not exists connections_requester_idx on public.connections (requester_id, status);

alter table public.follows     enable row level security;
alter table public.connections enable row level security;
