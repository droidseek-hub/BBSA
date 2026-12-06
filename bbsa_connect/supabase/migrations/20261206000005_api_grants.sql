-- Table privileges for the API roles.
--
-- The live project was created without Supabase's usual default grants, so
-- anon / authenticated / service_role could not touch any public table
-- ("permission denied for table ..."): login, password reset and every screen
-- failed on live while the local stack (which has the defaults) worked.
--
-- Every public table has row level security enabled; the RLS policies still
-- decide which rows each user may read or change. Deliberately narrower than
-- the platform default: no TRUNCATE/REFERENCES/TRIGGER for anon/authenticated.

grant usage on schema public to anon, authenticated, service_role;

grant select, insert, update, delete on all tables in schema public to anon, authenticated;
grant all on all tables in schema public to service_role;

grant usage, select on all sequences in schema public to authenticated, service_role;

-- Server-only functions (edge functions run as service_role).
grant execute on function public.confirm_payment(text, boolean) to service_role;
grant execute on function public.set_member_role(text, text) to service_role;

-- Same rules for tables and sequences created by later migrations.
alter default privileges in schema public
  grant select, insert, update, delete on tables to anon, authenticated;
alter default privileges in schema public
  grant all on tables to service_role;
alter default privileges in schema public
  grant usage, select on sequences to authenticated, service_role;
