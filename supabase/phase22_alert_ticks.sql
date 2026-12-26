-- Supabase broadcast partitions may be absent. Publish only an opaque
-- wake-up signal. No customer, product or transaction data goes on the feed.
set local lock_timeout = '2s';
create table public.disha_alert_ticks(
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default clock_timestamp()
);
create index disha_alert_ticks_expiry on public.disha_alert_ticks(created_at);
alter table public.disha_alert_ticks enable row level security;
revoke all on public.disha_alert_ticks from anon,authenticated,public;
grant select on public.disha_alert_ticks to authenticated;
create policy staff_read_alert_ticks on public.disha_alert_ticks
  for select to authenticated using ((select public.is_staff()));
alter publication supabase_realtime add table public.disha_alert_ticks;

create or replace function public.disha_alert_signal()
returns trigger language plpgsql security definer
set search_path=pg_catalog,pg_temp as $$
begin
  if current_setting('disha.signal_sent',true) is distinct from 'yes' then
    insert into public.disha_alert_ticks default values;
    perform set_config('disha.signal_sent','yes',true);
    delete from public.disha_alert_ticks where id in
      (select id from public.disha_alert_ticks
       where created_at < statement_timestamp() - interval '1 hour'
       order by created_at limit 100 for update skip locked);
  end if;
  return null;
exception when others then
  raise warning 'Disha alert signal unavailable (%)',sqlstate;
  return null;
end $$;
drop policy if exists disha_receive_alert_signal on realtime.messages;
notify pgrst, 'reload schema';
