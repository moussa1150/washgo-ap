alter table public.car_washes
  add column if not exists contact_phone text;

update public.car_washes
   set contact_phone = owner_phone
 where contact_phone is null
   and owner_phone is not null;

grant select (contact_phone)
  on public.car_washes to authenticated;
grant update (name, address, lat, lng, contact_phone)
  on public.car_washes to authenticated;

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
      'name', 'address', 'lat', 'lng', 'contact_phone',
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
