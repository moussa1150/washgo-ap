alter table public.orders
  add column if not exists customer_note text,
  add column if not exists rating integer,
  add column if not exists is_paid boolean not null default true,
  add column if not exists paid_at timestamptz;

do $$
begin
  if not exists (
    select 1
      from pg_constraint
     where conname = 'orders_rating_range_check'
       and conrelid = 'public.orders'::regclass
  ) then
    alter table public.orders
      add constraint orders_rating_range_check
      check (rating is null or rating between 1 and 5);
  end if;
end;
$$;

update public.orders
   set is_paid = true
 where is_paid is null;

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
    new.paid_at := old.paid_at;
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
    if coalesce(new.is_paid, true) then
      new.paid_at := coalesce(new.paid_at, now());
    end if;
  end if;
  if not coalesce(new.is_paid, true) then
    new.paid_at := null;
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
    if current_setting('washgo.internal_rating_update', true) = 'on' then
      allowed_columns := array['is_rated', 'rating'];
      if old.is_rated or not new.is_rated or new.rating is null
         or new.rating not between 1 and 5 then
        raise exception 'An order may only be rated once with 1 to 5 stars';
      end if;
    else
      allowed_columns := array['is_rated'];
      if old.is_rated or not new.is_rated then
        raise exception 'An order may only be rated once';
      end if;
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

create or replace function public.washgo_submit_order_rating(
  p_order_id uuid,
  p_rating integer
)
returns table (rating numeric, rating_count integer)
language plpgsql
security definer
set search_path = ''
as $$
declare
  target_order public.orders%rowtype;
  new_rating numeric;
  new_count integer;
begin
  if public.washgo_current_identity_role() <> 'customer'
     or p_rating is null
     or p_rating not between 1 and 5 then
    raise exception 'A customer identity and a 1 to 5 star rating are required';
  end if;

  select * into target_order
    from public.orders
   where id = p_order_id
     and customer_id = public.washgo_current_customer_id()
   for update;
  if not found or target_order.status <> 'completed' or target_order.is_rated then
    raise exception 'This completed order cannot be rated';
  end if;

  perform set_config('washgo.internal_rating_update', 'on', true);
  update public.orders
     set rating = p_rating, is_rated = true
   where id = p_order_id;
  perform set_config('washgo.internal_rating_update', 'off', true);

  select round(avg(o.rating)::numeric, 1), count(*)::integer
    into new_rating, new_count
    from public.orders o
   where o.car_wash_id = target_order.car_wash_id
     and o.rating is not null;

  update public.car_washes
     set rating = new_rating, rating_count = new_count
   where id = target_order.car_wash_id;

  return query select new_rating, new_count;
end;
$$;

revoke all on function public.washgo_submit_order_rating(uuid, integer)
  from public, anon, authenticated;
grant execute on function public.washgo_submit_order_rating(uuid, integer)
  to authenticated;
revoke update (rating, rating_count) on public.car_washes from authenticated;

create or replace function public.washgo_public_order_tracking(p_order_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', o.id,
    'status', o.status,
    'plate_number', v.plate_number,
    'car_model', v.car_model,
    'car_type', o.car_type,
    'selected_service', o.selected_service,
    'created_at', o.created_at,
    'waiting_at', o.waiting_at,
    'started_at', o.started_at,
    'washing_at', o.washing_at,
    'washing_started_at', o.washing_started_at,
    'ready_at', o.ready_at,
    'completed_at', o.completed_at,
    'photo_before_url', o.photo_before_url,
    'photo_after_url', o.photo_after_url,
    'car_wash_name', w.name
  )
    from public.orders o
    join public.vehicles v on v.id = o.vehicle_id
    join public.car_washes w on w.id = o.car_wash_id
   where o.id = p_order_id
     and o.status in ('confirmed', 'waiting', 'washing', 'ready', 'completed');
$$;

revoke all on function public.washgo_public_order_tracking(uuid)
  from public;
grant execute on function public.washgo_public_order_tracking(uuid)
  to anon, authenticated;

grant select on storage.objects to anon;
grant execute on function public.washgo_storage_order_id(text) to anon;
drop policy if exists washgo_public_tracking_photos on storage.objects;
create policy washgo_public_tracking_photos on storage.objects
  for select to anon
  using (
    bucket_id = 'car_images'
    and public.washgo_storage_order_id(name) is not null
    and exists (
      select 1
        from public.orders o
       where o.id = public.washgo_storage_order_id(name)
         and o.status in ('confirmed', 'waiting', 'washing', 'ready', 'completed')
    )
  );

