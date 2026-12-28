-- Umkhondo foundation: schools, people, classes, registers, marks, access rules and audit log.
-- Access is decided here, in the database. The browser is never trusted.

create schema if not exists private;
revoke all on schema private from public;

-- ---------- Tables ----------
create table public.schools (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(trim(name)) > 0),
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default ''
);

-- Staff only. Learners and guardians are linked to a learner instead.
-- Rows are added by the server, never from the browser, so nobody can promote themselves.
create table public.memberships (
  school_id uuid not null references public.schools(id),
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null check (role in ('principal','teacher')),
  active boolean not null default true,
  primary key (school_id, user_id, role)
);
create index on public.memberships(user_id);

create table public.learners (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id),
  user_id uuid unique references public.profiles(id) on delete set null,
  admission_no text not null,
  first_name text not null,
  last_name text not null,
  date_of_birth date,
  unique (school_id, admission_no),
  unique (id, school_id)
);

create table public.guardians (
  learner_id uuid not null references public.learners(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  relationship text not null default 'Parent or guardian',
  primary key (learner_id, user_id)
);
create index on public.guardians(user_id);

create table public.classes (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id),
  name text not null,
  grade smallint not null check (grade between 0 and 12),
  year smallint not null check (year between 2020 and 2100),
  unique (school_id, year, name),
  unique (id, school_id)
);

-- The paired keys make it impossible to mix two schools.
create table public.enrolments (
  learner_id uuid not null,
  class_id uuid not null,
  school_id uuid not null,
  joined_on date not null default current_date,
  left_on date check (left_on >= joined_on),
  primary key (learner_id, class_id),
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade,
  foreign key (class_id, school_id) references public.classes(id, school_id)
);
create index on public.enrolments(class_id);
create unique index one_current_class on public.enrolments(learner_id) where left_on is null;

create table public.class_teachers (
  class_id uuid not null,
  school_id uuid not null,
  user_id uuid not null,
  role text not null default 'teacher' check (role = 'teacher'),
  subject text not null,
  is_class_teacher boolean not null default false,
  primary key (class_id, user_id, subject),
  foreign key (class_id, school_id) references public.classes(id, school_id) on delete cascade,
  foreign key (school_id, user_id, role) references public.memberships(school_id, user_id, role) on delete cascade
);
create index on public.class_teachers(user_id);

create table public.attendance (
  learner_id uuid not null,
  class_id uuid not null,
  day date not null,
  status text not null check (status in ('present','late','absent')),
  recorded_by uuid,
  recorded_at timestamptz not null default now(),
  primary key (learner_id, day),
  foreign key (learner_id, class_id) references public.enrolments(learner_id, class_id) on delete cascade
);
create index on public.attendance(class_id, day);

create table public.assessments (
  id uuid primary key default gen_random_uuid(),
  class_id uuid not null references public.classes(id),
  subject text not null,
  term smallint not null check (term between 1 and 4),
  name text not null,
  weight numeric(5,2) not null check (weight > 0 and weight <= 100),
  released boolean not null default false,
  unique (class_id, subject, term, name),
  unique (id, class_id)
);

create table public.marks (
  assessment_id uuid not null,
  learner_id uuid not null,
  class_id uuid not null,
  mark numeric(5,2) not null check (mark between 0 and 100),
  recorded_by uuid,
  recorded_at timestamptz not null default now(),
  primary key (assessment_id, learner_id),
  foreign key (assessment_id, class_id) references public.assessments(id, class_id),
  foreign key (learner_id, class_id) references public.enrolments(learner_id, class_id) on delete cascade
);
create index on public.marks(learner_id, class_id);

-- No foreign keys: the history stays when a record is removed.
create table public.audit_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  actor uuid,
  school_id uuid,
  learner_id uuid,
  action text not null,
  table_name text not null,
  old_row jsonb,
  new_row jsonb
);
create index on public.audit_log(school_id, at desc);

-- ---------- Who may do what ----------
-- Staff rights need the second sign-in step (aal2).
create function private.has_role(p_school uuid, p_role text) returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce(auth.jwt()->>'aal', '') = 'aal2' and exists (
    select 1 from public.memberships m join public.schools s on s.id = m.school_id
    where m.school_id = p_school and m.user_id = (select auth.uid())
      and m.role = p_role and m.active and s.active)
$$;

create function private.runs_class(p_class uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.classes c where c.id = p_class and private.has_role(c.school_id, 'principal'))
$$;

