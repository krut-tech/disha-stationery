-- Checkout payments stay on their original invoices. Later account receipts
-- settle oldest debt first, so unpaid amounts occupy the newest bills first.
create index if not exists bills_customer_time on public.bills(customer_id,created_at desc,id desc);
create view public.bill_status with (security_invoker=true) as
select b.id,b.bill_no,b.is_gst,b.created_at,b.total,b.paid,b.payment_mode,b.price_type,
       coalesce(c.name,b.walk_in_name) as customer_name,c.phone as customer_phone,c.gstin as customer_gstin,
       case when c.balance is null then b.paid
       else b.total - least(b.total-b.paid, greatest(0, c.balance -
          coalesce(sum(b.total-b.paid) over (
            partition by b.customer_id order by b.created_at desc,b.id desc
            rows between unbounded preceding and 1 preceding),0)))
       end as received
from public.bills b left join public.customers c on c.id=b.customer_id;
revoke all on public.bill_status from public,anon,authenticated;
grant select on public.bill_status to authenticated;

-- A small change hint without publishing customer records or adding write triggers.
create function public.shop_revision() returns text
language sql stable security invoker set search_path=pg_catalog,public,pg_temp as $$
  select md5(string_agg(concat_ws('/',relid,n_tup_ins,n_tup_upd,n_tup_del),',' order by relid))
  from pg_stat_user_tables
  where schemaname='public' and relname in ('products','categories','customers','bills',
    'bill_items','ledger','orders','order_items','expenses','settings','profiles','stock_moves')
    and (select public.is_staff())
$$;
revoke all on function public.shop_revision() from public,anon;
grant execute on function public.shop_revision() to authenticated;
notify pgrst, 'reload schema';
