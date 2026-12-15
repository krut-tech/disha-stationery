-- Disha Stationery: base tables. Applied to Supabase project via migration `disha_schema`.
create table categories (id uuid primary key default gen_random_uuid(), name text unique not null, visible_on_web boolean default true);
create table products (
  id uuid primary key default gen_random_uuid(),
  name text not null, category_id uuid references categories(id), brand text,
  hsn text, gst_rate numeric(5,2) not null default 0,
  purchase_price numeric(10,2) default 0, mrp numeric(10,2),
  retail_price numeric(10,2) not null, wholesale_price numeric(10,2),
  stock int not null default 0 check (stock >= 0), min_stock int default 0,
  image_url text, visible_on_web boolean default true, active boolean default true,
  created_at timestamptz default now());
create table customers (
  id uuid primary key default gen_random_uuid(), name text not null, phone text unique,
  gstin text, is_wholesale boolean default false, wholesale_status text default 'none',
  credit_limit numeric(10,2) default 0, balance numeric(10,2) default 0);
create table orders (
  id bigint generated always as identity primary key, customer_id uuid references customers(id),
  source text check (source in ('web','counter')), status text default 'New',
  address jsonb, payment_mode text, coupon text, total numeric(10,2) not null, created_at timestamptz default now());
create table order_items (
  id uuid primary key default gen_random_uuid(), order_id bigint references orders(id),
  product_id uuid references products(id), qty int not null check (qty > 0),
  rate numeric(10,2) not null, gst_rate numeric(5,2) not null default 0);
create table bills (
  id uuid primary key default gen_random_uuid(), bill_no text unique not null,
  customer_id uuid references customers(id), is_gst boolean not null,
  total numeric(10,2) not null, paid numeric(10,2) not null default 0,
  payment_mode text, created_at timestamptz default now());
create table ledger (
  id uuid primary key default gen_random_uuid(), customer_id uuid references customers(id),
  kind text check (kind in ('bill','payment')), amount numeric(10,2) not null,
  mode text, reference text, bill_id uuid references bills(id), created_at timestamptz default now());
create table settings (key text primary key, value jsonb not null);
create table bill_items (id uuid primary key default gen_random_uuid(), bill_id uuid references bills(id),
  product_id uuid references products(id), qty int not null check (qty > 0), rate numeric(10,2) not null, gst_rate numeric(5,2) not null);
insert into settings(key, value) values ('website', '{"on": true, "orders_on": true, "message": ""}');
