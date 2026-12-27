-- Apply once after phase25. Supplier dues, and Cash/UPI on expenses.

alter table public.expenses add column if not exists mode text check(mode in ('cash','upi'));
grant insert(mode),update(mode) on public.expenses to authenticated;

-- Supplier bills and the money paid against them, exactly as typed by the shop.
create table public.supplier_ledger(
 id uuid primary key default gen_random_uuid(),
 supplier uuid not null references public.suppliers,
 kind text not null check(kind in ('bill','payment')),
 amount numeric(12,2) not null check(amount>0 and amount<'Infinity'::numeric),
 mode text check(mode in ('cash','upi','bank')),
 note text check(length(note)<=200),
 entry_on date not null default (now() at time zone 'Asia/Kolkata')::date,
 created_by uuid not null default auth.uid(), created_at timestamptz not null default now());
create index supplier_ledger_lookup on public.supplier_ledger(supplier,entry_on);
alter table public.supplier_ledger enable row level security;
revoke all on public.supplier_ledger from public,anon,authenticated;
grant select,delete,insert(supplier,kind,amount,mode,note,entry_on) on public.supplier_ledger to authenticated;
create policy supplier_ledger_view on public.supplier_ledger for select to authenticated using((select public.allowed('stock')));
create policy supplier_ledger_add on public.supplier_ledger for insert to authenticated
 with check((select public.allowed('stock')) and created_by=auth.uid());
create policy supplier_ledger_remove on public.supplier_ledger for delete to authenticated using((select public.is_owner()));

-- Add the new column to queued expenses, and the new table to daily backups.
do $$
declare def text; changed text;
begin
 def:=pg_get_functiondef('public.counter_change(text,text,jsonb)'::regprocedure);
 changed:=replace(def,'insert into expenses(category,spent_on,amount,note) values','insert into expenses(category,spent_on,amount,note,mode) values');
 changed:=replace(changed,'p_body->>''note'') returning id::text into result_id','p_body->>''note'',p_body->>''mode'') returning id::text into result_id');
 if position('p_body->>''mode'') returning id::text' in changed)=0 or position('note,mode) values' in changed)=0
 then raise exception 'counter_change has changed; update this step';end if;
 execute changed;
 def:=pg_get_functiondef('disha_recovery.capture_shop()'::regprocedure);
 changed:=replace(def,'''stock_moves'',(select','''supplier_ledger'',(select jsonb_agg(p) from public.supplier_ledger p),
 ''stock_moves'',(select');
 if changed=def then raise exception 'capture_shop has changed; update this step';end if;
 execute changed;
end $$;

notify pgrst,'reload schema';
