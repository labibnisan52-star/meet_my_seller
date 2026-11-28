-- Categories managed by the admin: a photo and an order for each product
-- category, used on the buyer app's Home, Categories screen and interest
-- pickers. Products keep their free-text category; rows here are matched by
-- name (ignoring case). Categories without a row still appear, using a
-- product photo.
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.

create table if not exists public.categories (
  id          uuid primary key default gen_random_uuid(),
  name        text not null check (char_length(name) between 1 and 50),
  -- Public image URL, e.g. from the category-images bucket. Square works best.
  image_url   text,
  -- Lower numbers show first.
  position    integer not null default 0,
  -- Hide a category from buyers without deleting it.
  is_active   boolean not null default true,
  created_at  timestamptz not null default now()
);

create unique index if not exists categories_name_lower_idx on public.categories (lower(name));

-- Only the FastAPI backend (service role) reads this table; the admin edits it.
alter table public.categories enable row level security;

-- Public bucket for category photos (upload in Storage → category-images).
insert into storage.buckets (id, name, public)
values ('category-images', 'category-images', true)
on conflict (id) do nothing;
