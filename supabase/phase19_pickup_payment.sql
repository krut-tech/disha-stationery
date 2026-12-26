-- A deposit is cash received, not a sale. Preserve it on the order for backups.
alter table public.orders add column advance numeric(10,2) not null default 0 check(advance>=0 and advance<=total),
 add column advance_mode text check(advance_mode in ('cash','upi')),
 add column advanced_at timestamptz,add column advanced_by uuid,
 add column advance_refunded_at timestamptz,add column refunded_by uuid;
alter table public.pickup_locks add column purpose text not null default 'bill';

create or replace function public.set_order_status(p_order bigint,p_status text) returns void language plpgsql security definer
set search_path=pg_catalog,public,pg_temp as $$
declare previous text; item record; pickup date;
begin
 if allowed('orders') is not true then raise exception 'Order permission required';end if;
 select status,pickup_on into strict previous,pickup from orders where id=p_order for update;
 if pickup is not null then
  if not coalesce((previous='New' and p_status in ('Packed','Cancelled')) or
    (previous='Packed' and p_status='Cancelled'),false) then raise exception 'Check pickup status';end if;
  if exists(select from pickup_locks where order_id=p_order ) then raise exception 'Checkout in progress';end if;
  if p_status='Cancelled' and exists(select from orders where id=p_order and advance>0 and advance_refunded_at is null)
  then raise exception 'Confirm the advance refund before cancelling';end if;
  if previous='Packed' or p_status='Packed' then
   for item in select product_id,qty from order_items where order_id=p_order order by product_id loop
    perform stock_internal(item.product_id,case when p_status='Packed' then -item.qty else item.qty end,'Pickup '||p_order||' '||p_status);
   end loop;
  end if;
  update orders set status=p_status where id=p_order;
 elsif previous='Delivered' and p_status='Return requested' then
  update orders set status=p_status where id=p_order;
 elsif previous='Return requested' and p_status='Returned' then
  for item in select product_id,qty from order_items where order_id=p_order order by product_id loop
   perform stock_internal(item.product_id,item.qty,'Returned order '||p_order);
  end loop;
  update orders set status=p_status where id=p_order;
 else
  perform transition_internal(p_order,p_status);
 end if;
end $$;

create function public.pickup_payment(p_order bigint,p_action text,p_ticket uuid default null,
 p_mode text default null,p_customer uuid default null,p_gst boolean default true,
 p_taken numeric default null,p_expected numeric default 0)
returns uuid language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare o orders%rowtype; t uuid; i record; cart jsonb; bid uuid; l pickup_locks%rowtype;
 paid numeric; online numeric; method text;
