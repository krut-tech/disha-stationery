-- Apply once after phase4_operations, in a staging copy first.
begin;
set local search_path=public,pg_temp;
alter table profiles add column features text[] not null default
 array['billing','stock','credit','orders','expenses','reports'];
alter table customers add column due_date date;
grant update(due_date) on customers to authenticated;
create table blocked_shop_sessions(session_id uuid primary key, blocked_at timestamptz default now());
alter table blocked_shop_sessions enable row level security;
revoke all on blocked_shop_sessions from public,anon,authenticated;

create function shop_session() returns boolean language sql stable security definer
set search_path=pg_catalog,public,pg_temp as $$
 select exists(select 1 from auth.sessions s where s.user_id=auth.uid()
  and s.id=(auth.jwt()->>'session_id')::uuid
  and not exists(select from blocked_shop_sessions b where b.session_id=s.id))
 and (coalesce(auth.jwt()->>'aal','')='aal2' or not exists(
 select from auth.mfa_factors where user_id=auth.uid() and status='verified'))
$$;
create or replace function is_staff() returns boolean language sql stable security definer
set search_path=pg_catalog,public,pg_temp as $$
 select shop_session() and exists(select from profiles where id=auth.uid())
$$;
create or replace function is_owner() returns boolean language sql stable security definer
set search_path=pg_catalog,public,pg_temp as $$
 select shop_session() and exists(select from profiles where id=auth.uid() and role='owner')
$$;
create function allowed(feature text) returns boolean language sql stable security definer
set search_path=pg_catalog,public,pg_temp as $$
 select shop_session() and exists(select from profiles where id=auth.uid()
 and (role='owner' or feature=any(features)))
$$;
alter policy profiles_self on profiles using ((id=auth.uid() and shop_session()) or is_owner());
create function staff_features(p_user uuid,p_features text[]) returns void language plpgsql security definer
set search_path=pg_catalog,public,pg_temp as $$
begin
 if not is_owner() or p_features is null or not (p_features <@ array['billing','stock','credit','orders','expenses','reports'])
 then raise exception 'Owner and valid permissions required'; end if;
 update profiles set features=p_features where id=p_user and role='staff';
 if not found then raise exception 'Staff account not found'; end if;
end $$;
create function shop_devices() returns table(sid uuid,device text,started timestamptz,current_device boolean)
language sql stable security definer set search_path=pg_catalog,public,pg_temp as $$
 select s.id,coalesce(s.user_agent,'Unknown device')::text,s.created_at,s.id=(auth.jwt()->>'session_id')::uuid
 from auth.sessions s where s.user_id=auth.uid() and is_staff()
 and not exists(select from blocked_shop_sessions b where b.session_id=s.id) order by s.created_at desc
$$;
create function block_shop_device(p_sid uuid) returns void language plpgsql security definer
set search_path=pg_catalog,public,pg_temp as $$
begin
 if not is_staff() or p_sid=(auth.jwt()->>'session_id')::uuid then raise exception 'Invalid session'; end if;
 insert into blocked_shop_sessions(session_id) select id from auth.sessions where user_id=auth.uid() and id=p_sid;
 if not found then raise exception 'Session not found'; end if;
end $$;

drop policy staff_all on products;
create policy product_view on products for select to authenticated using
 ((select allowed('stock') or allowed('billing') or allowed('orders')));
create policy product_add on products for insert to authenticated with check ((select allowed('stock')));
create policy product_edit on products for update to authenticated using ((select allowed('stock')));
alter policy staff_all on categories using ((select allowed('stock'))) with check ((select allowed('stock')));
create policy category_lookup on categories for select to authenticated using ((select allowed('billing')));
drop policy staff_all on customers;
create policy customer_view on customers for select to authenticated using
 ((select allowed('credit') or allowed('billing') or allowed('orders')));
