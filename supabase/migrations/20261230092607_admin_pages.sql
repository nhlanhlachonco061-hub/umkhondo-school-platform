-- The rest of Umkhondo Admin: staff jobs, institutions, support requests, announcements, accounts, switches, monitoring, data checks and the admin log.
-- "scope" is empty for the real platform. For a visitor it is their own pretend district, so nobody meets anybody else's pretend work.

-- ---------- Umkhondo staff ----------
alter table public.platform_admins add column job text not null default 'full' check (job in ('full','help','data','sec'));
create function private.pretend(p_scope uuid) returns boolean
language sql stable security definer set search_path = '' as $$ select exists (select 1 from private.trials where district_id = p_scope) $$;
create function private.my_scope() returns uuid
language sql stable security definer set search_path = '' as $$ select district_id from private.trials where user_id = (select auth.uid()) limit 1 $$;
-- May this staff member do work of these jobs here? The platform administrator does every job.
create function private.runs(p_scope uuid, p_jobs text[]) returns boolean
language sql stable security definer set search_path = '' as $$
  select private.strong() and exists (select 1 from public.platform_admins a where a.user_id = (select auth.uid()) and (a.job = 'full' or a.job = any(p_jobs))
    and (a.district_id = p_scope or (a.district_id is null and not private.pretend(p_scope))))
$$;
create function private.need(p_scope uuid, p_jobs text[]) returns void
language plpgsql stable security definer set search_path = '' as $$
begin if private.runs(p_scope, p_jobs) is not true then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if; end $$;
create function private.school_scope(p_school uuid) returns uuid
language sql stable security definer set search_path = '' as $$ select district_id from public.schools where id = p_school $$;

-- ---------- The admin log ----------
create table private.admin_log (
  id bigint generated always as identity primary key,
  at timestamptz not null default now(),
  scope uuid references public.districts(id) on delete cascade,
  actor uuid, who text,
  kind text not null check (kind in ('Admin','Account','Permission','Security','Record','Data','System')),
  what text not null
);
create index on private.admin_log(scope, at desc);
create trigger no_change before update or delete on private.admin_log for each row when (old.scope is null) execute function private.audit_is_final();
create trigger no_truncate before truncate on private.admin_log for each statement execute function private.audit_is_final();
create function private.alog(p_scope uuid, p_kind text, p_what text) returns void
language sql security definer set search_path = '' as $$
  insert into private.admin_log(scope, actor, who, kind, what)
    values (case when private.pretend(p_scope) then p_scope end, auth.uid(), (select full_name from public.profiles where id = auth.uid()), p_kind, left(p_what, 400))
$$;

-- ---------- Accounts that are switched off ----------
create table private.accounts_off (user_id uuid primary key references public.profiles(id) on delete cascade, by_user uuid, at timestamptz not null default now());
create or replace function private.strong() returns boolean
language sql stable security definer set search_path = '' as $$
  select (coalesce(auth.jwt()->>'aal', '') = 'aal2' or not coalesce((select second_step from private.settings), true))
    and not exists (select 1 from private.accounts_off where user_id = (select auth.uid()))
$$;
create or replace function private.is_family(p_learner uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.learners l join public.schools s on s.id = l.school_id
    where l.id = p_learner and s.active and (l.user_id = (select auth.uid()) or exists (
      select 1 from public.guardians g where g.learner_id = l.id and g.user_id = (select auth.uid()))))
    and not exists (select 1 from private.accounts_off where user_id = (select auth.uid()))
$$;
-- Example accounts, so a visitor has someone to switch off
create table private.pretend_people (
  id uuid primary key default gen_random_uuid(), scope uuid not null references public.districts(id) on delete cascade, name text not null, role text not null,
  school_id uuid references public.schools(id) on delete cascade, is_on boolean not null default true, last_on date, second boolean not null default true
);
create index on private.pretend_people(scope);

-- ---------- Institutions ----------
create table private.school_accounts (
  school_id uuid primary key references public.schools(id) on delete cascade,
  kind text not null default 'Public school' check (kind in ('Public school','Independent school','School group')),
  area text not null default '' check (length(area) <= 80), contact text not null default '' check (length(contact) <= 120),
  plan text not null default 'Trial' check (plan in ('Trial','Starter','Professional','Public agreement')), renews date,
  state text not null default 'Setting up' check (state in ('Setting up','Active','Suspended','Inactive'))
);
create table private.school_requests (
  id uuid primary key default gen_random_uuid(), district_id uuid not null references public.districts(id) on delete cascade,
  name text not null check (length(trim(name)) between 1 and 120), kind text not null check (kind in ('Public school','Independent school','School group')),
  person text not null default '' check (length(person) <= 120), learners int check (learners between 0 and 99999), papers text not null default '' check (length(papers) <= 300),
  state text not null default 'Waiting' check (state in ('Waiting','Approved','Rejected')), reason text not null default '' check (length(reason) <= 500), asked_at timestamptz not null default now()
);
create index on private.school_requests(district_id);

