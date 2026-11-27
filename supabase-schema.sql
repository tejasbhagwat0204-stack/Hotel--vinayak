-- HOTEL VINAYAK billing: run this once in Supabase > SQL Editor
create extension if not exists pgcrypto;

create table settings (
  user_id uuid primary key default auth.uid() references auth.users on delete cascade,
  hotel_name text not null default 'HOTEL VINAYAK',
  owner_name text not null default 'Dhanaji Kale',
  address text not null default 'Near Bus Stop, Manerajuri',
  phone text not null default '7823800429',
  upi_id text not null default '',
  upi_name text not null default 'Dhanaji Kale',
  footer_message text not null default 'THANK YOU FOR VISITING HOTEL VINAYAK! WE HOPE TO SERVE YOU AGAIN!',
  next_bill_no int not null default 1001
);

create table products (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null check (length(trim(name)) > 0),
  price numeric(10,2) not null check (price >= 0),
  category text,
  active boolean not null default true,  -- delete = hide from menu, old bills untouched
  created_at timestamptz not null default now()
);

create table customers (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null,
  mobile text,
  notes text,
  active boolean not null default true,
  created_at timestamptz not null default now()
);

create table bills (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  bill_no text not null,
  customer_id uuid references customers on delete set null,
  customer_name text not null default 'Walk-in',   -- snapshot
  customer_mobile text,
  subtotal numeric(10,2) not null check (subtotal >= 0),
  discount numeric(10,2) not null default 0 check (discount >= 0),
  total numeric(10,2) not null check (total >= 0),
  payment_method text not null check (payment_method in ('cash','upi')),
  payment_status text not null check (payment_status in ('paid','pending')),
  client_token text,                                -- stops double submits
  created_at timestamptz not null default now(),
  unique (user_id, bill_no),
  unique (user_id, client_token)
);

create table bill_items (
  id uuid primary key default gen_random_uuid(),
  bill_id uuid not null references bills on delete cascade,
  user_id uuid not null default auth.uid(),
  product_name text not null,   -- snapshot of name
  rate numeric(10,2) not null check (rate >= 0),  -- snapshot of price
  qty int not null check (qty > 0),
  line_total numeric(10,2) not null
);

create index on bills (user_id, created_at desc);
create index on bill_items (bill_id);

-- Row Level Security: each account sees only its own rows
do $$ declare t text; begin
  foreach t in array array['settings','products','customers','bills','bill_items'] loop
    execute format('alter table %I enable row level security', t);
    execute format('create policy "own rows" on %I for all using (user_id = auth.uid()) with check (user_id = auth.uid())', t);
  end loop;
end $$;

-- Atomic bill creation: number + bill + items in ONE transaction.
-- p = {customer_id, customer_name, customer_mobile, discount, payment_method, client_token,
--      items:[{name, rate, qty}]}
create or replace function create_bill(p jsonb) returns bills
language plpgsql security invoker as $$
declare
  uid uuid := auth.uid();
  s settings; b bills; it jsonb;
  sub numeric := 0; disc numeric := coalesce((p->>'discount')::numeric, 0);
begin
  if uid is null then raise exception 'Not logged in'; end if;

  select * into b from bills where user_id = uid and client_token = p->>'client_token';
  if found then return b; end if;               -- duplicate submit: return same bill

  insert into settings (user_id) values (uid) on conflict do nothing;
  select * into s from settings where user_id = uid for update;  -- row lock = no duplicate numbers

  for it in select * from jsonb_array_elements(p->'items') loop
    if (it->>'qty')::int <= 0 or (it->>'rate')::numeric < 0 then raise exception 'Invalid item'; end if;
    sub := sub + (it->>'rate')::numeric * (it->>'qty')::int;
  end loop;
  if sub = 0 then raise exception 'Bill is empty'; end if;
  if disc < 0 or disc > sub then raise exception 'Invalid discount'; end if;

  insert into bills (bill_no, customer_id, customer_name, customer_mobile, subtotal, discount, total,
                     payment_method, payment_status, client_token)
  values ('HV-' || s.next_bill_no, nullif(p->>'customer_id','')::uuid,
          coalesce(nullif(p->>'customer_name',''), 'Walk-in'), p->>'customer_mobile',
          sub, disc, sub - disc, p->>'payment_method',
          case when p->>'payment_method' = 'cash' then 'paid' else 'pending' end,  -- UPI stays pending until you mark paid
          p->>'client_token')
  returning * into b;

  for it in select * from jsonb_array_elements(p->'items') loop
    insert into bill_items (bill_id, product_name, rate, qty, line_total)
    values (b.id, it->>'name', (it->>'rate')::numeric, (it->>'qty')::int,
            (it->>'rate')::numeric * (it->>'qty')::int);
  end loop;

  update settings set next_bill_no = next_bill_no + 1 where user_id = uid;
  return b;
end $$;

-- Only manual action that confirms a UPI payment
create or replace function mark_bill_paid(bill uuid) returns void
language sql security invoker as $$
  update bills set payment_status = 'paid' where id = bill and user_id = auth.uid();
$$;
