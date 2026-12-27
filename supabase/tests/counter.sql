begin;
do $$ begin
 if current_database()<>'disha_test' then raise exception 'Use empty disha_test'; end if;
end $$;
\i supabase/phase6_khata.sql
\i supabase/phase7_bill_status.sql
\i supabase/phase8_shop.sql
\i supabase/phase9_store.sql
\i supabase/phase10_receipts.sql
create schema disha_recovery;
create table disha_recovery.snapshots(day date primary key, payload jsonb);
insert into disha_recovery.snapshots(day) values((now() at time zone 'Asia/Kolkata')::date);
\i supabase/phase11_notifications.sql
\i supabase/phase12_counter.sql
\i supabase/phase13_daily.sql
\i supabase/phase14_returns.sql
\i supabase/phase15_exchange.sql
\i supabase/phase16_pickup.sql
\i supabase/phase17_bill_time.sql
\i supabase/phase12_hardening.sql
\i supabase/phase18_shop_settings.sql
\i supabase/phase19_pickup_payment.sql
\i supabase/phase20_live_balance.sql
\i supabase/phase25_web_delivery.sql
\i supabase/phase26_supplier_expense.sql
insert into settings(key,value) values('shop','{"upiId":"sample@bank","footer":"Test"}')
on conflict(key) do update set value=excluded.value;
update settings set value='{"name":"Legacy"}' where key='shop';
do $$begin assert (select value->>'upiId'='sample@bank' and value->>'footer'='Test' from settings where key='shop');end$$;
update settings set value='{"upiId":""}' where key='shop';
do $$begin assert (select value->>'upiId'='' from settings where key='shop');end$$;
do $$ begin assert not has_function_privilege('anon','public.shop_alerts(timestamptz)','execute'); end $$;
insert into auth.users(id,email,email_confirmed_at,phone,phone_confirmed_at)
values('00000000-0000-0000-0000-000000000001','test@example.invalid',now(),'001',now());
insert into auth.sessions(id,user_id) select '00000000-0000-0000-0000-000000000002',id from auth.users;
insert into profiles(id,role) select id,'staff' from auth.users;
insert into customers(name,phone) values('Sample','001');
insert into products(id,name,stock,min_stock,hsn,retail_price,purchase_price,gst_rate)
values('00000000-0000-0000-0000-000000000003','Pen',10,3,'9608',118,50,18);
set local request.jwt.claims='{"sub":"00000000-0000-0000-0000-000000000001","session_id":"00000000-0000-0000-0000-000000000002","aal":"aal1"}';
set local role authenticated;
do $$
declare
 cart jsonb:='[{"product_id":"00000000-0000-0000-0000-000000000003","qty":1,"rate":118,"expected_price":118}]';
 bid uuid; oid bigint; report jsonb;
