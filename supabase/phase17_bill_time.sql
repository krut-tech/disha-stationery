-- now() is frozen at transaction start, even while waiting for a customer lock.
-- Timestamp each new invoice and ledger event when it is actually inserted.
-- Existing rows and their historical allocations are not rewritten.
alter table public.bills alter column created_at set default clock_timestamp();
alter table public.ledger alter column created_at set default clock_timestamp();
