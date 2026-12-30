-- A copy of everything about one learner, and deleting one learner for good.

-- ---------- The history ----------
-- A line in the history is never changed or removed. One thing is allowed: private.forget_learner may empty what was
-- copied into the line. Who did something, when, and what kind of thing it was always stays.
create function private.history_is_final() returns trigger
language plpgsql set search_path = '' as $$
begin
  if tg_op = 'UPDATE' and current_setting('umkhondo.forget', true) = 'on' and new.old_row is null and new.new_row is null
    and to_jsonb(new) - 'old_row' - 'new_row' = to_jsonb(old) - 'old_row' - 'new_row' then return new; end if;
  raise exception 'The audit log cannot be changed' using errcode = 'insufficient_privilege';
end $$;
drop trigger no_change on public.audit_log;
create trigger no_change before update or delete on public.audit_log for each row execute function private.history_is_final();

create or replace function private.note_open(p_learner uuid, p_what text) returns void
language plpgsql security definer set search_path = '' as $$
declare s uuid;
begin
  if p_what not in ('record','Birth certificate','Latest school report','Proof of residence','Parent or guardian''s ID','copy of the whole record') then raise exception 'Unknown' using errcode = 'check_violation'; end if;
  select school_id into s from public.learners where id = p_learner;
  if s is null or not (private.is_staff_for(p_learner) or private.has_role(s, 'principal')) then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  if exists (select 1 from private.trials where school_id = s) then return; end if;
  if exists (select 1 from public.audit_log where school_id = s and at > now() - interval '1 day' and actor = auth.uid() and learner_id = p_learner and action = 'open' and table_name = p_what) then return; end if;
  insert into public.audit_log(actor, school_id, learner_id, action, table_name) values (auth.uid(), s, p_learner, 'open', p_what);
end $$;

create index on public.audit_log(learner_id);

