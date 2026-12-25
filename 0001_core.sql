-- RestaurantOS core. Money is stored in paise; tax in basis points (500 = 5%).
create table public.plans (
  code text primary key,
  name text not null,
  monthly_paise int,
  yearly_paise int,
  max_tables int,
  max_staff int,
  max_orders_month int,
  trial_days int,
  features jsonb not null default '{}'
);
insert into public.plans(code,name,max_tables,max_staff,trial_days) values
 ('trial','Free Trial',20,10,15),('basic','Basic',15,8,null),
 ('pro','Professional',50,30,null),('enterprise','Enterprise',null,null,null);

create table public.restaurants (
  id uuid primary key default gen_random_uuid(),
  slug text unique not null check (slug ~ '^[a-z0-9-]{3,40}$'),
  name text not null check (length(name) between 2 and 100),
  logo_url text, address text, phone text, gstin text, fssai text,
  primary_color text not null default '#0f766e',
  tax_bps int not null default 0 check (tax_bps between 0 and 10000),
  plan_code text not null default 'trial' references public.plans,
  status text not null default 'active' check (status in ('active','suspended')),
  trial_started_at timestamptz not null default now(),
  trial_ends_at timestamptz not null,
  paid_until timestamptz,
  last_order_no int not null default 0,
  created_at timestamptz not null default now()
);

create table public.platform_admins (user_id uuid primary key references auth.users);

create table public.memberships (
  restaurant_id uuid not null references public.restaurants on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  role text not null check (role in ('owner','manager','cashier','waiter','kitchen','delivery')),
  created_at timestamptz not null default now(),
  primary key (restaurant_id, user_id)
);
create index on public.memberships(user_id);

-- Composite keys stop one restaurant from referencing another's rows.
create table public.categories (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references public.restaurants on delete cascade,
  name text not null,
  sort int not null default 0,
  unique (restaurant_id, id)
);
create table public.products (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references public.restaurants on delete cascade,
  category_id uuid not null,
  name text not null, name_hi text, description text, image_url text,
  price_paise int not null check (price_paise >= 0),
  is_veg boolean not null default true,
  available boolean not null default true,
  unique (restaurant_id, id),
  foreign key (restaurant_id, category_id) references public.categories(restaurant_id, id)
);
create table public.dining_tables (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references public.restaurants on delete cascade,
  name text not null,
  capacity int not null default 4 check (capacity > 0),
  qr_token uuid not null unique default gen_random_uuid(),
  active boolean not null default true,
  unique (restaurant_id, id),
  unique (restaurant_id, name)
);
create table public.orders (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references public.restaurants on delete cascade,
  order_no int not null,
  table_id uuid,
  status text not null default 'new' check (status in
    ('new','accepted','preparing','ready','served','completed','cancelled')),
  note text check (length(note) <= 500),
  subtotal_paise int not null default 0,
  tax_paise int not null default 0,
  total_paise int not null default 0,
  created_at timestamptz not null default now(),
  unique (restaurant_id, id),
  unique (restaurant_id, order_no),
  foreign key (restaurant_id, table_id) references public.dining_tables(restaurant_id, id)
);
create index on public.orders(restaurant_id, created_at desc);
create table public.order_items (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null,
  order_id uuid not null,
  product_id uuid not null,
  name text not null,
  unit_paise int not null,
  qty int not null check (qty between 1 and 50),
  foreign key (restaurant_id, order_id) references public.orders(restaurant_id, id) on delete cascade,
  foreign key (restaurant_id, product_id) references public.products(restaurant_id, id)
);
create index on public.order_items(order_id);
create table public.order_status_history (
  id bigint generated always as identity primary key,
  restaurant_id uuid not null,
  order_id uuid not null,
  status text not null,
  reason text,
  changed_by uuid,
  changed_at timestamptz not null default now(),
  foreign key (restaurant_id, order_id) references public.orders(restaurant_id, id) on delete cascade
);

create function public.is_admin() returns boolean
language sql stable security definer set search_path = '' as
$$ select exists(select 1 from public.platform_admins where user_id = auth.uid()) $$;

create function public.has_role(rid uuid, roles text[] default null) returns boolean
language sql stable security definer set search_path = '' as
$$ select exists(select 1 from public.memberships where restaurant_id = rid
   and user_id = auth.uid() and (roles is null or role = any(roles))) $$;

create function public.is_live(rid uuid) returns boolean
language sql stable security definer set search_path = '' as
$$ select exists(select 1 from public.restaurants where id = rid and status = 'active'
   and (trial_ends_at > now() or paid_until > now())) $$;

create function public.register_restaurant(p_name text, p_slug text) returns uuid
language plpgsql security definer set search_path = '' as $$
declare rid uuid;
begin
  if auth.uid() is null then raise exception 'login required'; end if;
  perform pg_advisory_xact_lock(hashtext(auth.uid()::text));
  if exists(select 1 from public.memberships where user_id = auth.uid()) then
    raise exception 'account already linked to a restaurant';
  end if;
  insert into public.restaurants(name, slug, trial_ends_at)
    select p_name, p_slug, now() + make_interval(days => trial_days)
    from public.plans where code = 'trial'
    returning id into rid;
  insert into public.memberships values (rid, auth.uid(), 'owner');
  return rid;
end $$;

create function public.admin_set_subscription(
  rid uuid, p_plan text, p_status text, p_trial_ends timestamptz, p_paid_until timestamptz)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  update public.restaurants set plan_code = p_plan, status = p_status,
    trial_ends_at = p_trial_ends, paid_until = p_paid_until where id = rid;
end $$;

