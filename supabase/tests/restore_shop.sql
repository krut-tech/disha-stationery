-- Run in a fresh session. Restored copies disappear at transaction end.
do $$
declare snap jsonb; t text; rows_json jsonb; n bigint;
begin
 select payload into strict snap from disha_recovery.snapshots order by day desc limit 1;
 foreach t in array array['products','categories','customers','suppliers','supplier_ledger','shop_entries','bills','bill_items','ledger','expenses','orders','order_items','stock_moves','purchase_receipts','product_reviews','cash_counts'] loop
  rows_json:=snap->(case when t='shop_entries' then 'entries' else t end);
  if rows_json is null then raise exception 'Missing %',t; end if;
  rows_json:=coalesce(nullif(rows_json,'null'::jsonb),'[]'::jsonb);
  execute format('create temporary table restore_%I on commit drop as select * from jsonb_populate_recordset(null::public.%I,$1)',t,t) using rows_json;
  get diagnostics n=row_count;
  if n<>jsonb_array_length(rows_json) then raise exception 'Row mismatch %',t; end if;
 end loop;
 if not (snap ? 'shop') or exists(select from restore_bill_items i left join restore_bills b on b.id=i.bill_id where b.id is null)
 or exists(select from restore_purchase_receipts r left join restore_suppliers s on s.id=r.supplier where s.id is null)
 or exists(select from restore_bills group by id having count(*)>1)
 or exists(select from restore_order_items i left join restore_orders o on o.id=i.order_id where o.id is null)
 then raise exception 'Snapshot integrity failure'; end if;
end $$;
