-- The Parent portal as in the demo: contact details with re-enrolment, the choice of SMS or WhatsApp, names on messages, and the demo's own story in the pretend school.

-- ---------- A parent's phone number and address, confirmed when re-enrolling ----------
-- One row for each parent. Another parent of the same child never sees it, because parents may live apart.
create table public.family_contacts (
  learner_id uuid not null, school_id uuid not null,
  user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade,
  phone text not null default '' check (length(phone) <= 30),
  address text not null default '' check (length(address) <= 200),
  primary key (learner_id, user_id),
  foreign key (learner_id, school_id) references public.learners(id, school_id) on delete cascade
);
create index on public.family_contacts(school_id);
create index on public.family_contacts(user_id);
alter table public.family_contacts enable row level security;
revoke all on public.family_contacts from anon, authenticated;
grant select on public.family_contacts to authenticated;
grant insert (learner_id, school_id, phone, address), update (learner_id, school_id, phone, address) on public.family_contacts to authenticated;
create policy read_contact on public.family_contacts for select to authenticated using ((user_id = (select auth.uid()) and private.is_guardian(learner_id)) or private.has_role(school_id, 'principal'));
create policy add_contact on public.family_contacts for insert to authenticated with check (user_id = (select auth.uid()) and private.is_guardian(learner_id));
create policy edit_contact on public.family_contacts for update to authenticated using (user_id = (select auth.uid()) and private.is_guardian(learner_id)) with check (user_id = (select auth.uid()) and private.is_guardian(learner_id));

-- The copy of a learner's information has it too, for whoever may read it
alter function public.learner_file(uuid) set schema private;
create function public.learner_file(p_learner uuid) returns jsonb
language sql security invoker set search_path = '' as $$
  select private.learner_file(p_learner) || jsonb_build_object('contact', (select jsonb_agg(jsonb_build_array(p.full_name, c.phone, c.address)) from public.family_contacts c left join public.profiles p on p.id = c.user_id where c.learner_id = p_learner))
$$;
revoke all on function public.learner_file(uuid) from public, anon, authenticated;
grant execute on function public.learner_file(uuid) to authenticated;

-- ---------- How a parent wants to be reached. SMS and WhatsApp are not sent yet, the choice is kept ----------
alter table public.alert_prefs add column channel text not null default 'app' check (channel in ('app','sms','whatsapp'));

-- ---------- Names: also who answered this parent for the school ----------
create or replace function private.school_people(p_learner uuid) returns table (user_id uuid, name text, principal boolean)
language sql stable security definer set search_path = '' as $$
  with l as (select id, school_id from public.learners where id = p_learner and private.is_family(p_learner)),
  c as (select e.class_id from public.enrolments e join l on l.id = e.learner_id where e.left_on is null),
  u as (select t.coach_id id from public.teams t join public.team_members m on m.team_id = t.id join l on l.id = m.learner_id
    union select a.created_by from public.awards a join l on l.id = a.learner_id
    union select n.created_by from public.notices n join l on l.school_id = n.school_id where n.class_id is null or n.class_id in (select class_id from c)
    union select m.created_by from public.threads t join l on l.id = t.learner_id join public.thread_messages m on m.thread_id = t.id where t.created_by = (select auth.uid()) and m.from_school)
  select u.id, p.full_name, exists (select 1 from public.memberships m, l where m.user_id = u.id and m.school_id = l.school_id and m.role = 'principal' and m.active)
  from u join public.profiles p on p.id = u.id where exists (select 1 from public.memberships m, l where m.user_id = u.id and m.school_id = l.school_id)
$$;

