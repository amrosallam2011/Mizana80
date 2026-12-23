-- Money is bigint minor units. Ledger rows are append-only; corrections are reversals.
create table accounts (
  id uuid primary key,
  user_id uuid not null references auth.users on delete cascade,
  name text not null,
  type text not null check (type in ('cash','bank','savings','credit_card','debit_card','digital_wallet','investment','custom')),
  currency char(3) not null,
  created_at timestamptz not null default now(),
  archived_at timestamptz
);
create table categories (
  id uuid primary key default gen_random_uuid(),
  user_id uuid default auth.uid() references auth.users on delete cascade, -- null = default
  parent_id uuid references categories,
  kind text not null check (kind in ('income','expense')),
  name text not null
);
create table transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users on delete cascade,
  key uuid not null,
  kind text not null check (kind in ('opening','income','expense','transfer','refund','adjustment','reversal')),
  occurred_on date not null,
  category_id uuid references categories,
  note text,
  refund_of uuid references transactions,
  reverses uuid unique references transactions,
  request jsonb,
  created_at timestamptz not null default now(),
  unique (user_id, key)
);
create table entries (
  id bigint generated always as identity primary key,
  txn_id uuid not null references transactions on delete cascade,
  account_id uuid references accounts on delete cascade,
  nominal text check (nominal in ('income','expense','fee','fx','equity')),
  currency char(3) not null,
  amount bigint not null check (amount <> 0),
  check ((account_id is null) <> (nominal is null))
);
create index on entries (account_id);
create index on entries (txn_id);

create function check_balanced() returns trigger language plpgsql as $$
begin
  if exists (select 1 from entries where txn_id = new.txn_id
             group by currency having sum(amount) <> 0) then
    raise exception 'unbalanced transaction %', new.txn_id;
  end if;
  return null;
end $$;
create constraint trigger entries_balanced after insert on entries
  deferrable initially deferred for each row execute function check_balanced();

-- one balanced pair: account side and its counter side
create function add_pair(t uuid, acc uuid, nom text, cur char(3), amt bigint)
returns void language sql as $$
  insert into entries (txn_id, account_id, nominal, currency, amount)
  values (t, acc, null, cur, amt), (t, null, nom, cur, -amt);
$$;

create function create_account(p_id uuid, p_name text, p_type text, p_currency text,
  p_opening bigint, p_date date)
returns uuid language plpgsql security definer set search_path = public as $$
declare t uuid;
begin
  insert into accounts (id, user_id, name, type, currency)
  values (p_id, auth.uid(), p_name, p_type, upper(p_currency))
  on conflict (id) do nothing;
  if not found then
    perform 1 from accounts where id = p_id and user_id = auth.uid();
    if not found then raise exception 'account id unavailable'; end if;
    return p_id;
  end if;
  if p_opening <> 0 then
    insert into transactions (user_id, key, kind, occurred_on)
    values (auth.uid(), p_id, 'opening', p_date) returning id into t;
    perform add_pair(t, p_id, 'equity', upper(p_currency), p_opening);
  end if;
  return p_id;
end $$;

create function post_transaction(p_key uuid, p_kind text, p_account uuid, p_amount bigint,
  p_date date, p_category uuid default null, p_note text default null,
  p_to_account uuid default null, p_to_amount bigint default null,
  p_fee bigint default 0, p_refund_of uuid default null)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  a accounts; b accounts; o transactions; t uuid;
  req jsonb := jsonb_build_array(p_kind, p_account, p_amount, p_date, p_category,
    p_note, p_to_account, p_to_amount, p_fee, p_refund_of);
  spent bigint; refunded bigint;
