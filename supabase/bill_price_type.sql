-- Applied via migration `bill_price_type`. Remembers whether a bill used retail or wholesale rates.
alter table bills add column if not exists price_type text not null default 'retail' check (price_type in ('retail', 'wholesale'));

create or replace function set_bill_price_type(p_bill uuid, p_type text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_staff() then raise exception 'Not allowed'; end if;
  if p_type not in ('retail', 'wholesale') then raise exception 'Unknown price type'; end if;
  update bills set price_type = p_type where id = p_bill and created_at > now() - interval '5 minutes';
end $$;
revoke execute on function set_bill_price_type(uuid, text) from public, anon;
grant execute on function set_bill_price_type(uuid, text) to authenticated;
