alter table accounts
  add column description text check (length(description) <= 200),
  add column color bigint check (color between 0 and 4294967295), -- ARGB
  add column icon text check (icon in
    ('wallet', 'bank', 'savings', 'card', 'home', 'car', 'travel', 'gift'));
-- Presentation only; money columns (currency, type, balances) stay locked.
grant update (description, color, icon) on accounts to authenticated;

-- Recreated so the view picks up the new columns ("a.*" expands at creation).
drop view account_balances;
create view account_balances with (security_invoker = true) as
  select a.*, coalesce(sum(e.amount), 0)::bigint as balance
  from accounts a left join entries e on e.account_id = a.id group by a.id;
