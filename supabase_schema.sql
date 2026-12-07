-- Turo Turo Po — Supabase starter schema
-- Run in Supabase SQL Editor for a new project.
-- This creates the core marketplace data model. Review and test RLS before production.

create extension if not exists pgcrypto;

create type public.app_role as enum ('customer','restaurant_owner','rider','admin');
create type public.restaurant_status as enum ('pending','approved','rejected','suspended');
create type public.order_status as enum ('placed','accepted','preparing','ready_for_pickup','picked_up','delivered','cancelled');
create type public.payment_method as enum ('cash_on_delivery');
create type public.payment_status as enum ('pending','collected','refunded');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  phone text,
  role public.app_role not null default 'customer',
  created_at timestamptz not null default now()
);

create table public.customer_addresses (
  id uuid primary key default gen_random_uuid(),
  customer_id uuid not null references public.profiles(id) on delete cascade,
  label text default 'Home',
  recipient_name text not null,
  recipient_phone text not null,
  address_line text not null,
  barangay text,
  municipality text not null default 'Angat',
  province text not null default 'Bulacan',
  landmark text,
  latitude double precision,
  longitude double precision,
  is_default boolean not null default false,
  created_at timestamptz not null default now()
);

create table public.restaurants (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id),
  name text not null,
  description text,
  phone text,
  address_line text not null,
  barangay text,
  municipality text not null default 'Angat',
  province text not null default 'Bulacan',
  latitude double precision,
  longitude double precision,
  logo_url text,
  cover_url text,
  status public.restaurant_status not null default 'pending',
  is_open boolean not null default false,
  commission_percent numeric(5,2) not null default 10 check (commission_percent between 0 and 100),
  created_at timestamptz not null default now()
);

create table public.menu_categories (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references public.restaurants(id) on delete cascade,
  name text not null,
  sort_order integer not null default 0
);

create table public.menu_items (
  id uuid primary key default gen_random_uuid(),
  restaurant_id uuid not null references public.restaurants(id) on delete cascade,
  category_id uuid references public.menu_categories(id) on delete set null,
  name text not null,
  description text,
  price numeric(10,2) not null check (price >= 0),
  image_url text,
  is_available boolean not null default true,
  created_at timestamptz not null default now()
);

-- Distance bands are configured by an administrator.
-- Example: 0–2 km = ₱25, 2–4 km = ₱35. Actual rates are not assumed here.
create table public.delivery_fee_bands (
  id uuid primary key default gen_random_uuid(),
  municipality text not null default 'Angat',
  min_distance_km numeric(6,2) not null check (min_distance_km >= 0),
  max_distance_km numeric(6,2),
  fee numeric(10,2) not null check (fee >= 0),
  is_active boolean not null default true,
  check (max_distance_km is null or max_distance_km > min_distance_km)
);

create table public.rider_profiles (
  id uuid primary key references public.profiles(id) on delete cascade,
  vehicle_type text,
  plate_number text,
  is_available boolean not null default false,
  approval_status text not null default 'pending' check (approval_status in ('pending','approved','rejected','suspended'))
);

create table public.orders (
  id uuid primary key default gen_random_uuid(),
  order_number bigint generated always as identity unique,
  customer_id uuid not null references public.profiles(id),
  restaurant_id uuid not null references public.restaurants(id),
  rider_id uuid references public.profiles(id),
  delivery_address_id uuid references public.customer_addresses(id),
  status public.order_status not null default 'placed',
  payment_method public.payment_method not null default 'cash_on_delivery',
  payment_status public.payment_status not null default 'pending',
  delivery_address_snapshot jsonb not null,
  subtotal numeric(10,2) not null check (subtotal >= 0),
  delivery_fee numeric(10,2) not null default 0 check (delivery_fee >= 0),
  restaurant_commission numeric(10,2) not null default 0 check (restaurant_commission >= 0),
  rider_earnings numeric(10,2) not null default 0 check (rider_earnings >= 0),
  total numeric(10,2) not null check (total >= 0),
  distance_km numeric(6,2),
  customer_note text,
  placed_at timestamptz not null default now(),
  delivered_at timestamptz
);

create table public.order_items (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  menu_item_id uuid references public.menu_items(id) on delete set null,
  item_name_snapshot text not null,
  unit_price numeric(10,2) not null check (unit_price >= 0),
  quantity integer not null check (quantity > 0),
  line_total numeric(10,2) not null check (line_total >= 0)
);

create table public.rider_assignments (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  rider_id uuid not null references public.profiles(id),
  assigned_at timestamptz not null default now(),
  accepted_at timestamptz,
  completed_at timestamptz,
  status text not null default 'offered' check (status in ('offered','accepted','declined','completed','cancelled')),
  unique(order_id, rider_id)
);

