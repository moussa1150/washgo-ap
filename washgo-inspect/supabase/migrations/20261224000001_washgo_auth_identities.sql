create table if not exists public.washgo_auth_identities (
  auth_user_id uuid primary key references auth.users(id) on delete cascade,
  identity_key text not null unique,
  role text not null check (role in ('customer', 'owner', 'staff')),
  phone text not null,
  customer_id uuid unique references public.users(id) on delete cascade,
  car_wash_id uuid references public.car_washes(id) on delete cascade,
  permissions jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  check (
    (role = 'customer' and customer_id is not null and car_wash_id is null)
    or
    (role in ('owner', 'staff') and customer_id is null and car_wash_id is not null)
  )
);

create index if not exists washgo_auth_identities_wash_idx
  on public.washgo_auth_identities (car_wash_id, role);

alter table public.washgo_auth_identities enable row level security;
revoke all on public.washgo_auth_identities from public, anon, authenticated;
grant all on public.washgo_auth_identities to service_role;