create policy customer_add on customers for insert to authenticated with check ((select allowed('credit')));
create policy customer_edit on customers for update to authenticated using ((select allowed('credit')));
alter policy staff_read on stock_moves using ((select allowed('stock')));
alter policy staff_read on bills using ((select allowed('billing') or allowed('credit')));
alter policy staff_read on bill_items using ((select allowed('billing')));
alter policy staff_read on orders using ((select allowed('orders')));
alter policy staff_read on order_items using ((select allowed('orders')));
alter policy staff_read on ledger using ((select allowed('credit')));
alter policy read_expense on expenses using ((select allowed('expenses')));
alter policy log_expense on expenses with check ((select allowed('expenses')) and created_by=auth.uid());

-- Keep private implementations inaccessible to PostgREST callers.
alter function adjust_stock(uuid,int,text) rename to stock_internal;
alter function receive_payment(uuid,numeric,text,text) rename to payment_internal;
alter function sales_report(timestamptz,timestamptz) rename to report_internal;
alter function set_order_status(bigint,text) rename to transition_internal;
alter function save_bill(uuid,boolean,jsonb,numeric,text,text,text,text) rename to bill_internal;
revoke execute on function stock_internal(uuid,int,text),payment_internal(uuid,numeric,text,text),
 report_internal(timestamptz,timestamptz),transition_internal(bigint,text),
 bill_internal(uuid,boolean,jsonb,numeric,text,text,text,text),create_bill(uuid,boolean,jsonb,numeric,text)
 from public,anon,authenticated;

create function adjust_stock(p_product uuid,p_delta int,p_reason text) returns int language plpgsql security definer
set search_path=pg_catalog,public,pg_temp as $$
begin
 if not allowed('stock') then raise exception 'Stock permission required'; end if;
 return stock_internal(p_product,p_delta,p_reason);
end $$;
create function receive_payment(p_customer uuid,p_amount numeric,p_mode text,p_ref text default null)
returns numeric language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare remaining numeric;
begin
 if not allowed('credit') then raise exception 'Credit permission required'; end if;
 remaining:=payment_internal(p_customer,p_amount,p_mode,p_ref);
 if remaining=0 then update customers set due_date=null where id=p_customer; end if;
 return remaining;
end $$;
alter table bill_items add column hsn_snapshot text;
alter table bill_items add column cost_snapshot numeric(10,2);
create table counter_receipts (
 actor uuid not null, token text not null, result text not null,
 created_at timestamptz not null default now(), primary key(actor,token));
alter table counter_receipts enable row level security;
revoke all on counter_receipts from public,anon,authenticated;

create function save_bill(p_customer uuid,p_is_gst boolean,p_items jsonb,p_paid numeric,p_mode text,
 p_type text,p_name text,p_request text) returns uuid language plpgsql security definer
set search_path=pg_catalog,public,pg_temp as $$
declare bid uuid;
begin
 if not allowed('billing') then raise exception 'Billing permission required'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text||p_request,0));
 select id into bid from bills where created_by=auth.uid() and request_token=p_request;
 if found then return bid; end if;
 if exists(select from counter_receipts where actor=auth.uid() and token=p_request) then
  raise exception 'Already discarded';
 end if;
 if not allowed('credit') and coalesce(p_paid,0)<(select sum(qty*rate) from jsonb_to_recordset(p_items) x(qty int,rate numeric))
 then raise exception 'Credit permission required'; end if;
 bid:=bill_internal(p_customer,p_is_gst,p_items,p_paid,p_mode,p_type,p_name,p_request);
 if not allowed('credit') and exists(select from bills where id=bid and total>paid)
 then raise exception 'Credit permission required'; end if;
 update bill_items i set hsn_snapshot=coalesce(nullif(trim(p.hsn),''),'Unassigned'),cost_snapshot=p.purchase_price
 from products p where p.id=i.product_id and i.bill_id=bid;
 return bid;
end $$;

create table order_history(
 id bigint generated always as identity primary key,order_id bigint not null references orders(id),
 status text not null, changed_at timestamptz not null default now(),changed_by uuid default auth.uid());
create index order_history_lookup on order_history(order_id,id);
alter table order_history enable row level security;
revoke all on order_history from public,anon,authenticated;
grant select on order_history to authenticated;
create policy history_view on order_history for select to authenticated using ((select allowed('orders')));
create function record_order() returns trigger language plpgsql security definer
set search_path=pg_catalog,public,pg_temp as $$
begin
 insert into order_history(order_id,status) values(new.id,new.status);
 return new;
