-- Household members are labels owned by one login (e.g. "Dad", "Sara"), not
-- separate users. Entries can be tagged with a member and marked shared.
create table members (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  name text not null check (length(btrim(name)) between 1 and 40),
  unique (user_id, name)
);
alter table members enable row level security;
create policy own on members for all
  using (user_id = auth.uid()) with check (user_id = auth.uid());

alter table transactions add column member_id uuid references members on delete set null;
alter table transactions add column shared boolean not null default false;

-- p_ref is a transaction id or the key it was posted with (see set_tags).
create function set_member(p_ref uuid, p_member uuid, p_shared boolean) returns void
language plpgsql security definer set search_path = public as $$
declare o transactions; old_name text; new_name text;
begin
  select * into o from transactions
   where user_id = auth.uid() and (id = p_ref or key = p_ref) for update;
  if o.id is null then return; end if;
  if p_member is not null then
    select name into new_name from members where id = p_member and user_id = auth.uid();
    if new_name is null then raise exception 'unknown member'; end if;
  end if;
  if o.member_id is distinct from p_member or o.shared is distinct from p_shared then
    select name into old_name from members where id = o.member_id;
    insert into transaction_audit (txn_id, user_id, old_values, new_values)
    values (o.id, auth.uid(),
      jsonb_build_object('member', old_name, 'shared', o.shared),
      jsonb_build_object('member', new_name, 'shared', p_shared));
    update transactions set member_id = p_member, shared = p_shared where id = o.id;
  end if;
end $$;
revoke execute on function set_member(uuid, uuid, boolean) from public, anon;
grant execute on function set_member(uuid, uuid, boolean) to authenticated;

create or replace view history with (security_invoker = true) as
select t.id, t.kind, t.occurred_on, t.created_at, t.note, c.name as category,
  exists (select 1 from transactions r where r.reverses = t.id) as reversed,
  a.id as account_id, a.name as account, a.currency, sum(e.amount)::bigint as amount,
  t.category_id, abs(sum(e.amount))::bigint as size, t.tags,
  t.member_id, m.name as member, t.shared
from transactions t
join entries e on e.txn_id = t.id
join accounts a on a.id = e.account_id
left join categories c on c.id = t.category_id
left join members m on m.id = t.member_id
group by t.id, c.name, a.id, m.id;

-- Range totals gain a member filter (the old 4-argument versions are replaced).
drop function period_totals(date, date, uuid, uuid);
drop function period_categories(date, date, uuid, uuid);

create function period_totals(p_from date, p_to date, p_account uuid default null,
  p_category uuid default null, p_member uuid default null)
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
    and (p_member is null or t.member_id = p_member)
  group by e.currency;
$$;

create function period_categories(p_from date, p_to date, p_account uuid default null,
  p_category uuid default null, p_member uuid default null)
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
    and (p_member is null or t.member_id = p_member)
  group by e.currency, c.name;
$$;

revoke execute on function period_totals(date, date, uuid, uuid, uuid) from public, anon;
revoke execute on function period_categories(date, date, uuid, uuid, uuid) from public, anon;
grant execute on function period_totals(date, date, uuid, uuid, uuid) to authenticated;
grant execute on function period_categories(date, date, uuid, uuid, uuid) to authenticated;
