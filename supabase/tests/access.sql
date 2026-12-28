-- Invented people only. Every check prints ok or FAIL.
\set ON_ERROR_STOP on
\pset format unaligned
\pset tuples_only on
create schema t; grant usage on schema t to public;
create table t.r(ok boolean, what text); grant all on t.r to public;
create function t.id(n int) returns uuid language sql immutable as $$ select ('00000000-0000-0000-0000-'||lpad(n::text,12,'0'))::uuid $$;
create function t.be(n int, aal text default 'aal2') returns void language sql as $$ select set_config('request.jwt.claims', json_build_object('sub',t.id(n),'aal',aal)::text, false) $$;
create function t.sees(what text, q text, want bigint) returns void language plpgsql as $$ declare n bigint; begin
  execute 'select count(*) from '||q into n; insert into t.r values(n=want, what||' (saw '||n||', want '||want||')'); end $$;
-- want: number of rows changed, or -1 when it must be refused with an error
create function t.does(what text, q text, want int) returns void language plpgsql as $$ declare n int; e text := ''; begin
  begin execute q; get diagnostics n = row_count; exception when insufficient_privilege or check_violation or foreign_key_violation or unique_violation then n := -1; e := ' '||sqlerrm; end;
  insert into t.r values(n=want, what||' (got '||n||', want '||want||e||')'); end $$;

-- 1 principal A, 2 maths teacher and class teacher 9B, 3 English 9B, 4 teacher 12A, 5 parent of L1, 6 learner L1, 7 principal B, 8 stranger, 9 switched-off teacher, 10 parent of L3
insert into auth.users select t.id(g), jsonb_build_object('full_name','Person '||g) from generate_series(1,10) g;
insert into public.schools(id,name) values (t.id(101),'School A'),(t.id(102),'School B');
insert into public.memberships(school_id,user_id,role,active) values
 (t.id(101),t.id(1),'principal',true),(t.id(101),t.id(2),'teacher',true),(t.id(101),t.id(3),'teacher',true),(t.id(101),t.id(4),'teacher',true),(t.id(102),t.id(7),'principal',true),(t.id(101),t.id(9),'teacher',false);
insert into public.learners(id,school_id,user_id,admission_no,first_name,last_name) values
 (t.id(201),t.id(101),t.id(6),'1','L','One'),(t.id(202),t.id(101),null,'2','L','Two'),(t.id(203),t.id(101),null,'3','L','Three'),(t.id(204),t.id(102),null,'1','L','Four');
insert into public.guardians(learner_id,user_id) values (t.id(201),t.id(5)),(t.id(203),t.id(10));
insert into public.classes(id,school_id,name,grade,year) values (t.id(301),t.id(101),'9B',9,2026),(t.id(302),t.id(101),'12A',12,2026),(t.id(303),t.id(102),'9B',9,2026);
insert into public.enrolments(learner_id,class_id,school_id,joined_on) values
 (t.id(201),t.id(301),t.id(101),'2026-01-14'),(t.id(202),t.id(301),t.id(101),'2026-01-14'),(t.id(203),t.id(302),t.id(101),'2026-01-14'),(t.id(204),t.id(303),t.id(102),'2026-01-14');
insert into public.class_teachers(class_id,school_id,user_id,subject,is_class_teacher) values
 (t.id(301),t.id(101),t.id(2),'Mathematics',true),(t.id(301),t.id(101),t.id(3),'English',false),(t.id(302),t.id(101),t.id(4),'Mathematics',true),(t.id(301),t.id(101),t.id(9),'Technology',false);
insert into public.assessments(id,class_id,subject,term,name,weight,released) values
 (t.id(401),t.id(301),'Mathematics',3,'Test',35,false),(t.id(402),t.id(301),'English',3,'Essay',25,true);
insert into public.marks(assessment_id,learner_id,class_id,mark) values (t.id(401),t.id(201),t.id(301),50),(t.id(402),t.id(201),t.id(301),60),(t.id(402),t.id(202),t.id(301),70);
insert into public.attendance(learner_id,class_id,day,status) values (t.id(201),t.id(301),'2026-08-18','present'),(t.id(202),t.id(301),'2026-08-18','absent'),(t.id(203),t.id(302),'2026-08-18','late'),(t.id(204),t.id(303),'2026-08-18','present');

set role anon;
select t.does('visitor cannot read learners','select * from public.learners',-1);
select t.does('visitor cannot call the Supabase helper','select public.rls_auto_enable()',-1);
reset role; set role authenticated;

select t.be(8);
select t.sees('stranger sees no '||x,'public.'||x,0) from unnest(array['schools','memberships','learners','guardians','classes','enrolments','class_teachers','attendance','assessments','marks','audit_log']) x;
select t.sees('stranger sees only their own profile','public.profiles',1);
select t.does('stranger cannot make themselves principal',format('insert into public.memberships values(%L,%L,''principal'')',t.id(101),t.id(8)),-1);
select t.does('stranger cannot link themselves to a learner',format('insert into public.guardians(learner_id,user_id) values(%L,%L)',t.id(201),t.id(8)),-1);

