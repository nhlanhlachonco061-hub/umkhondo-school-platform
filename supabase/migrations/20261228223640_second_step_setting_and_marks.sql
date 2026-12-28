-- 1. The second sign-in step for staff becomes a setting. It is ON unless someone with full database access turns it off.
--    Only a test system with invented people may turn it off.
create table private.settings (
  only_row boolean primary key default true check (only_row),
  second_step boolean not null default true
);
insert into private.settings default values;
alter table private.settings enable row level security;
revoke all on private.settings from public, anon, authenticated;

create or replace function private.has_role(p_school uuid, p_role text) returns boolean
language sql stable security definer set search_path = '' as $$
  select (coalesce(auth.jwt()->>'aal', '') = 'aal2' or not coalesce((select second_step from private.settings), true)) and exists (
    select 1 from public.memberships m join public.schools s on s.id = m.school_id
    where m.school_id = p_school and m.user_id = (select auth.uid())
      and m.role = p_role and m.active and s.active)
$$;

-- The app asks this so it knows whether to ask staff for a code. The rule itself is in has_role.
create function private.second_step_on() returns boolean
language sql stable security definer set search_path = '' as $$
  select coalesce((select second_step from private.settings), true)
$$;
create function public.second_step_on() returns boolean
language sql stable security invoker set search_path = '' as $$ select private.second_step_on() $$;
revoke all on function private.second_step_on(), public.second_step_on() from public, anon;
grant execute on function private.second_step_on(), public.second_step_on() to authenticated;

-- 2. A mark typed for the wrong learner can be cleared. The audit log keeps the old mark.
alter table public.marks alter column mark drop not null;
