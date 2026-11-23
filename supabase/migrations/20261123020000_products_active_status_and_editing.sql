-- Products tab: Active/Inactive status, product-level stock, atomic editing.
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.
-- Keeps all existing products, tiers and variants.

-- 1. Status is now only 'active' (visible to buyers) or 'inactive' (hidden).
--    Drop whatever status check existed before, then migrate the values:
--    published → active, anything else (draft, ...) → inactive.
do $$
declare c record;
begin
  for c in
    select conname from pg_constraint
    where conrelid = 'public.products'::regclass
      and contype = 'c'
      and pg_get_constraintdef(oid) ilike '%status%'
  loop
    execute format('alter table public.products drop constraint %I', c.conname);
  end loop;
end $$;

update public.products
set status = case when status in ('published', 'active') then 'active' else 'inactive' end
where status is distinct from 'active' and status is distinct from 'inactive';

alter table public.products alter column status set default 'active';
alter table public.products alter column status set not null;
alter table public.products
  add constraint products_status_check check (status in ('active', 'inactive'));

-- 2. Stock for products without variations (variants keep their own stock).
alter table public.products
  add column if not exists stock integer check (stock is null or stock >= 0);

alter table public.products
  add column if not exists updated_at timestamptz not null default now();

-- 3. Only the FastAPI backend (service role) reads/writes these tables.
--    RLS on with no policies blocks the public anon key entirely.
alter table public.products            enable row level security;
alter table public.product_price_tiers enable row level security;
alter table public.product_variants    enable row level security;

-- 4. Edit a product in one transaction: product fields, price tiers and
--    variants all change together, or nothing changes.
--    jsonb_populate_record maps JSON onto the real column types.
create or replace function public.update_product(
  p_id        uuid,
  p_seller_id uuid,
  p_product   jsonb,
  p_tiers     jsonb,
  p_variants  jsonb
) returns void
language plpgsql
set search_path = public
as $$
declare
  r public.products;
begin
  r := jsonb_populate_record(null::public.products, p_product);

  update public.products set
    name             = r.name,
    description      = r.description,
    category         = r.category,
    keywords         = r.keywords,
    image_urls       = r.image_urls,
    moq              = r.moq,
    unit             = r.unit,
    currency         = r.currency,
    sample_enabled   = r.sample_enabled,
    sample_price     = r.sample_price,
    sample_available = r.sample_available,
    variation_types  = r.variation_types,
    stock            = r.stock,
    updated_at       = now()
  where id = p_id and seller_id = p_seller_id;

  if not found then
    raise exception 'Product not found' using errcode = 'P0002';
  end if;

  delete from public.product_price_tiers where product_id = p_id;
  insert into public.product_price_tiers (product_id, min_qty, max_qty, price, position)
  select p_id, t.min_qty, t.max_qty, t.price, (x.ord - 1)::int
  from jsonb_array_elements(coalesce(p_tiers, '[]'::jsonb)) with ordinality as x(j, ord),
       jsonb_populate_record(null::public.product_price_tiers, x.j) as t;

  delete from public.product_variants where product_id = p_id;
  insert into public.product_variants (product_id, attributes, image_url, stock, price, is_default, position)
  select p_id, v.attributes, v.image_url, v.stock, v.price, coalesce(v.is_default, false), (x.ord - 1)::int
  from jsonb_array_elements(coalesce(p_variants, '[]'::jsonb)) with ordinality as x(j, ord),
       jsonb_populate_record(null::public.product_variants, x.j) as v;
end;
$$;

-- Functions in "public" are callable through the REST API by default;
-- only the backend may call this one.
revoke all on function public.update_product(uuid, uuid, jsonb, jsonb, jsonb) from public, anon, authenticated;
grant execute on function public.update_product(uuid, uuid, jsonb, jsonb, jsonb) to service_role;
