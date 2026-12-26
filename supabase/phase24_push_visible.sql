-- Visible push notifications that arrive with the app closed, without a login
-- session on the phone. Text stays generic: no names or amounts leave the shop.
set local lock_timeout = '3s';
alter table disha_push.devices
  add column lang text,
  add column muted text[] not null default '{}',
  add column since timestamptz not null default now(),
  add column seen jsonb not null default '{}';

create function public.register_shop_push_v2(p_token text,p_lang text,p_muted text[]) returns void
language plpgsql security definer set search_path=pg_catalog,pg_temp as $$
declare sid uuid := (auth.jwt()->>'session_id')::uuid;
begin
  if p_lang is null or p_lang not in ('en','hi','gu') or coalesce(cardinality(p_muted),0)>20 then
    raise exception 'Invalid device';
  end if;
  perform public.register_shop_push(p_token);
  update disha_push.devices set lang=p_lang,muted=coalesce(p_muted,'{}') where session_id=sid;
end $$;
revoke all on function public.register_shop_push_v2(text,text,text[]) from public,anon,authenticated;
grant execute on function public.register_shop_push_v2(text,text,text[]) to authenticated;

-- One row per notification to send. kind is null for older app versions,
-- which only understand a silent wake-up.
create function public.claim_shop_push_v2(p_ticket uuid)
returns table(device text,uid uuid,lang text,kind text,total int)
language plpgsql security definer set search_path=pg_catalog,pg_temp as $$
declare
  d record; k text; from_at timestamptz; latest timestamptz; n int; marks jsonb;
begin
  delete from disha_push.tickets t where t.ticket=p_ticket and t.issued_at>clock_timestamp()-interval '2 minutes';
  if not found then raise exception 'Invalid ticket'; end if;
  for d in
    select v.session_id,v.token,v.lang,v.muted,v.since,v.seen,p.id as user_id,p.role,p.features
    from disha_push.devices v
    join auth.sessions s on s.id=v.session_id
    join public.profiles p on p.id=s.user_id
    where (s.not_after is null or s.not_after>now())
      and v.registered_at>now()-interval '60 days'
      and not exists(select from public.blocked_shop_sessions b where b.session_id=s.id)
      and (s.aal::text='aal2' or not exists(
        select from auth.mfa_factors f where f.user_id=p.id and f.status::text='verified'))
    for update of v
  loop
    if d.lang is null then
      device:=d.token; uid:=d.user_id; lang:=null; kind:=null; total:=0; return next;
      continue;
    end if;
    marks:=d.seen;
    foreach k in array array['orders','sale','payment','stock','low','approval'] loop
      continue when k=any(d.muted);
      continue when d.role<>'owner' and (k='approval' or not coalesce(
        case k when 'orders' then 'orders' when 'sale' then 'billing' when 'payment' then 'credit'
          else 'stock' end = any(d.features),false));
      from_at:=greatest(coalesce((d.seen->>k)::timestamptz,d.since),now()-interval '24 hours');
      if k='orders' then
        select count(*),max(o.created_at) into n,latest from public.orders o where o.created_at>from_at;
      elsif k='sale' then
        select count(*),max(b.created_at) into n,latest from public.bills b where b.created_at>from_at and b.paid>0;
      elsif k='payment' then
        select count(*),max(l.created_at) into n,latest from public.ledger l
          where l.kind='payment' and l.bill_id is null and l.created_at>from_at;
      elsif k='stock' then
        select count(distinct m.product_id),max(m.created_at) into n,latest from public.stock_moves m
          where m.delta>0 and m.created_at>from_at;
      elsif k='low' then
        select count(distinct m.product_id),max(m.created_at) into n,latest
          from public.stock_moves m join public.products pr on pr.id=m.product_id
          where m.delta<0 and m.created_at>from_at and pr.active and pr.stock<=coalesce(pr.min_stock,0);
      else
        select count(*),max(r.created_at) into n,latest from public.product_reviews r
          where r.accepted is null and r.created_at>from_at;
      end if;
      if n>0 then
        marks:=marks||jsonb_build_object(k,latest);
        device:=d.token; uid:=d.user_id; lang:=d.lang; kind:=k; total:=n; return next;
      end if;
    end loop;
    if marks is distinct from d.seen then
      update disha_push.devices set seen=marks where session_id=d.session_id;
    end if;
  end loop;
end $$;
revoke all on function public.claim_shop_push_v2(uuid) from public,anon,authenticated;
grant execute on function public.claim_shop_push_v2(uuid) to service_role;
notify pgrst, 'reload schema';
