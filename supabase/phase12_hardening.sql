-- Applied to the live project as migration phase12_hardening.
revoke truncate, trigger, references on all tables in schema public from anon, authenticated;
alter default privileges in schema public revoke truncate, trigger, references on tables from anon, authenticated;

alter function public.check_non_gst() set search_path = pg_catalog, public, pg_temp;

alter policy staff_add on public.expenses with check ((select public.allowed('expenses')));

create index if not exists bill_items_bill_id_idx on public.bill_items(bill_id);
create index if not exists bill_items_product_id_idx on public.bill_items(product_id);
create index if not exists ledger_bill_id_idx on public.ledger(bill_id);
create index if not exists order_items_order_id_idx on public.order_items(order_id);
create index if not exists order_items_product_id_idx on public.order_items(product_id);
create index if not exists orders_customer_id_idx on public.orders(customer_id);
create index if not exists products_category_id_idx on public.products(category_id);
create index if not exists stock_moves_product_id_idx on public.stock_moves(product_id);
create index if not exists bills_created_at_idx on public.bills(created_at desc);
