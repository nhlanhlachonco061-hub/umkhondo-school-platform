-- Test data for staging only. Every person and school here is invented. Never run this on the real database.
-- Safe to run again: it adds only what is missing.
insert into public.schools(id, name) values ('5c400100-0000-4000-8000-000000000001', 'Thornveld Combined School') on conflict do nothing;
insert into public.classes(school_id, name, grade, year) values
  ('5c400100-0000-4000-8000-000000000001', '9B', 9, 2026),
  ('5c400100-0000-4000-8000-000000000001', '12A', 12, 2026)
on conflict do nothing;
create temp table seed_learners(admission_no text, first_name text, last_name text, class text);
insert into seed_learners values
  ('TEST-001','Thabo','Mokoena','9B'),
  ('TEST-002','Naledi','Sithole','9B'),
  ('TEST-003','Bongani','Cele','9B'),
  ('TEST-004','Amahle','Dube','9B'),
  ('TEST-005','Ruan','Pretorius','9B'),
  ('TEST-006','Fatima','Essop','9B'),
  ('TEST-007','Lwazi','Ngcobo','9B'),
  ('TEST-008','Mei','Chen','9B'),
  ('TEST-009','Lerato','Mokoena','12A'),
  ('TEST-010','Sipho','Zulu','12A'),
  ('TEST-011','Ayanda','Khoza','12A'),
  ('TEST-012','Kagiso','Molefe','12A'),
  ('TEST-013','Chloé','Fortuin','12A'),
  ('TEST-014','Johan','Botha','12A'),
  ('TEST-015','Priya','Govender','12A'),
  ('TEST-016','Musa','Mthembu','12A');
insert into public.learners(school_id, admission_no, first_name, last_name)
select '5c400100-0000-4000-8000-000000000001', admission_no, first_name, last_name from seed_learners
on conflict do nothing;
insert into public.enrolments(learner_id, class_id, school_id, joined_on)
select l.id, c.id, l.school_id, '2026-01-14' from seed_learners s
join public.learners l on l.admission_no = s.admission_no and l.school_id = '5c400100-0000-4000-8000-000000000001'
join public.classes c on c.name = s.class and c.school_id = l.school_id and c.year = 2026
on conflict do nothing;
drop table seed_learners;
-- Test system only: staff sign in with a password alone, and visitors can try a pretend school. Never do this where real learners are.
update private.settings set second_step = false, visitor_trial = true;
