-- One confirmed receipt = one transaction, including new catalog records.
create table public.purchase_receipts (
 id uuid primary key default gen_random_uuid(),
 supplier uuid not null references public.suppliers,
 invoice text not null check(length(invoice) between 1 and 80),
 invoice_date date not null,
 actor uuid not null default auth.uid(),
 created_at timestamptz not null default now(),
 items jsonb not null
);
create unique index receipt_invoice_once on public.purchase_receipts
 (supplier,lower(regexp_replace(invoice,'[[:space:]]+','','g')));
alter table public.purchase_receipts enable row level security;
revoke all on public.purchase_receipts from public,anon,authenticated;
grant select on public.purchase_receipts to authenticated;
create policy receipt_stock_read on public.purchase_receipts for select to authenticated
 using ((select public.allowed('stock')));

create function public.receive_invoice(p_supplier text,p_invoice text,p_day date,p_items jsonb,p_confirm boolean)
returns uuid language plpgsql security definer set search_path=pg_catalog,pg_temp as $$
declare
 vendor uuid; receipt uuid; row_data jsonb; prod public.products; category uuid;
 units integer; cost numeric; packs int; multiple int; label text; cat text;
 idx int:=0; pack text; seen uuid[]:='{}'; selling numeric; tax numeric;
begin
 if not coalesce(public.allowed('stock'),false) or p_confirm is not true then
   raise exception 'Stock permission and confirmation required';
 end if;
 p_supplier:=regexp_replace(trim(p_supplier),'[[:space:]]+',' ','g');
 p_invoice:=trim(p_invoice);
 if coalesce(length(p_supplier),0) not between 1 and 120 or coalesce(length(p_invoice),0) not between 1 and 80
   or p_day is null or jsonb_typeof(p_items) is distinct from 'array'
   or jsonb_array_length(p_items) not between 1 and 150 then raise exception 'Check receipt details'; end if;
 -- Serialize catalog matching across scans, even when devices use different invoice numbers.
 perform pg_advisory_xact_lock(hashtextextended('disha.receive_invoice',0));
 begin
   select id into strict vendor from public.suppliers where active and
     lower(regexp_replace(trim(name),'[[:space:]]+',' ','g'))=lower(p_supplier);
 exception when no_data_found then
   insert into public.suppliers(name) values(p_supplier) returning id into vendor;
 when too_many_rows then raise exception 'More than one supplier has this name';
 end;
 insert into public.purchase_receipts(supplier,invoice,invoice_date,items)
 values(vendor,p_invoice,p_day,p_items) on conflict do nothing returning id into receipt;
 if receipt is null then raise exception 'Invoice already recorded'; end if;
 for row_data in select value from jsonb_array_elements(p_items) loop
  idx:=idx+1;
  label:=trim(row_data->>'name'); cat:=trim(row_data->>'category');
  pack:=row_data->>'pack'; packs:=(row_data->>'quantity')::int;
  multiple:=(row_data->>'factor')::int; cost:=(row_data->>'price')::numeric;
  if coalesce(length(label),0) not between 1 and 160 or coalesce(packs,0) not between 1 and 1000000
    or coalesce(multiple,0) not between 1 and 1000000 or coalesce(cost,0) not between 0.01 and 99999999.99
    or cost<>round(cost,2) or round(cost/multiple,2)<=0 or packs::bigint*multiple>2147483647
    then raise exception 'Check quantity and rate on line %',idx; end if;
  units:=packs*multiple;
  if row_data->>'id' is null then
    selling:=(row_data->>'retail')::numeric;
    tax:=(row_data->>'tax')::numeric;
    if coalesce(length(cat),0) not between 1 and 100 or coalesce(selling,0) not between 0.01 and 99999999.99
      or coalesce(tax,-1) not between 0 and 100 or coalesce(pack,'') not in ('Piece','Dozen','Box','Packet')
      or (pack='Piece' and multiple<>1) or (pack='Dozen' and multiple<>12)
      then raise exception 'Check new product on line %',idx; end if;
    if exists(select from public.products where lower(regexp_replace(name,'[[:space:]]+','','g'))=
      lower(regexp_replace(label,'[[:space:]]+','','g'))) then raise exception 'Product exists. Select it from stock.'; end if;
    select id into category from public.categories
      where lower(regexp_replace(trim(name),'[[:space:]]+',' ','g'))=lower(regexp_replace(cat,'[[:space:]]+',' ','g')) order by id limit 1;
    if category is null then
      insert into public.categories(name,visible_on_web) values(cat,false) returning id into category;
    end if;
    insert into public.products(name,category_id,unit,stock,visible_on_web,retail_price,gst_rate,hsn,brand,packet_size,box_size)
    values(label,category,'pcs',0,false,selling,tax,nullif(trim(row_data->>'hsn'),''),nullif(trim(row_data->>'brand'),''),
      case when pack='Packet' then multiple end,case when pack='Box' then multiple end) returning * into prod;
  else
    select * into strict prod from public.products where id=(row_data->>'id')::uuid and active for update;
    if prod.name is distinct from label or prod.stock is distinct from (row_data->>'stock')::int
      or coalesce(prod.purchase_price,0) is distinct from (row_data->>'oldCost')::numeric
      or prod.unit is distinct from (row_data->>'unit') or multiple is distinct from
        (case when lower(trim(prod.unit)) in ('pcs','pc','piece','pieces','nos') then
           case pack when 'Piece' then 1 when 'Dozen' then 12 when 'Packet' then prod.packet_size when 'Box' then prod.box_size end
         when pack=prod.unit then 1 end)
      then raise exception 'Stock, cost or pack size changed. Review again.'; end if;
  end if;
  if prod.id=any(seen) then raise exception 'Combine duplicate product lines before confirming'; end if;
  seen:=array_append(seen,prod.id);
  perform public.shop_entry(receipt::text||':'||idx,'Purchase',jsonb_build_object(
    'supplier',vendor,'product',prod.id,'qty',units,'rate',round(cost/multiple,2),
    'note',p_invoice||' · '||p_day||' · '||packs||' '||pack||' × '||cost));
 end loop;
 return receipt;
end $$;
revoke all on function public.receive_invoice(text,text,date,jsonb,boolean) from public,anon,authenticated;
grant execute on function public.receive_invoice(text,text,date,jsonb,boolean) to authenticated;
