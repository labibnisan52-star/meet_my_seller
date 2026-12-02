-- Replace the product categories with the official list (24 categories).
-- 1. Existing products move from the old categories to the closest new one.
-- 2. Old category rows are deleted; the new ones are added in this order.
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.

begin;

-- 1. Old → new for products (matched ignoring case).
with map(old_name, new_name) as (values
  ('Electronics',             'Electrical & Electronics'),
  ('Mobile Phones',           'Mobile Gadgets & Accessories'),
  ('Computers & Accessories', 'Computer Parts & Accessories'),
  ('Clothing',                'Men''s Fashion'),
  ('Fashion',                 'Men''s Fashion'),
  ('Textiles & Fabrics',      'Fabrics & Garment Accessories'),
  ('Shoes & Leather',         'Footwear'),
  ('Home & Garden',           'Furniture'),
  ('Kitchen & Household',     'Furniture'),
  ('Food & Beverage',         'Agriculture & Food'),
  ('Agriculture',             'Agriculture & Food'),
  ('Health & Beauty',         'Health Accessories'),
  ('Packaging',               'Packaging & Printing'),
  ('Stationery & Office',     'Packaging & Printing'),
  ('Construction & Hardware', 'Tools & Hardware'),
  ('Industrial Machinery',    'Machinery & Parts'),
  ('Automotive',              'Motorcycle Parts & Accessories'),
  ('Toys & Baby',             'Toys'),
  ('Sports & Outdoor',        'Sports Accessories')
)
update public.products p
   set category = map.new_name
  from map
 where lower(trim(p.category)) = lower(map.old_name);

-- 2. The official list, in this order.
create temporary table new_categories (name text, position int) on commit drop;
insert into new_categories (name, position) values
  ('Women''s Fashion',                10),
  ('Men''s Fashion',                  20),
  ('Footwear',                        30),
  ('Bags & Luggage',                  40),
  ('Jewelry',                         50),
  ('Toys',                            60),
  ('Footwear Accessories',            70),
  ('Fabrics & Garment Accessories',   80),
  ('Leather & Accessories',           90),
  ('Mobile Gadgets & Accessories',   100),
  ('Mobile Parts & Display',         110),
  ('Computer Parts & Accessories',   120),
  ('Electrical & Electronics',       130),
  ('Machinery & Parts',              140),
  ('Tools & Hardware',               150),
  ('Packaging & Printing',           160),
  ('Furniture',                      170),
  ('Chemicals',                      180),
  ('Motorcycle Parts & Accessories', 190),
  ('Car Parts & Accessories',        200),
  ('Agriculture & Food',             210),
  ('Health Accessories',             220),
  ('Sports Accessories',             230),
  ('Services',                       240);

delete from public.categories c
 where lower(c.name) not in (select lower(name) from new_categories);

insert into public.categories (name, position, is_active)
select name, position, true from new_categories
on conflict ((lower(name))) do update
  set name = excluded.name, position = excluded.position, is_active = true;

commit;
