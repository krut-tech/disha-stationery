-- A walk-in request is not a sale. Only packing reserves inventory.
alter table public.orders add column pickup_on date,
 add column pickup_name text, add column pickup_phone text,
 add column bulk_rate boolean not null default false,
 add column pickup_bill uuid unique references public.bills(id);
create table public.pickup_locks(
 order_id bigint primary key references public.orders(id),actor uuid not null,
 ticket uuid not null, expires timestamptz not null);
alter table public.pickup_locks enable row level security;
revoke all on public.pickup_locks from public,anon,authenticated;

create function public.new_pickup(p_request text,p_body jsonb,p_kind text) returns text
language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare prior text; oid bigint; p products%rowtype; line record; rate_now numeric; amount numeric:=0;
 bulk boolean:=coalesce((p_body->>'bulk')::boolean,false); who text:=trim(p_body->>'name');
 phone text:=trim(p_body->>'phone'); lines jsonb:=p_body->'items'; pick date:=(p_body->>'pickup')::date;
begin
 if allowed('orders') is not true or nullif(trim(p_request),'') is null or p_kind is distinct from 'pickup'
 then raise exception 'Order permission required';end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text||p_request,0));
 select result into prior from counter_receipts where actor=auth.uid() and token=p_request;
 if found then return prior;end if;
 if coalesce(length(who),0) not between 1 and 90 or coalesce(phone,'') !~ '^[0-9]{10}$'
 or pick is null or jsonb_typeof(lines) is distinct from 'array' or jsonb_array_length(lines) not between 1 and 250
 then raise exception 'Check name, phone, pickup date and items';end if;
 if (select count(distinct x->>'product_id') from jsonb_array_elements(lines) x)<>jsonb_array_length(lines)
 then raise exception 'Combine repeated items';end if;
 insert into orders(source,pickup_name,pickup_phone,pickup_on,bulk_rate,address,total)
 values('counter',who,phone,pick,bulk,jsonb_build_object('note',left(p_body->>'note',300)),0) returning id into oid;
 for line in select * from jsonb_to_recordset(lines) as x(product_id uuid,qty int,rate numeric) order by product_id loop
  select * into p from products where id=line.product_id and active for share;
  if not found or coalesce(line.qty,0) not between 1 and 100000 then raise exception 'Check product and quantity';end if;
  rate_now:=case when bulk then coalesce(p.wholesale_price,p.retail_price) else p.retail_price end;
  if rate_now is distinct from line.rate then raise exception 'Rate changed. Review the order.';end if;
  insert into order_items(order_id,product_id,qty,rate,gst_rate) values(oid,p.id,line.qty,rate_now,p.gst_rate);
  amount:=amount+rate_now*line.qty;
 end loop;
 if amount<=0 then raise exception 'Check order total';end if;
 update orders set total=amount where id=oid;
 insert into counter_receipts(actor,token,result) values(auth.uid(),p_request,oid::text);
 return oid::text;
end $$;

create or replace function public.set_order_status(p_order bigint,p_status text) returns void language plpgsql security definer
set search_path=pg_catalog,public,pg_temp as $$
declare previous text; item record; pickup date;
begin
 if allowed('orders') is not true then raise exception 'Order permission required';end if;
 select status,pickup_on into strict previous,pickup from orders where id=p_order for update;
 if pickup is not null then
  if not coalesce((previous='New' and p_status in ('Packed','Cancelled')) or
    (previous='Packed' and p_status='Cancelled'),false) then raise exception 'Check pickup status';end if;
  if exists(select from pickup_locks where order_id=p_order and expires>now()) then raise exception 'Checkout in progress';end if;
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

create function public.pickup_checkout(p_order bigint,p_action text,p_ticket uuid default null,
 p_mode text default null,p_customer uuid default null,p_gst boolean default true)
returns uuid language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare o orders%rowtype; t uuid; i record; cart jsonb; bid uuid;
begin
 if allowed('orders') is not true or allowed('billing') is not true then raise exception 'Order and billing permissions required';end if;
 select * into strict o from orders where id=p_order and pickup_on is not null for update;
 if o.pickup_bill is not null then
   if p_action='bill' and exists(select from pickup_locks where order_id=p_order and actor=auth.uid() and ticket=p_ticket)
   then return o.pickup_bill;end if;
   raise exception 'Already billed';
 end if;
 if o.status<>'Packed' then raise exception 'Pack order first';end if;
 if p_action='start' then
   if exists(select from pickup_locks where order_id=p_order and expires>now()) then raise exception 'Checkout in progress';end if;
   if exists(select from order_items l join products p on p.id=l.product_id where l.order_id=p_order and (not p.active or p.gst_rate<>l.gst_rate))
   then raise exception 'Review changed product or GST';end if;
   t:=gen_random_uuid();
   insert into pickup_locks values(p_order,auth.uid(),t,now()+interval '5 minutes')
    on conflict(order_id) do update set actor=excluded.actor,ticket=excluded.ticket,expires=excluded.expires;
   return t;
 end if;
 if not exists(select from pickup_locks where order_id=p_order and actor=auth.uid() and ticket=p_ticket and expires>now())
 then raise exception 'Checkout expired. Verify payment before retrying.';end if;
 if p_action='release' then delete from pickup_locks where order_id=p_order;return p_ticket;end if;
 if p_action is distinct from 'bill' or coalesce(p_mode,'') not in ('cash','upi','credit') or p_gst is null
 then raise exception 'Check payment';end if;
 if p_mode='credit' and not exists(select from customers where id=p_customer and right(regexp_replace(phone,'[^0-9]','','g'),10)=o.pickup_phone)
 then raise exception 'Select the customer with this phone';end if;
 -- Release and sell within one transaction. A failed invoice leaves the reservation intact.
 for i in select * from order_items where order_id=p_order order by product_id loop
  perform stock_internal(i.product_id,i.qty,'Pickup to invoice '||p_order);
  if not exists(select from products where id=i.product_id and active and gst_rate=i.gst_rate)
  then raise exception 'Review changed product or GST';end if;
 end loop;
 select jsonb_agg(jsonb_build_object('product_id',product_id,'qty',qty,'rate',rate)) into cart from order_items where order_id=p_order;
 bid:=checkout_v2(case when p_mode='credit' then p_customer end,p_gst,cart,
   case when p_mode='credit' then 0 else o.total end,case when p_mode='upi' then 'upi' else 'cash' end,
   case when o.bulk_rate then 'wholesale' else 'retail' end,o.pickup_name,gen_random_uuid()::text,0,0);
 update orders set pickup_bill=bid,payment_mode=p_mode,status='Delivered' where id=p_order;
 return bid;
end $$;
revoke all on function public.new_pickup(text,jsonb,text),public.pickup_checkout(bigint,text,uuid,text,uuid,boolean) from public,anon;
grant execute on function public.new_pickup(text,jsonb,text),public.pickup_checkout(bigint,text,uuid,text,uuid,boolean) to authenticated;
notify pgrst,'reload schema';
