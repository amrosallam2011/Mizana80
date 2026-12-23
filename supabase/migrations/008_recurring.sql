create table recurring_rules (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  kind text not null check (kind in ('income', 'expense')),
  account_id uuid not null references accounts on delete cascade,
  amount bigint not null check (amount > 0),
  category_id uuid references categories,
  note text,
  every text not null check (every in ('week', 'month', 'year')),
  start_on date not null,
  done int not null default 0, -- occurrences already posted
  active boolean not null default true,
  last_error text
);
alter table recurring_rules enable row level security;
create policy own on recurring_rules for all
  using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Posts every occurrence that is due. Each one uses a key derived from the rule
-- and its date, so running this twice, or from two devices, never double-posts.
-- Dates come from start_on, so a rule starting on the 31st returns to the 31st.
create function run_recurring() returns int
language plpgsql security definer set search_path = public as $$
declare r recurring_rules; d date; n int := 0;
begin
  for r in select * from recurring_rules where user_id = auth.uid() and active for update loop
    loop
      d := case r.every
        when 'week' then r.start_on + r.done * 7
        when 'month' then (r.start_on + make_interval(months => r.done))::date
        else (r.start_on + make_interval(years => r.done))::date end;
      exit when d > current_date or n >= 500;
      begin
        perform post_transaction(md5(r.id::text || d::text)::uuid, r.kind, r.account_id,
          r.amount, d, r.category_id, r.note);
      exception when others then
        update recurring_rules set active = false, last_error = sqlerrm where id = r.id;
        exit;
      end;
      r.done := r.done + 1;
      n := n + 1;
      update recurring_rules set done = r.done where id = r.id;
    end loop;
  end loop;
  return n;
end $$;
revoke execute on function run_recurring() from public, anon;
grant execute on function run_recurring() to authenticated;
