-- Stands in for the parts of Supabase the migration needs. Local tests only.
do $$ begin
  create role anon; create role authenticated; create role service_role bypassrls;
end $$;
create schema auth;
create table auth.users(id uuid primary key, raw_user_meta_data jsonb default '{}', is_anonymous boolean not null default false, last_sign_in_at timestamptz);
create table auth.mfa_factors(user_id uuid, status text);
create function auth.jwt() returns jsonb language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
create function auth.uid() returns uuid language sql stable as $$ select (auth.jwt()->>'sub')::uuid $$;
grant usage on schema auth, public to anon, authenticated, service_role;
grant execute on all functions in schema auth to anon, authenticated, service_role;
-- Supabase opens new tables to these roles by default, so the migration must close them itself.
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public grant all on functions to anon, authenticated, service_role;
create function public.rls_auto_enable() returns void language sql security definer as 'select';
