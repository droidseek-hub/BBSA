-- v0.4: clubs apply in person at the BBSA office (customer decision
-- 2026-12-08). The in-app application form is closed; the applications
-- table stays for history.
revoke execute on function public.submit_application(text, text, text, text, text)
  from public, anon, authenticated;
revoke execute on function public.application_status(uuid)
  from public, anon, authenticated;
