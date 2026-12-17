-- Phase 2 (billing + udhar). Applied via migration `phase3_billing`.
-- Bills and ledger are written ONLY through these functions, never by direct inserts.
-- Rates are GST-inclusive (shop price). Credit limit 0 = no limit.
create sequence if not exists bill_seq_gst;
create sequence if not exists bill_seq_non;
alter table bills add column if not exists created_by uuid default auth.uid();
alter table ledger add column if not exists created_by uuid default auth.uid();

create or replace function create_bill(p_customer uuid, p_is_gst boolean, p_items jsonb, p_paid numeric, p_mode text)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  v_id uuid; v_no text; v_total numeric := 0; v_due numeric; v_rate numeric; v_mode text;
  r record; v_prod products%rowtype; v_cust customers%rowtype;
begin
  if not is_staff() then raise exception 'Not allowed'; end if;
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Bill is empty';
  end if;
  if coalesce(p_paid, 0) < 0 then raise exception 'Paid amount cannot be negative'; end if;
  v_mode := lower(coalesce(nullif(p_mode, ''), 'cash'));
  if v_mode not in ('cash', 'upi', 'card', 'bank') then raise exception 'Unknown payment mode'; end if;

  if p_customer is not null then
    select * into v_cust from customers where id = p_customer for update;
    if not found then raise exception 'Customer not found'; end if;
  end if;

  if p_is_gst then v_no := 'INV-' || lpad(nextval('bill_seq_gst')::text, 5, '0');
  else v_no := 'CS-' || lpad(nextval('bill_seq_non')::text, 5, '0'); end if;

  insert into bills(bill_no, customer_id, is_gst, total, paid, payment_mode)
  values (v_no, p_customer, p_is_gst, 0, 0, v_mode) returning id into v_id;

  for r in select * from jsonb_to_recordset(p_items) as x(product_id uuid, qty int, rate numeric) order by x.product_id loop
    if r.qty is null or r.qty <= 0 then raise exception 'Quantity must be more than zero'; end if;
    select * into v_prod from products where id = r.product_id for update;
    if not found then raise exception 'Product not found'; end if;
    if not v_prod.active then raise exception '% is inactive', v_prod.name; end if;
    if not p_is_gst and v_prod.gst_rate > 0 then
      raise exception 'Non-GST bill cannot contain taxed item: %', v_prod.name;
    end if;
    if v_prod.stock < r.qty then raise exception 'Not enough stock for % (have %)', v_prod.name, v_prod.stock; end if;
    v_rate := coalesce(r.rate, v_prod.retail_price);
    if v_rate < 0 then raise exception 'Rate cannot be negative'; end if;
    update products set stock = stock - r.qty where id = v_prod.id;
    insert into stock_moves(product_id, delta, reason) values (v_prod.id, -r.qty, 'Bill ' || v_no);
    insert into bill_items(bill_id, product_id, qty, rate, gst_rate) values (v_id, v_prod.id, r.qty, v_rate, v_prod.gst_rate);
    v_total := v_total + round(v_rate * r.qty, 2);
  end loop;

  v_total := round(v_total, 2);
  p_paid := round(coalesce(p_paid, 0), 2);
  if p_paid > v_total then raise exception 'Paid amount is more than bill total'; end if;
  v_due := v_total - p_paid;
  if v_due > 0 then
    if p_customer is null then raise exception 'Select a customer for udhar'; end if;
    if v_cust.credit_limit > 0 and v_cust.balance + v_due > v_cust.credit_limit then
      raise exception 'Credit limit crossed (limit %, would be %)', v_cust.credit_limit, v_cust.balance + v_due;
    end if;
  end if;

  update bills set total = v_total, paid = p_paid where id = v_id;
  if p_customer is not null then
    insert into ledger(customer_id, kind, amount, mode, bill_id) values (p_customer, 'bill', v_total, v_mode, v_id);
    if p_paid > 0 then
      insert into ledger(customer_id, kind, amount, mode, bill_id, reference) values (p_customer, 'payment', p_paid, v_mode, v_id, v_no);
    end if;
    update customers set balance = balance + v_due where id = p_customer;
  end if;
  return v_id;
end $$;
revoke execute on function create_bill(uuid, boolean, jsonb, numeric, text) from public, anon;
grant execute on function create_bill(uuid, boolean, jsonb, numeric, text) to authenticated;

create or replace function receive_payment(p_customer uuid, p_amount numeric, p_mode text, p_ref text default null)
returns numeric language plpgsql security definer set search_path = public as $$
declare v_bal numeric; v_mode text;
begin
  if not is_staff() then raise exception 'Not allowed'; end if;
  if p_amount is null or p_amount <= 0 then raise exception 'Amount must be more than zero'; end if;
  v_mode := lower(coalesce(nullif(p_mode, ''), 'cash'));
  if v_mode not in ('cash', 'upi', 'card', 'bank') then raise exception 'Unknown payment mode'; end if;
  select balance into v_bal from customers where id = p_customer for update;
  if not found then raise exception 'Customer not found'; end if;
  p_amount := round(p_amount, 2);
  if p_amount > v_bal then raise exception 'Amount is more than udhar baaki (%)', v_bal; end if;
  insert into ledger(customer_id, kind, amount, mode, reference) values (p_customer, 'payment', p_amount, v_mode, nullif(p_ref, ''));
  update customers set balance = balance - p_amount where id = p_customer returning balance into v_bal;
  return v_bal;
end $$;
revoke execute on function receive_payment(uuid, numeric, text, text) from public, anon;
grant execute on function receive_payment(uuid, numeric, text, text) to authenticated;