end $$;
create trigger track_order after insert or update of status on orders for each row execute function record_order();
create function set_order_status(p_order bigint,p_status text) returns void language plpgsql security definer
set search_path=pg_catalog,public,pg_temp as $$
declare previous text; item record;
begin
 if not allowed('orders') then raise exception 'Order permission required'; end if;
 select status into strict previous from orders where id=p_order for update;
 if previous='Delivered' and p_status='Return requested' then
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

create function sales_report(p_from timestamptz,p_to timestamptz) returns jsonb
language plpgsql stable security definer set search_path=pg_catalog,public,pg_temp as $$
declare base jsonb; hs jsonb; costs jsonb;
begin
 if not allowed('reports') then raise exception 'Reports permission required'; end if;
 base:=report_internal(p_from,p_to);
 with lines as (
 select coalesce(i.hsn_snapshot,nullif(trim(p.hsn),''),'Unassigned') hsn,i.gst_rate rate,
 i.qty,i.qty*i.rate amount,i.qty*i.rate*100/(100+i.gst_rate) taxable
 from bills b join bill_items i on i.bill_id=b.id join products p on p.id=i.product_id
 where b.is_gst and b.created_at>=p_from and b.created_at<p_to
 ), summary as (select hsn,rate,sum(qty) qty,round(sum(taxable),2) taxable,
 round(sum(amount-taxable),2) tax from lines group by hsn,rate)
 select coalesce(jsonb_agg(s order by hsn,rate),'[]'::jsonb) into hs from summary s;
 with lines as (select i.qty*i.rate*100/(100+i.gst_rate) taxable,
 i.qty*coalesce(i.cost_snapshot,p.purchase_price) cost
 from bills b join bill_items i on i.bill_id=b.id join products p on p.id=i.product_id
 where b.created_at>=p_from and b.created_at<p_to)
 select jsonb_build_object('taxable_all',sum(taxable),'taxable_with_cost',sum(taxable) filter(where cost>0),
 'cost',sum(cost) filter(where cost>0)) into costs from lines;
 return base||jsonb_build_object('hsn',hs,'items',costs);
end $$;

create index active_reorder on products(id) where active and stock<=coalesce(min_stock,0);
create index balances_due on customers(balance) where balance>0;
create index pending_orders on orders(id) where status='New';
create function shop_dashboard() returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public,pg_temp as $$
declare today date:=(now() at time zone 'Asia/Kolkata')::date;
 start_at timestamptz:=today::timestamp at time zone 'Asia/Kolkata';
 result jsonb:='{}'; chart jsonb;
begin
 if not is_staff() then raise exception 'Access required'; end if;
 if allowed('billing') or allowed('reports') then
  select jsonb_build_object('bills',count(*),'sale',sum(total),'cash',sum(paid) filter(where payment_mode='cash'),
   'online',sum(paid) filter(where payment_mode<>'cash'),'udhar',sum(total-paid))
  into result from bills where created_at>=start_at;
 end if;
 if allowed('stock') then result:=result||jsonb_build_object('low',(select count(*) from products
 where active and stock<=coalesce(min_stock,0))); end if;
 if allowed('orders') then result:=result||jsonb_build_object('orders',(select count(*) from orders where status='New')); end if;
 if allowed('credit') then result:=result||(select jsonb_build_object('due',sum(balance),'customers',count(*),
 'overdue',count(*) filter(where due_date<today)) from customers where balance>0); end if;
 if allowed('reports') then
  with days as (select today-n as day from generate_series(0,6) n),
  sold as (select (b.created_at at time zone 'Asia/Kolkata')::date as day,
   sum(i.qty*i.rate) sale,sum(i.qty*(i.rate*100/(100+i.gst_rate)-coalesce(i.cost_snapshot,p.purchase_price)))
   filter(where coalesce(i.cost_snapshot,p.purchase_price)>0) profit
   from bills b join bill_items i on b.id=i.bill_id join products p on p.id=i.product_id
   where b.created_at>=start_at-interval '144 hours' group by 1),
  spent as (select spent_on as day,sum(amount) expense from expenses where spent_on>=today-6 group by 1)
  select jsonb_agg(jsonb_build_object('day',d.day,'sale',s.sale,'profit',s.profit,'expense',e.expense)
  order by d.day) into chart from days d left join sold s using(day) left join spent e using(day);
  result:=result||jsonb_build_object('chart',chart);
 end if;
 return result;
