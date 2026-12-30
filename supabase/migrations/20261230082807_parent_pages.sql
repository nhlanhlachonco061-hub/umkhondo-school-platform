-- The rest of the parent's pages: teacher meetings, orders, costs of trips, documents with an application, alerts, and who opened a child's record.

-- ---------- Parents' evenings ----------
create table public.meeting_days (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id) on delete cascade,
  day date not null,
  starts time not null,
  minutes smallint not null check (minutes between 5 and 60),
  slots smallint not null check (slots between 1 and 60),
  place text not null default '' check (length(place) <= 120),
  created_by uuid default auth.uid(), created_at timestamptz not null default now(),
  unique (school_id, day), unique (id, school_id),
  check (extract(epoch from starts) / 60 + minutes * slots <= 1440)
);
-- One line is one time with one teacher. Without a learner, the teacher keeps that time free.
create table public.meetings (
  day_id uuid not null, school_id uuid not null,
  teacher_id uuid not null references public.profiles(id) on delete cascade,
  slot smallint not null check (slot >= 0),
  learner_id uuid,
  note text not null default '' check (length(note) <= 300),
  booked_by uuid,
  created_at timestamptz not null default now(),
  primary key (day_id, teacher_id, slot),
  unique (day_id, teacher_id, learner_id),
  unique (day_id, booked_by, slot),
  foreign key (day_id, school_id) references public.meeting_days(id, school_id) on delete cascade,
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade
);
create index on public.meetings(teacher_id);
create index on public.meetings(learner_id);
create index on public.meetings(school_id);

create function private.meeting_fits(p_day uuid, p_school uuid, p_slot int) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.meeting_days d where d.id = p_day and d.school_id = p_school and p_slot between 0 and d.slots - 1 and d.day >= (now() at time zone 'Africa/Johannesburg')::date)
$$;
-- The teachers of one child, and which times are gone. Never who has them.
create function private.meeting_times(p_learner uuid) returns table (day_id uuid, day date, starts time, minutes smallint, slots smallint, place text, teacher_id uuid, teacher text, subjects text, busy smallint[], mine smallint)
language sql stable security definer set search_path = '' as $$
  select d.id, d.day, d.starts, d.minutes, d.slots, d.place, t.user_id, t.name, t.subjects,
    (select coalesce(array_agg(m.slot order by m.slot), '{}') from public.meetings m where m.day_id = d.id and m.teacher_id = t.user_id and m.learner_id is distinct from p_learner),
    (select m.slot from public.meetings m where m.day_id = d.id and m.teacher_id = t.user_id and m.learner_id = p_learner)
  from public.learners l join public.meeting_days d on d.school_id = l.school_id and d.day >= (now() at time zone 'Africa/Johannesburg')::date
  cross join lateral (select ct.user_id, p.full_name as name, string_agg(distinct ct.subject, ', ' order by ct.subject) subjects
    from public.enrolments e join public.class_teachers ct on ct.class_id = e.class_id join public.profiles p on p.id = ct.user_id
      join public.memberships ms on ms.user_id = ct.user_id and ms.school_id = ct.school_id and ms.role = 'teacher' and ms.active
    where e.learner_id = l.id and e.left_on is null group by 1, 2) t
  where l.id = p_learner and private.is_guardian(p_learner) order by d.day, t.name
$$;
create function private.book_meeting(p_day uuid, p_teacher uuid, p_learner uuid, p_slot int, p_note text) returns void
language plpgsql security definer set search_path = '' as $$
declare s uuid;
begin
  select l.school_id into s from public.learners l where l.id = p_learner and private.is_guardian(l.id);
  if s is null or not private.meeting_fits(p_day, s, p_slot) or not exists (select 1 from private.meeting_times(p_learner) t where t.day_id = p_day and t.teacher_id = p_teacher) then
    raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  if exists (select 1 from public.meetings where day_id = p_day and booked_by = auth.uid() and slot = p_slot and not (teacher_id = p_teacher and learner_id = p_learner)) then
    raise exception 'Busy' using errcode = 'unique_violation', hint = 'own_clash'; end if;
  delete from public.meetings where day_id = p_day and teacher_id = p_teacher and learner_id = p_learner;
  begin
    insert into public.meetings(day_id, school_id, teacher_id, slot, learner_id, note, booked_by) values (p_day, s, p_teacher, p_slot, p_learner, trim(p_note), auth.uid());
  exception when unique_violation then raise exception 'Taken' using errcode = 'unique_violation', hint = 'slot_taken'; end;
end $$;