begin
 if allowed('orders') is not true or allowed('billing') is not true then raise exception 'Order and billing permissions required';end if;
 select * into strict o from orders where id=p_order and pickup_on is not null for update;
 select * into l from pickup_locks where order_id=p_order;
 if o.pickup_bill is not null then
   if p_action='bill' and l.actor=auth.uid() and l.ticket=p_ticket then return o.pickup_bill;end if;
   raise exception 'Already billed';
 end if;
 if o.status not in ('New','Packed') or o.advance is distinct from p_expected then raise exception 'Refresh order';end if;
 if p_action='review' then
  if is_owner() is not true or l.expires is null or l.expires>clock_timestamp() then raise exception 'Owner must review expired checkout';end if;
  delete from pickup_locks where order_id=o.id;
  return l.ticket;
 end if;
 if p_action='refund' then
  if is_owner() is not true or o.advance<=0 or l.ticket is not null then raise exception 'Owner required. Review checkout first.';end if;
  update orders set advance_refunded_at=clock_timestamp(),refunded_by=auth.uid() where id=o.id;
  perform set_order_status(o.id,'Cancelled');
  return gen_random_uuid();
 end if;
 if p_action in ('start','start_advance') then
   if l.ticket is not null then
    if l.expires<=clock_timestamp() then raise exception 'Review expired checkout';end if;
    raise exception 'Checkout in progress';
   end if;
   if p_action='start' and o.status<>'Packed' then raise exception 'Pack order first';end if;
   if p_action='start_advance' and o.advance<>0 then raise exception 'Advance already received';end if;
   if exists(select from order_items x join products p on p.id=x.product_id where x.order_id=p_order and (not p.active or p.gst_rate<>x.gst_rate))
   then raise exception 'Review changed product or GST';end if;
   t:=gen_random_uuid();
   insert into pickup_locks(order_id,actor,ticket,expires,purpose)
   values(p_order,auth.uid(),t,clock_timestamp()+interval '5 minutes',case when p_action='start' then 'bill' else 'advance' end);
   return t;
 end if;
 if l.ticket is null or l.actor<>auth.uid() or l.ticket is distinct from p_ticket or l.expires<=clock_timestamp()
 then raise exception 'Review expired checkout';end if;
 if p_action='release' then delete from pickup_locks where order_id=p_order;return p_ticket;end if;
 if p_action is distinct from l.purpose or coalesce(p_mode,'') not in ('cash','upi','credit') or p_gst is null
 then raise exception 'Check payment';end if;
 p_taken:=coalesce(p_taken,case when p_mode='credit' then 0 else o.total-o.advance end);
 if p_taken<0 or p_taken>o.total-o.advance or round(p_taken,2)<>p_taken or (p_mode='credit' and p_taken<>0)
 then raise exception 'Check payment amount';end if;
 if p_action='advance' then
   if o.advance<>0 or p_taken<=0 then raise exception 'Check advance amount';end if;
   update orders set advance=p_taken,advance_mode=p_mode,advanced_at=clock_timestamp(),advanced_by=auth.uid() where id=o.id;
   delete from pickup_locks where order_id=o.id;
   return t;
 end if;
 if o.status<>'Packed' then raise exception 'Pack order first';end if;
 paid:=o.advance+p_taken;
 online:=(case when o.advance_mode='upi' then o.advance else 0 end)+(case when p_mode='upi' then p_taken else 0 end);
 method:=case when online=paid and paid>0 then 'upi' else 'cash' end;
 if paid<o.total and (allowed('credit') is not true or not exists(select from customers where id=p_customer and right(regexp_replace(phone,'[^0-9]','','g'),10)=o.pickup_phone))
 then raise exception 'Select the customer with this phone';end if;
 -- Release and sell within one transaction. A failed invoice leaves the reservation intact.
 for i in select * from order_items where order_id=p_order order by product_id loop
  perform stock_internal(i.product_id,i.qty,'Pickup to invoice '||p_order);
  if not exists(select from products where id=i.product_id and active and gst_rate=i.gst_rate)
  then raise exception 'Review changed product or GST';end if;
 end loop;
 select jsonb_agg(jsonb_build_object('product_id',product_id,'qty',qty,'rate',rate)) into cart from order_items where order_id=p_order;
 bid:=checkout_v2(case when paid<o.total then p_customer end,p_gst,cart,paid,method,
   case when o.bulk_rate then 'wholesale' else 'retail' end,o.pickup_name,gen_random_uuid()::text,
   case when method='cash' then online else 0 end,0);
 update orders set pickup_bill=bid,payment_mode=case when paid<o.total then 'credit' when online>0 and online<paid then 'cash + upi' else method end,status='Delivered' where id=p_order;
 return bid;
end $$;
-- Keep the old RPC for orders without deposits. Stale clients cannot charge the original total.
create or replace function public.pickup_checkout(p_order bigint,p_action text,p_ticket uuid default null,
 p_mode text default null,p_customer uuid default null,p_gst boolean default true)
returns uuid language sql security invoker set search_path=pg_catalog,pg_temp as $$
 select public.pickup_payment(p_order,p_action,p_ticket,p_mode,p_customer,p_gst,null,0)
