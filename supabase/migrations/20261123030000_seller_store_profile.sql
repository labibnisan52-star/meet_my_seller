-- Profile tab: store branding and details, plus an admin-granted Verified badge.
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.

alter table public.sellers
  add column if not exists cover_url        text,
  add column if not exists about            text,
  add column if not exists year_established smallint,
  add column if not exists main_categories  text[] not null default '{}',
  -- Only an admin sets this (Table Editor → sellers → is_verified).
  -- The API never lets sellers change it.
  add column if not exists is_verified      boolean not null default false;

alter table public.sellers drop constraint if exists sellers_about_length;
alter table public.sellers
  add constraint sellers_about_length check (char_length(about) <= 2000);

alter table public.sellers drop constraint if exists sellers_year_established_range;
alter table public.sellers
  add constraint sellers_year_established_range
  check (year_established between 1900 and 2100);

alter table public.sellers drop constraint if exists sellers_main_categories_count;
alter table public.sellers
  add constraint sellers_main_categories_count
  check (cardinality(main_categories) <= 5);