select t.be(2,'aal1');
select t.sees('teacher without second step sees no learners','public.learners',0);
select t.sees('teacher without second step sees own membership','public.memberships',1);
select t.does('teacher without second step cannot save a register',format('insert into public.attendance(learner_id,class_id,day,status) values(%L,%L,''2026-08-19'',''present'')',t.id(201),t.id(301)),-1);

select t.sees('the app is told the second step is on','(select public.second_step_on() x) q where x',1);
select t.does('nobody can switch the second step off','update private.settings set second_step=false',-1);
reset role; update private.settings set second_step=false; set role authenticated;
select t.sees('second step off (test system): teacher sees own class','public.learners',2);
select t.be(8,'aal1');
select t.sees('second step off: stranger still sees nothing','public.learners',0);
select t.be(5,'aal1');
select t.sees('second step off: parent still sees own child only','public.learners',1);
reset role; update private.settings set second_step=true; set role authenticated;

select t.be(2);
select t.sees('teacher sees own class only','public.learners',2);
select t.sees('class teacher sees all subjects in own class','public.marks',3);
select t.sees('teacher sees no audit log','public.audit_log',0);
select t.does('teacher saves a register',format('insert into public.attendance(learner_id,class_id,day,status) select l,%L,''2026-08-19'',''present'' from unnest(array[%L,%L]::uuid[]) l',t.id(301),t.id(201),t.id(202)),2);
select t.does('teacher saves again with a change (upsert)',format('insert into public.attendance(learner_id,class_id,day,status) values(%L,%L,''2026-08-19'',''late'') on conflict(learner_id,day) do update set status=excluded.status,class_id=excluded.class_id',t.id(201),t.id(301)),1);
select t.does('teacher cannot fake who recorded it',format('update public.attendance set recorded_by=%L where learner_id=%L and day=''2026-08-19''',t.id(1),t.id(202)),1);
select t.sees('... the server put the real name back',format('public.attendance where recorded_by=%L',t.id(2)),2);
select t.does('no register for a future day',format('insert into public.attendance(learner_id,class_id,day,status) values(%L,%L,current_date+5,''present'')',t.id(201),t.id(301)),-1);
select t.does('no register before the learner joined',format('insert into public.attendance(learner_id,class_id,day,status) values(%L,%L,''2025-08-19'',''present'')',t.id(201),t.id(301)),-1);
select t.does('teacher cannot take another class register',format('insert into public.attendance(learner_id,class_id,day,status) values(%L,%L,''2026-08-19'',''present'')',t.id(203),t.id(302)),-1);
select t.does('teacher enters own subject mark',format('insert into public.marks(assessment_id,learner_id,class_id,mark) values(%L,%L,%L,55)',t.id(401),t.id(202),t.id(301)),1);
select t.does('class teacher cannot change another subject',format('update public.marks set mark=99 where assessment_id=%L',t.id(402)),0);
select t.does('teacher clears a wrong mark',format('update public.marks set mark=null where assessment_id=%L and learner_id=%L',t.id(401),t.id(202)),1);
select t.does('mark above 100 refused',format('update public.marks set mark=101 where assessment_id=%L',t.id(401)),-1);
select t.does('teacher cannot add learners',format('insert into public.learners(school_id,admission_no,first_name,last_name) values(%L,''9'',''X'',''Y'')',t.id(101)),-1);
select t.does('teacher cannot delete marks','delete from public.marks',-1);

select t.be(3);
select t.sees('subject teacher sees own subject marks only','public.marks',2);
select t.does('subject teacher cannot move an assessment to another subject',format('update public.assessments set subject=''Mathematics'' where id=%L',t.id(402)),-1);
select t.be(9);
select t.sees('switched-off teacher sees no learners','public.learners',0);

select t.be(5,'aal1');
select t.sees('parent sees own child only','public.learners',1);
select t.sees('parent sees own child attendance only','public.attendance',2);
select t.sees('parent sees released marks only','public.marks',1);
select t.sees('parent sees released assessments only','public.assessments',1);
select t.does('parent cannot change attendance','update public.attendance set status=''present''',0);
select t.does('parent cannot change marks','update public.marks set mark=100',0);
select t.be(6,'aal1');
select t.sees('learner sees only their own record','public.learners',1);
select t.does('learner cannot change marks','update public.marks set mark=100',0);

