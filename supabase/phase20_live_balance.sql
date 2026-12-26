-- A payment link is a short-lived bearer capability. Store only the digest.
create table public.bill_links(
 digest bytea primary key, bill uuid not null references public.bills(id) on delete cascade,
 payee text not null, expires timestamptz not null);
alter table public.bill_links enable row level security;
revoke all on public.bill_links from public,anon,authenticated;
create index bill_link_expiry on public.bill_links(expires);
create index bill_link_bill on public.bill_links(bill);

create function public.issue_bill_link(p_bill uuid,p_due numeric,p_payee text) returns text
language plpgsql security definer set search_path=pg_catalog,pg_temp as $$
declare token text:=replace(gen_random_uuid()::text||gen_random_uuid()::text,'-','');
begin
 if public.allowed('billing') is not true then raise exception 'Billing permission required';end if;
 if p_due is null or p_due<=0 or not exists(select from public.bill_status s where s.id=p_bill
    and s.cancel_reason is null and s.total-s.received=p_due)
 then raise exception 'Balance changed. Reopen this bill.';end if;
 if length(p_payee)>100 or p_payee!~'^[a-zA-Z0-9][a-zA-Z0-9._-]*@[a-zA-Z][a-zA-Z0-9.-]*$'
    or not exists(select from public.settings where key='shop' and (value->>'upiId')=p_payee)
 then raise exception 'Check UPI ID';end if;
 delete from public.bill_links where expires<=now();
 insert into public.bill_links values(sha256(convert_to(token,'UTF8')),p_bill,p_payee,now()+interval '7 days');
 return token;
end $$;

-- No name, phone, bill ID, purchased products or account history is returned.
create function public.read_bill_link(p_token text) returns jsonb
language sql stable security definer set search_path=pg_catalog,pg_temp as $$
 select case when s.cancel_reason is not null or s.total<=s.received then jsonb_build_object('status','closed')
 else jsonb_build_object('status','open','amount',(s.total-s.received)::numeric(12,2),'payee',l.payee,
 'shop',left(coalesce(nullif(cfg.value->>'name',''),'Disha Stationery'),64),'no',s.bill_no) end
 from public.bill_links l join public.bill_status s on s.id=l.bill
 join public.settings cfg on cfg.key='shop' and cfg.value->>'upiId'=l.payee
 where p_token~'^[0-9a-f]{64}$' and l.digest=sha256(convert_to(p_token,'UTF8')) and l.expires>now()
$$;
revoke all on function public.issue_bill_link(uuid,numeric,text),public.read_bill_link(text) from public,anon,authenticated;
grant execute on function public.issue_bill_link(uuid,numeric,text) to authenticated;
grant execute on function public.read_bill_link(text) to anon;
notify pgrst,'reload schema';
