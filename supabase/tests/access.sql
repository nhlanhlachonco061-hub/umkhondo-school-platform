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
-- The other portals. 11 coach A, 12 adviser A, 13 official D1, 14 admin, 15 official D2, 16 newcomer
reset role;
insert into auth.users select t.id(g) from generate_series(11,16) g;
insert into public.districts(id,name) values (t.id(501),'D1'),(t.id(502),'D2');
update public.schools set district_id=t.id(501), active=true where id=t.id(101); update public.schools set district_id=t.id(502) where id=t.id(102);
insert into public.memberships(school_id,user_id,role) values (t.id(101),t.id(11),'coach'),(t.id(101),t.id(12),'adviser');
insert into public.district_officials(district_id,user_id) values (t.id(501),t.id(13)),(t.id(502),t.id(15));
insert into public.platform_admins(user_id) values (t.id(14));
create function t.use(what text, k_ text, want text) returns void language plpgsql as $$ declare g text := 'joined'; begin
  begin perform public.use_code((select lower(c) from t.code where k=k_)); exception when others then g := coalesce(sqlerrm,''); end; insert into t.r values(g=want, what||' ('||g||')'); end $$;
create function t.hint(what text, q text, want text) returns void language plpgsql as $$ declare g text := 'worked'; begin begin execute q; exception when others then get stacked diagnostics g = pg_exception_hint; end; insert into t.r values(g=want, what||' ('||g||')'); end $$;
create table t.code(k text, c text); grant all on t.code to public;
set role authenticated;

select t.be(2);
select t.does('teacher sets homework for own subject',format('insert into public.homework(school_id,class_id,subject,title,due) values(%L,%L,''Mathematics'',''Ex 1'',''2026-08-20'')',t.id(101),t.id(301)),1);
select t.does('teacher cannot set homework for another subject',format('insert into public.homework(school_id,class_id,subject,title,due) values(%L,%L,''English'',''Ex 1'',''2026-08-20'')',t.id(101),t.id(301)),-1);
select t.does('teacher cannot sign homework as someone else',format('insert into public.homework(school_id,class_id,subject,title,due,created_by) values(%L,%L,''Mathematics'',''Ex 2'',''2026-08-20'',%L)',t.id(101),t.id(301),t.id(1)),-1);
select t.does('teacher posts a notice to own class',format('insert into public.notices(school_id,class_id,title) values(%L,%L,''Class'')',t.id(101),t.id(301)),1);
select t.does('teacher cannot post to the whole school',format('insert into public.notices(school_id,title) values(%L,''All'')',t.id(101)),-1);
select t.does('teacher cannot change the timetable',format('insert into public.timetable values(%L,%L,1,1,''Maths'')',t.id(301),t.id(101)),-1);
select t.does('teacher cannot make a principal code',format('select public.make_code(''principal'',%L)',t.id(101)),-1);
select t.does('teacher cannot see the school totals',format('select public.school_summary(%L)',t.id(101)),-1);
select t.be(1);
select t.does('principal posts to the whole school',format('insert into public.notices(school_id,title) values(%L,''All'')',t.id(101)),1);
select t.does('principal cannot post to another school',format('insert into public.notices(school_id,title) values(%L,''All'')',t.id(102)),-1);
select t.does('principal sets the timetable',format('insert into public.timetable values(%L,%L,1,1,''Maths'')',t.id(301),t.id(101)),1);
select t.does('principal cannot mix schools in a timetable',format('insert into public.timetable values(%L,%L,1,1,''Maths'')',t.id(303),t.id(101)),-1);
select t.sees('principal sees school totals',format('(select public.school_summary(%L)) x',t.id(101)),1);
select t.does('principal cannot see another school''s totals',format('select public.school_summary(%L)',t.id(102)),-1);
select t.does('principal adds a learner with a class',format('select public.add_learner(%L,''77'',''New'',''Learner'')',t.id(301)),1);
select t.sees('new learner is in the class','public.learners l join public.enrolments e on e.learner_id=l.id where l.admission_no=''77''',1);
select t.does('principal moves a learner','select public.move_learner((select id from public.learners where admission_no=''77''),(select id from public.classes where name=''12A''))',1);
select t.sees('moved learner has one current class','public.enrolments e join public.learners l on l.id=e.learner_id where l.admission_no=''77'' and left_on is null and class_id=t.id(302)',1);
select t.does('principal moves the learner back','select public.move_learner((select id from public.learners where admission_no=''77''),t.id(301))',1);
select t.does('principal cannot move another school''s learner',format('select public.move_learner(%L,%L)',t.id(204),t.id(301)),-1);
select t.does('principal cannot switch themselves off',format('select public.set_staff(%L,%L,''principal'',false)',t.id(101),t.id(1)),-1);
select t.does('principal cannot add staff directly',format('insert into public.memberships values(%L,%L,''teacher'')',t.id(101),t.id(16)),-1);
insert into t.code select 'teacher', public.make_code('teacher',t.id(101));
insert into t.code select 'parent', public.make_code('parent',null,t.id(202));
select t.does('principal cannot make codes for another school',format('select public.make_code(''teacher'',%L)',t.id(102)),-1);
select t.does('principal cannot make codes for another school''s learner',format('select public.make_code(''parent'',%L,%L)',t.id(101),t.id(204)),-1);
select t.does('principal cannot make a district code',format('select public.make_code(''official'',null,null,%L)',t.id(501)),-1);
select t.does('codes cannot be read','select * from private.join_codes',-1);
select t.does('nobody can use a code on behalf of another',format('select public.use_code_for(''x'',%L)',t.id(16)),-1);
select t.be(1,'aal1'); select t.does('code needs the second step',format('select public.make_code(''teacher'',%L)',t.id(101)),-1);

