-- Lets a visitor try the platform without an account, on the test system only.
-- Each visitor gets a private pretend school that nobody else can see. It is OFF unless someone with full database access turns it on.
alter table private.settings add column visitor_trial boolean not null default false;
-- Visitors cannot be asked for a code, so the two settings can never be on together. Real schools need the code.
alter table private.settings add constraint no_trial_with_real_people check (not (visitor_trial and second_step));

create table private.trials (
  school_id uuid primary key,
  user_id uuid not null unique,
  started_at timestamptz not null default now()
);
create index on private.trials(started_at);
alter table private.trials enable row level security;
revoke all on private.trials from public, anon, authenticated;

-- Pretend schools come and go, so they are left out of the permanent history.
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
  if exists (select 1 from private.trials t where t.school_id = v_school) then return null; end if;
  insert into public.audit_log(actor, school_id, learner_id, action, table_name, old_row, new_row)
  values (auth.uid(), v_school, v_learner, lower(tg_op), tg_table_name, o, n);
  return null;
end $$;

-- Removes pretend schools older than a day. Touches only schools listed in private.trials and accounts without an email.
create function private.clear_old_trials() returns void
language plpgsql security definer set search_path = '' as $$
declare t record;
begin
  for t in select school_id, user_id from private.trials where started_at < now() - interval '1 day' order by started_at limit 20 loop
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
    delete from private.trials where school_id = t.school_id;
  end loop;
end $$;

create function private.start_trial() returns void
language plpgsql security definer set search_path = '' as $$
declare
  me uuid := auth.uid();
  day0 date := (now() at time zone 'Africa/Johannesburg')::date;
  yr int := extract(year from day0);
  s uuid := gen_random_uuid(); c uuid := gen_random_uuid(); a1 uuid := gen_random_uuid(); a2 uuid := gen_random_uuid();
begin
  if me is null or coalesce(auth.jwt()->>'is_anonymous', '') <> 'true' or not coalesce((select visitor_trial from private.settings), false) then
    raise exception 'Trying without an account is not open here' using errcode = 'insufficient_privilege';
  end if;
  perform pg_advisory_xact_lock(748211);
  if exists (select 1 from private.trials where user_id = me) then return; end if;
  perform private.clear_old_trials();
  if (select count(*) from private.trials) >= 300 then
    raise exception 'Too many visitors right now' using errcode = 'P0001', hint = 'trial_full';
  end if;

  insert into private.trials(school_id, user_id) values (s, me);
  insert into public.schools(id, name) values (s, 'Thornveld Combined School');
  insert into public.memberships(school_id, user_id, role) values (s, me, 'teacher');
  insert into public.classes(id, school_id, name, grade, year) values (c, s, '9B', 9, yr);
  insert into public.class_teachers(class_id, school_id, user_id, subject, is_class_teacher) values (c, s, me, 'Mathematics', true);
  insert into public.learners(school_id, admission_no, first_name, last_name) values
    (s,'1','Thabo','Mokoena'),(s,'2','Naledi','Sithole'),(s,'3','Bongani','Cele'),(s,'4','Amahle','Dube'),
    (s,'5','Ruan','Pretorius'),(s,'6','Fatima','Essop'),(s,'7','Lwazi','Ngcobo'),(s,'8','Mei','Chen');
  insert into public.enrolments(learner_id, class_id, school_id, joined_on) select id, c, s, make_date(yr, 1, 1) from public.learners where school_id = s;
  -- The visitor is also Thabo's parent, so they can see both sides.
  insert into public.guardians(learner_id, user_id) select id, me from public.learners where school_id = s and admission_no = '1';
  -- The last two weeks of registers. Today is left for the visitor.
  insert into public.attendance(learner_id, class_id, day, status)
    select l.id, c, d::date, case (extract(doy from d)::int + l.admission_no::int * 3) % 11 when 0 then 'absent' when 5 then 'late' else 'present' end
    from public.learners l, generate_series(greatest(day0 - 14, make_date(yr, 1, 1)), day0 - 1, interval '1 day') d
    where l.school_id = s and extract(isodow from d) < 6;
  insert into public.assessments(id, class_id, subject, term, name, weight, released) values
    (a1, c, 'Mathematics', 1, 'Fractions test', 25, true), (a2, c, 'Mathematics', 1, 'Algebra assignment', 15, false);
  insert into public.marks(assessment_id, learner_id, class_id, mark)
    select a1, id, c, (array[68,81,47,92,55,74,39,86])[admission_no::int] from public.learners where school_id = s;
  insert into public.marks(assessment_id, learner_id, class_id, mark)
    select a2, id, c, (array[72,78,51,95,60,70,45,90])[admission_no::int] from public.learners where school_id = s;
end $$;

create function public.start_trial() returns void
language sql security invoker set search_path = '' as $$ select private.start_trial() $$;
revoke all on function private.clear_old_trials(), private.start_trial(), public.start_trial() from public, anon, authenticated;
grant execute on function private.start_trial(), public.start_trial() to authenticated;
