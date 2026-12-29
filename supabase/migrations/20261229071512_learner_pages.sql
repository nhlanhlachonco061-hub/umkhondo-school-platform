-- The learner's own pages: record since Grade R, badges and merits, documents, quizzes, goals, career plan, CV,
-- book requests and private messages. As before, the rules about who may see or change something are here.

-- ---------- Checks ----------
create function private.is_self(p_learner uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.is_family(p_learner) and exists (select 1 from public.learners where id = p_learner and user_id = (select auth.uid()))
$$;
create function private.is_class_teacher_of(p_learner uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.enrolments e join public.class_teachers t on t.class_id = e.class_id
    where e.learner_id = p_learner and e.left_on is null and t.user_id = (select auth.uid()) and t.is_class_teacher and private.has_role(t.school_id, 'teacher'))
$$;
create function private.is_visitor() returns boolean
language sql stable set search_path = '' as $$ select coalesce(auth.jwt()->>'is_anonymous', '') = 'true' $$;

-- ---------- Small additions ----------
alter table public.homework add column kind text not null default 'homework' check (kind in ('homework','assignment','test','exam'));
grant insert (kind) on public.homework to authenticated;
-- A notice with a day also shows in the calendar
alter table public.notices add column day date;
grant insert (day) on public.notices to authenticated;

alter table public.applications add column reference text not null default '' check (length(reference) <= 60);
grant update (closes_on, reference) on public.applications to authenticated;

-- ---------- Tables ----------
create table public.homework_done (
  homework_id uuid not null references public.homework(id) on delete cascade,
  learner_id uuid not null references public.learners(id) on delete cascade,
  primary key (homework_id, learner_id)
);
create index on public.homework_done(learner_id);

create table public.goals (
  learner_id uuid not null references public.learners(id) on delete cascade,
  subject text not null check (length(trim(subject)) between 1 and 60),
  mark smallint not null check (mark between 1 and 100),
  primary key (learner_id, subject)
);

create table public.learner_plans (
  learner_id uuid primary key references public.learners(id) on delete cascade,
  interests text[] not null default '{}' check (cardinality(interests) <= 8 and interests <@ array['hands','numbers','people','tech','words','nature','create','business']),
  phone text not null default '' check (length(phone) <= 30),
  email text not null default '' check (length(email) <= 120),
  about text not null default '' check (length(about) <= 1000),
  work text not null default '' check (length(work) <= 1000)
);

create table public.awards (
  id uuid primary key default gen_random_uuid(),
  learner_id uuid not null, school_id uuid not null,
  kind text not null check (kind in ('achievement','merit')),
  area text not null default '' check (length(area) <= 60),
  title text not null check (length(trim(title)) between 1 and 160),
  place text not null default '' check (length(place) <= 30),
  points smallint not null default 0 check (points between 0 and 100),
  grade smallint not null check (grade between 0 and 12),
  day date not null default (now() at time zone 'Africa/Johannesburg')::date,
  created_by uuid default auth.uid(),
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade
);
create index on public.awards(learner_id);

-- Years before the school used Umkhondo, or at another school
create table public.past_years (
  learner_id uuid not null, school_id uuid not null,
  year smallint not null check (year between 1990 and 2100),
  grade smallint not null check (grade between 0 and 12),
  school_name text not null check (length(trim(school_name)) between 1 and 120),
  attendance smallint check (attendance between 0 and 100),
  subjects jsonb not null default '{}' check (jsonb_typeof(subjects) = 'object' and length(subjects::text) <= 2000),
  primary key (learner_id, year),
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade
);

create table public.report_comments (
  learner_id uuid not null, school_id uuid not null,
  year smallint not null check (year between 2020 and 2100),
  term smallint not null check (term between 1 and 4),
  comment text not null check (length(trim(comment)) between 1 and 1000),
  primary key (learner_id, year, term),
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade
);

create table public.documents (
  learner_id uuid not null, school_id uuid not null,
  name text not null check (name in ('Birth certificate','Latest school report','Proof of residence','Parent or guardian''s ID')),
  file text not null default '' check (length(file) <= 1400000 and (file = '' or file ~ '^data:(image/jpeg|application/pdf);base64,[A-Za-z0-9+/=]+$')),
  checked boolean not null default false,
  added_at timestamptz not null default now(),
  primary key (learner_id, name),
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade
);

create table public.book_requests (
  id uuid primary key default gen_random_uuid(),
  learner_id uuid not null, school_id uuid not null,
  title text not null check (length(trim(title)) between 1 and 160),
  status text not null default 'asked' check (status in ('asked','approved','declined','ready')),
  asked_at timestamptz not null default now(),
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade
);
create index on public.book_requests(learner_id);
create index on public.book_requests(school_id);

-- Private messages. Not written to the history, because a principal can read the history.
create table public.help_requests (
  id uuid primary key default gen_random_uuid(),
  learner_id uuid not null, school_id uuid not null,
  reader text not null check (reader in ('teacher','principal')),
  message text not null check (length(trim(message)) between 1 and 2000),
  reply text check (length(reply) <= 2000),
  sent_at timestamptz not null default now(),
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade
);
create index on public.help_requests(learner_id);
create index on public.help_requests(school_id);

-- A quiz is also a line in the mark book. The right answers are kept where no browser can ask for them.
create table public.quizzes (
  id uuid primary key references public.assessments(id) on delete cascade,
  class_id uuid not null references public.classes(id) on delete cascade,
  subject text not null, title text not null,
  questions jsonb not null,
  created_at timestamptz not null default now()
);
create index on public.quizzes(class_id);
create table private.quiz_answers (
  quiz_id uuid primary key references public.quizzes(id) on delete cascade,
  answers int[] not null
);
alter table private.quiz_answers enable row level security;
revoke all on private.quiz_answers from public, anon, authenticated;

do $$ declare t text; begin
  foreach t in array array['homework_done','goals','learner_plans','awards','past_years','report_comments','documents','book_requests','help_requests','quizzes'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
  foreach t in array array['awards','past_years','report_comments','book_requests','quizzes'] loop
    execute format('create trigger audit after insert or update or delete on public.%I for each row execute function private.audit()', t);
  end loop;
end $$;

-- ---------- Automatic steps ----------
-- Only a parent changes the file, only the principal says it is checked, and a new file must be checked again.
create function private.document_rules() returns trigger
language plpgsql security invoker set search_path = '' as $$
declare head boolean := private.has_role(new.school_id, 'principal'); changed boolean := tg_op = 'INSERT';
begin
  if tg_op = 'UPDATE' then
    if new.learner_id <> old.learner_id or new.name <> old.name then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
    changed := new.file is distinct from old.file or not new.checked and not old.checked;
  end if;
  if current_user <> 'authenticated' then return new; end if; -- the database's own steps, such as a visitor's pretend school
  if changed then
    if not private.is_guardian(new.learner_id) then raise exception 'Only a parent adds documents' using errcode = 'insufficient_privilege'; end if;
    -- Visitors add a pretend document without a file. Everyone else needs a file.
    if private.is_visitor() <> (new.file = '') then raise exception 'Not allowed' using errcode = 'insufficient_privilege', hint = 'pretend'; end if;
    new.checked := false; new.added_at := now();
  elsif not head then
    new.checked := old.checked;
  end if;
  return new;
end $$;
create trigger document_rules before insert or update on public.documents for each row execute function private.document_rules();

-- The history says that a document changed, without keeping a copy of it
create function private.document_history() returns trigger
language plpgsql security definer set search_path = '' as $$
declare r public.documents := coalesce(new, old);
begin
  if exists (select 1 from private.trials where school_id = r.school_id) then return null; end if;
  insert into public.audit_log(actor, school_id, learner_id, action, table_name, new_row)
  values (auth.uid(), r.school_id, r.learner_id, lower(tg_op), 'documents', jsonb_build_object('name', r.name, 'checked', r.checked));
  return null;
end $$;
create trigger audit after insert or update or delete on public.documents for each row execute function private.document_history();

-- A parent decides about a request. After that the school says when the book is ready.
create function private.book_rules() returns trigger
language plpgsql security invoker set search_path = '' as $$
begin
  if current_user <> 'authenticated' then return new; end if; -- the database's own steps, such as a visitor's pretend school
  if old.status = 'asked' and new.status in ('approved','declined') and private.is_guardian(new.learner_id)
    or old.status = 'approved' and new.status = 'ready' and private.is_staff_for(new.learner_id) then return new; end if;
  raise exception 'Not allowed' using errcode = 'insufficient_privilege';
end $$;
create trigger book_rules before update on public.book_requests for each row execute function private.book_rules();

-- ---------- What each person may send ----------
grant insert, delete on public.homework_done, public.goals to authenticated;
grant update (learner_id, subject, mark) on public.goals to authenticated;
grant insert, update on public.learner_plans, public.past_years, public.report_comments to authenticated;
grant delete on public.past_years, public.report_comments, public.awards to authenticated;
grant insert (learner_id, school_id, kind, area, title, place, points, grade, day) on public.awards to authenticated;
grant insert (learner_id, school_id, name, file), update (learner_id, school_id, name, file, checked) on public.documents to authenticated;
grant insert (learner_id, school_id, title), update (status), delete on public.book_requests to authenticated;
grant insert (learner_id, school_id, reader, message), update (reply), delete on public.help_requests to authenticated;

revoke all on function private.is_self(uuid), private.is_class_teacher_of(uuid), private.is_visitor(), private.document_rules(), private.document_history(), private.book_rules() from public;
grant execute on function private.is_self(uuid), private.is_class_teacher_of(uuid), private.is_visitor() to authenticated;

-- ---------- Rules ----------
create function private.homework_for(p_homework uuid, p_learner uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.homework h join public.enrolments e on e.class_id = h.class_id where h.id = p_homework and e.learner_id = p_learner)
$$;
revoke all on function private.homework_for(uuid, uuid) from public;
grant execute on function private.homework_for(uuid, uuid) to authenticated;
create policy read_done on public.homework_done for select to authenticated using (private.is_family(learner_id) or private.is_staff_for(learner_id));
create policy add_done on public.homework_done for insert to authenticated with check (private.is_family(learner_id) and private.homework_for(homework_id, learner_id));
create policy drop_done on public.homework_done for delete to authenticated using (private.is_family(learner_id));

create policy read_goal on public.goals for select to authenticated using (private.is_family(learner_id) or private.is_staff_for(learner_id));
create policy add_goal on public.goals for insert to authenticated with check (private.is_family(learner_id));
create policy edit_goal on public.goals for update to authenticated using (private.is_family(learner_id)) with check (private.is_family(learner_id));
create policy drop_goal on public.goals for delete to authenticated using (private.is_family(learner_id));

create policy read_plan on public.learner_plans for select to authenticated using (private.is_family(learner_id));
create policy add_plan on public.learner_plans for insert to authenticated with check (private.is_family(learner_id));
create policy edit_plan on public.learner_plans for update to authenticated using (private.is_family(learner_id)) with check (private.is_family(learner_id));

do $$ declare t text; begin
  foreach t in array array['awards','past_years','report_comments'] loop
    execute format('create policy read_it on public.%I for select to authenticated using (private.is_family(learner_id) or private.is_staff_for(learner_id))', t);
    execute format('create policy add_it on public.%I for insert to authenticated with check (private.is_staff_for(learner_id))', t);
    execute format('create policy drop_it on public.%I for delete to authenticated using (private.is_staff_for(learner_id))', t);
  end loop;
end $$;
create policy edit_it on public.past_years for update to authenticated using (private.is_staff_for(learner_id)) with check (private.is_staff_for(learner_id));
-- Only the class teacher or the principal writes the comment for a term
drop policy add_it on public.report_comments;
drop policy drop_it on public.report_comments;
create policy add_it on public.report_comments for insert to authenticated with check (private.is_class_teacher_of(learner_id) or private.has_role(school_id, 'principal'));
create policy edit_it on public.report_comments for update to authenticated using (private.is_class_teacher_of(learner_id) or private.has_role(school_id, 'principal')) with check (private.is_class_teacher_of(learner_id) or private.has_role(school_id, 'principal'));
create policy drop_it on public.report_comments for delete to authenticated using (private.is_class_teacher_of(learner_id) or private.has_role(school_id, 'principal'));

create policy read_document on public.documents for select to authenticated using (private.is_family(learner_id) or private.has_role(school_id, 'principal'));
create policy add_document on public.documents for insert to authenticated with check (private.is_guardian(learner_id));
create policy edit_document on public.documents for update to authenticated using (private.is_guardian(learner_id) or private.has_role(school_id, 'principal')) with check (private.is_guardian(learner_id) or private.has_role(school_id, 'principal'));

create policy read_book on public.book_requests for select to authenticated using (private.is_family(learner_id) or private.is_staff_for(learner_id));
create policy ask_book on public.book_requests for insert to authenticated with check (private.is_family(learner_id));
create policy edit_book on public.book_requests for update to authenticated using (private.is_guardian(learner_id) or private.is_staff_for(learner_id)) with check (private.is_guardian(learner_id) or private.is_staff_for(learner_id));
create policy drop_book on public.book_requests for delete to authenticated using (status = 'asked' and private.is_family(learner_id));

-- Read only by the learner and the person they chose. Not by parents and not by other staff.
create policy read_help on public.help_requests for select to authenticated using (private.is_self(learner_id)
  or case reader when 'teacher' then private.is_class_teacher_of(learner_id) else private.has_role(school_id, 'principal') end);
create policy ask_help on public.help_requests for insert to authenticated with check (private.is_self(learner_id));
create policy answer_help on public.help_requests for update to authenticated
  using (case reader when 'teacher' then private.is_class_teacher_of(learner_id) else private.has_role(school_id, 'principal') end)
  with check (case reader when 'teacher' then private.is_class_teacher_of(learner_id) else private.has_role(school_id, 'principal') end);
create policy drop_help on public.help_requests for delete to authenticated using (private.is_self(learner_id));

create policy read_quiz on public.quizzes for select to authenticated using (private.runs_class(class_id) or private.teaches(class_id) or private.family_in_class(class_id));

-- ---------- Quizzes ----------
create function private.add_quiz(p_class uuid, p_subject text, p_term int, p_title text, p_questions jsonb) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := gen_random_uuid(); q jsonb; clean jsonb := '[]'; ans int[] := '{}';
begin
  if not (private.runs_class(p_class) or private.teaches(p_class, p_subject)) then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  if jsonb_typeof(p_questions) is distinct from 'array' or jsonb_array_length(p_questions) not between 1 and 20 then raise exception 'Questions' using errcode = 'check_violation'; end if;
  for q in select * from jsonb_array_elements(p_questions) loop
    if jsonb_typeof(q->'o') is distinct from 'array' or length(trim(coalesce(q->>'q', ''))) not between 1 and 300 or jsonb_array_length(q->'o') not between 2 and 5
      or coalesce(q->>'a', '') !~ '^[0-4]$' or (q->>'a')::int >= jsonb_array_length(q->'o')
      or exists (select 1 from jsonb_array_elements(q->'o') o where jsonb_typeof(o) <> 'string' or length(trim(o #>> '{}')) not between 1 and 200) then
      raise exception 'Questions' using errcode = 'check_violation'; end if;
    clean := clean || jsonb_build_object('q', trim(q->>'q'), 'o', q->'o');
    ans := ans || (q->>'a')::int;
  end loop;
  insert into public.assessments(id, class_id, subject, term, name, weight, released) values (v, p_class, p_subject, p_term, 'Quiz: ' || left(trim(p_title), 80), 5, true);
  insert into public.quizzes(id, class_id, subject, title, questions) values (v, p_class, p_subject, left(trim(p_title), 80), clean);
  insert into private.quiz_answers values (v, ans);
  return v;
end $$;

-- Marks the quiz, writes the mark in the mark book and gives the right answers. Works once for each learner.
create function private.hand_in_quiz(p_quiz uuid, p_answers int[]) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare z public.quizzes; l uuid; ans int[]; n int; good int;
begin
  select * into z from public.quizzes where id = p_quiz;
  select e.learner_id into l from public.enrolments e where e.class_id = z.class_id and e.left_on is null and private.is_self(e.learner_id);
  if l is null then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  select answers into ans from private.quiz_answers where quiz_id = p_quiz; n := cardinality(ans);
  if cardinality(p_answers) is distinct from n then raise exception 'Answer every question' using errcode = 'check_violation'; end if;
  select count(*) into good from generate_subscripts(ans, 1) i where ans[i] = p_answers[i];
  insert into public.marks(assessment_id, learner_id, class_id, mark) values (p_quiz, l, z.class_id, round(100.0 * good / n));
  return jsonb_build_object('right', good, 'total', n, 'answers', to_jsonb(ans));
end $$;

-- Only while nobody has handed it in
create function private.drop_quiz(p_quiz uuid) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.quizzes q where q.id = p_quiz and (private.runs_class(q.class_id) or private.teaches(q.class_id, q.subject))) then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  if exists (select 1 from public.marks where assessment_id = p_quiz) then raise exception 'Has marks' using errcode = 'P0001', hint = 'quiz_used'; end if;
  delete from public.assessments where id = p_quiz;
end $$;

-- Who teaches this class: names and subjects only, for its learners and their parents
create function private.class_staff(p_class uuid) returns table (subject text, name text, is_class_teacher boolean)
language sql stable security definer set search_path = '' as $$
  select t.subject, p.full_name, t.is_class_teacher from public.class_teachers t join public.profiles p on p.id = t.user_id
  join public.memberships m on m.school_id = t.school_id and m.user_id = t.user_id and m.role = 'teacher' and m.active
  where t.class_id = p_class and private.family_in_class(p_class) order by t.subject
$$;

create function public.add_quiz(p_class uuid, p_subject text, p_term int, p_title text, p_questions jsonb) returns uuid language sql security invoker set search_path = '' as $$ select private.add_quiz(p_class, p_subject, p_term, p_title, p_questions) $$;
create function public.hand_in_quiz(p_quiz uuid, p_answers int[]) returns jsonb language sql security invoker set search_path = '' as $$ select private.hand_in_quiz(p_quiz, p_answers) $$;
create function public.drop_quiz(p_quiz uuid) returns void language sql security invoker set search_path = '' as $$ select private.drop_quiz(p_quiz) $$;
create function public.class_staff(p_class uuid) returns table (subject text, name text, is_class_teacher boolean) language sql stable security invoker set search_path = '' as $$ select * from private.class_staff(p_class) $$;
revoke all on function private.add_quiz(uuid, text, int, text, jsonb), private.hand_in_quiz(uuid, int[]), private.drop_quiz(uuid), private.class_staff(uuid),
  public.add_quiz(uuid, text, int, text, jsonb), public.hand_in_quiz(uuid, int[]), public.drop_quiz(uuid), public.class_staff(uuid) from public, anon, authenticated;
grant execute on function private.add_quiz(uuid, text, int, text, jsonb), private.hand_in_quiz(uuid, int[]), private.drop_quiz(uuid), private.class_staff(uuid),
  public.add_quiz(uuid, text, int, text, jsonb), public.hand_in_quiz(uuid, int[]), public.drop_quiz(uuid), public.class_staff(uuid) to authenticated;

-- ---------- Visitors: something to see on every new page ----------
alter function private.start_trial() rename to start_trial_base;
revoke all on function private.start_trial_base() from public, anon, authenticated;

create function private.fill_trial(s uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); day0 date := (now() at time zone 'Africa/Johannesburg')::date; yr int := extract(year from day0);
  c9 uuid; c12 uuid; thabo uuid; lerato uuid; x record; z uuid; g int; subs text[]; pre jsonb;
begin
  select id into c9 from public.classes where school_id = s and grade = 9;
  select id into c12 from public.classes where school_id = s and grade = 12;
  select id into thabo from public.learners where school_id = s and admission_no = '1';
  select id into lerato from public.learners where school_id = s and admission_no = '9';
  update public.class_teachers set is_class_teacher = true where class_id = c12;
  update public.learners set date_of_birth = make_date(yr - case id when thabo then 15 else 18 end, 5, 12) where id in (thabo, lerato);

  -- Three terms of marks in every subject
  with a as (insert into public.assessments(class_id, subject, term, name, weight, released)
      select c.id, u.sub, t, 'Term test', 40, true from public.classes c
      cross join lateral unnest(case when c.id = c9 then array['Mathematics','isiZulu','English','Natural Sciences','Technology','Social Sciences','Life Orientation']
        else array['Mathematics','English','Physical Sciences','isiZulu','Life Sciences','Geography','Life Orientation'] end) u(sub)
      cross join generate_series(1, 3) t where c.id in (c9, c12) and not (u.sub = 'Mathematics' and t = 1) returning id, class_id, subject, term)
  insert into public.marks(assessment_id, learner_id, class_id, mark)
    select a.id, l.id, a.class_id, greatest(22, least(96, (array[66,79,48,88,56,72,42,83,71,54,75,78,52,41,64,70])[l.admission_no::int]
      + abs(hashtext(a.subject || l.admission_no)) % 17 - 7 + (a.term - 2) * 2 + abs(hashtext(a.subject || a.term || l.admission_no)) % 7 - 3))
    from a join public.enrolments e on e.class_id = a.class_id join public.learners l on l.id = e.learner_id;

  -- Earlier years, from Grade 1
  for x in select thabo id, 8 top, 62 base union all select lerato, 11, 66 loop
    for g in 1..x.top loop
      subs := case when g < 4 then array['isiZulu','English','Mathematics','Life Skills'] when g < 7 then array['isiZulu','English','Mathematics','Natural Sciences and Technology','Social Sciences','Life Skills']
        when g < 10 then array['isiZulu','English','Mathematics','Natural Sciences','Social Sciences','Technology','Economic and Management Sciences','Life Orientation','Creative Arts']
        else array['isiZulu','English','Mathematics','Life Orientation','Physical Sciences','Life Sciences','Geography'] end;
      insert into public.past_years(learner_id, school_id, year, grade, school_name, attendance, subjects)
        select x.id, s, yr - x.top - 1 + g, g, case when g < 8 then 'Acacia Primary' else 'Thornveld Combined School' end, 91 + abs(hashtext(g::text || x.top)) % 8,
          (select jsonb_object_agg(u, x.base + g / 2 + abs(hashtext(u || x.top)) % 15 - 5 + abs(hashtext(u || g)) % 7 - 3) from unnest(subs) u);
    end loop;
  end loop;

  insert into public.awards(learner_id, school_id, kind, area, title, place, points, grade, day) values
    (thabo, s, 'achievement', 'Soccer', 'Under 14 league', '2nd', 0, 7, make_date(yr - 2, 9, 5)), (thabo, s, 'achievement', 'Technology', 'Best working model', '1st', 0, 8, make_date(yr - 1, 8, 20)),
    (thabo, s, 'achievement', 'Soccer', 'Under 15 captain', '', 0, 9, make_date(yr, 1, 20)), (thabo, s, 'merit', '', 'Helped a new classmate settle in', '', 5, 9, day0 - 6),
    (lerato, s, 'achievement', 'Debating', 'Inter-school debate', '1st', 0, 9, make_date(yr - 3, 5, 18)), (lerato, s, 'achievement', 'Debating', 'Provincial finalist', '4th', 0, 11, make_date(yr - 1, 6, 2)),
    (lerato, s, 'achievement', 'Leadership', 'Deputy head girl', '', 0, 12, make_date(yr, 1, 20)), (lerato, s, 'merit', '', 'Tutored Grade 9 learners in Mathematics', '', 10, 12, day0 - 4);
  insert into public.report_comments(learner_id, school_id, year, term, comment) values
    (thabo, s, yr, 2, 'Thabo works well in a team. He should show every step in Mathematics.'), (lerato, s, yr, 2, 'Lerato is focused and helps others. A little more practice in Physical Sciences will lift her marks.');
  insert into public.goals(learner_id, subject, mark) values (thabo, 'Mathematics', 75), (lerato, 'Physical Sciences', 75);
  insert into public.learner_plans(learner_id, interests, about) values (thabo, array['hands','tech'], ''), (lerato, array['numbers','tech'], '');
  insert into public.documents(learner_id, school_id, name, checked) select l, s, n, n <> 'Proof of residence' from unnest(array[thabo, lerato]) l, unnest(array['Birth certificate','Latest school report','Proof of residence']) n;
  insert into public.book_requests(learner_id, school_id, title) values (thabo, s, 'A Grade 9 Technology workbook');
  insert into public.homework(school_id, class_id, subject, title, details, due, created_by, kind) values
    (s, c9, 'Mathematics', 'Graphs and functions', 'Everything from this term.', day0 + 9, me, 'test'), (s, c12, 'Mathematics', 'Paper 1', 'Bring your calculator.', day0 + 12, me, 'exam');
  insert into public.notices(school_id, class_id, title, body, day, created_by) values (s, null, 'Career day', 'Universities, TVET colleges and local employers visit the school.', day0 + 15, me);

  for x in select c9 c, 'Straight-line graphs' t, '[{"q":"What is the gradient of y = 3x + 2?","o":["2","3","5"]},{"q":"Where does y = 3x + 2 cross the y-axis?","o":["At 2","At 3","At 0"]},{"q":"Which line is steeper?","o":["y = x + 9","y = 4x","y = 2x + 1"]}]'::jsonb q, array[1,0,1] a
    union all select c12, 'Calculus basics', '[{"q":"What is the derivative of x squared?","o":["x","2x","2"]},{"q":"What is the gradient at a turning point?","o":["0","1","It has none"]},{"q":"What is the derivative of the number 7?","o":["7","1","0"]}]', array[1,0,2] loop
    z := gen_random_uuid();
    insert into public.assessments(id, class_id, subject, term, name, weight, released) values (z, x.c, 'Mathematics', 3, 'Quiz: ' || x.t, 5, true);
    insert into public.quizzes(id, class_id, subject, title, questions) values (z, x.c, 'Mathematics', x.t, x.q);
    insert into private.quiz_answers values (z, x.a);
  end loop;
end $$;

create function private.start_trial() returns void
language plpgsql security definer set search_path = '' as $$
declare had boolean := exists (select 1 from private.trials where user_id = auth.uid());
begin
  perform private.start_trial_base(); -- also decides whether this person may have a pretend school
  if not had and not exists (select 1 from public.past_years y join private.trials t on t.school_id = y.school_id where t.user_id = auth.uid()) then
    perform private.fill_trial((select m.school_id from public.memberships m where m.user_id = auth.uid() and m.role = 'principal')); end if;
end $$;
revoke all on function private.fill_trial(uuid), private.start_trial() from public, anon, authenticated;
grant execute on function private.start_trial() to authenticated;
