-- Numbers for the dashboards of principals, teachers and coaches.

-- Learners to check in with: away more than 15% over 30 days, or an average under 50%. Plus the average of all.
-- A principal gets the whole class. A teacher gets marks only for the subjects whose marks they may read.
create function private.class_health(p_classes uuid[]) returns jsonb
language sql stable security definer set search_path = '' as $$
  with cs as materialized (
    select c.id, c.name from public.classes c where c.id = any(p_classes) and (private.runs_class(c.id) or private.teaches(c.id))
  ), xs as materialized (
    select x.id, x.weight from public.assessments x join cs on cs.id = x.class_id
    where private.runs_class(x.class_id) or private.teaches(x.class_id, x.subject, true)
  ), att as (
    select a.learner_id, count(*) n, 100.0 * count(*) filter (where a.status <> 'absent') / count(*) p
    from public.attendance a join cs on cs.id = a.class_id where a.day > (now() at time zone 'Africa/Johannesburg')::date - 30 group by a.learner_id
  ), av as (
    select m.learner_id, sum(m.mark * xs.weight) / sum(xs.weight) a from public.marks m join xs on xs.id = m.assessment_id where m.mark is not null group by m.learner_id
  ), ls as (
    select l.id, l.first_name || ' ' || l.last_name as name, cs.name as class, case when att.n >= 5 then round(att.p) end attendance, round(av.a) average
    from public.enrolments e join cs on cs.id = e.class_id join public.learners l on l.id = e.learner_id
    left join att on att.learner_id = l.id left join av on av.learner_id = l.id where e.left_on is null
  ), low as (select * from ls where attendance < 85 or average < 50)
  select jsonb_build_object('average', (select round(avg(average)) from ls), 'count', (select count(*) from low),
    'learners', (select coalesce(jsonb_agg(x), '[]') from (select * from low order by greatest(85 - coalesce(attendance, 100), 50 - coalesce(average, 100)) desc, name limit 6) x))
$$;

-- A coach sees which team members are away on a day, but not the reason. The register counts first, then the parent's message.
create function private.team_away(p_team uuid, p_day date) returns setof uuid
language sql stable security definer set search_path = '' as $$
  select m.learner_id from public.team_members m left join public.attendance a on a.learner_id = m.learner_id and a.day = p_day
  where m.team_id = p_team and private.runs_team(p_team) and (a.status = 'absent'
    or (a.status is null and exists (select 1 from public.absence_notes n where n.learner_id = m.learner_id and p_day between n.from_day and n.to_day)))
$$;

create function public.class_health(p_classes uuid[]) returns jsonb language sql stable security invoker set search_path = '' as $$ select private.class_health(p_classes) $$;
create function public.team_away(p_team uuid, p_day date) returns setof uuid language sql stable security invoker set search_path = '' as $$ select private.team_away(p_team, p_day) $$;
revoke all on function private.class_health(uuid[]), private.team_away(uuid, date), public.class_health(uuid[]), public.team_away(uuid, date) from public, anon, authenticated;
grant execute on function private.class_health(uuid[]), private.team_away(uuid, date), public.class_health(uuid[]), public.team_away(uuid, date) to authenticated;
