-- Orders: placed by buyers in the buyer app, or entered manually by the
-- seller for phone / WhatsApp deals.
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.

create sequence if not exists public.order_number_seq;

create table if not exists public.orders (
  id               uuid primary key default gen_random_uuid(),
  order_number     text not null unique
                   default 'MMP-' || lpad(nextval('public.order_number_seq')::text, 6, '0'),
  seller_id        uuid not null references public.sellers (id) on delete cascade,
  -- The buyer's account when ordered from the buyer app; null for manual orders.
  buyer_user_id    uuid references auth.users (id) on delete set null,
  source           text not null check (source in ('buyer_app', 'manual')),
  status           text not null default 'new'
                   check (status in ('new', 'accepted', 'shipped', 'delivered', 'rejected', 'cancelled')),

  -- Buyer details are copied onto the order so it stays accurate even if
  -- the buyer later changes their profile.
  buyer_name       text not null check (char_length(buyer_name) between 1 and 120),
  buyer_phone      text not null check (char_length(buyer_phone) between 1 and 30),
  buyer_company    text check (char_length(buyer_company) <= 120),
  buyer_address    text not null check (char_length(buyer_address) between 1 and 300),
  buyer_note       text check (char_length(buyer_note) <= 1000),

  currency         text not null,
  subtotal         numeric(14, 2) not null check (subtotal >= 0),
  delivery_charge  numeric(14, 2) not null default 0 check (delivery_charge >= 0),
  discount         numeric(14, 2) not null default 0 check (discount >= 0),
  total            numeric(14, 2) not null check (total >= 0),

  ship_by          date,
  courier          text check (char_length(courier) <= 80),
  tracking_number  text check (char_length(tracking_number) <= 80),
  reject_reason    text check (char_length(reject_reason) <= 500),
  cancel_reason    text check (char_length(cancel_reason) <= 500),
  cancelled_by     text check (cancelled_by in ('seller', 'buyer')),
  -- Private to the seller; never shown to the buyer.
  seller_notes     text check (char_length(seller_notes) <= 2000),

  -- Whether stock is currently taken for this order (accepted / shipped).
  stock_reserved   boolean not null default false,

  created_at       timestamptz not null default now(),
  updated_at       timestamptz not null default now(),
  accepted_at      timestamptz,
  shipped_at       timestamptz,
  delivered_at     timestamptz,
  rejected_at      timestamptz,
  cancelled_at     timestamptz
);

-- In case an earlier version of this file was already run.
alter table public.orders add column if not exists cancelled_by text
  check (cancelled_by in ('seller', 'buyer'));

create index if not exists orders_buyer_created_idx
  on public.orders (buyer_user_id, created_at desc) where buyer_user_id is not null;
create index if not exists orders_seller_status_created_idx
  on public.orders (seller_id, status, created_at desc);
create index if not exists orders_seller_created_idx
  on public.orders (seller_id, created_at desc);

create table if not exists public.order_items (
  id                 uuid primary key default gen_random_uuid(),
  order_id           uuid not null references public.orders (id) on delete cascade,
  product_id         uuid references public.products (id) on delete set null,
  -- Variants are re-created when a product is edited, so the chosen variant
  -- is identified by its attributes (e.g. {"Color": "Red", "Size": "M"}).
  variant_attributes jsonb,
  -- Snapshot at order time.
  product_name       text not null,
  variant_label      text,
  image_url          text,
  unit               text,
  quantity           integer not null check (quantity > 0),
  unit_price         numeric(14, 2) not null check (unit_price >= 0),
  line_total         numeric(14, 2) not null check (line_total >= 0),
  position           integer not null default 0
);

create index if not exists order_items_order_idx on public.order_items (order_id, position);

alter table public.orders      enable row level security;
alter table public.order_items enable row level security;


-- ── Stock ───────────────────────────────────────────────────────────────────
-- direction -1 takes stock (accept), +1 returns it (cancel).
-- Products/variants that were deleted, or products that don't track stock,
-- are skipped. Taking more than is available raises an error, which rolls
-- back the whole action.
create or replace function public._order_move_stock(p_order_id uuid, p_direction int)
returns void
language plpgsql
set search_path = public
as $$
declare
  it record;
  available int;
begin
  for it in
    select * from public.order_items where order_id = p_order_id and product_id is not null
  loop
    if it.variant_attributes is not null then
      select stock into available from public.product_variants
       where product_id = it.product_id and attributes = it.variant_attributes
       for update;
      if not found then continue; end if;
      if p_direction < 0 and available < it.quantity then
        raise exception 'Not enough stock for % (%): % available, % ordered',
          it.product_name, it.variant_label, available, it.quantity
          using errcode = 'P0001';
      end if;
      update public.product_variants
         set stock = stock + p_direction * it.quantity
       where product_id = it.product_id and attributes = it.variant_attributes;
    else
      select stock into available from public.products where id = it.product_id for update;
      if not found or available is null then continue; end if;
      if p_direction < 0 and available < it.quantity then
        raise exception 'Not enough stock for %: % available, % ordered',
          it.product_name, available, it.quantity
          using errcode = 'P0001';
      end if;
      update public.products set stock = stock + p_direction * it.quantity where id = it.product_id;
    end if;
  end loop;
end;
$$;