$$;
revoke all on function public.pickup_payment(bigint,text,uuid,text,uuid,boolean,numeric,numeric) from public,anon;
grant execute on function public.pickup_payment(bigint,text,uuid,text,uuid,boolean,numeric,numeric) to authenticated;
create or replace function public.drawer_summary() returns jsonb language plpgsql stable security definer
 set search_path=pg_catalog,public,pg_temp as $$
declare d date:=(now() at time zone 'Asia/Kolkata')::date;
 t timestamptz:=d::timestamp at time zone 'Asia/Kolkata';
begin
 if public.is_owner() is not true then raise exception 'Owner required'; end if;
 return (select jsonb_build_object('day',d,
  'Cash deposits',coalesce((select sum(advance) from orders where advance_mode='cash' and advanced_at>=t and advanced_at<t+interval '24 hours'),0),
  'UPI deposits',coalesce((select sum(advance) from orders where advance_mode='upi' and advanced_at>=t and advanced_at<t+interval '24 hours'),0),
  'Cash deposits refunded',coalesce((select sum(advance) from orders where advance_mode='cash' and advance_refunded_at>=t and advance_refunded_at<t+interval '24 hours'),0),
  'UPI deposits refunded',coalesce((select sum(advance) from orders where advance_mode='upi' and advance_refunded_at>=t and advance_refunded_at<t+interval '24 hours'),0),
  'Cash sales',coalesce(sum(paid-upi_part) filter(where payment_mode='cash'),0)-coalesce((select sum(o.advance) from orders o join bills b on b.id=o.pickup_bill where o.advance_mode='cash' and b.created_at>=t and b.created_at<t+interval '24 hours'),0),
  'UPI sales',coalesce(sum(upi_part+case when payment_mode='upi' then paid else 0 end),0)-coalesce((select sum(o.advance) from orders o join bills b on b.id=o.pickup_bill where o.advance_mode='upi' and b.created_at>=t and b.created_at<t+interval '24 hours'),0),
  'Other payments',coalesce(sum(paid) filter(where payment_mode not in ('cash','upi')),0),
  'New credit',coalesce(sum(total-paid),0),
  'Cash collected',coalesce((select sum(amount) from ledger where kind='payment' and mode='cash'
    and bill_id is null and created_at>=t and created_at<t+interval '24 hours'),0),
  'Expenses',coalesce((select sum(amount) from expenses where spent_on=d),0),
  'Return credit',coalesce((select sum(credit_offset) from shop_entries where kind='Return' and created_at>=t and created_at<t+interval '24 hours'),0),
  'Refunds',coalesce((select sum(rate*units-credit_offset) from shop_entries where kind='Return'
    and created_at>=t and created_at<t+interval '24 hours'),0))
  from bills where created_at>=t and created_at<t+interval '24 hours');
end $$;

create or replace function public.record_drawer(p_summary jsonb,p_open numeric,p_count numeric,p_expense numeric,p_refund numeric,p_note text)
returns numeric language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare s jsonb:=drawer_summary(); e numeric;
begin
 if p_summary is distinct from s then raise exception 'Totals changed. Refresh and recount.';end if;
 if exists(select from unnest(array[p_open,p_count,p_expense,p_refund]) n where n is null or n<0 or n>99999999999 or round(n,2)<>n)
 or p_expense>(s->>'Expenses')::numeric or p_refund>(s->>'Refunds')::numeric then raise exception 'Check drawer amounts'; end if;
 e:=p_open+(s->>'Cash deposits')::numeric-(s->>'Cash deposits refunded')::numeric+(s->>'Cash sales')::numeric+(s->>'Cash collected')::numeric-p_expense-p_refund;
 if e<>p_count and nullif(trim(p_note),'') is null then raise exception 'Explain the difference';end if;
 insert into cash_counts(day,opening,counted,expenses_cash,refunds_cash,expected,summary,note)
 values((s->>'day')::date,p_open,p_count,p_expense,p_refund,e,s,trim(coalesce(p_note,'')));
 return p_count-e;
end $$;

notify pgrst,'reload schema';
