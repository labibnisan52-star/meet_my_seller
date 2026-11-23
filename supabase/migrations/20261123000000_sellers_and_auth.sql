-- Seller accounts linked to Supabase Auth users, and product ownership.
-- Run this once in the Supabase dashboard → SQL Editor.
-- Business details are optional at first: sellers sign in with an email code
-- and complete their profile later from the Profile tab.

create table if not exists public.sellers (
    id            uuid primary key references auth.users (id) on delete cascade,
    email         text not null,
    company_name  text check (char_length(company_name) between 1 and 120),
    contact_name  text check (char_length(contact_name) <= 120),
    phone         text check (char_length(phone) <= 30),
    business_type text check (char_length(business_type) <= 50),
    address       text check (char_length(address) <= 300),
    logo_url      text,
    created_at    timestamptz not null default now(),
    updated_at    timestamptz not null default now()
);

-- Only the FastAPI backend (service role) touches this table, so RLS is on
-- with no policies: the public anon key cannot read or write it.
alter table public.sellers enable row level security;

alter table public.products
    add column if not exists seller_id uuid references public.sellers (id) on delete cascade;

create index if not exists products_seller_id_created_at_idx
    on public.products (seller_id, created_at desc);

-- Safe to re-run: makes company_name optional if an earlier version of this
-- file already created the table with NOT NULL.
alter table public.sellers alter column company_name drop not null;
