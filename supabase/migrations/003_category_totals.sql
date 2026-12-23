create view category_totals with (security_invoker = true) as
select date_trunc('month', t.occurred_on)::date as month, e.currency,
  c.name as category, sum(e.amount)::bigint as total
from transactions t
join entries e on e.txn_id = t.id and e.nominal in ('expense', 'fee')
left join categories c on c.id = t.category_id
group by 1, 2, c.name;