-- p_subject null: any subject. A class teacher counts only for reading, through p_or_class_teacher.
create function private.teaches(p_class uuid, p_subject text default null, p_or_class_teacher boolean default false) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.class_teachers t
    where t.class_id = p_class and t.user_id = (select auth.uid())
      and (p_subject is null or t.subject = p_subject or (p_or_class_teacher and t.is_class_teacher))
      and private.has_role(t.school_id, 'teacher'))
$$;

create function private.is_family(p_learner uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.learners l join public.schools s on s.id = l.school_id
    where l.id = p_learner and s.active and (l.user_id = (select auth.uid()) or exists (
      select 1 from public.guardians g where g.learner_id = l.id and g.user_id = (select auth.uid()))))
$$;

create function private.is_staff_for(p_learner uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.learners l
    where l.id = p_learner and private.has_role(l.school_id, 'principal'))
  or exists (select 1 from public.enrolments e
    where e.learner_id = p_learner and e.left_on is null and private.teaches(e.class_id))
$$;

create function private.family_in_class(p_class uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.enrolments e where e.class_id = p_class and private.is_family(e.learner_id))
$$;

create function private.assessment_open(p_assessment uuid, p_write boolean) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.assessments a where a.id = p_assessment
    and (private.runs_class(a.class_id) or private.teaches(a.class_id, a.subject, not p_write)))
$$;

create function private.is_released(p_assessment uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.assessments a where a.id = p_assessment and a.released)
$$;

create function private.runs_profile(p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.memberships m where m.user_id = p_user and private.has_role(m.school_id, 'principal'))
  or exists (select 1 from public.guardians g join public.learners l on l.id = g.learner_id
    where g.user_id = p_user and private.has_role(l.school_id, 'principal'))
$$;

-- ---------- Automatic steps ----------
create function private.new_profile() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.profiles(id, full_name) values (new.id, coalesce(new.raw_user_meta_data->>'full_name', ''));
  return new;
end $$;
create trigger umkhondo_new_profile after insert on auth.users for each row execute function private.new_profile();

-- The server, not the browser, says who recorded something and when.
create function private.stamp() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  new.recorded_by := auth.uid();
  new.recorded_at := now();
  return new;
end $$;
create trigger stamp before insert or update on public.attendance for each row execute function private.stamp();
create trigger stamp before insert or update on public.marks for each row execute function private.stamp();

create function private.check_attendance_day() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.day > (now() at time zone 'Africa/Johannesburg')::date then
    raise exception 'A register cannot be taken for a future day' using errcode = 'check_violation';
  end if;
  if not exists (select 1 from public.enrolments e where e.learner_id = new.learner_id and e.class_id = new.class_id
      and new.day >= e.joined_on and (e.left_on is null or new.day <= e.left_on)) then
    raise exception 'The learner was not in this class on that day' using errcode = 'check_violation';
  end if;
  return new;
end $$;
create trigger check_day before insert or update on public.attendance for each row execute function private.check_attendance_day();

create function private.audit() returns trigger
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
  insert into public.audit_log(actor, school_id, learner_id, action, table_name, old_row, new_row)
  values (auth.uid(), v_school, v_learner, lower(tg_op), tg_table_name, o, n);
  return null;
end $$;

create function private.audit_is_final() returns trigger
language plpgsql set search_path = '' as $$
begin
  raise exception 'The audit log cannot be changed' using errcode = 'insufficient_privilege';
end $$;
create trigger no_change before update or delete on public.audit_log for each row execute function private.audit_is_final();
create trigger no_truncate before truncate on public.audit_log for each statement execute function private.audit_is_final();

do $$ declare t text; begin
  foreach t in array array['schools','memberships','learners','guardians','classes','enrolments','class_teachers','attendance','assessments','marks'] loop
    execute format('create trigger audit after insert or update or delete on public.%I for each row execute function private.audit()', t);
  end loop;
end $$;

