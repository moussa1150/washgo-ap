alter table public.users
  add column if not exists registered_by_wash_id uuid
    references public.car_washes(id) on delete set null;

alter table public.vehicles
  add column if not exists registered_by_wash_id uuid
    references public.car_washes(id) on delete set null;

create index if not exists users_registered_by_wash_idx
  on public.users (registered_by_wash_id);
create index if not exists vehicles_registered_by_wash_idx
  on public.vehicles (registered_by_wash_id);

create or replace function public.washgo_current_identity_role()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select i.role
    from public.washgo_auth_identities i
   where i.auth_user_id = auth.uid()
   limit 1;
$$;

create or replace function public.washgo_current_phone()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select i.phone
    from public.washgo_auth_identities i
   where i.auth_user_id = auth.uid()
   limit 1;
$$;

create or replace function public.washgo_current_customer_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select i.customer_id
    from public.washgo_auth_identities i
   where i.auth_user_id = auth.uid()
     and i.role = 'customer'
   limit 1;
$$;

create or replace function public.washgo_is_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.washgo_admins a where a.user_id = auth.uid()
  );
$$;

create or replace function public.washgo_can_access_wash(
  p_wash_id uuid,
  p_permission text default null
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.washgo_is_admin()
      or exists (
        select 1
          from public.washgo_auth_identities i
         where i.auth_user_id = auth.uid()
           and i.car_wash_id = p_wash_id
           and (
             i.role = 'owner'
             or (
               i.role = 'staff'
               and p_permission is distinct from 'manage'
               and (p_permission is null or i.permissions ->> p_permission = 'true')
             )
           )
      );
$$;

create or replace function public.washgo_can_access_customer(p_customer_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.washgo_is_admin()
      or exists (
        select 1
          from public.washgo_auth_identities i
         where i.auth_user_id = auth.uid()
           and i.role = 'customer'
           and i.customer_id = p_customer_id
      )
      or exists (
        select 1
          from public.orders o
          join public.washgo_auth_identities i
            on i.auth_user_id = auth.uid()
           and i.car_wash_id = o.car_wash_id
         where o.customer_id = p_customer_id
           and (
             i.role = 'owner'
             or (i.role = 'staff' and i.permissions ->> 'ord' = 'true')
           )
      )
      or exists (
        select 1
          from public.users u
          join public.washgo_auth_identities i
            on i.auth_user_id = auth.uid()
           and i.car_wash_id = u.registered_by_wash_id
         where u.id = p_customer_id
           and (
             i.role = 'owner'
             or (i.role = 'staff' and i.permissions ->> 'reg' = 'true')
           )
      );
$$;

create or replace function public.washgo_can_access_vehicle(p_vehicle_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
      from public.vehicles v
     where v.id = p_vehicle_id
       and (
         v.owner_id = public.washgo_current_customer_id()
         or public.washgo_can_access_customer(v.owner_id)
         or public.washgo_can_access_wash(v.registered_by_wash_id, 'reg')
       )
  )
  or exists (
    select 1
      from public.orders o
     where o.vehicle_id = p_vehicle_id
       and public.washgo_can_access_wash(o.car_wash_id, 'ord')
  );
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

  identity_role := public.washgo_current_identity_role();
  if identity_role = 'customer' then
    if (to_jsonb(new) - array['full_name', 'preferred_language', 'has_app'])
       is distinct from
       (to_jsonb(old) - array['full_name', 'preferred_language', 'has_app']) then
      raise exception 'Customers may only update their profile fields';
    end if;
  elsif identity_role in ('owner', 'staff') then
    if (to_jsonb(new) - array['full_name', 'preferred_language', 'has_app', 'loyalty_points'])
       is distinct from
       (to_jsonb(old) - array['full_name', 'preferred_language', 'has_app', 'loyalty_points']) then
      raise exception 'Wash staff may not change protected customer fields';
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
      'washing_at', 'washing_started_at', 'ready_at', 'is_paid'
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
      'loyalty_offer', 'auto_accept_orders', 'is_busy', 'logo_url'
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

drop trigger if exists washgo_guard_user_update on public.users;
create trigger washgo_guard_user_update
before update on public.users
for each row execute function public.washgo_guard_user_update();

drop trigger if exists washgo_guard_order_update on public.orders;
create trigger washgo_guard_order_update
before update on public.orders
for each row execute function public.washgo_guard_order_update();

drop trigger if exists washgo_guard_wash_update on public.car_washes;
create trigger washgo_guard_wash_update
before update on public.car_washes
for each row execute function public.washgo_guard_wash_update();

alter table public.users enable row level security;
alter table public.car_washes enable row level security;
alter table public.vehicles enable row level security;
alter table public.orders enable row level security;
alter table public.services enable row level security;
alter table public.wash_offers enable row level security;
alter table public.complaints enable row level security;
alter table public.shop_expenses enable row level security;
alter table public.wash_complaints enable row level security;
alter table public.washgo_admins enable row level security;

revoke all on public.users, public.car_washes, public.vehicles, public.orders,
  public.services, public.wash_offers, public.complaints, public.shop_expenses,
  public.wash_complaints, public.washgo_admins
  from public, anon, authenticated;

grant select (id, phone, full_name, preferred_language, has_app, loyalty_points, created_at)
  on public.users to authenticated;
grant insert (id, phone, full_name, preferred_language, has_app, registered_by_wash_id)
  on public.users to authenticated;
grant update (id, phone, full_name, preferred_language, has_app, loyalty_points, registered_by_wash_id)
  on public.users to authenticated;

grant select (
  id, name, address, rating, rating_count, lat, lng, is_open, working_hours,
  logo_url, loyalty_offer, services_json, auto_accept_orders, is_busy, staff_perms,
  is_approved, subscription_status, subscription_end_date, created_at
) on public.car_washes to authenticated;
grant update (
  is_open, working_hours, staff_perms, services_json, loyalty_offer,
  auto_accept_orders, is_busy, logo_url, rating, rating_count
) on public.car_washes to authenticated;

grant select on public.vehicles to authenticated;
grant insert (id, owner_id, plate_number, car_model, car_color, car_size, permanent_notes, registered_by_wash_id)
  on public.vehicles to authenticated;
grant update (id, owner_id, plate_number, car_model, car_color, car_size, permanent_notes, registered_by_wash_id)
  on public.vehicles to authenticated;

grant select, insert, update, delete on public.orders to authenticated;
grant select, insert, update, delete on public.services to authenticated;
grant select, insert, update, delete on public.wash_offers to authenticated;
grant select, insert on public.complaints to authenticated;
grant select, insert, update, delete on public.shop_expenses to authenticated;
grant select on public.wash_complaints to authenticated;

drop policy if exists users_select_washgo on public.users;
drop policy if exists users_insert_washgo on public.users;
drop policy if exists users_update_washgo on public.users;
create policy users_select_washgo on public.users
  for select to authenticated using (public.washgo_can_access_customer(id));
create policy users_insert_washgo on public.users
  for insert to authenticated with check (
    (public.washgo_current_identity_role() = 'customer' and phone = public.washgo_current_phone())
    or public.washgo_can_access_wash(registered_by_wash_id, 'reg')
  );
create policy users_update_washgo on public.users
  for update to authenticated
  using (public.washgo_can_access_customer(id))
  with check (
    public.washgo_can_access_customer(id)
    or public.washgo_can_access_wash(registered_by_wash_id, 'reg')
  );

drop policy if exists car_washes_select_washgo on public.car_washes;
drop policy if exists car_washes_update_washgo on public.car_washes;
create policy car_washes_select_washgo on public.car_washes
  for select to authenticated using (
    (public.washgo_current_identity_role() = 'customer'
      and is_approved is true and subscription_status = 'active')
    or public.washgo_can_access_wash(id)
  );
create policy car_washes_update_washgo on public.car_washes
  for update to authenticated
  using (
    public.washgo_can_access_wash(id, 'manage')
    or (
      public.washgo_current_identity_role() = 'customer'
      and exists (
        select 1 from public.orders o
         where o.car_wash_id = car_washes.id
           and o.customer_id = public.washgo_current_customer_id()
           and o.status = 'completed'
           and o.is_rated is false
      )
    )
  )
  with check (
    public.washgo_can_access_wash(id, 'manage')
    or (
      public.washgo_current_identity_role() = 'customer'
      and exists (
        select 1 from public.orders o
         where o.car_wash_id = car_washes.id
           and o.customer_id = public.washgo_current_customer_id()
           and o.status = 'completed'
           and o.is_rated is false
      )
    )
  );

drop policy if exists vehicles_select_washgo on public.vehicles;
drop policy if exists vehicles_insert_washgo on public.vehicles;
drop policy if exists vehicles_update_washgo on public.vehicles;
create policy vehicles_select_washgo on public.vehicles
  for select to authenticated using (
    owner_id = public.washgo_current_customer_id()
    or public.washgo_can_access_vehicle(id)
  );
create policy vehicles_insert_washgo on public.vehicles
  for insert to authenticated with check (
    owner_id = public.washgo_current_customer_id()
    or public.washgo_can_access_wash(registered_by_wash_id, 'reg')
  );
create policy vehicles_update_washgo on public.vehicles
  for update to authenticated
  using (public.washgo_can_access_vehicle(id))
  with check (
    owner_id = public.washgo_current_customer_id()
    or public.washgo_can_access_wash(registered_by_wash_id, 'reg')
    or public.washgo_can_access_vehicle(id)
  );

drop policy if exists orders_select_washgo on public.orders;
drop policy if exists orders_insert_washgo on public.orders;
drop policy if exists orders_update_washgo on public.orders;
drop policy if exists orders_delete_washgo on public.orders;
create policy orders_select_washgo on public.orders
  for select to authenticated using (
    customer_id = public.washgo_current_customer_id()
    or public.washgo_can_access_wash(car_wash_id, 'ord')
  );
create policy orders_insert_washgo on public.orders
  for insert to authenticated with check (
    (customer_id = public.washgo_current_customer_id()
      and exists (
        select 1 from public.car_washes w
         where w.id = car_wash_id
           and w.is_approved is true
           and w.subscription_status = 'active'
      ))
    or public.washgo_can_access_wash(car_wash_id, 'reg')
  );
create policy orders_update_washgo on public.orders
  for update to authenticated
  using (
    customer_id = public.washgo_current_customer_id()
    or public.washgo_can_access_wash(car_wash_id, 'ord')
  )
  with check (
    customer_id = public.washgo_current_customer_id()
    or public.washgo_can_access_wash(car_wash_id, 'ord')
  );
create policy orders_delete_washgo on public.orders
  for delete to authenticated using (public.washgo_can_access_wash(car_wash_id, 'ord'));

drop policy if exists services_select_washgo on public.services;
drop policy if exists services_insert_washgo on public.services;
drop policy if exists services_update_washgo on public.services;
drop policy if exists services_delete_washgo on public.services;
create policy services_select_washgo on public.services
  for select to authenticated using (
    public.washgo_can_access_wash(car_wash_id)
    or exists (
      select 1 from public.car_washes w
       where w.id = car_wash_id and w.is_approved is true
         and w.subscription_status = 'active'
    )
  );
create policy services_insert_washgo on public.services
  for insert to authenticated with check (public.washgo_can_access_wash(car_wash_id, 'manage'));
create policy services_update_washgo on public.services
  for update to authenticated using (public.washgo_can_access_wash(car_wash_id, 'manage'))
  with check (public.washgo_can_access_wash(car_wash_id, 'manage'));
create policy services_delete_washgo on public.services
  for delete to authenticated using (public.washgo_can_access_wash(car_wash_id, 'manage'));

drop policy if exists wash_offers_select_washgo on public.wash_offers;
drop policy if exists wash_offers_insert_washgo on public.wash_offers;
drop policy if exists wash_offers_update_washgo on public.wash_offers;
drop policy if exists wash_offers_delete_washgo on public.wash_offers;
create policy wash_offers_select_washgo on public.wash_offers
  for select to authenticated using (
    public.washgo_can_access_wash(car_wash_id, 'offers')
    or exists (
      select 1 from public.car_washes w
       where w.id = car_wash_id and w.is_approved is true
         and w.subscription_status = 'active'
    )
  );
create policy wash_offers_insert_washgo on public.wash_offers
  for insert to authenticated with check (public.washgo_can_access_wash(car_wash_id, 'offers'));
create policy wash_offers_update_washgo on public.wash_offers
  for update to authenticated using (public.washgo_can_access_wash(car_wash_id, 'offers'))
  with check (public.washgo_can_access_wash(car_wash_id, 'offers'));
create policy wash_offers_delete_washgo on public.wash_offers
  for delete to authenticated using (public.washgo_can_access_wash(car_wash_id, 'offers'));

drop policy if exists complaints_select_washgo on public.complaints;
drop policy if exists complaints_insert_washgo on public.complaints;
create policy complaints_select_washgo on public.complaints
  for select to authenticated using (
    customer_id = public.washgo_current_customer_id()
    or public.washgo_can_access_wash(car_wash_id, 'complaints')
  );
create policy complaints_insert_washgo on public.complaints
  for insert to authenticated with check (
    customer_id = public.washgo_current_customer_id()
    and exists (
      select 1 from public.orders o
       where o.id = order_id
         and o.customer_id = complaints.customer_id
         and o.car_wash_id = complaints.car_wash_id
         and complaints.customer_id = public.washgo_current_customer_id()
    )
  );

drop policy if exists shop_expenses_washgo on public.shop_expenses;
drop policy if exists "Allow all expenses" on public.shop_expenses;
create policy shop_expenses_washgo on public.shop_expenses
  for all to authenticated
  using (public.washgo_can_access_wash(car_wash_id, 'rep'))
  with check (public.washgo_can_access_wash(car_wash_id, 'rep'));

drop policy if exists wash_complaints_select_washgo on public.wash_complaints;
create policy wash_complaints_select_washgo on public.wash_complaints
  for select to authenticated using (public.washgo_can_access_wash(car_wash_id, 'complaints'));

revoke all on function public.washgo_current_identity_role() from public, anon;
revoke all on function public.washgo_current_phone() from public, anon;
revoke all on function public.washgo_current_customer_id() from public, anon;
revoke all on function public.washgo_is_admin() from public, anon;
revoke all on function public.washgo_can_access_wash(uuid, text) from public, anon;
revoke all on function public.washgo_can_access_customer(uuid) from public, anon;
revoke all on function public.washgo_can_access_vehicle(uuid) from public, anon;
grant execute on function public.washgo_current_identity_role() to authenticated;
grant execute on function public.washgo_current_phone() to authenticated;
grant execute on function public.washgo_current_customer_id() to authenticated;
grant execute on function public.washgo_is_admin() to authenticated;
grant execute on function public.washgo_can_access_wash(uuid, text) to authenticated;
grant execute on function public.washgo_can_access_customer(uuid) to authenticated;
grant execute on function public.washgo_can_access_vehicle(uuid) to authenticated;