-- A split is one payment from one account whose expense side is divided across
-- categories. The category lives on each expense entry; reports use
-- coalesce(entry category, transaction category).
alter table entries add column category_id uuid references categories;

create or replace view category_totals with (security_invoker = true) as
select date_trunc('month', t.occurred_on)::date as month, e.currency,
  c.name as category, sum(e.amount)::bigint as total
from transactions t
join entries e on e.txn_id = t.id and e.nominal in ('expense', 'fee')
left join categories c on c.id = coalesce(e.category_id, t.category_id)
group by 1, 2, c.name;

-- p_parts: [{"amount": 1250, "category_id": "<uuid or null>"}, ...] in minor units.
create function post_split(p_key uuid, p_account uuid, p_date date, p_note text, p_parts jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare
  a accounts; o transactions; t uuid; part jsonb; amt bigint; cat uuid; total bigint := 0;
  req jsonb := jsonb_build_array(p_account, p_date, p_note, p_parts);
begin
  if jsonb_typeof(p_parts) <> 'array' or jsonb_array_length(p_parts) not between 2 and 20
  then raise exception 'a split needs 2 to 20 parts'; end if;

  insert into transactions (user_id, key, kind, occurred_on, note, request)
  values (auth.uid(), p_key, 'expense', p_date, p_note, req)
  on conflict (user_id, key) do nothing returning id into t;
  if t is null then -- retry of the same request
    select * into o from transactions where user_id = auth.uid() and key = p_key;
    if o.request is distinct from req then raise exception 'key reused'; end if;
    return o.id;
  end if;

  select * into a from accounts
   where id = p_account and user_id = auth.uid() and archived_at is null;
  if not found then raise exception 'account unavailable'; end if;

  for part in select * from jsonb_array_elements(p_parts) loop
    amt := (part ->> 'amount')::bigint;
    cat := nullif(part ->> 'category_id', '')::uuid;
    if amt is null or amt <= 0 then raise exception 'invalid part'; end if;
    if cat is not null and not exists (select 1 from categories
        where id = cat and coalesce(user_id, auth.uid()) = auth.uid() and kind = 'expense')
    then raise exception 'invalid category'; end if;
    insert into entries (txn_id, nominal, currency, amount, category_id)
    values (t, 'expense', a.currency, amt, cat);
    total := total + amt;
  end loop;
  insert into entries (txn_id, account_id, currency, amount)
  values (t, a.id, a.currency, -total);
  return t;
end $$;
revoke execute on function post_split(uuid, uuid, date, text, jsonb) from public, anon;
grant execute on function post_split(uuid, uuid, date, text, jsonb) to authenticated;
