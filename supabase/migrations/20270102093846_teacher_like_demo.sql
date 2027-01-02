-- The Teacher portal as in the demo: notes with a lesson plan, names on notes and messages, teams led by someone without an account,
-- one list with the marks and attendance of a class, learners added to a team by their teacher, and the demo's own story in the pretend school.

alter table public.lesson_plans add column notes text not null default '' check (length(notes) <= 3000);

-- ---------- Who wrote it ----------
-- Kept with the note or message, so the name is still right when that person has left the school. Nobody can type it in.
alter table public.awards add column writer text not null default '';
alter table public.thread_messages add column writer text not null default '';
update public.awards a set writer = coalesce(p.full_name, '') from public.profiles p where p.id = a.created_by;
update public.thread_messages a set writer = coalesce(p.full_name, '') from public.profiles p where p.id = a.created_by;
create function private.sign_writer() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.writer = '' then new.writer := coalesce((select full_name from public.profiles where id = auth.uid()), ''); end if;
  return new;
end $$;
create trigger sign_writer before insert on public.awards for each row execute function private.sign_writer();
create trigger sign_writer before insert on public.thread_messages for each row execute function private.sign_writer();

-- ---------- Teams ----------
-- leader: a name, for a team whose coach has no account
alter table public.teams alter column coach_id drop not null, add column leader text not null default '' check (length(leader) <= 80);
-- Every team of the school for a teacher, with only the learners this teacher teaches
create function private.school_teams(p_school uuid) returns table (id uuid, name text, days smallint[], starts time, ends time, place text, practice text, coach text, learners uuid[])
language sql stable security definer set search_path = '' as $$
  select t.id, t.name, t.days, t.starts, t.ends, t.place, t.practice, coalesce(nullif(t.leader, ''), p.full_name, ''),
    array(select m.learner_id from public.team_members m join public.enrolments e on e.learner_id = m.learner_id and e.left_on is null where m.team_id = t.id and private.teaches(e.class_id))
  from public.teams t left join public.profiles p on p.id = t.coach_id where t.school_id = p_school and private.has_role(p_school, 'teacher') order by t.name
