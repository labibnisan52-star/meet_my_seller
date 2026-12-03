-- RFQs (requests for quotation): a buyer asks sellers for a price on a
-- product: category, name, photo, how many, and the price per piece they
-- hope to pay. Every seller sees open RFQs and replies by chat; sellers with
-- active products in that category also get a notification.
-- Only the FastAPI backend reads/writes this table (RLS on, no policies).
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.

create table if not exists public.rfqs (
  id             uuid primary key default gen_random_uuid(),
  buyer_user_id  uuid not null references auth.users (id) on delete cascade,
  buyer_name     text,
  category       text not null,
  product_name   text not null check (char_length(product_name) between 1 and 200),
  image_url      text,
  quantity       integer not null check (quantity > 0),
  target_price   numeric(12, 2) not null check (target_price > 0),
  status         text not null default 'open' check (status in ('open', 'closed')),
  created_at     timestamptz not null default now(),
  closed_at      timestamptz
);

create index if not exists rfqs_open_idx on public.rfqs (status, category, created_at desc);
create index if not exists rfqs_buyer_idx on public.rfqs (buyer_user_id, created_at desc);

alter table public.rfqs enable row level security;
