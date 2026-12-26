set local lock_timeout = '2s';
-- Signal only. Actual values are still fetched via the staff-checked shop_alerts RPC.
create or replace function public.disha_alert_signal()
returns trigger language plpgsql security definer
set search_path=pg_catalog,pg_temp as $$
begin
  if current_setting('disha.signal_sent',true) is distinct from 'yes' then
    perform realtime.send('{}'::jsonb,'changed','disha-alerts-v1',true);
    perform set_config('disha.signal_sent','yes',true);
  end if;
  return null;
exception when others then
  -- A Realtime outage must never prevent a sale. Clients also reconcile on resume.
  return null;
end $$;
revoke all on function public.disha_alert_signal() from public,anon,authenticated;

create policy disha_receive_alert_signal on realtime.messages
  for select to authenticated
  using (extension='broadcast' and topic='disha-alerts-v1' and (select public.is_staff()));

do $$
declare t text;
begin
  foreach t in array array['bills','orders','stock_moves','ledger','product_reviews','products','customers']
  loop
    execute format('create trigger disha_alert_signal after insert or update or delete on public.%I
      for each statement execute function public.disha_alert_signal()',t);
  end loop;
end $$;
