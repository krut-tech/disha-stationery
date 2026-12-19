-- Additive counter operations. Original bills, payments and ledger are immutable.
alter table public.bills add column upi_part numeric(12,2) not null default 0,
 add column discount numeric(12,2) not null default 0;
create table public.suppliers(id uuid primary key default gen_random_uuid(),name text not null check(length(trim(name))>0),
 phone text, active boolean default true, unique(name,phone));
alter table public.suppliers enable row level security;
revoke all on public.suppliers from public,anon,authenticated;
grant select,insert(name,phone),update(name,phone,active) on public.suppliers to authenticated;
create policy manage_suppliers on public.suppliers for all to authenticated using(public.allowed('stock')) with check(public.allowed('stock'));

create table public.shop_entries(
 id uuid primary key default gen_random_uuid(), actor uuid not null default auth.uid(),token text not null,
 kind text not null,product uuid references public.products, supplier uuid references public.suppliers,
 line uuid references public.bill_items, replacement uuid references public.products,
 units int not null check(units>0), rate numeric(12,2) not null check(rate>=0),note text,
 created_at timestamptz not null default now(),unique(actor,token));
create index shop_entries_line on public.shop_entries(line);
create index shop_entries_src on public.shop_entries(supplier,product);
alter table public.shop_entries enable row level security;
revoke all on public.shop_entries from public,anon,authenticated;
grant select on public.shop_entries to authenticated;
create policy see_entries on public.shop_entries for select to authenticated using
 (public.allowed('stock') or public.allowed('reports') or (line is not null and public.allowed('billing')));

create function public.shop_entry(p_request text,p_kind text,p_body jsonb) returns uuid
language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare target uuid:=(p_body->>'product')::uuid; vendor uuid:=(p_body->>'supplier')::uuid;
 item uuid:=(p_body->>'line')::uuid; other uuid:=(p_body->>'replacement')::uuid;
 n int:=(p_body->>'qty')::int; price numeric(12,2):=(p_body->>'rate')::numeric;
 saved uuid; rowitem bill_items%rowtype; remaining int; refund_due numeric;
begin
 if not is_staff() or nullif(p_request,'') is null or coalesce(n,0)<=0 then raise exception 'Check login and quantity'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text||p_request,0));
 select id into saved from shop_entries where actor=auth.uid() and token=p_request;
 if found then return saved; end if;
 if exists(select from counter_receipts where actor=auth.uid() and token=p_request) then raise exception 'Discarded'; end if;
 if p_kind in ('Return','Exchange') then
   if not is_owner() then raise exception 'Owner required for returns'; end if;
   select * into strict rowitem from bill_items where id=item for update;
   select total-received into strict refund_due from bill_status where id=rowitem.bill_id;
   if refund_due<>0 then raise exception 'Settle outstanding bill first'; end if;
   if n+(select coalesce(sum(units),0) from shop_entries where line=item)>rowitem.qty then raise exception 'Already returned or quantity too high'; end if;
   price:=rowitem.rate; target:=rowitem.product_id; vendor:=null;
   if p_kind='Exchange' then
     if other=target or not exists(select from products where id=other and active and retail_price=price and gst_rate=rowitem.gst_rate for update)
       then raise exception 'Choose another product at same rate and GST'; end if;
     perform stock_internal(other,-n,'Exchange issued '||item);
   else other:=null;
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
 insert into shop_entries(token,kind,product,supplier,line,replacement,units,rate,note)
 values(p_request,p_kind,target,vendor,item,other,n,price,left(p_body->>'note',200)) returning id into saved;
 return saved;
end $$;

create function public.checkout_v2(p_customer uuid,p_is_gst boolean,p_items jsonb,p_paid numeric,p_mode text,
 p_type text,p_name text,p_request text,p_upi numeric,p_discount numeric) returns uuid
language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare bid uuid;
begin
 if not allowed('billing') or p_upi<0 or p_upi>0 and (p_upi>=p_paid or p_mode<>'cash') or p_discount<0
 then raise exception 'Check split or discount'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text||p_request,0));
 select id into bid from bills where created_by=auth.uid() and request_token=p_request;
 if found then return bid; end if;
 bid:=save_bill(p_customer,p_is_gst,p_items,p_paid,p_mode,p_type,p_name,p_request);
 update bills set upi_part=p_upi,discount=p_discount where id=bid;
 if p_upi>0 then update ledger set mode='cash + upi' where bill_id=bid and kind='payment'; end if;
 return bid;
end $$;

create function public.shop_summary_v2() returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public,pg_temp as $$
declare result jsonb:=shop_dashboard(); today date:=(now() at time zone 'Asia/Kolkata')::date;
 start_at timestamptz:=today::timestamp at time zone 'Asia/Kolkata'; split numeric; metrics jsonb;
