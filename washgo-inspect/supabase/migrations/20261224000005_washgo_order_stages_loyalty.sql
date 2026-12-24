alter table public.car_washes
  alter column loyalty_target set default 5;

do $$
begin
  if not exists (
    select 1
      from pg_constraint
     where conname = 'car_washes_loyalty_target_check'
       and conrelid = 'public.car_washes'::regclass
  ) then
    alter table public.car_washes
      add constraint car_washes_loyalty_target_check
      check (loyalty_target between 1 and 100);
  end if;
end;
$$;

alter table public.orders
  add column if not exists waiting_at timestamptz,
  add column if not exists started_at timestamptz,
  add column if not exists washing_at timestamptz,
  add column if not exists washing_started_at timestamptz,
  add column if not exists ready_at timestamptz,
  add column if not exists completed_at timestamptz,
  add column if not exists loyalty_reward_applied boolean not null default false,
  add column if not exists loyalty_wash_earned boolean not null default false;

alter table public.orders disable trigger washgo_guard_order_update;

update public.orders
   set waiting_at = created_at
 where waiting_at is null;

update public.orders
   set started_at = coalesce(washing_started_at, washing_at)
 where started_at is null
   and coalesce(washing_started_at, washing_at) is not null;

update public.orders
   set loyalty_wash_earned = true
 where loyalty_wash_earned is false
   and (
    status = 'completed'
    or (
      order_type = 'in_shop'
      and scheduled_time is null
      and status in ('waiting', 'confirmed', 'washing', 'ready')
    )
    or (
      scheduled_time is not null
      and status in ('washing', 'ready')
    )
  );

alter table public.orders enable trigger washgo_guard_order_update;

create or replace function public.washgo_record_order_stage_times()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' then
    new.waiting_at := old.waiting_at;
    new.started_at := old.started_at;
    new.washing_at := old.washing_at;
    new.washing_started_at := old.washing_started_at;
    new.ready_at := old.ready_at;
    new.completed_at := old.completed_at;
    new.loyalty_reward_applied := old.loyalty_reward_applied;
    new.loyalty_wash_earned := old.loyalty_wash_earned;
    if new.status in ('rejected', 'cancelled')
       and old.status <> 'completed' then
      new.loyalty_reward_applied := false;
    end if;
    if new.status = 'completed' and not old.loyalty_wash_earned then
      new.loyalty_wash_earned := true;
    end if;
  else
    new.waiting_at := coalesce(new.waiting_at, new.created_at, now());
    new.loyalty_wash_earned := new.status = 'completed';
  end if;

  if new.status in ('washing', 'ready', 'completed') then
    new.started_at := coalesce(new.started_at, now());
    new.washing_at := coalesce(new.washing_at, new.started_at);
    new.washing_started_at := coalesce(new.washing_started_at, new.started_at);
  end if;
  if new.status in ('ready', 'completed') then
    new.ready_at := coalesce(new.ready_at, now());
  end if;
  if new.status = 'completed' then
    new.completed_at := coalesce(new.completed_at, now());
  end if;

  return new;
end;
$$;

create or replace function public.washgo_prepare_order_loyalty_reward()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  points integer;
  required_washes integer;
begin
  new.loyalty_reward_applied := false;
  if new.customer_id is null or coalesce(new.total_price, 0) <= 0 then
    return new;
  end if;

  select coalesce(w.loyalty_target, 5)
    into required_washes
    from public.car_washes w
   where w.id = new.car_wash_id;

  select coalesce(u.loyalty_points, 0)
    into points
    from public.users u
   where u.id = new.customer_id
   for update;

  if points >= required_washes then
    perform set_config('washgo.internal_loyalty_update', 'on', true);
    update public.users
       set loyalty_points = coalesce(loyalty_points, 0) - required_washes
     where id = new.customer_id;
    perform set_config('washgo.internal_loyalty_update', 'off', true);

    new.total_price := 0;
    new.loyalty_reward_applied := true;
  end if;
  return new;
end;
$$;

create or replace function public.washgo_update_order_loyalty_points()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  customer_id uuid;
  wash_id uuid;
  old_status text;
  new_status text;
  required_washes integer;
  refund_reward boolean := false;
  award_wash boolean := false;
begin
  if tg_op = 'DELETE' then
    customer_id := old.customer_id;
    wash_id := old.car_wash_id;
    old_status := old.status;
    refund_reward := old.loyalty_reward_applied and old_status <> 'completed';
  else
    customer_id := new.customer_id;
    wash_id := new.car_wash_id;
    new_status := new.status;
    if tg_op = 'INSERT' then
      award_wash := new.loyalty_wash_earned;
    else
      old_status := old.status;
      award_wash := not old.loyalty_wash_earned
        and new.loyalty_wash_earned;
      refund_reward := old.loyalty_reward_applied
        and old_status is distinct from new_status
        and new_status in ('rejected', 'cancelled')
        and old_status <> 'completed';
    end if;
  end if;

  if customer_id is null then
    if tg_op = 'DELETE' then
      return old;
    end if;
    return new;
  end if;

  if refund_reward then
    select coalesce(w.loyalty_target, 5)
      into required_washes
      from public.car_washes w
     where w.id = wash_id;
    perform set_config('washgo.internal_loyalty_update', 'on', true);
    update public.users
       set loyalty_points = coalesce(loyalty_points, 0) + required_washes
     where id = customer_id;
    perform set_config('washgo.internal_loyalty_update', 'off', true);
  end if;

  if award_wash then
    perform set_config('washgo.internal_loyalty_update', 'on', true);
    update public.users
       set loyalty_points = coalesce(loyalty_points, 0) + 1
     where id = customer_id;
    perform set_config('washgo.internal_loyalty_update', 'off', true);
  end if;

  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end;
