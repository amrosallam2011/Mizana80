-- Amounts and accounts stay immutable (fix them by reversing and re-entering).
-- Category, note and date can be corrected; every change is logged.
create table transaction_audit (
  id bigint generated always as identity primary key,
  txn_id uuid not null references transactions on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  changed_at timestamptz not null default now(),
  old_values jsonb not null,
  new_values jsonb not null
);
alter table transaction_audit enable row level security;
create policy own on transaction_audit for select using (user_id = auth.uid());
revoke insert, update, delete on transaction_audit from anon, authenticated;

create function edit_transaction(p_txn uuid, p_category uuid, p_note text, p_date date)
returns void language plpgsql security definer set search_path = public as $$
declare o transactions; cat uuid := p_category;
begin
  select * into o from transactions where id = p_txn and user_id = auth.uid() for update;
  if o.id is null or o.kind not in ('income', 'expense', 'transfer', 'refund')
     or exists (select 1 from transactions where reverses = o.id)
  then raise exception 'cannot edit'; end if;
  if o.kind in ('transfer', 'refund') then cat := o.category_id; end if;
  if cat is not null and not exists (select 1 from categories
      where id = cat and coalesce(user_id, auth.uid()) = auth.uid()
      and kind = case when o.kind = 'income' then 'income' else 'expense' end)
  then raise exception 'invalid category'; end if;
  insert into transaction_audit (txn_id, user_id, old_values, new_values)
  values (o.id, auth.uid(),
    jsonb_build_object('category_id', o.category_id, 'note', o.note, 'occurred_on', o.occurred_on),
    jsonb_build_object('category_id', cat, 'note', p_note, 'occurred_on', p_date));
  update transactions set category_id = cat, note = p_note, occurred_on = p_date where id = o.id;
  -- refunds inherit their expense's category, so they move with it
  if o.kind = 'expense' then
    update transactions set category_id = cat where refund_of = o.id;
  end if;
end $$;
revoke execute on function edit_transaction(uuid, uuid, text, date) from public, anon;
grant execute on function edit_transaction(uuid, uuid, text, date) to authenticated;

create or replace view history with (security_invoker = true) as
select t.id, t.kind, t.occurred_on, t.created_at, t.note, c.name as category,
  exists (select 1 from transactions r where r.reverses = t.id) as reversed,
  a.id as account_id, a.name as account, a.currency, sum(e.amount)::bigint as amount,
  t.category_id
from transactions t
join entries e on e.txn_id = t.id
join accounts a on a.id = e.account_id
left join categories c on c.id = t.category_id
group by t.id, c.name, a.id;
