-- Rankings reset every year: a season is the calendar year a tournament
-- ends in. Points per place come from points_rules (Pengerusi edits them);
-- position 0 is the points for taking part without a placing.

alter table public.ranking_adjustments
  add column season int not null default extract(year from current_date)::int;

insert into public.points_rules (position, points) values (0, 10)
on conflict (position) do nothing;

alter table public.points_rules
  add constraint points_rules_range check (position between 0 and 64 and points between 0 and 10000);

drop view if exists public.player_rankings;

create view public.player_rankings
with (security_invoker = false) as
with published as (
  select t.id, extract(year from t.ends_on)::int as season
  from public.tournaments t where t.results_published
), placed as (
  select p.season, unnest(r.member_ids) as member_id, coalesce(pr.points, 0) as points,
         r.tournament_id
  from public.tournament_results r
  join published p on p.id = r.tournament_id
  left join public.points_rules pr on pr.position = r.position
), took_part as (
  -- Registered players with no placing get the participation points.
  select p.season, rm.member_id,
         coalesce((select points from public.points_rules where position = 0), 0) as points,
         rm.tournament_id
  from public.registration_members rm
  join published p on p.id = rm.tournament_id
  join public.registrations g on g.id = rm.registration_id and g.status = 'confirmed'
  where not exists (select 1 from placed x
                    where x.tournament_id = rm.tournament_id and x.member_id = rm.member_id)
), earned as (
  select season, member_id, points from placed
  union all select season, member_id, points from took_part
  union all select season, member_id, points from public.ranking_adjustments
)
select e.season, m.id as member_id, coalesce(m.short_name, m.full_name) as full_name,
       m.gender, m.member_no, m.photo_url,
       sum(e.points)::int as points,
       rank() over (partition by e.season, m.gender order by sum(e.points) desc)::int as rank
from earned e join public.members m on m.id = e.member_id
group by e.season, m.id, m.short_name, m.full_name, m.gender, m.member_no, m.photo_url;

grant select on public.player_rankings to anon, authenticated;

-- Top 10 per gender for a season (default: this year). Ties at 10th are kept.
create or replace function public.top_rankings(p_season int default null)
returns table (season int, gender text, rank int, member_id uuid, member_no text,
               full_name text, photo_url text, points int)
language sql stable security definer set search_path = public as $$
  select r.season, r.gender, r.rank, r.member_id, r.member_no, r.full_name, r.photo_url, r.points
  from public.player_rankings r
  where r.season = coalesce(p_season, extract(year from current_date)::int)
    and r.rank <= 10
  order by r.gender, r.rank, r.full_name;
$$;

-- Seasons that have any points (for a season picker).
create or replace function public.ranking_seasons()
returns table (season int)
language sql stable security definer set search_path = public as $$
  select distinct season from public.player_rankings order by season desc;
$$;

grant execute on function public.top_rankings(int), public.ranking_seasons()
  to anon, authenticated, service_role;
