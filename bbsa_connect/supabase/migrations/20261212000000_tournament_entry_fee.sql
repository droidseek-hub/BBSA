-- v0.6: registration fee per tournament.
-- The organiser (BBSA, or the host club for a club-hosted tournament) decides the fee;
-- an officer enters it with the rest of the tournament. Teams pay the organiser outside
-- the app, as the tournament description explains.
--   null  = fee not stated
--   0     = free
--   > 0   = RM per team
alter table public.tournaments
  add column if not exists entry_fee numeric(8,2);

alter table public.tournaments
  drop constraint if exists tournaments_entry_fee_check;
alter table public.tournaments
  add constraint tournaments_entry_fee_check
  check (entry_fee is null or (entry_fee >= 0 and entry_fee <= 10000));

comment on column public.tournaments.entry_fee is
  'Registration fee per team in RM, set by the organiser. Null = not stated, 0 = free. Paid to the organiser outside the app.';
