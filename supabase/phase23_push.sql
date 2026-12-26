-- FCM is a wake-up hint only. No financial data leaves via the push service.
set local lock_timeout = '3s';
create extension if not exists pg_net with schema extensions;
create schema disha_push;
revoke all on schema disha_push from public,anon,authenticated;
create table disha_push.devices (
  session_id uuid primary key references auth.sessions(id) on delete cascade,
  token text not null unique,
  registered_at timestamptz not null default now()
);
create table disha_push.tickets (
  ticket uuid primary key default gen_random_uuid(),
  issued_at timestamptz not null default clock_timestamp()
);
revoke all on all tables in schema disha_push from public,anon,authenticated;
alter table disha_push.devices enable row level security;
alter table disha_push.tickets enable row level security;

create function public.register_shop_push(p_token text) returns void
language plpgsql security definer set search_path=pg_catalog,pg_temp as $$
declare sid uuid := (auth.jwt()->>'session_id')::uuid;
begin
  if sid is null or public.is_staff() is not true then raise exception 'Access required'; end if;
  if p_token is null or length(p_token) not between 32 and 4096 or p_token ~ '[[:space:]]' then
    raise exception 'Invalid device';
  end if;
  delete from disha_push.devices where token=p_token and session_id<>sid;
  insert into disha_push.devices(session_id,token) values(sid,p_token)
    on conflict(session_id) do update set token=excluded.token,registered_at=now();
end $$;
revoke all on function public.register_shop_push(text) from public,anon,authenticated;
grant execute on function public.register_shop_push(text) to authenticated;

-- One-use random ticket is sent in a private HTTP body, separate from the public tick ID.
create function disha_push.wake() returns trigger language plpgsql security definer
set search_path=pg_catalog,pg_temp as $$
declare proof uuid;
begin
  if not exists(select from disha_push.devices) then return null; end if;
  delete from disha_push.tickets where issued_at<now()-interval '5 minutes';
  insert into disha_push.tickets default values returning ticket into proof;
  perform net.http_post(
    url:='https://vlsrvhgrhcfmglbalktq.supabase.co/functions/v1/disha-push',
    body:=jsonb_build_object('ticket',proof),timeout_milliseconds:=15000);
  return null;
exception when others then
  raise warning 'FCM wake-up deferred (%)',sqlstate;
  return null;
end $$;
revoke all on function disha_push.wake() from public,anon,authenticated;
create trigger disha_push_wake after insert on public.disha_alert_ticks
for each row execute function disha_push.wake();

create function public.claim_shop_push(p_ticket uuid) returns table(device text)
language plpgsql security definer set search_path=pg_catalog,pg_temp as $$
begin
  delete from disha_push.tickets where ticket=p_ticket and issued_at>clock_timestamp()-interval '2 minutes';
  if not found then raise exception 'Invalid ticket'; end if;
  return query select d.token from disha_push.devices d
    join auth.sessions s on s.id=d.session_id
    join public.profiles p on p.id=s.user_id
    where (s.not_after is null or s.not_after>now())
    and d.registered_at>now()-interval '60 days'
    and not exists(select from public.blocked_shop_sessions b where b.session_id=s.id);
end $$;
revoke all on function public.claim_shop_push(uuid) from public,anon,authenticated;
grant execute on function public.claim_shop_push(uuid) to service_role;
notify pgrst, 'reload schema';
