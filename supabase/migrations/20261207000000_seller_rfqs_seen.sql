-- "New RFQ" count on the seller Dashboard's RFQ button: RFQs posted after
-- the seller last opened the RFQ screen.
-- Run once in the Supabase dashboard → SQL Editor. Safe to re-run.

alter table public.sellers add column if not exists rfqs_seen_at timestamptz;
