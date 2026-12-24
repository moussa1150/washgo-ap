create or replace function public.washgo_storage_wash_id(p_name text)
returns uuid
language sql
immutable
security definer
set search_path = ''
as $$
  select case
    when p_name ~ '^logo_[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}_[0-9]+[.](jpg|jpeg|png|webp)$'
    then substring(p_name from 6 for 36)::uuid
    else null
  end;
$$;

create or replace function public.washgo_storage_order_id(p_name text)
returns uuid
language sql
immutable
security definer
set search_path = ''
as $$
  select case
    when p_name ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}_photo_(before|after)_url[.]jpg$'
    then substring(p_name from 1 for 36)::uuid
    else null
  end;
$$;

update storage.buckets
   set public = false,
       file_size_limit = 5242880,
       allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp']
 where id = 'car_images';

drop policy if exists "allow_all ip72gz_0" on storage.objects;
drop policy if exists "allow_all ip72gz_1" on storage.objects;
drop policy if exists "allow_all ip72gz_2" on storage.objects;
drop policy if exists "allow_all ip72gz_3" on storage.objects;
drop policy if exists washgo_car_images_select on storage.objects;
drop policy if exists washgo_car_images_insert on storage.objects;
drop policy if exists washgo_car_images_update on storage.objects;
drop policy if exists washgo_car_images_delete on storage.objects;

revoke all on storage.objects from public, anon, authenticated;
grant select, insert, update, delete on storage.objects to authenticated;

create policy washgo_car_images_select on storage.objects
  for select to authenticated using (
    bucket_id = 'car_images'
    and (
      (
          public.washgo_storage_wash_id(storage.objects.name) is not null
        and exists (
          select 1 from public.car_washes w
            where w.id = public.washgo_storage_wash_id(storage.objects.name)
             and (
               (public.washgo_current_identity_role() = 'customer'
                 and w.is_approved is true and w.subscription_status = 'active')
               or public.washgo_can_access_wash(w.id)
             )
        )
      )
      or (
        public.washgo_storage_order_id(name) is not null
        and exists (
          select 1 from public.orders o
           where o.id = public.washgo_storage_order_id(name)
             and (
               o.customer_id = public.washgo_current_customer_id()
               or public.washgo_can_access_wash(o.car_wash_id, 'ord')
             )
        )
      )
    )
  );

create policy washgo_car_images_insert on storage.objects
  for insert to authenticated with check (
    bucket_id = 'car_images'
    and (
      public.washgo_can_access_wash(public.washgo_storage_wash_id(name), 'manage')
      or exists (
        select 1 from public.orders o
         where o.id = public.washgo_storage_order_id(name)
           and public.washgo_can_access_wash(o.car_wash_id, 'ord')
      )
    )
  );

create policy washgo_car_images_update on storage.objects
  for update to authenticated
  using (
    bucket_id = 'car_images'
    and (
      public.washgo_can_access_wash(public.washgo_storage_wash_id(name), 'manage')
      or exists (
        select 1 from public.orders o
         where o.id = public.washgo_storage_order_id(name)
           and public.washgo_can_access_wash(o.car_wash_id, 'ord')
      )
    )
  )
  with check (
    bucket_id = 'car_images'
    and (
      public.washgo_can_access_wash(public.washgo_storage_wash_id(name), 'manage')
      or exists (
        select 1 from public.orders o
         where o.id = public.washgo_storage_order_id(name)
           and public.washgo_can_access_wash(o.car_wash_id, 'ord')
      )
    )
  );

create policy washgo_car_images_delete on storage.objects
  for delete to authenticated using (
    bucket_id = 'car_images'
    and (
      public.washgo_can_access_wash(public.washgo_storage_wash_id(name), 'manage')
      or exists (
        select 1 from public.orders o
         where o.id = public.washgo_storage_order_id(name)
           and public.washgo_can_access_wash(o.car_wash_id, 'manage')
      )
    )
  );

revoke all on function public.washgo_storage_wash_id(text) from public, anon;
revoke all on function public.washgo_storage_order_id(text) from public, anon;
grant execute on function public.washgo_storage_wash_id(text) to authenticated;
grant execute on function public.washgo_storage_order_id(text) to authenticated;