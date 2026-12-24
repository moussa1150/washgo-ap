create or replace function public.washgo_normalize_plate(p_plate text)
returns text
language sql
immutable
set search_path = ''
as $$
  select upper(regexp_replace(coalesce(p_plate, ''), '[^A-Za-z0-9]', '', 'g'));
$$;

create table if not exists public.washgo_plate_loyalty (
  car_wash_id uuid not null references public.car_washes(id) on delete cascade,
  normalized_plate text not null,
  points integer not null default 0 check (points >= 0),
  updated_at timestamptz not null default now(),
  primary key (car_wash_id, normalized_plate),
  check (normalized_plate <> '')
);

alter table public.washgo_plate_loyalty enable row level security;
revoke all on public.washgo_plate_loyalty from public, anon, authenticated;
grant select on public.washgo_plate_loyalty to authenticated;

drop policy if exists washgo_plate_loyalty_select on public.washgo_plate_loyalty;
create policy washgo_plate_loyalty_select
  on public.washgo_plate_loyalty
  for select to authenticated
  using (
    public.washgo_can_access_wash(car_wash_id, 'ord')
    or exists (
      select 1
        from public.orders o
        join public.vehicles v on v.id = o.vehicle_id
       where o.customer_id = public.washgo_current_customer_id()
         and o.car_wash_id = washgo_plate_loyalty.car_wash_id
         and public.washgo_normalize_plate(v.plate_number) =
             washgo_plate_loyalty.normalized_plate
    )
  );

alter table public.orders
  add column if not exists loyalty_reward_requested boolean not null default false;

with plate_totals as (
  select
    o.car_wash_id,
    public.washgo_normalize_plate(v.plate_number) as normalized_plate,
    greatest(
      count(*) filter (where o.loyalty_wash_earned)::integer
        - count(*) filter (where o.loyalty_reward_applied)::integer
          * coalesce(max(w.loyalty_target), 5),
      0
    ) as points
  from public.orders o
  join public.vehicles v on v.id = o.vehicle_id
  join public.car_washes w on w.id = o.car_wash_id
  where public.washgo_normalize_plate(v.plate_number) <> ''
  group by o.car_wash_id, public.washgo_normalize_plate(v.plate_number)
)
insert into public.washgo_plate_loyalty (
  car_wash_id, normalized_plate, points
)
select car_wash_id, normalized_plate, points
  from plate_totals
on conflict (car_wash_id, normalized_plate) do update
  set points = excluded.points,
      updated_at = now();

create or replace function public.washgo_prepare_order_loyalty_reward()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_plate text;
  points integer;
  required_washes integer;
begin
  new.loyalty_reward_applied := false;
  if not coalesce(new.loyalty_reward_requested, false) then
    return new;
  end if;

  select public.washgo_normalize_plate(v.plate_number)
    into target_plate
    from public.vehicles v
   where v.id = new.vehicle_id;

  if coalesce(target_plate, '') = '' then
    raise exception 'A valid vehicle plate is required to redeem loyalty';
  end if;

  select coalesce(w.loyalty_target, 5)
    into required_washes
    from public.car_washes w
   where w.id = new.car_wash_id;

  select coalesce(l.points, 0)
    into points
    from public.washgo_plate_loyalty l
   where l.car_wash_id = new.car_wash_id
     and l.normalized_plate = target_plate
   for update;

  if coalesce(points, 0) < required_washes then
    raise exception 'This plate has not earned a free wash yet';
  end if;

  update public.washgo_plate_loyalty
     set points = points - required_washes,
         updated_at = now()
   where car_wash_id = new.car_wash_id
     and normalized_plate = target_plate;

  new.total_price := 0;
  new.total_cash_amount := 0;
  new.loyalty_reward_applied := true;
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
  target_wash uuid;
  target_plate text;
  required_washes integer;
  award_wash boolean := false;
  refund_reward boolean := false;
  remove_wash boolean := false;
begin
  if tg_op = 'DELETE' then
    target_wash := old.car_wash_id;
    select public.washgo_normalize_plate(v.plate_number)
      into target_plate from public.vehicles v where v.id = old.vehicle_id;
    remove_wash := old.loyalty_wash_earned;
  else
    target_wash := new.car_wash_id;
    select public.washgo_normalize_plate(v.plate_number)
      into target_plate from public.vehicles v where v.id = new.vehicle_id;
    if tg_op = 'INSERT' then
      award_wash := new.loyalty_wash_earned;
    else
      award_wash := not old.loyalty_wash_earned and new.loyalty_wash_earned;
      refund_reward := old.loyalty_reward_applied
        and old.status <> 'completed'
        and new.status in ('rejected', 'cancelled');
    end if;
  end if;

  if coalesce(target_plate, '') = '' then
    if tg_op = 'DELETE' then return old; end if;
    return new;
  end if;

  select coalesce(w.loyalty_target, 5)
    into required_washes
    from public.car_washes w
   where w.id = target_wash;

  if remove_wash then
    update public.washgo_plate_loyalty
       set points = greatest(points - 1, 0), updated_at = now()
     where car_wash_id = target_wash
       and normalized_plate = target_plate;
  end if;

  if refund_reward then
    insert into public.washgo_plate_loyalty (
      car_wash_id, normalized_plate, points, updated_at
    ) values (target_wash, target_plate, required_washes, now())
    on conflict (car_wash_id, normalized_plate) do update
      set points = public.washgo_plate_loyalty.points + required_washes,
          updated_at = now();
  end if;

  if award_wash then
    insert into public.washgo_plate_loyalty (
      car_wash_id, normalized_plate, points, updated_at
    ) values (target_wash, target_plate, 1, now())
    on conflict (car_wash_id, normalized_plate) do update
      set points = public.washgo_plate_loyalty.points + 1,
          updated_at = now();
  end if;

  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;

do $$
begin
  if exists (
    select 1 from pg_publication where pubname = 'supabase_realtime'
  ) and not exists (
    select 1
      from pg_publication_tables
     where pubname = 'supabase_realtime'
       and schemaname = 'public'
       and tablename = 'wash_offers'
  ) then
    alter publication supabase_realtime add table public.wash_offers;
  end if;
end;
$$;
