-- The teacher's own pages: lesson plans, class insights, learner support, concerns, messages with parents and permission slips.
-- As before, the rules about who may see or change something are here.

-- A note of concern sits next to merits. The learner and the parents can read it.
alter table public.awards drop constraint awards_kind_check;
alter table public.awards add constraint awards_kind_check check (kind in ('achievement','merit','concern'));

-- ---------- Tables ----------
create table public.lesson_plans (
  id uuid primary key default gen_random_uuid(),
  class_id uuid not null, school_id uuid not null,
  subject text not null check (length(subject) between 1 and 60),
  term smallint not null check (term between 1 and 4),
  week smallint not null check (week between 1 and 14),
  topic text not null check (length(trim(topic)) between 1 and 160),
  aim text not null default '' check (length(aim) <= 500),
  prepare text not null default '' check (length(prepare) <= 1000),
  steps text not null default '' check (length(steps) <= 3000),
  done boolean not null default false,
  unique (class_id, subject, term, week),
  foreign key (class_id, school_id) references public.classes(id, school_id) on delete cascade
);

-- Learner support, following the steps of the SIAS policy: 1 teacher and parent, 2 school support team, 3 district
create table public.support_plans (
  id uuid primary key default gen_random_uuid(),
  learner_id uuid not null, school_id uuid not null,
  strengths text not null check (length(trim(strengths)) between 1 and 1000),
  barrier text not null check (length(trim(barrier)) between 1 and 1000),
  support text not null check (length(trim(support)) between 1 and 1000),
  review_on date not null,
  step smallint not null default 1 check (step between 1 and 3),
  closed boolean not null default false,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade
);
create index on public.support_plans(learner_id);
create index on public.support_plans(school_id);
create unique index one_open_plan on public.support_plans(learner_id) where not closed;
create table public.support_notes (
  id uuid primary key default gen_random_uuid(),
  plan_id uuid not null references public.support_plans(id) on delete cascade,
  note text not null check (length(trim(note)) between 1 and 1000),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index on public.support_notes(plan_id);

-- A parent writes to the class teacher or the principal, and they answer
create table public.threads (
  id uuid primary key default gen_random_uuid(),
  learner_id uuid not null, school_id uuid not null,
  reader text not null check (reader in ('teacher','principal')),
  topic text not null check (length(trim(topic)) between 1 and 120),
  resolved boolean not null default false,
  created_by uuid default auth.uid() references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade
);
create index on public.threads(learner_id);
create index on public.threads(school_id);
create index on public.threads(created_by);
create table public.thread_messages (
  id uuid primary key default gen_random_uuid(),
  thread_id uuid not null references public.threads(id) on delete cascade,
  from_school boolean not null,
  body text not null check (length(trim(body)) between 1 and 2000),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index on public.thread_messages(thread_id, created_at);

create table public.slips (
  id uuid primary key default gen_random_uuid(),
  class_id uuid not null, school_id uuid not null,
  title text not null check (length(trim(title)) between 1 and 120),
  day date not null,
  details text not null default '' check (length(details) <= 2000),
  cost numeric(8,2) not null default 0 check (cost >= 0),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  foreign key (class_id, school_id) references public.classes(id, school_id) on delete cascade
);
create index on public.slips(class_id, day);
create table public.slip_signs (
  slip_id uuid not null references public.slips(id) on delete cascade,
  learner_id uuid not null references public.learners(id) on delete cascade,
  signed_name text not null check (length(trim(signed_name)) between 1 and 120),
  medical text not null default '' check (length(medical) <= 500),
  signed_by uuid default auth.uid(), signed_at timestamptz not null default now(),
  primary key (slip_id, learner_id)
);
create index on public.slip_signs(learner_id);

-- ---------- Checks ----------
-- Support plans are for the few people who help: whoever started it, the class teacher and the principal
create function private.runs_support(p_plan uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.support_plans p where p.id = p_plan and (private.is_class_teacher_of(p.learner_id) or private.has_role(p.school_id, 'principal')
    or (p.created_by = (select auth.uid()) and private.is_staff_for(p.learner_id))))
$$;
create function private.sees_support(p_plan uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.runs_support(p_plan) or exists (select 1 from public.support_plans p where p.id = p_plan and private.is_guardian(p.learner_id))
$$;
create function private.answers_thread(p_thread uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.threads t where t.id = p_thread
    and case t.reader when 'teacher' then private.is_class_teacher_of(t.learner_id) else private.has_role(t.school_id, 'principal') end)
$$;
-- Only the parent who wrote, not the other parent
create function private.asked_thread(p_thread uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.threads t where t.id = p_thread and t.created_by = (select auth.uid()) and private.is_guardian(t.learner_id))
$$;
create function private.slip_for(p_slip uuid, p_learner uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.slips s join public.enrolments e on e.class_id = s.class_id and e.left_on is null where s.id = p_slip and e.learner_id = p_learner
    and s.day >= (now() at time zone 'Africa/Johannesburg')::date)
$$;
create function private.slip_unsigned(p_slip uuid) returns boolean
language sql stable security definer set search_path = '' as $$ select not exists (select 1 from public.slip_signs where slip_id = p_slip) $$;

-- The first step belongs to the teacher. Only the principal sends a case to the district.
create function private.support_rules() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if current_user <> 'authenticated' then return new; end if;
  if new.step <> old.step and (new.step <> old.step + 1 or (new.step = 3 and not private.has_role(new.school_id, 'principal'))) then
    raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  return new;
end $$;
create trigger support_rules before update on public.support_plans for each row execute function private.support_rules();

do $$ declare t text; begin
  foreach t in array array['lesson_plans','support_plans','support_notes','threads','thread_messages','slips','slip_signs'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
  foreach t in array array['support_plans','slips'] loop
    execute format('create trigger audit after insert or update or delete on public.%I for each row execute function private.audit()', t);
  end loop;
end $$;

-- ---------- What each person may send ----------
grant insert, update, delete on public.lesson_plans to authenticated;
grant insert (learner_id, school_id, strengths, barrier, support, review_on), update (support, review_on, step, closed) on public.support_plans to authenticated;
grant insert (plan_id, note) on public.support_notes to authenticated;
grant insert (id, learner_id, school_id, reader, topic), update (resolved) on public.threads to authenticated;
grant insert (thread_id, from_school, body) on public.thread_messages to authenticated;
grant insert (class_id, school_id, title, day, details, cost), delete on public.slips to authenticated;
grant insert (slip_id, learner_id, signed_name, medical), delete on public.slip_signs to authenticated;
revoke all on function private.runs_support(uuid), private.sees_support(uuid), private.answers_thread(uuid), private.asked_thread(uuid), private.slip_for(uuid, uuid), private.slip_unsigned(uuid), private.support_rules() from public;
grant execute on function private.runs_support(uuid), private.sees_support(uuid), private.answers_thread(uuid), private.asked_thread(uuid), private.slip_for(uuid, uuid), private.slip_unsigned(uuid) to authenticated;

-- ---------- Rules ----------
create policy read_plan on public.lesson_plans for select to authenticated using (private.runs_class(class_id) or private.teaches(class_id, subject));
create policy add_plan on public.lesson_plans for insert to authenticated with check (private.runs_class(class_id) or private.teaches(class_id, subject));
create policy edit_plan on public.lesson_plans for update to authenticated using (private.runs_class(class_id) or private.teaches(class_id, subject)) with check (private.runs_class(class_id) or private.teaches(class_id, subject));
create policy drop_plan on public.lesson_plans for delete to authenticated using (private.runs_class(class_id) or private.teaches(class_id, subject));

-- The direct check on created_by lets a teacher get a new plan back in the same request
create policy read_support on public.support_plans for select to authenticated using (private.is_guardian(learner_id) or private.is_class_teacher_of(learner_id) or private.has_role(school_id, 'principal')
  or (created_by = (select auth.uid()) and private.is_staff_for(learner_id)));
create policy add_support on public.support_plans for insert to authenticated with check (private.is_staff_for(learner_id));
create policy edit_support on public.support_plans for update to authenticated using (private.runs_support(id)) with check (private.runs_support(id));
create policy read_support_note on public.support_notes for select to authenticated using (private.sees_support(plan_id));
create policy add_support_note on public.support_notes for insert to authenticated with check (private.runs_support(plan_id));

create policy read_thread on public.threads for select to authenticated using ((created_by = (select auth.uid()) and private.is_guardian(learner_id)) or private.answers_thread(id));
create policy add_thread on public.threads for insert to authenticated with check (private.is_guardian(learner_id));
create policy edit_thread on public.threads for update to authenticated using (private.answers_thread(id)) with check (private.answers_thread(id));
create policy read_message on public.thread_messages for select to authenticated using (private.asked_thread(thread_id) or private.answers_thread(thread_id));
create policy add_message on public.thread_messages for insert to authenticated with check (case when from_school then private.answers_thread(thread_id) else private.asked_thread(thread_id) end);

create policy read_slip on public.slips for select to authenticated using (private.runs_class(class_id) or private.teaches(class_id) or private.family_in_class(class_id));
create policy add_slip on public.slips for insert to authenticated with check (private.runs_class(class_id) or private.teaches(class_id));
create policy drop_slip on public.slips for delete to authenticated using ((private.runs_class(class_id) or (created_by = (select auth.uid()) and private.teaches(class_id))) and private.slip_unsigned(id));
-- Medical notes: the parents, the principal and the learner's teachers
create policy read_sign on public.slip_signs for select to authenticated using (private.is_family(learner_id) or private.is_staff_for(learner_id));
create policy add_sign on public.slip_signs for insert to authenticated with check (private.is_guardian(learner_id) and private.slip_for(slip_id, learner_id));
create policy drop_sign on public.slip_signs for delete to authenticated using (signed_by = (select auth.uid()) and private.is_guardian(learner_id) and private.slip_for(slip_id, learner_id));

-- ---------- Pictures of a class ----------
-- Every learner with the average for each term. A subject teacher gets only the subjects whose marks they may read.
create function private.class_overview(p_class uuid) returns jsonb
language sql stable security definer set search_path = '' as $$
  with xs as materialized (
    select x.id, x.weight, x.term, x.subject from public.assessments x where x.class_id = p_class and (private.runs_class(p_class) or private.teaches(p_class, x.subject, true))
  ), att as (
    select a.learner_id, count(*) n, 100.0 * count(*) filter (where a.status <> 'absent') / count(*) p
    from public.attendance a where a.class_id = p_class and a.day > (now() at time zone 'Africa/Johannesburg')::date - 30 group by a.learner_id
  ), mk as materialized (
    select m.learner_id, xs.term, xs.subject, m.mark * xs.weight w, xs.weight from public.marks m join xs on xs.id = m.assessment_id where m.mark is not null
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', l.id, 'name', l.first_name || ' ' || l.last_name,
    'attendance', case when att.n >= 5 then round(att.p) end,
    'average', (select round(sum(w) / sum(weight)) from mk where mk.learner_id = l.id),
    'terms', (select coalesce(jsonb_object_agg(term, a), '{}') from (select term, round(sum(w) / sum(weight)) a from mk where mk.learner_id = l.id group by term) t),
    'subjects', (select coalesce(jsonb_object_agg(subject, a), '{}') from (select subject, round(sum(w) / sum(weight)) a from mk where mk.learner_id = l.id group by subject) t)
  ) order by l.last_name, l.first_name), '[]')
  from public.enrolments e join public.learners l on l.id = e.learner_id left join att on att.learner_id = l.id
  where e.class_id = p_class and e.left_on is null and (private.runs_class(p_class) or private.teaches(p_class))
$$;

-- Class averages for the report card. Left out for very small groups, so nobody can work out one child's mark.
create function private.class_averages(p_class uuid, p_term int) returns table (subject text, average numeric)
language sql stable security definer set search_path = '' as $$
  select s.subject, round(avg(s.a)) from (
    select x.subject, m.learner_id, sum(m.mark * x.weight) / sum(x.weight) a from public.marks m join public.assessments x on x.id = m.assessment_id
    where x.class_id = p_class and x.term = p_term and x.released and m.mark is not null
      and (private.family_in_class(p_class) or private.runs_class(p_class) or private.teaches(p_class)) group by x.subject, m.learner_id) s
  group by s.subject having count(*) >= 5
$$;

-- Which teams the learners of a class are in, for their teachers
create function private.class_teams(p_class uuid) returns table (team text, practice text, learner_id uuid, name text)
language sql stable security definer set search_path = '' as $$
  select t.name, t.practice, l.id, l.first_name || ' ' || l.last_name from public.enrolments e
  join public.team_members m on m.learner_id = e.learner_id join public.teams t on t.id = m.team_id join public.learners l on l.id = e.learner_id
  where e.class_id = p_class and e.left_on is null and (private.runs_class(p_class) or private.teaches(p_class)) order by t.name, l.last_name, l.first_name
$$;

create function public.class_overview(p_class uuid) returns jsonb language sql stable security invoker set search_path = '' as $$ select private.class_overview(p_class) $$;
create function public.class_averages(p_class uuid, p_term int) returns table (subject text, average numeric) language sql stable security invoker set search_path = '' as $$ select * from private.class_averages(p_class, p_term) $$;
create function public.class_teams(p_class uuid) returns table (team text, practice text, learner_id uuid, name text) language sql stable security invoker set search_path = '' as $$ select * from private.class_teams(p_class) $$;
revoke all on function private.class_overview(uuid), private.class_averages(uuid, int), private.class_teams(uuid), public.class_overview(uuid), public.class_averages(uuid, int), public.class_teams(uuid) from public, anon, authenticated;
grant execute on function private.class_overview(uuid), private.class_averages(uuid, int), private.class_teams(uuid), public.class_overview(uuid), public.class_averages(uuid, int), public.class_teams(uuid) to authenticated;

-- ---------- Visitors: something to see on every new page ----------
create function private.fill_trial_teacher(s uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); day0 date := (now() at time zone 'Africa/Johannesburg')::date; tm int := least(4, (extract(month from day0)::int + 2) / 3);
  c9 uuid; c12 uuid; thabo uuid; bongani uuid; p uuid := gen_random_uuid(); th uuid := gen_random_uuid(); sl uuid := gen_random_uuid();
begin
  select id into c9 from public.classes where school_id = s and grade = 9;
  select id into c12 from public.classes where school_id = s and grade = 12;
  select id into thabo from public.learners where school_id = s and admission_no = '1';
  select id into bongani from public.learners where school_id = s and admission_no = '3';
  insert into public.lesson_plans(class_id, school_id, subject, term, week, topic, done)
    select c9, s, 'Mathematics', tm, n, t, n < 6 from unnest(array['Number patterns','Functions and relationships','Algebraic expressions','Factorising','Algebraic equations','Graphs: gradient and intercepts','Drawing straight-line graphs','Surface area and volume','Transformations','Revision and test']) with ordinality x(t, n)
    union all select c12, s, 'Mathematics', tm, n, t, n < 5 from unnest(array['Counting principle','Probability with counting','Regression and correlation','Euclidean geometry revision','Trigonometry revision','Calculus: optimisation','Finance revision','Paper 1 preparation','Paper 2 preparation','Trial exam']) with ordinality x(t, n);
  update public.lesson_plans set aim = 'Learners find the gradient and intercepts of a straight line from its graph and its equation.', prepare = E'Graph paper for 8 learners\nSet of straight-line cards\nRulers',
    steps = E'Warm-up: plot three points (5 min)\nTeach gradient as rise over run (15 min)\nPairs match cards to equations (15 min)\nExit question (10 min)' where class_id = c9 and week = 6;
  insert into public.support_plans(id, learner_id, school_id, strengths, barrier, support, review_on, created_by) values
    (p, bongani, s, 'Works well with his hands and helps others in practical tasks.', 'Reads slowly, so he does not finish written tests.', 'Extra time in tests, and questions read aloud when he asks.', day0 + 21, me);
  insert into public.support_notes(plan_id, note, created_by) values (p, 'Spoke to his parent. We agreed on extra time for the next test.', me);
  insert into public.threads(id, learner_id, school_id, reader, topic, created_by) values (th, thabo, s, 'teacher', 'Extra lessons in Mathematics', me);
  insert into public.thread_messages(thread_id, from_school, body, created_by) values (th, false, 'Good day. Is there an extra class that Thabo can join before the test?', me);
  insert into public.slips(id, class_id, school_id, title, day, details, cost, created_by) values (sl, c9, s, 'Science centre outing', day0 + 14, 'The bus leaves at 07:30 and is back at 15:00. Bring lunch and a hat.', 80, me);
  insert into public.slip_signs(slip_id, learner_id, signed_name, medical, signed_by) select sl, id, 'Parent of ' || first_name, case when admission_no = '4' then 'Carries an asthma pump' else '' end, null
    from public.learners where school_id = s and admission_no in ('2','4','6','8');
  insert into public.awards(learner_id, school_id, kind, title, grade, day) select id, s, 'concern', 'Has not handed in homework twice this week', 9, day0 - 2 from public.learners where school_id = s and admission_no = '5';
end $$;

create or replace function private.start_trial() returns void
language plpgsql security definer set search_path = '' as $$
declare had boolean := exists (select 1 from private.trials where user_id = auth.uid()); s uuid;
begin
  perform private.start_trial_base(); -- also decides whether this person may have a pretend school
  if had then return; end if;
  select m.school_id into s from public.memberships m where m.user_id = auth.uid() and m.role = 'principal';
  perform private.fill_trial(s); perform private.fill_trial_teacher(s);
end $$;
revoke all on function private.fill_trial_teacher(uuid) from public, anon, authenticated;
