-- Product form choices managed in Supabase: units, and starting categories.
-- The seller app's Category and Unit dropdowns read these (via the backend).
-- Edit them in Table Editor: add rows, change `position` to reorder, or set
-- `is_active = false` to hide one without deleting it.
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.

-- ── Units ───────────────────────────────────────────────────────────────────
create table if not exists public.product_units (
  id          uuid primary key default gen_random_uuid(),
  -- Shown in the dropdown and stored on products, e.g. "Pieces [pcs]".
  name        text not null check (char_length(name) between 1 and 50),
  position    integer not null default 0,
  is_active   boolean not null default true,
  created_at  timestamptz not null default now()
);

create unique index if not exists product_units_name_lower_idx on public.product_units (lower(name));

-- Only the FastAPI backend (service role) reads this table.
alter table public.product_units enable row level security;

insert into public.product_units (name, position) values
  ('Pieces [pcs]',     10),
  ('Kilograms [kg]',   20),
  ('Grams [g]',        30),
  ('Tons [t]',         40),
  ('Litres [L]',       50),
  ('Millilitres [ml]', 60),
  ('Metres [m]',       70),
  ('Yards [yd]',       80),
  ('Feet [ft]',        90),
  ('Boxes [box]',     100),
  ('Cartons [ctn]',   110),
  ('Packs [pack]',    120),
  ('Bags [bag]',      130),
  ('Rolls [roll]',    140),
  ('Dozens [doz]',    150),
  ('Pairs [pair]',    160),
  ('Sets [set]',      170)
on conflict ((lower(name))) do nothing;

-- ── Categories ──────────────────────────────────────────────────────────────
-- The table comes from 20261127000000_categories.sql; this adds starting rows.
-- Existing rows (same name, any case) are left as they are.
--
-- Category pictures (the symbol shown next to each category in the app):
--   1. Storage → category-images → upload a square image, e.g. clothing.png
--   2. Copy its public URL and set it on the row, e.g.
--        update public.categories
--           set image_url = 'https://cksecyodwozopupdabon.supabase.co/storage/v1/object/public/category-images/clothing.png'
--         where lower(name) = 'clothing';
--   Categories without a picture show their first letter instead.
insert into public.categories (name, position) values
  ('Electronics',          10),
  ('Mobile Phones',        20),
  ('Computers & Accessories', 30),
  ('Clothing',             40),
  ('Fashion',              50),
  ('Textiles & Fabrics',   60),
  ('Shoes & Leather',      70),
  ('Home & Garden',        80),
  ('Furniture',            90),
  ('Kitchen & Household', 100),
  ('Food & Beverage',     110),
  ('Agriculture',         120),
  ('Health & Beauty',     130),
  ('Packaging',           140),
  ('Stationery & Office', 150),
  ('Construction & Hardware', 160),
  ('Industrial Machinery', 170),
  ('Automotive',          180),
  ('Toys & Baby',         190),
  ('Sports & Outdoor',    200)
on conflict ((lower(name))) do nothing;
