-- Security fix. 20261206000005_api_grants.sql granted table-wide UPDATE on
-- every public table to anon/authenticated, which undid the schema's column
-- restriction on members: with the "own photo" policy a signed-in member
-- could change their own expires_on, name, phone, category or member number.
-- Restore the original rule: members may update only their photo. Committee
-- changes go through security-definer functions / edge functions.
revoke update on public.members from anon, authenticated;
grant update (photo_url) on public.members to authenticated;
