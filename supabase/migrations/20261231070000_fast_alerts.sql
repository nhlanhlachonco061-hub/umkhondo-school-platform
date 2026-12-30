-- The alerts of a family were slow: every row of every school went through the access rules one by one.
-- Now the function finds the person's own children first and reads only their rows, with the same rules written out here:
-- fees, meetings, admissions and answers from the school are for parents, the rest also for the learner.
create function private.family_alerts() returns table (at timestamptz, learner_id uuid, kind text, title text, page text)
language sql stable security definer set search_path = '' as $$
  with me as materialized (select l.id, l.school_id, l.first_name n, (select e.class_id from public.enrolments e where e.learner_id = l.id and e.left_on is null limit 1) class_id,
      exists (select 1 from public.guardians g where g.learner_id = l.id and g.user_id = (select auth.uid())) parent
    from public.learners l where private.is_family(l.id) and (l.user_id = (select auth.uid()) or l.id in (select learner_id from public.guardians where user_id = (select auth.uid())))),
  t as (select now() - interval '30 days' since, (now() at time zone 'Africa/Johannesburg')::date today)
  select * from (
    select least(a.recorded_at, (a.day + time '23:59') at time zone 'Africa/Johannesburg'), me.id, 'absent', me.n || case a.status when 'late' then ' came late on ' else ' was marked away on ' end || to_char(a.day, 'FMDD FMMonth'), 'attendance'
      from me cross join t join public.attendance a on a.learner_id = me.id where a.status <> 'present' and a.day > t.today - 30 and a.recorded_at > t.since
    union all select x.released_at, me.id, 'marks', me.n || ' has a new mark: ' || x.subject || ', ' || x.name, 'results'
      from me cross join t join public.marks m on m.learner_id = me.id join public.assessments x on x.id = m.assessment_id where m.mark is not null and x.released and x.released_at > t.since
    union all select r.sent_at, me.id, 'fees', 'The school sent a reminder about ' || me.n || '''s fees', 'account' from me cross join t join public.fee_reminders r on r.learner_id = me.id where me.parent and r.sent_at > t.since
    union all select f.created_at, me.id, 'fees', case when f.amount < 0 then 'Payment written down for ' else 'New charge for ' end || me.n || ': R' || abs(f.amount) || case when f.amount > 0 then ', ' || f.title else '' end, 'account'
      from me cross join t join public.fee_rows f on f.learner_id = me.id where me.parent and f.created_at > t.since and f.slip_id is null and f.book_id is null
    union all select s.created_at, me.id, 'fees', 'Permission slip for ' || me.n || ': ' || s.title, 'slips' from me cross join t join public.slips s on s.class_id = me.class_id where s.created_at > t.since and s.day >= t.today
    union all select coalesce(b.changed_at, b.asked_at), me.id, 'fees', case b.status when 'ready' then me.n || '''s book is ready at school: ' else me.n || ' asks for a book: ' end || b.title, 'account'
      from me cross join t join public.book_requests b on b.learner_id = me.id where b.status in ('asked','ready') and coalesce(b.changed_at, b.asked_at) > t.since
    union all select e.created_at, me.id, 'sport', me.n || ': ' || tm.name || ' ' || e.kind || ' on ' || to_char(e.day, 'FMDD FMMonth') || case when e.note <> '' then ', ' || e.note else '' end, 'activities'
      from me cross join t join public.team_members q on q.learner_id = me.id join public.teams tm on tm.id = q.team_id join public.team_events e on e.team_id = tm.id where e.day >= t.today and not e.off and e.result = '' and e.created_at > t.since
    union all select e.changed_at, me.id, 'sport', me.n || ': ' || tm.name || ' ' || e.kind || ' on ' || to_char(e.day, 'FMDD FMMonth') || case when e.off then ' is called off' || case when e.why <> '' then '. ' || e.why else '' end else ' is on after all' end, 'activities'
      from me cross join t join public.team_members q on q.learner_id = me.id join public.teams tm on tm.id = q.team_id join public.team_events e on e.team_id = tm.id where e.day >= t.today and e.changed_at > t.since
    union all select r.sent_at, me.id, 'sport', me.n || ' has ' || tm.name || ' ' || r.what, 'activities'
      from me cross join t join public.team_members q on q.learner_id = me.id join public.teams tm on tm.id = q.team_id join public.team_reminders r on r.team_id = tm.id where r.sent_at > t.since
    union all select a.at, me.id, 'sport', me.n || ' has arrived: ' || tm.name || ' ' || e.kind, 'activities'
      from me cross join t join public.team_attendance a on a.learner_id = me.id join public.team_events e on e.id = a.event_id join public.teams tm on tm.id = a.team_id
      where a.came and a.at > t.since and e.day = (a.at at time zone 'Africa/Johannesburg')::date
    union all select q.joined_at, me.id, 'sport', me.n || ' joined ' || tm.name || case when tm.practice <> '' then '. ' || tm.practice else '' end, 'activities'
      from me cross join t join public.team_members q on q.learner_id = me.id join public.teams tm on tm.id = q.team_id where q.joined_at > t.since
    union all select a.created_at, me.id, 'sport', me.n || ': ' || a.title || case when a.area <> '' then ' (' || a.area || ')' else '' end, 'activities'
      from me cross join t join public.awards a on a.learner_id = me.id where a.kind = 'achievement' and a.created_at > t.since
    union all select n.created_at, null, 'school', 'Notice: ' || n.title, 'notices' from t cross join public.notices n where n.created_at > t.since and exists (select 1 from me where me.school_id = n.school_id and (n.class_id is null or n.class_id = me.class_id))
    union all select m.created_at, h.learner_id, 'school', 'The school answered: ' || h.topic, 'concerns' from t cross join public.threads h join public.thread_messages m on m.thread_id = h.id
      where h.created_by = (select auth.uid()) and m.from_school and m.created_at > t.since and exists (select 1 from me where me.parent and me.id = h.learner_id)
    union all select d.created_at, null, 'school', 'Parents'' evening on ' || to_char(d.day, 'FMDD FMMonth') || '. Choose a time', 'meetings' from t cross join public.meeting_days d where d.day >= t.today and d.created_at > t.since and exists (select 1 from me where me.parent and me.school_id = d.school_id)
    union all select a.changed_at, null, 'school', a.child_name || ': ' || lower(a.status), 'nextyear' from t cross join public.admissions a where a.created_by = (select auth.uid()) and a.status <> 'To review' and a.changed_at > t.since and exists (select 1 from me where me.parent and me.school_id = a.school_id)
    union all select q.changed_at, me.id, 'school', 'The career adviser answered ' || me.n || '''s question: ' || lower(q.topic), 'career' from me cross join t join public.questions q on q.learner_id = me.id
      where not q.waiting and q.changed_at > t.since and exists (select 1 from public.question_messages m where m.question_id = q.id and m.from_adviser)
    union all select q.asked_at, me.id, 'school', me.n || ' wrote to the career adviser: ' || lower(q.topic), 'career' from me cross join t join public.questions q on q.learner_id = me.id where not q.by_parent and q.asked_at > t.since
  ) x order by 1 desc limit 100
$$;
create or replace function public.family_alerts() returns table (at timestamptz, learner_id uuid, kind text, title text, page text)
language sql stable security invoker set search_path = '' as $$ select * from private.family_alerts() $$;
revoke all on function private.family_alerts() from public, anon, authenticated;
grant execute on function private.family_alerts() to authenticated;
