-- What the live pages need to look and work like the demo: times of the lessons, a book list,
-- where an event is, names of staff for families, and a pretend school with the demo's own invented people.

-- ---------- Times of the lessons ----------
alter table public.schools add column times text[] not null default '{}'
  check (cardinality(times) <= 8 and array_position(times, null) is null and array_to_string(times, ',') ~ '^((([01][0-9]|2[0-3]):[0-5][0-9])(,(([01][0-9]|2[0-3]):[0-5][0-9]))*)?$');
create function private.set_times(p_school uuid, p_times text[]) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.has_role(p_school, 'principal') then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  update public.schools set times = coalesce(p_times, '{}') where id = p_school;
end $$;
create function public.set_times(p_school uuid, p_times text[]) returns void language sql security invoker set search_path = '' as $$ select private.set_times(p_school, p_times) $$;

-- ---------- When and where an event is ----------
alter table public.notices add column place text not null default '' check (length(place) <= 120);
grant insert (place) on public.notices to authenticated;

-- ---------- Books a school offers ----------
create table public.books (
  id uuid primary key default gen_random_uuid(),
  school_id uuid not null references public.schools(id) on delete cascade,
  grade smallint not null check (grade between 0 and 12),
  subject text not null default '' check (length(subject) <= 60),
  title text not null check (length(trim(title)) between 1 and 140),
  pdf numeric(8,2) check (pdf between 0 and 99999), -- empty: not offered this way
  printed numeric(8,2) check (printed between 0 and 99999),
  check (pdf is not null or printed is not null),
  unique (school_id, grade, title)
);
alter table public.books enable row level security;
revoke all on public.books from anon, authenticated;
grant select, insert (school_id, grade, subject, title, pdf, printed), delete on public.books to authenticated;
create policy read_books on public.books for select to authenticated using (private.family_at(school_id) or private.has_role(school_id, 'principal'));
create policy add_books on public.books for insert to authenticated with check (private.has_role(school_id, 'principal'));
create policy drop_books on public.books for delete to authenticated using (private.has_role(school_id, 'principal'));
-- The price comes from the list, never from the browser. A parent still approves every order
create function private.ask_book(p_learner uuid, p_book uuid, p_pdf boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare b public.books; n text;
begin
  select k.* into b from public.books k join public.learners l on l.school_id = k.school_id where k.id = p_book and l.id = p_learner and private.is_family(p_learner);
  if b.id is null or (case when p_pdf then b.pdf else b.printed end) is null then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  n := b.title || case when p_pdf then ' (PDF)' else ' (printed)' end;
  perform 1 from public.learners where id = p_learner for update; -- two quick taps make one order
  if exists (select 1 from public.book_requests where learner_id = p_learner and title in (b.title || ' (PDF)', b.title || ' (printed)') and status <> 'declined') then raise exception 'Asked already' using errcode = 'unique_violation'; end if;
  insert into public.book_requests(learner_id, school_id, title, price) values (p_learner, b.school_id, n, case when p_pdf then b.pdf else b.printed end);
end $$;
create function public.ask_book(p_learner uuid, p_book uuid, p_pdf boolean) returns void language sql security invoker set search_path = '' as $$ select private.ask_book(p_learner, p_book, p_pdf) $$;

-- ---------- Names a family may see: who coaches, teaches, praised or wrote to this learner ----------
create function private.school_people(p_learner uuid) returns table (user_id uuid, name text, principal boolean)
language sql stable security definer set search_path = '' as $$
  with l as (select id, school_id from public.learners where id = p_learner and private.is_family(p_learner)),
  c as (select e.class_id from public.enrolments e join l on l.id = e.learner_id where e.left_on is null),
  u as (select t.coach_id id from public.teams t join public.team_members m on m.team_id = t.id join l on l.id = m.learner_id
    union select a.created_by from public.awards a join l on l.id = a.learner_id
    union select n.created_by from public.notices n join l on l.school_id = n.school_id where n.class_id is null or n.class_id in (select class_id from c))
  select u.id, p.full_name, exists (select 1 from public.memberships m, l where m.user_id = u.id and m.school_id = l.school_id and m.role = 'principal' and m.active)
  from u join public.profiles p on p.id = u.id where exists (select 1 from public.memberships m, l where m.user_id = u.id and m.school_id = l.school_id)
$$;
create function public.school_people(p_learner uuid) returns table (user_id uuid, name text, principal boolean) language sql stable security invoker set search_path = '' as $$ select * from private.school_people(p_learner) $$;

-- ---------- Alerts, now also for the learner ----------
create or replace function public.family_alerts() returns table (at timestamptz, learner_id uuid, kind text, title text, page text)
language sql stable security invoker set search_path = '' as $$
  with me as materialized (select l.id, l.school_id, l.first_name n, (select e.class_id from public.enrolments e where e.learner_id = l.id and e.left_on is null limit 1) class_id
    from public.learners l where l.user_id = (select auth.uid()) or exists (select 1 from public.guardians g where g.learner_id = l.id and g.user_id = (select auth.uid()))),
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

-- ---------- Visitors: the same people as in the demo ----------
-- A visitor may look at the Learner portal as each child of the pretend family
create function private.be_learner(p_learner uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from private.trials t join public.learners l on l.school_id = t.school_id join public.guardians g on g.learner_id = l.id and g.user_id = t.user_id
    where t.user_id = (select auth.uid()) and l.id = p_learner) then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  update public.learners set user_id = null where user_id = (select auth.uid()) and id <> p_learner;
  update public.learners set user_id = (select auth.uid()) where id = p_learner;
end $$;
create function public.be_learner(p_learner uuid) returns void language sql security invoker set search_path = '' as $$ select private.be_learner(p_learner) $$;

create function private.fill_trial_demo(s uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); day0 date := (now() at time zone 'Africa/Johannesburg')::date; yr int := extract(year from day0); c4 uuid := gen_random_uuid(); c9 uuid; c12 uuid;
  thabo uuid; lerato uuid; lindiwe uuid; k jsonb; x record; z uuid; id_ uuid;
  kids jsonb := '[{"no":"9","born":[-18,3,17],"marks":{"isiZulu":[78,75,79],"English":[80,78,80],"Mathematics":[65,65,69],"Life Orientation":[63,62,66],"Physical Sciences":[71,72,74],"Life Sciences":[70,70,68],"Geography":[75,72,80]},"past":[[-12,0,"Acacia Primary",96,{}],[-11,1,"Acacia Primary",95,{"isiZulu":66,"English":71,"Mathematics":69,"Life Skills":67}],[-10,2,"Acacia Primary",100,{"isiZulu":73,"English":70,"Mathematics":63,"Life Skills":65}],[-9,3,"Acacia Primary",98,{"isiZulu":72,"English":76,"Mathematics":65,"Life Skills":67}],[-8,4,"Acacia Primary",95,{"isiZulu":73,"English":81,"Mathematics":63,"Natural Sciences and Technology":71,"Social Sciences":77,"Life Skills":72}],[-7,5,"Acacia Primary",99,{"isiZulu":71,"English":77,"Mathematics":64,"Natural Sciences and Technology":65,"Social Sciences":75,"Life Skills":72}],[-6,6,"Acacia Primary",99,{"isiZulu":78,"English":74,"Mathematics":68,"Natural Sciences and Technology":69,"Social Sciences":71,"Life Skills":66}],[-5,7,"Acacia Primary",99,{"isiZulu":73,"English":82,"Mathematics":66,"Natural Sciences":68,"Social Sciences":76,"Technology":66,"Economic and Management Sciences":65,"Life Orientation":63,"Creative Arts":72}],[-4,8,"Thornveld Combined School",95,{"isiZulu":75,"English":82,"Mathematics":63,"Natural Sciences":63,"Social Sciences":74,"Technology":69,"Economic and Management Sciences":67,"Life Orientation":65,"Creative Arts":71}],[-3,9,"Thornveld Combined School",99,{"isiZulu":80,"English":75,"Mathematics":65,"Natural Sciences":63,"Social Sciences":78,"Technology":65,"Economic and Management Sciences":67,"Life Orientation":66,"Creative Arts":66}],[-2,10,"Thornveld Combined School",98,{"isiZulu":78,"English":76,"Mathematics":66,"Life Orientation":68,"Physical Sciences":73,"Life Sciences":76,"Geography":78}],[-1,11,"Thornveld Combined School",99,{"isiZulu":80,"English":84,"Mathematics":72,"Life Orientation":66,"Physical Sciences":74,"Life Sciences":74,"Geography":79}]]},{"no":"1","born":[-14,5,15],"marks":{"isiZulu":[55,58,58],"English":[46,48,53],"Mathematics":[60,60,65],"Natural Sciences":[42,44,43],"Social Sciences":[58,60,64],"Technology":[71,74,76],"Economic and Management Sciences":[52,53,53],"Life Orientation":[57,56,57],"Creative Arts":[77,78,80]},"past":[[-9,0,"Thornveld Combined School",94,{}],[-8,1,"Thornveld Combined School",92,{"isiZulu":53,"English":52,"Mathematics":57,"Life Skills":57}],[-7,2,"Thornveld Combined School",93,{"isiZulu":55,"English":53,"Mathematics":57,"Life Skills":57}],[-6,3,"Thornveld Combined School",93,{"isiZulu":59,"English":53,"Mathematics":56,"Life Skills":62}],[-5,4,"Thornveld Combined School",95,{"isiZulu":54,"English":51,"Mathematics":62,"Natural Sciences and Technology":52,"Social Sciences":57,"Life Skills":69}],[-4,5,"Thornveld Combined School",93,{"isiZulu":55,"English":52,"Mathematics":61,"Natural Sciences and Technology":51,"Social Sciences":58,"Life Skills":69}],[-3,6,"Thornveld Combined School",94,{"isiZulu":61,"English":50,"Mathematics":60,"Natural Sciences and Technology":50,"Social Sciences":61,"Life Skills":70}],[-2,7,"Thornveld Combined School",93,{"isiZulu":55,"English":51,"Mathematics":58,"Natural Sciences":47,"Social Sciences":58,"Technology":73,"Economic and Management Sciences":56,"Life Orientation":61,"Creative Arts":78}],[-1,8,"Thornveld Combined School",96,{"isiZulu":56,"English":56,"Mathematics":62,"Natural Sciences":47,"Social Sciences":60,"Technology":72,"Economic and Management Sciences":56,"Life Orientation":60,"Creative Arts":80}]]},{"no":"17","born":[-10,3,13],"marks":{"isiZulu":[70,74,77],"English":[82,82,80],"Mathematics":[72,74,69],"Natural Sciences and Technology":[72,74,72],"Social Sciences":[72,75,71],"Life Skills":[75,78,77]},"past":[[-4,0,"Thornveld Combined School",95,{}],[-3,1,"Thornveld Combined School",94,{"isiZulu":76,"English":83,"Mathematics":74,"Life Skills":78}],[-2,2,"Thornveld Combined School",98,{"isiZulu":75,"English":81,"Mathematics":77,"Life Skills":74}],[-1,3,"Thornveld Combined School",95,{"isiZulu":74,"English":77,"Mathematics":76,"Life Skills":75}]]}]';
  plan jsonb := '{"12A":[["Mathematics","Life Sciences","Physical Sciences","isiZulu","Geography","English","Life Orientation"],["Physical Sciences","Life Sciences","Mathematics","English","Geography","isiZulu","Life Orientation"],["Mathematics","Physical Sciences","Life Sciences","isiZulu","Geography","English","Life Sciences"],["Physical Sciences","Mathematics","English","Life Sciences","isiZulu","Geography","Mathematics"],["Physical Sciences","English","Life Sciences","isiZulu","Mathematics","Geography","Physical Sciences"]],"9B":[["English","Mathematics","isiZulu","Natural Sciences","Economic and Management Sciences","Social Sciences","Technology"],["Mathematics","isiZulu","English","Natural Sciences","Creative Arts","Social Sciences","Technology"],["isiZulu","Mathematics","Social Sciences","English","Natural Sciences","Life Orientation","Creative Arts"],["Mathematics","Economic and Management Sciences","isiZulu","Technology","English","Life Orientation","Creative Arts"],["Mathematics","Social Sciences","Economic and Management Sciences","English","Natural Sciences","isiZulu","Mathematics"]],"4A":[["isiZulu","Life Skills","Mathematics","English","Social Sciences","Natural Sciences and Technology","isiZulu"],["isiZulu","Mathematics","Life Skills","Natural Sciences and Technology","English","Social Sciences","Mathematics"],["Life Skills","isiZulu","English","Mathematics","Natural Sciences and Technology","Social Sciences","isiZulu"],["Life Skills","Mathematics","isiZulu","English","Life Skills","Natural Sciences and Technology","isiZulu"],["English","Life Skills","Mathematics","isiZulu","Mathematics","English","Life Skills"]]}';
begin
  update public.schools set times = array['08:00','08:45','09:30','10:45','11:30','12:45','13:30'] where id = s;
  select id into c9 from public.classes where school_id = s and grade = 9; select id into c12 from public.classes where school_id = s and grade = 12;
  insert into public.classes(id, school_id, name, grade, year) values (c4, s, '4A', 4, yr);
  insert into public.learners(school_id, admission_no, first_name, last_name) values (s,'17','Lindiwe','Mokoena'),(s,'18','Themba','Nkosi'),(s,'19','Emma','Naidoo'),(s,'20','Sibusiso','Shezi'),(s,'21','Nomvula','Radebe'),(s,'22','Daniel','Smit'),(s,'23','Zinhle','Mbatha'),(s,'24','Aiden','Jacobs');
  insert into public.enrolments(learner_id, class_id, school_id, joined_on) select id, c4, s, make_date(yr, 1, 1) from public.learners where school_id = s and admission_no::int > 16;
  select id into thabo from public.learners where school_id = s and admission_no = '1'; select id into lerato from public.learners where school_id = s and admission_no = '9'; select id into lindiwe from public.learners where school_id = s and admission_no = '17';
  insert into public.guardians(learner_id, user_id) values (lindiwe, me);

  insert into public.timetable(class_id, school_id, weekday, period, subject)
    select c.id, s, d.n, p.n, p.v from public.classes c, jsonb_array_elements(plan->c.name) with ordinality d(v, n), jsonb_array_elements_text(d.v) with ordinality p(v, n) where c.school_id = s and plan ? c.name
    on conflict (class_id, weekday, period) do update set subject = excluded.subject;

  -- Marks: the subjects that were missing, then the demo's own marks for the three children
  with a as (insert into public.assessments(class_id, subject, term, name, weight, released) select c, u, t, 'Term test', 40, true from (values (c4, array['isiZulu','English','Mathematics','Natural Sciences and Technology','Social Sciences','Life Skills']), (c9, array['Economic and Management Sciences','Creative Arts'])) y(c, subs), unnest(subs) u, generate_series(1, 3) t returning id, class_id, subject, term)
  insert into public.marks(assessment_id, learner_id, class_id, mark) select a.id, l.id, a.class_id, greatest(22, least(96, (array[56,73,49,83,38,66,73,61,0,0,0,0,0,0,0,0,71,79,58,44,66,60,80,55])[l.admission_no::int] + abs(hashtext(a.subject || l.admission_no)) % 13 - 6 + a.term))
    from a join public.enrolments e on e.class_id = a.class_id join public.learners l on l.id = e.learner_id;
  for k in select * from jsonb_array_elements(kids) loop
    select id into id_ from public.learners where school_id = s and admission_no = k->>'no';
    update public.learners set date_of_birth = make_date(yr + (k->'born'->>0)::int, (k->'born'->>1)::int, (k->'born'->>2)::int) where id = id_;
    update public.marks m set mark = (k->'marks'->a.subject->>(a.term - 1))::numeric from public.assessments a where a.id = m.assessment_id and m.learner_id = id_ and k->'marks' ? a.subject and a.term <= 3 and m.mark is not null;
    delete from public.past_years where learner_id = id_;
    insert into public.past_years(learner_id, school_id, year, grade, school_name, attendance, subjects) select id_, s, yr + (y->>0)::int, (y->>1)::int, y->>2, (y->>3)::int, y->4 from jsonb_array_elements(k->'past') y;
    -- Every school day of the year up to the last two weeks, without the holidays
    insert into public.attendance(learner_id, class_id, day, status)
      select id_, e.class_id, d::date, case when h % 1000 < o.away then 'absent' when h % 1000 < o.away + 25 then 'late' else 'present' end from public.enrolments e, generate_series(make_date(yr, 1, 14), day0 - 15, interval '1 day') d,
        lateral (select abs(hashtext((k->>'no') || to_char(d, 'MMDD'))) h) h1, lateral (select case k->>'no' when '1' then 45 when '9' then 20 else 30 end away) o
      where e.learner_id = id_ and e.left_on is null and extract(isodow from d) < 6 and not to_char(d, 'MMDD') between '0328' and '0407' and not to_char(d, 'MMDD') between '0627' and '0720' and not to_char(d, 'MMDD') between '0924' and '1005' and to_char(d, 'MMDD') < '1210'
      on conflict do nothing;
  end loop;
  insert into public.attendance(learner_id, class_id, day, status) select l.id, c4, dd::date, case when (extract(doy from dd)::int + l.admission_no::int * 3) % 11 = 5 then 'late' when (extract(doy from dd)::int + l.admission_no::int * 3) % 23 = 0 then 'absent' else 'present' end
    from public.learners l, generate_series(greatest(day0 - 14, make_date(yr, 1, 1)), day0 - 1, interval '1 day') dd where l.school_id = s and l.admission_no::int > 16 and extract(isodow from dd) < 6 on conflict do nothing;

  update public.teams set name = 'Soccer, Under 15' where school_id = s and name = 'Under 15 soccer';
  update public.teams set name = 'Netball, senior', days = array[extract(isodow from day0)]::smallint[] where school_id = s and name = 'Senior netball';

  delete from public.awards where learner_id in (thabo, lerato);
  insert into public.awards(learner_id, school_id, kind, area, title, place, points, grade, day, created_by, created_at)
    select case w when 'L1' then lerato when 'L9' then thabo else lindiwe end, s, 'achievement', ar, ti, pl, 0, g, make_date(yr - case w when 'L1' then 12 when 'L9' then 9 else 4 end + g, 1, 20), case when w = 'L9' and g = 9 then me end, now() - interval '90 days'
    from (values ('L9',4,'Soccer','Top goal scorer, Under 10','1st'),('L9',5,'Soccer','District tournament winners','1st'),('L9',6,'Soccer','Player of the season','1st'),('L9',7,'Soccer','Under 14 league','2nd'),('L9',8,'Technology','Best working model','1st'),('L9',8,'Soccer','Under 15 league winners','1st'),('L9',9,'Soccer','Under 15 captain',''),
      ('L1',3,'Reading','Reading challenge','1st'),('L1',6,'Netball','Under 12 league','3rd'),('L1',9,'Debating','Inter-school debate','1st'),('L1',10,'Netball','Most improved player',''),('L1',11,'Debating','Provincial finalist','4th'),('L1',12,'Leadership','Deputy head girl',''),('L17',2,'Choir','Junior choir solo',''),('L17',3,'Athletics','60 m sprint','2nd'),('L17',4,'Art','Heritage poster','1st')) v(w, g, ar, ti, pl);
  insert into public.awards(learner_id, school_id, kind, title, points, grade, day, created_by) values (thabo, s, 'merit', 'Helped set up the workshop', 5, 9, day0 - 6, null), (lerato, s, 'merit', 'Tutored Grade 10 learners', 10, 12, day0 - 12, null), (lindiwe, s, 'merit', 'Kind to a new classmate', 5, 4, day0 - 3, null);
  delete from public.report_comments where learner_id in (thabo, lerato);
  insert into public.report_comments(learner_id, school_id, year, term, comment) values (lerato, s, yr, 2, 'Lerato takes part in every discussion and helps others in group work. She should show her working in Mathematics.'),
    (thabo, s, yr, 2, 'Thabo is at his best when he can build or test something. He needs to read questions twice before answering.'), (lindiwe, s, yr, 2, 'Lindiwe is a confident reader who shares her ideas kindly.');
  delete from public.goals where learner_id in (thabo, lerato); insert into public.goals(learner_id, subject, mark) values (lerato, 'Mathematics', 70), (thabo, 'Natural Sciences', 55);
  update public.learner_plans set interests = array['words','people'] where learner_id = lerato;

  delete from public.documents where learner_id = lerato;
  insert into public.documents(learner_id, school_id, name, checked) select l, s, n, true from unnest(array[lerato, lindiwe]) l, unnest(array['Birth certificate','Latest school report','Proof of residence','Parent or guardian''s ID']) n where not (l = lerato and n = 'Proof of residence');
  update public.documents set added_at = make_date(yr, 1, 6) + abs(hashtext(name)) % 15 where learner_id in (thabo, lerato, lindiwe) and checked;

  delete from public.homework where school_id = s;
  insert into public.homework(school_id, class_id, subject, title, due, kind, created_by) values
    (s, c9, 'Mathematics', 'Worksheet: gradient', day0 + 1, 'homework', me), (s, c9, 'Technology', 'Bridge model, final build', day0 + 5, 'assignment', me), (s, c9, 'Mathematics', 'Test: graphs', day0 + 8, 'test', me), (s, c9, 'isiZulu', 'Oral: my community', day0 - 1, 'assignment', me),
    (s, c12, 'Mathematics', 'Optimisation, questions 4 to 7', day0 + 1, 'homework', me), (s, c12, 'Mathematics', 'Trial exam Paper 1', day0 + 20, 'exam', me), (s, c4, 'isiZulu', 'Read chapter 3 aloud', day0 + 1, 'homework', me), (s, c4, 'Mathematics', 'Times tables test', day0 + 6, 'test', me);
  insert into public.homework(school_id, class_id, subject, title, due, kind, created_by) values (s, c12, 'Geography', 'Climate essay', day0 + 3, 'assignment', me) returning id into z;
  insert into public.homework_done(homework_id, learner_id) values (z, lerato);
  for x in select * from (values (c9, 'Gradient check', '[{"q":"What is the gradient of y = 3x + 2?","o":["2","3","5"]},{"q":"A line goes through (0, 1) and (2, 5). What is its gradient?","o":["2","4","1"]},{"q":"Where does y = 2x - 4 cut the y-axis?","o":["4","2","-4"]}]'::jsonb, array[1,0,2]),
      (c12, 'Derivatives check', '[{"q":"What is the derivative of x²?","o":["2x","x","2"]},{"q":"At a turning point the first derivative is...","o":["1","0","negative"]}]', array[0,1]), (c4, 'Times tables', '[{"q":"6 × 7 =","o":["42","36","48"]},{"q":"8 × 4 =","o":["24","32","36"]}]', array[0,1])) v(c, t, q, a) loop
    select id into z from public.quizzes where class_id = x.c limit 1;
    if z is null then z := gen_random_uuid(); insert into public.assessments(id, class_id, subject, term, name, weight, released) values (z, x.c, 'Mathematics', 3, 'Quiz: ' || x.t, 5, true); insert into public.quizzes(id, class_id, subject, title, questions) values (z, x.c, 'Mathematics', x.t, x.q); insert into private.quiz_answers values (z, x.a);
    else update public.assessments set name = 'Quiz: ' || x.t where id = z; update public.quizzes set title = x.t, questions = x.q where id = z; update private.quiz_answers set answers = x.a where quiz_id = z; end if;
  end loop;

  delete from public.notices where school_id = s and title in ('Science outing', 'Career day');
  update public.notices set place = '17:00, school hall', day = coalesce((select min(d.day) from public.meeting_days d where d.school_id = s), day) where school_id = s and title = 'Parents'' evening';
  insert into public.notices(school_id, class_id, title, body, day, place, created_by, created_at) values
    (s, null, 'Re-enrolment for ' || yr + 1 || ' is open', 'Please confirm your child''s place soon. Documents already on file are reused.', null, '', null, now() - interval '2 days'),
    (s, c9, 'Subject choices are coming up', 'Grade 9 learners choose Grade 10 subjects this term. Look at the career guide together before the evening.', null, '', me, now() - interval '4 days'),
    (s, c12, 'Trial exam timetable', 'The exams are on the calendar. Plan your study time early.', null, '', null, now() - interval '5 days'), (s, c4, 'Bring old magazines', 'We are making collages on Friday.', null, '', me, now() - interval '1 day'),
    (s, null, 'Inter-house athletics', '', day0 + 16, '08:00, sports field', null, now() - interval '40 days'), (s, null, 'Heritage concert', '', day0 + 34, '18:00, school hall', null, now() - interval '40 days'),
    (s, c9, 'Grade 9 subject choice evening', '', day0 + 13, '17:30, library', null, now() - interval '40 days'), (s, c12, 'University open day visit', '', day0 + 17, 'Bus leaves 07:30', null, now() - interval '40 days');
  insert into public.books(school_id, grade, subject, title, pdf, printed) values (s, 4, 'Mathematics', 'Mathematics Today, Grade 4', 99, 165), (s, 4, 'isiZulu', 'Siyafunda isiZulu, Grade 4', 84, 140), (s, 4, 'Science and Tech', 'Explore Science and Tech, Grade 4', 93, 155), (s, 9, 'Mathematics', 'Mathematics in Steps, Grade 9', 126, 210), (s, 9, 'Technology', 'Technology Workshop, Grade 9', 111, 185),
    (s, 9, 'Natural Sciences', 'Natural Sciences Lab, Grade 9', 123, 205), (s, 12, 'Mathematics', 'Mathematics Exam Guide, Grade 12', 159, 265), (s, 12, 'Physical Sciences', 'Physical Sciences Solved, Grade 12', 168, 280), (s, 12, 'Life Sciences', 'Life Sciences Revision, Grade 12', 144, 240);
  delete from public.applications where learner_id = lerato; insert into public.applications(learner_id, school_id, place, course) values (lerato, s, 'University of Johannesburg', 'Diploma in Information Technology');
  delete from public.questions where learner_id = lerato and not by_parent;
  update public.questions set topic = 'University or college', question = 'Lerato is thinking about law or teaching. What should we do first this term?' where learner_id = lerato;
end $$;

create or replace function private.start_trial() returns void
language plpgsql security definer set search_path = '' as $$
declare had boolean := exists (select 1 from private.trials where user_id = auth.uid()); s uuid;
begin
  perform private.start_trial_base(); -- also decides whether this person may have a pretend school
  if had then return; end if;
  select m.school_id into s from public.memberships m where m.user_id = auth.uid() and m.role = 'principal';
  perform private.fill_trial(s); perform private.fill_trial_teacher(s); perform private.fill_trial_principal(s); perform private.fill_trial_district(s); perform private.fill_trial_family(s); perform private.fill_trial_admin(s); perform private.fill_trial_adviser(s); perform private.fill_trial_coach(s); perform private.fill_trial_demo(s);
end $$;

do $$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname in ('public','private') and p.proname in ('set_times','ask_book','school_people','be_learner','fill_trial_demo') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.proname <> 'fill_trial_demo' then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