begin
 if allowed('billing') or allowed('reports') then
  select coalesce(sum(upi_part),0) into split from bills where created_at>=start_at;
  result:=result||jsonb_build_object('cash',coalesce((result->>'cash')::numeric,0)-split,
    'online',coalesce((result->>'online')::numeric,0)+split,'recent',
    (select jsonb_agg(x) from (select bill_no,total,created_at from bills order by created_at desc limit 4) x));
 end if;
 if allowed('reports') then
  with net as (
   select (created_at at time zone 'Asia/Kolkata')::date d,total amount from bills
   where created_at>=start_at-interval '65 days'
   union all select (created_at at time zone 'Asia/Kolkata')::date,-units*rate from shop_entries
    where kind='Return' and created_at>=start_at-interval '65 days'
  ) select jsonb_build_object('today',sum(amount) filter(where d=today),'yesterday',sum(amount) filter(where d=today-1),
   'week',sum(amount) filter(where d>=date_trunc('week',today)::date),
   'last_week',sum(amount) filter(where d>=date_trunc('week',today)::date-7 and d<date_trunc('week',today)::date),
   'month',sum(amount) filter(where d>=date_trunc('month',today)::date),
   'last_month',sum(amount) filter(where d>=date_trunc('month',today)-interval '1 month' and d<date_trunc('month',today))) into metrics from net;
  with movements as (
   select i.qty*(i.rate*100/(100+i.gst_rate)-i.cost_snapshot) margin,i.cost_snapshot cost
   from bill_items i join bills b on b.id=i.bill_id where b.created_at>=start_at
   union all select -e.units*(e.rate*100/(100+i.gst_rate)-i.cost_snapshot),i.cost_snapshot
   from shop_entries e join bill_items i on i.id=e.line where e.kind='Return' and e.created_at>=start_at
  ) select metrics||jsonb_build_object('profit',case when count(*) filter(where coalesce(cost,0)<=0)=0
   and not exists(select from shop_entries where kind='Exchange' and created_at>=start_at)
   then round(coalesce(sum(margin),0)-(select coalesce(sum(amount),0) from expenses where spent_on=today)
   -(select coalesce(sum(units*rate),0) from shop_entries where kind in ('Lost','Damaged') and created_at>=start_at),2) end)
   into metrics from movements;
  result:=result||jsonb_build_object('metrics',metrics);
 end if;
 if allowed('reports') or allowed('stock') then
  result:=result||jsonb_build_object('velocity',(with sold as (
   select i.product_id,sum(i.qty) n from bill_items i join bills b on b.id=i.bill_id where b.created_at>=start_at-interval '29 days' group by 1
  ), ranked as (select p.name,coalesce(s.n,0) units from products p left join sold s on s.product_id=p.id where p.active)
  select jsonb_build_object('fast',(select jsonb_agg(f) from (select * from ranked where units>0 order by units desc,name limit 5) f),
   'slow',(select jsonb_agg(f) from (select * from ranked order by units,name limit 5) f))));
 end if;
 return result;
end $$;

create function public.shop_report_v2(p_from timestamptz,p_to timestamptz) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog,public,pg_temp as $$
declare result jsonb:=sales_report(p_from,p_to); split numeric; refunds numeric;
begin
 select coalesce(sum(upi_part),0) into split from bills where created_at>=p_from and created_at<p_to;
 select coalesce(sum(units*rate),0) into refunds from shop_entries where kind='Return' and created_at>=p_from and created_at<p_to;
 return result||jsonb_build_object('bills',(result->'bills')||jsonb_build_object(
 'cash',coalesce((result#>>'{bills,cash}')::numeric,0)-split,'online',coalesce((result#>>'{bills,online}')::numeric,0)+split,'refunds',refunds));
end $$;
revoke all on function public.checkout_v2(uuid,boolean,jsonb,numeric,text,text,text,text,numeric,numeric),
 public.shop_entry(text,text,jsonb),public.shop_summary_v2(),public.shop_report_v2(timestamptz,timestamptz) from public,anon;
grant execute on function public.checkout_v2(uuid,boolean,jsonb,numeric,text,text,text,text,numeric,numeric),
 public.shop_entry(text,text,jsonb),public.shop_summary_v2(),public.shop_report_v2(timestamptz,timestamptz) to authenticated;
create or replace view public.bill_status with (security_invoker=true) as
select b.id,b.bill_no,b.is_gst,b.created_at,b.total,b.paid,b.payment_mode,b.price_type,
       coalesce(c.name,b.walk_in_name) as customer_name,c.phone as customer_phone,c.gstin as customer_gstin,
       case when c.balance is null then b.paid
       else b.total - least(b.total-b.paid, greatest(0, c.balance -
          coalesce(sum(b.total-b.paid) over (
            partition by b.customer_id order by b.created_at desc,b.id desc
            rows between unbounded preceding and 1 preceding),0)))
       end as received,b.upi_part,b.discount
from public.bills b left join public.customers c on c.id=b.customer_id;

create table public.counter_activity (
 id bigint generated always as identity primary key, at_time timestamptz default now(),
 staff text, action text, entity text, record_id text);
alter table public.counter_activity enable row level security;
revoke all on public.counter_activity from public,anon,authenticated;
grant select on public.counter_activity to authenticated;
create policy read_activity on public.counter_activity for select to authenticated using(public.is_owner());
create function public.shop_log_event() returns trigger language plpgsql security definer
set search_path=pg_catalog,public,pg_temp as $$
begin
 insert into counter_activity(staff,action,entity,record_id)
 values(coalesce((select name from profiles where id=auth.uid()),'System'),tg_op,tg_table_name,
 coalesce(to_jsonb(new)->>'id',to_jsonb(old)->>'id'));
 return null;
end $$;
revoke all on function public.shop_log_event() from public,anon,authenticated;
do $$ declare t text; begin
 foreach t in array array['bills','ledger','orders','products','expenses','customers','suppliers','shop_entries','profiles'] loop
 execute format('create trigger log_action after insert or update or delete on public.%I for each row execute function public.shop_log_event()',t);
 end loop;
end $$;
notify pgrst,'reload schema';
