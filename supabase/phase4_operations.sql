-- Apply once after bill_price_type.sql. Use a trusted SQL Editor session.
begin;
set local search_path = public, pg_temp;
drop function if exists claim_first_owner(text);
drop policy if exists "public reads visible products" on products;
revoke all on products, customers from public, anon, authenticated;
grant select, insert on products to authenticated;
grant update(name,category_id,brand,hsn,gst_rate,purchase_price,mrp,retail_price,
 wholesale_price,min_stock,image_url,visible_on_web,active,barcode,unit) on products to authenticated;
grant select on customers to authenticated;
grant insert(name,phone,gstin,is_wholesale,wholesale_status,credit_limit),
 update(name,phone,gstin,is_wholesale,wholesale_status,credit_limit) on customers to authenticated;

-- The website can read only this projection, never the staff product row.
create or replace function shop_catalog() returns table(
 id uuid,name text,brand text,unit text,retail_price numeric,available boolean,category text)
language sql stable security definer set search_path = pg_catalog, public, pg_temp as $$
 select p.id,p.name,p.brand,p.unit,p.retail_price,p.stock>0,c.name
 from products p left join categories c on c.id=p.category_id
 where p.active and p.visible_on_web and (c.id is null or c.visible_on_web)
 and exists(select 1 from settings where key='website' and (value->>'on')::boolean)
 order by p.name,p.id
$$;
revoke all on function shop_catalog() from public;
grant execute on function shop_catalog() to anon,authenticated;

alter table bills add column if not exists walk_in_name text;
alter table bills add column if not exists request_token text;
create unique index bill_replay on bills(created_by,request_token) where request_token is not null;
create or replace function save_bill(p_customer uuid,p_is_gst boolean,p_items jsonb,
 p_paid numeric,p_mode text,p_type text,p_name text,p_request text) returns uuid
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare bid uuid;
begin
 if not is_staff() then raise exception 'Staff required'; end if;
 if nullif(p_request,'') is null then raise exception 'Request ID required'; end if;
 perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text||p_request,0));
 select id into bid from bills where created_by=auth.uid() and request_token=p_request;
 if found then return bid; end if;
 if p_type is null or p_type not in ('retail','wholesale') then raise exception 'Invalid rate type'; end if;
 bid := create_bill(p_customer,p_is_gst,p_items,p_paid,p_mode);
 update bills set request_token=p_request,price_type=p_type,walk_in_name=case when p_customer is null then nullif(trim(p_name),'') end where id=bid;
 return bid;
end $$;
revoke execute on function set_bill_price_type(uuid,text) from public,anon,authenticated;

create table expenses (
 id uuid primary key default gen_random_uuid(),
 category text not null check(trim(category)<>''),
 spent_on date not null, amount numeric(10,2) not null check(amount>0 and amount< 'Infinity'::numeric),
 note text, created_by uuid not null default auth.uid(), created_at timestamptz not null default now()
);
alter table expenses enable row level security;
revoke all on expenses from public,anon,authenticated;
grant select,delete,insert(category,spent_on,amount,note) on expenses to authenticated;
create policy read_expense on expenses for select to authenticated using(is_staff());
create policy log_expense on expenses for insert to authenticated with check(is_staff() and created_by=auth.uid());
create policy delete_expense on expenses for delete to authenticated using(is_owner());

create function list_users() returns table(id uuid,name text,role text,email text)
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
 if not is_owner() then raise exception 'Owner required'; end if;
 return query select p.id,p.name,p.role,u.email::text from profiles p join auth.users u on u.id=p.id order by p.role,p.name;
end $$;
create function add_staff(p_email text,p_name text) returns void
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare uid uuid;
begin
 if not is_owner() then raise exception 'Owner required'; end if;
 select id into strict uid from auth.users where lower(email)=lower(trim(p_email)) and email_confirmed_at is not null;
 insert into profiles(id,name,role) values(uid,nullif(trim(p_name),''),'staff');
exception when no_data_found then raise exception 'Confirmed email account not found';
end $$;
create function remove_staff(p_user uuid) returns void
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
begin
 if not is_owner() then raise exception 'Owner required'; end if;
 delete from profiles where id=p_user and role='staff';
 if not found then raise exception 'Staff member not found'; end if;
end $$;

