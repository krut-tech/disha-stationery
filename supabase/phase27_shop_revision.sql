-- Phase 27: the "has anything changed?" token also covers the newer tables,
-- so supplier accounts, approvals, day closing and entries refresh on other devices.
create or replace function public.shop_revision() returns text
language sql stable security invoker set search_path=pg_catalog,public,pg_temp as $$
  select md5(string_agg(concat_ws('/',relid,n_tup_ins,n_tup_upd,n_tup_del),',' order by relid))
  from pg_stat_user_tables
  where schemaname='public' and relname in ('products','categories','customers','bills',
    'bill_items','ledger','orders','order_items','expenses','settings','profiles','stock_moves',
    'suppliers','supplier_ledger','shop_entries','purchase_receipts','product_reviews',
    'cash_counts','counter_activity','order_history','bill_links')
    and (select public.is_staff())
$$;
