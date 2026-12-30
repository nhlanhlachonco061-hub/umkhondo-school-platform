-- The rest of the Coach: fixed practice days, ticking in, reminders, calling off, achievements, and what the family and the teacher see of it.

-- ---------- Teams ----------
alter table public.teams drop constraint teams_practice_check, add constraint teams_practice_check check (length(practice) <= 220),
  add column days smallint[] not null default '{}' check (days <@ array[1,2,3,4,5,6,7]::smallint[] and cardinality(days) <= 7),
  add column starts time, add column ends time, add column place text not null default '' check (length(place) <= 60),
  add column paused boolean not null default false, add constraint teams_times check (ends is null or ends > starts);
-- Every page shows "practice". It is written from the days, the times and the place. Teams from before keep their own words until the coach chooses days.
create function private.practice_text() returns trigger
language plpgsql security definer set search_path = '' as $$
declare d text[];
begin
  if new.paused then new.practice := 'No practice for now';
  elsif cardinality(new.days) > 0 then
    select array_agg((array['Mondays','Tuesdays','Wednesdays','Thursdays','Fridays','Saturdays','Sundays'])[x.i] order by x.i) into d from (select distinct unnest(new.days) i) x;
    new.practice := concat_ws(', ', case when cardinality(d) > 1 then array_to_string(d[1:cardinality(d) - 1], ', ') || ' and ' || d[cardinality(d)] else d[1] end,
      to_char(new.starts, 'HH24:MI') || coalesce(' to ' || to_char(new.ends, 'HH24:MI'), ''), nullif(trim(new.place), ''));
  elsif tg_op = 'UPDATE' and (cardinality(old.days) > 0 or old.paused) then new.practice := ''; end if;
  return new;
end $$;
revoke all on function private.practice_text() from public, anon, authenticated;
create trigger practice_text before insert or update on public.teams for each row execute function private.practice_text();
grant insert (days, starts, ends, place), update (days, starts, ends, place, paused) on public.teams to authenticated;

alter table public.team_events add column off boolean not null default false, add column why text not null default '' check (length(why) <= 120), add column changed_at timestamptz;
grant insert (result) on public.team_events to authenticated;
-- New columns start empty for old rows, so nobody gets alerts about the past
alter table public.team_members add column joined_at timestamptz; alter table public.team_members alter column joined_at set default now();
alter table public.awards add column created_at timestamptz; alter table public.awards alter column created_at set default now();
alter table public.team_attendance add column at timestamptz;
revoke insert, update on public.team_members, public.team_attendance from authenticated;
grant insert (team_id, learner_id, school_id) on public.team_members to authenticated;
grant insert (event_id, team_id, learner_id, came), update (event_id, team_id, learner_id, came) on public.team_attendance to authenticated;
create policy undo_came on public.team_attendance for delete to authenticated using (private.runs_team(team_id));
create function private.stamp_came() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' or new.came is distinct from old.came then new.at := now(); else new.at := old.at; end if;
  return new;
end $$;
revoke all on function private.stamp_came() from public, anon, authenticated;
create trigger stamp_came before insert or update on public.team_attendance for each row execute function private.stamp_came();

create table public.team_reminders (
  team_id uuid not null, school_id uuid not null, day date not null, kind text not null check (kind in ('practice','match')),
  what text not null, sent_at timestamptz not null default now(), sent_by uuid default auth.uid(),
  primary key (team_id, day, kind), foreign key (team_id, school_id) references public.teams(id, school_id) on delete cascade
);
alter table public.team_reminders enable row level security;
revoke all on public.team_reminders from public, anon, authenticated;
grant select (team_id, school_id, day, kind, what, sent_at) on public.team_reminders to authenticated;
create policy read_reminder on public.team_reminders for select to authenticated using (private.sees_team(team_id));
create trigger audit after insert or update or delete on public.team_reminders for each row execute function private.audit();

-- ---------- What the coach does on a day ----------
-- What a team has on a day: what is planned for that date, and the practice of that weekday
create function private.team_items(p_team uuid, p_day date) returns table (kind text, note text, off boolean)
language sql stable security definer set search_path = '' as $$
  select e.kind, e.note, e.off from public.team_events e where e.team_id = p_team and e.day = p_day
  union all select 'practice', '', false from public.teams t where t.id = p_team and not t.paused and extract(isodow from p_day)::int = any(t.days)
    and not exists (select 1 from public.team_events e where e.team_id = p_team and e.day = p_day and e.kind = 'practice')
