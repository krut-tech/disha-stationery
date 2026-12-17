-- Applied via migration `phase2_staff_rules`.
-- Staff/owner profiles, RLS for logged-in users, stock adjustment RPC.
alter table products add column if not exists barcode text unique;
alter table products add column if not exists unit text not null default 'pcs';

create table if not exists profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  name text,
  role text not null default 'staff' check (role in ('owner','staff')),
  created_at timestamptz default now());
alter table profiles enable row level security;

create table if not exists stock_moves (
  id uuid primary key default gen_random_uuid(),
  product_id uuid references products(id) on delete cascade,
  delta int not null,
  reason text,
  created_by uuid default auth.uid(),
  created_at timestamptz default now());
alter table stock_moves enable row level security;

create or replace function is_staff() returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid()) $$;
create or replace function is_owner() returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and role = 'owner') $$;

create policy profiles_self on profiles for select to authenticated using (id = auth.uid() or is_owner());
create policy staff_all on products for all to authenticated using (is_staff()) with check (is_staff());
create policy staff_all on categories for all to authenticated using (is_staff()) with check (is_staff());
create policy staff_all on customers for all to authenticated using (is_staff()) with check (is_staff());
create policy staff_read on orders for select to authenticated using (is_staff());
create policy staff_read on order_items for select to authenticated using (is_staff());
create policy staff_read on bills for select to authenticated using (is_staff());
create policy staff_read on bill_items for select to authenticated using (is_staff());
create policy staff_read on ledger for select to authenticated using (is_staff());
create policy staff_read on stock_moves for select to authenticated using (is_staff());
create policy staff_read on settings for select to authenticated using (is_staff());
create policy owner_write on settings for all to authenticated using (is_owner()) with check (is_owner());

grant select, insert, update, delete on products, categories, customers to authenticated;
grant select on orders, order_items, bills, bill_items, ledger, stock_moves, profiles to authenticated;
grant select, insert, update on settings to authenticated;

create or replace function claim_first_owner(p_name text default null) returns text language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Login required'; end if;
  if exists (select 1 from profiles) then raise exception 'Owner already exists'; end if;
  insert into profiles(id, name, role) values (auth.uid(), p_name, 'owner');
  return 'owner';
end $$;
revoke execute on function claim_first_owner(text) from public, anon;
grant execute on function claim_first_owner(text) to authenticated;

create or replace function adjust_stock(p_product uuid, p_delta int, p_reason text) returns int language plpgsql security definer set search_path = public as $$
declare v_new int;
begin
  if not is_staff() then raise exception 'Not allowed'; end if;
  if p_delta = 0 then raise exception 'Change cannot be zero'; end if;
  update products set stock = stock + p_delta where id = p_product and stock + p_delta >= 0 returning stock into v_new;
  if v_new is null then raise exception 'Stock cannot go below zero'; end if;
  insert into stock_moves(product_id, delta, reason) values (p_product, p_delta, p_reason);
  return v_new;
end $$;
revoke execute on function adjust_stock(uuid, int, text) from public, anon;
grant execute on function adjust_stock(uuid, int, text) to authenticated;