-- ---------- Orders and costs ----------
alter table public.fee_rows add column slip_id uuid references public.slips(id) on delete set null, add column book_id uuid references public.book_requests(id) on delete set null;
create unique index on public.fee_rows(slip_id, learner_id);
create unique index on public.fee_rows(book_id);
-- The cost of a trip goes on the account when a parent signs, and comes off again when they take it back
create function private.slip_cost() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'DELETE' then delete from public.fee_rows where slip_id = old.slip_id and learner_id = old.learner_id; return null; end if;
  if new.signed_by is null then return null; end if; -- the example signatures of a pretend school
  insert into public.fee_rows(learner_id, school_id, day, title, amount, slip_id, created_by)
    select new.learner_id, s.school_id, (now() at time zone 'Africa/Johannesburg')::date, left('Trip: ' || s.title, 120), s.cost, s.id, new.signed_by from public.slips s where s.id = new.slip_id and s.cost > 0
    on conflict do nothing;
  return null;
end $$;
create trigger slip_cost after insert or delete on public.slip_signs for each row execute function private.slip_cost();

alter table public.book_requests add column price numeric(8,2) check (price between 0 and 99999), add column changed_at timestamptz;
-- The principal gives the price first. After the parent decided, the price stays as it was.
create or replace function private.book_rules() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if current_user <> 'authenticated' then return new; end if; -- the database's own steps, such as a visitor's pretend school
  new.changed_at := now();
  if old.status = 'asked' and new.status = 'asked' and private.has_role(new.school_id, 'principal') then return new; end if;
  if new.price is not distinct from old.price and (old.status = 'asked' and new.status in ('approved','declined') and private.is_guardian(new.learner_id)
    or old.status = 'approved' and new.status = 'ready' and private.is_staff_for(new.learner_id)) then return new; end if;
  raise exception 'Not allowed' using errcode = 'insufficient_privilege';
end $$;
create function private.book_cost() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.fee_rows(learner_id, school_id, day, title, amount, book_id, created_by)
    values (new.learner_id, new.school_id, (now() at time zone 'Africa/Johannesburg')::date, left('Book: ' || new.title, 120), new.price, new.id, auth.uid()) on conflict do nothing;
  return null;
end $$;
create trigger book_cost after update on public.book_requests for each row when (old.status = 'asked' and new.status = 'approved' and new.price > 0) execute function private.book_cost();

-- How parents pay, in the school's own words
create table public.pay_info (
  school_id uuid primary key references public.schools(id) on delete cascade,
  how text not null check (length(trim(how)) between 1 and 1000)
);

-- ---------- Documents with an application ----------
alter table public.admissions add column born date check (born > '1980-01-01'), add column changed_at timestamptz;
create function private.admission_changed() returns trigger
language plpgsql set search_path = '' as $$ begin if new.status <> old.status then new.changed_at := now(); end if; return new; end $$;
create trigger admission_changed before update on public.admissions for each row execute function private.admission_changed();
create table public.admission_docs (
  admission_id uuid not null references public.admissions(id) on delete cascade,
  name text not null check (name in ('Birth certificate','Latest school report','Proof of residence','Parent or guardian''s ID')),
  file text not null default '' check (length(file) <= 1400000 and (file = '' or file ~ '^data:(image/jpeg|application/pdf);base64,[A-Za-z0-9+/=]+$')),
  added_at timestamptz not null default now(),
  primary key (admission_id, name)
);
create function private.my_admission(p_admission uuid, p_writes boolean) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.admissions a where a.id = p_admission and a.created_by = (select auth.uid()) and private.parent_at(a.school_id) and (not p_writes or a.status <> 'Declined'))
$$;
create function private.heads_admission(p_admission uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.admissions a where a.id = p_admission and private.has_role(a.school_id, 'principal'))
$$;
-- Visitors add a pretend page without a file. Everyone else needs a file. A new file must be looked at again.
create function private.admission_doc_rules() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if private.is_visitor() <> (new.file = '') then raise exception 'Not allowed' using errcode = 'insufficient_privilege', hint = 'pretend'; end if;
  new.added_at := now();
  update public.admissions set seen = array_remove(seen, new.name) where id = new.admission_id and new.name = any(seen);
  return new;
