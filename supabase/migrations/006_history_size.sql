create or replace view history with (security_invoker = true) as
select t.id, t.kind, t.occurred_on, t.created_at, t.note, c.name as category,
  exists (select 1 from transactions r where r.reverses = t.id) as reversed,
  a.id as account_id, a.name as account, a.currency, sum(e.amount)::bigint as amount,
  t.category_id, abs(sum(e.amount))::bigint as size
from transactions t
join entries e on e.txn_id = t.id
join accounts a on a.id = e.account_id
left join categories c on c.id = t.category_id
group by t.id, c.name, a.id;
