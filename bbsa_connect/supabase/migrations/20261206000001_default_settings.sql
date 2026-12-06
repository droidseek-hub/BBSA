-- Default settings every BBSA database needs, local and live.
-- The committee can change them later in the Supabase dashboard.

-- Annual membership fee (RM).
insert into public.fee_settings (id, annual_fee) values (1, 50.00)
on conflict (id) do nothing;

-- Ranking points per finishing position. Placeholder values: confirm BBSA's scoring.
insert into public.points_rules (position, points) values
  (1, 100), (2, 80), (3, 60), (4, 50), (5, 30), (6, 30), (7, 30), (8, 30)
on conflict (position) do nothing;
