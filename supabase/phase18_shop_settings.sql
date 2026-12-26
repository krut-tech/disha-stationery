-- Preserve fields omitted by older clients. An explicit empty value still clears a field.
create function public.keep_shop_preferences() returns trigger language plpgsql
set search_path=pg_catalog,pg_temp as $$
begin
 if old.key='shop' and new.key='shop' and jsonb_typeof(old.value)='object' then
  if jsonb_typeof(new.value) is distinct from 'object' then raise exception 'Check shop settings';end if;
  new.value:=old.value||new.value;
 end if;
 return new;
end $$;
revoke all on function public.keep_shop_preferences() from public,anon,authenticated;
create trigger keep_shop_preferences before update of value on public.settings
for each row execute function public.keep_shop_preferences();