-- ---------- Lock everything, then open only what is needed ----------
do $$ declare t text; begin
  foreach t in array array['schools','profiles','memberships','learners','guardians','classes','enrolments','class_teachers','attendance','assessments','marks','audit_log'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;
revoke insert, update, delete, truncate on public.audit_log from service_role;
grant insert, update on public.learners, public.classes, public.enrolments, public.attendance, public.assessments, public.marks to authenticated;
grant insert, delete on public.guardians, public.class_teachers to authenticated;

revoke all on all functions in schema private from public;
grant usage on schema private to authenticated;
grant execute on function private.has_role(uuid, text), private.runs_class(uuid), private.teaches(uuid, text, boolean),
  private.is_family(uuid), private.is_staff_for(uuid), private.family_in_class(uuid),
  private.assessment_open(uuid, boolean), private.is_released(uuid), private.runs_profile(uuid) to authenticated;

-- Supabase's own helper runs by itself. Nobody needs to call it from outside.
do $$ begin
  if to_regprocedure('public.rls_auto_enable()') is not null then
    revoke execute on function public.rls_auto_enable() from public, anon, authenticated;
  end if;
end $$;

-- ---------- Rules: reading ----------
create policy read_own_school on public.schools for select to authenticated using (
  private.has_role(id, 'principal') or private.has_role(id, 'teacher')
  or exists (select 1 from public.learners l where l.school_id = schools.id and private.is_family(l.id)));
create policy read_profile on public.profiles for select to authenticated using (id = (select auth.uid()) or private.runs_profile(id));
-- Your own row shows before the second step, so the app knows to ask for it.
create policy read_membership on public.memberships for select to authenticated using (user_id = (select auth.uid()) or private.has_role(school_id, 'principal'));
-- The direct school check lets a principal get a new learner back in the same request.
create policy read_learner on public.learners for select to authenticated using (
  private.has_role(school_id, 'principal') or private.is_family(id) or private.is_staff_for(id));
create policy read_guardian on public.guardians for select to authenticated using (user_id = (select auth.uid()) or private.is_staff_for(learner_id));
create policy read_class on public.classes for select to authenticated using (
  private.has_role(school_id, 'principal') or private.teaches(id) or private.family_in_class(id));
create policy read_enrolment on public.enrolments for select to authenticated using (
  private.has_role(school_id, 'principal') or private.is_family(learner_id) or private.teaches(class_id));
create policy read_class_teacher on public.class_teachers for select to authenticated using (
  private.has_role(school_id, 'principal') or private.teaches(class_id) or private.family_in_class(class_id));
create policy read_attendance on public.attendance for select to authenticated using (
  private.is_family(learner_id) or private.is_staff_for(learner_id));
create policy read_assessment on public.assessments for select to authenticated using (
  private.runs_class(class_id) or private.teaches(class_id, subject, true) or (released and private.family_in_class(class_id)));
create policy read_mark on public.marks for select to authenticated using (
  private.assessment_open(assessment_id, false) or (private.is_family(learner_id) and private.is_released(assessment_id)));
create policy read_audit on public.audit_log for select to authenticated using (private.has_role(school_id, 'principal'));

-- ---------- Rules: writing ----------
create policy add_learner on public.learners for insert to authenticated with check (private.has_role(school_id, 'principal'));
create policy edit_learner on public.learners for update to authenticated using (private.has_role(school_id, 'principal')) with check (private.has_role(school_id, 'principal'));
create policy add_guardian on public.guardians for insert to authenticated with check (
  exists (select 1 from public.learners l where l.id = learner_id and private.has_role(l.school_id, 'principal')));
create policy remove_guardian on public.guardians for delete to authenticated using (
  exists (select 1 from public.learners l where l.id = learner_id and private.has_role(l.school_id, 'principal')));
create policy add_class on public.classes for insert to authenticated with check (private.has_role(school_id, 'principal'));
create policy edit_class on public.classes for update to authenticated using (private.has_role(school_id, 'principal')) with check (private.has_role(school_id, 'principal'));
create policy add_enrolment on public.enrolments for insert to authenticated with check (private.has_role(school_id, 'principal'));
create policy edit_enrolment on public.enrolments for update to authenticated using (private.has_role(school_id, 'principal')) with check (private.has_role(school_id, 'principal'));
create policy add_class_teacher on public.class_teachers for insert to authenticated with check (private.has_role(school_id, 'principal'));
create policy remove_class_teacher on public.class_teachers for delete to authenticated using (private.has_role(school_id, 'principal'));
create policy add_attendance on public.attendance for insert to authenticated with check (private.runs_class(class_id) or private.teaches(class_id));
create policy edit_attendance on public.attendance for update to authenticated using (private.runs_class(class_id) or private.teaches(class_id)) with check (private.runs_class(class_id) or private.teaches(class_id));
create policy add_assessment on public.assessments for insert to authenticated with check (private.runs_class(class_id) or private.teaches(class_id, subject));
create policy edit_assessment on public.assessments for update to authenticated using (private.runs_class(class_id) or private.teaches(class_id, subject)) with check (private.runs_class(class_id) or private.teaches(class_id, subject));
create policy add_mark on public.marks for insert to authenticated with check (private.assessment_open(assessment_id, true));
create policy edit_mark on public.marks for update to authenticated using (private.assessment_open(assessment_id, true)) with check (private.assessment_open(assessment_id, true));
