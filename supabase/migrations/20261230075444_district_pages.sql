-- The district's own pages: interventions, school visits, facts about each school, buildings and deliveries, referred learners, reports.
-- Every official has one job, and sees only what that job needs. The rules are here, not only on the page.

-- ---------- The job of each official ----------
alter table public.district_officials add column job text not null default 'director' check (job in ('director','circuit','subject','support','emis','infra','admin','prov','waiting')),
  add column circuit text not null default '' check (length(circuit) <= 60), add column subject text not null default '' check (length(subject) <= 60);
-- The first official of a district is the director. Everyone after that sees nothing until the director gives them a job.
create function private.first_job() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if exists (select 1 from public.district_officials where district_id = new.district_id and job = 'director') then new.job := 'waiting'; end if;
  return new;
end $$;
create trigger first_job before insert on public.district_officials for each row execute function private.first_job();

-- ---------- Tables ----------
create table public.school_facts (
  school_id uuid primary key references public.schools(id) on delete cascade,
  type text not null default '' check (type in ('','Primary','Secondary','Combined','Technical','Special')),
  circuit text not null default '' check (length(circuit) <= 60),
  quintile smallint check (quintile between 1 and 5),
  teachers int check (teachers between 0 and 999),
  services jsonb not null default '{}' check (jsonb_typeof(services) = 'object' and length(services::text) <= 600)
);
create table public.vacancies (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id) on delete cascade,
  subject text not null check (length(trim(subject)) between 1 and 60),
  since date not null default (now() at time zone 'Africa/Johannesburg')::date,
  filled_on date
);
create index on public.vacancies(school_id);
create table public.matric_rates (
  school_id uuid not null references public.schools(id) on delete cascade,
  year smallint not null check (year between 2000 and 2100),
  rate numeric(4,1) not null check (rate between 0 and 100),
  primary key (school_id, year)
);

-- What is wrong, who is fixing it, by when, and whether it worked
create table public.interventions (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id) on delete cascade,
  title text not null check (length(trim(title)) between 1 and 160),
  why text not null default '' check (length(why) <= 1000),
  person text not null check (length(trim(person)) between 1 and 80),
  measure text not null check (length(trim(measure)) between 1 and 60),
  base numeric(6,1) not null, now_at numeric(6,1) not null, goal numeric(6,1) not null,
  due date not null,
  outcome text not null default '' check (outcome in ('','Worked','Partly worked','Did not work')),
  learned text not null default '' check (length(learned) <= 1000),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index on public.interventions(school_id);
create table public.intervention_steps (
  id uuid primary key default gen_random_uuid(),
  intervention_id uuid not null references public.interventions(id) on delete cascade,
  title text not null check (length(trim(title)) between 1 and 200),
  due date not null,
  done_on date
);
create index on public.intervention_steps(intervention_id);
create table public.intervention_results (
  id uuid primary key default gen_random_uuid(),
  intervention_id uuid not null references public.interventions(id) on delete cascade,
  value numeric(6,1) not null,
  note text not null default '' check (length(note) <= 1000),
  created_at timestamptz not null default now()
);
create index on public.intervention_results(intervention_id);

create table public.visits (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id) on delete cascade,
  person text not null check (length(trim(person)) between 1 and 80),
  why text not null check (length(trim(why)) between 1 and 300),
  day date not null,
  done_on date,
  checks smallint[] check (checks is null or (cardinality(checks) = 6 and checks <@ array[0,1,2]::smallint[])),
  seen text not null default '' check (length(seen) <= 3000),
  advice text not null default '' check (length(advice) <= 3000),
  photo text not null default '' check (length(photo) <= 1400000 and (photo = '' or photo ~ '^data:image/jpeg;base64,[A-Za-z0-9+/=]+$')),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index on public.visits(school_id, day);

-- Why a learner left, so the district can count without names
alter table public.enrolments add column left_why text not null default '' check (left_why in ('','Moved to another school','Stopped coming to school','Finished school'));

