-- "a.*" is expanded when a view is created, so the household column added in
-- 017 needs the view to be recreated (a plain replace can't insert a column).
drop view account_balances;
create view account_balances with (security_invoker = true) as
  select a.*, coalesce(sum(e.amount), 0)::bigint as balance
  from accounts a left join entries e on e.account_id = a.id group by a.id;