-- ---------- The copy ----------
-- Runs with the rights of the person who asks. So it never holds more than they may already read in the platform.
create function public.learner_file(p_learner uuid) returns jsonb
language plpgsql security invoker set search_path = '' as $$
declare l public.learners; head boolean; f jsonb; tz constant text := 'Africa/Johannesburg'; m constant text := 'YYYY-MM-DD HH24:MI';
begin
  select * into l from public.learners where id = p_learner;
  if l.id is null then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  head := private.has_role(l.school_id, 'principal');
  if not (head or private.is_family(p_learner)) then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  if not private.is_family(p_learner) then perform private.note_open(p_learner, 'copy of the whole record'); end if;

  f := jsonb_build_object('name', l.first_name || ' ' || l.last_name, 'school', (select s.name from public.schools s where s.id = l.school_id),
    'learner', jsonb_build_array(jsonb_build_array(l.first_name, l.last_name, l.admission_no, l.date_of_birth)),
    'parents', (select jsonb_agg(jsonb_build_array(coalesce(p.full_name, ''), g.relationship) order by p.full_name) from public.guardians g left join public.profiles p on p.id = g.user_id where g.learner_id = l.id),
    'classes', (select jsonb_agg(jsonb_build_array(c.year, c.name, e.joined_on, e.left_on, e.left_why) order by e.joined_on) from public.enrolments e join public.classes c on c.id = e.class_id where e.learner_id = l.id),
    'marks', (select jsonb_agg(jsonb_build_array(c.year, a.term, a.subject, a.name, x.mark || '%') order by c.year, a.term, a.subject, a.name) from public.marks x join public.assessments a on a.id = x.assessment_id join public.classes c on c.id = x.class_id where x.learner_id = l.id),
    'comments', (select jsonb_agg(jsonb_build_array(x.year, x.term, x.comment) order by x.year, x.term) from public.report_comments x where x.learner_id = l.id),
    'attendance', (select jsonb_agg(jsonb_build_array(x.day, x.status) order by x.day) from public.attendance x where x.learner_id = l.id),
    'absence', (select jsonb_agg(jsonb_build_array(x.from_day, x.to_day, x.reason) order by x.from_day) from public.absence_notes x where x.learner_id = l.id),
    'years', (select jsonb_agg(jsonb_build_array(x.year, x.grade, x.school_name, x.attendance || '%', (select string_agg(k || ' ' || v, ', ') from jsonb_each_text(case when jsonb_typeof(x.subjects) = 'object' then x.subjects else '{}' end) j(k, v))) order by x.year) from public.past_years x where x.learner_id = l.id),
    'awards', (select jsonb_agg(jsonb_build_array(x.day, x.kind, x.area, x.title, x.place, x.points) order by x.day) from public.awards x where x.learner_id = l.id),
    'support', (select jsonb_agg(jsonb_build_array(to_char(x.created_at at time zone tz, m), x.strengths, x.barrier, x.support, x.review_on, case when x.closed then 'Closed' else 'Open' end,
      (select string_agg(to_char(n.created_at at time zone tz, 'YYYY-MM-DD') || ': ' || n.note, ' / ' order by n.created_at) from public.support_notes n where n.plan_id = x.id)) order by x.created_at) from public.support_plans x where x.learner_id = l.id),
    'homework', (select jsonb_agg(jsonb_build_array(h.due, h.subject, h.title) order by h.due) from public.homework_done x join public.homework h on h.id = x.homework_id where x.learner_id = l.id),
    'goals', (select jsonb_agg(jsonb_build_array(x.subject, x.mark || '%') order by x.subject) from public.goals x where x.learner_id = l.id),
    'teams', (select jsonb_agg(jsonb_build_array(t.name, to_char(x.joined_at at time zone tz, 'YYYY-MM-DD')) order by t.name) from public.team_members x join public.teams t on t.id = x.team_id where x.learner_id = l.id),
    'practices', (select jsonb_agg(jsonb_build_array(v.day, t.name, v.kind, case when x.came then 'Was there' else 'Was not there' end) order by v.day) from public.team_attendance x join public.team_events v on v.id = x.event_id join public.teams t on t.id = x.team_id where x.learner_id = l.id),
    'books', (select jsonb_agg(jsonb_build_array(to_char(x.asked_at at time zone tz, 'YYYY-MM-DD'), x.title, x.status, x.price) order by x.asked_at) from public.book_requests x where x.learner_id = l.id),
    'slips', (select jsonb_agg(jsonb_build_array(p.day, p.title, x.signed_name, x.medical, to_char(x.signed_at at time zone tz, m)) order by p.day) from public.slip_signs x join public.slips p on p.id = x.slip_id where x.learner_id = l.id),
    'fees', (select jsonb_agg(jsonb_build_array(x.day, x.title, x.amount) order by x.day, x.created_at) from public.fee_rows x where x.learner_id = l.id),
    'reminders', (select jsonb_agg(jsonb_build_array(x.day) order by x.day) from public.fee_reminders x where x.learner_id = l.id),
    'nextyear', (select jsonb_agg(jsonb_build_array(x.year, case when x.coming then 'Coming back' else 'Not coming back' end, to_char(x.answered_at at time zone tz, m)) order by x.year) from public.next_year x where x.learner_id = l.id),
    'meetings', (select jsonb_agg(jsonb_build_array(d.day, to_char(d.starts + x.slot * d.minutes * interval '1 minute', 'HH24:MI'), p.full_name, x.note) order by d.day) from public.meetings x join public.meeting_days d on d.id = x.day_id left join public.profiles p on p.id = x.teacher_id where x.learner_id = l.id),
    'letters', (select jsonb_agg(jsonb_build_array(to_char(x.created_at at time zone tz, m), t.topic, case when x.from_school then 'School' else 'Parent' end, x.body) order by t.created_at, x.created_at) from public.threads t join public.thread_messages x on x.thread_id = t.id where t.learner_id = l.id),
    'help', (select jsonb_agg(jsonb_build_array(to_char(x.sent_at at time zone tz, m), x.message, x.reply) order by x.sent_at) from public.help_requests x where x.learner_id = l.id),
    'plan', (select jsonb_agg(jsonb_build_array(array_to_string(x.interests, ', '), x.about, x.work, x.phone, x.email)) from public.learner_plans x where x.learner_id = l.id),
    'questions', (select jsonb_agg(jsonb_build_array(to_char(x.created_at at time zone tz, m), q.topic, case when x.from_adviser then 'Career adviser' when x.by_parent then 'Parent' else 'Learner' end, x.body) order by q.asked_at, x.created_at) from public.questions q join public.question_messages x on x.question_id = q.id where q.learner_id = l.id),
    'applications', (select jsonb_agg(jsonb_build_array(x.place, x.course, x.closes_on, x.status, x.reference, x.advice) order by x.closes_on) from public.applications x where x.learner_id = l.id));

  return f || jsonb_build_object(
    'documents', (select jsonb_agg(jsonb_build_object('name', x.name, 'at', to_char(x.added_at at time zone tz, 'YYYY-MM-DD'), 'file', x.file) order by x.name) from public.documents x where x.learner_id = l.id),
    'admissions', (select jsonb_agg(jsonb_build_array(a.year, a.child_name, a.grade, a.born, a.previous_school, a.status) order by a.created_at) from public.admissions a
      where a.school_id = l.school_id and lower(trim(a.child_name)) = lower(l.first_name || ' ' || l.last_name) and exists (select 1 from public.guardians g where g.learner_id = l.id and g.user_id = a.created_by)),
    'admission_docs', (select jsonb_agg(jsonb_build_object('name', d.name, 'at', to_char(d.added_at at time zone tz, 'YYYY-MM-DD'), 'file', public.read_admission_doc(a.id, d.name)) order by d.name) from public.admissions a join public.admission_docs d on d.admission_id = a.id
      where a.school_id = l.school_id and lower(trim(a.child_name)) = lower(l.first_name || ' ' || l.last_name) and exists (select 1 from public.guardians g where g.learner_id = l.id and g.user_id = a.created_by)),
    'opens', case when head then (select jsonb_agg(jsonb_build_array(to_char(x.at at time zone tz, m), p.full_name, x.table_name) order by x.at) from public.audit_log x left join public.profiles p on p.id = x.actor where x.school_id = l.school_id and x.learner_id = l.id and x.action = 'open')
      else (select jsonb_agg(jsonb_build_array(to_char(x.at at time zone tz, m), x.who, x.what) order by x.at) from public.record_opens(l.id) x) end);