create function public.check_table_limit() returns trigger
language plpgsql security definer set search_path = '' as $$
declare lim int;
begin
  select p.max_tables into lim from public.restaurants r
    join public.plans p on p.code = r.plan_code
    where r.id = new.restaurant_id for update of r;
  if (select count(*) from public.dining_tables
      where restaurant_id = new.restaurant_id) >= lim then
    raise exception 'table limit reached for this plan';
  end if;
  return new;
end $$;
create trigger table_limit before insert on public.dining_tables
  for each row execute function public.check_table_limit();

-- Called only by the server (service role). Prices always come from the database.
create function public.place_qr_order(p_token uuid, p_items jsonb, p_note text default null)
returns uuid language plpgsql security definer set search_path = '' as $$
declare t public.dining_tables; p public.products; i jsonb;
  oid uuid; num int; bps int; sub int := 0; q int;
begin
  select * into t from public.dining_tables where qr_token = p_token and active;
  if not found or not public.is_live(t.restaurant_id) then
    raise exception 'ordering unavailable';
  end if;
  if jsonb_array_length(p_items) not between 1 and 50 then raise exception 'invalid cart'; end if;
  update public.restaurants set last_order_no = last_order_no + 1
    where id = t.restaurant_id returning last_order_no, tax_bps into num, bps;
  insert into public.orders(restaurant_id, order_no, table_id, note)
    values (t.restaurant_id, num, t.id, p_note) returning id into oid;
  for i in select * from jsonb_array_elements(p_items) loop
    select * into p from public.products where id = (i->>'product_id')::uuid
      and restaurant_id = t.restaurant_id and available;
    if not found then raise exception 'item unavailable'; end if;
    q := (i->>'qty')::int;
    insert into public.order_items(restaurant_id, order_id, product_id, name, unit_paise, qty)
      values (t.restaurant_id, oid, p.id, p.name, p.price_paise, q);
    sub := sub + p.price_paise * q;
  end loop;
  update public.orders set subtotal_paise = sub,
    tax_paise = round(sub * bps / 10000.0),
    total_paise = sub + round(sub * bps / 10000.0) where id = oid;
  insert into public.order_status_history(restaurant_id, order_id, status)
    values (t.restaurant_id, oid, 'new');
  return oid;
end $$;

create function public.set_order_status(p_order uuid, p_status text, p_reason text default null)
returns void language plpgsql security definer set search_path = '' as $$
declare o public.orders; roles text[];
begin
  select * into o from public.orders where id = p_order for update;
  if not found then raise exception 'not found'; end if;
  roles := case
    when o.status = 'new' and p_status = 'accepted' then '{owner,manager,kitchen,cashier}'
    when o.status = 'accepted' and p_status = 'preparing' then '{owner,manager,kitchen}'
    when o.status = 'preparing' and p_status = 'ready' then '{owner,manager,kitchen}'
    when o.status = 'ready' and p_status = 'served' then '{owner,manager,waiter,cashier}'
    when o.status = 'served' and p_status = 'completed' then '{owner,manager,cashier}'
    when o.status = 'new' and p_status = 'cancelled' then '{owner,manager,kitchen,cashier}'
    when o.status in ('accepted','preparing') and p_status = 'cancelled' then '{owner,manager}'
  end;
  if roles is null or not public.has_role(o.restaurant_id, roles) then
    raise exception 'not allowed';
  end if;
  if p_status = 'cancelled' and coalesce(trim(p_reason), '') = '' then
    raise exception 'reason required';
  end if;
  update public.orders set status = p_status where id = o.id;
  insert into public.order_status_history(restaurant_id, order_id, status, reason, changed_by)
    values (o.restaurant_id, o.id, p_status, p_reason, auth.uid());
end $$;

-- Row Level Security
do $$ declare t text; begin
  foreach t in array array['plans','restaurants','platform_admins','memberships','categories',
    'products','dining_tables','orders','order_items','order_status_history'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
  end loop;
  foreach t in array array['categories','products','dining_tables'] loop
    execute format('create policy read on public.%I for select using (public.has_role(restaurant_id))', t);
    execute format($p$create policy manage on public.%I for all
      using (public.has_role(restaurant_id,'{owner,manager}') and public.is_live(restaurant_id))
      with check (public.has_role(restaurant_id,'{owner,manager}') and public.is_live(restaurant_id))$p$, t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
  end loop;
  foreach t in array array['orders','order_items','order_status_history'] loop
    execute format($p$create policy read on public.%I for select
      using (public.has_role(restaurant_id,'{owner,manager,cashier,waiter,kitchen}'))$p$, t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;

create policy read on public.plans for select using (true);
create policy admin on public.plans for all using (public.is_admin()) with check (public.is_admin());
grant select on public.plans to anon, authenticated;
grant insert, update on public.plans to authenticated;

create policy read on public.restaurants for select
  using (public.has_role(id) or public.is_admin());
create policy edit on public.restaurants for update
  using (public.has_role(id,'{owner}') and public.is_live(id));
grant select on public.restaurants to authenticated;
-- Owners cannot change plan, status or trial dates.
grant update (name, logo_url, address, phone, gstin, fssai, primary_color, tax_bps)
  on public.restaurants to authenticated;

create policy read on public.memberships for select
  using (user_id = auth.uid() or public.has_role(restaurant_id,'{owner,manager}'));
grant select on public.memberships to authenticated;

revoke execute on function public.place_qr_order(uuid,jsonb,text) from public, anon, authenticated;
grant execute on function public.place_qr_order(uuid,jsonb,text) to service_role;

alter publication supabase_realtime add table public.orders;