-- A repair or a request stays inside the school until the principal sends it on
alter table public.school_log add column handled text not null default 'School' check (handled in ('School','District','Province')),
  add column reply text not null default '' check (length(reply) <= 500);

-- A circular or report can go to the whole district, one circuit or one school
alter table public.circulars add column to_circuit text not null default '' check (length(to_circuit) <= 60),
  add column to_school uuid references public.schools(id) on delete cascade, add column reminded_on date;
create index on public.circulars(to_school);

-- ---------- Checks ----------
-- Someone whose job is still to be chosen is not an official yet
create or replace function private.is_official(p_district uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.strong() and exists (select 1 from public.district_officials o
    where o.district_id = p_district and o.user_id = (select auth.uid()) and o.active and o.job <> 'waiting')
$$;
create function private.job_in(p_district uuid, p_jobs text[]) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.strong() and exists (select 1 from public.district_officials o
    where o.district_id = p_district and o.user_id = (select auth.uid()) and o.active and o.job = any(p_jobs))
$$;
-- A circuit manager sees the schools of one circuit
create function private.official_sees(p_school uuid, p_jobs text[]) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.strong() and exists (select 1 from public.schools s join public.district_officials o on o.district_id = s.district_id left join public.school_facts f on f.school_id = s.id
    where s.id = p_school and o.user_id = (select auth.uid()) and o.active and o.job = any(p_jobs) and (o.job <> 'circuit' or (o.circuit <> '' and f.circuit = o.circuit)))
$$;
create function private.gets_circular(p_district uuid, p_circuit text, p_to uuid, p_school uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.schools s left join public.school_facts f on f.school_id = s.id where s.district_id = p_district and s.id = p_school
    and (p_to is null or p_to = s.id) and (p_circuit = '' or f.circuit = p_circuit))
$$;
create function private.principal_gets(p_district uuid, p_circuit text, p_to uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.memberships m where m.user_id = (select auth.uid()) and m.role = 'principal' and private.has_role(m.school_id, 'principal')
    and private.gets_circular(p_district, p_circuit, p_to, m.school_id))
$$;
create or replace function private.circular_for(p_circular uuid, p_school uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.circulars c where c.id = p_circular and private.gets_circular(c.district_id, c.to_circuit, c.to_school, p_school))
$$;
create function private.may_send(p_district uuid, p_circuit text, p_to uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.strong() and (p_to is null or private.school_in(p_to, p_district)) and exists (select 1 from public.district_officials o where o.district_id = p_district and o.user_id = (select auth.uid()) and o.active
    and (o.job in ('director','admin','emis') or (o.job = 'circuit' and o.circuit <> '' and (p_circuit = o.circuit or private.official_sees(p_to, array['circuit'])))))
$$;
create function private.sees_iv(p_iv uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.interventions i where i.id = p_iv and (private.official_sees(i.school_id, array['director','circuit','subject','prov']) or private.has_role(i.school_id, 'principal')))
$$;
create function private.runs_iv(p_iv uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.interventions i where i.id = p_iv and i.outcome = '' and private.official_sees(i.school_id, array['director','circuit','subject']))
$$;
create function private.school_does_iv(p_iv uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.interventions i where i.id = p_iv and i.outcome = '' and private.has_role(i.school_id, 'principal'))
$$;

-- ---------- What happens in one step ----------
create function private.set_official_job(p_district uuid, p_user uuid, p_job text, p_circuit text, p_subject text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  -- A director cannot change their own job, so a district is never left without one. A visitor may, to look around.
  if not ((private.job_in(p_district, array['director']) and p_user <> auth.uid())
    or (p_user = auth.uid() and exists (select 1 from private.trials where user_id = auth.uid() and district_id = p_district))) then
    raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  update public.district_officials set job = p_job, circuit = case when p_job = 'circuit' then trim(p_circuit) else '' end, subject = case when p_job = 'subject' then trim(p_subject) else '' end
    where district_id = p_district and user_id = p_user;
  if not found then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
end $$;
create function private.district_people() returns table (district_id uuid, user_id uuid, name text, job text, circuit text, subject text)
language sql stable security definer set search_path = '' as $$
  select o.district_id, o.user_id, p.full_name, o.job, o.circuit, o.subject from public.district_officials o join public.profiles p on p.id = o.user_id where o.active and private.is_official(o.district_id) order by p.full_name
$$;
create function private.set_school_facts(p_school uuid, p_type text, p_circuit text, p_quintile int, p_teachers int) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.official_sees(p_school, array['director','emis']) then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  insert into public.school_facts(school_id, type, circuit, quintile, teachers) values (p_school, p_type, trim(p_circuit), p_quintile, p_teachers)
    on conflict (school_id) do update set type = excluded.type, circuit = excluded.circuit, quintile = excluded.quintile, teachers = excluded.teachers;
end $$;
create function private.set_school_services(p_school uuid, p_services jsonb) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.has_role(p_school, 'principal') then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  if exists (select 1 from jsonb_each_text(p_services) x where x.key not in ('Classrooms','Toilets','Water','Electricity','Internet','Laboratory','Library')
    or x.value not in ('Good','Enough','Not needed','Overcrowded','Some broken','Not enough','Interrupted','Slow','None')) then raise exception 'Unknown' using errcode = 'check_violation'; end if;
  insert into public.school_facts(school_id, services) values (p_school, p_services) on conflict (school_id) do update set services = excluded.services;
end $$;

-- Only the schools and the numbers that the job needs
create or replace function private.district_summary() returns table (id uuid, district_id uuid, district text, name text, active boolean, learners bigint, attendance numeric, average numeric, classes bigint, taken bigint)
language sql stable security definer set search_path = '' as $$
  select s.id, s.district_id, d.name, s.name, s.active, n.c,
    case when n.c >= 5 then (select round(100.0 * count(*) filter (where a.status <> 'absent') / nullif(count(*), 0)) from public.attendance a join public.classes c on c.id = a.class_id
      where c.school_id = s.id and a.day > t.d - 30) end,
    case when n.c >= 5 then (select round(avg(m.mark)) from public.marks m join public.assessments x on x.id = m.assessment_id join public.classes c on c.id = x.class_id
      where c.school_id = s.id and x.released and c.year = extract(year from t.d)) end,
    (select count(*) from public.classes c where c.school_id = s.id and c.year = extract(year from t.d)),
    (select count(distinct a.class_id) from public.attendance a join public.classes c on c.id = a.class_id where c.school_id = s.id and a.day = t.d)
  from public.schools s join public.districts d on d.id = s.district_id
  cross join (select (now() at time zone 'Africa/Johannesburg')::date d) t
  cross join lateral (select count(*) c from public.enrolments e where e.school_id = s.id and e.left_on is null) n
  where private.official_sees(s.id, array['director','circuit','subject','support','emis','infra','admin','prov']) order by s.name
$$;
-- Still totals only. Averages are left out when fewer than five learners are behind them.
create function private.district_facts() returns table (school_id uuid, facts jsonb)
language sql stable security definer set search_path = '' as $$
  with t as (select (now() at time zone 'Africa/Johannesburg')::date d, extract(year from now() at time zone 'Africa/Johannesburg')::int y),
  me as materialized (select s.id, o.job, o.subject from public.schools s join public.district_officials o on o.district_id = s.district_id and o.user_id = (select auth.uid())
    where private.official_sees(s.id, array['director','circuit','subject','support','emis','infra','admin','prov']))
  select me.id, jsonb_strip_nulls(jsonb_build_object(
    'days', (select jsonb_object_agg(q, p) from (select extract(quarter from a.day)::int q, round(100.0 * count(*) filter (where a.status <> 'absent') / count(*)) p from public.attendance a join public.classes c on c.id = a.class_id
      where c.school_id = me.id and c.year = t.y group by 1 having count(distinct a.learner_id) >= 5) x),
    'terms', (select jsonb_object_agg(term, p) from (select x.term, round(avg(m.mark)) p from public.marks m join public.assessments x on x.id = m.assessment_id join public.classes c on c.id = x.class_id
      where c.school_id = me.id and c.year = t.y and x.released group by 1 having count(distinct m.learner_id) >= 5) x),
    'subjects', case when me.job in ('director','circuit','subject','prov') then (select jsonb_object_agg(subject, ts) from (select subject, jsonb_object_agg(term, p) ts from (
        select x.subject, x.term, round(avg(m.mark)) p from public.marks m join public.assessments x on x.id = m.assessment_id join public.classes c on c.id = x.class_id
        where c.school_id = me.id and c.year = t.y and x.released and (me.job <> 'subject' or x.subject = me.subject) group by 1, 2 having count(distinct m.learner_id) >= 5) x group by subject) y) end,
    'accounts', case when me.job in ('director','circuit','subject','emis') then (select count(*) from public.memberships m where m.school_id = me.id and m.role = 'teacher' and m.active) end,
    'risk', case when me.job in ('director','circuit','subject','support') then (select count(*) from public.enrolments e
        left join lateral (select count(*) n, 100.0 * count(*) filter (where a.status <> 'absent') / nullif(count(*), 0) p from public.attendance a where a.learner_id = e.learner_id and a.day > t.d - 30) a on true
        left join lateral (select avg(m.mark) p from public.marks m join public.assessments x on x.id = m.assessment_id join public.classes c on c.id = x.class_id where m.learner_id = e.learner_id and c.year = t.y) g on true
        where e.school_id = me.id and e.left_on is null and ((a.n >= 5 and a.p < 85) or g.p < 50)) end,
    'plans', case when me.job in ('director','support') then (select jsonb_build_object('open', count(*), 'sent', count(*) filter (where p.step = 3)) from public.support_plans p where p.school_id = me.id and not p.closed) end,
    'moves', case when me.job in ('director','circuit','emis','support','prov') then (select jsonb_build_object(
        'in', count(*) filter (where e.first and extract(year from e.joined_on) = t.y and e.joined_on > e.began + 14),
        'out', count(*) filter (where e.last and e.left_why = 'Moved to another school' and extract(year from e.left_on) = t.y),
        'stopped', count(*) filter (where e.last and e.left_why = 'Stopped coming to school' and extract(year from e.left_on) = t.y),
        'unknown', count(*) filter (where e.last and e.left_on is not null and e.left_why = '' and extract(year from e.left_on) = t.y),
        'again', count(*) filter (where e.left_on is null and exists (select 1 from public.enrolments b join public.classes bc on bc.id = b.class_id where b.learner_id = e.learner_id and bc.year = e.year - 1 and bc.grade = e.grade)))
      from (select e.*, c.grade, c.year, min(e.joined_on) over () began, row_number() over (partition by e.learner_id order by e.joined_on, e.left_on nulls last) = 1 as first,
          row_number() over (partition by e.learner_id order by e.left_on desc nulls first) = 1 as last
        from public.enrolments e join public.classes c on c.id = e.class_id where e.school_id = me.id) e) end))
  from me cross join t
$$;

-- A learner's name reaches the district only here: after the principal sent the case, and only for the learner support official.
create function private.referred_cases() returns table (id uuid, school text, name text, class text, strengths text, barrier text, support text, review_on date, notes jsonb)
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.audit_log(actor, school_id, learner_id, action, table_name)
    select auth.uid(), p.school_id, p.learner_id, 'open', 'support case' from public.support_plans p
    where p.step = 3 and not p.closed and private.official_sees(p.school_id, array['support']) and not exists (select 1 from private.trials t where t.school_id = p.school_id)
      and not exists (select 1 from public.audit_log a where a.school_id = p.school_id and a.at > now() - interval '1 day' and a.actor = auth.uid() and a.learner_id = p.learner_id and a.table_name = 'support case');
  return query select p.id, s.name, l.first_name || ' ' || l.last_name, (select c.name from public.enrolments e join public.classes c on c.id = e.class_id where e.learner_id = l.id and e.left_on is null), p.strengths, p.barrier, p.support, p.review_on,
      (select coalesce(jsonb_agg(jsonb_build_object('at', n.created_at, 'note', n.note) order by n.created_at), '[]') from public.support_notes n where n.plan_id = p.id)
    from public.support_plans p join public.learners l on l.id = p.learner_id join public.schools s on s.id = p.school_id
    where p.step = 3 and not p.closed and private.official_sees(p.school_id, array['support']) order by p.review_on;
end $$;
create function private.advise_case(p_plan uuid, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.support_plans p where p.id = p_plan and p.step = 3 and not p.closed and private.official_sees(p.school_id, array['support'])) then
    raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  insert into public.support_notes(plan_id, note, created_by) values (p_plan, 'District support team: ' || trim(p_note), auth.uid());
end $$;

create function public.set_official_job(p_district uuid, p_user uuid, p_job text, p_circuit text default '', p_subject text default '') returns void language sql security invoker set search_path = '' as $$ select private.set_official_job(p_district, p_user, p_job, p_circuit, p_subject) $$;
create function public.district_people() returns table (district_id uuid, user_id uuid, name text, job text, circuit text, subject text) language sql stable security invoker set search_path = '' as $$ select * from private.district_people() $$;
create function public.set_school_facts(p_school uuid, p_type text, p_circuit text, p_quintile int default null, p_teachers int default null) returns void language sql security invoker set search_path = '' as $$ select private.set_school_facts(p_school, p_type, p_circuit, p_quintile, p_teachers) $$;
create function public.set_school_services(p_school uuid, p_services jsonb) returns void language sql security invoker set search_path = '' as $$ select private.set_school_services(p_school, p_services) $$;
create function public.district_facts() returns table (school_id uuid, facts jsonb) language sql stable security invoker set search_path = '' as $$ select * from private.district_facts() $$;
create function public.referred_cases() returns table (id uuid, school text, name text, class text, strengths text, barrier text, support text, review_on date, notes jsonb) language sql security invoker set search_path = '' as $$ select * from private.referred_cases() $$;
create function public.advise_case(p_plan uuid, p_note text) returns void language sql security invoker set search_path = '' as $$ select private.advise_case(p_plan, p_note) $$;

do $$ declare t text; f record; begin
  foreach t in array array['school_facts','vacancies','matric_rates','interventions','intervention_steps','intervention_results','visits'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
  foreach t in array array['vacancies','interventions'] loop
    execute format('create trigger audit after insert or update or delete on public.%I for each row execute function private.audit()', t);
  end loop;
  for f in select p.oid::regprocedure sig from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('public','private') and p.proname in ('job_in','official_sees','gets_circular','principal_gets','may_send','sees_iv','runs_iv','school_does_iv',
      'set_official_job','district_people','set_school_facts','set_school_services','district_facts','referred_cases','advise_case') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    execute format('grant execute on function %s to authenticated', f.sig);
  end loop;
end $$;
revoke all on function private.first_job() from public, anon, authenticated;

-- ---------- What each person may send ----------
grant insert (school_id, subject, since), update (filled_on), delete on public.vacancies to authenticated;
grant insert, update, delete on public.matric_rates to authenticated;
grant insert (id, school_id, title, why, person, measure, base, now_at, goal, due), update (now_at, outcome, learned) on public.interventions to authenticated;
grant insert (intervention_id, title, due), update (done_on) on public.intervention_steps to authenticated;
grant insert (intervention_id, value, note) on public.intervention_results to authenticated;
grant insert (school_id, person, why, day), update (done_on, checks, seen, advice, photo), delete on public.visits to authenticated;
grant update (handled, reply) on public.school_log to authenticated;
grant insert (to_circuit, to_school), update (reminded_on) on public.circulars to authenticated;

-- ---------- Rules ----------
create policy read_facts on public.school_facts for select to authenticated using (private.has_role(school_id, 'principal') or private.official_sees(school_id, array['director','circuit','subject','support','emis','infra','admin','prov']));
create policy read_vacancy on public.vacancies for select to authenticated using (private.has_role(school_id, 'principal') or private.official_sees(school_id, array['director','circuit','subject','emis']));
create policy add_vacancy on public.vacancies for insert to authenticated with check (private.has_role(school_id, 'principal'));
create policy edit_vacancy on public.vacancies for update to authenticated using (private.has_role(school_id, 'principal')) with check (private.has_role(school_id, 'principal'));
create policy drop_vacancy on public.vacancies for delete to authenticated using (private.has_role(school_id, 'principal'));
create policy read_rate on public.matric_rates for select to authenticated using (private.has_role(school_id, 'principal') or private.official_sees(school_id, array['director','circuit','subject','prov']));
create policy add_rate on public.matric_rates for insert to authenticated with check (private.official_sees(school_id, array['director']));
create policy edit_rate on public.matric_rates for update to authenticated using (private.official_sees(school_id, array['director'])) with check (private.official_sees(school_id, array['director']));
create policy drop_rate on public.matric_rates for delete to authenticated using (private.official_sees(school_id, array['director']));

create policy read_iv on public.interventions for select to authenticated using (private.has_role(school_id, 'principal') or private.official_sees(school_id, array['director','circuit','subject','prov']));
create policy add_iv on public.interventions for insert to authenticated with check (private.official_sees(school_id, array['director','circuit','subject']));
create policy edit_iv on public.interventions for update to authenticated using (outcome = '' and private.official_sees(school_id, array['director','circuit','subject'])) with check (private.official_sees(school_id, array['director','circuit','subject']));
create policy read_step on public.intervention_steps for select to authenticated using (private.sees_iv(intervention_id));
create policy add_step on public.intervention_steps for insert to authenticated with check (private.runs_iv(intervention_id));
create policy edit_step on public.intervention_steps for update to authenticated using (private.runs_iv(intervention_id) or private.school_does_iv(intervention_id)) with check (private.runs_iv(intervention_id) or private.school_does_iv(intervention_id));
create policy read_result on public.intervention_results for select to authenticated using (private.sees_iv(intervention_id));
create policy add_result on public.intervention_results for insert to authenticated with check (private.runs_iv(intervention_id));

create policy read_visit on public.visits for select to authenticated using (private.has_role(school_id, 'principal') or private.official_sees(school_id, array['director','circuit','subject','infra']));
create policy add_visit on public.visits for insert to authenticated with check (private.official_sees(school_id, array['director','circuit','subject','infra']));
create policy edit_visit on public.visits for update to authenticated using (done_on is null and private.official_sees(school_id, array['director','circuit','subject','infra'])) with check (private.official_sees(school_id, array['director','circuit','subject','infra']));
create policy drop_visit on public.visits for delete to authenticated using (done_on is null and private.official_sees(school_id, array['director','circuit','subject','infra']));

create policy district_log on public.school_log for select to authenticated using (handled <> 'School' and ((kind = 'infra' and private.official_sees(school_id, array['director','circuit','infra'])) or (kind = 'res' and private.official_sees(school_id, array['director','circuit','admin','infra']))));
create policy district_edits_log on public.school_log for update to authenticated using (handled <> 'School' and ((kind = 'infra' and private.official_sees(school_id, array['director','circuit','infra'])) or (kind = 'res' and private.official_sees(school_id, array['director','circuit','admin','infra']))))
  with check (handled <> 'School' and ((kind = 'infra' and private.official_sees(school_id, array['director','circuit','infra'])) or (kind = 'res' and private.official_sees(school_id, array['director','circuit','admin','infra']))));

drop policy read_action on public.district_actions; drop policy add_action on public.district_actions; drop policy edit_action on public.district_actions;
create policy read_action on public.district_actions for select to authenticated using (private.has_role(school_id, 'principal') or private.official_sees(school_id, array['director','circuit','subject','prov']));
create policy add_action on public.district_actions for insert to authenticated with check (private.school_in(school_id, district_id) and private.official_sees(school_id, array['director','circuit','subject']));
create policy edit_action on public.district_actions for update to authenticated using (private.has_role(school_id, 'principal') or private.official_sees(school_id, array['director','circuit','subject']))
  with check (private.has_role(school_id, 'principal') or private.official_sees(school_id, array['director','circuit','subject']));

drop policy read_circular on public.circulars; drop policy add_circular on public.circulars; drop policy drop_circular on public.circulars;
create policy read_circular on public.circulars for select to authenticated using (private.job_in(district_id, array['director','circuit','admin','emis']) or private.principal_gets(district_id, to_circuit, to_school));
create policy add_circular on public.circulars for insert to authenticated with check (private.may_send(district_id, to_circuit, to_school));
create policy edit_circular on public.circulars for update to authenticated using (private.may_send(district_id, to_circuit, to_school)) with check (private.may_send(district_id, to_circuit, to_school));
create policy drop_circular on public.circulars for delete to authenticated using (private.may_send(district_id, to_circuit, to_school));
drop policy read_circular_answer on public.circular_answers;
create policy read_circular_answer on public.circular_answers for select to authenticated using (private.has_role(school_id, 'principal') or private.official_sees(school_id, array['director','circuit','admin','emis']));
drop policy read_district_question on public.district_questions; drop policy answer_district_question on public.district_questions;
create policy read_district_question on public.district_questions for select to authenticated using (private.has_role(school_id, 'principal') or private.official_sees(school_id, array['director','circuit','admin']));
create policy answer_district_question on public.district_questions for update to authenticated using (private.official_sees(school_id, array['director','circuit','admin'])) with check (private.official_sees(school_id, array['director','circuit','admin']));
drop function private.official_for(uuid); drop function private.principal_in(uuid);

-- ---------- Visitors: something to see on every new page ----------
create function private.fill_trial_district(s uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); day0 date := (now() at time zone 'Africa/Johannesburg')::date; yr int := extract(year from day0);
  d uuid; s2 uuid; s3 uuid; iv uuid := gen_random_uuid(); iv2 uuid := gen_random_uuid(); p uuid := gen_random_uuid(); gone uuid := gen_random_uuid();
begin
  select district_id into d from public.schools where id = s;
  select id into s2 from public.schools where district_id = d and name = 'Acacia Primary';
  select id into s3 from public.schools where district_id = d and name = 'Riverbend Secondary';
  insert into public.school_facts(school_id, type, circuit, quintile, teachers, services) values
    (s, 'Combined', 'North', 4, 1, '{"Classrooms":"Enough","Toilets":"Good","Water":"Good","Electricity":"Good","Internet":"Good","Laboratory":"Good","Library":"Good"}'),
    (s2, 'Primary', 'North', 4, 1, '{"Classrooms":"Enough","Toilets":"Good","Water":"Good","Electricity":"Good","Internet":"Slow","Laboratory":"Not needed","Library":"Good"}'),
    (s3, 'Secondary', 'South', 1, 1, '{"Classrooms":"Overcrowded","Toilets":"Some broken","Water":"Interrupted","Electricity":"Good","Internet":"None","Laboratory":"None","Library":"None"}');
  -- More terms and subjects at the two sister schools. Riverbend is going down.
  with a as (insert into public.assessments(class_id, subject, term, name, weight, released)
      select c.id, u.sub, t, 'Term test', 40, true from public.classes c cross join lateral unnest(case when c.school_id = s2 then array['Mathematics','English'] else array['Mathematics','English','Physical Sciences'] end) u(sub)
      cross join generate_series(1, 3) t where c.school_id in (s2, s3) and not (u.sub = 'Mathematics' and t = 1) returning id, class_id, subject, term)
  insert into public.marks(assessment_id, learner_id, class_id, mark)
    select a.id, l.id, a.class_id, case when l.school_id = s2 then 60 + a.term else case a.subject when 'English' then 57 else 46 end - a.term * 3 end + l.admission_no::int * 2
    from a join public.enrolments e on e.class_id = a.class_id join public.learners l on l.id = e.learner_id;
  insert into public.learners(id, school_id, admission_no, first_name, last_name) values (gone, s3, '7', 'Palesa', 'Radebe');
  insert into public.enrolments(learner_id, class_id, school_id, joined_on, left_on, left_why) select gone, id, s3, make_date(yr, 1, 1), greatest(make_date(yr, 1, 1), day0 - 20), 'Stopped coming to school' from public.classes where school_id = s3;

  insert into public.vacancies(school_id, subject, since) values (s3, 'Mathematics', day0 - 70), (s3, 'Physical Sciences', day0 - 30);
  insert into public.matric_rates(school_id, year, rate) values (s, yr - 3, 81), (s, yr - 2, 84), (s, yr - 1, 86), (s3, yr - 3, 66), (s3, yr - 2, 63), (s3, yr - 1, 61);
  insert into public.interventions(id, school_id, title, why, person, measure, base, now_at, goal, due, outcome, learned, created_by, created_at) values
    (iv, s3, 'Raise the Mathematics average', 'The average fell for three terms and the post is vacant.', 'Mr Petersen', 'Mathematics average', 48, 44, 55, day0 + 42, '', '', me, now() - interval '60 days'),
    (iv2, s2, 'Bring late learners in on time', 'Many learners missed the first lesson.', 'Mrs Sibiya', 'Attendance', 84, 92, 90, day0 - 10, 'Worked', 'Parents changed the lift club after one meeting.', me, now() - interval '120 days');
  insert into public.intervention_steps(intervention_id, title, due, done_on) values (iv, 'Subject adviser visits the school', day0 - 15, day0 - 15), (iv, 'Temporary Mathematics teacher starts', day0 - 1, null), (iv, 'Saturday classes', day0 + 10, null),
    (iv2, 'Meet the parents', day0 - 90, day0 - 91), (iv2, 'Count again after a month', day0 - 60, day0 - 60);
  insert into public.intervention_results(intervention_id, value, note, created_at) values (iv, 48, 'Started', now() - interval '60 days'), (iv, 44, 'Coverage is five weeks behind.', now() - interval '15 days'),
    (iv2, 84, 'Started', now() - interval '120 days'), (iv2, 92, 'Most learners are on time.', now() - interval '60 days');
  insert into public.visits(school_id, person, why, day, done_on, checks, seen, advice, created_by) values
    (s3, 'Mr Petersen', 'Mathematics teaching', day0 - 15, day0 - 15, array[2,1,0,1,2,1], 'The Mathematics post is vacant. Grade 10 is five weeks behind the plan.', 'Appoint a temporary teacher and run Saturday classes.', me);
  insert into public.visits(school_id, person, why, day, created_by) values (s, 'Mrs Sibiya', 'Look at the stair railing in Block C', day0 + 3, me), (s3, 'Mrs Sibiya', 'Attendance follow-up', day0 - 2, me);
  insert into public.school_log(school_id, kind, day, title, place, detail, amount, status, handled, created_by) values
    (s3, 'infra', day0 - 18, 'Water off two days a week', 'Whole school', '', null, 'Requested', 'District', me), (s3, 'infra', day0 - 60, 'Two classrooms short', 'Block A', '', 2, 'Requested', 'Province', me),
    (s2, 'res', day0 - 9, 'Grade 4 readers', 'District office', '', 30, 'Approved', 'District', me);
  insert into public.support_plans(id, learner_id, school_id, strengths, barrier, support, review_on, step, created_by) select p, id, s3, 'Strong spoken language and a good memory.', 'Reading is well below grade level after two terms of support.', 'Reading group three times a week.', day0 + 12, 3, me
    from public.learners where school_id = s3 and admission_no = '1';
  insert into public.support_notes(plan_id, note, created_by) values (p, 'The school support team asked the district for a reading assessment.', me);
end $$;

create or replace function private.start_trial() returns void
language plpgsql security definer set search_path = '' as $$
declare had boolean := exists (select 1 from private.trials where user_id = auth.uid()); s uuid;
begin
  perform private.start_trial_base(); -- also decides whether this person may have a pretend school
  if had then return; end if;
  select m.school_id into s from public.memberships m where m.user_id = auth.uid() and m.role = 'principal';
  perform private.fill_trial(s); perform private.fill_trial_teacher(s); perform private.fill_trial_principal(s); perform private.fill_trial_district(s);
end $$;
revoke all on function private.fill_trial_district(uuid) from public, anon, authenticated;