create or replace function public.close_wash_day(
  p_wash_id uuid,
  p_close_date text,
  p_start timestamptz,
  p_end timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  order_count integer;
  gross_total numeric;
  cash_total numeric;
  card_total numeric;
  expense_total numeric;
  order_snapshot jsonb;
  expense_snapshot jsonb;
  snapshot jsonb;
  closing_id uuid;
  existing_closing public.daily_closings%rowtype;
begin
  if not public.washgo_can_access_wash(p_wash_id, 'rep') then
    raise exception 'Report permission required';
  end if;

  if p_close_date is null
     or p_close_date !~ '^\d{4}-\d{2}-\d{2}$'
     or to_char(p_close_date::date, 'YYYY-MM-DD') <> p_close_date
     or p_start is null
     or p_end is null
     or p_end <= p_start
     or extract(epoch from (p_end - p_start)) not between 82800 and 90000
     or p_start > now() then
    raise exception 'Invalid daily closing period';
  end if;

  select count(*) filter (
           where coalesce(o.completed_at, o.created_at) >= p_start
             and coalesce(o.completed_at, o.created_at) < p_end
         )::integer,
         coalesce(sum(case
           when coalesce(o.is_paid, true)
             and coalesce(o.paid_at, o.completed_at, o.created_at) >= p_start
             and coalesce(o.paid_at, o.completed_at, o.created_at) < p_end
           then o.total_price else 0 end), 0),
         coalesce(sum(case
           when coalesce(o.is_paid, true)
             and coalesce(o.payment_method, 'cash') = 'card'
             and coalesce(o.paid_at, o.completed_at, o.created_at) >= p_start
             and coalesce(o.paid_at, o.completed_at, o.created_at) < p_end
           then o.total_price else 0 end), 0),
         coalesce(sum(case
           when coalesce(o.is_paid, true)
             and coalesce(o.payment_method, 'cash') = 'cash'
             and coalesce(o.paid_at, o.completed_at, o.created_at) >= p_start
             and coalesce(o.paid_at, o.completed_at, o.created_at) < p_end
           then o.total_price else 0 end), 0),
         coalesce(
           jsonb_agg(jsonb_build_object(
             'id', o.id,
             'total_price', o.total_price,
             'payment_method', coalesce(o.payment_method, 'cash'),
             'is_paid', coalesce(o.is_paid, true),
             'completed_at', o.completed_at,
             'paid_at', o.paid_at
           ) order by coalesce(o.completed_at, o.created_at)),
           '[]'::jsonb
         )
    into order_count, gross_total, card_total, cash_total, order_snapshot
    from public.orders o
   where o.car_wash_id = p_wash_id
     and o.status = 'completed'
     and (
       (coalesce(o.completed_at, o.created_at) >= p_start
         and coalesce(o.completed_at, o.created_at) < p_end)
       or (o.paid_at >= p_start and o.paid_at < p_end)
     );

  select coalesce(sum(e.amount), 0),
         coalesce(
           jsonb_agg(jsonb_build_object(
             'id', e.id,
             'title', e.title,
             'amount', e.amount,
             'created_at', e.created_at
           ) order by e.created_at),
           '[]'::jsonb
         )
    into expense_total, expense_snapshot
    from public.shop_expenses e
   where e.car_wash_id = p_wash_id
     and e.created_at >= p_start
     and e.created_at < p_end;

  snapshot := jsonb_build_object(
    'closed_at', now(),
    'gross_total', gross_total,
    'cash_total', cash_total,
    'card_total', card_total,
    'expense_total', expense_total,
    'net_cash', cash_total - expense_total,
    'orders', order_snapshot,
    'expenses', expense_snapshot
  );

  insert into public.daily_closings (
    car_wash_id, close_date, cars_count, total_amount, orders_snapshot
  )
  values (p_wash_id, p_close_date, order_count, gross_total, snapshot)
  on conflict (car_wash_id, close_date) do nothing
  returning id into closing_id;

  if closing_id is null then
    select * into existing_closing
      from public.daily_closings
     where car_wash_id = p_wash_id and close_date = p_close_date;
    return jsonb_build_object(
      'closed', false,
      'already_closed', true,
      'closing_id', existing_closing.id,
      'snapshot', existing_closing.orders_snapshot
    );
  end if;

  return jsonb_build_object(
    'closed', true,
    'already_closed', false,
    'closing_id', closing_id,
    'snapshot', snapshot
  );
end;
$$;

revoke all on function public.close_wash_day(uuid, text, timestamptz, timestamptz)
  from public, anon;
grant execute on function public.close_wash_day(uuid, text, timestamptz, timestamptz)
  to authenticated;

do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime')
     and not exists (
       select 1
         from pg_publication_tables
        where pubname = 'supabase_realtime'
          and schemaname = 'public'
          and tablename = 'orders'
     ) then
    alter publication supabase_realtime add table public.orders;
  end if;
end;
$$;
