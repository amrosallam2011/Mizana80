alter table transactions add column tags text[] not null default '{}';

-- p_ref is a transaction id or the request key it was posted with, so a tag
-- update can be queued right behind its (possibly still offline) post.
create function set_tags(p_ref uuid, p_tags text[]) returns void
language plpgsql security definer set search_path = public as $$
declare o transactions; clean text[];
begin
  select * into o from transactions
   where user_id = auth.uid() and (id = p_ref or key = p_ref) for update;
  if o.id is null then return; end if;
  select coalesce(array_agg(distinct t), '{}') into clean
    from (select lower(left(btrim(x), 30)) as t from unnest(p_tags) x) s where t <> '';
  if cardinality(clean) > 10 then raise exception 'too many tags'; end if;
  if clean is distinct from o.tags then
    insert into transaction_audit (txn_id, user_id, old_values, new_values)
    values (o.id, auth.uid(), jsonb_build_object('tags', o.tags), jsonb_build_object('tags', clean));
    update transactions set tags = clean where id = o.id;
  end if;
end $$;
revoke execute on function set_tags(uuid, text[]) from public, anon;
grant execute on function set_tags(uuid, text[]) to authenticated;

create or replace view history with (security_invoker = true) as
select t.id, t.kind, t.occurred_on, t.created_at, t.note, c.name as category,
  exists (select 1 from transactions r where r.reverses = t.id) as reversed,
  a.id as account_id, a.name as account, a.currency, sum(e.amount)::bigint as amount,
  t.category_id, abs(sum(e.amount))::bigint as size, t.tags
from transactions t
join entries e on e.txn_id = t.id
join accounts a on a.id = e.account_id
left join categories c on c.id = t.category_id
group by t.id, c.name, a.id;