end $$;
create trigger admission_doc_rules before insert or update on public.admission_docs for each row execute function private.admission_doc_rules();
-- The only way to a file. The history says when the school opened it.
create function private.read_admission_doc(p_admission uuid, p_name text) returns text
language plpgsql security definer set search_path = '' as $$
declare s uuid; f text;
begin
  if not (private.my_admission(p_admission, false) or private.heads_admission(p_admission)) then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  select a.school_id, d.file into s, f from public.admission_docs d join public.admissions a on a.id = d.admission_id where d.admission_id = p_admission and d.name = p_name;
  if f is null then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  if not private.my_admission(p_admission, false) and not exists (select 1 from private.trials where school_id = s) then
    insert into public.audit_log(actor, school_id, action, table_name, new_row) values (auth.uid(), s, 'open', p_name, jsonb_build_object('admission', p_admission)); end if;
  return f;
end $$;

-- ---------- Alerts ----------
-- The list is made from what is really in the platform. These columns say when something happened.
alter table public.assessments add column released_at timestamptz;
create function private.released_when() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if not new.released then new.released_at := null;
  elsif tg_op = 'INSERT' or not old.released then new.released_at := case when current_user = 'authenticated' then now() else coalesce(new.released_at, now()) end;
  elsif current_user = 'authenticated' then new.released_at := old.released_at; end if;
  return new;
end $$;
create trigger released_when before insert or update on public.assessments for each row execute function private.released_when();
alter table public.fee_reminders add column sent_at timestamptz;
create function private.reminded_when() returns trigger
language plpgsql set search_path = '' as $$ begin new.sent_at := now(); return new; end $$;
create trigger reminded_when before insert or update on public.fee_reminders for each row execute function private.reminded_when();
alter table public.team_events add column created_at timestamptz;
alter table public.team_events alter column created_at set default now();

-- What a parent does not want to see, and how far they have read
create table public.alert_prefs (
  user_id uuid primary key default auth.uid() references public.profiles(id) on delete cascade,
  off text[] not null default '{}' check (off <@ array['absent','marks','fees','sport','school']),
  seen_at timestamptz
);

-- Runs with the parent's own rights, so it can never show more than the pages do
create function public.family_alerts() returns table (at timestamptz, learner_id uuid, kind text, title text, page text)
language sql stable security invoker set search_path = '' as $$
  with me as materialized (select l.id, l.school_id, l.first_name n, (select e.class_id from public.enrolments e where e.learner_id = l.id and e.left_on is null limit 1) class_id
    from public.guardians g join public.learners l on l.id = g.learner_id where g.user_id = (select auth.uid())),
  t as (select now() - interval '30 days' since, (now() at time zone 'Africa/Johannesburg')::date today)
  select * from (
    select least(a.recorded_at, (a.day + time '23:59') at time zone 'Africa/Johannesburg'), me.id, 'absent', me.n || case a.status when 'late' then ' came late on ' else ' was marked away on ' end || to_char(a.day, 'FMDD FMMonth'), 'attendance'
      from me cross join t join public.attendance a on a.learner_id = me.id where a.status <> 'present' and a.day > t.today - 30 and a.recorded_at > t.since
    union all select x.released_at, me.id, 'marks', me.n || ' has a new mark: ' || x.subject || ', ' || x.name, 'results'
      from me cross join t join public.marks m on m.learner_id = me.id join public.assessments x on x.id = m.assessment_id where m.mark is not null and x.released and x.released_at > t.since
    union all select r.sent_at, me.id, 'fees', 'The school sent a reminder about ' || me.n || '''s fees', 'account' from me cross join t join public.fee_reminders r on r.learner_id = me.id where r.sent_at > t.since
    union all select f.created_at, me.id, 'fees', case when f.amount < 0 then 'Payment written down for ' else 'New charge for ' end || me.n || ': R' || abs(f.amount) || case when f.amount > 0 then ', ' || f.title else '' end, 'account'
      from me cross join t join public.fee_rows f on f.learner_id = me.id where f.created_at > t.since and f.slip_id is null and f.book_id is null
    union all select s.created_at, me.id, 'fees', 'Permission slip for ' || me.n || ': ' || s.title, 'slips' from me cross join t join public.slips s on s.class_id = me.class_id where s.created_at > t.since and s.day >= t.today
    union all select coalesce(b.changed_at, b.asked_at), me.id, 'fees', case b.status when 'ready' then me.n || '''s book is ready at school: ' else me.n || ' asks for a book: ' end || b.title, 'account'
      from me cross join t join public.book_requests b on b.learner_id = me.id where b.status in ('asked','ready') and coalesce(b.changed_at, b.asked_at) > t.since
    union all select e.created_at, me.id, 'sport', me.n || ': ' || tm.name || ' ' || e.kind || ' on ' || to_char(e.day, 'FMDD FMMonth') || case when e.note <> '' then ', ' || e.note else '' end, 'activities'
      from me cross join t join public.team_members q on q.learner_id = me.id join public.teams tm on tm.id = q.team_id join public.team_events e on e.team_id = tm.id where e.day >= t.today and e.created_at > t.since
    union all select n.created_at, null, 'school', 'Notice: ' || n.title, 'notices' from t cross join public.notices n where n.created_at > t.since and exists (select 1 from me where me.school_id = n.school_id and (n.class_id is null or n.class_id = me.class_id))
    union all select m.created_at, h.learner_id, 'school', 'The school answered: ' || h.topic, 'concerns' from t cross join public.threads h join public.thread_messages m on m.thread_id = h.id
      where h.created_by = (select auth.uid()) and m.from_school and m.created_at > t.since and exists (select 1 from me where me.id = h.learner_id)
    union all select d.created_at, null, 'school', 'Parents'' evening on ' || to_char(d.day, 'FMDD FMMonth') || '. Choose a time', 'meetings' from t cross join public.meeting_days d where d.day >= t.today and d.created_at > t.since and exists (select 1 from me where me.school_id = d.school_id)
    union all select a.changed_at, null, 'school', a.child_name || ': ' || lower(a.status), 'nextyear' from t cross join public.admissions a where a.created_by = (select auth.uid()) and a.status <> 'To review' and a.changed_at > t.since and exists (select 1 from me where me.school_id = a.school_id)
  ) x order by 1 desc limit 100