-- ── Create (one transaction) ────────────────────────────────────────────────
-- Prices are calculated by the backend; this stores the order and items and,
-- for orders that start accepted (manual deals), takes the stock.
create or replace function public.create_order(p_order jsonb, p_items jsonb)
returns uuid
language plpgsql
set search_path = public
as $$
declare
  o public.orders;
  new_id uuid;
begin
  o := jsonb_populate_record(null::public.orders, p_order);

  insert into public.orders (
    seller_id, buyer_user_id, source, status,
    buyer_name, buyer_phone, buyer_company, buyer_address, buyer_note,
    currency, subtotal, delivery_charge, discount, total,
    ship_by, seller_notes, accepted_at
  ) values (
    o.seller_id, o.buyer_user_id, o.source, coalesce(o.status, 'new'),
    o.buyer_name, o.buyer_phone, o.buyer_company, o.buyer_address, o.buyer_note,
    o.currency, o.subtotal, coalesce(o.delivery_charge, 0), coalesce(o.discount, 0), o.total,
    o.ship_by, o.seller_notes,
    case when o.status = 'accepted' then now() end
  ) returning id into new_id;

  insert into public.order_items (
    order_id, product_id, variant_attributes, product_name, variant_label,
    image_url, unit, quantity, unit_price, line_total, position
  )
  select new_id, i.product_id, i.variant_attributes, i.product_name, i.variant_label,
         i.image_url, i.unit, i.quantity, i.unit_price, i.line_total, (x.ord - 1)::int
  from jsonb_array_elements(p_items) with ordinality as x(j, ord),
       jsonb_populate_record(null::public.order_items, x.j) as i;

  if o.status = 'accepted' then
    perform public._order_move_stock(new_id, -1);
    update public.orders set stock_reserved = true where id = new_id;
  end if;

  return new_id;
end;
$$;


-- ── Status changes (one transaction, row locked) ────────────────────────────
-- p_action: accept | reject | ship | deliver | cancel | buyer_cancel
-- (buyer_cancel: the buyer withdraws an order the seller hasn't accepted yet;
-- the backend checks the caller is that order's buyer.)
create or replace function public.order_action(
  p_order_id  uuid,
  p_seller_id uuid,
  p_action    text,
  p_data      jsonb default '{}'::jsonb
) returns void
language plpgsql
set search_path = public
as $$
declare
  o public.orders;
begin
  select * into o from public.orders
   where id = p_order_id and seller_id = p_seller_id
   for update;
  if not found then
    raise exception 'Order not found' using errcode = 'P0002';
  end if;

  if p_action = 'accept' then
    if o.status <> 'new' then
      raise exception 'Only new orders can be accepted' using errcode = 'P0001';
    end if;
    perform public._order_move_stock(o.id, -1);
    update public.orders set
      status = 'accepted', stock_reserved = true, accepted_at = now(), updated_at = now(),
      ship_by = coalesce(nullif(p_data->>'ship_by', '')::date, ship_by)
    where id = o.id;

  elsif p_action = 'reject' then
    if o.status <> 'new' then
      raise exception 'Only new orders can be rejected' using errcode = 'P0001';
    end if;
    update public.orders set
      status = 'rejected', reject_reason = p_data->>'reason', rejected_at = now(), updated_at = now()
    where id = o.id;

  elsif p_action = 'ship' then
    if o.status <> 'accepted' then
      raise exception 'Only accepted orders can be shipped' using errcode = 'P0001';
    end if;
    update public.orders set
      status = 'shipped', shipped_at = now(), updated_at = now(),
      courier = nullif(p_data->>'courier', ''),
      tracking_number = nullif(p_data->>'tracking_number', '')
    where id = o.id;

  elsif p_action = 'deliver' then
    if o.status <> 'shipped' then
      raise exception 'Only shipped orders can be marked delivered' using errcode = 'P0001';
    end if;
    update public.orders set status = 'delivered', delivered_at = now(), updated_at = now()
    where id = o.id;

  elsif p_action = 'cancel' then
    if o.status not in ('new', 'accepted', 'shipped') then
      raise exception 'This order can no longer be cancelled' using errcode = 'P0001';
    end if;
    if o.stock_reserved then
      perform public._order_move_stock(o.id, 1);
    end if;
    update public.orders set
      status = 'cancelled', stock_reserved = false, cancel_reason = p_data->>'reason',
      cancelled_by = 'seller', cancelled_at = now(), updated_at = now()
    where id = o.id;

  elsif p_action = 'buyer_cancel' then
    if o.status <> 'new' then
      raise exception 'The seller has already accepted this order. Please contact them to cancel.'
        using errcode = 'P0001';
    end if;
    update public.orders set
      status = 'cancelled', cancel_reason = p_data->>'reason',
      cancelled_by = 'buyer', cancelled_at = now(), updated_at = now()
    where id = o.id;

  else
    raise exception 'Unknown action %', p_action using errcode = 'P0001';
  end if;
end;
$$;

-- Only the backend may call these.
revoke all on function public._order_move_stock(uuid, int) from public, anon, authenticated;
revoke all on function public.create_order(jsonb, jsonb) from public, anon, authenticated;
revoke all on function public.order_action(uuid, uuid, text, jsonb) from public, anon, authenticated;
grant execute on function public._order_move_stock(uuid, int) to service_role;
grant execute on function public.create_order(jsonb, jsonb) to service_role;
grant execute on function public.order_action(uuid, uuid, text, jsonb) to service_role;
