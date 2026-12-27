-- Apply once after phase24. Delivering a website order now makes its bill and records the money.

create or replace function public.deliver_order(p_order bigint,p_mode text) returns uuid
language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare o orders%rowtype; i record; cart jsonb; bid uuid; gst boolean;
begin
 if allowed('orders') is not true or allowed('billing') is not true then
  raise exception 'Order and billing permissions required';end if;
 if p_mode is null or p_mode not in ('cash','upi') then raise exception 'Check payment mode';end if;
 select * into strict o from orders where id=p_order for update;
 if o.pickup_on is not null or o.source is distinct from 'web' then raise exception 'Not a website order';end if;
 -- A repeated tap or retry returns the same bill.
 if o.pickup_bill is not null then return o.pickup_bill;end if;
 if o.status<>'Shipped' then raise exception 'Invalid order transition';end if;
 -- The order already took this stock. Give it back and sell it in the same transaction.
 for i in select * from order_items where order_id=p_order order by product_id loop
  perform stock_internal(i.product_id,i.qty,'Delivery to invoice '||p_order);
  if not exists(select from products where id=i.product_id and active and gst_rate=i.gst_rate)
  then raise exception 'Review changed product or GST';end if;
 end loop;
 select jsonb_agg(jsonb_build_object('product_id',product_id,'qty',qty,'rate',rate)),bool_or(gst_rate>0)
  into cart,gst from order_items where order_id=p_order;
 bid:=checkout_v2(o.customer_id,gst,cart,o.total,p_mode,'retail',null,'order-'||p_order,0,0);
 update orders set pickup_bill=bid,payment_mode=p_mode,status='Delivered' where id=p_order;
 return bid;
end $$;
revoke all on function public.deliver_order(bigint,text) from public,anon;
grant execute on function public.deliver_order(bigint,text) to authenticated;

-- A billed order is returned from its bill, so stock and money are reversed once.
create or replace function public.set_order_status(p_order bigint,p_status text) returns void language plpgsql security definer
set search_path=pg_catalog,public,pg_temp as $$
declare previous text; item record; pickup date; billed uuid;
begin
 if allowed('orders') is not true then raise exception 'Order permission required';end if;
 select status,pickup_on,pickup_bill into strict previous,pickup,billed from orders where id=p_order for update;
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
 elsif billed is not null and p_status in ('Return requested','Returned') then
  raise exception 'Return items from the bill';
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

notify pgrst,'reload schema';
