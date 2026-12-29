-- The remaining portals: principal tools, homework, timetable, notices, absence notes, sport,
-- career guidance, district view, Umkhondo admin and invitation codes.
-- As before, every rule about who may see or change something is here, not in the browser.

-- ---------- People and places ----------
create table public.districts (id uuid primary key default gen_random_uuid(), name text not null check (length(trim(name)) between 1 and 120));
alter table public.schools add column district_id uuid references public.districts(id);
create index on public.schools(district_id);

alter table public.memberships drop constraint memberships_role_check;
alter table public.memberships add constraint memberships_role_check check (role in ('principal','teacher','coach','adviser'));

create table public.district_officials (
  district_id uuid not null references public.districts(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  active boolean not null default true,
  primary key (district_id, user_id)
);
create index on public.district_officials(user_id);

-- district_id empty: runs the whole platform. Filled in: only that district (used for visitors).
create table public.platform_admins (
  user_id uuid primary key references public.profiles(id) on delete cascade,
  district_id uuid references public.districts(id) on delete cascade
);
create index on public.platform_admins(district_id);

-- A visitor now gets a small district with several schools.
alter table private.trials drop constraint trials_user_id_key;
alter table private.trials add column district_id uuid;
create index on private.trials(user_id);
create index on private.trials(district_id);

-- ---------- Checks ----------
create function private.strong() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(auth.jwt()->>'aal', '') = 'aal2' or not coalesce((select second_step from private.settings), true)
$$;
create or replace function private.has_role(p_school uuid, p_role text) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.strong() and exists (
    select 1 from public.memberships m join public.schools s on s.id = m.school_id
    where m.school_id = p_school and m.user_id = (select auth.uid()) and m.role = p_role and m.active and s.active)
$$;
create function private.works_at(p_school uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.strong() and exists (
    select 1 from public.memberships m join public.schools s on s.id = m.school_id
    where m.school_id = p_school and m.user_id = (select auth.uid()) and m.active and s.active)
$$;
create function private.is_official(p_district uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.strong() and exists (select 1 from public.district_officials o
    where o.district_id = p_district and o.user_id = (select auth.uid()) and o.active)
$$;
create function private.is_admin_for(p_district uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.strong() and exists (select 1 from public.platform_admins a
    where a.user_id = (select auth.uid()) and (a.district_id is null or a.district_id = p_district))
$$;
create function private.school_in(p_school uuid, p_district uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.schools where id = p_school and district_id = p_district)
$$;
create function private.family_at(p_school uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.learners l where l.school_id = p_school and private.is_family(l.id)
    and (l.user_id = (select auth.uid()) or l.id in (select learner_id from public.guardians where user_id = (select auth.uid()))))
$$;
create function private.is_guardian(p_learner uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.is_family(p_learner) and exists (select 1 from public.guardians where learner_id = p_learner and user_id = (select auth.uid()))
$$;

-- ---------- Tables ----------
create table public.homework (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null, class_id uuid not null,
  subject text not null check (length(subject) between 1 and 60),
  title text not null check (length(trim(title)) between 1 and 120),
  details text not null default '' check (length(details) <= 2000),
  due date not null,
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  foreign key (class_id, school_id) references public.classes(id, school_id) on delete cascade
);
create index on public.homework(class_id, due);

create table public.notices (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id) on delete cascade,
  class_id uuid, -- empty: the whole school
  title text not null check (length(trim(title)) between 1 and 120),
  body text not null default '' check (length(body) <= 2000),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  foreign key (class_id, school_id) references public.classes(id, school_id) on delete cascade
);
create index on public.notices(school_id, created_at desc);
create index on public.notices(class_id);

create table public.timetable (
  class_id uuid not null, school_id uuid not null,
  weekday smallint not null check (weekday between 1 and 5),
  period smallint not null check (period between 1 and 8),
  subject text not null default '' check (length(subject) <= 60), -- blank: free
  primary key (class_id, weekday, period),
  foreign key (class_id, school_id) references public.classes(id, school_id) on delete cascade
);

create table public.absence_notes (
  id uuid primary key default gen_random_uuid(),
  learner_id uuid not null, school_id uuid not null,
  from_day date not null, to_day date not null check (to_day between from_day and from_day + 60),
  reason text not null check (length(trim(reason)) between 1 and 300),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade
);
create index on public.absence_notes(learner_id, from_day);

create table public.teams (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id) on delete cascade,
  coach_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 80),
  practice text not null default '' check (length(practice) <= 120),
  unique (id, school_id)
);
create index on public.teams(school_id);
create index on public.teams(coach_id);
create table public.team_members (
  team_id uuid not null, learner_id uuid not null, school_id uuid not null,
  primary key (team_id, learner_id),
  foreign key (team_id, school_id) references public.teams(id, school_id) on delete cascade,
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade
);
create index on public.team_members(learner_id);
create table public.team_events (
  id uuid primary key default gen_random_uuid(),
  team_id uuid not null, school_id uuid not null,
  kind text not null check (kind in ('practice','match')),
  day date not null,
  note text not null default '' check (length(note) <= 120),
  result text not null default '' check (length(result) <= 60),
  unique (id, team_id),
  foreign key (team_id, school_id) references public.teams(id, school_id) on delete cascade
);
create index on public.team_events(team_id, day);
create table public.team_attendance (
  event_id uuid not null, team_id uuid not null, learner_id uuid not null,
  came boolean not null,
  primary key (event_id, learner_id),
  foreign key (event_id, team_id) references public.team_events(id, team_id) on delete cascade,
  foreign key (team_id, learner_id) references public.team_members(team_id, learner_id) on delete cascade
);
create index on public.team_attendance(team_id, learner_id);

create table public.questions (
  id uuid primary key default gen_random_uuid(),
  learner_id uuid not null, school_id uuid not null,
  question text not null check (length(trim(question)) between 1 and 1000),
  asked_by uuid default auth.uid(), asked_at timestamptz not null default now(),
  answer text check (length(answer) <= 2000), answered_by uuid, answered_at timestamptz,
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade
);
create index on public.questions(school_id, asked_at desc);
create index on public.questions(learner_id);
create table public.applications (
  id uuid primary key default gen_random_uuid(),
  learner_id uuid not null, school_id uuid not null,
  place text not null check (length(trim(place)) between 1 and 120),
  course text not null check (length(trim(course)) between 1 and 120),
  closes_on date,
  status text not null default 'planning' check (status in ('planning','sent','accepted','declined')),
  advice text not null default '' check (length(advice) <= 1000),
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade
);
create index on public.applications(school_id);
create index on public.applications(learner_id);

create table public.district_actions (
  id uuid primary key default gen_random_uuid(),
  district_id uuid not null references public.districts(id) on delete cascade,
  school_id uuid not null references public.schools(id) on delete cascade,
  title text not null check (length(trim(title)) between 1 and 200),
  person text not null default '' check (length(person) <= 80),
  due date not null,
  done_on date,
  outcome text not null default '' check (length(outcome) <= 500),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index on public.district_actions(district_id);
create index on public.district_actions(school_id);

-- Invitation codes. Only a fingerprint is kept, so nobody can read a code back from the database.
create table private.join_codes (
  fingerprint text primary key,
  kind text not null check (kind in ('principal','teacher','coach','adviser','parent','learner','official')),
  school_id uuid references public.schools(id) on delete cascade,
  learner_id uuid references public.learners(id) on delete cascade,
  district_id uuid references public.districts(id) on delete cascade,
  created_by uuid, expires_at timestamptz not null default now() + interval '14 days',
  used_by uuid, used_at timestamptz,
  check (case when kind = 'official' then district_id is not null
              when kind in ('parent','learner') then learner_id is not null and school_id is not null
              else school_id is not null end)
);
create index on private.join_codes(school_id);
create index on private.join_codes(learner_id);
create index on private.join_codes(district_id);
alter table private.join_codes enable row level security;
revoke all on private.join_codes from public, anon, authenticated;

-- ---------- More checks ----------
create function private.runs_team(p_team uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.teams t where t.id = p_team and t.coach_id = (select auth.uid()) and private.has_role(t.school_id, 'coach'))
$$;
create function private.sees_team(p_team uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.runs_team(p_team)
    or exists (select 1 from public.teams t where t.id = p_team and private.has_role(t.school_id, 'principal'))
    or exists (select 1 from public.team_members m where m.team_id = p_team and private.is_family(m.learner_id))
$$;
create function private.coaches(p_learner uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.team_members m where m.learner_id = p_learner and private.runs_team(m.team_id))
$$;
-- An adviser sees only learners who asked something or shared an application.
create function private.advises(p_learner uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.learners l where l.id = p_learner and private.has_role(l.school_id, 'adviser')
    and (exists (select 1 from public.questions q where q.learner_id = l.id) or exists (select 1 from public.applications a where a.learner_id = l.id)))
$$;

create function private.stamp_answer() returns trigger
language plpgsql security definer set search_path = '' as $$
begin new.answered_by := auth.uid(); new.answered_at := now(); return new; end $$;
create trigger stamp_answer before update on public.questions for each row execute function private.stamp_answer();

create or replace function private.audit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  o jsonb := case when tg_op <> 'INSERT' then to_jsonb(old) end;
  n jsonb := case when tg_op <> 'DELETE' then to_jsonb(new) end;
  r jsonb := coalesce(n, o);
  v_learner uuid := case when tg_table_name = 'learners' then (r->>'id')::uuid else (r->>'learner_id')::uuid end;
  v_school uuid := case when tg_table_name = 'schools' then (r->>'id')::uuid else (r->>'school_id')::uuid end;
begin
  if tg_op = 'UPDATE' and o - 'recorded_at' - 'recorded_by' = n - 'recorded_at' - 'recorded_by' then return null; end if;
  if v_school is null and r ? 'class_id' then
    select c.school_id into v_school from public.classes c where c.id = (r->>'class_id')::uuid;
  end if;
  if v_school is null and v_learner is not null then
    select l.school_id into v_school from public.learners l where l.id = v_learner;
  end if;
  if exists (select 1 from private.trials t where t.school_id = v_school or t.district_id = (r->>'district_id')::uuid) then return null; end if;
  insert into public.audit_log(actor, school_id, learner_id, action, table_name, old_row, new_row)
  values (auth.uid(), v_school, v_learner, lower(tg_op), tg_table_name, o, n);
  return null;
end $$;

do $$ declare t text; begin
  foreach t in array array['districts','district_officials','platform_admins','homework','notices','timetable','absence_notes','teams','team_members','team_events','team_attendance','questions','applications','district_actions'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
  foreach t in array array['district_officials','platform_admins','homework','notices','timetable','absence_notes','teams','team_members','team_events','questions','applications','district_actions'] loop
    execute format('create trigger audit after insert or update or delete on public.%I for each row execute function private.audit()', t);
  end loop;
end $$;

-- Only the columns a person may fill in. Who wrote it and when is set by the database.
grant insert (school_id, class_id, subject, title, details, due), delete on public.homework to authenticated;
grant insert (school_id, class_id, title, body), delete on public.notices to authenticated;
grant insert, update on public.timetable to authenticated;
grant insert (learner_id, school_id, from_day, to_day, reason), delete on public.absence_notes to authenticated;
grant insert (school_id, name, practice), update (name, practice), delete on public.teams to authenticated;
grant insert, delete on public.team_members to authenticated;
grant insert (team_id, school_id, kind, day, note), update (result), delete on public.team_events to authenticated;
grant insert, update on public.team_attendance to authenticated;
grant insert (learner_id, school_id, question), update (answer) on public.questions to authenticated;
grant insert (learner_id, school_id, place, course, closes_on), update (status), delete on public.applications to authenticated;
grant insert (district_id, school_id, title, person, due), update (done_on, outcome) on public.district_actions to authenticated;

revoke all on all functions in schema private from public;
grant execute on function private.strong(), private.works_at(uuid), private.is_official(uuid), private.is_admin_for(uuid), private.school_in(uuid, uuid),
  private.family_at(uuid), private.is_guardian(uuid), private.runs_team(uuid), private.sees_team(uuid), private.coaches(uuid), private.advises(uuid) to authenticated;

-- ---------- Rules ----------
drop policy read_own_school on public.schools;
create policy read_own_school on public.schools for select to authenticated using (
  private.works_at(id) or private.family_at(id) or private.is_official(district_id) or private.is_admin_for(district_id));
drop policy read_learner on public.learners;
create policy read_learner on public.learners for select to authenticated using (
  private.has_role(school_id, 'principal') or private.is_family(id) or private.is_staff_for(id) or private.coaches(id) or private.advises(id));

create policy read_district on public.districts for select to authenticated using (private.is_official(id) or private.is_admin_for(id));
create policy read_official on public.district_officials for select to authenticated using (user_id = (select auth.uid()) or private.is_admin_for(district_id));
create policy read_admin on public.platform_admins for select to authenticated using (user_id = (select auth.uid()));

create policy read_homework on public.homework for select to authenticated using (private.runs_class(class_id) or private.teaches(class_id) or private.family_in_class(class_id));
create policy add_homework on public.homework for insert to authenticated with check (private.runs_class(class_id) or private.teaches(class_id, subject));
create policy drop_homework on public.homework for delete to authenticated using (private.runs_class(class_id) or private.teaches(class_id, subject));

create policy read_notice on public.notices for select to authenticated using (
  private.works_at(school_id) or case when class_id is null then private.family_at(school_id) else private.family_in_class(class_id) end);
create policy add_notice on public.notices for insert to authenticated with check (
  private.has_role(school_id, 'principal') or (class_id is not null and private.teaches(class_id)));
create policy drop_notice on public.notices for delete to authenticated using (
  private.has_role(school_id, 'principal') or (created_by = (select auth.uid()) and private.works_at(school_id)));

create policy read_timetable on public.timetable for select to authenticated using (private.runs_class(class_id) or private.teaches(class_id) or private.family_in_class(class_id));
create policy add_timetable on public.timetable for insert to authenticated with check (private.runs_class(class_id));
create policy edit_timetable on public.timetable for update to authenticated using (private.runs_class(class_id)) with check (private.runs_class(class_id));

create policy read_absence on public.absence_notes for select to authenticated using (private.is_family(learner_id) or private.is_staff_for(learner_id));
create policy add_absence on public.absence_notes for insert to authenticated with check (private.is_guardian(learner_id));
create policy drop_absence on public.absence_notes for delete to authenticated using (created_by = (select auth.uid()) and private.is_guardian(learner_id));

-- The direct coach check lets a coach get a new team back in the same request.
create policy read_team on public.teams for select to authenticated using ((coach_id = (select auth.uid()) and private.has_role(school_id, 'coach')) or private.sees_team(id));
create policy add_team on public.teams for insert to authenticated with check (coach_id = (select auth.uid()) and private.has_role(school_id, 'coach'));
create policy edit_team on public.teams for update to authenticated using (private.runs_team(id)) with check (private.runs_team(id));
create policy drop_team on public.teams for delete to authenticated using (private.runs_team(id));
create policy read_member on public.team_members for select to authenticated using (private.runs_team(team_id) or private.has_role(school_id, 'principal') or private.is_family(learner_id));
create policy add_member on public.team_members for insert to authenticated with check (private.runs_team(team_id));
create policy drop_member on public.team_members for delete to authenticated using (private.runs_team(team_id));
create policy read_event on public.team_events for select to authenticated using (private.sees_team(team_id));
create policy add_event on public.team_events for insert to authenticated with check (private.runs_team(team_id));
create policy edit_event on public.team_events for update to authenticated using (private.runs_team(team_id)) with check (private.runs_team(team_id));
create policy drop_event on public.team_events for delete to authenticated using (private.runs_team(team_id));
create policy read_came on public.team_attendance for select to authenticated using (private.runs_team(team_id) or private.is_family(learner_id));
create policy add_came on public.team_attendance for insert to authenticated with check (private.runs_team(team_id));
create policy edit_came on public.team_attendance for update to authenticated using (private.runs_team(team_id)) with check (private.runs_team(team_id));

create policy read_question on public.questions for select to authenticated using (private.is_family(learner_id) or private.has_role(school_id, 'adviser'));
create policy ask_question on public.questions for insert to authenticated with check (private.is_family(learner_id));
create policy answer_question on public.questions for update to authenticated using (private.has_role(school_id, 'adviser')) with check (private.has_role(school_id, 'adviser'));
create policy read_application on public.applications for select to authenticated using (private.is_family(learner_id) or private.has_role(school_id, 'adviser'));
create policy add_application on public.applications for insert to authenticated with check (private.is_family(learner_id));
create policy edit_application on public.applications for update to authenticated using (private.is_family(learner_id)) with check (private.is_family(learner_id));
create policy drop_application on public.applications for delete to authenticated using (private.is_family(learner_id));

create policy read_action on public.district_actions for select to authenticated using (private.is_official(district_id) or private.has_role(school_id, 'principal'));
create policy add_action on public.district_actions for insert to authenticated with check (private.is_official(district_id) and private.school_in(school_id, district_id));
create policy edit_action on public.district_actions for update to authenticated using (private.is_official(district_id) or private.has_role(school_id, 'principal'))
  with check (private.is_official(district_id) or private.has_role(school_id, 'principal'));

-- ---------- Steps that must happen together ----------
-- These two run with the caller's own rights, so the rules above still decide.
create function public.add_learner(p_class uuid, p_admission_no text, p_first text, p_last text) returns uuid
language plpgsql security invoker set search_path = '' as $$
declare v_school uuid; v_id uuid := gen_random_uuid();
begin
  select school_id into v_school from public.classes where id = p_class;
  insert into public.learners(id, school_id, admission_no, first_name, last_name) values (v_id, v_school, trim(p_admission_no), trim(p_first), trim(p_last));
  insert into public.enrolments(learner_id, class_id, school_id, joined_on) values (v_id, p_class, v_school, (now() at time zone 'Africa/Johannesburg')::date);
  return v_id;
end $$;

-- p_class empty: the learner has left the school. Old registers and marks stay.
create function public.move_learner(p_learner uuid, p_class uuid) returns void
language plpgsql security invoker set search_path = '' as $$
declare v_day date := (now() at time zone 'Africa/Johannesburg')::date; v_school uuid;
begin
  select school_id into v_school from public.learners where id = p_learner;
  if v_school is null or not private.has_role(v_school, 'principal') then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  if exists (select 1 from public.enrolments where learner_id = p_learner and class_id = p_class and left_on is null) then return; end if;
  update public.enrolments set left_on = greatest(joined_on, v_day - 1) where learner_id = p_learner and left_on is null;
  if p_class is not null then
    insert into public.enrolments(learner_id, class_id, school_id, joined_on) values (p_learner, p_class, v_school, v_day)
    on conflict (learner_id, class_id) do update set left_on = null;
  end if;
end $$;

create function private.set_staff(p_school uuid, p_user uuid, p_role text, p_active boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.has_role(p_school, 'principal') or p_user = auth.uid() then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  update public.memberships set active = p_active where school_id = p_school and user_id = p_user and role = p_role;
end $$;

create function private.save_advice(p_application uuid, p_advice text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.applications a set advice = trim(p_advice) where a.id = p_application and private.has_role(a.school_id, 'adviser');
  if not found then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
end $$;

-- Names and classes only, so a coach can pick a team without seeing anything else.
create function private.school_names(p_school uuid) returns table (id uuid, name text, class text)
language sql stable security definer set search_path = '' as $$
  select l.id, l.first_name || ' ' || l.last_name, c.name from public.learners l
  join public.enrolments e on e.learner_id = l.id and e.left_on is null join public.classes c on c.id = e.class_id
  where l.school_id = p_school and (private.has_role(p_school, 'coach') or private.has_role(p_school, 'principal'))
  order by c.grade, c.name, l.last_name, l.first_name
$$;

-- ---------- Totals ----------
create function private.school_summary(p_school uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare d date := (now() at time zone 'Africa/Johannesburg')::date; y int;
begin
  if not private.has_role(p_school, 'principal') then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  select max(year) into y from public.classes where school_id = p_school and year <= extract(year from d);
  return jsonb_build_object(
    'learners', (select count(*) from public.enrolments where school_id = p_school and left_on is null),
    'staff', (select count(distinct user_id) from public.memberships where school_id = p_school and active),
    'notes', (select count(*) from public.absence_notes where school_id = p_school and d between from_day and to_day),
    'attendance', (select round(100.0 * count(*) filter (where a.status <> 'absent') / nullif(count(*), 0)) from public.attendance a join public.classes c on c.id = a.class_id where c.school_id = p_school and a.day > d - 30),
    'classes', (select coalesce(jsonb_agg(x order by x.grade, x.name), '[]') from (
      select c.id, c.name, c.grade,
        (select count(*) from public.enrolments e where e.class_id = c.id and e.left_on is null) learners,
        (select count(*) from public.attendance a where a.class_id = c.id and a.day = d) taken,
        (select count(*) from public.attendance a where a.class_id = c.id and a.day = d and a.status = 'absent') away,
        (select round(100.0 * count(*) filter (where a.status <> 'absent') / nullif(count(*), 0)) from public.attendance a where a.class_id = c.id and a.day > d - 30) attendance
      from public.classes c where c.school_id = p_school and c.year = y) x));
end $$;

-- Totals only: a district official never sees a learner's name. Percentages are left out for very small groups.
create function private.district_summary() returns table (id uuid, district_id uuid, district text, name text, active boolean, learners bigint, attendance numeric, average numeric, classes bigint, taken bigint)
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
  where private.is_official(s.district_id) order by s.name
$$;

create function private.admin_summary() returns table (id uuid, district_id uuid, district text, name text, active boolean, learners bigint, staff bigint, principals bigint)
language sql stable security definer set search_path = '' as $$
  select s.id, s.district_id, d.name, s.name, s.active,
    (select count(*) from public.enrolments e where e.school_id = s.id and e.left_on is null),
    (select count(distinct m.user_id) from public.memberships m where m.school_id = s.id and m.active),
    (select count(*) from public.memberships m where m.school_id = s.id and m.active and m.role = 'principal')
  from public.schools s left join public.districts d on d.id = s.district_id
  where private.is_admin_for(s.district_id)
    -- Visitors' pretend schools show only to that visitor
    and not exists (select 1 from private.trials t where t.school_id = s.id and t.user_id <> (select auth.uid()))
  order by s.name
$$;

create function private.my_districts() returns table (id uuid, name text)
language sql stable security definer set search_path = '' as $$
  select d.id, d.name from public.districts d where private.is_admin_for(d.id)
    and not exists (select 1 from private.trials t where t.district_id = d.id and t.user_id <> (select auth.uid())) order by d.name
$$;

-- ---------- Umkhondo admin ----------
create function private.add_district(p_name text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  if not private.strong() or not exists (select 1 from public.platform_admins where user_id = auth.uid() and district_id is null) then
    raise exception 'Not allowed' using errcode = 'insufficient_privilege', hint = case when exists (select 1 from private.trials where user_id = auth.uid()) then 'pretend' end; end if;
  insert into public.districts(name) values (trim(p_name)) returning id into v;
  return v;
end $$;

create function private.add_school(p_name text, p_district uuid) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := gen_random_uuid(); mine int;
begin
  if not private.is_admin_for(p_district) then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  select count(*) into mine from private.trials where user_id = auth.uid();
  if mine >= 10 then raise exception 'Not allowed' using errcode = 'insufficient_privilege', hint = 'pretend'; end if;
  if mine > 0 then insert into private.trials(school_id, user_id, district_id) values (v, auth.uid(), p_district); end if;
  insert into public.schools(id, name, district_id) values (v, trim(p_name), p_district);
  return v;
end $$;

create function private.set_school_active(p_school uuid, p_active boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.schools s set active = p_active where s.id = p_school and private.is_admin_for(s.district_id);
  if not found then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
end $$;

-- ---------- Invitation codes ----------
create function private.fingerprint(p_code text) returns text
language sql immutable set search_path = '' as $$
  select encode(sha256(convert_to(regexp_replace(upper(p_code), '[^0-9A-F]', '', 'g'), 'UTF8')), 'hex')
$$;

create function private.make_code(p_kind text, p_school uuid, p_learner uuid, p_district uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v_school uuid := p_school; v_code text; ok boolean;
begin
  if p_kind in ('parent','learner') then select school_id into v_school from public.learners where id = p_learner; end if;
  ok := case
    when p_kind = 'official' then private.is_admin_for(p_district)
    when p_kind = 'principal' then private.has_role(v_school, 'principal') or exists (select 1 from public.schools s where s.id = v_school and private.is_admin_for(s.district_id))
    else private.has_role(v_school, 'principal') end;
  if ok is not true then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  if exists (select 1 from private.trials where school_id = v_school or district_id = p_district or user_id = auth.uid()) then
    raise exception 'Nobody can join a pretend school' using errcode = 'P0001', hint = 'pretend'; end if;
  v_code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12));
  insert into private.join_codes(fingerprint, kind, school_id, learner_id, district_id, created_by)
  values (private.fingerprint(v_code), p_kind, case when p_kind <> 'official' then v_school end, case when p_kind in ('parent','learner') then p_learner end, case when p_kind = 'official' then p_district end, auth.uid());
  return substr(v_code, 1, 4) || '-' || substr(v_code, 5, 4) || '-' || substr(v_code, 9, 4);
end $$;

create function private.code_works(p_code text) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from private.join_codes j left join public.schools s on s.id = j.school_id left join public.learners l on l.id = j.learner_id
    where j.fingerprint = private.fingerprint(p_code) and j.used_at is null and j.expires_at > now() and coalesce(s.active, true)
      and not (j.kind = 'learner' and l.user_id is not null))
$$;

create function private.use_code_for(p_code text, p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare j private.join_codes;
begin
  select * into j from private.join_codes where fingerprint = private.fingerprint(p_code) for update;
  if not private.code_works(p_code) then raise exception 'This code does not work' using errcode = 'P0001', hint = 'bad_code'; end if;
  if j.kind = 'official' then
    insert into public.district_officials(district_id, user_id) values (j.district_id, p_user) on conflict (district_id, user_id) do update set active = true;
  elsif j.kind = 'parent' then
    insert into public.guardians(learner_id, user_id) values (j.learner_id, p_user) on conflict do nothing;
  elsif j.kind = 'learner' then
    if exists (select 1 from public.learners where user_id = p_user) then raise exception 'Already linked' using errcode = 'P0001', hint = 'bad_code'; end if;
    update public.learners set user_id = p_user where id = j.learner_id;
  else
    insert into public.memberships(school_id, user_id, role) values (j.school_id, p_user, j.kind) on conflict (school_id, user_id, role) do update set active = true;
  end if;
  update private.join_codes set used_by = p_user, used_at = now() where fingerprint = j.fingerprint;
end $$;

create function private.use_code(p_code text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if auth.uid() is null or coalesce(auth.jwt()->>'is_anonymous', '') = 'true' then raise exception 'Not allowed' using errcode = 'insufficient_privilege', hint = 'pretend'; end if;
  perform private.use_code_for(p_code, auth.uid());
end $$;

-- ---------- Visitors: a small district with every role ----------
create or replace function private.clear_old_trials() returns void
language plpgsql security definer set search_path = '' as $$
declare t record;
begin
  for t in select school_id, user_id, district_id from private.trials where started_at < now() - interval '1 day' order by started_at limit 60 loop
    delete from public.marks m using public.classes c where c.id = m.class_id and c.school_id = t.school_id;
    delete from public.assessments a using public.classes c where c.id = a.class_id and c.school_id = t.school_id;
    delete from public.attendance a using public.classes c where c.id = a.class_id and c.school_id = t.school_id;
    delete from public.enrolments where school_id = t.school_id;
    delete from public.class_teachers where school_id = t.school_id;
    delete from public.classes where school_id = t.school_id;
    delete from public.learners where school_id = t.school_id;
    delete from public.memberships where school_id = t.school_id;
    delete from public.schools where id = t.school_id;
    delete from auth.users where id = t.user_id and is_anonymous;
    delete from public.districts d where d.id = t.district_id and not exists (select 1 from public.schools s where s.district_id = d.id);
    delete from private.trials where school_id = t.school_id;
  end loop;
end $$;

create or replace function private.start_trial() returns void
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  day0 date := (now() at time zone 'Africa/Johannesburg')::date;
  yr int := extract(year from day0);
  d uuid := gen_random_uuid(); s uuid := gen_random_uuid(); s2 uuid := gen_random_uuid(); s3 uuid := gen_random_uuid();
  c9 uuid := gen_random_uuid(); c12 uuid := gen_random_uuid(); c4 uuid := gen_random_uuid(); c7 uuid := gen_random_uuid();
  a1 uuid := gen_random_uuid(); a2 uuid := gen_random_uuid(); a3 uuid := gen_random_uuid(); tm uuid := gen_random_uuid(); ev uuid := gen_random_uuid();
  thabo uuid; lerato uuid;
begin
  if me is null or coalesce(auth.jwt()->>'is_anonymous', '') <> 'true' or not coalesce((select visitor_trial from private.settings), false) then
    raise exception 'Trying without an account is not open here' using errcode = 'insufficient_privilege';
  end if;
  perform pg_advisory_xact_lock(748211);
  if exists (select 1 from private.trials where user_id = me) then return; end if;
  perform private.clear_old_trials();
  if (select count(distinct user_id) from private.trials) >= 300 then
    raise exception 'Too many visitors right now' using errcode = 'P0001', hint = 'trial_full';
  end if;

  insert into private.trials(school_id, user_id, district_id) values (s, me, d), (s2, me, d), (s3, me, d);
  insert into public.districts(id, name) values (d, 'Umkhondo Valley District');
  insert into public.schools(id, name, district_id) values (s, 'Thornveld Combined School', d), (s2, 'Acacia Primary', d), (s3, 'Riverbend Secondary', d);
  insert into public.memberships(school_id, user_id, role) select s, me, unnest(array['principal','teacher','coach','adviser']);
  insert into public.district_officials(district_id, user_id) values (d, me);
  insert into public.platform_admins(user_id, district_id) values (me, d);

  insert into public.classes(id, school_id, name, grade, year) values (c9, s, '9B', 9, yr), (c12, s, '12A', 12, yr), (c4, s2, '4A', 4, yr), (c7, s3, '10C', 10, yr);
  insert into public.class_teachers(class_id, school_id, user_id, subject, is_class_teacher) values (c9, s, me, 'Mathematics', true), (c12, s, me, 'Mathematics', false);
  insert into public.learners(school_id, admission_no, first_name, last_name) values
    (s,'1','Thabo','Mokoena'),(s,'2','Naledi','Sithole'),(s,'3','Bongani','Cele'),(s,'4','Amahle','Dube'),(s,'5','Ruan','Pretorius'),(s,'6','Fatima','Essop'),(s,'7','Lwazi','Ngcobo'),(s,'8','Mei','Chen'),
    (s,'9','Lerato','Mokoena'),(s,'10','Sipho','Zulu'),(s,'11','Ayanda','Khoza'),(s,'12','Kagiso','Molefe'),(s,'13','Chloé','Fortuin'),(s,'14','Johan','Botha'),(s,'15','Priya','Govender'),(s,'16','Musa','Mthembu'),
    (s2,'1','Themba','Nkosi'),(s2,'2','Emma','Naidoo'),(s2,'3','Zinhle','Mbatha'),(s2,'4','Daniel','Smit'),(s2,'5','Nomvula','Radebe'),(s2,'6','Aiden','Jacobs'),
    (s3,'1','Sibusiso','Shezi'),(s3,'2','Karabo','Tau'),(s3,'3','Imraan','Patel'),(s3,'4','Anja','Venter'),(s3,'5','Nandi','Mabuza'),(s3,'6','Tshepo','Maluleke');
  insert into public.enrolments(learner_id, class_id, school_id, joined_on)
    select id, case when school_id = s2 then c4 when school_id = s3 then c7 when admission_no::int <= 8 then c9 else c12 end, school_id, make_date(yr, 1, 1) from public.learners where school_id in (s, s2, s3);
  select id into thabo from public.learners where school_id = s and admission_no = '1';
  select id into lerato from public.learners where school_id = s and admission_no = '9';
  insert into public.guardians(learner_id, user_id) values (thabo, me);
  update public.learners set user_id = me where id = lerato;

  -- The last two weeks of registers. Today is left for the visitor. Riverbend has more absences, so the district has something to find.
  insert into public.attendance(learner_id, class_id, day, status)
    select l.id, e.class_id, x::date, case when (extract(doy from x)::int + l.admission_no::int * 3) % case when l.school_id = s3 then 4 else 11 end = 0 then 'absent'
      when (extract(doy from x)::int + l.admission_no::int * 3) % 11 = 5 then 'late' else 'present' end
    from public.learners l join public.enrolments e on e.learner_id = l.id, generate_series(greatest(day0 - 14, make_date(yr, 1, 1)), day0 - 1, interval '1 day') x
    where l.school_id in (s, s2, s3) and extract(isodow from x) < 6;
  insert into public.assessments(id, class_id, subject, term, name, weight, released) values
    (a1, c9, 'Mathematics', 1, 'Fractions test', 25, true), (a2, c9, 'Mathematics', 1, 'Algebra assignment', 15, false), (a3, c12, 'Mathematics', 1, 'Calculus test', 30, true);
  insert into public.marks(assessment_id, learner_id, class_id, mark) select a1, l.id, c9, (array[68,81,47,92,55,74,39,86])[admission_no::int] from public.learners l where school_id = s and admission_no::int <= 8;
  insert into public.marks(assessment_id, learner_id, class_id, mark) select a2, l.id, c9, (array[72,78,51,95,60,70,45,90])[admission_no::int] from public.learners l where school_id = s and admission_no::int <= 8;
  insert into public.marks(assessment_id, learner_id, class_id, mark) select a3, l.id, c12, (array[64,55,76,80,53,39,63,72])[admission_no::int - 8] from public.learners l where school_id = s and admission_no::int > 8;
  insert into public.assessments(id, class_id, subject, term, name, weight, released) select md5(c::text)::uuid, c, 'Mathematics', 1, 'Term test', 40, true from unnest(array[c4, c7]) c;
  insert into public.marks(assessment_id, learner_id, class_id, mark) select md5(e.class_id::text)::uuid, e.learner_id, e.class_id, case when e.school_id = s3 then 38 else 62 end + l.admission_no::int * 2
    from public.enrolments e join public.learners l on l.id = e.learner_id where e.school_id in (s2, s3);

  insert into public.timetable(class_id, school_id, weekday, period, subject)
    select c.id, s, w, p, case when c.grade = 9 then (array['Mathematics','isiZulu','English','Natural Sciences','Technology','Social Sciences','Life Orientation'])[1 + (w * 3 + p) % 7]
      else (array['English','Physical Sciences','Mathematics','isiZulu','Life Sciences','Geography','Life Orientation'])[1 + (w * 2 + p) % 7] end
    from public.classes c, generate_series(1, 5) w, generate_series(1, 7) p where c.school_id = s;
  insert into public.homework(school_id, class_id, subject, title, details, due, created_by) values
    (s, c9, 'Mathematics', 'Straight-line graphs', 'Exercise 4, questions 1 to 6. Use graph paper.', day0 + 2, me), (s, c12, 'Mathematics', 'Past paper: calculus', 'Paper 1, question 8.', day0 + 3, me);
  insert into public.notices(school_id, class_id, title, body, created_by) values
    (s, null, 'Parents'' evening', 'Meet the teachers next Thursday from 17:00 to 19:00 in the hall.', me), (s, c9, 'Science outing', 'Please send back the signed form by Friday.', me);
  insert into public.absence_notes(learner_id, school_id, from_day, to_day, reason, created_by) select id, s, day0, day0, 'Dentist in the morning', null from public.learners where school_id = s and admission_no = '6';
  insert into public.teams(id, school_id, coach_id, name, practice) values (tm, s, me, 'Under 15 soccer', 'Tuesdays and Thursdays, 14:30');
  insert into public.team_members(team_id, learner_id, school_id) select tm, id, s from public.learners where school_id = s and admission_no in ('1','3','5','7');
  insert into public.team_events(id, team_id, school_id, kind, day, note, result) values
    (ev, tm, s, 'practice', day0, 'Passing and shooting', ''), (gen_random_uuid(), tm, s, 'match', day0 - 5, 'Riverbend Secondary', 'Won 3-1'), (gen_random_uuid(), tm, s, 'match', day0 + 6, 'Acacia, at home', '');
  insert into public.questions(learner_id, school_id, question, asked_by) values (lerato, s, 'Which marks do I need to study engineering?', me);
  insert into public.applications(learner_id, school_id, place, course, closes_on) values (lerato, s, 'Example University', 'Bachelor of Engineering', day0 + 30);
  insert into public.district_actions(district_id, school_id, title, person, due, created_by) values (d, s3, 'Visit the school about absences', 'Circuit manager', day0 + 7, me);
end $$;

-- ---------- Doors the app may use ----------
create function public.set_staff(p_school uuid, p_user uuid, p_role text, p_active boolean) returns void language sql security invoker set search_path = '' as $$ select private.set_staff(p_school, p_user, p_role, p_active) $$;
create function public.save_advice(p_application uuid, p_advice text) returns void language sql security invoker set search_path = '' as $$ select private.save_advice(p_application, p_advice) $$;
create function public.school_names(p_school uuid) returns table (id uuid, name text, class text) language sql stable security invoker set search_path = '' as $$ select * from private.school_names(p_school) $$;
create function public.school_summary(p_school uuid) returns jsonb language sql stable security invoker set search_path = '' as $$ select private.school_summary(p_school) $$;
create function public.district_summary() returns table (id uuid, district_id uuid, district text, name text, active boolean, learners bigint, attendance numeric, average numeric, classes bigint, taken bigint) language sql stable security invoker set search_path = '' as $$ select * from private.district_summary() $$;
create function public.admin_summary() returns table (id uuid, district_id uuid, district text, name text, active boolean, learners bigint, staff bigint, principals bigint) language sql stable security invoker set search_path = '' as $$ select * from private.admin_summary() $$;
create function public.my_districts() returns table (id uuid, name text) language sql stable security invoker set search_path = '' as $$ select * from private.my_districts() $$;
create function public.add_district(p_name text) returns uuid language sql security invoker set search_path = '' as $$ select private.add_district(p_name) $$;
create function public.add_school(p_name text, p_district uuid) returns uuid language sql security invoker set search_path = '' as $$ select private.add_school(p_name, p_district) $$;
create function public.set_school_active(p_school uuid, p_active boolean) returns void language sql security invoker set search_path = '' as $$ select private.set_school_active(p_school, p_active) $$;
create function public.make_code(p_kind text, p_school uuid default null, p_learner uuid default null, p_district uuid default null) returns text language sql security invoker set search_path = '' as $$ select private.make_code(p_kind, p_school, p_learner, p_district) $$;
create function public.use_code(p_code text) returns void language sql security invoker set search_path = '' as $$ select private.use_code(p_code) $$;
create function public.code_works(p_code text) returns boolean language sql stable security invoker set search_path = '' as $$ select private.code_works(p_code) $$;
create function public.use_code_for(p_code text, p_user uuid) returns void language sql security invoker set search_path = '' as $$ select private.use_code_for(p_code, p_user) $$;

do $$ declare f record; server_only boolean; begin
  for f in select p.oid::regprocedure sig, p.proname, n.nspname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public','private') and p.proname in ('add_learner','move_learner','set_staff','save_advice','school_names','school_summary','district_summary','admin_summary','my_districts',
      'add_district','add_school','set_school_active','make_code','use_code','code_works','use_code_for','fingerprint') loop
    server_only := f.proname in ('code_works','use_code_for','fingerprint'); -- only the server that creates accounts
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    execute format('grant execute on function %s to %s', f.sig, case when server_only then 'service_role' else 'authenticated' end);
  end loop;
end $$;
grant usage on schema private to service_role;