$$;
-- Finds the practice or match of a day. A weekly practice gets its own row only when there is something to write down.
create function private.team_event(p_team uuid, p_day date, p_kind text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare s uuid; e uuid;
begin
  if private.runs_team(p_team) is not true then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  select t.school_id into s from public.teams t where t.id = p_team for update;
  select x.id into e from public.team_events x where x.team_id = p_team and x.day = p_day and x.kind = p_kind order by x.off, x.created_at nulls last, x.id limit 1;
  if e is null then
    if not exists (select 1 from private.team_items(p_team, p_day) i where i.kind = p_kind) then raise exception 'Not allowed' using errcode = 'insufficient_privilege', hint = 'no_practice'; end if;
    insert into public.team_events(team_id, school_id, kind, day, created_at) values (p_team, s, 'practice', p_day, null) returning id into e;
  end if;
  return e;
end $$;
create function private.tick_in(p_team uuid, p_learner uuid, p_kind text, p_here boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare e uuid := private.team_event(p_team, (now() at time zone 'Africa/Johannesburg')::date, p_kind);
begin
  if exists (select 1 from public.team_events x where x.id = e and x.off) then raise exception 'Not allowed' using errcode = 'insufficient_privilege', hint = 'no_practice'; end if;
  if p_here then insert into public.team_attendance(event_id, team_id, learner_id, came) values (e, p_team, p_learner, true) on conflict (event_id, learner_id) do update set came = true;
  else delete from public.team_attendance a where a.event_id = e and a.learner_id = p_learner; end if;
end $$;
create function private.call_off(p_team uuid, p_day date, p_kind text, p_off boolean, p_why text) returns void
language plpgsql security definer set search_path = '' as $$
declare e uuid;
begin
  if p_day is null or p_off is null or p_day not between (now() at time zone 'Africa/Johannesburg')::date and (now() at time zone 'Africa/Johannesburg')::date + 365 then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  e := private.team_event(p_team, p_day, p_kind);
  update public.team_events x set off = p_off, why = case when p_off then trim(coalesce(p_why, '')) else '' end, changed_at = now() where x.id = e and x.off <> p_off;
end $$;
-- One reminder a day. Gives back how many learners it reached.
create function private.remind_team(p_team uuid, p_kind text) returns int
language plpgsql security definer set search_path = '' as $$
declare d date := (now() at time zone 'Africa/Johannesburg')::date; w text;
begin
  if private.runs_team(p_team) is not true then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  select concat_ws(', ', i.kind || ' today' || case when i.note <> '' then ': ' || i.note else '' end,
      case when i.kind = 'practice' then nullif(concat_ws(', ', to_char(t.starts, 'HH24:MI') || coalesce(' to ' || to_char(t.ends, 'HH24:MI'), ''), nullif(trim(t.place), '')), '') end)
    into w from private.team_items(p_team, d) i join public.teams t on t.id = p_team where i.kind = p_kind and not i.off limit 1;
  if w is null then raise exception 'Not allowed' using errcode = 'insufficient_privilege', hint = 'no_practice'; end if;
  insert into public.team_reminders(team_id, school_id, day, kind, what) select t.id, t.school_id, d, p_kind, w from public.teams t where t.id = p_team on conflict do nothing;
  if not found then raise exception 'Sent already' using errcode = 'P0001', hint = 'reminded'; end if;
  return (select count(*) from public.team_members m where m.team_id = p_team);
end $$;
-- For the class teacher and the teachers of a class: who stays after school today
create function private.practices_today(p_classes uuid[]) returns table (team text, starts time, kind text, note text, off boolean, reminded boolean, names text)
language sql stable security definer set search_path = '' as $$
  select t.name, case when i.kind = 'practice' then t.starts end, i.kind, i.note, i.off, exists (select 1 from public.team_reminders r where r.team_id = t.id and r.day = d.d and r.kind = i.kind), w.names
  from (select (now() at time zone 'Africa/Johannesburg')::date d) d
  cross join lateral (select m.team_id, string_agg(distinct l.first_name || ' ' || l.last_name, ', ') names from public.enrolments e join public.team_members m on m.learner_id = e.learner_id join public.learners l on l.id = e.learner_id
    where e.left_on is null and e.class_id in (select c from unnest(p_classes) c where private.runs_class(c) or private.teaches(c)) group by m.team_id) w
  join public.teams t on t.id = w.team_id cross join lateral private.team_items(t.id, d.d) i order by 2 nulls first, 1
$$;

create function public.tick_in(p_team uuid, p_learner uuid, p_kind text, p_here boolean) returns void language sql security invoker set search_path = '' as $$ select private.tick_in(p_team, p_learner, p_kind, p_here) $$;
create function public.call_off(p_team uuid, p_day date, p_kind text, p_off boolean, p_why text) returns void language sql security invoker set search_path = '' as $$ select private.call_off(p_team, p_day, p_kind, p_off, p_why) $$;
create function public.remind_team(p_team uuid, p_kind text) returns int language sql security invoker set search_path = '' as $$ select private.remind_team(p_team, p_kind) $$;
create function public.practices_today(p_classes uuid[]) returns table (team text, starts time, kind text, note text, off boolean, reminded boolean, names text) language sql stable security invoker set search_path = '' as $$ select * from private.practices_today(p_classes) $$;
do $$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('public','private') and p.proname in ('team_items','team_event','tick_in','call_off','remind_team','practices_today') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname not in ('team_items','team_event') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;

-- ---------- Achievements ----------
-- A coach writes achievements for learners in their own teams, and sees and removes only their own. Never merits or concerns.
create policy coach_add on public.awards for insert to authenticated with check (kind = 'achievement' and points = 0 and private.coaches(learner_id));
create policy coach_read on public.awards for select to authenticated using (kind = 'achievement' and created_by = (select auth.uid()) and private.coaches(learner_id));
create policy coach_drop on public.awards for delete to authenticated using (kind = 'achievement' and created_by = (select auth.uid()) and private.coaches(learner_id));

-- ---------- Alerts, now with the coach ----------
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
      where h.created_by = (select auth.uid()) and m.from_school and m.created_at > t.since and exists (select 1 from me where me.id = h.learner_id)
    union all select d.created_at, null, 'school', 'Parents'' evening on ' || to_char(d.day, 'FMDD FMMonth') || '. Choose a time', 'meetings' from t cross join public.meeting_days d where d.day >= t.today and d.created_at > t.since and exists (select 1 from me where me.school_id = d.school_id)
    union all select a.changed_at, null, 'school', a.child_name || ': ' || lower(a.status), 'nextyear' from t cross join public.admissions a where a.created_by = (select auth.uid()) and a.status <> 'To review' and a.changed_at > t.since and exists (select 1 from me where me.school_id = a.school_id)
    union all select q.changed_at, me.id, 'school', 'The career adviser answered ' || me.n || '''s question: ' || lower(q.topic), 'career' from me cross join t join public.questions q on q.learner_id = me.id
      where not q.waiting and q.changed_at > t.since and exists (select 1 from public.question_messages m where m.question_id = q.id and m.from_adviser)
    union all select q.asked_at, me.id, 'school', me.n || ' wrote to the career adviser: ' || lower(q.topic), 'career' from me cross join t join public.questions q on q.learner_id = me.id where not q.by_parent and q.asked_at > t.since
  ) x order by 1 desc limit 100
$$;

-- ---------- Visitors: something to see ----------
create function private.fill_trial_coach(s uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); day0 date := (now() at time zone 'Africa/Johannesburg')::date; w int := extract(isodow from day0); soccer uuid; netball uuid := gen_random_uuid(); e uuid; i int;
begin
  select id into soccer from public.teams where school_id = s and name = 'Under 15 soccer';
  update public.teams set days = array[w, (w + 1) % 7 + 1]::smallint[], starts = '14:30', ends = '16:00', place = 'Field 1' where id = soccer;
  insert into public.teams(id, school_id, coach_id, name, days, starts, ends, place) values (netball, s, me, 'Senior netball', array[w % 7 + 1]::smallint[], '14:30', '16:00', 'Court 2');
  insert into public.team_members(team_id, learner_id, school_id) select netball, l.id, s from public.learners l join public.enrolments n on n.learner_id = l.id and n.left_on is null join public.classes c on c.id = n.class_id
    where l.school_id = s and c.grade = 12 and l.first_name in ('Lerato','Ayanda','Priya','Naledi','Amahle','Fatima','Mei');
  insert into public.team_events(team_id, school_id, kind, day, note, result, created_at) values
    (netball, s, 'match', day0 - 6, 'Ridgeview Technical', 'Lost 18-21', now() - interval '20 days'), (soccer, s, 'match', day0 - 12, 'Khanya Secondary', 'Drew 1-1', now() - interval '20 days');
  -- Two earlier practices, so there is something to count
  for i in 1..2 loop
    insert into public.team_events(team_id, school_id, kind, day, created_at) values (soccer, s, 'practice', day0 - i * 7, null) returning id into e;
    insert into public.team_attendance(event_id, team_id, learner_id, came) select e, soccer, m.learner_id, not (i = 1 and l.admission_no = '5') from public.team_members m join public.learners l on l.id = m.learner_id where m.team_id = soccer;
  end loop;
  update public.team_members set joined_at = now() - interval '60 days' where school_id = s;
  update public.awards set created_at = (day + time '10:00') at time zone 'Africa/Johannesburg' where school_id = s;
  update public.awards set created_by = null where school_id = s and area <> 'Soccer'; -- not written by the coach
end $$;
revoke all on function private.fill_trial_coach(uuid) from public, anon, authenticated;

create or replace function private.start_trial() returns void
language plpgsql security definer set search_path = '' as $$
declare had boolean := exists (select 1 from private.trials where user_id = auth.uid()); s uuid;
begin
  perform private.start_trial_base(); -- also decides whether this person may have a pretend school
  if had then return; end if;
  select m.school_id into s from public.memberships m where m.user_id = auth.uid() and m.role = 'principal';
  perform private.fill_trial(s); perform private.fill_trial_teacher(s); perform private.fill_trial_principal(s); perform private.fill_trial_district(s); perform private.fill_trial_family(s); perform private.fill_trial_admin(s); perform private.fill_trial_adviser(s); perform private.fill_trial_coach(s);
end $$;
