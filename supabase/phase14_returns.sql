-- Preserve invoice and checkout history. Return credit reduces the invoice's
-- outstanding capacity before distributing later collections oldest first.
alter table public.bills add column return_credit numeric(12,2) not null default 0
 check(return_credit>=0 and return_credit<=total-paid), add column cancel_reason text;
alter table public.shop_entries add column credit_offset numeric(12,2) not null default 0;
alter table public.ledger add column reversal_of uuid unique references public.ledger(id),
 add column corrected_by uuid;
create or replace view public.bill_status with (security_invoker=true) as
select b.id,b.bill_no,b.is_gst,b.created_at,b.total,b.paid,b.payment_mode,b.price_type,
       coalesce(c.name,b.walk_in_name) as customer_name,c.phone as customer_phone,c.gstin as customer_gstin,
       case when c.balance is null then b.paid
       else b.total - least(b.total-b.paid-b.return_credit, greatest(0, c.balance -
          coalesce(sum(b.total-b.paid-b.return_credit) over (
            partition by b.customer_id order by b.created_at desc,b.id desc
            rows between unbounded preceding and 1 preceding),0)))
       end as received,b.upi_part,b.discount,b.return_credit,b.cancel_reason
from public.bills b left join public.customers c on c.id=b.customer_id;

create or replace function public.shop_entry(p_request text,p_kind text,p_body jsonb) returns uuid
language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare target uuid:=(p_body->>'product')::uuid; vendor uuid:=(p_body->>'supplier')::uuid;
 item uuid:=(p_body->>'line')::uuid; other uuid:=(p_body->>'replacement')::uuid;
 n int:=(p_body->>'qty')::int; price numeric(12,2):=(p_body->>'rate')::numeric;
 saved uuid; rowitem bill_items%rowtype; remaining int; refund_due numeric; reduction numeric:=0; sale bills%rowtype;
begin
 if not is_staff() or nullif(p_request,'') is null or coalesce(n,0)<=0 then raise exception 'Check login and quantity'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text||p_request,0));
 select id into saved from shop_entries where actor=auth.uid() and token=p_request;
 if found then return saved; end if;
 if exists(select from counter_receipts where actor=auth.uid() and token=p_request) then raise exception 'Discarded'; end if;
 if p_kind in ('Return','Exchange') then
   if not is_owner() then raise exception 'Owner required for returns'; end if;
   select * into strict rowitem from bill_items where id=item for update;
   select * into strict sale from bills where id=rowitem.bill_id for update;
   if sale.cancel_reason is not null then raise exception 'Bill already cancelled';end if;
   perform 1 from customers where id=sale.customer_id for update;
   select total-received into strict refund_due from bill_status where id=rowitem.bill_id;
   if p_kind='Return' and coalesce((p_body->>'expected_due')::numeric,0)<>refund_due
     then raise exception 'Balance changed. Reopen this bill.';end if;
   if n+(select coalesce(sum(units),0) from shop_entries where line=item)>rowitem.qty then raise exception 'Already returned or quantity too high'; end if;
   price:=rowitem.rate; target:=rowitem.product_id; vendor:=null;
   if p_kind='Exchange' then
     if other=target or not exists(select from products where id=other and active and retail_price=price and gst_rate=rowitem.gst_rate for update)
       then raise exception 'Choose another product at same rate and GST'; end if;
     perform stock_internal(other,-n,'Exchange issued '||item);
   else
     other:=null;
     reduction:=least(refund_due,n*price);
     if reduction>0 then
       update bills set return_credit=return_credit+reduction where id=sale.id;
       update customers set balance=balance-reduction,
         due_date=case when balance=reduction then null else due_date end
         where id=sale.customer_id and balance>=reduction;
       if not found then raise exception 'Refresh balance';end if;
       insert into ledger(customer_id,kind,mode,amount,bill_id,reference)
         values(sale.customer_id,'payment','return',reduction,sale.id,sale.bill_no);
     end if;
   end if;
   perform stock_internal(target,n,p_kind||' '||item);
 elsif p_kind in ('Purchase','Supplier return','Damaged','Lost') then
   if not allowed('stock') then raise exception 'Stock permission required'; end if;
   item:=null; other:=null;
   perform 1 from products where id=target for update;
   if not found then raise exception 'Select product'; end if;
   if p_kind in ('Purchase','Supplier return') then
     if not exists(select from suppliers where id=vendor and active) or price is null or price<0 then raise exception 'Check supplier and rate'; end if;
     if p_kind='Supplier return' then
       select coalesce(sum(case when kind='Purchase' then units else -units end),0) into remaining
       from shop_entries where product=target and supplier=vendor and rate=price;
       if n>remaining then raise exception 'Exceeds purchases at this rate'; end if;
     else
       update products set purchase_price=price where id=target;
     end if;
   else vendor:=null; select coalesce(purchase_price,0) into price from products where id=target;
   end if;
   perform stock_internal(target,case when p_kind='Purchase' then n else -n end,p_kind);
 else raise exception 'Unknown action'; end if;
 insert into shop_entries(token,kind,product,supplier,line,replacement,units,rate,credit_offset,note)
 values(p_request,p_kind,target,vendor,item,other,n,price,reduction,left(p_body->>'note',200)) returning id into saved;
 return saved;
