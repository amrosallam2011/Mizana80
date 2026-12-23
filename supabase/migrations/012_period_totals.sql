-- Income, expense and spending by category for any date range. Both run under
-- the caller's RLS. The account filter keeps transactions that touch the account
-- (for a transfer fee, the destination account also matches).
create function period_totals(p_from date, p_to date,
  p_account uuid default null, p_category uuid default null)
returns table (currency char(3), income bigint, expense bigint)
language sql stable as $$
  select e.currency,
    coalesce(-sum(e.amount) filter (where e.nominal = 'income'), 0)::bigint,
    coalesce(sum(e.amount) filter (where e.nominal in ('expense', 'fee')), 0)::bigint
  from transactions t
  join entries e on e.txn_id = t.id and e.nominal in ('income', 'expense', 'fee')
  where t.occurred_on between p_from and p_to
    and (p_account is null or exists (select 1 from entries x
         where x.txn_id = t.id and x.account_id = p_account))
    and (p_category is null or coalesce(e.category_id, t.category_id) = p_category)
  group by e.currency;
$$;

create function period_categories(p_from date, p_to date,
  p_account uuid default null, p_category uuid default null)
returns table (currency char(3), category text, total bigint)
language sql stable as $$
  select e.currency, c.name, sum(e.amount)::bigint
  from transactions t
  join entries e on e.txn_id = t.id and e.nominal in ('expense', 'fee')
  left join categories c on c.id = coalesce(e.category_id, t.category_id)
  where t.occurred_on between p_from and p_to
    and (p_account is null or exists (select 1 from entries x
         where x.txn_id = t.id and x.account_id = p_account))
    and (p_category is null or coalesce(e.category_id, t.category_id) = p_category)
  group by e.currency, c.name;
$$;

revoke execute on function period_totals(date, date, uuid, uuid) from public, anon;
revoke execute on function period_categories(date, date, uuid, uuid) from public, anon;
grant execute on function period_totals(date, date, uuid, uuid) to authenticated;
grant execute on function period_categories(date, date, uuid, uuid) to authenticated;