select t.be(16);
select t.use('newcomer uses a teacher code','teacher','joined');
select t.use('the same code does not work twice','teacher','This code does not work');
select t.use('newcomer uses a parent code','parent','joined');
select t.sees('newcomer is a teacher and nothing more','public.memberships where role=''teacher''',1);
select t.sees('newcomer sees only their linked learner','public.learners',1);
select t.be(1); select t.does('principal switches staff off',format('select public.set_staff(%L,%L,''teacher'',false)',t.id(101),t.id(16)),1);

select t.be(5);
select t.sees('parent sees homework','public.homework',1);
select t.sees('parent sees class and school notices','public.notices',2);
select t.sees('parent sees the timetable','public.timetable',1);
select t.does('parent reports an absence',format('insert into public.absence_notes(learner_id,school_id,from_day,to_day,reason) values(%L,%L,''2026-08-20'',''2026-08-21'',''Ill'')',t.id(201),t.id(101)),1);
select t.does('parent cannot report for another child',format('insert into public.absence_notes(learner_id,school_id,from_day,to_day,reason) values(%L,%L,''2026-08-20'',''2026-08-21'',''Ill'')',t.id(203),t.id(101)),-1);
select t.does('parent asks the adviser',format('insert into public.questions(learner_id,school_id,question) values(%L,%L,''What next?'')',t.id(201),t.id(101)),1);
select t.does('parent cannot answer','update public.questions set answer=''x''',0);
select t.does('parent adds an application',format('insert into public.applications(learner_id,school_id,place,course) values(%L,%L,''U'',''C'')',t.id(201),t.id(101)),1);
select t.does('parent cannot write the advice','update public.applications set advice=''x''',-1);
select t.does('parent updates the status','update public.applications set status=''sent''',1);
select t.does('parent cannot list the school',format('select * from public.school_names(%L)',t.id(101)),0);
select t.be(6);
select t.does('learner cannot report own absence',format('insert into public.absence_notes(learner_id,school_id,from_day,to_day,reason) values(%L,%L,''2026-08-20'',''2026-08-21'',''Ill'')',t.id(201),t.id(101)),-1);
select t.be(10);
select t.sees('parent of 12A sees no 9B homework','public.homework',0);
select t.sees('parent of 12A sees only the school notice','public.notices',1);
select t.sees('parent of 12A sees no questions','public.questions',0);
select t.sees('parent of 12A sees no absence notes','public.absence_notes',0);

