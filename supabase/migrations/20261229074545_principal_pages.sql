-- The principal's own pages: cover for absent teachers, school logs, fees, next year's places, the district, and who opened a record.
-- Parents, teachers and the district get their half of these. The rules about who may see or change something are here.

alter table public.threads add column handler text not null default '' check (length(handler) <= 80);
grant update (handler) on public.threads to authenticated;

-- ---------- Tables ----------
-- A teacher who is away. user_id is empty for someone without an account.
create table public.staff_leave (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id) on delete cascade,
  day date not null,
  user_id uuid references public.profiles(id) on delete set null,
  person text not null check (length(trim(person)) between 1 and 120),
  reason text not null check (reason in ('Sick leave','Family responsibility','Training','Other')),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (id, school_id)
);
create index on public.staff_leave(school_id, day);
create index on public.staff_leave(user_id);
-- Each lesson that needs someone else. The person who covers sees the lesson, not why the teacher is away.
create table public.covers (
  id uuid primary key default gen_random_uuid(),
  leave_id uuid not null, school_id uuid not null, class_id uuid not null,
  day date not null,
  period smallint not null check (period between 1 and 12),
  class_name text not null check (length(class_name) between 1 and 40),
  subject text not null check (length(subject) between 1 and 60),
  cover_user uuid references public.profiles(id) on delete set null,
  cover_name text not null default '' check (length(cover_name) <= 120),
  unique (leave_id, class_id, period),
  foreign key (leave_id, school_id) references public.staff_leave(id, school_id) on delete cascade,
  foreign key (class_id, school_id) references public.classes(id, school_id) on delete cascade
);
create index on public.covers(cover_user, day);
create index on public.covers(school_id);
create index on public.covers(class_id);

-- Small registers of the school: safety, maintenance, things it owns, meals, requests and staff training
create table public.school_log (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id) on delete cascade,
  kind text not null check (kind in ('safety','infra','assets','meals','res','cpd')),
  day date not null default (now() at time zone 'Africa/Johannesburg')::date,
  title text not null check (length(trim(title)) between 1 and 160),
  place text not null default '' check (length(place) <= 120),
  detail text not null default '' check (length(detail) <= 1000),
  amount numeric(12,2) check (amount >= 0),
  status text not null check (length(status) between 1 and 30),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index on public.school_log(school_id, kind, day desc);

-- Fees. More than zero is a charge, less than zero is a payment.
create table public.fee_rows (
  id uuid primary key default gen_random_uuid(),
  learner_id uuid not null, school_id uuid not null,
  day date not null,
  title text not null check (length(trim(title)) between 1 and 120),
  amount numeric(10,2) not null check (amount <> 0),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade
);
create index on public.fee_rows(learner_id);
create index on public.fee_rows(school_id);
create table public.fee_reminders (
  learner_id uuid primary key, school_id uuid not null,
  day date not null default (now() at time zone 'Africa/Johannesburg')::date,
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade
);
create index on public.fee_reminders(school_id);

-- Next year: the principal opens it and says how many places there are for each grade
create table public.enrol_years (
  school_id uuid not null references public.schools(id) on delete cascade,
  year smallint not null check (year between 2020 and 2100),
  open boolean not null default true,
  places jsonb not null default '{}' check (jsonb_typeof(places) = 'object' and length(places::text) <= 500),
  primary key (school_id, year)
);
create table public.next_year (
  learner_id uuid not null, school_id uuid not null,
  year smallint not null,
  coming boolean not null,
  answered_by uuid default auth.uid(), answered_at timestamptz not null default now(),
  primary key (learner_id, year),
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade,
  foreign key (school_id, year) references public.enrol_years(school_id, year) on delete cascade
);
create index on public.next_year(school_id, year);
create table public.admissions (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null, year smallint not null,
  child_name text not null check (length(trim(child_name)) between 1 and 120),
  grade smallint not null check (grade between 0 and 12),
  previous_school text not null default '' check (length(previous_school) <= 120),
  seen text[] not null default '{}' check (seen <@ array['Birth certificate','Latest school report','Proof of residence','Parent or guardian''s ID']),
  status text not null default 'To review' check (status in ('To review','Offer made','Waiting list','Declined')),
  created_by uuid default auth.uid() references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  foreign key (school_id, year) references public.enrol_years(school_id, year) on delete cascade
);
create index on public.admissions(school_id, year);
create index on public.admissions(created_by);