create or replace function create_order(p_address jsonb,p_payment text,p_items jsonb)
returns bigint language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare cust uuid; oid bigint; r record; price numeric; tax numeric; amount numeric:=0;
begin
 if not exists(select 1 from settings where key='website' and (value->>'on')::boolean
  and (value->>'orders_on')::boolean) then raise exception 'Ordering closed'; end if;
 if lower(trim(coalesce(p_address->>'state',''))) <> 'gujarat'
  or nullif(trim(p_address->>'street'),'') is null then raise exception 'Gujarat delivery address required'; end if;
 if nullif(trim(p_payment),'') is null then raise exception 'Payment mode required'; end if;
 if p_items is null or jsonb_typeof(p_items)<>'array' or jsonb_array_length(p_items)=0 then raise exception 'Empty cart'; end if;
 select c.id into cust from customers c join auth.users u on c.phone=u.phone
 where u.id=auth.uid() and u.phone_confirmed_at is not null and u.phone<>'';
 if cust is null then raise exception 'Verified phone must match a shop customer'; end if;
 insert into orders(customer_id,source,address,payment_mode,total) values(cust,'web',p_address,p_payment,0) returning id into oid;
 for r in select * from jsonb_to_recordset(p_items) as x(product_id uuid,qty int,expected_price numeric) order by x.product_id loop
  if r.qty is null or r.qty<=0 then raise exception 'Invalid quantity'; end if;
  update products p set stock=p.stock-r.qty where p.id=r.product_id and p.active and p.visible_on_web
   and (p.category_id is null or exists(select 1 from categories c where c.id=p.category_id and c.visible_on_web))
   and p.stock>=r.qty and p.retail_price>=0 returning p.retail_price,p.gst_rate into price,tax;
  if not found then raise exception 'Product unavailable or stock too low'; end if;
  if r.expected_price is distinct from price then raise exception 'Price changed. Refresh catalog'; end if;
  insert into stock_moves(product_id,delta,reason) values(r.product_id,-r.qty,'Order '||oid);
  insert into order_items(order_id,product_id,qty,rate,gst_rate) values(oid,r.product_id,r.qty,price,tax);
  amount:=amount+price*r.qty;
 end loop;
 update orders set total=amount where id=oid;
 return oid;
end $$;

create function set_order_status(p_order bigint,p_status text) returns void
language plpgsql security definer set search_path = pg_catalog, public, pg_temp as $$
declare prev text; line record;
begin
 if not is_staff() then raise exception 'Staff required'; end if;
 select status into prev from orders where id=p_order for update;
 if not found or prev is null or p_status is null or not (
  (prev='New' and p_status in ('Packed','Cancelled')) or
  (prev='Packed' and p_status in ('Shipped','Cancelled')) or
  (prev='Shipped' and p_status='Delivered')) then raise exception 'Invalid order transition'; end if;
 if p_status='Cancelled' then
  for line in select product_id,qty from order_items where order_id=p_order order by product_id loop
   update products set stock=stock+line.qty where id=line.product_id;
   insert into stock_moves(product_id,delta,reason) values(line.product_id,line.qty,'Cancelled order '||p_order);
  end loop;
 end if;
 update orders set status=p_status where id=p_order;
end $$;

create function sales_report(p_from timestamptz,p_to timestamptz) returns jsonb
language plpgsql stable security definer set search_path = pg_catalog, public, pg_temp as $$
begin
 if not is_staff() then raise exception 'Staff required'; end if;
 if p_from is null or p_to is null or p_to<=p_from then raise exception 'Invalid date range'; end if;
 return (
 with sales as (select * from bills where created_at>=p_from and created_at<p_to),
 lines as (
  select p.id,p.name,i.qty,i.gst_rate as rate,i.rate*i.qty as amount,
   i.rate*i.qty*100/(100+i.gst_rate) as taxable,p.purchase_price*i.qty as cost,s.is_gst
  from sales s join bill_items i on i.bill_id=s.id join products p on p.id=i.product_id
 ), taxes as (select rate,sum(taxable) taxable,sum(amount-taxable) tax from lines where is_gst group by rate),
 best as (select id,name,sum(qty) qty,sum(amount) amount from lines group by id,name order by sum(amount) desc,id limit 10)
 select jsonb_build_object(
 'bills',(select jsonb_build_object('count',count(*),'sale',sum(total),'paid',sum(paid),
  'gst_sale',sum(total) filter(where is_gst),'non_gst_sale',sum(total) filter(where not is_gst),
  'cash',sum(paid) filter(where payment_mode='cash'),'online',sum(paid) filter(where payment_mode<>'cash')) from sales),
 'items',(select jsonb_build_object('taxable_all',sum(taxable),'taxable_with_cost',sum(taxable) filter(where cost>0),
  'cost',sum(cost) filter(where cost>0)) from lines),
 'expenses',(select coalesce(sum(amount),0) from expenses where spent_on>=(p_from at time zone 'Asia/Kolkata')::date
   and spent_on<(p_to at time zone 'Asia/Kolkata')::date),
 'gst',coalesce((select jsonb_agg(t order by rate) from taxes t),'[]'::jsonb),
 'top',coalesce((select jsonb_agg(b order by amount desc,id) from best b),'[]'::jsonb))
 );
end $$;
revoke all on function save_bill(uuid,boolean,jsonb,numeric,text,text,text,text),list_users(),
 add_staff(text,text),remove_staff(uuid),set_order_status(bigint,text),
 sales_report(timestamptz,timestamptz),create_order(jsonb,text,jsonb) from public,anon;
grant execute on function save_bill(uuid,boolean,jsonb,numeric,text,text,text,text),list_users(),
 add_staff(text,text),remove_staff(uuid),set_order_status(bigint,text),
 sales_report(timestamptz,timestamptz),create_order(jsonb,text,jsonb) to authenticated;
create index expenses_date on expenses(spent_on);
create index if not exists bills_recent on bills(created_at desc,id desc);
create index if not exists orders_recent on orders(created_at desc,id desc);
create index if not exists bill_lines on bill_items(bill_id);
create index if not exists order_lines on order_items(order_id);
commit;