select t.be(1);
select t.sees('principal sees own school only','public.learners',3);
select t.does('principal adds a learner and gets it back',format('insert into public.learners(id,school_id,admission_no,first_name,last_name) values(%L,%L,''4'',''New'',''Learner'') returning id',t.id(205),t.id(101)),1);
select t.does('principal cannot add to another school',format('insert into public.learners(school_id,admission_no,first_name,last_name) values(%L,''5'',''X'',''Y'')',t.id(102)),-1);
select t.does('principal cannot move a learner to another school',format('update public.learners set school_id=%L where id=%L',t.id(102),t.id(205)),-1);
select t.does('principal cannot enrol another school''s learner',format('insert into public.enrolments(learner_id,class_id,school_id,joined_on,left_on) values(%L,%L,%L,''2026-01-14'',''2026-02-01'')',t.id(204),t.id(301),t.id(101)),-1);
select t.does('principal cannot link a guardian in another school',format('insert into public.guardians(learner_id,user_id) values(%L,%L)',t.id(204),t.id(5)),-1);
select t.does('principal links a guardian',format('insert into public.guardians(learner_id,user_id) values(%L,%L)',t.id(202),t.id(5)),1);
select t.does('principal cannot change the audit log','update public.audit_log set actor=null',-1);
select t.does('principal cannot delete the audit log','delete from public.audit_log',-1);
select t.sees('audit log keeps the change from present to late',format('public.audit_log where table_name=''attendance'' and action=''update'' and actor=%L and old_row->>''status''=''present'' and new_row->>''status''=''late''',t.id(2)),1);
select t.sees('audit log shows nothing from another school',format('public.audit_log where school_id is distinct from %L',t.id(101)),0);
select t.does('principal ends an enrolment',format('update public.enrolments set left_on=''2026-08-20'' where learner_id=%L',t.id(202)),1);
select t.be(2);
select t.sees('teacher loses a learner who left','public.learners',1);
select t.be(7);
select t.sees('other principal sees own school only','public.learners',1);

reset role; set role service_role;
select t.does('the server cannot change the audit log either','delete from public.audit_log',-1);
reset role;
select t.does('even the owner is stopped by the lock','delete from public.audit_log',-1);
update public.schools set active=false where id=t.id(101);
set role authenticated;
select t.be(1); select t.sees('suspended school: principal sees nothing','public.learners',0);
select t.be(5); select t.sees('suspended school: parent sees nothing','public.learners',0);
reset role;
-- Visitors trying the platform
reset role;
insert into auth.users(id,is_anonymous) values (t.id(21),true),(t.id(22),true);
create function t.visit(n int, anon boolean default true) returns void language sql as $$ select set_config('request.jwt.claims', json_build_object('sub',t.id(n),'aal','aal1','is_anonymous',anon)::text, false) $$;
create function t.trial(what text, want text) returns void language plpgsql as $$ declare g text := 'started'; begin
  begin perform public.start_trial(); exception when others then g := sqlstate; end; insert into t.r values(g=want, what||' ('||g||')'); end $$;
create table t.before as select (select count(*) from public.audit_log) n, (select count(*) from public.learners) l;
set role authenticated;
select t.visit(21); select t.trial('visitor trial is off unless switched on','42501');
reset role; select t.does('trial cannot be on while the second step is on','update private.settings set visitor_trial=true',-1);
update private.settings set second_step=false, visitor_trial=true; set role authenticated;
select t.visit(8,false); select t.trial('a normal account cannot start a trial','42501');
select t.visit(21); select t.trial('visitor starts a trial','started'); select t.trial('asking twice is harmless','started');
select t.sees('visitor has one school','public.schools',1);
select t.sees('visitor sees 8 pretend learners only','public.learners',8);
select t.does('visitor saves a mark','update public.marks set mark=99 where learner_id in (select learner_id from public.guardians)',2);
select t.does('visitor cannot make themselves principal','update public.memberships set role=''principal''',-1);
select t.does('visitor cannot clear trials','select private.clear_old_trials()',-1);
select t.does('visitor cannot reach the trial list','select * from private.trials',-1);
select t.visit(22); select t.trial('second visitor starts','started');
select t.sees('second visitor sees only their own 8','public.learners',8);
select t.sees('second visitor does not see the first one''s mark','public.marks where mark=99',0);
reset role;
select t.sees('trials stay out of the history','public.audit_log a, t.before b where a.id = (select max(id) from public.audit_log) and (select count(*) from public.audit_log) <> b.n',0);
update private.trials set started_at = now() - interval '2 days' where user_id = t.id(21);
select private.clear_old_trials();
select t.sees('old trial account is gone','auth.users where id=t.id(21)',0);
select t.sees('newer trial and other schools stay','public.schools',3);
select t.sees('only the old trial''s learners went','t.before b where (select count(*) from public.learners) = b.l + 8',1);
select t.sees('normal accounts stay','auth.users where not is_anonymous',10);
insert into private.trials(school_id,user_id) select gen_random_uuid(), gen_random_uuid() from generate_series(1,299);
insert into auth.users(id,is_anonymous) values (t.id(23),true); set role authenticated;
select t.visit(23); select t.trial('a limit stops floods','P0001');
reset role;

select t.sees('every table has its rules switched on','pg_class c where relnamespace=''public''::regnamespace and relkind=''r'' and not relrowsecurity',0);

select case when ok then 'ok   ' else 'FAIL ' end||what from t.r;
select count(*) filter(where ok)||' passed, '||count(*) filter(where not ok)||' failed' from t.r;
do $$ begin if exists(select 1 from t.r where not ok) then raise exception 'Some checks failed'; end if; end $$;