create or replace function private.add_district(p_name text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  if not private.strong() or not exists (select 1 from public.platform_admins where user_id = auth.uid() and district_id is null and job = 'full') then
    raise exception 'Not allowed' using errcode = 'insufficient_privilege', hint = case when exists (select 1 from private.trials where user_id = auth.uid()) then 'pretend' else '' end; end if;
  insert into public.districts(name) values (trim(p_name)) returning id into v;
  perform private.alog(null, 'Admin', 'Added the district ' || trim(p_name));
  return v;
end $$;
create function private.register_school(p_name text, p_district uuid, p_kind text, p_area text, p_plan text, p_contact text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid := gen_random_uuid(); mine int;
begin
  perform private.need(p_district, '{}');
  select count(*) into mine from private.trials where user_id = auth.uid();
  if mine >= 10 then raise exception 'Not allowed' using errcode = 'insufficient_privilege', hint = 'pretend'; end if;
  if exists (select 1 from public.schools where district_id = p_district and lower(trim(name)) = lower(trim(p_name))) then raise exception 'There already' using errcode = 'unique_violation'; end if;
  if mine > 0 then insert into private.trials(school_id, user_id, district_id) values (v, auth.uid(), p_district); end if;
  insert into public.schools(id, name, district_id) values (v, trim(p_name), p_district);
  insert into private.school_accounts(school_id, kind, area, plan, contact) values (v, p_kind, trim(p_area), p_plan, trim(p_contact));
  perform private.alog(p_district, 'Admin', 'Registered ' || trim(p_name));
  return v;
end $$;
create or replace function private.add_school(p_name text, p_district uuid) returns uuid
language sql security definer set search_path = '' as $$ select private.register_school(p_name, p_district, 'Public school', '', 'Trial', '') $$;
create function private.set_school_state(p_school uuid, p_state text) returns void
language plpgsql security definer set search_path = '' as $$
declare d uuid := private.school_scope(p_school); n text;
begin
  perform private.need(d, '{}');
  update public.schools set active = p_state in ('Setting up','Active') where id = p_school returning name into n;
  if n is null then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  insert into private.school_accounts(school_id, state) values (p_school, p_state) on conflict (school_id) do update set state = excluded.state;
  perform private.alog(d, 'Admin', n || ' set to ' || lower(p_state));
end $$;
create or replace function private.set_school_active(p_school uuid, p_active boolean) returns void
language sql security definer set search_path = '' as $$ select private.set_school_state(p_school, case when p_active then 'Active' else 'Suspended' end) $$;
create function private.save_school_account(p_school uuid, p_kind text, p_area text, p_contact text, p_plan text, p_renews date) returns void
language plpgsql security definer set search_path = '' as $$
declare d uuid := private.school_scope(p_school); s record;
begin
  perform private.need(d, '{}');
  select name, active into s from public.schools where id = p_school;
  if s.name is null then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  insert into private.school_accounts(school_id, kind, area, contact, plan, renews, state) values (p_school, p_kind, trim(p_area), trim(p_contact), p_plan, p_renews, case when s.active then 'Active' else 'Suspended' end)
    on conflict (school_id) do update set kind = excluded.kind, area = excluded.area, contact = excluded.contact, plan = excluded.plan, renews = excluded.renews;
  perform private.alog(d, 'Admin', s.name || ': details saved, subscription ' || p_plan);
end $$;
create function private.add_request(p_district uuid, p_name text, p_kind text, p_person text, p_learners int, p_papers text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  perform private.need(p_district, array['help']);
  if (select count(*) from private.school_requests where district_id = p_district and state = 'Waiting') >= 100 then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  insert into private.school_requests(district_id, name, kind, person, learners, papers) values (p_district, trim(p_name), p_kind, trim(p_person), p_learners, trim(p_papers));
end $$;
create function private.decide_request(p_id uuid, p_ok boolean, p_reason text) returns void
language plpgsql security definer set search_path = '' as $$
declare r private.school_requests;
begin
  select * into r from private.school_requests where id = p_id and state = 'Waiting' for update;
  if r.id is null then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  perform private.need(r.district_id, '{}');
  if p_ok then perform private.register_school(r.name, r.district_id, r.kind, '', 'Trial', r.person);
  elsif trim(p_reason) = '' then raise exception 'A reason is needed' using errcode = 'check_violation'; end if;
  update private.school_requests set state = case when p_ok then 'Approved' else 'Rejected' end, reason = trim(p_reason) where id = p_id;
  perform private.alog(r.district_id, 'Admin', case when p_ok then 'Approved ' || r.name else 'Rejected ' || r.name || ': ' || trim(p_reason) end);
end $$;
create function private.admin_requests() returns table (id uuid, name text, kind text, person text, learners int, papers text, asked_at timestamptz)
language sql stable security definer set search_path = '' as $$
  select r.id, r.name, r.kind, r.person, r.learners, r.papers, r.asked_at from private.school_requests r where r.state = 'Waiting' and private.runs(r.district_id, array['help','data']) order by r.asked_at
$$;

-- ---------- Support requests ----------
create table public.help_tickets (
  id uuid primary key default gen_random_uuid(), no bigint generated always as identity (start with 101),
  scope uuid references public.districts(id) on delete cascade, school_id uuid references public.schools(id) on delete cascade, district_id uuid references public.districts(id) on delete cascade,
  created_by uuid references public.profiles(id) on delete cascade, who text not null default '', role text not null check (role in ('principal','teacher','parent','learner','coach','adviser','district')),
  category text not null check (category in ('Sign-in','Marks','Reports','Attendance','Training','Something else')), priority text not null default 'Normal' check (priority in ('High','Normal','Low')),
  body text not null check (length(trim(body)) between 1 and 1000),
  state text not null default 'New' check (state in ('New','In progress','Waiting for you','Resolved')),
  owner text not null default '' check (length(owner) <= 100), created_at timestamptz not null default now(), changed_at timestamptz not null default now()
);
create index on public.help_tickets(created_by); create index on public.help_tickets(scope, created_at desc); create index on public.help_tickets(school_id); create index on public.help_tickets(district_id);
create table public.ticket_notes (
  id bigint generated always as identity primary key, ticket_id uuid not null references public.help_tickets(id) on delete cascade,
  from_support boolean not null, body text not null check (length(trim(body)) between 1 and 1000), at timestamptz not null default now()
);
create index on public.ticket_notes(ticket_id);
create function private.my_ticket(p_ticket uuid) returns boolean
language sql stable security definer set search_path = '' as $$ select exists (select 1 from public.help_tickets where id = p_ticket and created_by = (select auth.uid())) $$;
create function private.ask_support(p_role text, p_school uuid, p_category text, p_body text) returns bigint
language plpgsql security definer set search_path = '' as $$
declare v bigint; sc uuid := private.my_scope(); d uuid;
begin
  if auth.uid() is null or not exists (select 1 from public.profiles where id = auth.uid()) or (select count(*) from public.help_tickets where created_by = auth.uid() and state <> 'Resolved') >= 10
    or (select count(*) from public.help_tickets where created_by = auth.uid() and created_at > now() - interval '1 day') >= 20 then
    raise exception 'Not allowed' using errcode = 'insufficient_privilege', hint = 'many_tickets'; end if;
  if p_role = 'district' then select o.district_id into d from public.district_officials o where o.user_id = auth.uid() and o.active limit 1; end if;
  insert into public.help_tickets(scope, school_id, district_id, created_by, role, category, body)
    values (sc, case when private.works_at(p_school) or private.family_at(p_school) then p_school end, d, auth.uid(), p_role, p_category, trim(p_body)) returning no into v;
  return v;
end $$;
create function private.answer_ticket(p_id uuid, p_body text) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not private.my_ticket(p_id) or (select count(*) from public.ticket_notes where ticket_id = p_id) >= 60 then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  insert into public.ticket_notes(ticket_id, from_support, body) values (p_id, false, trim(p_body));
  update public.help_tickets set state = case when owner = '' then 'New' else 'In progress' end, changed_at = now() where id = p_id;
end $$;
create function private.work_ticket(p_id uuid, p_state text, p_note text, p_owner text, p_category text, p_priority text) returns void
language plpgsql security definer set search_path = '' as $$
declare t public.help_tickets;
begin
  select * into t from public.help_tickets where id = p_id for update;
  perform private.need(t.scope, array['help']);
  if t.id is null or (p_state = 'Resolved' and coalesce(trim(p_note), '') = '') then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  if coalesce(trim(p_note), '') <> '' then insert into public.ticket_notes(ticket_id, from_support, body) values (p_id, true, trim(p_note)); end if;
  update public.help_tickets set state = coalesce(p_state, case when state = 'New' then 'In progress' else state end), owner = coalesce(trim(p_owner), owner), category = coalesce(p_category, category), priority = coalesce(p_priority, priority), changed_at = now() where id = p_id;
  perform private.alog(t.scope, 'Admin', 'UM-' || t.no || ': ' || coalesce(lower(p_state), 'given to ' || p_owner));
end $$;
-- A learner's name is never shown to Umkhondo staff
create function private.admin_tickets() returns table (id uuid, no bigint, place text, role text, who text, category text, priority text, body text, state text, owner text, created_at timestamptz, changed_at timestamptz, notes jsonb)
language sql stable security definer set search_path = '' as $$
  select t.id, t.no, coalesce(s.name, d.name, ''), t.role, case when t.role = 'learner' then 'A learner' else coalesce(nullif(t.who, ''), p.full_name, '') end, t.category, t.priority, t.body, t.state, t.owner, t.created_at, t.changed_at,
    (select coalesce(jsonb_agg(jsonb_build_object('at', n.at, 'body', n.body, 'ours', n.from_support) order by n.id), '[]') from public.ticket_notes n where n.ticket_id = t.id)
  from public.help_tickets t left join public.schools s on s.id = t.school_id left join public.districts d on d.id = t.district_id left join public.profiles p on p.id = t.created_by
  where private.runs(t.scope, array['help']) order by t.state = 'Resolved', t.created_at desc limit 300
$$;

-- ---------- Announcements and maintenance ----------
create table public.announcements (
  id uuid primary key default gen_random_uuid(), scope uuid references public.districts(id) on delete cascade,
  title text not null check (length(trim(title)) between 1 and 120), body text not null check (length(trim(body)) between 1 and 600),
  kind text not null check (kind in ('Information','Maintenance','Update')), to_role text not null check (to_role in ('all','principal','teacher','parent','learner','coach','adviser','district')),
  state text not null default 'Draft' check (state in ('Draft','Published','Ended')), created_at timestamptz not null default now(), shown_at timestamptz
);
create index on public.announcements(scope);
create table public.announcements_seen (
  announcement_id uuid not null references public.announcements(id) on delete cascade, user_id uuid not null default auth.uid() references public.profiles(id) on delete cascade, primary key (announcement_id, user_id)
);
create index on public.announcements_seen(user_id);
create table public.maintenance (
  id uuid primary key default gen_random_uuid(), scope uuid references public.districts(id) on delete cascade,
  title text not null check (length(trim(title)) between 1 and 120), day date not null, hours text not null check (length(trim(hours)) between 1 and 60), done boolean not null default false
);
create index on public.maintenance(scope);
create function private.save_announcement(p_id uuid, p_title text, p_body text, p_kind text, p_to text) returns void
language plpgsql security definer set search_path = '' as $$
declare sc uuid := private.my_scope();
begin
  perform private.need(sc, '{}');
  if p_id is null then insert into public.announcements(scope, title, body, kind, to_role) values (sc, trim(p_title), trim(p_body), p_kind, p_to);
  else update public.announcements set title = trim(p_title), body = trim(p_body), kind = p_kind, to_role = p_to where id = p_id and scope is not distinct from sc and state = 'Draft';
    if not found then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if; end if;
end $$;
create function private.move_announcement(p_id uuid, p_state text) returns void
language plpgsql security definer set search_path = '' as $$
declare sc uuid := private.my_scope(); t text;
begin
  perform private.need(sc, '{}');
  update public.announcements set state = p_state, shown_at = case when p_state = 'Published' then now() else shown_at end
    where id = p_id and scope is not distinct from sc and (state, p_state) in (('Draft','Published'),('Published','Ended')) returning title into t;
  if t is null then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  perform private.alog(sc, 'Admin', case when p_state = 'Published' then 'Published' else 'Ended' end || ' the announcement: ' || t);
end $$;
create function private.plan_maintenance(p_title text, p_day date, p_hours text, p_tell boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare sc uuid := private.my_scope();
begin
  perform private.need(sc, '{}');
  insert into public.maintenance(scope, title, day, hours) values (sc, trim(p_title), p_day, trim(p_hours));
  if p_tell then insert into public.announcements(scope, title, body, kind, to_role) values (sc, 'Planned maintenance on ' || to_char(p_day, 'FMDD FMMonth'), left(trim(p_title) || ', ' || trim(p_hours) || '. Umkhondo may be unavailable during this time.', 600), 'Maintenance', 'all'); end if;
  perform private.alog(sc, 'System', 'Maintenance planned: ' || trim(p_title));
end $$;
create function private.maintenance_done(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare sc uuid := private.my_scope(); t text;
begin
  perform private.need(sc, '{}');
  update public.maintenance set done = true where id = p_id and scope is not distinct from sc returning title into t;
  if t is null then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  perform private.alog(sc, 'System', 'Maintenance done: ' || t);
end $$;

-- ---------- Settings for the whole platform ----------
create table private.platform_rules (
  scope uuid references public.districts(id) on delete cascade,
  off text[] not null default '{}', alerts_off text[] not null default '{}' check (alerts_off <@ array['absent','marks','fees','sport','school']), steps text[] not null default '{}',
  att smallint not null default 85 check (att between 60 and 95), avg smallint not null default 50 check (avg between 30 and 70), idle smallint not null default 60 check (idle in (15, 30, 60)),
  unique nulls not distinct (scope)
);
insert into private.platform_rules default values;
create function private.the_rules() returns private.platform_rules
language sql stable security definer set search_path = '' as $$ select r from private.platform_rules r where r.scope is not distinct from private.my_scope() $$;
-- What the app needs before it draws a page. Switching a page off hides it; who may read what stays with the rules of each table.
create function private.my_rules() returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('off', coalesce(r.off, '{}'), 'alerts_off', coalesce(r.alerts_off, '{}'), 'steps', coalesce(r.steps, '{}'), 'att', coalesce(r.att, 85), 'avg', coalesce(r.avg, 50), 'idle', coalesce(r.idle, 60),
    'account_off', exists (select 1 from private.accounts_off where user_id = auth.uid()),
    'paused', (select coalesce(jsonb_agg(distinct s.name), '[]') from public.schools s where not s.active and (exists (select 1 from public.memberships m where m.school_id = s.id and m.user_id = auth.uid() and m.active)
      or exists (select 1 from public.learners l where l.school_id = s.id and (l.user_id = auth.uid() or exists (select 1 from public.guardians g where g.learner_id = l.id and g.user_id = auth.uid()))))))
  from (select 1) one left join lateral private.the_rules() r on true
$$;
create function private.set_switch(p_list text, p_key text, p_on boolean, p_name text) returns void
language plpgsql security definer set search_path = '' as $$
declare sc uuid := private.my_scope();
begin
  perform private.need(sc, case when p_list = 'steps' then array['data'] when p_list = 'off' and p_key like 'page|%' then array['sec'] else '{}' end);
  if p_key !~ '^[a-z]+(\|[a-z0-9]+){0,2}$' or length(p_key) > 60 or p_list not in ('off','alerts_off','steps') or p_key ~ '\|admin(\||$)' then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  insert into private.platform_rules(scope) values (sc) on conflict (scope) do nothing;
  -- In "off" and "alerts_off" a key means: switched off. In "steps" it means: this step is done.
  update private.platform_rules set
    off = case when p_list <> 'off' then off when p_on then array_remove(off, p_key) else array_remove(off, p_key) || p_key end,
    alerts_off = case when p_list <> 'alerts_off' then alerts_off when p_on then array_remove(alerts_off, p_key) else array_remove(alerts_off, p_key) || p_key end,
    steps = case when p_list <> 'steps' then steps when p_on then array_remove(steps, p_key) || p_key else array_remove(steps, p_key) end
    where scope is not distinct from sc;
  perform private.alog(sc, case when p_key like 'page|%' then 'Permission' when p_list = 'steps' then 'Data' else 'System' end, left(p_name, 200) || case when p_list = 'steps' then case when p_on then ': done' else ': not done' end else case when p_on then ' switched on' else ' switched off' end end);
end $$;
create function private.set_numbers(p_att int, p_avg int, p_idle int) returns void
language plpgsql security definer set search_path = '' as $$
declare sc uuid := private.my_scope();
begin
  perform private.need(sc, '{}');
  insert into private.platform_rules(scope, att, avg, idle) values (sc, p_att, p_avg, p_idle) on conflict (scope) do update set att = excluded.att, avg = excluded.avg, idle = excluded.idle;
  perform private.alog(sc, 'System', format('Check-in below %s%% attendance or %s%% average. Sign out after %s minutes', p_att, p_avg, p_idle));
end $$;
-- Learners to check in with, now with the platform's own two limits
create or replace function private.class_health(p_classes uuid[]) returns jsonb
language sql stable security definer set search_path = '' as $$
  with ru as materialized (select coalesce(max(r.att), 85)::int att, coalesce(max(r.avg), 50)::int av from private.the_rules() r), cs as materialized (
    select c.id, c.name from public.classes c where c.id = any(p_classes) and (private.runs_class(c.id) or private.teaches(c.id))
  ), xs as materialized (
    select x.id, x.weight from public.assessments x join cs on cs.id = x.class_id
    where private.runs_class(x.class_id) or private.teaches(x.class_id, x.subject, true)
  ), att as (
    select a.learner_id, count(*) n, 100.0 * count(*) filter (where a.status <> 'absent') / count(*) p
    from public.attendance a join cs on cs.id = a.class_id where a.day > (now() at time zone 'Africa/Johannesburg')::date - 30 group by a.learner_id
  ), av as (
    select m.learner_id, sum(m.mark * xs.weight) / sum(xs.weight) a from public.marks m join xs on xs.id = m.assessment_id where m.mark is not null group by m.learner_id
  ), ls as (
    select l.id, l.first_name || ' ' || l.last_name as name, cs.name as class, case when att.n >= 5 then round(att.p) end attendance, round(av.a) average
    from public.enrolments e join cs on cs.id = e.class_id join public.learners l on l.id = e.learner_id
    left join att on att.learner_id = l.id left join av on av.learner_id = l.id where e.left_on is null
  ), low as (select ls.*, greatest(ru.att - coalesce(attendance, 100), ru.av - coalesce(average, 100)) worst from ls, ru where attendance < ru.att or average < ru.av)
  select jsonb_build_object('average', (select round(avg(average)) from ls), 'count', (select count(*) from low),
    'learners', (select coalesce(jsonb_agg(to_jsonb(x) - 'worst'), '[]') from (select * from low order by worst desc, name limit 6) x))
$$;

-- ---------- Monitoring: counted, not guessed ----------
create table private.use_days (
  scope uuid references public.districts(id) on delete cascade, day date not null, role text not null, -- role '' counts the people of that day
  people int not null default 0, opens int not null default 0, ms bigint not null default 0, unique nulls not distinct (scope, day, role)
);
create table private.used_on (user_id uuid not null references public.profiles(id) on delete cascade, day date not null, primary key (user_id, day));
create table private.app_errors (
  id uuid primary key default gen_random_uuid(), scope uuid references public.districts(id) on delete cascade, place text not null, what text not null,
  n int not null default 1, first_at timestamptz not null default now(), last_at timestamptz not null default now(), fixed boolean not null default false, unique nulls not distinct (scope, place, what)
);
create function private.note_use(p_role text, p_opens int, p_ms bigint) returns void
language plpgsql security definer set search_path = '' as $$
declare sc uuid := private.my_scope(); d date := (now() at time zone 'Africa/Johannesburg')::date; o int := least(greatest(coalesce(p_opens, 0), 0), 50);
begin
  if auth.uid() is null or p_role is null or p_role !~ '^[a-z]{1,12}$' then return; end if;
  insert into private.used_on(user_id, day) select id, d from public.profiles where id = auth.uid() on conflict do nothing;
  if found then
    insert into private.use_days as u (scope, day, role, people) values (sc, d, '', 1) on conflict (scope, day, role) do update set people = u.people + 1;
    delete from private.used_on where day < d - 7; delete from private.use_days where day < d - 60;
  end if;
  if o > 0 then insert into private.use_days as u (scope, day, role, opens, ms) values (sc, d, p_role, o, least(greatest(p_ms, 0), o * 30000::bigint))
    on conflict (scope, day, role) do update set opens = u.opens + excluded.opens, ms = u.ms + excluded.ms; end if;
end $$;
-- Only the kind of error and the page. Anything in quotes, any number and any email is taken out first.
create function private.note_error(p_place text, p_what text) returns void
language plpgsql security definer set search_path = '' as $$
declare sc uuid := private.my_scope(); w text := left(regexp_replace(regexp_replace(regexp_replace(coalesce(p_what, ''), '"[^"]*"|''[^'']*''|`[^`]*`', '…', 'g'), '\S+@\S+', '…', 'g'), '[0-9]+', '#', 'g'), 160); pl text := left(regexp_replace(coalesce(p_place, ''), '[^a-z ,-]', '', 'gi'), 60);
begin
  if auth.uid() is null or trim(w) = '' then return; end if;
  update private.app_errors set n = n + 1, last_at = now(), fixed = false where scope is not distinct from sc and place = pl and what = w;
  if found or (select count(*) from private.app_errors where scope is not distinct from sc) >= 300 then return; end if;
  insert into private.app_errors(scope, place, what) values (sc, pl, w) on conflict do nothing;
end $$;
create function private.sees_error(p_scope uuid) returns boolean
language sql stable security definer set search_path = '' as $$ select private.runs(p_scope, array['help','data','sec']) or (p_scope is not null and private.runs(null, array['help','data','sec'])) $$;
create function private.admin_health() returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when private.runs(private.my_scope(), array['help','data','sec']) then jsonb_build_object(
    'days', (select coalesce(jsonb_agg(jsonb_build_object('day', day, 'people', people) order by day), '[]') from private.use_days where scope is not distinct from private.my_scope() and role = '' and day > current_date - 14),
    'pages', (select coalesce(jsonb_agg(x order by x.role), '[]') from (select role, sum(opens) opens, round(sum(ms)::numeric / nullif(sum(opens), 0) / 1000, 1) secs from private.use_days where scope is not distinct from private.my_scope() and role <> '' and day > current_date - 14 group by role) x),
    'errors', (select coalesce(jsonb_agg(x), '[]') from (select id, place, what, n, last_at, fixed, scope is not null and private.my_scope() is null visitor from private.app_errors where private.sees_error(scope) order by fixed, last_at desc limit 40) x),
    'size', case when private.my_scope() is null then pg_database_size(current_database()) end) end
$$;
create function private.error_fixed(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare e private.app_errors;
begin
  select * into e from private.app_errors where id = p_id;
  if e.id is null or private.sees_error(e.scope) is not true or not exists (select 1 from public.platform_admins where user_id = auth.uid() and job in ('full','data')) then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  update private.app_errors set fixed = true where id = p_id;
  perform private.alog(private.my_scope(), 'System', 'Marked an error as fixed: ' || e.what);
end $$;

-- What Umkhondo asked a school to correct
create table public.data_asks (
  id uuid primary key default gen_random_uuid(), school_id uuid not null references public.schools(id) on delete cascade,
  key text not null check (key in ('twice','nohead','noreg','noteacher','nobirth','noclass','noparent','nodocs')), n int not null, asked_at timestamptz not null default now(), fixed boolean not null default false, fixed_at timestamptz
);
create index on public.data_asks(school_id); create unique index on public.data_asks(school_id, key) where not fixed;

-- ---------- Schools, for every Umkhondo staff member ----------
create function private.admin_schools() returns table (id uuid, district_id uuid, district text, name text, state text, kind text, area text, contact text, plan text, renews date, learners bigint, parents bigint, staff bigint, principals bigint, last_used date, tickets bigint, asks bigint)
language sql stable security definer set search_path = '' as $$
  select s.id, s.district_id, d.name, s.name, coalesce(a.state, case when s.active then 'Active' else 'Suspended' end), coalesce(a.kind, 'Public school'), coalesce(a.area, ''), coalesce(a.contact, ''), coalesce(a.plan, 'Trial'), a.renews,
    (select count(*) from public.enrolments e where e.school_id = s.id and e.left_on is null),
    (select count(distinct g.user_id) from public.guardians g join public.learners l on l.id = g.learner_id where l.school_id = s.id),
    (select count(distinct m.user_id) from public.memberships m where m.school_id = s.id and m.active),
    (select count(*) from public.memberships m where m.school_id = s.id and m.active and m.role = 'principal'),
    (select (max(u.last_sign_in_at) at time zone 'Africa/Johannesburg')::date from public.memberships m join auth.users u on u.id = m.user_id where m.school_id = s.id),
    (select count(*) from public.help_tickets t where t.school_id = s.id and t.state <> 'Resolved'), (select count(*) from public.data_asks q where q.school_id = s.id and not q.fixed)
  from public.schools s left join public.districts d on d.id = s.district_id left join private.school_accounts a on a.school_id = s.id
  where private.runs(s.district_id, array['help','data','sec']) order by s.name
$$;

-- ---------- Accounts ----------
create function private.admin_accounts(p_role text, p_school uuid, p_find text) returns table (user_id uuid, name text, role text, school_id uuid, place text, is_on boolean, last_on date, second boolean, example boolean)
language sql stable security definer set search_path = '' as $$
  select x.user_id, case when x.role = 'learner' then 'Learner account ' || upper(left(x.user_id::text, 4)) else coalesce(p.full_name, '') end, x.role, x.school_id, x.place,
    x.active and not exists (select 1 from private.accounts_off o where o.user_id = x.user_id), (u.last_sign_in_at at time zone 'Africa/Johannesburg')::date,
    exists (select 1 from auth.mfa_factors f where f.user_id = x.user_id and f.status::text = 'verified'), false
  from (
    select m.user_id, m.role, m.school_id, s.name place, m.active from public.memberships m join public.schools s on s.id = m.school_id where private.runs(s.district_id, array['help','sec'])
    union all select distinct g.user_id, 'parent', s.id, s.name, true from public.guardians g join public.learners l on l.id = g.learner_id join public.schools s on s.id = l.school_id where private.runs(s.district_id, array['help','sec'])
    union all select l.user_id, 'learner', s.id, s.name, true from public.learners l join public.schools s on s.id = l.school_id where l.user_id is not null and private.runs(s.district_id, array['help','sec'])
    union all select o.user_id, 'district', null, d.name, o.active from public.district_officials o join public.districts d on d.id = o.district_id where private.runs(o.district_id, array['help','sec'])
  ) x join public.profiles p on p.id = x.user_id join auth.users u on u.id = x.user_id
  where (p_role = '' or x.role = p_role) and (p_school is null or x.school_id = p_school) and (p_find = '' or (x.role <> 'learner' and position(lower(p_find) in lower(coalesce(p.full_name, ''))) > 0))
  union all select q.id, q.name, q.role, q.school_id, coalesce(s.name, d.name), q.is_on, q.last_on, q.second, true from private.pretend_people q join public.districts d on d.id = q.scope left join public.schools s on s.id = q.school_id
    where private.runs(q.scope, array['help','sec']) and (p_role = '' or q.role = p_role) and (p_school is null or q.school_id = p_school) and (p_find = '' or position(lower(p_find) in lower(q.name)) > 0)
  order by 2, 3 limit 300
$$;
create function private.set_account(p_user uuid, p_on boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare sc uuid := private.my_scope(); n text;
begin
  perform private.need(sc, array['sec']);
  update private.pretend_people set is_on = p_on where id = p_user and scope = sc returning name into n;
  if n is null then
    -- Never yourself, never another person's pretend school, and a colleague only by the platform administrator
    if sc is not null or p_user = auth.uid() or exists (select 1 from private.trials where user_id = p_user) or (exists (select 1 from public.platform_admins where user_id = p_user) and not private.runs(null, '{}')) then
      raise exception 'Not allowed' using errcode = 'insufficient_privilege', hint = case when p_user = auth.uid() then 'yourself' else '' end; end if;
    select case when exists (select 1 from public.learners where user_id = p_user) then 'learner account ' || upper(left(p_user::text, 4)) else full_name end into n from public.profiles where id = p_user;
    if n is null then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
    if p_on then delete from private.accounts_off where user_id = p_user; else insert into private.accounts_off(user_id, by_user) values (p_user, auth.uid()) on conflict do nothing; end if;
  end if;
  perform private.alog(sc, 'Account', case when p_on then 'Switched on ' else 'Switched off ' end || n);
end $$;
create function private.change_role(p_user uuid, p_school uuid, p_from text, p_to text) returns void
language plpgsql security definer set search_path = '' as $$
declare sc uuid := private.my_scope(); n text;
begin
  perform private.need(private.school_scope(p_school), array['sec']);
  if p_to not in ('principal','teacher','coach','adviser') or p_from not in ('principal','teacher','coach','adviser') then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  update private.pretend_people set role = p_to where id = p_user and scope = sc and school_id = p_school and role = p_from returning name into n;
  if n is null then
    if p_user = auth.uid() then raise exception 'Not allowed' using errcode = 'insufficient_privilege', hint = 'yourself'; end if;
    update public.memberships set active = false where user_id = p_user and school_id = p_school and role = p_from and active;
    if not found then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
    insert into public.memberships(school_id, user_id, role) values (p_school, p_user, p_to) on conflict (school_id, user_id, role) do update set active = true;
    select full_name into n from public.profiles where id = p_user;
  end if;
  perform private.alog(private.school_scope(p_school), 'Permission', coalesce(n, '') || ': ' || p_from || ' changed to ' || p_to);
end $$;
create or replace function private.may_reset(p_by uuid, p_user uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  with links as (
    select school_id from public.memberships where user_id = p_user
    union all select l.school_id from public.guardians g join public.learners l on l.id = g.learner_id where g.user_id = p_user
    union all select school_id from public.learners where user_id = p_user
  ), mine as (
    select m.school_id from public.memberships m join public.schools s on s.id = m.school_id
    where m.user_id = p_by and m.role = 'principal' and m.active and s.active
  )
  select p_by <> p_user
    and not exists (select 1 from private.accounts_off where user_id = p_by)
    and not exists (select 1 from public.platform_admins where user_id = p_user)
    and (exists (select 1 from public.platform_admins where user_id = p_by and district_id is null and job in ('full','sec','help'))
      or (exists (select 1 from links)
        and not exists (select 1 from links where school_id not in (select school_id from mine))
        and not exists (select 1 from public.memberships where user_id = p_user and role = 'principal')
        and not exists (select 1 from public.district_officials where user_id = p_user)))
$$;

-- ---------- Codes: principals and officials by administrator or security, Umkhondo staff only by the administrator ----------
alter table private.join_codes drop constraint join_codes_kind_check, drop constraint join_codes_check, add column job text;
alter table private.join_codes add constraint join_codes_kind_check check (kind in ('principal','teacher','coach','adviser','parent','learner','official','admin')),
  add constraint join_codes_check check (case when kind = 'admin' then job is not null when kind = 'official' then district_id is not null when kind in ('parent','learner') then learner_id is not null and school_id is not null else school_id is not null end);
create or replace function private.make_code(p_kind text, p_school uuid, p_learner uuid, p_district uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v_school uuid := p_school; v_code text; ok boolean; boss boolean := false;
begin
  if p_kind in ('parent','learner') then select school_id into v_school from public.learners where id = p_learner; end if;
  if p_kind = 'official' then boss := private.runs(p_district, array['sec']); ok := boss;
  elsif p_kind = 'principal' then ok := private.has_role(v_school, 'principal'); if not ok then boss := exists (select 1 from public.schools where id = v_school) and private.runs(private.school_scope(v_school), array['sec']); ok := boss; end if;
  elsif p_kind = 'admin' then ok := false;
  else ok := private.has_role(v_school, 'principal'); end if;
  if ok is not true then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  if exists (select 1 from private.trials where school_id = v_school or district_id = p_district or user_id = auth.uid()) then
    raise exception 'Nobody can join a pretend school' using errcode = 'P0001', hint = 'pretend'; end if;
  v_code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12));
  insert into private.join_codes(fingerprint, kind, school_id, learner_id, district_id, created_by)
  values (private.fingerprint(v_code), p_kind, case when p_kind <> 'official' then v_school end, case when p_kind in ('parent','learner') then p_learner end, case when p_kind = 'official' then p_district end, auth.uid());
  if boss then perform private.alog(null, 'Account', case when p_kind = 'official' then 'Made a code for an official of ' || (select name from public.districts where id = p_district) else 'Made a code for a principal of ' || (select name from public.schools where id = v_school) end); end if;
  return substr(v_code, 1, 4) || '-' || substr(v_code, 5, 4) || '-' || substr(v_code, 9, 4);
end $$;
create function private.make_staff_code(p_job text) returns text
language plpgsql security definer set search_path = '' as $$
declare v_code text := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12));
begin
  if exists (select 1 from private.trials where user_id = auth.uid()) then raise exception 'Not in a pretend school' using errcode = 'P0001', hint = 'pretend'; end if;
  perform private.need(null, '{}');
  if p_job is null or p_job not in ('full','help','data','sec') then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  insert into private.join_codes(fingerprint, kind, job, created_by, expires_at) values (private.fingerprint(v_code), 'admin', p_job, auth.uid(), now() + interval '3 days');
  perform private.alog(null, 'Security', 'Made a code for a new Umkhondo staff member (' || p_job || ')');
  return substr(v_code, 1, 4) || '-' || substr(v_code, 5, 4) || '-' || substr(v_code, 9, 4);
end $$;
create or replace function private.use_code_for(p_code text, p_user uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare j private.join_codes;
begin
  select * into j from private.join_codes where fingerprint = private.fingerprint(p_code) for update;
  if not private.code_works(p_code) then raise exception 'This code does not work' using errcode = 'P0001', hint = 'bad_code'; end if;
  if j.kind = 'admin' then
    -- Only while the person who made it is still a platform administrator
    if exists (select 1 from public.platform_admins where user_id = p_user) or not exists (select 1 from public.platform_admins a where a.user_id = j.created_by and a.job = 'full' and a.district_id is null and not exists (select 1 from private.accounts_off o where o.user_id = a.user_id)) then
      raise exception 'This code does not work' using errcode = 'P0001', hint = 'bad_code'; end if;
    insert into public.platform_admins(user_id, job) values (p_user, j.job);
  elsif j.kind = 'official' then
    insert into public.district_officials(district_id, user_id) values (j.district_id, p_user) on conflict (district_id, user_id) do update set active = true;
  elsif j.kind = 'parent' then
    insert into public.guardians(learner_id, user_id) values (j.learner_id, p_user) on conflict do nothing;
  elsif j.kind = 'learner' then
    if exists (select 1 from public.learners where user_id = p_user) then raise exception 'Already linked' using errcode = 'P0001', hint = 'bad_code'; end if;
    update public.learners set user_id = p_user where id = j.learner_id;
  else
    insert into public.memberships(school_id, user_id, role) values (j.school_id, p_user, j.kind) on conflict (school_id, user_id, role) do update set active = true;
  end if;
  update private.join_codes set used_by = p_user, used_at = now() where fingerprint = j.fingerprint;
end $$;
create function private.admin_staff() returns table (user_id uuid, name text, job text)
language sql stable security definer set search_path = '' as $$
  select a.user_id, p.full_name, a.job from public.platform_admins a join public.profiles p on p.id = a.user_id
  where a.district_id is not distinct from private.my_scope() and private.runs(private.my_scope(), array['help','data','sec']) order by p.full_name
$$;
-- An empty job takes the access away. A visitor may change only their own pretend job, to look around.
create function private.set_admin_job(p_user uuid, p_job text) returns void
language plpgsql security definer set search_path = '' as $$
declare sc uuid := private.my_scope(); n text;
begin
  if sc is not null then
    if p_user <> auth.uid() or p_job is null or p_job = '' then raise exception 'Not allowed' using errcode = 'insufficient_privilege', hint = 'pretend'; end if;
    update public.platform_admins set job = p_job where user_id = p_user and district_id = sc; return; end if;
  perform private.need(null, '{}');
  if p_user = auth.uid() then raise exception 'Not allowed' using errcode = 'insufficient_privilege', hint = 'yourself'; end if;
  if p_job = '' then delete from public.platform_admins where user_id = p_user and district_id is null; else update public.platform_admins set job = p_job where user_id = p_user and district_id is null; end if;
  if not found then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  select full_name into n from public.profiles where id = p_user;
  perform private.alog(null, 'Security', case when p_job = '' then 'Took away the Umkhondo access of ' || n else n || ' now has the Umkhondo job ' || p_job end);
end $$;

-- ---------- Data quality: counts only, never names ----------
create function private.data_counts(p_schools uuid[]) returns table (school_id uuid, key text, n bigint, of_all bigint)
language sql stable security definer set search_path = '' as $$
  with s as (select unnest(p_schools) id), l as materialized (select l.*, e.class_id from public.learners l join public.enrolments e on e.learner_id = l.id and e.left_on is null where l.school_id = any(p_schools)),
  c as materialized (select c.* from public.classes c where c.school_id = any(p_schools) and c.year = (select max(y.year) from public.classes y where y.school_id = c.school_id))
  select s.id, 'twice', (select count(*) from (select 1 from l where l.school_id = s.id and l.date_of_birth is not null group by lower(l.first_name), lower(l.last_name), l.date_of_birth having count(distinct l.id) > 1) d), (select count(distinct l.id) from l where l.school_id = s.id) from s
  union all select s.id, 'nohead', (not exists (select 1 from public.memberships m where m.school_id = s.id and m.role = 'principal' and m.active))::int, 1 from s
  union all select s.id, 'noreg', count(c.id) filter (where exists (select 1 from l where l.class_id = c.id) and not exists (select 1 from public.attendance a where a.class_id = c.id and a.day > current_date - 7)), count(c.id) from s left join c on c.school_id = s.id group by s.id
  union all select s.id, 'noteacher', count(c.id) filter (where not exists (select 1 from public.class_teachers t where t.class_id = c.id and t.is_class_teacher)), count(c.id) from s left join c on c.school_id = s.id group by s.id
  union all select s.id, 'nobirth', count(l.id) filter (where l.date_of_birth is null), count(l.id) from s left join l on l.school_id = s.id group by s.id
  union all select s.id, 'noclass', count(x.id) filter (where not exists (select 1 from public.enrolments e where e.learner_id = x.id)), count(x.id) from s left join public.learners x on x.school_id = s.id group by s.id
  union all select s.id, 'noparent', count(l.id) filter (where not exists (select 1 from public.guardians g where g.learner_id = l.id)), count(l.id) from s left join l on l.school_id = s.id group by s.id
  union all select s.id, 'nodocs', count(l.id) filter (where (select count(*) from public.documents d where d.learner_id = l.id) < 4), count(l.id) from s left join l on l.school_id = s.id group by s.id
$$;
create function private.data_checks() returns table (school_id uuid, school text, key text, n bigint, of_all bigint)
language sql stable security definer set search_path = '' as $$
  select c.school_id, s.name, c.key, c.n, c.of_all from private.data_counts((select coalesce(array_agg(x.id), '{}') from public.schools x where x.active and private.runs(x.district_id, array['data']))) c join public.schools s on s.id = c.school_id where c.n > 0 order by s.name, c.key
$$;
create function private.ask_fix(p_school uuid, p_key text) returns void
language plpgsql security definer set search_path = '' as $$
declare d uuid := private.school_scope(p_school); v bigint;
begin
  perform private.need(d, array['data']);
  select c.n into v from private.data_counts(array[p_school]) c where c.key = p_key;
  if coalesce(v, 0) = 0 then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  insert into public.data_asks(school_id, key, n) values (p_school, p_key, v);
  perform private.alog(d, 'Data', 'Asked ' || (select name from public.schools where id = p_school) || ' to fix a data problem');
end $$;
create function private.fixed_ask(p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare q public.data_asks;
begin
  select * into q from public.data_asks where id = p_id and not fixed;
  if q.id is null or not (private.has_role(q.school_id, 'principal') or private.runs(private.school_scope(q.school_id), array['data'])) then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  update public.data_asks set fixed = true, fixed_at = now() where id = p_id;
  perform private.alog(private.school_scope(q.school_id), 'Data', 'A data problem at ' || (select name from public.schools where id = q.school_id) || ' was marked as fixed');
end $$;

-- ---------- Umkhondo may check one record once, if the principal agrees. It sees which fields are filled in, not what they say ----------
create table public.record_checks (
  id uuid primary key default gen_random_uuid(), school_id uuid not null references public.schools(id) on delete cascade, admission_no text not null check (length(trim(admission_no)) between 1 and 40),
  why text not null check (length(trim(why)) between 1 and 400), state text not null default 'Waiting' check (state in ('Waiting','Allowed','Refused','Used')), asked_at timestamptz not null default now(), decided_at timestamptz
);
create index on public.record_checks(school_id);
create function private.ask_record(p_school uuid, p_no text, p_why text) returns void
language plpgsql security definer set search_path = '' as $$
declare d uuid := private.school_scope(p_school);
begin
  perform private.need(d, array['data']);
  if not exists (select 1 from public.schools where id = p_school) or (select count(*) from public.record_checks where school_id = p_school and state = 'Waiting') >= 20 then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  insert into public.record_checks(school_id, admission_no, why) values (p_school, trim(p_no), trim(p_why));
  perform private.alog(d, 'Record', 'Asked ' || (select name from public.schools where id = p_school) || ' to allow a check of one record');
end $$;
create function private.decide_record(p_id uuid, p_ok boolean) returns void
language plpgsql security definer set search_path = '' as $$
declare s uuid;
begin
  update public.record_checks set state = case when p_ok then 'Allowed' else 'Refused' end, decided_at = now() where id = p_id and state = 'Waiting' and private.has_role(school_id, 'principal') returning school_id into s;
  if s is null then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  perform private.alog(private.school_scope(s), 'Record', (select name from public.schools where id = s) || case when p_ok then ' allowed the check of one record' else ' refused the check of one record' end);
end $$;
create function private.use_record(p_id uuid) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare r public.record_checks; l public.learners; o jsonb;
begin
  select * into r from public.record_checks where id = p_id for update;
  perform private.need(private.school_scope(r.school_id), array['data']);
  if r.id is null or r.state <> 'Allowed' or r.decided_at < now() - interval '7 days' then raise exception 'Not allowed' using errcode = 'insufficient_privilege'; end if;
  update public.record_checks set state = 'Used' where id = p_id;
  select * into l from public.learners where school_id = r.school_id and admission_no = r.admission_no;
  perform private.alog(private.school_scope(r.school_id), 'Record', 'Checked which fields of one record are filled in, at ' || (select name from public.schools where id = r.school_id));
  if l.id is null then return '{}'; end if;
  if not exists (select 1 from private.trials where school_id = r.school_id) then
    insert into public.audit_log(actor, school_id, learner_id, action, table_name) values (auth.uid(), r.school_id, l.id, 'open', 'support check'); end if;
  return jsonb_build_object('Date of birth', l.date_of_birth is not null, 'Class', exists (select 1 from public.enrolments where learner_id = l.id and left_on is null), 'A parent''s account', exists (select 1 from public.guardians where learner_id = l.id),
    'The learner''s own account', l.user_id is not null, 'Marks', exists (select 1 from public.marks where learner_id = l.id and mark is not null), 'Registers', exists (select 1 from public.attendance where learner_id = l.id), 'All four documents', (select count(*) from public.documents where learner_id = l.id) >= 4);
end $$;
create or replace function private.record_opens(p_learner uuid) returns table (at timestamptz, who text, job text, what text)
language sql stable security definer set search_path = '' as $$
  select a.at, p.full_name, case a.table_name when 'support case' then 'district' when 'support check' then 'umkhondo' else coalesce((select string_agg(m.role, ', ' order by m.role) from public.memberships m where m.user_id = a.actor and m.school_id = a.school_id), '') end, a.table_name
  from public.audit_log a left join public.profiles p on p.id = a.actor
  where a.learner_id = p_learner and a.action = 'open' and a.actor is distinct from auth.uid() and private.is_guardian(p_learner) order by a.at desc limit 200
$$;

-- What Umkhondo staff did, and that records were opened. No learner is named.
create function private.admin_audit(p_n int) returns table (at timestamptz, kind text, who text, mine boolean, what text)
language sql stable security definer set search_path = '' as $$
  select x.* from (
    (select l.at, l.kind, l.who, l.actor = auth.uid(), l.what from private.admin_log l where l.scope is not distinct from private.my_scope() and private.runs(private.my_scope(), array['sec']) order by l.at desc limit least(p_n, 2000))
    union all (select a.at, 'Record', p.full_name, a.actor = auth.uid(), 'Opened ' || case a.table_name when 'record' then 'a learner record' when 'support check' then 'the list of filled fields of a record' when 'support case' then 'a support plan' else 'a document' end || ' at ' || s.name || ' (learner hidden)'
      from public.audit_log a join public.schools s on s.id = a.school_id left join public.profiles p on p.id = a.actor where a.action = 'open' and private.my_scope() is null and private.runs(null, array['sec']) order by a.at desc limit least(p_n, 2000))
    union all (select a.at, case a.action when 'insert' then 'Account' else 'Security' end, p.full_name, a.actor = auth.uid(), case a.action when 'insert' then 'Made a password reset code' else 'Chose a new password with a reset code' end
      from public.audit_log a left join public.profiles p on p.id = a.actor where a.table_name = 'password_reset' and private.my_scope() is null and private.runs(null, array['sec']) order by a.at desc limit least(p_n, 2000))) x
  order by 1 desc limit least(p_n, 2000)
$$;

-- ---------- Doors the app may use ----------
create function public.set_school_state(p_school uuid, p_state text) returns void language sql security invoker set search_path = '' as $$ select private.set_school_state(p_school, p_state) $$;
create function public.register_school(p_name text, p_district uuid, p_kind text, p_area text, p_plan text, p_contact text) returns uuid language sql security invoker set search_path = '' as $$ select private.register_school(p_name, p_district, p_kind, p_area, p_plan, p_contact) $$;
create function public.save_school_account(p_school uuid, p_kind text, p_area text, p_contact text, p_plan text, p_renews date) returns void language sql security invoker set search_path = '' as $$ select private.save_school_account(p_school, p_kind, p_area, p_contact, p_plan, p_renews) $$;
create function public.add_request(p_district uuid, p_name text, p_kind text, p_person text, p_learners int, p_papers text) returns void language sql security invoker set search_path = '' as $$ select private.add_request(p_district, p_name, p_kind, p_person, p_learners, p_papers) $$;
create function public.decide_request(p_id uuid, p_ok boolean, p_reason text default '') returns void language sql security invoker set search_path = '' as $$ select private.decide_request(p_id, p_ok, p_reason) $$;
create function public.admin_requests() returns table (id uuid, name text, kind text, person text, learners int, papers text, asked_at timestamptz) language sql stable security invoker set search_path = '' as $$ select * from private.admin_requests() $$;
create function public.ask_support(p_role text, p_school uuid, p_category text, p_body text) returns bigint language sql security invoker set search_path = '' as $$ select private.ask_support(p_role, p_school, p_category, p_body) $$;
create function public.answer_ticket(p_id uuid, p_body text) returns void language sql security invoker set search_path = '' as $$ select private.answer_ticket(p_id, p_body) $$;
create function public.work_ticket(p_id uuid, p_state text default null, p_note text default null, p_owner text default null, p_category text default null, p_priority text default null) returns void language sql security invoker set search_path = '' as $$ select private.work_ticket(p_id, p_state, p_note, p_owner, p_category, p_priority) $$;
create function public.admin_tickets() returns table (id uuid, no bigint, place text, role text, who text, category text, priority text, body text, state text, owner text, created_at timestamptz, changed_at timestamptz, notes jsonb) language sql stable security invoker set search_path = '' as $$ select * from private.admin_tickets() $$;
create function public.save_announcement(p_id uuid, p_title text, p_body text, p_kind text, p_to text) returns void language sql security invoker set search_path = '' as $$ select private.save_announcement(p_id, p_title, p_body, p_kind, p_to) $$;
create function public.move_announcement(p_id uuid, p_state text) returns void language sql security invoker set search_path = '' as $$ select private.move_announcement(p_id, p_state) $$;
create function public.plan_maintenance(p_title text, p_day date, p_hours text, p_tell boolean) returns void language sql security invoker set search_path = '' as $$ select private.plan_maintenance(p_title, p_day, p_hours, p_tell) $$;
create function public.maintenance_done(p_id uuid) returns void language sql security invoker set search_path = '' as $$ select private.maintenance_done(p_id) $$;
create function public.my_rules() returns jsonb language sql stable security invoker set search_path = '' as $$ select private.my_rules() $$;
create function public.set_switch(p_list text, p_key text, p_on boolean, p_name text) returns void language sql security invoker set search_path = '' as $$ select private.set_switch(p_list, p_key, p_on, p_name) $$;
create function public.set_numbers(p_att int, p_avg int, p_idle int) returns void language sql security invoker set search_path = '' as $$ select private.set_numbers(p_att, p_avg, p_idle) $$;
create function public.note_use(p_role text, p_opens int, p_ms bigint) returns void language sql security invoker set search_path = '' as $$ select private.note_use(p_role, p_opens, p_ms) $$;
create function public.note_error(p_place text, p_what text) returns void language sql security invoker set search_path = '' as $$ select private.note_error(p_place, p_what) $$;
create function public.admin_health() returns jsonb language sql stable security invoker set search_path = '' as $$ select private.admin_health() $$;
create function public.error_fixed(p_id uuid) returns void language sql security invoker set search_path = '' as $$ select private.error_fixed(p_id) $$;
create function public.admin_schools() returns table (id uuid, district_id uuid, district text, name text, state text, kind text, area text, contact text, plan text, renews date, learners bigint, parents bigint, staff bigint, principals bigint, last_used date, tickets bigint, asks bigint) language sql stable security invoker set search_path = '' as $$ select * from private.admin_schools() $$;
create function public.admin_accounts(p_role text default '', p_school uuid default null, p_find text default '') returns table (user_id uuid, name text, role text, school_id uuid, place text, is_on boolean, last_on date, second boolean, example boolean) language sql stable security invoker set search_path = '' as $$ select * from private.admin_accounts(p_role, p_school, p_find) $$;
create function public.set_account(p_user uuid, p_on boolean) returns void language sql security invoker set search_path = '' as $$ select private.set_account(p_user, p_on) $$;
create function public.change_role(p_user uuid, p_school uuid, p_from text, p_to text) returns void language sql security invoker set search_path = '' as $$ select private.change_role(p_user, p_school, p_from, p_to) $$;
create function public.make_staff_code(p_job text) returns text language sql security invoker set search_path = '' as $$ select private.make_staff_code(p_job) $$;
create function public.admin_staff() returns table (user_id uuid, name text, job text) language sql stable security invoker set search_path = '' as $$ select * from private.admin_staff() $$;
create function public.set_admin_job(p_user uuid, p_job text) returns void language sql security invoker set search_path = '' as $$ select private.set_admin_job(p_user, p_job) $$;
create function public.data_checks() returns table (school_id uuid, school text, key text, n bigint, of_all bigint) language sql stable security invoker set search_path = '' as $$ select * from private.data_checks() $$;
create function public.ask_fix(p_school uuid, p_key text) returns void language sql security invoker set search_path = '' as $$ select private.ask_fix(p_school, p_key) $$;
create function public.fixed_ask(p_id uuid) returns void language sql security invoker set search_path = '' as $$ select private.fixed_ask(p_id) $$;
create function public.ask_record(p_school uuid, p_no text, p_why text) returns void language sql security invoker set search_path = '' as $$ select private.ask_record(p_school, p_no, p_why) $$;
create function public.decide_record(p_id uuid, p_ok boolean) returns void language sql security invoker set search_path = '' as $$ select private.decide_record(p_id, p_ok) $$;
create function public.use_record(p_id uuid) returns jsonb language sql security invoker set search_path = '' as $$ select private.use_record(p_id) $$;
create function public.admin_audit(p_n int default 200) returns table (at timestamptz, kind text, who text, mine boolean, what text) language sql stable security invoker set search_path = '' as $$ select * from private.admin_audit(p_n) $$;

do $$ declare t text; f record; begin
  foreach t in array array['public.help_tickets','public.ticket_notes','public.announcements','public.announcements_seen','public.maintenance','public.data_asks','public.record_checks',
    'private.admin_log','private.accounts_off','private.pretend_people','private.school_accounts','private.school_requests','private.platform_rules','private.use_days','private.used_on','private.app_errors'] loop
    execute format('alter table %s enable row level security', t);
    execute format('revoke all on %s from public, anon, authenticated', t);
  end loop;
  for f in select p.oid::regprocedure sig, p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname in ('public','private') and p.proname in (
      'pretend','my_scope','runs','need','school_scope','alog','register_school','set_school_state','save_school_account','add_request','decide_request','admin_requests','my_ticket','ask_support','answer_ticket','work_ticket','admin_tickets',
      'save_announcement','move_announcement','plan_maintenance','maintenance_done','the_rules','my_rules','set_switch','set_numbers','note_use','note_error','sees_error','admin_health','error_fixed','admin_schools','admin_accounts','set_account','change_role',
      'make_staff_code','admin_staff','set_admin_job','data_counts','data_checks','ask_fix','fixed_ask','ask_record','decide_record','use_record','admin_audit') loop
    execute format('revoke all on function %s from public, anon, authenticated', f.sig);
    -- These are used only inside other functions
    if f.proname not in ('pretend','need','school_scope','alog','the_rules','sees_error','data_counts') then execute format('grant execute on function %s to authenticated', f.sig); end if;
  end loop;
end $$;
grant execute on function private.school_scope(uuid) to authenticated; -- used in the rules below; it tells only which district a known school is in

grant select (id, no, role, category, body, state, created_by, created_at, changed_at) on public.help_tickets to authenticated;
grant select on public.ticket_notes, public.announcements, public.announcements_seen, public.maintenance, public.data_asks, public.record_checks to authenticated;
grant insert (announcement_id) on public.announcements_seen to authenticated;
create policy own_ticket on public.help_tickets for select to authenticated using (created_by = (select auth.uid()));
create policy own_ticket_notes on public.ticket_notes for select to authenticated using (private.my_ticket(ticket_id));
create policy read_announcement on public.announcements for select to authenticated using ((state = 'Published' and (scope is null or scope = (select private.my_scope()))) or private.runs(scope, '{}'));
create policy own_seen on public.announcements_seen for select to authenticated using (user_id = (select auth.uid()));
create policy add_seen on public.announcements_seen for insert to authenticated with check (user_id = (select auth.uid()));
create policy read_maintenance on public.maintenance for select to authenticated using (private.runs(scope, array['help','data','sec']));
create policy read_ask on public.data_asks for select to authenticated using (private.has_role(school_id, 'principal') or private.runs(private.school_scope(school_id), array['data']));
create policy read_check on public.record_checks for select to authenticated using (private.has_role(school_id, 'principal') or private.runs(private.school_scope(school_id), array['data']));

-- ---------- Visitors: something to see on every new page ----------
create function private.fill_trial_admin(s uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare d uuid := private.my_scope(); day0 date := (now() at time zone 'Africa/Johannesburg')::date; yr int := extract(year from now()); s2 uuid; s3 uuid; t1 uuid := gen_random_uuid(); t2 uuid := gen_random_uuid();
begin
  select id into s2 from public.schools where district_id = d and name = 'Acacia Primary'; select id into s3 from public.schools where district_id = d and name = 'Riverbend Secondary';
  insert into private.platform_rules(scope) values (d);
  insert into private.school_accounts(school_id, kind, area, contact, plan, renews, state) values (s, 'Public school', 'North circuit', 'Mrs Naidoo', 'Public agreement', make_date(yr + 1, 3, 31), 'Active'), (s2, 'Public school', 'South circuit', 'Mr Mahlangu', 'Public agreement', make_date(yr + 1, 3, 31), 'Active'), (s3, 'Public school', 'South circuit', 'Ms Reddy', 'Public agreement', make_date(yr + 1, 3, 31), 'Active');
  insert into private.school_requests(district_id, name, kind, person, learners, papers, asked_at) values (d, 'Silver Stream Primary', 'Independent school', 'Mrs P. Govender, principal', 310, 'Registration certificate, letter from the governing body', now() - interval '3 days'), (d, 'Kingfisher Learning Group', 'School group', 'Mr D. Botha, operations', 1240, 'Registration certificate', now() - interval '1 day');
  insert into private.pretend_people(scope, name, role, school_id, is_on, last_on, second) values (d, 'Mr J. Mahlangu', 'principal', s2, true, day0 - 1, true), (d, 'Ms T. Reddy', 'principal', s3, true, day0, true), (d, 'Mr S. Sithole', 'teacher', s2, true, day0 - 2, false), (d, 'Mr A. Daniels', 'teacher', s3, false, day0 - 41, true),
    (d, 'Mrs N. Cele', 'teacher', s, true, day0, true), (d, 'Mrs S. Ngcobo', 'parent', s3, true, null, false), (d, 'Mrs Sibiya', 'district', null, true, day0 - 1, true);
  insert into public.help_tickets(id, scope, school_id, who, role, category, priority, body, state, owner, created_at) values
    (gen_random_uuid(), d, s2, 'Mr S. Sithole', 'teacher', 'Sign-in', 'High', 'Three teachers cannot sign in after the holiday.', 'New', '', now() - interval '3 hours'),
    (t1, d, s3, 'Ms T. Reddy', 'principal', 'Reports', 'Normal', 'Can we add our school crest to the report card?', 'In progress', 'Ms D. Pather', now() - interval '1 day'),
    (t2, d, s3, 'Mrs N. Zulu', 'teacher', 'Marks', 'Normal', 'Marks for one class were typed into the wrong term.', 'Resolved', 'Ms D. Pather', now() - interval '6 days');
  insert into public.ticket_notes(ticket_id, from_support, body, at) values (t1, true, 'Please send us a clear picture of the crest.', now() - interval '20 hours'), (t2, true, 'The school moved the marks to Term 3 and checked them.', now() - interval '5 days');
  insert into public.announcements(scope, title, body, kind, to_role, state, created_at, shown_at) values (d, 'Umkhondo will be offline on Sunday night', 'Sunday 22:00 to 23:30. Please save your work before then.', 'Maintenance', 'all', 'Draft', now(), null),
    (d, 'Welcome to the new term', 'New: the career adviser answers questions from learners and parents.', 'Information', 'all', 'Ended', now() - interval '30 days', now() - interval '30 days');
  insert into public.maintenance(scope, title, day, hours) values (d, 'Database upgrade', day0 + 4, '22:00 to 23:30');
  insert into private.app_errors(scope, place, what, n, last_at, fixed) values (d, 'principal, reports', 'Example: the page took too long to answer', 7, now() - interval '2 hours', false), (d, 'teacher, photo', 'Example: a photo was too large', 5, now() - interval '3 days', false), (d, 'teacher, register', 'Example: the internet connection dropped while saving', 3, now() - interval '4 days', true);
  insert into private.use_days(scope, day, role, people) select d, day0 - g, '', (array[31, 34, 29, 36, 12, 9, 33])[g] from generate_series(1, 7) g;
  insert into private.use_days(scope, day, role, opens, ms) select d, day0 - 1, r, n, n * m from (values ('principal', 46, 1400), ('teacher', 120, 900), ('parent', 88, 700), ('learner', 140, 800), ('district', 22, 1300)) x(r, n, m);
  insert into public.data_asks(school_id, key, n, asked_at) select s, 'nodocs', c.n, now() - interval '1 day' from private.data_counts(array[s]) c where c.key = 'nodocs' and c.n > 0;
  insert into public.record_checks(school_id, admission_no, why, asked_at) values (s, '5', 'The report card shows an empty class. We want to see which part is missing.', now() - interval '5 hours');
  insert into private.admin_log(scope, who, kind, what, at) values (d, 'Ms K. Molefe', 'Account', 'Switched off Mr A. Daniels', now() - interval '1 day'), (d, 'Ms K. Molefe', 'Permission', 'Career adviser: page checked', now() - interval '28 hours'), (d, 'Ms D. Pather', 'Admin', 'Asked Riverbend Secondary for a picture of the crest', now() - interval '20 hours'),
    (d, 'Mr T. Louw', 'Data', 'Asked Thornveld Combined School to fix a data problem', now() - interval '1 day'), (d, 'Mrs Naidoo', 'Record', 'Opened a document at Thornveld Combined School (learner hidden)', now() - interval '30 hours'), (d, 'Mr Nkosi', 'System', 'Maintenance planned: Database upgrade', now() - interval '2 days');
end $$;
revoke all on function private.fill_trial_admin(uuid) from public, anon, authenticated;

create or replace function private.start_trial() returns void
language plpgsql security definer set search_path = '' as $$
declare had boolean := exists (select 1 from private.trials where user_id = auth.uid()); s uuid;
begin
  perform private.start_trial_base(); -- also decides whether this person may have a pretend school
  if had then return; end if;
  select m.school_id into s from public.memberships m where m.user_id = auth.uid() and m.role = 'principal';
  perform private.fill_trial(s); perform private.fill_trial_teacher(s); perform private.fill_trial_principal(s); perform private.fill_trial_district(s); perform private.fill_trial_family(s); perform private.fill_trial_admin(s);
end $$;