$$;

-- A parent may know who opened their child's record or documents
create function private.record_opens(p_learner uuid) returns table (at timestamptz, who text, job text, what text)
language sql stable security definer set search_path = '' as $$
  select a.at, p.full_name, case when a.table_name = 'support case' then 'district' else coalesce((select string_agg(m.role, ', ' order by m.role) from public.memberships m where m.user_id = a.actor and m.school_id = a.school_id), '') end, a.table_name
  from public.audit_log a left join public.profiles p on p.id = a.actor
  where a.learner_id = p_learner and a.action = 'open' and a.actor is distinct from auth.uid() and private.is_guardian(p_learner) order by a.at desc limit 200
$$;

create function public.meeting_times(p_learner uuid) returns table (day_id uuid, day date, starts time, minutes smallint, slots smallint, place text, teacher_id uuid, teacher text, subjects text, busy smallint[], mine smallint)
  language sql stable security invoker set search_path = '' as $$ select * from private.meeting_times(p_learner) $$;
create function public.book_meeting(p_day uuid, p_teacher uuid, p_learner uuid, p_slot int, p_note text default '') returns void language sql security invoker set search_path = '' as $$ select private.book_meeting(p_day, p_teacher, p_learner, p_slot, p_note) $$;
create function public.read_admission_doc(p_admission uuid, p_name text) returns text language sql security invoker set search_path = '' as $$ select private.read_admission_doc(p_admission, p_name) $$;
create function public.record_opens(p_learner uuid) returns table (at timestamptz, who text, job text, what text) language sql stable security invoker set search_path = '' as $$ select * from private.record_opens(p_learner) $$;

