-- Customer details remain subject to the existing customer RLS policies.
alter table public.customers add column if not exists address text;
grant insert(address), update(address) on public.customers to authenticated;
create index if not exists ledger_customer_history on public.ledger(customer_id, created_at, kind, id);
notify pgrst, 'reload schema';
