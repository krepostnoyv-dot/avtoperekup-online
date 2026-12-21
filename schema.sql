-- Автоперекуп Online: схема Supabase
-- Выполни весь файл в Supabase -> SQL Editor -> New query -> Run.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  nickname text not null default 'Перекупщик',
  balance bigint not null default 250000 check (balance >= 0),
  level integer not null default 1,
  created_at timestamptz not null default now()
);

create table if not exists public.cars (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  catalog_id text not null,
  name text not null,
  year integer not null,
  estimated_value bigint not null check (estimated_value > 0),
  created_at timestamptz not null default now()
);

create table if not exists public.auction_listings (
  id uuid primary key default gen_random_uuid(),
  car_id uuid not null unique references public.cars(id) on delete cascade,
  seller_id uuid not null references public.profiles(id),
  price bigint not null check (price >= 1000),
  status text not null default 'active' check (status in ('active','sold','cancelled')),
  created_at timestamptz not null default now()
);

create table if not exists public.chat_messages (
  id bigint generated always as identity primary key,
  user_id uuid not null references public.profiles(id) on delete cascade,
  nickname text not null,
  message text not null check (char_length(message) between 1 and 300),
  created_at timestamptz not null default now()
);

alter table public.profiles enable row level security;
alter table public.cars enable row level security;
alter table public.auction_listings enable row level security;
alter table public.chat_messages enable row level security;

drop policy if exists "profiles readable" on public.profiles;
create policy "profiles readable" on public.profiles for select to authenticated using (true);
drop policy if exists "own profile update" on public.profiles;
create policy "own profile update" on public.profiles for update to authenticated using (auth.uid()=id) with check (auth.uid()=id);
drop policy if exists "cars readable" on public.cars;
create policy "cars readable" on public.cars for select to authenticated using (true);
drop policy if exists "listings readable" on public.auction_listings;
create policy "listings readable" on public.auction_listings for select to authenticated using (true);
drop policy if exists "chat readable" on public.chat_messages;
create policy "chat readable" on public.chat_messages for select to authenticated using (true);
drop policy if exists "chat insert own" on public.chat_messages;
create policy "chat insert own" on public.chat_messages for insert to authenticated with check (auth.uid()=user_id and char_length(message)<=300);

create or replace function public.new_player_profile()
returns trigger language plpgsql security definer set search_path=public as $$
begin
  insert into public.profiles(id,nickname,balance)
  values(new.id, coalesce(nullif(split_part(new.email,'@',1),''),'Перекупщик'),250000)
  on conflict(id) do nothing;
  return new;
end; $$;

drop trigger if exists create_profile_after_signup on auth.users;
create trigger create_profile_after_signup after insert on auth.users
for each row execute procedure public.new_player_profile();

create or replace function public.buy_catalog_car(p_catalog_id text)
returns void language plpgsql security definer set search_path=public as $$
declare v_price bigint; v_name text; v_year int; v_value bigint; v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'Нужно войти в аккаунт'; end if;
  select price,name,year,resale into v_price,v_name,v_year,v_value from
  (values
    ('priora',150000::bigint,'LADA Priora',2012,177000::bigint),
    ('seven',85000::bigint,'ВАЗ 2107',2008,102000::bigint),
    ('e36',210000::bigint,'BMW 3 Series E36',1997,248000::bigint),
    ('focus',235000::bigint,'Ford Focus II',2008,272000::bigint)
  ) as catalog(id,price,name,year,resale) where id=p_catalog_id;
  if v_price is null then raise exception 'Такой автомобиль не найден'; end if;
  update public.profiles set balance=balance-v_price where id=v_uid and balance>=v_price;
  if not found then raise exception 'Недостаточно рублей'; end if;
  insert into public.cars(owner_id,catalog_id,name,year,estimated_value)
  values(v_uid,p_catalog_id,v_name,v_year,v_value);
end; $$;

create or replace function public.create_auction_listing(p_car_id uuid,p_price bigint)
returns uuid language plpgsql security definer set search_path=public as $$
declare v_uid uuid:=auth.uid(); v_listing uuid;
begin
  if v_uid is null then raise exception 'Нужно войти'; end if;
  if p_price<1000 then raise exception 'Минимальная цена 1 000 ₽'; end if;
  if not exists(select 1 from public.cars where id=p_car_id and owner_id=v_uid) then
    raise exception 'Этот автомобиль не принадлежит вам';
  end if;
  insert into public.auction_listings(car_id,seller_id,price)
  values(p_car_id,v_uid,p_price) returning id into v_listing;
  return v_listing;
end; $$;

create or replace function public.buy_auction_listing(p_listing_id uuid)
returns void language plpgsql security definer set search_path=public as $$
declare l public.auction_listings%rowtype; v_uid uuid:=auth.uid();
begin
  if v_uid is null then raise exception 'Нужно войти'; end if;
  select * into l from public.auction_listings where id=p_listing_id for update;
  if not found or l.status<>'active' then raise exception 'Лот уже недоступен'; end if;
  if l.seller_id=v_uid then raise exception 'Нельзя купить собственный лот'; end if;
  update public.profiles set balance=balance-l.price where id=v_uid and balance>=l.price;
  if not found then raise exception 'Недостаточно рублей'; end if;
  update public.profiles set balance=balance+l.price where id=l.seller_id;
  update public.cars set owner_id=v_uid where id=l.car_id;
  update public.auction_listings set status='sold' where id=p_listing_id;
end; $$;

revoke all on function public.buy_catalog_car(text) from public;
revoke all on function public.create_auction_listing(uuid,bigint) from public;
revoke all on function public.buy_auction_listing(uuid) from public;
grant execute on function public.buy_catalog_car(text) to authenticated;
grant execute on function public.create_auction_listing(uuid,bigint) to authenticated;
grant execute on function public.buy_auction_listing(uuid) to authenticated;

grant select on public.profiles,public.cars,public.auction_listings,public.chat_messages to authenticated;
grant update on public.profiles to authenticated;
grant insert on public.chat_messages to authenticated;

-- Включить Realtime для чата и аукциона (если ещё не включено).
do $$ begin
  alter publication supabase_realtime add table public.chat_messages;
exception when duplicate_object then null; when undefined_object then null;
end $$;
do $$ begin
  alter publication supabase_realtime add table public.auction_listings;
exception when duplicate_object then null; when undefined_object then null;
end $$;