$$;
create function public.school_teams(p_school uuid) returns table (id uuid, name text, days smallint[], starts time, ends time, place text, practice text, coach text, learners uuid[]) language sql stable security invoker set search_path = '' as $$ select * from private.school_teams(p_school) $$;
create function private.join_team(p_team uuid, p_learner uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare s uuid;
begin
  select t.school_id into s from public.teams t join public.enrolments e on e.learner_id = p_learner and e.left_on is null and e.school_id = t.school_id where t.id = p_team and private.teaches(e.class_id);
  if s is null then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  insert into public.team_members(team_id, learner_id, school_id) values (p_team, p_learner, s) on conflict do nothing;
end $$;
create function public.join_team(p_team uuid, p_learner uuid) returns void language sql security invoker set search_path = '' as $$ select private.join_team(p_team, p_learner) $$;

-- The coach's name next to the team, for the report card
drop function public.class_teams(uuid); drop function private.class_teams(uuid);
create function private.class_teams(p_class uuid) returns table (team text, practice text, learner_id uuid, name text, coach text)
language sql stable security definer set search_path = '' as $$
  select t.name, t.practice, l.id, l.first_name || ' ' || l.last_name, coalesce(nullif(t.leader, ''), p.full_name, '') from public.enrolments e
  join public.team_members m on m.learner_id = e.learner_id join public.teams t on t.id = m.team_id join public.learners l on l.id = e.learner_id left join public.profiles p on p.id = t.coach_id
  where e.class_id = p_class and e.left_on is null and (private.runs_class(p_class) or private.teaches(p_class)) order by t.name, l.last_name, l.first_name
$$;
create function public.class_teams(p_class uuid) returns table (team text, practice text, learner_id uuid, name text, coach text) language sql stable security invoker set search_path = '' as $$ select * from private.class_teams(p_class) $$;

-- ---------- One list with the marks and attendance of each learner in these classes ----------
-- marks: {subject: {term: mark}}. A teacher gets the subjects they teach, a class teacher and the principal every subject
create function private.class_book(p_classes uuid[], p_from date) returns table (class_id uuid, learner_id uuid, first_name text, last_name text, no text, year_att int, term_att int, marks jsonb)
language sql stable security definer set search_path = '' as $$
  with cs as materialized (select c.id from public.classes c where c.id = any(p_classes) and (private.runs_class(c.id) or private.teaches(c.id))),
  xs as materialized (select x.id, x.weight, x.term, x.subject from public.assessments x join cs on cs.id = x.class_id where private.runs_class(x.class_id) or private.teaches(x.class_id, x.subject, true)),
  att as (select a.learner_id, a.class_id, round(100.0 * count(*) filter (where a.status <> 'absent') / count(*))::int y,
      round(100.0 * count(*) filter (where a.status <> 'absent' and a.day >= p_from) / nullif(count(*) filter (where a.day >= p_from), 0))::int t
    from public.attendance a join cs on cs.id = a.class_id group by a.learner_id, a.class_id),
  mk as (select m.learner_id, m.class_id, xs.subject, xs.term, round(sum(m.mark * xs.weight) / sum(xs.weight))::int v from public.marks m join xs on xs.id = m.assessment_id where m.mark is not null group by 1, 2, 3, 4),
  sj as (select learner_id, class_id, subject, jsonb_object_agg(term, v) o from mk group by 1, 2, 3),
  al as (select learner_id, class_id, jsonb_object_agg(subject, o) o from sj group by 1, 2)
  select e.class_id, l.id, l.first_name, l.last_name, l.admission_no, att.y, att.t, coalesce(al.o, '{}')
  from public.enrolments e join cs on cs.id = e.class_id join public.learners l on l.id = e.learner_id
  left join att on att.learner_id = e.learner_id and att.class_id = e.class_id left join al on al.learner_id = e.learner_id and al.class_id = e.class_id
  where e.left_on is null order by l.last_name, l.first_name, l.id
$$;
create function public.class_book(p_classes uuid[], p_from date) returns table (class_id uuid, learner_id uuid, first_name text, last_name text, no text, year_att int, term_att int, marks jsonb) language sql stable security invoker set search_path = '' as $$ select * from private.class_book(p_classes, p_from) $$;

-- ---------- What a teacher did here, to estimate the time it saved ----------
-- A visitor starts counting when the visit starts
create function private.my_work(p_from date, p_term int) returns jsonb
language sql stable security definer set search_path = '' as $$
  with f as materialized (select coalesce((select max(started_at) from private.trials where user_id = (select auth.uid())), p_from::timestamp at time zone 'Africa/Johannesburg') at)
  select jsonb_build_object('registers', (select count(distinct (a.class_id, a.day)) from public.attendance a, f where a.recorded_by = (select auth.uid()) and a.recorded_at > f.at),
    'marks', (select count(*) from public.marks m, f where m.recorded_by = (select auth.uid()) and m.recorded_at > f.at and m.mark is not null),
    'comments', (select count(*) from public.report_comments r join public.enrolments e on e.learner_id = r.learner_id and e.left_on is null join public.classes c on c.id = e.class_id and c.year = r.year
      join public.class_teachers t on t.class_id = c.id and t.user_id = (select auth.uid()) and t.is_class_teacher where r.term = p_term and private.has_role(t.school_id, 'teacher')))
$$;
create function public.my_work(p_from date, p_term int) returns jsonb language sql stable security invoker set search_path = '' as $$ select private.my_work(p_from, p_term) $$;
create index if not exists attendance_recorded on public.attendance(recorded_by, recorded_at);
create index if not exists marks_recorded on public.marks(recorded_by, recorded_at);

-- ---------- The pretend school: a quiz that was already done counts in the mark book once a visitor hands it in, as in the demo ----------
create or replace function private.hand_in_quiz(p_quiz uuid, p_answers int[]) returns jsonb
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
  update public.assessments set weight = 5 where id = p_quiz and weight < 1;
  return jsonb_build_object('right', good, 'total', n, 'answers', to_jsonb(ans));
end $$;

-- The demo's own classes and its story for the teacher. Numbers by admission number:
-- b born, m marks by subject and term, a the nine Mathematics tasks, w and t how often away this year and this term (of 1000), p earlier years
create function private.fill_trial_classes(s uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); day0 date := (now() at time zone 'Africa/Johannesburg')::date; yr int := extract(year from day0); w int := extract(isodow from day0); tb date := least(date_trunc('quarter', day0)::date, day0 - 33);
  c9 uuid; c12 uuid; c4 uuid; bongani uuid; fatima uuid; z uuid;
  subs jsonb := '{"12A":["isiZulu","English","Mathematics","Life Orientation","Physical Sciences","Life Sciences","Geography"],"g0":[],"g1":["isiZulu","English","Mathematics","Life Skills"],"g2":["isiZulu","English","Mathematics","Life Skills"],"g3":["isiZulu","English","Mathematics","Life Skills"],"g4":["isiZulu","English","Mathematics","Natural Sciences and Technology","Social Sciences","Life Skills"],"g5":["isiZulu","English","Mathematics","Natural Sciences and Technology","Social Sciences","Life Skills"],"g6":["isiZulu","English","Mathematics","Natural Sciences and Technology","Social Sciences","Life Skills"],"g7":["isiZulu","English","Mathematics","Natural Sciences","Social Sciences","Technology","Economic and Management Sciences","Life Orientation","Creative Arts"],"g8":["isiZulu","English","Mathematics","Natural Sciences","Social Sciences","Technology","Economic and Management Sciences","Life Orientation","Creative Arts"],"g9":["isiZulu","English","Mathematics","Natural Sciences","Social Sciences","Technology","Economic and Management Sciences","Life Orientation","Creative Arts"],"g10":["isiZulu","English","Mathematics","Life Orientation","Physical Sciences","Life Sciences","Geography"],"g11":["isiZulu","English","Mathematics","Life Orientation","Physical Sciences","Life Sciences","Geography"],"9B":["isiZulu","English","Mathematics","Natural Sciences","Social Sciences","Technology","Economic and Management Sciences","Life Orientation","Creative Arts"],"4A":["isiZulu","English","Mathematics","Natural Sciences and Technology","Social Sciences","Life Skills"],"sc":["Thornveld Combined School","Riverbend Secondary","Acacia Primary","Little Steps Primary"]}';
  kids jsonb := '{"9":{"b":[-18,3,17],"m":[[78,75,79],[80,78,80],[65,65,69],[63,62,66],[71,72,74],[70,70,68],[75,72,80]],"w":20,"t":50,"a":[62,67,64,62,69,64,69,null,null]},"10":{"b":[-18,2,12],"m":[[57,56,54],[55,55,54],[54,53,52],[54,51,51],[52,57,53],[57,56,55],[56,54,58]],"w":80,"t":0,"a":[55,50,56,51,51,56,52,null,null],"p":[[0,-12,0,91,[]],[1,-11,0,95,[58,53,49,54]],[2,-10,0,93,[58,56,55,50]],[3,-9,0,94,[52,56,52,49]],[4,-8,0,94,[57,54,56,56,55,54]],[5,-7,0,94,[60,56,51,58,57,56]],[6,-6,0,94,[56,56,52,56,56,51]],[7,-5,0,95,[58,60,55,56,51,61,63,51,61]],[8,-4,0,92,[58,58,56,57,53,61,59,52,59]],[9,-3,0,93,[59,58,55,59,54,61,57,52,57]],[10,-2,0,94,[60,60,55,57,56,57,60]],[11,-1,0,91,[57,58,54,55,59,58,59]]]},"11":{"b":[-17,3,10],"m":[[72,73,77],[72,74,74],[73,76,75],[80,80,80],[76,74,81],[87,84,87],[75,76,74]],"w":10,"t":0,"a":[73,72,74,76,75,77,75,null,null],"p":[[0,-12,0,97,[]],[1,-11,0,97,[73,76,71,74]],[2,-10,0,101,[71,72,72,70]],[3,-9,0,99,[70,78,78,77]],[4,-8,0,100,[70,79,76,81,74,76]],[5,-7,0,97,[71,78,76,79,77,72]],[6,-6,0,100,[74,79,74,81,76,78]],[7,-5,0,101,[73,77,79,85,82,77,70,84,79]],[8,-4,0,97,[73,75,81,84,80,83,73,85,82]],[9,-3,0,97,[73,77,78,85,79,83,74,81,81]],[10,-2,0,97,[73,79,80,81,80,84,75]],[11,-1,0,101,[75,77,78,83,81,90,79]]]},"12":{"b":[-18,6,11],"m":[[76,76,76],[86,84,84],[89,91,90],[84,82,88],[80,83,84],[82,85,85],[76,77,81]],"w":10,"t":0,"a":[87,86,92,89,90,93,90,null,null],"p":[[0,-12,1,97,[]],[1,-11,1,98,[77,82,81,81]],[2,-10,1,96,[77,84,82,79]],[3,-9,1,96,[74,86,83,79]],[4,-8,1,96,[80,80,91,75,76,77]],[5,-7,1,100,[77,79,92,79,77,82]],[6,-6,1,96,[79,87,91,82,83,76]],[7,-5,1,98,[82,86,90,86,77,86,88,82,80]],[8,-4,1,96,[82,83,92,84,84,79,85,83,83]],[9,-3,1,98,[81,83,90,82,79,82,89,84,80]],[10,-2,0,99,[83,88,94,87,83,85,81]],[11,-1,0,97,[78,88,94,83,80,87,84]]]},"13":{"b":[-18,3,16],"m":[[49,42,32],[51,44,32],[59,49,39],[53,45,36],[55,47,41],[55,45,35],[53,45,34]],"w":200,"t":300,"a":[60,58,60,48,51,48,39,null,null],"p":[[0,-12,0,87,[]],[1,-11,0,84,[68,71,77,72]],[2,-10,0,87,[68,71,71,68]],[3,-9,0,84,[68,69,75,64]],[4,-8,0,85,[66,62,73,69,73,64]],[5,-7,0,88,[64,64,73,60,68,69]],[6,-6,0,88,[67,65,71,64,68,67]],[7,-5,0,86,[65,64,69,63,69,69,63,61,59]],[8,-4,0,84,[63,62,69,64,65,64,66,61,56]],[9,-3,0,84,[58,62,63,65,66,59,62,63,61]],[10,-2,0,87,[59,59,62,61,57,62,61]],[11,-1,0,87,[60,56,63,59,57,61,62]]]},"14":{"b":[-18,6,16],"m":[[38,40,38],[34,34,35],[41,40,39],[35,38,40],[37,38,36],[33,33,31],[42,39,42]],"w":90,"t":0,"a":[41,39,42,37,42,40,39,null,null],"p":[[0,-12,0,88,[]],[1,-11,0,88,[36,31,39,38]],[2,-10,0,90,[40,32,35,39]],[3,-9,0,90,[38,38,35,37]],[4,-8,0,90,[40,36,41,44,41,35]],[5,-7,0,89,[40,35,41,40,40,38]],[6,-6,0,91,[42,38,42,42,44,40]],[7,-5,0,89,[37,34,40,43,47,46,38,40,44]],[8,-4,0,92,[40,35,42,47,49,40,39,44,42]],[9,-3,0,92,[40,35,41,47,48,40,43,40,48]],[10,-2,0,92,[41,40,46,40,38,41,43]],[11,-1,0,89,[45,41,43,38,39,41,45]]]},"15":{"b":[-17,7,10],"m":[[67,69,67],[70,68,73],[65,67,63],[58,59,56],[57,60,62],[61,62,61],[67,67,69]],"w":50,"t":100,"a":[63,64,68,69,69,65,63,null,null],"p":[[0,-12,0,97,[]],[1,-11,0,95,[66,66,62,61]],[2,-10,0,98,[62,64,62,56]],[3,-9,0,97,[66,65,61,57]],[4,-8,0,95,[69,66,62,69,59,57]],[5,-7,0,96,[69,71,64,65,61,62]],[6,-6,0,94,[67,71,65,64,58,62]],[7,-5,0,98,[68,69,68,71,64,66,69,62,66]],[8,-4,0,97,[71,69,69,70,65,66,65,62,64]],[9,-3,0,95,[71,72,67,65,62,71,69,59,64]],[10,-2,0,98,[67,73,65,65,63,70,70]],[11,-1,0,97,[73,70,70,59,62,67,67]]]},"16":{"b":[-17,5,11],"m":[[69,72,68],[78,76,74],[72,70,71],[73,75,75],[78,78,74],[73,77,79],[69,71,68]],"w":30,"t":0,"a":[72,71,72,72,73,67,71,null,null],"p":[[0,-12,0,98,[]],[1,-11,0,98,[68,71,72,73]],[2,-10,0,98,[65,74,69,70]],[3,-9,0,98,[68,75,69,70]],[4,-8,0,96,[67,74,72,78,78,69]],[5,-7,0,99,[71,76,69,73,77,73]],[6,-6,0,99,[75,73,74,73,72,75]],[7,-5,0,98,[72,76,71,73,75,76,79,76,78]],[8,-4,0,97,[69,81,71,73,79,75,79,76,74]],[9,-3,0,95,[76,74,76,74,80,75,80,79,78]],[10,-2,0,96,[72,75,74,76,82,77,73]],[11,-1,0,96,[75,77,73,78,80,76,73]]]},"1":{"b":[-14,5,15],"m":[[55,58,58],[46,48,53],[60,60,65],[42,44,43],[58,60,64],[71,74,76],[52,53,53],[57,56,57],[77,78,80]],"w":40,"t":0,"a":[62,57,62,58,57,63,65,null,null]},"2":{"b":[-15,4,14],"m":[[68,68,70],[72,70,70],[70,70,68],[84,84,86],[73,74,71],[75,76,79],[72,74,70],[68,67,68],[73,74,79]],"w":20,"t":100,"a":[68,72,69,69,75,67,68,null,null],"p":[[0,-9,2,99,[]],[1,-8,2,100,[68,71,69,68]],[2,-7,2,100,[74,73,76,70]],[3,-6,2,98,[73,71,70,68]],[4,-5,2,100,[73,75,72,80,76,68]],[5,-4,2,97,[70,75,77,77,75,70]],[6,-3,2,96,[72,69,77,81,75,72]],[7,-2,0,99,[69,75,72,88,75,75,74,75,75]],[8,-1,0,96,[70,73,71,87,80,78,77,76,79]]]},"3":{"b":[-15,1,12],"m":[[43,39,32],[49,41,36],[54,48,38],[50,41,36],[50,41,31],[58,49,45],[46,42,34],[45,41,30],[60,50,47]],"w":120,"t":250,"a":[57,50,55,48,46,49,38,null,null],"p":[[0,-9,0,87,[]],[1,-8,0,88,[63,67,71,72]],[2,-7,0,86,[58,62,69,64]],[3,-6,0,86,[56,59,66,68]],[4,-5,0,86,[56,62,60,62,60,69]],[5,-4,0,87,[52,57,64,55,54,63]],[6,-3,0,89,[53,57,58,57,55,68]],[7,-2,0,87,[51,58,57,53,55,64,55,55,61]],[8,-1,0,87,[47,55,54,51,51,61,57,53,58]]]},"4":{"b":[-15,9,18],"m":[[89,86,88],[80,78,80],[76,80,80],[89,88,88],[78,81,83],[80,79,82],[86,83,83],[85,84,85],[85,84,81]],"w":10,"t":0,"a":[79,74,76,78,82,79,80,null,null],"p":[[0,-9,0,99,[]],[1,-8,0,101,[88,84,81,80]],[2,-7,0,99,[83,79,81,81]],[3,-6,0,100,[89,78,80,78]],[4,-5,0,97,[86,85,80,85,84,86]],[5,-4,0,99,[87,81,80,88,83,84]],[6,-3,0,97,[85,82,85,84,80,79]],[7,-2,0,97,[87,86,81,95,87,81,85,88,84]],[8,-1,0,97,[88,81,84,95,83,88,88,87,83]]]},"5":{"b":[-14,3,18],"m":[[41,38,44],[41,41,39],[35,33,38],[38,37,40],[41,38,37],[55,59,56],[42,39,39],[41,44,39],[57,59,54]],"w":60,"t":50,"a":[33,36,36,36,32,32,38,null,null],"p":[[0,-9,0,91,[]],[1,-8,0,90,[38,37,39,44]],[2,-7,0,93,[37,39,37,47]],[3,-6,0,92,[40,41,37,41]],[4,-5,0,90,[38,42,37,39,42,51]],[5,-4,0,94,[40,44,36,38,37,51]],[6,-3,0,90,[39,45,40,35,44,56]],[7,-2,0,93,[41,44,38,40,42,57,43,41,61]],[8,-1,0,91,[41,46,42,42,42,57,43,48,58]]]},"6":{"b":[-15,8,11],"m":[[70,71,68],[79,75,78],[63,65,68],[65,65,66],[70,71,74],[69,69,71],[67,65,68],[67,71,73],[69,67,65]],"w":50,"t":0,"a":[60,66,63,62,67,65,68,null,null],"p":[[0,-9,0,99,[]],[1,-8,0,97,[64,73,68,67]],[2,-7,0,98,[70,70,64,69]],[3,-6,0,96,[69,76,65,72]],[4,-5,0,95,[73,80,66,74,74,72]],[5,-4,0,98,[69,74,64,72,75,72]],[6,-3,0,96,[68,80,63,68,69,75]],[7,-2,0,96,[72,74,70,70,70,68,70,73,67]],[8,-1,0,99,[72,76,65,65,74,72,71,71,67]]]},"7":{"b":[-15,9,16],"m":[[68,70,65],[73,76,75],[74,77,76],[74,73,74],[75,76,77],[71,71,70],[69,71,68],[70,72,69],[71,71,74]],"w":30,"t":50,"a":[76,73,74,76,79,77,76,null,null],"p":[[0,-9,0,99,[]],[1,-8,0,96,[67,72,72,79]],[2,-7,0,99,[70,74,73,79]],[3,-6,0,100,[70,76,78,79]],[4,-5,0,100,[72,77,79,73,79,76]],[5,-4,0,97,[67,73,75,71,77,81]],[6,-3,0,99,[74,72,80,75,74,79]],[7,-2,0,99,[70,72,79,80,79,74,71,73,71]],[8,-1,0,100,[72,79,79,74,78,72,78,73,72]]]},"8":{"b":[-15,7,16],"m":[[65,65,63],[57,54,56],[65,63,64],[57,56,54],[58,60,61],[58,58,56],[61,61,57],[61,62,62],[66,66,63]],"w":50,"t":100,"a":[63,64,67,60,65,64,64,null,null],"p":[[0,-9,0,97,[]],[1,-8,0,97,[65,59,64,54]],[2,-7,0,99,[62,59,65,55]],[3,-6,0,98,[65,55,66,55]],[4,-5,0,95,[63,59,64,59,63,59]],[5,-4,0,96,[66,56,67,62,59,61]],[6,-3,0,96,[66,56,63,62,57,58]],[7,-2,0,95,[65,62,63,57,60,64,61,69,62]],[8,-1,0,95,[68,59,64,62,66,62,60,69,68]]]},"17":{"b":[-10,3,13],"m":[[70,74,77],[82,82,80],[72,74,69],[72,74,72],[72,75,71],[75,78,77]],"w":70,"t":150},"18":{"b":[-10,4,11],"m":[[76,77,74],[84,84,87],[74,73,73],[76,75,77],[78,77,79],[79,76,75]],"w":0,"t":0,"p":[[0,-4,0,100,[]],[1,-3,0,97,[80,85,80,77]],[2,-2,0,98,[77,82,77,80]],[3,-1,0,100,[81,86,75,81]]]},"19":{"b":[-10,7,15],"m":[[62,62,66],[50,52,53],[53,55,52],[63,62,62],[63,58,61],[62,61,65]],"w":50,"t":50,"p":[[0,-4,0,95,[]],[1,-3,0,97,[62,55,62,62]],[2,-2,0,95,[66,57,61,60]],[3,-1,0,96,[64,61,59,61]]]},"20":{"b":[-9,2,14],"m":[[45,38,33],[40,40,38],[43,38,31],[41,35,27],[38,34,28],[59,56,51]],"w":140,"t":350,"p":[[0,-4,3,90,[]],[1,-3,3,88,[53,52,47,62]],[2,-2,3,89,[52,52,46,57]],[3,-1,0,89,[48,49,51,53]]]},"21":{"b":[-10,6,16],"m":[[73,71,69],[66,68,66],[62,61,63],[66,65,67],[66,66,70],[73,73,70]],"w":30,"t":0,"p":[[0,-4,0,97,[]],[1,-3,0,94,[70,69,61,73]],[2,-2,0,95,[70,71,66,70]],[3,-1,0,96,[70,70,65,75]]]},"22":{"b":[-10,1,14],"m":[[63,65,64],[64,67,67],[63,62,62],[61,63,64],[62,62,64],[57,59,61]],"w":40,"t":150,"p":[[0,-4,0,96,[]],[1,-3,0,96,[68,68,62,64]],[2,-2,0,93,[69,66,63,62]],[3,-1,0,95,[65,67,67,67]]]},"23":{"b":[-10,4,18],"m":[[76,77,75],[85,83,80],[79,78,82],[84,87,90],[80,79,78],[77,74,79]],"w":10,"t":50,"p":[[0,-4,0,101,[]],[1,-3,0,99,[80,85,84,77]],[2,-2,0,97,[79,85,78,78]],[3,-1,0,100,[78,83,82,81]]]},"24":{"b":[-9,6,12],"m":[[54,59,56],[56,53,58],[59,59,62],[57,57,54],[59,58,56],[59,57,61]],"w":20,"t":0,"p":[[0,-4,0,94,[]],[1,-3,0,91,[62,58,61,57]],[2,-2,0,93,[59,56,57,59]],[3,-1,0,94,[60,56,57,61]]]}}';
begin
  select id into c9 from public.classes where school_id = s and grade = 9; select id into c12 from public.classes where school_id = s and grade = 12; select id into c4 from public.classes where school_id = s and grade = 4;
  select id into bongani from public.learners where school_id = s and admission_no = '3'; select id into fatima from public.learners where school_id = s and admission_no = '6';
  update public.learners l set date_of_birth = make_date(yr + (kids->l.admission_no->'b'->>0)::int, (kids->l.admission_no->'b'->>1)::int, least(28, (kids->l.admission_no->'b'->>2)::int)) where l.school_id = s and date_of_birth is null;

  -- Marks. Mathematics has three tasks in each term for the two classes of this teacher
  delete from public.marks m using public.assessments a where a.id = m.assessment_id and a.class_id in (c9, c12) and a.subject = 'Mathematics';
  delete from public.assessments a where a.class_id in (c9, c12) and a.subject = 'Mathematics' and not exists (select 1 from public.quizzes q where q.id = a.id);
  with a as (insert into public.assessments(class_id, subject, term, name, weight, released) select c, 'Mathematics', t, x.n, x.w, true from unnest(array[c9, c12]) c, generate_series(1, 3) t, (values ('Assignment', 25), ('Test', 35), ('Term exam', 40)) x(n, w) returning id, class_id, term, name)
  insert into public.marks(assessment_id, learner_id, class_id, mark) select a.id, l.id, a.class_id, v.m from a join public.enrolments e on e.class_id = a.class_id join public.learners l on l.id = e.learner_id,
    lateral (select (kids->l.admission_no->'a'->>((a.term - 1) * 3 + array_position(array['Assignment','Test','Term exam'], a.name) - 1))::numeric m) v where v.m is not null;
  update public.marks m set mark = (kids->l.admission_no->'m'->(x.n::int - 1)->>(a.term - 1))::numeric from public.assessments a, public.classes c, public.learners l, lateral jsonb_array_elements_text(subs->c.name) with ordinality x(v, n)
    where a.id = m.assessment_id and c.id = a.class_id and c.school_id = s and l.id = m.learner_id and x.v = a.subject and a.name = 'Term test' and a.term <= 3;
  -- Three learners did each quiz already. It counts for next to nothing until a visitor hands it in
  update public.assessments a set weight = 0.01 from public.quizzes q where q.id = a.id and q.class_id in (c9, c12);
  insert into public.marks(assessment_id, learner_id, class_id, mark) select q.id, l.id, q.class_id, x.m from public.quizzes q join public.enrolments e on e.class_id = q.class_id join public.learners l on l.id = e.learner_id
    join (values ('2', 100), ('4', 67), ('6', 100), ('11', 100), ('15', 100)) x(no, m) on x.no = l.admission_no where q.class_id in (c9, c12);

  insert into public.past_years(learner_id, school_id, year, grade, school_name, attendance, subjects)
    select l.id, s, yr + (p->>1)::int, (p->>0)::int, subs->'sc'->>(p->>2)::int, least(100, (p->>3)::int), coalesce((select jsonb_object_agg(k.v, p->4->(k.n::int - 1)) from jsonb_array_elements_text(subs->('g' || (p->>0))) with ordinality k(v, n)), '{}')
    from public.learners l, jsonb_array_elements(kids->l.admission_no->'p') p where l.school_id = s on conflict do nothing;

  -- Every school day of this year, without the holidays. The same share of days away as in the demo
  delete from public.attendance where class_id in (c4, c9, c12);
  insert into public.attendance(learner_id, class_id, day, status)
    with d as (select l.id, e.class_id, l.admission_no k, g.d::date d, g.d >= tb late, count(*) over (partition by l.id) n, count(*) filter (where g.d >= tb) over (partition by l.id) nt
      from public.learners l join public.enrolments e on e.learner_id = l.id and e.left_on is null, generate_series(make_date(yr, 1, 1), day0 - 1, interval '1 day') g(d)
      where l.school_id = s and extract(isodow from g.d) < 6 and not to_char(g.d, 'MMDD') between '0328' and '0407' and not to_char(g.d, 'MMDD') between '0627' and '0720' and not to_char(g.d, 'MMDD') between '0924' and '1005' and (to_char(g.d, 'MMDD') between '0114' and '1209' or g.d >= day0 - 14)),
    -- The share of this term, and for the days before it what is left of the share of the whole year
    x as (select d.id, d.class_id, d.d, case when late then nt else n - nt end days,
        case when late then (kids->k->>'t')::numeric else greatest(0, ((kids->k->>'w')::numeric * n - (kids->k->>'t')::numeric * nt) / (n - nt)) end away,
        row_number() over (partition by d.id, late order by hashtext(k || to_char(d.d, 'MMDD'))) r from d)
    select x.id, x.class_id, x.d, case when x.r <= round(x.days * x.away / 1000.0) then 'absent' when x.r <= round(x.days * x.away / 1000.0) + round(x.days * 0.04) then 'late' else 'present' end from x;

  -- Notes, support, messages
  delete from public.awards where school_id = s and kind = 'concern';
  insert into public.awards(learner_id, school_id, kind, title, grade, day, created_by, created_at, writer) values (bongani, s, 'concern', 'Late three times this week', 9, day0 - 4, me, now() - interval '4 days', 'Mr S. Dlamini');
  update public.awards set writer = case title when 'Helped set up the workshop' then 'Mr K. Pillay' when 'Tutored Grade 10 learners' then 'Ms P. Adams' when 'Kind to a new classmate' then 'Mrs H. van Wyk' else writer end where school_id = s and kind = 'merit';
  update public.support_plans set step = 2, strengths = 'Works well with his hands and is good with younger learners.', barrier = 'Attendance and marks have dropped since Term 1.', support = 'Morning check-in and a study buddy.', review_on = day0 + 9 where learner_id = bongani returning id into z;
  delete from public.support_notes where plan_id = z;
  insert into public.support_notes(plan_id, note, created_by, created_at) values (z, 'Teacher completed SNA 1 with the parent', me, now() - interval '30 days'), (z, 'Referred to the school support team', me, now() - interval '9 days');
  z := gen_random_uuid();
  insert into public.threads(id, learner_id, school_id, reader, topic, resolved, handler, created_by, created_at) values (z, fatima, s, 'teacher', 'Learning', true, 'Mr S. Dlamini', null, now() - interval '9 days');
  insert into public.thread_messages(thread_id, from_school, body, created_by, created_at, writer) values (z, false, 'Could Fatima get extension work?', null, now() - interval '9 days', 'Mrs Essop'), (z, true, 'Yes, I will send Olympiad papers on Fridays.', me, now() - interval '8 days', 'Mr S. Dlamini');
  delete from public.absence_notes where school_id = s and learner_id = fatima;
  insert into public.absence_notes(learner_id, school_id, from_day, to_day, reason, created_by) values (bongani, s, day0, day0, 'Appointment. Dentist, back tomorrow.', null);
  delete from public.slip_signs g using public.slips x, public.learners l where x.id = g.slip_id and l.id = g.learner_id and x.class_id = c9 and l.admission_no = '8';
  update public.slip_signs g set medical = '' from public.slips x where x.id = g.slip_id and x.school_id = s;

  -- Lesson plans
  update public.lesson_plans set done = week < 6, topic = case topic when 'Paper 1 preparation' then 'Trial exam Paper 1 preparation' when 'Paper 2 preparation' then 'Trial exam Paper 2 preparation' else topic end where class_id = c12 and subject = 'Mathematics';
  update public.lesson_plans set term = 3 where class_id in (c9, c12) and subject = 'Mathematics';
  update public.lesson_plans set aim = 'Learners use the first derivative to solve optimisation problems.', prepare = E'Past paper questions, printed\nCalculators', steps = E'Recap: turning points (5 min)\nWorked example: the open box (15 min)\nTwo exam questions in groups (20 min)\nMark and discuss (5 min)' where class_id = c12 and subject = 'Mathematics' and week = 6;

  -- Teams: the demo's own members, and two teams led by other teachers
  select id into z from public.teams where school_id = s and name = 'Netball, senior';
  delete from public.team_members m using public.learners l where l.id = m.learner_id and m.team_id = z and l.admission_no not in ('9','11','13');
  insert into public.team_members(team_id, learner_id, school_id, joined_at) select z, id, s, now() - interval '60 days' from public.learners where school_id = s and admission_no in ('9','11','13') on conflict do nothing;
  z := gen_random_uuid(); insert into public.teams(id, school_id, coach_id, leader, name, days, starts, ends, place) values (z, s, null, 'Mrs A. Fourie', 'Junior choir', array[(w + 5) % 7 + 1, w % 7 + 1]::smallint[], '13:45', '14:30', 'Music room');
  insert into public.team_members(team_id, learner_id, school_id, joined_at) select z, id, s, now() - interval '60 days' from public.learners where school_id = s and admission_no in ('17','19','23');
  z := gen_random_uuid(); insert into public.teams(id, school_id, coach_id, leader, name, days, starts, ends, place) values (z, s, null, 'Ms N. Buthelezi', 'Debating', array[(w + 5) % 7 + 1]::smallint[], '14:30', '15:30', 'Library');
  insert into public.team_members(team_id, learner_id, school_id, joined_at) select z, id, s, now() - interval '60 days' from public.learners where school_id = s and admission_no in ('9','15','6');

  update private.platform_rules set att = 82, avg = 45 where scope = private.my_scope();
end $$;

create or replace function private.start_trial() returns void
language plpgsql security definer set search_path = '' as $$
declare had boolean := exists (select 1 from private.trials where user_id = auth.uid()); s uuid;
begin
  perform private.start_trial_base(); -- also decides whether this person may have a pretend school
  if had then return; end if;
  select m.school_id into s from public.memberships m where m.user_id = auth.uid() and m.role = 'principal';
  perform private.fill_trial(s); perform private.fill_trial_teacher(s); perform private.fill_trial_principal(s); perform private.fill_trial_district(s); perform private.fill_trial_family(s); perform private.fill_trial_admin(s); perform private.fill_trial_adviser(s); perform private.fill_trial_coach(s); perform private.fill_trial_demo(s);
  perform private.fill_trial_parent(s); perform private.fill_trial_classes(s);
end $$;

do $$ declare f record; begin
  for f in select p.oid::regprocedure sig, p.proname n from pg_proc p where p.pronamespace in ('private'::regnamespace, 'public'::regnamespace) and p.proname in ('sign_writer','school_teams','join_team','class_teams','class_book','my_work','fill_trial_classes') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    if f.n not in ('sign_writer','fill_trial_classes') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
