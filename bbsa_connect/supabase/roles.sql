-- Local stack only: runs before the migrations on `supabase db reset`.
-- The live project does not let service_role run new functions by default, but the local
-- stack does. Without this line, a missing `grant execute ... to service_role` passes
-- every local test and fails live, as next_club_no() did (CLUBS_API.md section 16).
alter default privileges for role postgres in schema public
  revoke execute on functions from anon, authenticated, service_role;