-- ---------- Visitors: the same story as in the demo ----------
create function private.fill_trial_parent(s uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare me uuid := auth.uid(); day0 date := (now() at time zone 'Africa/Johannesburg')::date; yr int := extract(year from day0); tm int := extract(month from day0); thabo uuid; c4 uuid; d uuid; z uuid := gen_random_uuid();
  behind int[] := array[0,3,3,0,0,0,3,3,1,3,0,0,0,0,0,0,2,1,0,0,0,1,0,1]; -- months not paid, by admission number
begin
  select id into thabo from public.learners where school_id = s and admission_no = '1'; select id into c4 from public.classes where school_id = s and grade = 4;

  delete from public.fee_rows where school_id = s and slip_id is null and book_id is null;
  insert into public.fee_rows(learner_id, school_id, day, title, amount, created_by, created_at)
    select l.id, s, x.day, x.title, x.amount, me, (x.day + time '08:00') at time zone 'Africa/Johannesburg' from public.learners l, lateral (
      select make_date(yr, t, 1) as day, 'School fees, ' || trim(to_char(make_date(yr, t, 1), 'Month')) as title, 1800 as amount from generate_series(1, tm) t
      union all select least(make_date(yr, t, 5), day0), 'Payment received', -1800 from generate_series(1, tm - behind[l.admission_no::int]) t) x where l.school_id = s;

  insert into public.absence_notes(learner_id, school_id, from_day, to_day, reason, created_by) values (thabo, s, day0, day0, 'Ill. He has a fever. We are seeing the clinic this morning.', me);
  delete from public.book_requests where learner_id = thabo and status = 'asked';
  update public.documents set checked = true, added_at = day0 - 352 where learner_id = thabo and name = 'Proof of residence';
  insert into public.documents(learner_id, school_id, name, checked) values (thabo, s, 'Parent or guardian''s ID', true) on conflict do nothing;
  update public.documents set added_at = day0 - 355 where learner_id = thabo and name = 'Parent or guardian''s ID';
  insert into public.family_contacts(learner_id, school_id, user_id, phone, address) select learner_id, s, me, '082 000 0000', '12 Aloe Street, Thornveld' from public.guardians where user_id = me and learner_id in (select id from public.learners where school_id = s);

  update public.slips set title = 'Science centre visit', day = day0 + 9, details = 'Bus leaves at 07:45 and returns at 15:00. Bring lunch.', cost = 120 where school_id = s and title = 'Science centre outing';
  update public.fee_rows set title = replace(title, 'outing', 'visit'), amount = 120 where school_id = s and slip_id is not null;
  insert into public.slips(id, class_id, school_id, title, day, details, cost, created_by) values (z, c4, s, 'Museum visit', day0 + 14, 'Return by 14:00. Lunch is provided.', 80, me);
  insert into public.slip_signs(slip_id, learner_id, signed_name, signed_by) select z, id, 'Parent of ' || first_name, null from public.learners where school_id = s and admission_no in ('19','23');

  delete from public.meetings where school_id = s;
  select id into d from public.meeting_days where school_id = s order by day limit 1;
  update public.meeting_days set minutes = 20, slots = 5 where id = d;
  insert into public.meetings(day_id, school_id, teacher_id, slot, learner_id) select d, s, me, 1, id from public.learners where school_id = s and admission_no = '4';
  update public.notices set body = '' where school_id = s and title = 'Parents'' evening';

  update public.threads set topic = 'Learning', created_at = now() - interval '4 days' where school_id = s and reader = 'teacher' and learner_id = thabo returning id into z;
  update public.thread_messages set body = 'Thabo enjoys Technology but worries about Natural Sciences. How can we help at home?', created_at = now() - interval '4 days' where thread_id = z;
  update public.threads set topic = 'Safety', handler = 'Deputy principal', created_at = now() - interval '3 days' where school_id = s and reader = 'principal' and learner_id = thabo returning id into z;
  update public.thread_messages set body = 'The gate on the east side is not staffed after school. Can someone be there until 15:00?', created_at = now() - interval '3 days' where thread_id = z;
  insert into public.thread_messages(thread_id, from_school, body, created_by, created_at) values (z, true, 'Thank you for raising this. We are changing the duty roster this week.', me, now() - interval '2 days');

  -- A visit starts without new alerts. What happens from now on rings the bell
  update public.assessments x set released_at = case when x.term = (select max(y.term) from public.assessments y where y.class_id = x.class_id and y.released) then now() - interval '3 days' end from public.classes c where c.id = x.class_id and c.school_id = s and x.released;
  insert into public.alert_prefs(user_id, seen_at) values (me, now()) on conflict (user_id) do update set seen_at = excluded.seen_at;
end $$;
revoke all on function private.fill_trial_parent(uuid) from public, anon, authenticated;

create or replace function private.start_trial() returns void
language plpgsql security definer set search_path = '' as $$
declare had boolean := exists (select 1 from private.trials where user_id = auth.uid()); s uuid;
begin
  perform private.start_trial_base(); -- also decides whether this person may have a pretend school
  if had then return; end if;
  select m.school_id into s from public.memberships m where m.user_id = auth.uid() and m.role = 'principal';
  perform private.fill_trial(s); perform private.fill_trial_teacher(s); perform private.fill_trial_principal(s); perform private.fill_trial_district(s); perform private.fill_trial_family(s); perform private.fill_trial_admin(s); perform private.fill_trial_adviser(s); perform private.fill_trial_coach(s); perform private.fill_trial_demo(s);
  perform private.fill_trial_parent(s);
end $$;
