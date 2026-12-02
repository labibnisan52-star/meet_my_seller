-- Seller settings: phone visibility, default delivery charge, notification
-- choices, and verification requests (documents in a private bucket).
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.

alter table public.sellers add column if not exists show_phone boolean not null default true;
alter table public.sellers add column if not exists default_delivery_charge numeric(14, 2)
  check (default_delivery_charge is null or default_delivery_charge >= 0);
-- {"orders": true, "messages": true, "posts": true, "network": true}; a
-- missing key means on.
alter table public.sellers add column if not exists notification_prefs jsonb not null default '{}'::jsonb;

-- "Get verified": the seller uploads a trade licence / NID; an admin reviews
-- it here and, if approved, sets sellers.is_verified = true.
create table if not exists public.verification_requests (
  id              uuid primary key default gen_random_uuid(),
  seller_id       uuid not null references public.sellers (id) on delete cascade,
  -- Paths inside the private "verification-docs" bucket.
  document_paths  text[] not null default '{}',
  note            text check (note is null or char_length(note) <= 500),
  status          text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  -- Shown to the seller when rejected.
  admin_note      text check (admin_note is null or char_length(admin_note) <= 500),
  created_at      timestamptz not null default now(),
  reviewed_at     timestamptz
);

create index if not exists verification_requests_seller_idx
  on public.verification_requests (seller_id, created_at desc);

alter table public.verification_requests enable row level security;

-- Private bucket: documents are never publicly readable.
insert into storage.buckets (id, name, public)
values ('verification-docs', 'verification-docs', false)
on conflict (id) do nothing;
