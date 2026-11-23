-- Incomplete orders: a buyer tapped "Order" in the buyer app (started a
-- checkout) but never placed the order. Sellers see these on the Dashboard
-- so they can follow up.
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.

create table if not exists public.checkouts (
  id             uuid primary key default gen_random_uuid(),
  seller_id      uuid not null references public.sellers (id) on delete cascade,
  buyer_user_id  uuid not null references auth.users (id) on delete cascade,

  -- Who started it, so the seller can follow up. Email comes from the
  -- buyer's login; the rest only if the buyer had filled it in.
  buyer_email    text,
  buyer_name     text check (char_length(buyer_name) <= 120),
  buyer_phone    text check (char_length(buyer_phone) <= 30),
  buyer_company  text check (char_length(buyer_company) <= 120),

  -- Cart snapshot at the time: [{product_id, product_name, variant_label,
  -- image_url, unit, quantity, unit_price, line_total}]
  items          jsonb not null default '[]'::jsonb,
  currency       text not null,
  subtotal       numeric(14, 2) not null check (subtotal >= 0),

  -- open: not ordered yet · ordered: buyer placed the order · dismissed: hidden by the seller
  status         text not null default 'open' check (status in ('open', 'ordered', 'dismissed')),
  order_id       uuid references public.orders (id) on delete set null,

  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

-- At most one open checkout per buyer and seller; tapping "Order" again updates it.
create unique index if not exists checkouts_one_open_idx
  on public.checkouts (buyer_user_id, seller_id) where status = 'open';
create index if not exists checkouts_seller_open_idx
  on public.checkouts (seller_id, updated_at desc) where status = 'open';

alter table public.checkouts enable row level security;
