-- A different price or GST needs its own invoice. Both legs commit together.
alter table public.shop_entries add column replacement_bill uuid unique references public.bills(id);
create function public.exchange_sale(p_request text,p_body jsonb)
returns uuid language plpgsql security definer set search_path=pg_catalog,public,pg_temp as $$
declare
  original public.bill_items%rowtype; sale public.bills%rowtype; next_product public.products%rowtype;
  n int:=(p_body->>'qty')::int; entry_id uuid; new_bill uuid; due numeric;
begin
  if public.is_owner() is not true or nullif(trim(p_request),'') is null or coalesce(n,0)<1
    then raise exception 'Check owner and quantity';end if;
  perform pg_advisory_xact_lock(hashtextextended(auth.uid()::text||p_request,0));
  select replacement_bill into new_bill from shop_entries where token=p_request and actor=auth.uid();
  if found then
    if new_bill is null then raise exception 'Request already used';end if;
    return new_bill;
  end if;
  select * into strict original from bill_items where id=(p_body->>'line')::uuid for update;
  select * into strict sale from bills where id=original.bill_id for update;
  perform 1 from customers where id=sale.customer_id for update;
  select total-received into strict due from bill_status where id=sale.id;
  if due<>0 or sale.cancel_reason is not null then raise exception 'Return against credit first. Bill the replacement separately.'; end if;
  select * into strict next_product from products where id=(p_body->>'replacement')::uuid and active for update;
  if next_product.id=original.product_id or next_product.retail_price is distinct from (p_body->>'new_rate')::numeric
    or next_product.gst_rate is distinct from (p_body->>'new_gst')::numeric
    then raise exception 'Review replacement price and GST'; end if;
  entry_id:=shop_entry(p_request,'Return',p_body);
  new_bill:=checkout_v2(sale.customer_id,sale.is_gst or next_product.gst_rate>0,
    jsonb_build_array(jsonb_build_object('product_id',next_product.id,'qty',n,'rate',next_product.retail_price)),
    n*next_product.retail_price,'cash','retail',sale.walk_in_name,gen_random_uuid()::text,0,0);
  update shop_entries set replacement_bill=new_bill,replacement=next_product.id where id=entry_id;
  return new_bill;
end $$;
revoke all on function public.exchange_sale(text,jsonb) from public,anon;
grant execute on function public.exchange_sale(text,jsonb) to authenticated;
notify pgrst,'reload schema';
