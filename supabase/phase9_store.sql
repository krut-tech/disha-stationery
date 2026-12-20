alter table public.products
 add column packet_size integer check(packet_size between 1 and 1000000),
 add column box_size integer check(box_size between 1 and 1000000);
grant update(packet_size,box_size) on public.products to authenticated;

create unique index customer_phone_once on public.customers
 ((regexp_replace(regexp_replace(phone,'[^0-9]','','g'),'^(91|0)([0-9]{10})$','\2')))
 where phone ~ '[0-9]';
create unique index customer_without_phone_once on public.customers
 (lower(regexp_replace(trim(name),'[[:space:]]+',' ','g')))
 where coalesce(phone,'') !~ '[0-9]';
create unique index product_barcode_once on public.products(lower(trim(barcode))) where trim(barcode)<>'';
create unique index product_identity_once on public.products
 (lower(regexp_replace(trim(name),'[[:space:]]+',' ','g')),lower(trim(coalesce(brand,''))),lower(trim(unit)))
 where coalesce(trim(barcode),'')='';

create table public.product_reviews(
 id uuid primary key default gen_random_uuid(), product uuid not null references public.products,
 actor uuid not null, label text not null, before_values jsonb not null, proposed jsonb not null,
 created_at timestamptz default now(), accepted boolean, reviewer uuid, decided_at timestamptz
);
alter table public.product_reviews enable row level security;
revoke all on public.product_reviews from public,anon,authenticated;
grant select on public.product_reviews to authenticated;
create policy review_visibility on public.product_reviews for select to authenticated
 using(public.is_owner() or (actor=auth.uid() and public.allowed('stock')));

create function public.guard_product_edit() returns trigger language plpgsql security definer
 set search_path=pg_catalog,public,pg_temp as $$
declare fields text[]:=array['name','brand','unit','barcode','category_id','image_url','hsn','gst_rate','purchase_price',
 'mrp','retail_price','wholesale_price','min_stock','visible_on_web','active','packet_size','box_size'];
 old_data jsonb; changes jsonb;
begin
 if auth.uid() is null or public.is_owner() then return new; end if;
 select jsonb_object_agg(k,to_jsonb(old)->k),jsonb_object_agg(k,to_jsonb(new)->k)
 into old_data,changes from unnest(fields) k where to_jsonb(old)->k is distinct from to_jsonb(new)->k;
 if changes ?| array['retail_price','wholesale_price','gst_rate','active','unit','packet_size','box_size','mrp'] then
  if not coalesce(public.allowed('stock'),false) then raise exception 'Stock permission required'; end if;
  insert into public.product_reviews(product,actor,label,before_values,proposed)
   values(old.id,auth.uid(),old.name,old_data,changes);
  return null;
 end if;
 return new;
end $$;
revoke all on function public.guard_product_edit() from public,anon,authenticated;
create trigger check_product_terms before update of retail_price,wholesale_price,gst_rate,active,unit,packet_size,box_size,mrp
 on public.products for each row execute function public.guard_product_edit();

create function public.decide_product(p_id uuid,p_accept boolean) returns void language plpgsql security definer
 set search_path=pg_catalog,public,pg_temp as $$
declare r public.product_reviews; p public.products;
begin
 if not coalesce(public.is_owner(),false) or p_accept is null then raise exception 'Owner required'; end if;
 select * into strict r from public.product_reviews where id=p_id and accepted is null for update;
 if p_accept then
  select * into strict p from public.products where id=r.product for update;
  if not(to_jsonb(p) @> r.before_values) then raise exception 'Product changed. Reject and request a fresh edit.'; end if;
  p:=jsonb_populate_record(p,r.proposed);
  update public.products set name=p.name,brand=p.brand,unit=p.unit,barcode=p.barcode,category_id=p.category_id,
   image_url=p.image_url,hsn=p.hsn,gst_rate=p.gst_rate,purchase_price=p.purchase_price,mrp=p.mrp,
   retail_price=p.retail_price,wholesale_price=p.wholesale_price,min_stock=p.min_stock,visible_on_web=p.visible_on_web,
   active=p.active,packet_size=p.packet_size,box_size=p.box_size where id=r.product;
 end if;
 update public.product_reviews set accepted=p_accept,reviewer=auth.uid(),decided_at=now() where id=r.id;
end $$;
revoke all on function public.decide_product(uuid,boolean) from public,anon;
grant execute on function public.decide_product(uuid,boolean) to authenticated;