select t.be(11);
select t.does('coach adds a team',format('insert into public.teams(school_id,name) values(%L,''U15'')',t.id(101)),1);
select t.does('coach cannot add a team elsewhere',format('insert into public.teams(school_id,name) values(%L,''U15'')',t.id(102)),-1);
select t.sees('coach sees no learners before choosing a team','public.learners',0);
select t.sees('coach can pick from names',format('public.school_names(%L)',t.id(101)),3);
select t.sees('coach cannot list another school',format('public.school_names(%L)',t.id(102)),0);
select t.does('coach adds a learner','insert into public.team_members select id,t.id(201),school_id from public.teams',1);
select t.does('coach cannot add another school''s learner','insert into public.team_members select id,t.id(204),school_id from public.teams',-1);
select t.does('coach adds a practice','insert into public.team_events(team_id,school_id,kind,day) select id,school_id,''practice'',''2026-08-20'' from public.teams',1);
select t.does('coach ticks who came','insert into public.team_attendance select e.id,e.team_id,t.id(201),true from public.team_events e',1);
select t.sees('coach sees the team only','public.learners',1); select t.sees('coach sees no marks','public.marks',0); select t.sees('coach sees no attendance','public.attendance',0);
select t.be(5); select t.sees('parent sees the team','public.teams',1); select t.sees('parent sees practices','public.team_events',1);
select t.does('parent cannot change a team','update public.teams set name=''x''',0);
select t.be(10); select t.sees('other parent sees no team','public.teams',0);

select t.be(12);
select t.sees('adviser sees only learners who asked','public.learners',1); select t.sees('adviser sees no marks','public.marks',0); select t.sees('adviser sees no attendance','public.attendance',0);
select t.does('adviser answers','update public.questions set answer=''Maths''',1);
select t.does('adviser cannot rewrite the question','update public.questions set question=''x''',-1);
select t.does('adviser writes advice','select public.save_advice((select id from public.applications),''Apply early'')',1);
select t.does('adviser cannot change the status','update public.applications set status=''accepted''',0);
select t.be(7); select t.sees('other principal sees no questions','public.questions',0);

select t.be(13);
select t.sees('official sees own district only','public.district_summary()',1); select t.sees('official sees no learners','public.learners',0); select t.sees('official sees no marks','public.marks',0);
select t.sees('small schools show no percentages','public.district_summary() where attendance is null and average is null',1);
select t.does('official adds an action',format('insert into public.district_actions(district_id,school_id,title,due) values(%L,%L,''Visit'',''2026-09-01'')',t.id(501),t.id(101)),1);
select t.does('official cannot act on another district''s school',format('insert into public.district_actions(district_id,school_id,title,due) values(%L,%L,''Visit'',''2026-09-01'')',t.id(501),t.id(102)),-1);
select t.does('official cannot add schools',format('select public.add_school(''X'',%L)',t.id(501)),-1);
select t.be(1); select t.sees('principal sees the action','public.district_actions',1);
select t.does('principal marks it done','update public.district_actions set done_on=''2026-08-25'', outcome=''Done''',1);
select t.does('principal cannot rewrite it','update public.district_actions set title=''x''',-1);
select t.be(2); select t.sees('teacher does not see district actions','public.district_actions',0);
select t.be(13,'aal1'); select t.sees('official needs the second step','public.district_summary()',0);

select t.be(14);
select t.sees('admin sees every school','public.admin_summary()',2); select t.sees('admin sees no learners','public.learners',0); select t.sees('admin sees no marks','public.marks',0);
select t.does('admin adds a school',format('select public.add_school(''School C'',%L)',t.id(501)),1);
select t.does('admin adds a district','select public.add_district(''D3'')',1);
select t.does('admin invites a principal','select public.make_code(''principal'',(select id from public.schools where name=''School C''))',1);
select t.does('admin cannot make a teacher code',format('select public.make_code(''teacher'',%L)',t.id(101)),-1);
select t.does('admin switches a school off',format('select public.set_school_active(%L,false)',t.id(102)),1);
select t.be(7); select t.sees('its principal is locked out','public.learners',0);
select t.be(14); select t.does('admin switches it on again',format('select public.set_school_active(%L,true)',t.id(102)),1);
select t.be(14,'aal1'); select t.sees('admin needs the second step','public.admin_summary()',0);
select t.be(8);
select t.sees('stranger sees no '||x,'public.'||x,0) from unnest(array['districts','district_officials','platform_admins','homework','notices','timetable','absence_notes','teams','team_members','team_events','team_attendance','questions','applications','district_actions']) x;
select t.does('stranger cannot add a school',format('select public.add_school(''X'',%L)',t.id(501)),-1);
-- Dashboard numbers. Learner 201 was away 6 of 10 recent days and is reported away today.
reset role;
insert into public.attendance(learner_id,class_id,day,status) select t.id(201),e.class_id,d::date,case when row_number() over (order by d) <= 6 then 'absent' else 'present' end
  from public.enrolments e, generate_series((now() at time zone 'Africa/Johannesburg')::date - 10, (now() at time zone 'Africa/Johannesburg')::date - 1, interval '1 day') d where e.learner_id = t.id(201) and e.left_on is null
  on conflict (learner_id, day) do update set status = excluded.status;
