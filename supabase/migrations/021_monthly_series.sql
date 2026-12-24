-- Income and expense per month for the last p_months months (current month
-- included), optionally limited to transactions touching one account. Runs under
-- the caller's row-level security.
create function monthly_series(p_months int default 12, p_account uuid default null)
returns table (month date, currency char(3), income bigint, expense bigint)
language sql stable as $$
  select date_trunc('month', t.occurred_on)::date, e.currency,
    coalesce(-sum(e.amount) filter (where e.nominal = 'income'), 0)::bigint,
    coalesce(sum(e.amount) filter (where e.nominal in ('expense', 'fee')), 0)::bigint
  from transactions t
  join entries e on e.txn_id = t.id and e.nominal in ('income', 'expense', 'fee')
  where t.occurred_on >= (date_trunc('month', current_date)
          - make_interval(months => least(greatest(p_months, 1), 60) - 1))::date
    and (p_account is null or exists (select 1 from entries x
         where x.txn_id = t.id and x.account_id = p_account))
  group by 1, 2
  order by 1, 2;
$$;
revoke execute on function monthly_series(int, uuid) from public, anon;
grant execute on function monthly_series(int, uuid) to authenticated;