-- From the district to its schools, and back
create table public.circulars (
  id uuid primary key default gen_random_uuid(),
  district_id uuid not null references public.districts(id) on delete cascade,
  kind text not null check (kind in ('circular','report')),
  title text not null check (length(trim(title)) between 1 and 160),
  body text not null default '' check (length(body) <= 3000),
  due date,
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index on public.circulars(district_id);
create table public.circular_answers (
  circular_id uuid not null references public.circulars(id) on delete cascade,
  school_id uuid not null references public.schools(id) on delete cascade,
  note text not null default '' check (length(note) <= 3000),
  answered_by uuid default auth.uid(), answered_at timestamptz not null default now(),
  primary key (circular_id, school_id)
);
create index on public.circular_answers(school_id);
create table public.district_questions (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id) on delete cascade,
  question text not null check (length(trim(question)) between 1 and 2000),
  answer text not null default '' check (length(answer) <= 2000),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index on public.district_questions(school_id);

-- ---------- Checks ----------
create function private.staff_at(p_school uuid, p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.memberships where school_id = p_school and user_id = p_user and active)
$$;
create function private.parent_at(p_school uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.guardians g join public.learners l on l.id = g.learner_id where g.user_id = (select auth.uid()) and l.school_id = p_school and private.is_guardian(l.id))
$$;
create function private.enrol_open(p_school uuid, p_year int) returns boolean
language sql stable security definer set search_path = '' as $$ select exists (select 1 from public.enrol_years where school_id = p_school and year = p_year and open) $$;
create function private.principal_in(p_district uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.schools s where s.district_id = p_district and private.has_role(s.id, 'principal'))
$$;
create function private.official_for(p_school uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.schools s where s.id = p_school and private.is_official(s.district_id))
$$;
create function private.circular_for(p_circular uuid, p_school uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.circulars c join public.schools s on s.district_id = c.district_id where c.id = p_circular and s.id = p_school)
$$;

-- Notes that a member of staff opened a record or a document. Once a day for each person, learner and thing.
create function private.note_open(p_learner uuid, p_what text) returns void
language plpgsql security definer set search_path = '' as $$
declare s uuid;
begin
  if p_what not in ('record','Birth certificate','Latest school report','Proof of residence','Parent or guardian''s ID') then raise exception 'Unknown' using errcode = 'check_violation'; end if;
  select school_id into s from public.learners where id = p_learner;
  if s is null or not (private.is_staff_for(p_learner) or private.has_role(s, 'principal')) then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  if exists (select 1 from private.trials where school_id = s) then return; end if;
  if exists (select 1 from public.audit_log where school_id = s and at > now() - interval '1 day' and actor = auth.uid() and learner_id = p_learner and action = 'open' and table_name = p_what) then return; end if;
  insert into public.audit_log(actor, school_id, learner_id, action, table_name) values (auth.uid(), s, p_learner, 'open', p_what);
end $$;
create function public.note_open(p_learner uuid, p_what text) returns void language sql security invoker set search_path = '' as $$ select private.note_open(p_learner, p_what) $$;

do $$ declare t text; begin
  foreach t in array array['staff_leave','covers','school_log','fee_rows','fee_reminders','enrol_years','next_year','admissions','circulars','circular_answers','district_questions'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
  foreach t in array array['staff_leave','covers','school_log','fee_rows','next_year','admissions','circulars'] loop
    execute format('create trigger audit after insert or update or delete on public.%I for each row execute function private.audit()', t);
  end loop;
end $$;

-- ---------- What each person may send ----------
grant insert (id, school_id, day, user_id, person, reason), delete on public.staff_leave to authenticated;
grant insert (leave_id, school_id, class_id, day, period, class_name, subject), update (cover_user, cover_name) on public.covers to authenticated;
grant insert (school_id, kind, day, title, place, detail, amount, status), update (status), delete on public.school_log to authenticated;
grant insert (learner_id, school_id, day, title, amount), delete on public.fee_rows to authenticated;
grant insert (learner_id, school_id, day), update (learner_id, school_id, day) on public.fee_reminders to authenticated;
grant insert, update on public.enrol_years to authenticated;
grant insert (learner_id, school_id, year, coming), update (learner_id, school_id, year, coming) on public.next_year to authenticated;
grant insert (school_id, year, child_name, grade, previous_school), update (seen, status), delete on public.admissions to authenticated;
grant insert (district_id, kind, title, body, due), delete on public.circulars to authenticated;
grant insert (circular_id, school_id, note) on public.circular_answers to authenticated;
grant insert (school_id, question), update (answer) on public.district_questions to authenticated;
revoke all on function private.staff_at(uuid, uuid), private.parent_at(uuid), private.enrol_open(uuid, int), private.principal_in(uuid), private.official_for(uuid), private.circular_for(uuid, uuid), private.note_open(uuid, text), public.note_open(uuid, text) from public, anon, authenticated;
grant execute on function private.staff_at(uuid, uuid), private.parent_at(uuid), private.enrol_open(uuid, int), private.principal_in(uuid), private.official_for(uuid), private.circular_for(uuid, uuid), private.note_open(uuid, text), public.note_open(uuid, text) to authenticated;

-- ---------- Rules ----------
create policy all_leave on public.staff_leave for select to authenticated using (private.has_role(school_id, 'principal'));
create policy add_leave on public.staff_leave for insert to authenticated with check (private.has_role(school_id, 'principal') and (user_id is null or private.staff_at(school_id, user_id)));
create policy drop_leave on public.staff_leave for delete to authenticated using (private.has_role(school_id, 'principal'));
create policy read_cover on public.covers for select to authenticated using (private.has_role(school_id, 'principal') or (cover_user = (select auth.uid()) and private.works_at(school_id)));
create policy add_cover on public.covers for insert to authenticated with check (private.has_role(school_id, 'principal'));
create policy edit_cover on public.covers for update to authenticated using (private.has_role(school_id, 'principal')) with check (private.has_role(school_id, 'principal') and (cover_user is null or private.staff_at(school_id, cover_user)));

create policy read_log on public.school_log for select to authenticated using (private.has_role(school_id, 'principal'));
create policy add_log on public.school_log for insert to authenticated with check (private.has_role(school_id, 'principal'));
create policy edit_log on public.school_log for update to authenticated using (private.has_role(school_id, 'principal')) with check (private.has_role(school_id, 'principal'));
create policy drop_log on public.school_log for delete to authenticated using (private.has_role(school_id, 'principal'));

-- Money: the principal and the child's parents. Not teachers, and not the learner.
create policy read_fee on public.fee_rows for select to authenticated using (private.has_role(school_id, 'principal') or private.is_guardian(learner_id));
create policy add_fee on public.fee_rows for insert to authenticated with check (private.has_role(school_id, 'principal'));
create policy drop_fee on public.fee_rows for delete to authenticated using (private.has_role(school_id, 'principal'));
create policy read_reminder on public.fee_reminders for select to authenticated using (private.has_role(school_id, 'principal') or private.is_guardian(learner_id));
create policy add_reminder on public.fee_reminders for insert to authenticated with check (private.has_role(school_id, 'principal'));
create policy edit_reminder on public.fee_reminders for update to authenticated using (private.has_role(school_id, 'principal')) with check (private.has_role(school_id, 'principal'));

create policy read_enrol_year on public.enrol_years for select to authenticated using (private.has_role(school_id, 'principal') or private.parent_at(school_id));
create policy add_enrol_year on public.enrol_years for insert to authenticated with check (private.has_role(school_id, 'principal'));
create policy edit_enrol_year on public.enrol_years for update to authenticated using (private.has_role(school_id, 'principal')) with check (private.has_role(school_id, 'principal'));
create policy read_next on public.next_year for select to authenticated using (private.has_role(school_id, 'principal') or private.is_guardian(learner_id));
create policy add_next on public.next_year for insert to authenticated with check (private.enrol_open(school_id, year) and (private.has_role(school_id, 'principal') or private.is_guardian(learner_id)));
create policy edit_next on public.next_year for update to authenticated using (private.has_role(school_id, 'principal') or private.is_guardian(learner_id))
  with check (private.enrol_open(school_id, year) and (private.has_role(school_id, 'principal') or private.is_guardian(learner_id)));
create policy read_admission on public.admissions for select to authenticated using (private.has_role(school_id, 'principal') or (created_by = (select auth.uid()) and private.parent_at(school_id)));
create policy add_admission on public.admissions for insert to authenticated with check (private.enrol_open(school_id, year) and (private.has_role(school_id, 'principal') or private.parent_at(school_id)));
create policy edit_admission on public.admissions for update to authenticated using (private.has_role(school_id, 'principal')) with check (private.has_role(school_id, 'principal'));
create policy drop_admission on public.admissions for delete to authenticated using (private.has_role(school_id, 'principal') or (created_by = (select auth.uid()) and status = 'To review' and private.parent_at(school_id)));

create policy read_circular on public.circulars for select to authenticated using (private.is_official(district_id) or private.principal_in(district_id));
create policy add_circular on public.circulars for insert to authenticated with check (private.is_official(district_id));
create policy drop_circular on public.circulars for delete to authenticated using (private.is_official(district_id));
create policy read_circular_answer on public.circular_answers for select to authenticated using (private.has_role(school_id, 'principal') or private.official_for(school_id));
create policy add_circular_answer on public.circular_answers for insert to authenticated with check (private.has_role(school_id, 'principal') and private.circular_for(circular_id, school_id));
create policy read_district_question on public.district_questions for select to authenticated using (private.has_role(school_id, 'principal') or private.official_for(school_id));
create policy add_district_question on public.district_questions for insert to authenticated with check (private.has_role(school_id, 'principal'));
create policy answer_district_question on public.district_questions for update to authenticated using (private.official_for(school_id)) with check (private.official_for(school_id));

-- ---------- Visitors: something to see on every new page ----------
create function private.fill_trial_principal(s uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); day0 date := (now() at time zone 'Africa/Johannesburg')::date; yr int := extract(year from day0); tm int := least(4, (extract(month from day0)::int + 2) / 3);
  d uuid; lv uuid := gen_random_uuid(); th uuid := gen_random_uuid(); c1 uuid := gen_random_uuid(); thabo uuid;
begin
  select district_id into d from public.schools where id = s;
  select id into thabo from public.learners where school_id = s and admission_no = '1';
  insert into public.staff_leave(id, school_id, day, person, reason, created_by) values (lv, s, day0, 'Ms Buthelezi', 'Sick leave', me);
  insert into public.covers(leave_id, school_id, class_id, day, period, class_name, subject) select lv, s, t.class_id, day0, t.period, c.name, t.subject
    from public.timetable t join public.classes c on c.id = t.class_id where t.school_id = s and t.weekday = extract(isodow from day0) and t.subject = 'isiZulu';
  insert into public.school_log(school_id, kind, day, title, place, detail, amount, status, created_by) values
    (s,'safety',day0-3,'Argument at the tuck shop','Quad','Both learners spoke to a teacher and parents were called.',null,'Closed',me),
    (s,'safety',day0-1,'Loose railing on the stairs','Block C','The area is closed off and a repair was asked for.',null,'Open',me),
    (s,'infra',day0-1,'Repair the stair railing','Block C','Urgent, learners use these stairs.',null,'Requested',me),
    (s,'infra',day0-12,'Leaking tap','Boys'' toilets','',null,'Completed',me),
    (s,'assets',day0-90,'Learner tablets','Computer room','',40,'Good',me),(s,'assets',day0-60,'Science lab microscopes','Laboratory','Three lenses are cracked.',12,'Needs repair',me),(s,'assets',day0-60,'Mathematics textbooks, Grade 9','Class 9B','',36,'Good',me),
    (s,'meals',day0-1,'Samp and beans','','',612,'Served',me),(s,'meals',day0-2,'Rice and lentils','','',598,'Served',me),(s,'meals',day0-5,'Pap and pilchards','','',604,'Served',me),
    (s,'res',day0-8,'Grade 9 Mathematics workbooks','District office','',30,'Requested',me),
    (s,'cpd',day0-30,'Teaching functions with technology','Mr Dlamini','',6,'Completed',me),(s,'cpd',day0+20,'Learner support and screening','Ms Buthelezi','',12,'Booked',me);
  insert into public.fee_rows(learner_id, school_id, day, title, amount, created_by)
    select l.id, s, make_date(yr, t * 3 - 2, 5), 'School fees, Term ' || t, 1500, me from public.learners l, generate_series(1, tm) t where l.school_id = s
    union all select l.id, s, make_date(yr, t * 3 - 2, 5) + 9, 'Payment received', -1500, me from public.learners l, generate_series(1, tm) t where l.school_id = s
      and not (t = tm and l.admission_no::int % 4 = 1) and not (t >= tm - 1 and l.admission_no::int % 7 = 3);
  insert into public.enrol_years(school_id, year, places) values (s, yr + 1, '{"8": 30, "10": 10}');
  insert into public.next_year(learner_id, school_id, year, coming, answered_by) select id, s, yr + 1, admission_no <> '6', null from public.learners where school_id = s and admission_no in ('2','4','6','8');
  insert into public.admissions(school_id, year, child_name, grade, previous_school, seen, created_by, created_at) values
    (s, yr + 1, 'Minenhle Zwane', 8, 'Acacia Primary', array['Birth certificate','Latest school report','Proof of residence','Parent or guardian''s ID'], null, now() - interval '4 days'),
    (s, yr + 1, 'Tumelo Radebe', 10, 'Riverbend Secondary', array['Birth certificate','Latest school report'], null, now() - interval '7 days');
  insert into public.circulars(id, district_id, kind, title, body, due, created_by, created_at) values
    (c1, d, 'circular', 'Moderation of exam papers', 'Send question papers for moderation by the end of the month.', null, me, now() - interval '6 days'),
    (gen_random_uuid(), d, 'report', 'School improvement plan update', 'One paragraph on what changed this term.', day0 + 10, me, now() - interval '2 days');
  insert into public.circular_answers(circular_id, school_id, answered_by) select c1, id, null from public.schools where district_id = d and name = 'Acacia Primary';
  insert into public.district_questions(school_id, question, answer, created_by) values (s, 'When will the new workbooks arrive?', 'The first boxes leave next week.', me);
  insert into public.threads(id, learner_id, school_id, reader, topic, created_by) values (th, thabo, s, 'principal', 'Lights at the front gate', me);
  insert into public.thread_messages(thread_id, from_school, body, created_by) values (th, false, 'It is dark at the gate after soccer practice. Can the light be fixed?', me);
end $$;

create or replace function private.start_trial() returns void
language plpgsql security definer set search_path = '' as $$
declare had boolean := exists (select 1 from private.trials where user_id = auth.uid()); s uuid;
begin
  perform private.start_trial_base(); -- also decides whether this person may have a pretend school
  if had then return; end if;
  select m.school_id into s from public.memberships m where m.user_id = auth.uid() and m.role = 'principal';
  perform private.fill_trial(s); perform private.fill_trial_teacher(s); perform private.fill_trial_principal(s);
end $$;
revoke all on function private.fill_trial_principal(uuid) from public, anon, authenticated;