end $$;
revoke all on function shop_devices(),block_shop_device(uuid),staff_features(uuid,text[]),
 adjust_stock(uuid,int,text),receive_payment(uuid,numeric,text,text),save_bill(uuid,boolean,jsonb,numeric,text,text,text,text),
 set_order_status(bigint,text),sales_report(timestamptz,timestamptz),shop_dashboard() from public,anon;
grant execute on function shop_devices(),block_shop_device(uuid),staff_features(uuid,text[]),
 adjust_stock(uuid,int,text),receive_payment(uuid,numeric,text,text),save_bill(uuid,boolean,jsonb,numeric,text,text,text,text),
 set_order_status(bigint,text),sales_report(timestamptz,timestamptz),shop_dashboard() to authenticated;
create function counter_access() returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,public,pg_temp as $$
declare factor uuid;
begin
 if auth.uid() is null then return null; end if;
 if coalesce(auth.jwt()->>'aal','')<>'aal2' then
  select id into factor from auth.mfa_factors where user_id=auth.uid()
   and factor_type='totp' and status='verified' order by created_at limit 1;
  if found then return jsonb_build_object('challenge',factor); end if;
 end if;
 if not is_staff() then return null; end if;
 return (select to_jsonb(p) from profiles p where id=auth.uid());
end $$;
revoke all on function counter_access() from public,anon;
grant execute on function counter_access() to authenticated;

-- Every mutation has a writer-scoped replay key. Cancellation takes the
-- same lock as submission so a delayed request cannot revive a discard.
create function counter_change(p_request text,p_kind text,p_body jsonb) returns text
language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare prior text; actual int; result_id text;
begin
 if not is_staff() or nullif(p_request,'') is null then raise exception 'Login required'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text||p_request,0));
 select result into prior from counter_receipts where actor=auth.uid() and token=p_request;
 if found then return prior; end if;
 if p_kind='discard' then
  select id::text into result_id from bills where request_token=p_request and created_by=auth.uid();
  result_id:=coalesce(result_id,'discarded');
 elsif p_kind='stock' and allowed('stock') then
  select stock into strict actual from products where id=(p_body->>'product')::uuid for update;
  if actual is distinct from (p_body->>'expected')::int then
   raise exception 'Stock changed to %. Discard and recount.',actual;
  end if;
  perform stock_internal((p_body->>'product')::uuid,(p_body->>'delta')::int,p_body->>'reason');
  result_id:='stock';
 elsif p_kind='payment' and allowed('credit') then
  perform 1 from customers where id=(p_body->>'customer')::uuid and balance=(p_body->>'expected')::numeric for update;
  if not found then raise exception 'Balance changed. Check ledger before re-entering payment.'; end if;
  result_id:=receive_payment((p_body->>'customer')::uuid,(p_body->>'amount')::numeric,p_body->>'mode',p_body->>'ref')::text;
 elsif p_kind='order' and allowed('orders') then
  perform 1 from orders where id=(p_body->>'order')::bigint and status=p_body->>'previous' for update;
  if not found then raise exception 'Order changed. Refresh status before retrying.'; end if;
  perform set_order_status((p_body->>'order')::bigint,p_body->>'status');
  result_id:='order';
 elsif p_kind='expense' and allowed('expenses') then
  insert into expenses(category,spent_on,amount,note) values(p_body->>'category',(p_body->>'spent_on')::date,
    (p_body->>'amount')::numeric,p_body->>'note') returning id::text into result_id;
 else raise exception 'Access denied'; end if;
 insert into counter_receipts(actor,token,result) values(auth.uid(),p_request,result_id);
 return result_id;
end $$;
revoke all on function counter_change(text,text,jsonb) from public,anon;
grant execute on function counter_change(text,text,jsonb) to authenticated;
commit;
