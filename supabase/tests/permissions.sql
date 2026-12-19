begin;
do $$
begin
 if to_regprocedure('public.claim_first_owner(text)') is not null
  or has_column_privilege('authenticated','public.products','stock','UPDATE')
  or has_column_privilege('authenticated','public.customers','balance','UPDATE')
  or has_column_privilege('authenticated','public.customers','balance','INSERT')
  or has_column_privilege('anon','public.products','purchase_price','SELECT')
  or has_function_privilege('anon','public.list_users()','EXECUTE')
  or not has_function_privilege('anon','public.shop_catalog()','EXECUTE')
 then raise exception 'Unexpected access grants'; end if;
end $$;
set local role anon;
select * from public.shop_catalog() limit 1;
rollback;
