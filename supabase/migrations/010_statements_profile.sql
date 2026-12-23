-- Balance of an account at the start of a day (runs under the caller's RLS).
create function account_opening(p_account uuid, p_from date) returns bigint
language sql stable as $$
  select coalesce(sum(e.amount), 0)::bigint
  from entries e join transactions t on t.id = e.txn_id
  where e.account_id = p_account and t.occurred_on < p_from;
$$;
revoke execute on function account_opening(uuid, date) from public, anon;
grant execute on function account_opening(uuid, date) to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', false, 1048576, array['image/jpeg'])
on conflict (id) do nothing;
create policy avatars_read on storage.objects for select to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy avatars_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);
create policy avatars_update on storage.objects for update to authenticated
  using (bucket_id = 'avatars' and (storage.foldername(name))[1] = auth.uid()::text);

-- "Due" now follows the user's time zone (profile setting, default UTC).
create or replace function run_recurring() returns int
language plpgsql security definer set search_path = public as $$
declare
  r recurring_rules; d date; n int := 0;
  tz text := coalesce((select name from pg_timezone_names
    where name = auth.jwt() -> 'user_metadata' ->> 'timezone' limit 1), 'UTC');
  today date := (now() at time zone tz)::date;
begin
  for r in select * from recurring_rules where user_id = auth.uid() and active for update loop
    loop
      d := case r.every
        when 'week' then r.start_on + r.done * 7
        when 'month' then (r.start_on + make_interval(months => r.done))::date
        else (r.start_on + make_interval(years => r.done))::date end;
      exit when d > today or n >= 500;
      begin
        perform post_transaction(md5(r.id::text || d::text)::uuid, r.kind, r.account_id,
          r.amount, d, r.category_id, r.note);
      exception when others then
        update recurring_rules set active = false, last_error = sqlerrm where id = r.id;
        exit;
      end;
      r.done := r.done + 1;
      n := n + 1;
      update recurring_rules set done = r.done where id = r.id;
    end loop;
  end loop;
  return n;
end $$;
