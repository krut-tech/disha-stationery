-- Rolling shop-data recovery points. No auth sessions, tokens or passwords.
create schema if not exists disha_recovery;
revoke all on schema disha_recovery from public,anon,authenticated;
create table disha_recovery.snapshots(day date primary key, captured_at timestamptz default now(),payload jsonb not null);
revoke all on disha_recovery.snapshots from public,anon,authenticated;
create function disha_recovery.capture_shop() returns void language plpgsql
set search_path=pg_catalog,pg_temp as $$
declare d date:=(now() at time zone 'Asia/Kolkata')::date;
begin
 insert into disha_recovery.snapshots(day,payload) values(d,jsonb_build_object(
 'products',(select jsonb_agg(p) from public.products p),
 'categories',(select jsonb_agg(p) from public.categories p),
 'customers',(select jsonb_agg(p) from public.customers p),
 'suppliers',(select jsonb_agg(p) from public.suppliers p),
 'entries',(select jsonb_agg(p) from public.shop_entries p),
 'bills',(select jsonb_agg(to_jsonb(p)-'request_token') from public.bills p),
 'bill_items',(select jsonb_agg(p) from public.bill_items p),
 'ledger',(select jsonb_agg(p) from public.ledger p),
 'expenses',(select jsonb_agg(p) from public.expenses p),
 'orders',(select jsonb_agg(p) from public.orders p),
 'order_items',(select jsonb_agg(p) from public.order_items p),
 'stock_moves',(select jsonb_agg(p) from public.stock_moves p),
 'shop',(select value from public.settings where key='shop')))
 on conflict(day) do nothing;
 delete from disha_recovery.snapshots where day<d-6;
end $$;
revoke all on function disha_recovery.capture_shop() from public,anon,authenticated;
select disha_recovery.capture_shop();
create extension if not exists pg_cron;
select cron.schedule('disha-shop-recovery','25 18 * * *','select disha_recovery.capture_shop()');
