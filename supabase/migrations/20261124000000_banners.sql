-- Banners: the promo slider on the buyer app's Home screen.
-- Managed by the team in the Supabase dashboard (Table Editor); read by the
-- buyer app through GET /api/v1/banners.
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.

create table if not exists public.banners (
  id          uuid primary key default gen_random_uuid(),
  -- Public image URL (e.g. from Storage). Wide images work best (about 2.4:1).
  image_url   text not null,
  -- Short description, read out by screen readers. Not drawn on the image.
  title       text,
  -- Optional tap target: a product or a store (seller id).
  link_type   text,
  link_id     uuid,
  -- Lower numbers show first.
  position    integer not null default 0,
  is_active   boolean not null default true,
  -- Optional schedule; empty means no limit.
  starts_at   timestamptz,
  ends_at     timestamptz,
  created_at  timestamptz not null default now(),
  constraint banners_title_length check (title is null or char_length(title) <= 120),
  constraint banners_link_type    check (link_type is null or link_type in ('product', 'store')),
  constraint banners_link_pair    check ((link_type is null) = (link_id is null)),
  constraint banners_schedule     check (starts_at is null or ends_at is null or starts_at < ends_at)
);

create index if not exists banners_active_position_idx on public.banners (is_active, position);

-- Only the FastAPI backend (service role) reads this table.
alter table public.banners enable row level security;
