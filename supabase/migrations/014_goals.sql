-- A goal tracks the full balance of one account against a target, so moving
-- money into a savings account is a transfer (never an expense) and counts as
-- progress. Use a dedicated account per goal.
create table goals (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null check (length(btrim(name)) between 1 and 80),
  account_id uuid not null references accounts on delete cascade,
  target bigint not null check (target > 0), -- minor units, account currency
  due_on date,
  created_at timestamptz not null default now()
);
alter table goals enable row level security;
create policy own on goals for all using (user_id = auth.uid()) with check (
  user_id = auth.uid() and exists (select 1 from accounts a
    where a.id = account_id and a.user_id = auth.uid()));
