alter table public.daily_closings
  alter column car_wash_id set not null;

create unique index if not exists daily_closings_wash_date_key
  on public.daily_closings (car_wash_id, close_date);

alter table public.daily_closings enable row level security;
revoke all on public.daily_closings from public, anon, authenticated;
grant select on public.daily_closings to authenticated;

drop policy if exists daily_closings_select_washgo on public.daily_closings;
create policy daily_closings_select_washgo on public.daily_closings
  for select to authenticated
  using (public.washgo_can_access_wash(car_wash_id, 'rep'));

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

  select count(*)::integer,
         coalesce(sum(o.total_price), 0),
         coalesce(sum(case when o.payment_method = 'card' then o.total_price else 0 end), 0),
         coalesce(sum(case when coalesce(o.payment_method, 'cash') <> 'card' then o.total_price else 0 end), 0),
         coalesce(
           jsonb_agg(jsonb_build_object(
             'id', o.id,
             'total_price', o.total_price,
             'payment_method', coalesce(o.payment_method, 'cash'),
             'completed_at', o.completed_at
           ) order by coalesce(o.completed_at, o.created_at)),
           '[]'::jsonb
         )
    into order_count, gross_total, card_total, cash_total, order_snapshot
    from public.orders o
   where o.car_wash_id = p_wash_id
     and o.status = 'completed'
     and coalesce(o.completed_at, o.created_at) >= p_start
     and coalesce(o.completed_at, o.created_at) < p_end;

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