end $$;

create or replace function public.drawer_summary() returns jsonb language plpgsql stable security definer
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
  'Return credit',coalesce((select sum(credit_offset) from shop_entries where kind='Return' and created_at>=t and created_at<t+interval '24 hours'),0),
  'Refunds',coalesce((select sum(rate*units-credit_offset) from shop_entries where kind='Return'
    and created_at>=t and created_at<t+interval '24 hours'),0))
  from bills where created_at>=t and created_at<t+interval '24 hours');
end $$;

create function public.reverse_collection(p_id uuid,p_balance numeric,p_reason text)
 returns numeric language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare oldrow ledger%rowtype; after_balance numeric;
begin
 if public.is_owner() is not true or coalesce(length(trim(p_reason)),0) not between 3 and 180
 then raise exception 'Owner and reason required';end if;
 select * into strict oldrow from ledger where id=p_id and bill_id is null and kind='payment' and amount>0 for update;
 if exists(select from ledger where reversal_of=p_id) then raise exception 'Already reversed';end if;
 update customers set balance=balance+oldrow.amount where id=oldrow.customer_id and balance=p_balance returning balance into after_balance;
 if not found then raise exception 'Balance changed. Refresh ledger.';end if;
 insert into ledger(customer_id,kind,amount,mode,reference,reversal_of,corrected_by)
 values(oldrow.customer_id,'payment',-oldrow.amount,oldrow.mode,trim(p_reason),p_id,auth.uid());
 return after_balance;
end $$;

create function public.cancel_sale(p_id uuid,p_due numeric,p_reason text)
 returns void language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare sale bills%rowtype; item bill_items%rowtype; remaining numeric;
begin
 if public.is_owner() is not true or coalesce(length(trim(p_reason)),0) not between 3 and 180
 then raise exception 'Owner and reason required';end if;
 perform 1 from bill_items where bill_id=p_id order by product_id,id for update;
 select * into strict sale from bills where id=p_id and cancel_reason is null for update;
 perform 1 from customers where id=sale.customer_id for update;
 select total-received into strict remaining from bill_status where id=p_id;
 if remaining is distinct from p_due then raise exception 'Balance changed. Refresh bill.';end if;
 if exists(select from shop_entries e join bill_items i on i.id=e.line where i.bill_id=p_id)
 then raise exception 'Previous return or exchange. Return remaining items separately.';end if;
 for item in select * from bill_items where bill_id=p_id order by product_id,id loop
   perform shop_entry('void:'||gen_random_uuid(),'Return',jsonb_build_object('line',item.id,'qty',item.qty,
     'expected_due',remaining,'note','Cancel: '||trim(p_reason)));
   remaining:=greatest(0,remaining-item.qty*item.rate);
 end loop;
 update bills set cancel_reason=trim(p_reason) where id=p_id;
end $$;
revoke all on function public.reverse_collection(uuid,numeric,text),public.cancel_sale(uuid,numeric,text) from public,anon;
grant execute on function public.reverse_collection(uuid,numeric,text),public.cancel_sale(uuid,numeric,text) to authenticated;
notify pgrst,'reload schema';