begin
 assert counter_access()->>'role'='staff';
 begin perform drawer_summary(); raise exception using errcode='XX000',message='Owner check missing';
 exception when sqlstate 'P0001' then assert sqlerrm='Owner required';end;
 assert shop_alerts() ? 'sale' and shop_alerts() ? 'stock' and not (shop_alerts() ? 'approval');
 update products set packet_size=6,box_size=48;
 assert (select packet_size is null from products);
 assert (select count(*) from product_reviews)=1;
 begin
  perform decide_product((select id from product_reviews),true);
  raise exception using errcode='XX000',message='staff bypass';
 exception when sqlstate 'P0001' then null; end;
 begin
  insert into products(name,retail_price,stock) values(' pen ',100,2);
  raise exception using errcode='XX000',message='duplicate product';
 exception when unique_violation then null; end;
 begin
  insert into customers(name,phone) values('Clone','00-1');
  raise exception using errcode='XX000',message='duplicate customer';
 exception when unique_violation then null; end;
 assert (select count(*) from shop_devices())=1;
 bid:=save_bill(null,true,cart,118,'cash','retail','Buyer','retry');
 assert bid=save_bill(null,true,cart,118,'cash','retail','Buyer','retry');
 assert (select stock from products)=9;
 report:=sales_report(now()-interval '1 day',now()+interval '1 day');
 assert report#>>'{hsn,0,hsn}'='9608';
 assert (report#>>'{hsn,0,tax}')::numeric=18;
 assert (shop_dashboard()->>'sale')::numeric=118;
 assert jsonb_array_length(shop_dashboard()->'chart')=7;
 oid:=create_order('{"street":"Test","state":"Gujarat"}','cash',cart);
 assert counter_change('order','order',jsonb_build_object('order',oid,'previous','New','status','Packed'))='order';
 assert counter_change('order','order','{}')='order';
 perform set_order_status(oid,'Shipped');
 perform set_order_status(oid,'Delivered');
 perform set_order_status(oid,'Return requested');
 perform set_order_status(oid,'Returned');
 assert (select count(*) from order_history)=6;
 assert (select stock from products)=9;
 perform counter_change('stock','stock','{"product":"00000000-0000-0000-0000-000000000003","expected":9,"delta":2,"reason":"test"}');
 perform counter_change('stock','stock','{}');
 assert (select stock from products)=11;
 perform counter_change('exp','expense','{"category":"Test","spent_on":"2026-01-01","amount":50}');
 assert (select count(*) from expenses)=1;
 begin
  perform counter_change('stale','stock','{"product":"00000000-0000-0000-0000-000000000003","expected":9,"delta":2}');
  raise exception using errcode='XX000',message='conflict not caught';
 exception when sqlstate 'P0001' then null; end;
 perform save_bill((select id from customers limit 1),true,cart,0,'cash','retail',null,'credit');
 assert counter_change('partial','payment',jsonb_build_object('customer',(select id from customers limit 1),
   'expected',118,'amount',50,'mode','cash'))::numeric=68;
 assert counter_change('partial','payment','{}')::numeric=68;
 assert (select balance from customers limit 1)=68;
 assert counter_change('discard','discard','{}')='discarded';
end $$;
reset role;
-- Second counter session sees the first sale, cannot replay it or apply stale stock.
insert into auth.sessions(id,user_id) select '00000000-0000-0000-0000-000000000004',id from auth.users;
set local request.jwt.claims='{"sub":"00000000-0000-0000-0000-000000000001","session_id":"00000000-0000-0000-0000-000000000004","aal":"aal1"}';
set local role authenticated;
do $$ begin
 assert (select count(*) from shop_devices())=2;
 assert (select balance=68 from customers);
 assert (select stock=10 from products);
 perform counter_change('stock','stock','{}');
 assert (select stock=10 from products);
 begin
  perform counter_change('second-stale','stock','{"product":"00000000-0000-0000-0000-000000000003","expected":11,"delta":2,"reason":"Purchase"}');
  raise exception using errcode='XX000',message='Stale device overwrote stock';
 exception when sqlstate 'P0001' then null; end;
end $$;
reset role;
update profiles set features='{}';
do $$ begin assert not (shop_alerts() ?| array['stock','payment','sale','orders','orderTotal','summary','backup','approval']); end $$;
set local role authenticated;
do $$ begin
 assert not allowed('stock');
 begin
  perform receive_invoice('Test','403',current_date,'[{}]',true);
  raise exception using errcode='XX000',message='unauthorized receipt';
 exception when sqlstate 'P0001' then assert sqlerrm='Stock permission and confirmation required'; end;
 assert (select count(*) from products)=0;
 begin
  perform adjust_stock('00000000-0000-0000-0000-000000000003',1,'test');
  raise exception using errcode='XX000',message='permission failure';
 exception when sqlstate 'P0001' then null; end;
end $$;
reset role;
update profiles set role='owner';
set local role authenticated;
do $$
declare p uuid:='00000000-0000-0000-0000-000000000003'; vendor uuid; bid uuid; line_id uuid; entry_id uuid;
begin
 perform decide_product((select id from product_reviews),true);
 assert (select packet_size=6 and box_size=48 from products);
 insert into suppliers(name) values('Sample dealer') returning id into vendor;
 entry_id:=shop_entry('purchase','Purchase',jsonb_build_object('product',p,'qty',10,'rate',52,'supplier',vendor));
 assert entry_id=shop_entry('purchase','Purchase',jsonb_build_object('product',p,'qty',10,'rate',52,'supplier',vendor));
 perform shop_entry('giveback','Supplier return',jsonb_build_object('product',p,'qty',2,'rate',52,'supplier',vendor));
 bid:=checkout_v2(null,true,jsonb_build_array(jsonb_build_object('product_id',p,'qty',1,'rate',100)),100,'cash','retail','Test','split',40,18);
 assert (select upi_part=40 and discount=18 from bill_status where id=bid);
 select id into line_id from bill_items where bill_id=bid;
 perform shop_entry('refund','Return',jsonb_build_object('line',line_id,'qty',1));
 begin
  perform shop_entry('refund2','Return',jsonb_build_object('line',line_id,'qty',1));
  raise exception using errcode='XX000',message='duplicate return';
 exception when sqlstate 'P0001' then null; end;
 assert (shop_summary_v2() ? 'metrics');
 assert (shop_report_v2(now()-interval '1 day',now()+interval '1 day')#>>'{bills,refunds}')::numeric=100;
 assert exists(select from counter_activity);
end $$;
do $$
declare
 item jsonb:='{"name":"DOMS Pencil","category":"Pencils","pack":"Box","factor":10,"quantity":2,"price":50,"retail":8,"tax":0}';
 existing jsonb;
begin
 begin
  perform receive_invoice('Vendor','A-1',current_date,jsonb_build_array(item),false);
  raise exception using errcode='XX000',message='confirmation bypass';
 exception when sqlstate 'P0001' then assert sqlerrm='Stock permission and confirmation required'; end;
 begin
  perform receive_invoice('Vendor','A-1',current_date,jsonb_build_array(item,'{}'::jsonb),true);
  raise exception using errcode='XX000',message='partial receipt';
 exception when sqlstate 'P0001' then assert sqlerrm like 'Check quantity%'; end;
 assert not exists(select from suppliers where name='Vendor');
 assert not exists(select from categories where name='Pencils');
 assert not exists(select from products where name='DOMS Pencil');
 perform receive_invoice('Vendor','A-1',current_date,jsonb_build_array(item),true);
 select jsonb_build_object('id',id,'stock',stock,'oldCost',purchase_price,'unit',unit)
 into existing from products where name='DOMS Pencil';
 assert (existing->>'stock')::int=20 and (existing->>'oldCost')::numeric=5;
 begin
  perform receive_invoice(' vendor ','a-1',current_date,jsonb_build_array(item||existing),true);
  raise exception using errcode='XX000',message='duplicate receipt';
 exception when sqlstate 'P0001' then assert sqlerrm='Invoice already recorded'; end;
 perform receive_invoice('Vendor','A-2',current_date,jsonb_build_array(item||existing),true);
 assert (select stock=40 from products where name='DOMS Pencil');
 begin
  perform receive_invoice('Vendor','A-3',current_date,jsonb_build_array(item||existing),true);
  raise exception using errcode='XX000',message='stale receipt';
 exception when sqlstate 'P0001' then assert sqlerrm like 'Stock, cost%'; end;
 assert (select count(*) from purchase_receipts)=2;
 assert shop_alerts() ? 'approval' and shop_alerts()->>'backup' is not null;
 assert (shop_alerts(now()-interval '1 hour')->>'stock')::int>0;
end $$;
select receive_invoice('Test store','NEW-1',current_date,'[{"name":"Blue Pen","barcode":"8901234567890","pack":"Dozen","factor":12,"quantity":10,"price":100,"retail":12,"tax":0,"category":"Pens"}]',true);
do $$ begin
 assert exists(select from shop_entries e join products p on p.id=e.product where p.barcode='8901234567890' and p.stock=120 and e.line_total=1000);
end $$;
do $$
declare cust uuid:=(select id from customers limit 1); p uuid:='00000000-0000-0000-0000-000000000003';
 b uuid; l uuid; pay uuid; before_stock int;
begin
 select stock into before_stock from products where id=p;
 b:=checkout_v2(cust,true,jsonb_build_array(jsonb_build_object('product_id',p,'qty',3,'rate',100)),50,'cash','retail',null,'return-case',0,0);
 select id into l from bill_items where bill_id=b;
 -- Both credit sales are in this transaction. The earlier payment must stay on the first bill.
 assert (select created_at from bills where id=b) >
        (select created_at from bills where request_token='credit' and customer_id=cust);
 assert (select total-received=250 from bill_status where id=b);
 assert (select sum(total-received)=68 from bill_status where id<>b);
 perform shop_entry('one-back','Return',jsonb_build_object('line',l,'qty',1,'expected_due',250));
 assert (select total-received=150 and return_credit=100 from bill_status where id=b);
 assert (select balance=218 from customers where id=cust);
 perform shop_entry('two-back','Return',jsonb_build_object('line',l,'qty',2,'expected_due',150));
 assert (select total=received and return_credit=250 from bill_status where id=b);
 assert (select balance=68 from customers where id=cust);
 assert (select stock=before_stock from products where id=p);
 select id into pay from ledger where customer_id=cust and bill_id is null and amount=50;
 assert reverse_collection(pay,68,'Wrong cash amount')=118;
 begin perform reverse_collection(pay,118,'Duplicate reversal');raise exception using errcode='XX000',message='duplicate reversal';
 exception when sqlstate 'P0001' then assert sqlerrm='Already reversed';end;
 b:=checkout_v2(cust,true,jsonb_build_array(jsonb_build_object('product_id',p,'qty',1,'rate',100)),10,'cash','retail',null,'void-case',0,0);
 perform cancel_sale(b,90,'Duplicate invoice');
 assert (select cancel_reason is not null and total=received from bill_status where id=b);
 assert (select balance=118 from customers where id=cust);
 assert (select stock=before_stock from products where id=p);
end $$;
do $$
declare p uuid:='00000000-0000-0000-0000-000000000003'; b uuid; nb uuid; args jsonb;
begin
 b:=checkout_v2(null,true,jsonb_build_array(jsonb_build_object('product_id',p,'qty',1,'rate',100)),100,'cash','retail',null,'exchange-demo',0,0);
 args:=jsonb_build_object('line',(select id from bill_items where bill_id=b),'qty',1,
    'expected_due',0,'replacement',(select id from products where name='Blue Pen'),'new_rate',12,'new_gst',0);
 nb:=exchange_sale('exchange-test',args);
 assert nb=exchange_sale('exchange-test',args);
 assert (select stock=119 from products where name='Blue Pen');
 assert (select paid=12 and total=12 from bills where id=nb);
 assert exists(select from shop_entries where replacement_bill=nb);
end $$;
do $$
declare p uuid; args jsonb; oid bigint; t uuid; b uuid;
begin
 select id into p from products where name='Blue Pen';
 args:=jsonb_build_object('name','Pickup test','phone','9000000000','pickup',current_date,
  'items',jsonb_build_array(jsonb_build_object('product_id',p,'qty',100,'rate',12)));
 oid:=new_pickup('bulk-test',args,'pickup')::bigint;
 assert oid=new_pickup('bulk-test',args,'pickup')::bigint;
 assert (select stock=119 from products where id=p);
 perform set_order_status(oid,'Packed');
 assert (select stock=19 from products where id=p);
 perform set_order_status(oid,'Cancelled');
 assert (select stock=119 from products where id=p);
 oid:=new_pickup('bulk-test2',args,'pickup')::bigint;
 perform set_order_status(oid,'Packed');
 t:=pickup_checkout(oid,'start');
 begin perform pickup_checkout(oid,'start');raise exception using errcode='XX000',message='second checkout';
 exception when sqlstate 'P0001' then assert sqlerrm='Checkout in progress';end;
 b:=pickup_checkout(oid,'bill',t,'upi',null,false);
 assert b=pickup_checkout(oid,'bill',t,'upi',null,false);
 assert (select stock=19 from products where id=p);
 assert (select paid=1200 and total=1200 from bills where id=b);
 assert (select status='Delivered' and pickup_bill=b from orders where id=oid);
 assert not has_function_privilege('anon','public.new_pickup(text,jsonb,text)','execute');
end $$;
do $$
declare p uuid; args jsonb; oid bigint; t uuid; b uuid; prev numeric;
begin
 select id into p from products where name='Blue Pen';
 args:=jsonb_build_object('name','Advance test','phone','9000000000','pickup',current_date,
  'items',jsonb_build_array(jsonb_build_object('product_id',p,'qty',10,'rate',12)));
 prev:=(drawer_summary()->>'Cash sales')::numeric;
 oid:=new_pickup('advance-case',args,'pickup')::bigint;
 t:=pickup_payment(oid,'start_advance');
 perform pickup_payment(oid,'advance',t,'cash',null,true,30,0);
 assert (drawer_summary()->>'Cash deposits')::numeric=30;
 perform set_order_status(oid,'Packed');
 begin perform pickup_checkout(oid,'start');raise exception using errcode='XX000',message='stale client';
 exception when sqlstate 'P0001' then assert sqlerrm='Refresh order';end;
 t:=pickup_payment(oid,'start',p_expected=>30);
 begin perform pickup_payment(oid,'bill',t,'upi',null,false,91,30);raise exception using errcode='XX000',message='overpayment';
 exception when sqlstate 'P0001' then assert sqlerrm='Check payment amount';end;
 b:=pickup_payment(oid,'bill',t,'upi',null,false,90,30);
 assert (select paid=120 and upi_part=90 from bills where id=b);
 assert (drawer_summary()->>'Cash sales')::numeric=prev;
 assert (select stock=9 from products where id=p);
 oid:=new_pickup('advance-refund',args,'pickup')::bigint;
 t:=pickup_payment(oid,'start_advance');
 perform pickup_payment(oid,'advance',t,'cash',null,true,10,0);
 begin perform set_order_status(oid,'Cancelled');raise exception using errcode='XX000',message='unrefunded';
 exception when sqlstate 'P0001' then assert sqlerrm like 'Confirm the advance%';end;
 perform pickup_payment(oid,'refund',p_expected=>10);
 assert (drawer_summary()->>'Cash deposits refunded')::numeric=10;
 assert (select status='Cancelled' from orders where id=oid);
 assert not has_function_privilege('anon','public.pickup_payment(bigint,text,uuid,text,uuid,boolean,numeric,numeric)','execute');
end $$;
reset role;
update settings set value='{"upiId":"example@bank"}' where key='shop';
set local role authenticated;
do $$
declare cust uuid:=(select id from customers limit 1); token text; b uuid; payload jsonb;
begin
 assert not has_table_privilege('anon','public.bill_links','select');
 assert not has_function_privilege('anon','public.issue_bill_link(uuid,numeric,text)','execute');
 select id into b from bills where request_token='credit';
 token:=issue_bill_link(b,118,'example@bank');
 perform set_config('test.link',token,true);
end $$;
set local role anon;
do $$begin
 assert read_bill_link(repeat('0',64)) is null;
 assert read_bill_link(current_setting('test.link'))->>'status'='open';
 assert (read_bill_link(current_setting('test.link'))->>'amount')::numeric=118;
end$$;
reset role;
set local role authenticated;
select counter_change('link-half','payment',jsonb_build_object('customer',(select id from customers limit 1),'expected',118,'amount',50,'mode','cash'));
set local role anon;
do $$begin assert (read_bill_link(current_setting('test.link'))->>'amount')::numeric=68;end$$;
set local role authenticated;
select counter_change('link-final','payment',jsonb_build_object('customer',(select id from customers limit 1),'expected',68,'amount',68,'mode','upi'));
set local role anon;
do $$begin assert read_bill_link(current_setting('test.link'))='{"status":"closed"}'::jsonb;end$$;
reset role;
update bill_links set expires=now()-interval '1 minute';
set local role anon;
do $$begin assert read_bill_link(current_setting('test.link')) is null;end$$;
set local role authenticated;
select record_drawer(drawer_summary(),100,200,0,0,'Test count');
do $$ begin assert jsonb_array_length(shelf_review())>0;assert (select count(*) from cash_counts)=1;end $$;
reset role;
-- Website delivery makes one paid bill and leaves reserved stock unchanged.
do $$
declare oid bigint; bid uuid; before int;
begin
 insert into orders(customer_id,source,status,payment_mode,total)
 values((select id from customers limit 1),'web','Shipped','cash',236) returning id into oid;
 insert into order_items(order_id,product_id,qty,rate,gst_rate)
 values(oid,'00000000-0000-0000-0000-000000000003',2,118,18);
 perform set_config('test.order',oid::text,true);
 select stock into before from products where id='00000000-0000-0000-0000-000000000003';
 perform set_config('test.stock',before::text,true);
end $$;
set local role authenticated;
do $$
declare oid bigint:=current_setting('test.order')::bigint; bid uuid;
begin
 bid:=deliver_order(oid,'upi');
 assert deliver_order(oid,'upi')=bid;
 assert (select status='Delivered' and pickup_bill=bid from orders where id=oid);
 assert (select total=236 and paid=236 from bills where id=bid);
 assert (select stock from products where id='00000000-0000-0000-0000-000000000003')=current_setting('test.stock')::int;
 begin perform set_order_status(oid,'Return requested'); raise exception using errcode='XX000',message='Order return allowed';
 exception when sqlstate 'P0001' then assert sqlerrm='Return items from the bill';end;
end $$;
-- Queued expenses keep their payment mode, and supplier dues add up.
set local role authenticated;
select counter_change('expense-mode','expense',jsonb_build_object('category','Rent','spent_on',current_date,'amount',10,'mode','upi'));
reset role;
do $$ begin assert (select mode='upi' from expenses where amount=10 and category='Rent'); end $$;
insert into suppliers(id,name) values('00000000-0000-0000-0000-0000000000a1','Test supplier');
insert into supplier_ledger(supplier,kind,amount,created_by) values
 ('00000000-0000-0000-0000-0000000000a1','bill',500,'00000000-0000-0000-0000-000000000001');
reset role;
delete from disha_recovery.snapshots;
select disha_recovery.capture_shop();
\i supabase/tests/restore_shop.sql
insert into auth.mfa_factors(id,user_id,status,factor_type) select gen_random_uuid(),id,'verified','totp' from auth.users;
do $$ begin
 assert not is_staff();
 begin perform shop_alerts(); raise exception using errcode='XX000', message='MFA required';
 exception when sqlstate 'P0001' then assert sqlerrm='Access required'; end;
 assert counter_access() ? 'challenge';
end $$;
rollback;
