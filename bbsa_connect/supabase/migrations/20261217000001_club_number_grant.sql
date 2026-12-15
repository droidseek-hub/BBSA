-- v0.7.2 fix: officers could not create a club (create_failed).
-- members-admin runs as service_role and calls next_club_no() for the club number. That
-- function was closed to everyone and never opened to service_role, so the live server
-- returned no number and the club was not saved. Contract: CLUBS_API.md section 16.
grant execute on function public.next_club_no() to service_role;
