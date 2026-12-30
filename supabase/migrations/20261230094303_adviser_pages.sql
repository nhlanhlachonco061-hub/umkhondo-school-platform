-- The rest of the Career Adviser: conversations with a topic, marks and interests only when the family agreed, and alerts.

-- ---------- Conversations ----------
-- The first message stays in "question". Everything after it is a row in question_messages. The old "answer" columns are copied and no longer used.
alter table public.questions
  add column topic text not null default 'Something else' check (topic in ('Subject choice','University or college','TVET and trades','Bursaries and funding','I am not sure what I want','Something else')),
  add column share boolean not null default false, add column by_parent boolean not null default false,
  add column waiting boolean not null default true, add column changed_at timestamptz not null default now();
create table public.question_messages (
  id bigint generated always as identity primary key, question_id uuid not null references public.questions(id) on delete cascade,
  from_adviser boolean not null, by_parent boolean not null default false, body text not null check (length(trim(body)) between 1 and 2000),
  created_by uuid default auth.uid(), created_at timestamptz not null default now()
);
create index on public.question_messages(question_id);
drop trigger stamp_answer on public.questions;
insert into public.question_messages(question_id, from_adviser, body, created_by, created_at) select id, true, answer, answered_by, coalesce(answered_at, asked_at) from public.questions where trim(coalesce(answer, '')) <> '';
update public.questions q set waiting = trim(coalesce(answer, '')) = '', changed_at = coalesce(answered_at, asked_at), by_parent = exists (select 1 from public.guardians g where g.learner_id = q.learner_id and g.user_id = q.asked_by) and not exists (select 1 from public.learners l where l.id = q.learner_id and l.user_id = q.asked_by);
alter table public.question_messages enable row level security;
revoke all on public.question_messages from public, anon, authenticated;
grant select (id, question_id, from_adviser, by_parent, body, created_at) on public.question_messages to authenticated;
-- Reads questions with the reader's own rights: the learner, the parents and the advisers of the school
create policy read_question_message on public.question_messages for select to authenticated using (exists (select 1 from public.questions q where q.id = question_messages.question_id));
drop policy ask_question on public.questions; drop policy answer_question on public.questions;
revoke insert, update, delete on public.questions from authenticated;