end $$;

-- ---------- Deleting for good ----------
-- Accounts that are only there because of this learner. Never the account of the person who deletes.
create function private.only_for(p_learner uuid) returns uuid[]
language sql stable security definer set search_path = '' as $$
  select coalesce(array_agg(u.id), '{}') from (select l.user_id as id from public.learners l where l.id = p_learner and l.user_id is not null union select g.user_id from public.guardians g where g.learner_id = p_learner) u
  where u.id is distinct from auth.uid()
    and not exists (select 1 from public.learners x where x.user_id = u.id and x.id <> p_learner)
    and not exists (select 1 from public.guardians x where x.user_id = u.id and x.learner_id <> p_learner)
    and not exists (select 1 from public.memberships x where x.user_id = u.id)
    and not exists (select 1 from public.district_officials x where x.user_id = u.id)
    and not exists (select 1 from public.platform_admins x where x.user_id = u.id)
    and not exists (select 1 from public.admissions a join public.learners l on l.id = p_learner where a.created_by = u.id and not (a.school_id = l.school_id and lower(trim(a.child_name)) = lower(l.first_name || ' ' || l.last_name)))
$$;

-- What the principal must know before deleting
create function private.forget_check(p_learner uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare l public.learners; n text;
begin
  select * into l from public.learners where id = p_learner;
  if l.id is null or not private.has_role(l.school_id, 'principal') then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  n := lower(l.first_name || ' ' || l.last_name);
  return jsonb_build_object('here', exists (select 1 from public.enrolments where learner_id = l.id and left_on is null),
    'marks', (select count(*) from public.marks where learner_id = l.id), 'days', (select count(*) from public.attendance where learner_id = l.id),
    'documents', (select count(*) from public.documents where learner_id = l.id), 'accounts', cardinality(private.only_for(l.id)),
    'named', (select count(*) from public.school_log x where x.school_id = l.school_id and position(n in lower(concat_ws(' ', x.title, x.place, x.detail, x.handled, x.reply))) > 0)
      + (select count(*) from public.notices x where x.school_id = l.school_id and position(n in lower(concat_ws(' ', x.title, x.body))) > 0));
end $$;

create function private.forget_learner(p_learner uuid, p_no text, p_why text) returns void
language plpgsql security definer set search_path = '' as $$
declare l public.learners; people uuid[]; apps uuid[]; ids text[]; pats text[]; gone text[];
begin
  select * into l from public.learners where id = p_learner for update;
  if l.id is null or not private.has_role(l.school_id, 'principal') then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  if p_why is null or p_why not in ('We may no longer keep it','Added by mistake','The family asked and the law allows it') then raise exception 'Unknown reason' using errcode = 'check_violation'; end if;
  if exists (select 1 from public.enrolments where learner_id = l.id and left_on is null) then raise exception 'Still in a class' using errcode = 'check_violation', hint = 'still_here'; end if;
  if trim(coalesce(p_no, '')) is distinct from l.admission_no then raise exception 'Wrong number' using errcode = 'check_violation', hint = 'wrong_no'; end if;

  people := private.only_for(l.id);
  apps := array(select a.id from public.admissions a where a.school_id = l.school_id and lower(trim(a.child_name)) = lower(l.first_name || ' ' || l.last_name) and exists (select 1 from public.guardians g where g.learner_id = l.id and g.user_id = a.created_by));
  ids := array(select l.id::text union all select unnest(apps)::text union all select id::text from public.threads where learner_id = l.id
    union all select id::text from public.support_plans where learner_id = l.id union all select id::text from public.questions where learner_id = l.id
    union all select id::text from public.record_checks where school_id = l.school_id and admission_no = l.admission_no);

  delete from public.record_checks where school_id = l.school_id and admission_no = l.admission_no;
  delete from public.admissions where id = any(apps);
  delete from public.learners where id = l.id; -- everything that belongs to the learner goes with it
  delete from auth.users where id = any(people);

  -- The deleting itself also wrote copies into the history. Empty all of them.
  pats := array(select '%' || x || '%' from unnest(ids) x); gone := array(select '%' || x || '%' from unnest(people) x);
  perform set_config('umkhondo.forget', 'on', true);
  update public.audit_log set old_row = null, new_row = null where learner_id = l.id and (old_row is not null or new_row is not null); -- some of these lines have no school
  update public.audit_log set old_row = null, new_row = null where school_id = l.school_id and (old_row is not null or new_row is not null) and (old_row::text like any(pats || gone) or new_row::text like any(pats || gone));
  update public.audit_log set old_row = null, new_row = null where school_id is null and (old_row is not null or new_row is not null) and (old_row::text like any(gone) or new_row::text like any(gone));
  perform set_config('umkhondo.forget', 'off', true);

  if not exists (select 1 from private.trials where school_id = l.school_id) then
    insert into public.audit_log(actor, school_id, learner_id, action, table_name, new_row) values (auth.uid(), l.school_id, l.id, 'erase', 'learner record', jsonb_build_object('why', p_why)); end if;
end $$;

create function public.forget_check(p_learner uuid) returns jsonb language sql stable security invoker set search_path = '' as $$ select private.forget_check(p_learner) $$;
create function public.forget_learner(p_learner uuid, p_no text, p_why text) returns void language sql security invoker set search_path = '' as $$ select private.forget_learner(p_learner, p_no, p_why) $$;

revoke all on function private.history_is_final(), private.only_for(uuid), private.forget_check(uuid), private.forget_learner(uuid, text, text), public.learner_file(uuid), public.forget_check(uuid), public.forget_learner(uuid, text, text) from public, anon, authenticated;
grant execute on function private.forget_check(uuid), private.forget_learner(uuid, text, text), public.learner_file(uuid), public.forget_check(uuid), public.forget_learner(uuid, text, text) to authenticated;
