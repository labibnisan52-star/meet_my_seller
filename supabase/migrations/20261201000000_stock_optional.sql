-- Stock is no longer entered in the seller app, so variant stock becomes
-- optional like product stock already is. A null stock means "not tracked":
-- accepting an order doesn't reserve stock for it (see _order_move_stock).
-- Existing numbers are kept.
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.

alter table public.product_variants alter column stock drop not null;
alter table public.product_variants alter column stock drop default;

-- Optional: stop tracking stock for products that already have numbers, so
-- accepting their orders never fails with "Not enough stock". This deletes
-- the existing stock numbers. Remove the two dashes in front of each line to run.
-- update public.products         set stock = null where stock is not null;
-- update public.product_variants set stock = null where stock is not null;