-- A visitor is the learner and the parent in one, so the app says which one is writing
create function private.writes_as_parent(p_learner uuid, p_parent boolean) returns boolean
language sql stable security definer set search_path = '' as $$ select private.is_guardian(p_learner) and (coalesce(p_parent, true) or not private.is_self(p_learner)) $$;
create function private.ask_adviser(p_learner uuid, p_topic text, p_body text, p_share boolean, p_parent boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare s uuid;
begin
  if private.is_family(p_learner) is not true then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  select school_id into s from public.learners where id = p_learner;
  if not exists (select 1 from public.memberships where school_id = s and role = 'adviser' and active) then raise exception 'No adviser' using errcode = 'P0001', hint = 'no_adviser'; end if;
  if (select count(*) from public.questions where learner_id = p_learner and waiting) >= 10 or (select count(*) from public.questions where learner_id = p_learner and asked_at > now() - interval '1 day') >= 20 then
    raise exception 'Not allowed' using errcode = 'insufficient_privilege', hint = 'many_tickets'; end if;
  insert into public.questions(learner_id, school_id, question, asked_by, topic, share, by_parent) values (p_learner, s, trim(p_body), auth.uid(), p_topic, coalesce(p_share, false), private.writes_as_parent(p_learner, p_parent));
end $$;
create function private.write_question(p_question uuid, p_body text, p_adviser boolean, p_parent boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare q public.questions;
begin
  select * into q from public.questions where id = p_question for update;
  if q.id is null or (case when p_adviser then private.has_role(q.school_id, 'adviser') else private.is_family(q.learner_id) end) is not true
    or (select count(*) from public.question_messages where question_id = q.id) >= 100 then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  insert into public.question_messages(question_id, from_adviser, by_parent, body, created_by) values (q.id, p_adviser, not p_adviser and private.writes_as_parent(q.learner_id, p_parent), trim(p_body), auth.uid());
  update public.questions set waiting = not p_adviser, changed_at = now() where id = q.id;
end $$;
-- For a last "thank you" that needs no answer
create function private.settle_question(p_question uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  update public.questions q set waiting = false where q.id = p_question and q.waiting and private.has_role(q.school_id, 'adviser') and exists (select 1 from public.question_messages m where m.question_id = q.id and m.from_adviser);
  if not found then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
end $$;
-- The learner or a parent may stop sharing at any time
create function private.share_with_adviser(p_learner uuid, p_on boolean) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if private.is_family(p_learner) is not true or p_on is null then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  update public.questions set share = p_on where learner_id = p_learner;
end $$;
create function private.my_advisers(p_school uuid) returns table (name text)
language sql stable security definer set search_path = '' as $$
  select coalesce(p.full_name, '') from public.memberships m join public.profiles p on p.id = m.user_id where m.school_id = p_school and m.role = 'adviser' and m.active and private.family_at(p_school) order by 1
$$;

-- ---------- What the adviser may see ----------
create function private.shares(p_learner uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.learners l join public.questions q on q.learner_id = l.id and q.share where l.id = p_learner and private.has_role(l.school_id, 'adviser'))
$$;
-- Only learners who wrote, or who keep a list of applications. The average only when it is shared.
create function private.advised_learners(p_school uuid) returns table (id uuid, name text, grade smallint, class text, shared boolean, average int, conversations bigint, applications bigint)
language sql stable security definer set search_path = '' as $$
  select l.id, l.first_name || ' ' || l.last_name, c.grade::smallint, c.name, private.shares(l.id),
    case when private.shares(l.id) then (select round(avg(x.a))::int from (select round(sum(m.mark * a.weight) / sum(a.weight)) a from public.marks m join public.assessments a on a.id = m.assessment_id join public.classes k on k.id = a.class_id
      where m.learner_id = l.id and m.mark is not null and a.released and k.year = c.year group by a.subject) x) end,
    (select count(*) from public.questions q where q.learner_id = l.id), (select count(*) from public.applications p where p.learner_id = l.id)
  from public.learners l left join lateral (select k.* from public.enrolments e join public.classes k on k.id = e.class_id where e.learner_id = l.id and e.left_on is null limit 1) c on true
  where l.school_id = p_school and private.advises(l.id) order by 2
$$;
-- Marks and interests of one learner. Opening it is written down once a day, and the parents can read that.
create function private.adviser_view(p_learner uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare s uuid;
begin
  if private.shares(p_learner) is not true then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  select school_id into s from public.learners where id = p_learner;
  if not exists (select 1 from private.trials where school_id = s) and not exists (select 1 from public.audit_log where school_id = s and at > now() - interval '1 day' and actor = auth.uid() and learner_id = p_learner and action = 'open' and table_name = 'marks and interests') then
    insert into public.audit_log(actor, school_id, learner_id, action, table_name) values (auth.uid(), s, p_learner, 'open', 'marks and interests'); end if;
  return jsonb_build_object(
    'interests', coalesce((select to_jsonb(interests) from public.learner_plans where learner_id = p_learner), '[]'),
    'enrolments', (select coalesce(jsonb_agg(jsonb_build_object('class_id', e.class_id, 'left_on', e.left_on, 'classes', jsonb_build_object('year', c.year, 'grade', c.grade, 'name', c.name))), '[]') from public.enrolments e join public.classes c on c.id = e.class_id where e.learner_id = p_learner),
    'marks', (select coalesce(jsonb_agg(jsonb_build_object('mark', m.mark, 'class_id', a.class_id, 'assessments', jsonb_build_object('subject', a.subject, 'term', a.term, 'weight', a.weight))), '[]') from public.marks m join public.assessments a on a.id = m.assessment_id where m.learner_id = p_learner and m.mark is not null and a.released),
    'past', (select coalesce(jsonb_agg(jsonb_build_object('year', p.year, 'grade', p.grade, 'school_name', p.school_name, 'attendance', null, 'subjects', p.subjects)), '[]') from public.past_years p where p.learner_id = p_learner));
end $$;

-- ---------- Doors the app may use ----------
create function public.ask_adviser(p_learner uuid, p_topic text, p_body text, p_share boolean, p_parent boolean default null) returns void language sql security invoker set search_path = '' as $$ select private.ask_adviser(p_learner, p_topic, p_body, p_share, p_parent) $$;
create function public.write_question(p_question uuid, p_body text, p_adviser boolean, p_parent boolean default null) returns void language sql security invoker set search_path = '' as $$ select private.write_question(p_question, p_body, p_adviser, p_parent) $$;
create function public.settle_question(p_question uuid) returns void language sql security invoker set search_path = '' as $$ select private.settle_question(p_question) $$;
create function public.share_with_adviser(p_learner uuid, p_on boolean) returns void language sql security invoker set search_path = '' as $$ select private.share_with_adviser(p_learner, p_on) $$;
create function public.my_advisers(p_school uuid) returns table (name text) language sql stable security invoker set search_path = '' as $$ select * from private.my_advisers(p_school) $$;
create function public.advised_learners(p_school uuid) returns table (id uuid, name text, grade smallint, class text, shared boolean, average int, conversations bigint, applications bigint) language sql stable security invoker set search_path = '' as $$ select * from private.advised_learners(p_school) $$;
create function public.adviser_view(p_learner uuid) returns jsonb language sql security invoker set search_path = '' as $$ select private.adviser_view(p_learner) $$;
do $$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('public','private')
    and p.proname in ('writes_as_parent','ask_adviser','write_question','settle_question','share_with_adviser','my_advisers','shares','advised_learners','adviser_view') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('writes_as_parent','shares') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;

-- ---------- Alerts and the log, now with the adviser ----------
create or replace function public.family_alerts() returns table (at timestamptz, learner_id uuid, kind text, title text, page text)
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
    union all select q.changed_at, me.id, 'school', 'The career adviser answered ' || me.n || '''s question: ' || lower(q.topic), 'career' from me cross join t join public.questions q on q.learner_id = me.id
      where not q.waiting and q.changed_at > t.since and exists (select 1 from public.question_messages m where m.question_id = q.id and m.from_adviser)
    union all select q.asked_at, me.id, 'school', me.n || ' wrote to the career adviser: ' || lower(q.topic), 'career' from me cross join t join public.questions q on q.learner_id = me.id where not q.by_parent and q.asked_at > t.since
  ) x order by 1 desc limit 100
$$;
create or replace function private.admin_audit(p_n int) returns table (at timestamptz, kind text, who text, mine boolean, what text)
language sql stable security definer set search_path = '' as $$
  select x.* from (
    (select l.at, l.kind, l.who, l.actor = auth.uid(), l.what from private.admin_log l where l.scope is not distinct from private.my_scope() and private.runs(private.my_scope(), array['sec']) order by l.at desc limit least(p_n, 2000))
    union all (select a.at, 'Record', p.full_name, a.actor = auth.uid(), 'Opened ' || case a.table_name when 'record' then 'a learner record' when 'support check' then 'the list of filled fields of a record' when 'support case' then 'a support plan' when 'marks and interests' then 'marks and interests, as career adviser,' else 'a document' end || ' at ' || s.name || ' (learner hidden)'
      from public.audit_log a join public.schools s on s.id = a.school_id left join public.profiles p on p.id = a.actor where a.action = 'open' and private.my_scope() is null and private.runs(null, array['sec']) order by a.at desc limit least(p_n, 2000))
    union all (select a.at, case a.action when 'insert' then 'Account' else 'Security' end, p.full_name, a.actor = auth.uid(), case a.action when 'insert' then 'Made a password reset code' else 'Chose a new password with a reset code' end
      from public.audit_log a left join public.profiles p on p.id = a.actor where a.table_name = 'password_reset' and private.my_scope() is null and private.runs(null, array['sec']) order by a.at desc limit least(p_n, 2000))) x
  order by 1 desc limit least(p_n, 2000)
$$;

-- ---------- Visitors: something to see ----------
create function private.fill_trial_adviser(s uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); thabo uuid; lerato uuid; ruan uuid; q1 uuid := gen_random_uuid();
begin
  select id into thabo from public.learners where school_id = s and first_name = 'Thabo' and last_name = 'Mokoena'; select id into lerato from public.learners where school_id = s and first_name = 'Lerato' and last_name = 'Mokoena';
  select id into ruan from public.learners where school_id = s and first_name = 'Ruan' limit 1;
  update public.questions set topic = 'University or college', share = true, asked_at = now() - interval '5 hours', changed_at = now() - interval '5 hours' where school_id = s and learner_id = lerato;
  insert into public.questions(id, learner_id, school_id, topic, question, asked_by, share, by_parent, waiting, asked_at, changed_at) values
    (q1, thabo, s, 'Subject choice', 'I like building things and I am good at Technology, but my Natural Sciences marks are low. Should I still take Physical Sciences in Grade 10?', me, true, false, false, now() - interval '4 days', now() - interval '3 days'),
    (gen_random_uuid(), lerato, s, 'I am not sure what I want', 'Lerato is thinking about law or teaching too. What should we do first this term?', me, true, true, true, now() - interval '1 day', now() - interval '1 day');
  if ruan is not null then insert into public.questions(learner_id, school_id, topic, question, share, by_parent, asked_at, changed_at) values (ruan, s, 'Bursaries and funding', 'Are there bursaries for learners who want to become electricians?', false, false, now() - interval '2 days', now() - interval '2 days'); end if;
  insert into public.question_messages(question_id, from_adviser, body, created_by, created_at) values (q1, true, 'Good question, Thabo. Your Technology marks are strong. Physical Sciences keeps engineering open, and a technical school or a TVET college leads to a trade without it. Come to my office on Thursday at break and we can compare the options. Bring a parent if you like.', me, now() - interval '3 days');
end $$;
revoke all on function private.fill_trial_adviser(uuid) from public, anon, authenticated;

create or replace function private.start_trial() returns void
language plpgsql security definer set search_path = '' as $$
declare had boolean := exists (select 1 from private.trials where user_id = auth.uid()); s uuid;
begin
  perform private.start_trial_base(); -- also decides whether this person may have a pretend school
  if had then return; end if;
  select m.school_id into s from public.memberships m where m.user_id = auth.uid() and m.role = 'principal';
  perform private.fill_trial(s); perform private.fill_trial_teacher(s); perform private.fill_trial_principal(s); perform private.fill_trial_district(s); perform private.fill_trial_family(s); perform private.fill_trial_admin(s); perform private.fill_trial_adviser(s);
end $$;
