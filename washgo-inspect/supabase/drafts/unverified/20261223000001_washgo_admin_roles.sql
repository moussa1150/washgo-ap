-- DRAFT ONLY: do not apply before validating the existing database schema
-- and the intended administrator identity/role-provisioning process.
create table if not exists public.washgo_admins (
  user_id uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

alter table public.washgo_admins enable row level security;
