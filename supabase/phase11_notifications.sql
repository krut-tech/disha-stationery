-- Aggregates only. No customer details, session identifiers or backup contents.
create or replace function public.shop_alerts(p_since timestamptz default null)
returns jsonb language plpgsql stable security definer
set search_path=pg_catalog,pg_temp as $$
declare
 stamp timestamptz:=statement_timestamp();
 local_now timestamp:=stamp at time zone 'Asia/Kolkata';
 today date:=local_now::date;
 start_at timestamptz:=today::timestamp at time zone 'Asia/Kolkata';
 cutoff timestamptz:=least(stamp,greatest(coalesce(p_since,stamp),stamp-interval '24 hours'));
 result jsonb;
 saved date;
begin
 if not public.is_staff() then raise exception 'Access required'; end if;
 result:=jsonb_build_object('asOf',stamp,'day',today,
   'login',(select count(*) from auth.sessions s where s.user_id=auth.uid()
    and s.id<>(auth.jwt()->>'session_id')::uuid and s.created_at>cutoff and s.created_at<=stamp
    and not exists(select from public.blocked_shop_sessions b where b.session_id=s.id)));
 if public.allowed('stock') then
   result:=result||jsonb_build_object(
     'low',(select count(*) from public.products where active and stock<=coalesce(min_stock,0)),
     'stock',(select count(distinct product_id) from public.stock_moves
       where delta>0 and created_at>cutoff and created_at<=stamp));
 end if;
 if public.allowed('orders') then
   select result||jsonb_build_object('orders',count(*),'orderTotal',coalesce(sum(total),0))
     into result from public.orders where created_at>cutoff and created_at<=stamp;
 end if;
 if public.allowed('billing') then
   result:=result||jsonb_build_object('sale',(select coalesce(sum(paid),0) from public.bills
     where created_at>cutoff and created_at<=stamp));
 end if;
 if public.allowed('credit') then
   result:=result||jsonb_build_object(
     'due',(select count(*) from public.customers where balance>0 and due_date<=today),
     'payment',(select coalesce(sum(amount),0) from public.ledger
       where kind='payment' and bill_id is null and created_at>cutoff and created_at<=stamp));
 end if;
 if public.is_owner() then
   select max(day) into saved from disha_recovery.snapshots;
   result:=result||jsonb_build_object(
     'backup',saved,'late',saved is null or saved<today-1 or (local_now::time>=time '02:00' and saved<today),
     'approval',(select count(*) from public.product_reviews where accepted is null),
     'reviewAt',(select max(created_at) from public.product_reviews where accepted is null));
 end if;
 if public.allowed('reports') and local_now::time>=time '08:00' then
   result:=result||jsonb_build_object('summary',(select coalesce(sum(total),0) from public.bills
     where created_at>=start_at-interval '24 hours' and created_at<start_at));
 end if;
 return result;
end $$;
revoke all on function public.shop_alerts(timestamptz) from public,anon,authenticated;
grant execute on function public.shop_alerts(timestamptz) to authenticated;
