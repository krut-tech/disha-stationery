-- Server-side rules. Applied via migration `disha_rules`. The app and website cannot bypass these.
alter table categories enable row level security;
alter table products enable row level security;
alter table customers enable row level security;
alter table orders enable row level security;
alter table order_items enable row level security;
alter table bills enable row level security;
alter table bill_items enable row level security;
alter table ledger enable row level security;
alter table settings enable row level security;
create policy "public reads visible products" on products for select using (visible_on_web and active);
create policy "public reads visible categories" on categories for select using (visible_on_web);
create policy "settings readable" on settings for select using (key = 'website');
-- Owner/staff policies: add after creating the owner users in Supabase Auth.

create function check_non_gst() returns trigger language plpgsql as $$
begin
  if exists (select 1 from bills b where b.id = new.bill_id and b.is_gst = false) and new.gst_rate > 0 then
    raise exception 'Non-GST bill cannot contain taxed items';
  end if;
  return new;
end $$;
create trigger trg_non_gst before insert on bill_items for each row execute function check_non_gst();

create function create_order(p_address jsonb, p_payment text, p_items jsonb)
returns bigint language plpgsql security definer set search_path = public as $$
declare v_cust uuid; v_total numeric := 0; v_id bigint; r record; v_prod products;
begin
  if not coalesce((select (value->>'on')::boolean from settings where key='website'), true) then raise exception 'Website is closed'; end if;
  if not coalesce((select (value->>'orders_on')::boolean from settings where key='website'), true) then raise exception 'Online ordering is off'; end if;
  if lower(p_address->>'state') <> 'gujarat' then raise exception 'We deliver only in Gujarat'; end if;
  select id into v_cust from customers where phone = auth.jwt()->>'phone';
  if v_cust is null then raise exception 'Login required'; end if;
  insert into orders(customer_id, source, address, payment_mode, total) values (v_cust,'web',p_address,p_payment,0) returning id into v_id;
  for r in select * from jsonb_to_recordset(p_items) as x(product_id uuid, qty int) loop
    select * into v_prod from products where id = r.product_id for update;
    if v_prod.stock < r.qty then raise exception 'Not enough stock for %', v_prod.name; end if;
    update products set stock = stock - r.qty where id = v_prod.id;
    insert into order_items(order_id, product_id, qty, rate, gst_rate) values (v_id, v_prod.id, r.qty, v_prod.retail_price, v_prod.gst_rate);
    v_total := v_total + v_prod.retail_price * r.qty;
  end loop;
  update orders set total = v_total where id = v_id;
  return v_id;
end $$;
revoke execute on function create_order(jsonb, text, jsonb) from public, anon;
grant execute on function create_order(jsonb, text, jsonb) to authenticated;