$$;

create or replace function public.washgo_guard_user_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  identity_role text;
begin
  if auth.role() = 'service_role' or public.washgo_is_admin() then
    return new;
  end if;

  if current_setting('washgo.internal_loyalty_update', true) = 'on' then
    if (to_jsonb(new) - array['loyalty_points'])
       is distinct from (to_jsonb(old) - array['loyalty_points']) then
      raise exception 'Internal loyalty updates may only change loyalty points';
    end if;
    return new;
  end if;

  identity_role := public.washgo_current_identity_role();
  if identity_role = 'customer' then
    if (to_jsonb(new) - array['full_name', 'preferred_language', 'has_app'])
       is distinct from
       (to_jsonb(old) - array['full_name', 'preferred_language', 'has_app']) then
      raise exception 'Customers may only update their profile fields';
    end if;
  elsif identity_role in ('owner', 'staff') then
    if (to_jsonb(new) - array['full_name', 'phone', 'preferred_language'])
       is distinct from (to_jsonb(old) - array['full_name', 'phone', 'preferred_language']) then
      raise exception 'Wash staff may only update customer name, phone, and language';
    end if;
  else
    raise exception 'A WashGo identity is required';
  end if;
  return new;
end;
$$;

create or replace function public.washgo_guard_order_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  identity_role text;
  allowed_columns text[];
begin
  if auth.role() = 'service_role' or public.washgo_is_admin() then
    return new;
  end if;

  identity_role := public.washgo_current_identity_role();
  if identity_role = 'customer' then
    allowed_columns := array['is_rated'];
    if old.is_rated or not new.is_rated then
      raise exception 'An order may only be rated once';
    end if;
  elsif identity_role in ('owner', 'staff') then
    allowed_columns := array[
      'status', 'payment_method', 'completed_at', 'reject_reason',
      'photo_before_url', 'photo_after_url', 'is_rated', 'waiting_at',
      'started_at', 'washing_at', 'washing_started_at', 'ready_at',
      'loyalty_reward_applied', 'loyalty_wash_earned', 'is_paid'
    ];
  else
    raise exception 'A WashGo identity is required';
  end if;

  if (to_jsonb(new) - allowed_columns) is distinct from (to_jsonb(old) - allowed_columns) then
    raise exception 'This role may not change protected order fields';
  end if;
  return new;
end;
$$;

create or replace function public.washgo_guard_wash_update()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  identity_role text;
  allowed_columns text[];
begin
  if auth.role() = 'service_role' or public.washgo_is_admin() then
    return new;
  end if;

  identity_role := public.washgo_current_identity_role();
  if identity_role = 'customer' then
    allowed_columns := array['rating', 'rating_count'];
  elsif identity_role = 'owner' then
    allowed_columns := array[
      'is_open', 'working_hours', 'staff_perms', 'services_json',
      'loyalty_offer', 'loyalty_target',
      'auto_accept_orders', 'is_busy', 'logo_url'
    ];
  else
    raise exception 'This role may not update car wash settings';
  end if;

  if (to_jsonb(new) - allowed_columns) is distinct from (to_jsonb(old) - allowed_columns) then
    raise exception 'This role may not change protected car wash fields';
  end if;
  return new;
end;
$$;

drop trigger if exists washgo_record_order_stage_times on public.orders;
create trigger washgo_record_order_stage_times
before insert or update on public.orders
for each row execute function public.washgo_record_order_stage_times();

drop trigger if exists washgo_prepare_order_loyalty_reward on public.orders;
create trigger washgo_prepare_order_loyalty_reward
before insert on public.orders
for each row execute function public.washgo_prepare_order_loyalty_reward();

drop trigger if exists washgo_update_order_loyalty_points on public.orders;
create trigger washgo_update_order_loyalty_points
after insert or update or delete on public.orders
for each row execute function public.washgo_update_order_loyalty_points();

drop policy if exists "Authenticated wash staff can insert customer rows"
  on public.users;
drop policy if exists "Authenticated wash staff can read customer rows"
  on public.users;
drop policy if exists "Authenticated wash staff can update customer rows"
  on public.users;

revoke update on public.users from authenticated;
revoke update (
  id, phone, full_name, preferred_language, has_app, loyalty_points,
  registered_by_wash_id
) on public.users from authenticated;
grant update (phone, full_name, preferred_language, has_app)
  on public.users to authenticated;

grant select (loyalty_target)
  on public.car_washes to authenticated;
grant update (loyalty_target)
  on public.car_washes to authenticated;
