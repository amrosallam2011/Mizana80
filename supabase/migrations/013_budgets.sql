create table budgets (
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  category_id uuid not null references categories on delete cascade,
  currency char(3) not null,
  monthly_limit bigint not null check (monthly_limit > 0), -- minor units
  primary key (user_id, category_id, currency)
);
alter table budgets enable row level security;
create policy own on budgets for all using (user_id = auth.uid()) with check (
  user_id = auth.uid() and exists (select 1 from categories c
    where c.id = category_id and coalesce(c.user_id, auth.uid()) = auth.uid()));
