-- Buyer personalisation: interests (picked at onboarding or learned from
-- searches), search history, and the buyer's district. Sellers get a
-- district too, so feeds can show nearby sellers first.
-- Only districts are stored, never exact coordinates.
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.

-- Sellers: one of Bangladesh's 64 districts (validated by the backend).
alter table public.sellers
  add column if not exists district text check (district is null or char_length(district) <= 40);

create table if not exists public.buyer_profiles (
  user_id       uuid primary key references auth.users (id) on delete cascade,
  district      text check (district is null or char_length(district) <= 40),
  -- Set once the buyer finished or skipped the first-login questions.
  onboarded_at  timestamptz,
  updated_at    timestamptz not null default now()
);

create table if not exists public.buyer_interests (
  user_id     uuid not null references auth.users (id) on delete cascade,
  -- A product category, as sellers name them.
  category    text not null check (char_length(category) between 1 and 50),
  -- 'picked' by the buyer, or learned from a 'search'.
  source      text not null check (source in ('picked', 'search')),
  -- How strongly: searches add 1 each time (capped by the backend).
  score       integer not null default 1,
  updated_at  timestamptz not null default now(),
  primary key (user_id, category)
);

create table if not exists public.buyer_searches (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null references auth.users (id) on delete cascade,
  query       text not null check (char_length(query) between 1 and 100),
  created_at  timestamptz not null default now()
);

create index if not exists buyer_searches_user_created_idx on public.buyer_searches (user_id, created_at desc);
create index if not exists sellers_district_idx on public.sellers (district);

-- Only the FastAPI backend (service role) reads/writes these tables.
alter table public.buyer_profiles  enable row level security;
alter table public.buyer_interests enable row level security;
alter table public.buyer_searches  enable row level security;
