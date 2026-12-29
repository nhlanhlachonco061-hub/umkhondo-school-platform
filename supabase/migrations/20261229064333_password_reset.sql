-- Reset codes for people who forgot their password. A principal or Umkhondo admin makes one and hands it over.
create table private.reset_codes (
  fingerprint text primary key, -- as with invitation codes, the code itself is not kept
  user_id uuid not null references public.profiles(id) on delete cascade,
  created_by uuid not null,
  expires_at timestamptz not null default now() + interval '1 day',
  used_at timestamptz
);
create index on private.reset_codes(user_id);
alter table private.reset_codes enable row level security;
revoke all on private.reset_codes from public, anon, authenticated;

-- Whoever holds a reset code can get into the account, so a principal may make one only for a person
-- whose every link is inside that principal's own schools. Principals, officials and people with links
-- elsewhere are for Umkhondo admin. An admin's own account is never reset here.
create function private.may_reset(p_by uuid, p_user uuid) returns boolean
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
    and not exists (select 1 from public.platform_admins where user_id = p_user)
    and (exists (select 1 from public.platform_admins where user_id = p_by and district_id is null)
      or (exists (select 1 from links)
        and not exists (select 1 from links where school_id not in (select school_id from mine))
        and not exists (select 1 from public.memberships where user_id = p_user and role = 'principal')
        and not exists (select 1 from public.district_officials where user_id = p_user)))
$$;

create function private.make_reset_code(p_user uuid) returns text
language plpgsql security definer set search_path = '' as $$
declare v_code text;
begin
  if exists (select 1 from private.trials where user_id in (auth.uid(), p_user)) then raise exception 'Not in a pretend school' using errcode = 'P0001', hint = 'pretend'; end if;
  if not private.strong() or private.may_reset(auth.uid(), p_user) is not true then
    raise exception 'Not allowed' using errcode = 'insufficient_privilege', hint = 'reset_elsewhere'; end if;
  delete from private.reset_codes where user_id = p_user and used_at is null; -- only the newest code works
  v_code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12));
  insert into private.reset_codes(fingerprint, user_id, created_by) values (private.fingerprint(v_code), p_user, auth.uid());
  insert into public.audit_log(actor, action, table_name, new_row) values (auth.uid(), 'insert', 'password_reset', jsonb_build_object('user_id', p_user));
  return substr(v_code, 1, 4) || '-' || substr(v_code, 5, 4) || '-' || substr(v_code, 9, 4);
end $$;

-- For the server only. Marks the code as used and says whose it is. The right to reset is checked again,
-- because the person may have joined another school since the code was made.
create function private.claim_reset(p_code text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare v uuid;
begin
  update private.reset_codes set used_at = now()
    where fingerprint = private.fingerprint(p_code) and used_at is null and expires_at > now() and private.may_reset(created_by, user_id)
    returning user_id into v;
  if v is not null then
    insert into public.audit_log(actor, action, table_name, new_row) values (v, 'update', 'password_reset', jsonb_build_object('user_id', v)); end if;
  return v;
end $$;
-- Gives the code back when the new password was refused, so the person can try a better one.
create function private.release_reset(p_code text) returns void
language sql security definer set search_path = '' as $$
  update private.reset_codes set used_at = null where fingerprint = private.fingerprint(p_code) and used_at > now() - interval '1 minute'
$$;

-- Principals and district officials, for Umkhondo admin. Visitors' pretend people are left out.
create function private.admin_people() returns table (user_id uuid, name text, what text)
language sql stable security definer set search_path = '' as $$
  select x.user_id, p.full_name, x.what from (
    select m.user_id, 'Principal, ' || s.name what from public.memberships m join public.schools s on s.id = m.school_id where m.role = 'principal' and m.active and private.is_admin_for(s.district_id)
    union all select o.user_id, 'District official, ' || d.name from public.district_officials o join public.districts d on d.id = o.district_id where o.active and private.is_admin_for(d.id)) x
  join public.profiles p on p.id = x.user_id
  where not exists (select 1 from private.trials t where t.user_id = x.user_id and t.user_id <> (select auth.uid()))
  order by p.full_name, x.what
$$;

create function public.make_reset_code(p_user uuid) returns text language sql security invoker set search_path = '' as $$ select private.make_reset_code(p_user) $$;
create function public.claim_reset(p_code text) returns uuid language sql security invoker set search_path = '' as $$ select private.claim_reset(p_code) $$;
create function public.release_reset(p_code text) returns void language sql security invoker set search_path = '' as $$ select private.release_reset(p_code) $$;
create function public.admin_people() returns table (user_id uuid, name text, what text) language sql stable security invoker set search_path = '' as $$ select * from private.admin_people() $$;

revoke all on function private.may_reset(uuid, uuid), private.make_reset_code(uuid), private.claim_reset(text), private.release_reset(text), private.admin_people(),
  public.make_reset_code(uuid), public.claim_reset(text), public.release_reset(text), public.admin_people() from public, anon, authenticated;
grant execute on function private.make_reset_code(uuid), public.make_reset_code(uuid), private.admin_people(), public.admin_people() to authenticated;
grant execute on function private.claim_reset(text), public.claim_reset(text), private.release_reset(text), public.release_reset(text) to service_role;
