-- Incomplete orders right away: the buyer app reports when the buyer leaves
-- checkout without ordering, so the seller sees it immediately instead of
-- after 30 minutes. (The 30-minute rule stays for when the app is closed
-- suddenly and can't report.)
-- seen_at: when the seller opened the Incomplete orders list after it
-- appeared; empty = "new" (counted on the Dashboard's Incomplete button).
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.

alter table public.checkouts add column if not exists left_at timestamptz;
alter table public.checkouts add column if not exists seen_at timestamptz;
