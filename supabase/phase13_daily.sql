-- Owner-only count snapshots. A recount appends history, never overwrites it.
create table public.cash_counts(
 id bigint generated always as identity primary key,
 counted_at timestamptz not null default now(), actor uuid not null default auth.uid(),
 day date not null, opening numeric(14,2) not null, counted numeric(14,2) not null,
 expenses_cash numeric(14,2) not null, refunds_cash numeric(14,2) not null,
 expected numeric(14,2) not null, summary jsonb not null, note text not null);
alter table public.cash_counts enable row level security;
revoke all on public.cash_counts from public,anon,authenticated;
grant select on public.cash_counts to authenticated;
create policy owner_counts on public.cash_counts for select to authenticated using((select public.is_owner()));

create function public.drawer_summary() returns jsonb language plpgsql stable security definer
 set search_path=pg_catalog,public,pg_temp as $$
declare d date:=(now() at time zone 'Asia/Kolkata')::date;
 t timestamptz:=d::timestamp at time zone 'Asia/Kolkata';
begin
 if public.is_owner() is not true then raise exception 'Owner required'; end if;
 return (select jsonb_build_object('day',d,
  'Cash sales',coalesce(sum(paid-upi_part) filter(where payment_mode='cash'),0),
  'UPI sales',coalesce(sum(upi_part+case when payment_mode='upi' then paid else 0 end),0),
  'Other payments',coalesce(sum(paid) filter(where payment_mode not in ('cash','upi')),0),
  'New credit',coalesce(sum(total-paid),0),
  'Cash collected',coalesce((select sum(amount) from ledger where kind='payment' and mode='cash'
    and bill_id is null and created_at>=t and created_at<t+interval '24 hours'),0),
  'Expenses',coalesce((select sum(amount) from expenses where spent_on=d),0),
  'Refunds',coalesce((select sum(rate*units) from shop_entries where kind='Return'
    and created_at>=t and created_at<t+interval '24 hours'),0))
  from bills where created_at>=t and created_at<t+interval '24 hours');
end $$;
create function public.record_drawer(p_summary jsonb,p_open numeric,p_count numeric,p_expense numeric,p_refund numeric,p_note text)
returns numeric language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare s jsonb:=drawer_summary(); e numeric;
begin
 if p_summary is distinct from s then raise exception 'Totals changed. Refresh and recount.';end if;
 if exists(select from unnest(array[p_open,p_count,p_expense,p_refund]) n where n is null or n<0 or n>99999999999 or round(n,2)<>n)
 or p_expense>(s->>'Expenses')::numeric or p_refund>(s->>'Refunds')::numeric then raise exception 'Check drawer amounts'; end if;
 e:=p_open+(s->>'Cash sales')::numeric+(s->>'Cash collected')::numeric-p_expense-p_refund;
 if e<>p_count and nullif(trim(p_note),'') is null then raise exception 'Explain the difference';end if;
 insert into cash_counts(day,opening,counted,expenses_cash,refunds_cash,expected,summary,note)
 values((s->>'day')::date,p_open,p_count,p_expense,p_refund,e,s,trim(coalesce(p_note,'')));
 return p_count-e;
end $$;

create function public.shelf_review() returns jsonb language plpgsql stable security definer
 set search_path=pg_catalog,public,pg_temp as $$
begin
 if public.allowed('stock') is not true then raise exception 'Stock permission required'; end if;
 return (with sold as (
 select product_id,sum(qty) filter(where b.created_at>=now()-interval '30 days') qty,max(b.created_at) latest
 from bill_items i join bills b on b.id=i.bill_id group by product_id),
 purchases as (
 select distinct on (e.product,e.supplier) e.product,s.name,coalesce(e.line_total/e.units,e.rate) cost,
 lag(coalesce(e.line_total/e.units,e.rate)) over(partition by e.product,e.supplier order by e.created_at,e.id) previous
 from shop_entries e join suppliers s on s.id=e.supplier where e.kind='Purchase'
 order by e.product,e.supplier,e.created_at desc,e.id desc),
 quotes as (select product,jsonb_agg(jsonb_build_object('supplier',name,'cost',cost,'previous',previous) order by cost) prices from purchases group by product)
 select coalesce(jsonb_agg(jsonb_build_object('name',p.name,'unit',p.unit,'stock',p.stock,'sold',coalesce(qty,0),
 'order',greatest(0,coalesce(p.min_stock,0)+ceil(coalesce(qty,0)*7.0/30)-p.stock),
 'slow',p.stock>0 and (latest is null or latest<now()-interval '90 days'),'prices',coalesce(prices,'[]'::jsonb))
 order by qty desc nulls last,p.name),'[]'::jsonb)
 from products p left join sold on sold.product_id=p.id left join quotes q on q.product=p.id where p.active);
end $$;
revoke all on function public.shelf_review(),public.drawer_summary(),public.record_drawer(jsonb,numeric,numeric,numeric,numeric,text) from public,anon;
grant execute on function public.shelf_review(),public.drawer_summary(),public.record_drawer(jsonb,numeric,numeric,numeric,numeric,text) to authenticated;
create or replace function disha_recovery.capture_shop() returns void language plpgsql
set search_path=pg_catalog,pg_temp as $$
declare d date:=(now() at time zone 'Asia/Kolkata')::date;
begin
 insert into disha_recovery.snapshots(day,payload) values(d,jsonb_build_object(
 'cash_counts',(select jsonb_agg(p) from public.cash_counts p),
 'purchase_receipts',(select jsonb_agg(p) from public.purchase_receipts p),
 'product_reviews',(select jsonb_agg(p) from public.product_reviews p),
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

create function public.quick_items() returns jsonb language sql stable security invoker
 set search_path=pg_catalog,public,pg_temp as $$
 select coalesce(jsonb_agg(x),'[]'::jsonb) from
 (select i.product_id id,sum(i.qty) units from bill_items i join bills b on b.id=i.bill_id
 where b.created_at>=now()-interval '30 days' group by i.product_id order by sum(i.qty) desc limit 40) x
$$;
revoke all on function public.quick_items() from public,anon;
grant execute on function public.quick_items() to authenticated;
notify pgrst,'reload schema';
