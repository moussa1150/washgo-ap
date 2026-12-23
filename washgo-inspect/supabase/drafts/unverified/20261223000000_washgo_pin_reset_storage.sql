-- DRAFT ONLY: do not apply before validating the existing database schema.
-- This proposal assumes public.users, public.car_washes, and legacy PIN/phone
-- columns that are not defined by any schema file in this repository.
create table if not exists public.washgo_pin_resets (
  id uuid primary key default gen_random_uuid(),
  phone text not null,
  role text not null check (role in ('customer', 'owner')),
  otp_hash text not null,
  expires_at timestamptz not null,
  attempts integer not null default 0 check (attempts between 0 and 5),
  request_count integer not null default 1 check (request_count between 1 and 3),
  created_at timestamptz not null default now(),
  unique (phone, role)
);

create index if not exists washgo_pin_resets_created_at_idx
  on public.washgo_pin_resets (created_at);

alter table public.washgo_pin_resets enable row level security;

create table if not exists public.washgo_pin_login_attempts (
  phone text not null,
  role text not null check (role in ('customer', 'owner')),
  attempts integer not null default 0,
  window_started_at timestamptz not null default now(),
  locked_until timestamptz,
  primary key (phone, role)
);

alter table public.washgo_pin_login_attempts enable row level security;

alter table public.users
  add column if not exists password_pin_hash text;

alter table public.car_washes
  add column if not exists owner_pin_hash text,
  add column if not exists staff_pin_hash text;

alter table public.users
  alter column password_pin drop not null;

alter table public.car_washes
  alter column owner_pin drop not null,
  alter column staff_pin drop not null;

create or replace function public.is_washgo_pin_login_allowed(
  p_phone text,
  p_role text
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  attempt_row public.washgo_pin_login_attempts%rowtype;
begin
  select * into attempt_row
    from public.washgo_pin_login_attempts
   where phone = p_phone and role = p_role;

  if not found or attempt_row.window_started_at <= now() - interval '15 minutes' then
    return true;
  end if;
  return attempt_row.attempts < 5
     and (attempt_row.locked_until is null or attempt_row.locked_until <= now());
end;
$$;

create or replace function public.record_washgo_pin_login_failure(
  p_phone text,
  p_role text
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.washgo_pin_login_attempts (
    phone, role, attempts, window_started_at, locked_until
  )
  values (p_phone, p_role, 1, now(), null)
  on conflict (phone, role) do update
  set attempts = case
        when washgo_pin_login_attempts.window_started_at <= now() - interval '15 minutes' then 1
        else washgo_pin_login_attempts.attempts + 1
      end,
      window_started_at = case
        when washgo_pin_login_attempts.window_started_at <= now() - interval '15 minutes' then now()
        else washgo_pin_login_attempts.window_started_at
      end,
      locked_until = case
        when washgo_pin_login_attempts.window_started_at <= now() - interval '15 minutes' then null
        when washgo_pin_login_attempts.attempts + 1 >= 5 then now() + interval '15 minutes'
        else washgo_pin_login_attempts.locked_until
      end;
end;
$$;

create or replace function public.clear_washgo_pin_login_failures(
  p_phone text,
  p_role text
)
returns void
language sql
security definer
set search_path = public
as $$
  delete from public.washgo_pin_login_attempts
   where phone = p_phone and role = p_role;
$$;

create or replace function public.reserve_washgo_pin_reset(
  p_phone text,
  p_role text,
  p_otp_hash text,
  p_expires_at timestamptz
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  was_reserved boolean;
begin
  insert into public.washgo_pin_resets (
    phone, role, otp_hash, expires_at, attempts, request_count, created_at
  )
  values (p_phone, p_role, p_otp_hash, p_expires_at, 0, 1, now())
  on conflict (phone, role) do update
  set otp_hash = excluded.otp_hash,
      expires_at = excluded.expires_at,
      attempts = 0,
      request_count = case
        when washgo_pin_resets.created_at < now() - interval '15 minutes' then 1
        else washgo_pin_resets.request_count + 1
      end,
      created_at = now()
  where washgo_pin_resets.created_at < now() - interval '15 minutes'
     or washgo_pin_resets.request_count < 3
  returning true into was_reserved;

  return coalesce(was_reserved, false);
end;
$$;

create or replace function public.complete_washgo_pin_reset(
  p_phone text,
  p_role text,
  p_otp_hash text,
  p_new_pin_hash text
)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  reset_row public.washgo_pin_resets%rowtype;
  target_id uuid;
begin
  select *
    into reset_row
    from public.washgo_pin_resets
   where phone = p_phone and role = p_role
   for update;

  if not found then
    return false;
  end if;

  if reset_row.attempts >= 5
     or reset_row.expires_at <= now()
     or reset_row.otp_hash <> p_otp_hash then
    update public.washgo_pin_resets
       set attempts = least(attempts + 1, 5)
     where id = reset_row.id;
    return false;
  end if;

  if p_role = 'customer' then
    select id into target_id
      from public.users
     where phone = p_phone
     limit 1
     for update;
    if target_id is null then return false; end if;
    update public.users
       set password_pin_hash = p_new_pin_hash,
           password_pin = null
     where id = target_id;
  elsif p_role = 'owner' then
    select id into target_id
      from public.car_washes
     where owner_phone = p_phone
     limit 1
     for update;
    if target_id is null then return false; end if;
    update public.car_washes
       set owner_pin_hash = p_new_pin_hash,
           owner_pin = null
     where id = target_id;
  else
    return false;
  end if;

  delete from public.washgo_pin_resets where id = reset_row.id;
  return true;
end;
$$;

revoke all on function public.reserve_washgo_pin_reset(text, text, text, timestamptz)
  from public, anon, authenticated;
revoke all on function public.complete_washgo_pin_reset(text, text, text, text)
  from public, anon, authenticated;
revoke all on function public.is_washgo_pin_login_allowed(text, text)
  from public, anon, authenticated;
revoke all on function public.record_washgo_pin_login_failure(text, text)
  from public, anon, authenticated;
revoke all on function public.clear_washgo_pin_login_failures(text, text)
  from public, anon, authenticated;
grant execute on function public.reserve_washgo_pin_reset(text, text, text, timestamptz)
  to service_role;
grant execute on function public.complete_washgo_pin_reset(text, text, text, text)
  to service_role;
grant execute on function public.is_washgo_pin_login_allowed(text, text)
  to service_role;
grant execute on function public.record_washgo_pin_login_failure(text, text)
  to service_role;
grant execute on function public.clear_washgo_pin_login_failures(text, text)
  to service_role;
