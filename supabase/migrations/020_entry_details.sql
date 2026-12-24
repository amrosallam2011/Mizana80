alter table transactions
  add column merchant text check (length(merchant) <= 80),
  add column payment_method text check (payment_method in
    ('cash', 'card', 'bank_transfer', 'digital_wallet', 'other')),
  add column source text check (length(source) <= 80); -- income source

-- p_ref is a transaction id or the key it was posted with (see set_tags).
create function set_details(p_ref uuid, p_merchant text, p_method text, p_source text)
returns void language plpgsql security definer set search_path = public as $$
declare o transactions; m text := nullif(btrim(p_merchant), ''); s text := nullif(btrim(p_source), '');
begin
  select * into o from transactions
   where user_id = auth.uid() and (id = p_ref or key = p_ref) for update;
  if o.id is null then return; end if;
  if length(m) > 80 or length(s) > 80 then raise exception 'too long'; end if;
  if p_method is not null and p_method not in ('cash','card','bank_transfer','digital_wallet','other')
  then raise exception 'invalid payment method'; end if;
  if o.merchant is distinct from m or o.payment_method is distinct from p_method
     or o.source is distinct from s then
    insert into transaction_audit (txn_id, user_id, old_values, new_values)
    values (o.id, auth.uid(),
      jsonb_build_object('merchant', o.merchant, 'payment_method', o.payment_method, 'source', o.source),
      jsonb_build_object('merchant', m, 'payment_method', p_method, 'source', s));
    update transactions set merchant = m, payment_method = p_method, source = s where id = o.id;
  end if;
end $$;
revoke execute on function set_details(uuid, text, text, text) from public, anon;
grant execute on function set_details(uuid, text, text, text) to authenticated;

create or replace view history with (security_invoker = true) as
select t.id, t.kind, t.occurred_on, t.created_at, t.note, c.name as category,
  exists (select 1 from transactions r where r.reverses = t.id) as reversed,
  a.id as account_id, a.name as account, a.currency, sum(e.amount)::bigint as amount,
  t.category_id, abs(sum(e.amount))::bigint as size, t.tags,
  t.member_id, m.name as member, t.shared,
  t.merchant, t.payment_method, t.source
from transactions t
join entries e on e.txn_id = t.id
join accounts a on a.id = e.account_id
left join categories c on c.id = t.category_id
left join members m on m.id = t.member_id
group by t.id, c.name, a.id, m.id;
