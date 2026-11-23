-- Posts: store updates with text, photos and tagged products, shown on the
-- seller's store page and in the Discover feed. Users can mark a post
-- "Interested" and comment on it.
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.

create table if not exists public.posts (
  id          uuid primary key default gen_random_uuid(),
  seller_id   uuid not null references public.sellers (id) on delete cascade,
  body        text not null default '',
  image_urls  text[] not null default '{}',
  -- Tagged products (the author's own). A deleted product simply drops out
  -- when posts are read, so no foreign key per element is needed.
  product_ids uuid[] not null default '{}',
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  constraint posts_body_length    check (char_length(body) <= 3000),
  constraint posts_image_count    check (cardinality(image_urls) <= 6),
  constraint posts_product_count  check (cardinality(product_ids) <= 5),
  constraint posts_not_empty      check (char_length(body) > 0 or cardinality(image_urls) > 0)
);

create index if not exists posts_created_at_idx on public.posts (created_at desc);
create index if not exists posts_seller_created_at_idx on public.posts (seller_id, created_at desc);

-- One "Interested" per user per post.
create table if not exists public.post_interests (
  post_id    uuid not null references public.posts (id) on delete cascade,
  user_id    uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (post_id, user_id)
);

create table if not exists public.post_comments (
  id         uuid primary key default gen_random_uuid(),
  post_id    uuid not null references public.posts (id) on delete cascade,
  user_id    uuid not null references auth.users (id) on delete cascade,
  body       text not null,
  created_at timestamptz not null default now(),
  constraint post_comments_body_length check (char_length(body) between 1 and 1000)
);

create index if not exists post_comments_post_created_at_idx
  on public.post_comments (post_id, created_at);

-- Only the FastAPI backend (service role) reads/writes these tables.
alter table public.posts          enable row level security;
alter table public.post_interests enable row level security;
alter table public.post_comments  enable row level security;