begin
  if p_kind not in ('income','expense','transfer','refund','adjustment')
     or p_amount = 0 or (p_kind <> 'adjustment' and p_amount < 0)
     or coalesce(p_fee, 0) < 0 or (p_kind <> 'transfer' and coalesce(p_fee, 0) <> 0)
  then raise exception 'invalid request'; end if;

  insert into transactions (user_id, key, kind, occurred_on, category_id, note, refund_of, request)
  values (auth.uid(), p_key, p_kind, p_date, p_category, p_note, p_refund_of, req)
  on conflict (user_id, key) do nothing returning id into t;
  if t is null then -- retry of the same request
    select * into o from transactions where user_id = auth.uid() and key = p_key;
    if o.request is distinct from req then raise exception 'key reused'; end if;
    return o.id;
  end if;

  select * into a from accounts
   where id = p_account and user_id = auth.uid() and archived_at is null;
  if not found then raise exception 'account unavailable'; end if;
  if p_category is not null and not exists (select 1 from categories
      where id = p_category and coalesce(user_id, auth.uid()) = auth.uid()
      and kind = case when p_kind = 'income' then 'income' else 'expense' end)
  then raise exception 'invalid category'; end if;

  if p_refund_of is not null then
    select * into o from transactions where id = p_refund_of
      and user_id = auth.uid() and kind = 'expense' for update;
    if p_kind <> 'refund' or o.id is null
       or exists (select 1 from transactions where reverses = o.id)
    then raise exception 'invalid refund'; end if;
    select sum(amount) into spent from entries
     where txn_id = o.id and nominal = 'expense' and currency = a.currency;
    select coalesce(-sum(e.amount), 0) into refunded
      from transactions r join entries e on e.txn_id = r.id and e.nominal = 'expense'
     where r.refund_of = o.id and r.id <> t
       and not exists (select 1 from transactions v where v.reverses = r.id);
    if spent is null or refunded + p_amount > spent then
      raise exception 'refund exceeds expense or wrong currency';
    end if;
    update transactions set category_id = o.category_id where id = t;
  end if;

  if p_kind = 'transfer' then
    select * into b from accounts
     where id = p_to_account and user_id = auth.uid() and archived_at is null;
    if b.id is null or b.id = a.id then raise exception 'invalid destination'; end if;
    if a.currency = b.currency then
      if coalesce(p_to_amount, p_amount) <> p_amount then raise exception 'amounts differ'; end if;
      insert into entries (txn_id, account_id, currency, amount)
      values (t, a.id, a.currency, -p_amount), (t, b.id, b.currency, p_amount);
    else
      if coalesce(p_to_amount, 0) <= 0 then raise exception 'received amount required'; end if;
      perform add_pair(t, a.id, 'fx', a.currency, -p_amount);
      perform add_pair(t, b.id, 'fx', b.currency, p_to_amount);
    end if;
    if p_fee > 0 then perform add_pair(t, a.id, 'fee', a.currency, -p_fee); end if;
  else
    perform add_pair(t, a.id,
      case p_kind when 'income' then 'income' when 'adjustment' then 'equity' else 'expense' end,
      a.currency, case when p_kind = 'expense' then -p_amount else p_amount end);
  end if;
  return t;
end $$;

create function reverse_transaction(p_key uuid, p_txn uuid)
returns uuid language plpgsql security definer set search_path = public as $$
declare o transactions; t uuid;
begin
  select * into o from transactions where id = p_txn and user_id = auth.uid() for update;
  if o.id is null or o.kind = 'reversal' then raise exception 'cannot reverse'; end if;
  select id into t from transactions where reverses = o.id;
  if t is not null then return t; end if;
  if exists (select 1 from transactions r where r.refund_of = o.id
      and not exists (select 1 from transactions v where v.reverses = r.id))
  then raise exception 'reverse its refunds first'; end if;
  insert into transactions (user_id, key, kind, occurred_on, category_id, reverses)
  values (auth.uid(), p_key, 'reversal', o.occurred_on, o.category_id, o.id) returning id into t;
  insert into entries (txn_id, account_id, nominal, currency, amount)
  select t, account_id, nominal, currency, -amount from entries where txn_id = o.id;
  return t;
end $$;

-- security: clients read their own rows; ledger writes go only through the functions
alter table accounts enable row level security;
alter table categories enable row level security;
alter table transactions enable row level security;
alter table entries enable row level security;
create policy own on accounts for select using (user_id = auth.uid());
create policy edit on accounts for update using (user_id = auth.uid());
create policy own on transactions for select using (user_id = auth.uid());
create policy own on entries for select using (exists
  (select 1 from transactions t where t.id = txn_id and t.user_id = auth.uid()));
create policy see on categories for select using (user_id is null or user_id = auth.uid());
create policy add on categories for insert with check (user_id = auth.uid());
revoke insert, update, delete on accounts, transactions, entries from anon, authenticated;
grant update (name, archived_at) on accounts to authenticated;
revoke execute on all functions in schema public from public, anon, authenticated;
grant execute on function create_account, post_transaction, reverse_transaction to authenticated;

create view account_balances with (security_invoker = true) as
  select a.*, coalesce(sum(e.amount), 0)::bigint as balance
  from accounts a left join entries e on e.account_id = a.id group by a.id;
create view monthly_totals with (security_invoker = true) as
  select date_trunc('month', t.occurred_on)::date as month, e.currency,
    coalesce(-sum(e.amount) filter (where e.nominal = 'income'), 0)::bigint as income,
    coalesce(sum(e.amount) filter (where e.nominal in ('expense','fee')), 0)::bigint as expense
  from transactions t join entries e on e.txn_id = t.id group by 1, 2;

insert into categories (user_id, kind, name)
select null::uuid, 'income', unnest(array['Salary','Business income','Freelancing','Investments','Rental income','Gifts','Bonuses','Commissions','Other income'])
union all
select null::uuid, 'expense', unnest(array['Food and groceries','Restaurants','Transportation','Fuel','Housing and rent','Electricity and water','Internet and telephone','Healthcare','Education','Shopping','Clothing','Entertainment','Travel','Subscriptions','Family expenses','Personal care','Insurance','Taxes','Other expenses']);