create index restaurants_status_idx on public.restaurants(status, municipality);
create index menu_items_restaurant_idx on public.menu_items(restaurant_id, is_available);
create index orders_customer_idx on public.orders(customer_id, placed_at desc);
create index orders_restaurant_idx on public.orders(restaurant_id, placed_at desc);
create index orders_rider_idx on public.orders(rider_id, status);

-- Create a profile automatically when a user signs up.
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  insert into public.profiles (id, full_name, phone)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'full_name', 'New user'),
    new.raw_user_meta_data->>'phone'
  );
  return new;
end;
$$;

create trigger on_auth_user_created
after insert on auth.users
for each row execute procedure public.handle_new_user();

-- Enable RLS. These baseline policies deliberately keep sensitive order data private.
alter table public.profiles enable row level security;
alter table public.customer_addresses enable row level security;
alter table public.restaurants enable row level security;
alter table public.menu_categories enable row level security;
alter table public.menu_items enable row level security;
alter table public.delivery_fee_bands enable row level security;
alter table public.rider_profiles enable row level security;
alter table public.orders enable row level security;
alter table public.order_items enable row level security;
alter table public.rider_assignments enable row level security;

-- Profiles: a user can read/update their own profile.
create policy "profile read own" on public.profiles for select to authenticated using (id = auth.uid());
create policy "profile update own" on public.profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

-- Customers manage only their own saved addresses.
create policy "address owner access" on public.customer_addresses for all to authenticated
using (customer_id = auth.uid()) with check (customer_id = auth.uid());

-- Approved restaurants and their menus are visible to signed-in customers.
create policy "approved restaurants visible" on public.restaurants for select to authenticated
using (status = 'approved' or owner_id = auth.uid());
create policy "restaurant owner insert" on public.restaurants for insert to authenticated
with check (owner_id = auth.uid());
create policy "restaurant owner update" on public.restaurants for update to authenticated
using (owner_id = auth.uid()) with check (owner_id = auth.uid());

create policy "visible menu categories" on public.menu_categories for select to authenticated
using (exists(select 1 from public.restaurants r where r.id = restaurant_id and r.status = 'approved'));
create policy "owner menu categories" on public.menu_categories for all to authenticated
using (exists(select 1 from public.restaurants r where r.id = restaurant_id and r.owner_id = auth.uid()))
with check (exists(select 1 from public.restaurants r where r.id = restaurant_id and r.owner_id = auth.uid()));

create policy "visible menu items" on public.menu_items for select to authenticated
using (is_available and exists(select 1 from public.restaurants r where r.id = restaurant_id and r.status = 'approved'));
create policy "owner menu items" on public.menu_items for all to authenticated
using (exists(select 1 from public.restaurants r where r.id = restaurant_id and r.owner_id = auth.uid()))
with check (exists(select 1 from public.restaurants r where r.id = restaurant_id and r.owner_id = auth.uid()));

create policy "active delivery bands visible" on public.delivery_fee_bands for select to authenticated using (is_active);

-- Riders can see/update their own rider profile.
create policy "rider own profile" on public.rider_profiles for select to authenticated using (id = auth.uid());
create policy "rider own profile update" on public.rider_profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

-- Orders: customer sees own orders; restaurant owner sees orders for their restaurant; assigned rider sees own deliveries.
create policy "order participants read" on public.orders for select to authenticated
using (
  customer_id = auth.uid()
  or rider_id = auth.uid()
  or exists(select 1 from public.restaurants r where r.id = restaurant_id and r.owner_id = auth.uid())
);
-- Order creation should be done through a trusted server-side function/Edge Function
-- that validates prices, restaurant status, delivery fee and totals. Do not allow clients
-- to write arbitrary totals directly in production.

create policy "order items participants read" on public.order_items for select to authenticated
using (exists(select 1 from public.orders o where o.id = order_id and (
  o.customer_id = auth.uid() or o.rider_id = auth.uid()
  or exists(select 1 from public.restaurants r where r.id = o.restaurant_id and r.owner_id = auth.uid())
)));

create policy "assignment rider read own" on public.rider_assignments for select to authenticated using (rider_id = auth.uid());

-- IMPORTANT:
-- 1) Add admin-only policies using a trusted role claim / server-side authorization.
-- 2) Add controlled restaurant status updates and rider approval workflows.
-- 3) Add secure RPC/Edge Functions for checkout, rider acceptance, COD collection and status changes.
-- 4) Never expose the Supabase service_role key in browser/mobile code.
-- 5) This is a starter schema; conduct security review before handling real customer data.