insert into public.absence_notes(learner_id,school_id,from_day,to_day,reason) values (t.id(201),t.id(101),(now() at time zone 'Africa/Johannesburg')::date,(now() at time zone 'Africa/Johannesburg')::date,'Private reason');
set role authenticated;
create temp view hl as select x->>'id' id from jsonb_array_elements(public.class_health(array[t.id(301),t.id(302),t.id(303)])->'learners') x;
select t.be(1); select t.sees('principal sees who to check in with',format('hl where id=%L',t.id(201)),1);
select t.be(2); select t.sees('teacher sees who to check in with',format('hl where id=%L',t.id(201)),1);
select t.be(7); select t.sees('another principal does not',format('hl where id=%L',t.id(201)),0);
select t.be(5); select t.sees('a parent does not','hl',0); select t.sees('a parent gets no average','(select public.class_health(array[t.id(301)]) j) x where j->>''average'' is not null',0);
select t.be(1,'aal1'); select t.sees('check-in list needs the second step','hl',0);
select t.be(11); select t.sees('coach sees who is away today','public.team_away((select id from public.teams limit 1),(now() at time zone ''Africa/Johannesburg'')::date)',1);
select t.sees('coach does not see the reason','public.absence_notes',0);
reset role; create temp table tid as select id from public.teams limit 1; grant select on tid to authenticated; set role authenticated;
select t.be(2); select t.sees('teacher cannot ask about a team','public.team_away((select id from tid),(now() at time zone ''Africa/Johannesburg'')::date)',0);
select t.be(8); select t.sees('stranger cannot ask about a team','public.team_away((select id from tid),(now() at time zone ''Africa/Johannesburg'')::date)',0);
-- Reset codes. Teacher 2 belongs to school A only. Teacher 4 is also a parent in school B.
reset role; insert into public.guardians(learner_id,user_id) values (t.id(204),t.id(4)); insert into public.memberships(school_id,user_id,role) values (t.id(101),t.id(15),'coach'); set role authenticated;
create temp table rc(k text, c text); grant all on rc to service_role;
select t.be(1);
insert into rc select 'teacher', public.make_reset_code(t.id(2)); insert into rc select 'newer', public.make_reset_code(t.id(2));
insert into rc select 'later', public.make_reset_code(t.id(5));
select t.does('principal cannot reset someone also at another school',format('select public.make_reset_code(%L)',t.id(4)),-1);
select t.does('principal cannot reset an official who also coaches',format('select public.make_reset_code(%L)',t.id(15)),-1);
select t.does('principal cannot reset another school''s principal',format('select public.make_reset_code(%L)',t.id(7)),-1);
select t.does('principal cannot reset an admin',format('select public.make_reset_code(%L)',t.id(14)),-1);
select t.does('principal cannot reset a stranger',format('select public.make_reset_code(%L)',t.id(8)),-1);
select t.does('principal cannot reset themselves',format('select public.make_reset_code(%L)',t.id(1)),-1);
select t.does('principal cannot list principals','select 1 from public.admin_people()',0);
select t.does('principal cannot use the server''s door','select public.claim_reset(''x'')',-1);
select t.be(1,'aal1'); select t.does('reset code needs the second step',format('select public.make_reset_code(%L)',t.id(2)),-1);
select t.be(2); select t.does('teacher cannot reset a parent',format('select public.make_reset_code(%L)',t.id(5)),-1);
select t.be(13); select t.does('official cannot reset a principal',format('select public.make_reset_code(%L)',t.id(1)),-1);
select t.be(14); select t.does('admin resets a principal',format('select public.make_reset_code(%L)',t.id(1)),1); select t.does('admin cannot reset an admin',format('select public.make_reset_code(%L)',t.id(14)),-1);
select t.sees('admin lists principals and officials','public.admin_people()',4);
reset role; insert into public.guardians(learner_id,user_id) values (t.id(204),t.id(5));
set role service_role;
select t.sees('an older code stops working','rc where k=''teacher'' and public.claim_reset(c) is not null',0);
select t.sees('the newest code gives the right person','rc where k=''newer'' and public.claim_reset(lower(c))=t.id(2)',1);
select t.sees('it works once','rc where k=''newer'' and public.claim_reset(c) is not null',0);
select public.release_reset((select c from rc where k='newer'));
select t.sees('given back after a refused password','rc where k=''newer'' and public.claim_reset(c)=t.id(2)',1);
select t.sees('code dies when the person joins another school','rc where k=''later'' and public.claim_reset(c) is not null',0);
reset role; update private.reset_codes set used_at=null, expires_at=now()-interval '1 minute'; set role service_role;
select t.sees('an old code stops working','rc where public.claim_reset(c) is not null',0);
reset role; select t.sees('resets are in the history','public.audit_log where table_name=''password_reset''',6);
delete from public.schools where name='School C';