do $$ declare t text; f record; begin
  foreach t in array array['meeting_days','meetings','pay_info','admission_docs','alert_prefs'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
  for f in select p.oid::regprocedure sig, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('public','private') and p.proname in ('meeting_fits','meeting_times','book_meeting','my_admission','heads_admission','read_admission_doc','record_opens','family_alerts',
      'slip_cost','book_cost','admission_changed','admission_doc_rules','released_when','reminded_when') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('slip_cost','book_cost','admission_changed','admission_doc_rules','released_when','reminded_when') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
create trigger audit after insert or update or delete on public.pay_info for each row execute function private.audit();

-- ---------- What each person may send ----------
grant select on public.meeting_days, public.meetings, public.pay_info, public.alert_prefs to authenticated;
grant select (admission_id, name, added_at) on public.admission_docs to authenticated;
grant insert (school_id, day, starts, minutes, slots, place), delete on public.meeting_days to authenticated;
grant insert (day_id, school_id, teacher_id, slot), delete on public.meetings to authenticated;
grant insert, update on public.pay_info to authenticated;
grant insert (admission_id, name, file), update (admission_id, name, file) on public.admission_docs to authenticated;
grant insert, update on public.alert_prefs to authenticated;
grant insert (id, born) on public.admissions to authenticated;
grant update (price) on public.book_requests to authenticated;

-- ---------- Rules ----------
create policy read_meeting_day on public.meeting_days for select to authenticated using (private.parent_at(school_id) or private.works_at(school_id));
create policy add_meeting_day on public.meeting_days for insert to authenticated with check (private.has_role(school_id, 'principal') and day >= (now() at time zone 'Africa/Johannesburg')::date);
create policy drop_meeting_day on public.meeting_days for delete to authenticated using (private.has_role(school_id, 'principal'));
create policy read_meeting on public.meetings for select to authenticated using (private.is_guardian(learner_id) or (teacher_id = (select auth.uid()) and private.has_role(school_id, 'teacher')) or private.has_role(school_id, 'principal'));
create policy keep_free on public.meetings for insert to authenticated with check (learner_id is null and teacher_id = (select auth.uid()) and private.has_role(school_id, 'teacher') and private.meeting_fits(day_id, school_id, slot));
create policy drop_meeting on public.meetings for delete to authenticated using (private.is_guardian(learner_id) or (learner_id is null and teacher_id = (select auth.uid()) and private.has_role(school_id, 'teacher')));
create policy read_pay on public.pay_info for select to authenticated using (private.has_role(school_id, 'principal') or private.parent_at(school_id));
create policy add_pay on public.pay_info for insert to authenticated with check (private.has_role(school_id, 'principal'));
create policy edit_pay on public.pay_info for update to authenticated using (private.has_role(school_id, 'principal')) with check (private.has_role(school_id, 'principal'));
create policy read_admission_docs on public.admission_docs for select to authenticated using (private.my_admission(admission_id, false) or private.heads_admission(admission_id));
create policy add_admission_doc on public.admission_docs for insert to authenticated with check (private.my_admission(admission_id, true));
create policy edit_admission_doc on public.admission_docs for update to authenticated using (private.my_admission(admission_id, true)) with check (private.my_admission(admission_id, true));
create policy own_prefs on public.alert_prefs for select to authenticated using (user_id = (select auth.uid()));
create policy add_prefs on public.alert_prefs for insert to authenticated with check (user_id = (select auth.uid()));
create policy edit_prefs on public.alert_prefs for update to authenticated using (user_id = (select auth.uid())) with check (user_id = (select auth.uid()));

-- ---------- Visitors: something to see on every new page ----------
create function private.fill_trial_family(s uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); day0 date := (now() at time zone 'Africa/Johannesburg')::date; d uuid := gen_random_uuid(); evening date := day0 + 9;
begin
  if extract(isodow from evening) > 5 then evening := evening + 2; end if;
  insert into public.meeting_days(id, school_id, day, starts, minutes, slots, place, created_by, created_at) values (d, s, evening, '15:00', 10, 8, 'School hall', me, now() - interval '1 day');
  insert into public.meetings(day_id, school_id, teacher_id, slot, learner_id, note) select d, s, me, case admission_no when '4' then 1 else 4 end, id, case admission_no when '4' then 'About sports days' else '' end from public.learners where school_id = s and admission_no in ('4','6');
  insert into public.meetings(day_id, school_id, teacher_id, slot) values (d, s, me, 3);
  insert into public.pay_info(school_id, how) values (s, E'EFT to the school account. This is an example, there is no real account.\nUse your child''s name and grade as the reference.');
  update public.book_requests set price = 95 where school_id = s and status = 'asked';
  -- The pretend parent has two children here, in different classes
  insert into public.guardians(learner_id, user_id) select id, me from public.learners where school_id = s and admission_no = '9' on conflict do nothing;
  update public.notices set body = 'Choose a time with each teacher on the page Teacher meetings.' where school_id = s and title = 'Parents'' evening';
  -- Things in a pretend school happened over time, not all in this minute
  update public.assessments x set released_at = case when x.term = (select max(y.term) from public.assessments y where y.class_id = x.class_id and y.released) then now() - interval '3 days' end from public.classes c where c.id = x.class_id and c.school_id = s and x.released;
  update public.fee_rows set created_at = (day + time '10:00') at time zone 'Africa/Johannesburg' where school_id = s;
  update public.team_events set created_at = now() - interval '2 days' where school_id = s;
end $$;
revoke all on function private.fill_trial_family(uuid) from public, anon, authenticated;

create or replace function private.start_trial() returns void
language plpgsql security definer set search_path = '' as $$
declare had boolean := exists (select 1 from private.trials where user_id = auth.uid()); s uuid;
begin
  perform private.start_trial_base(); -- also decides whether this person may have a pretend school
  if had then return; end if;
  select m.school_id into s from public.memberships m where m.user_id = auth.uid() and m.role = 'principal';
  perform private.fill_trial(s); perform private.fill_trial_teacher(s); perform private.fill_trial_principal(s); perform private.fill_trial_district(s); perform private.fill_trial_family(s);
end $$;
