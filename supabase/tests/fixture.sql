-- Disposable, empty local PostgreSQL only. Never run in Supabase.
do $$ begin
 if current_database()<>'disha_test' or to_regnamespace('auth') is not null then raise exception 'Use empty disha_test'; end if;
end $$;
create role anon;
create role authenticated;
create schema auth;
create table auth.users(id uuid primary key, email text,email_confirmed_at timestamptz,phone text,phone_confirmed_at timestamptz);
create table auth.sessions(id uuid primary key,user_id uuid,created_at timestamptz default now(),user_agent text);
create table auth.mfa_factors(id uuid primary key,user_id uuid,status text,factor_type text,created_at timestamptz default now());
create function auth.jwt() returns jsonb language sql stable as $$
 select current_setting('request.jwt.claims',true)::jsonb
$$;
create function auth.uid() returns uuid language sql stable as $$ select (auth.jwt()->>'sub')::uuid $$;
grant usage on schema auth to anon,authenticated;