-- The learner's own pages: 2 class teacher of L1, 3 English teacher, 4 teacher of another class, 5 parent, 6 learner L1, 10 other parent
reset role;
insert into public.homework(id,school_id,class_id,subject,title,due) values (t.id(921),t.id(101),t.id(301),'Mathematics','Graphs',current_date),(t.id(922),t.id(101),t.id(302),'Mathematics','Other class',current_date);
create table t.log as select max(id) n from public.audit_log; grant select on t.log to public;
set role authenticated;
select t.be(6);
select t.does('learner ticks own homework',format('insert into public.homework_done values (%L,%L)',t.id(921),t.id(201)),1);
select t.does('not homework of another class',format('insert into public.homework_done values (%L,%L)',t.id(922),t.id(201)),-1);
select t.does('not for a classmate',format('insert into public.homework_done values (%L,%L)',t.id(921),t.id(202)),-1);
select t.does('learner sets a goal',format('insert into public.goals values (%L,''Mathematics'',70)',t.id(201)),1);
select t.does('learner fills in the CV',format('insert into public.learner_plans(learner_id,about) values (%L,''Me'')',t.id(201)),1);
select t.does('unknown interests are refused',format('update public.learner_plans set interests=array[''x''] where learner_id=%L',t.id(201)),-1);
select t.does('learner cannot give themselves an award',format('insert into public.awards(learner_id,school_id,kind,title,grade) values (%L,%L,''merit'',''Me'',9)',t.id(201),t.id(101)),-1);
select t.does('learner cannot write past marks',format('insert into public.past_years(learner_id,school_id,year,grade,school_name) values (%L,%L,2025,8,''X'')',t.id(201),t.id(101)),-1);
select t.does('learner cannot write the comment',format('insert into public.report_comments values (%L,%L,2026,1,''Great'')',t.id(201),t.id(101)),-1);
select t.does('learner cannot add a document',format('insert into public.documents(learner_id,school_id,name,file) values (%L,%L,''Birth certificate'',''data:image/jpeg;base64,AAAA'')',t.id(201),t.id(101)),-1);
select t.does('learner asks for a book',format('insert into public.book_requests(learner_id,school_id,title) values (%L,%L,''Atlas'')',t.id(201),t.id(101)),1);
select t.does('learner cannot approve it','update public.book_requests set status=''approved''',0);
select t.does('learner writes to the class teacher',format('insert into public.help_requests(learner_id,school_id,reader,message) values (%L,%L,''teacher'',''Private one'')',t.id(201),t.id(101)),1);
select t.does('learner writes to the principal',format('insert into public.help_requests(learner_id,school_id,reader,message) values (%L,%L,''principal'',''Private two'')',t.id(201),t.id(101)),1);
select t.sees('learner sees the names of own teachers',format('public.class_staff(%L)',t.id(301)),2);
select t.sees('but not of another class',format('public.class_staff(%L)',t.id(302)),0);
select t.be(5);
select t.sees('parent does not see private messages','public.help_requests',0);
select t.does('parent cannot write as the learner',format('insert into public.help_requests(learner_id,school_id,reader,message) values (%L,%L,''teacher'',''x'')',t.id(201),t.id(101)),-1);
select t.sees('parent sees the goal','public.goals',1);
select t.does('parent approves the book','update public.book_requests set status=''approved''',1);
select t.does('parent cannot say it is ready','update public.book_requests set status=''ready''',-1);
select t.does('parent adds a document',format('insert into public.documents(learner_id,school_id,name,file) values (%L,%L,''Birth certificate'',''data:image/jpeg;base64,AAAA'')',t.id(201),t.id(101)),1);
select t.does('not without a file',format('insert into public.documents(learner_id,school_id,name) values (%L,%L,''Proof of residence'')',t.id(201),t.id(101)),-1);
select t.does('no web pages as documents',format('insert into public.documents(learner_id,school_id,name,file) values (%L,%L,''Proof of residence'',''data:text/html;base64,AAAA'')',t.id(201),t.id(101)),-1);
select t.does('parent cannot add one for another child',format('insert into public.documents(learner_id,school_id,name,file) values (%L,%L,''Birth certificate'',''data:image/jpeg;base64,AAAA'')',t.id(203),t.id(101)),-1);
update public.documents set checked=true; select t.sees('parent cannot mark it checked','public.documents where checked',0);
select t.be(10);
select t.sees('other parent sees no documents','public.documents',0); select t.sees('no goals','public.goals',0); select t.sees('no CV','public.learner_plans',0); select t.sees('no books','public.book_requests',0);
select t.be(3);
select t.sees('subject teacher does not see documents','public.documents',0);
select t.sees('subject teacher does not see private messages','public.help_requests',0);
select t.does('subject teacher gives a merit',format('insert into public.awards(learner_id,school_id,kind,title,points,grade) values (%L,%L,''merit'',''Kind'',5,9)',t.id(201),t.id(101)),1);
select t.does('subject teacher cannot write the comment',format('insert into public.report_comments values (%L,%L,2026,1,''x'')',t.id(201),t.id(101)),-1);
select t.does('no quiz in a subject they do not teach',format('select public.add_quiz(%L,''Mathematics'',1,''Q'',''[{"q":"1+1","o":["2","3"],"a":0}]'')',t.id(301)),-1);
select t.be(4);
select t.does('teacher of another class cannot give a merit',format('insert into public.awards(learner_id,school_id,kind,title,points,grade) values (%L,%L,''merit'',''Kind'',5,9)',t.id(201),t.id(101)),-1);
select t.sees('or see one','public.awards',0);
select t.be(2);
select t.sees('class teacher sees only the message to the teacher','public.help_requests',1);
select t.does('class teacher replies','update public.help_requests set reply=''Come and see me''',1);
select t.does('class teacher writes the comment',format('insert into public.report_comments values (%L,%L,2026,1,''Good'')',t.id(201),t.id(101)),1);
select t.does('class teacher adds an earlier year',format('insert into public.past_years(learner_id,school_id,year,grade,school_name) values (%L,%L,2025,8,''X'')',t.id(201),t.id(101)),1);
select t.does('school says the book is ready','update public.book_requests set status=''ready''',1);
select t.does('teacher makes a quiz',format('select public.add_quiz(%L,''Mathematics'',1,''Sums'',''[{"q":"1+1","o":["2","3"],"a":0},{"q":"2+2","o":["3","4"],"a":1}]'')',t.id(301)),1);
select t.does('a quiz needs a right answer that exists',format('select public.add_quiz(%L,''Mathematics'',1,''Bad'',''[{"q":"1+1","o":["2","3"],"a":3}]'')',t.id(301)),-1);
select t.sees('the questions do not hold the answers','public.quizzes where questions::text like ''%"a"%''',0);
select t.does('nobody reads the answers','select * from private.quiz_answers',-1);
select t.does('teacher cannot hand in','select public.hand_in_quiz(id,array[0,1]) from public.quizzes',-1);
select t.be(6);
select t.sees('learner hands in, one of two right','(select public.hand_in_quiz(id,array[0,0]) r from public.quizzes) x where r->>''right''=''1''',1);
select t.does('only once','select public.hand_in_quiz(id,array[0,1]) from public.quizzes',-1);
select t.sees('the mark is in the mark book','public.marks where mark=50 and assessment_id in (select id from public.quizzes)',1);
select t.sees('learner sees the reply','public.help_requests where reply is not null',1);
select t.be(10); select t.sees('other class does not see the quiz','public.quizzes',0);
select t.be(1);
select t.sees('principal sees only the message to the principal','public.help_requests',1);
select t.does('principal checks the document','update public.documents set checked=true',1);
select t.does('principal cannot change the file','update public.documents set file=''data:image/jpeg;base64,BBBB''',-1);
select t.be(7); select t.sees('another school sees nothing','(select id::text from public.awards union all select id::text from public.help_requests union all select name from public.documents union all select id::text from public.quizzes) x',0);
reset role;
select t.sees('private messages stay out of the history','public.audit_log where table_name=''help_requests'' or new_row::text like ''%Private one%''',0);
select t.sees('documents stay out of the history','public.audit_log, t.log where id>n and new_row::text like ''%base64%''',0);
select t.sees('but the history says a document was checked','public.audit_log where table_name=''documents'' and new_row->>''checked''=''true''',1);
delete from public.homework where id in (t.id(921),t.id(922)); delete from public.assessments where name like 'Quiz: %' and not exists (select 1 from public.marks where assessment_id=assessments.id);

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
select t.sees('visitor has a district of three schools','public.schools',3);
select t.sees('visitor sees the 16 learners of their own school','public.learners',16);
select t.does('visitor saves a mark','update public.marks set mark=99 where learner_id in (select learner_id from public.guardians) and assessment_id in (select id from public.assessments where term=1 and subject=''Mathematics'')',2);
select t.sees('visitor gets a history of 19 years','public.past_years',19);
select t.sees('visitor gets two quizzes','public.quizzes',2);
select t.sees('visitor hands in a quiz','(select public.hand_in_quiz(id,array[1,0,2]) r from public.quizzes where title=''Calculus basics'') x where r->>''right''=''3''',1);
select t.does('visitor adds a pretend document','insert into public.documents(learner_id,school_id,name) select learner_id,(select school_id from public.memberships limit 1),''Parent or guardian''''s ID'' from public.guardians',1);
select t.does('visitor cannot add a real file','update public.documents set file=''data:image/jpeg;base64,AAAA'' where name=''Birth certificate''',-1);
select t.does('visitor cannot make themselves principal','update public.memberships set role=''principal''',-1);
select t.does('visitor cannot clear trials','select private.clear_old_trials()',-1);
select t.sees('visitor has the admin view of own schools only','public.admin_summary()',3);
select t.sees('visitor has the district view','public.district_summary()',3);
select t.hint('visitor cannot invite people','select public.make_code(''teacher'',(select school_id from public.memberships limit 1))','pretend');
select t.hint('visitor cannot make reset codes',format('select public.make_reset_code(%L)',t.id(2)),'pretend');
select t.does('visitor adds a pretend school','select public.add_school(''Mine'',(select district_id from public.platform_admins))',1);
select t.does('visitor cannot add a district','select public.add_district(''Mine'')',-1);
select t.does('visitor cannot reach the trial list','select * from private.trials',-1);
select t.visit(22); select t.trial('second visitor starts','started');
select t.sees('second visitor sees only their own 16','public.learners',16);
select t.sees('second visitor sees only own schools','public.admin_summary()',3);
select t.sees('second visitor does not see the first one''s mark','public.marks where mark=99',0);
reset role;
set role authenticated; select t.be(14); select t.sees('real admin does not see visitors'' schools','public.admin_summary()',2); reset role;
select t.sees('trials stay out of the history','public.audit_log a, t.before b where a.id = (select max(id) from public.audit_log) and (select count(*) from public.audit_log) <> b.n',0);
update private.trials set started_at = now() - interval '2 days' where user_id = t.id(21);
select private.clear_old_trials();
select t.sees('old trial account is gone','auth.users where id=t.id(21)',0);
select t.sees('newer trial and other schools stay','public.schools',5);
select t.sees('only the old trial''s learners went','t.before b where (select count(*) from public.learners) = b.l + 28',1);
select t.sees('normal accounts stay','auth.users where not is_anonymous',16);
insert into private.trials(school_id,user_id) select gen_random_uuid(), gen_random_uuid() from generate_series(1,299);
insert into auth.users(id,is_anonymous) values (t.id(23),true); set role authenticated;
select t.visit(23); select t.trial('a limit stops floods','P0001');
reset role;

select t.sees('every table has its rules switched on','pg_class c where relnamespace=''public''::regnamespace and relkind=''r'' and not relrowsecurity',0);

select case when ok then 'ok   ' else 'FAIL ' end||what from t.r;
select count(*) filter(where ok)||' passed, '||count(*) filter(where not ok)||' failed' from t.r;
do $$ begin if exists(select 1 from t.r where not ok) then raise exception 'Some checks failed'; end if; end $$;
