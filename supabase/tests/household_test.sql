insert into auth.users(id, raw_user_meta_data) values
  ('11111111-1111-1111-1111-111111111111','{"display_name":"Ana"}'),
  ('22222222-2222-2222-2222-222222222222','{"display_name":"Ben"}'),
  ('33333333-3333-3333-3333-333333333333','{"display_name":"Outsider"}')
on conflict (id) do update set raw_user_meta_data = excluded.raw_user_meta_data;
set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false) \gset
do $$
declare h uuid; acc uuid := gen_random_uuid(); mine uuid := gen_random_uuid(); code text; t uuid; ok boolean; bal bigint;
begin
  h := create_household('Home');
  perform create_account(acc,'Joint','bank','USD',100000,current_date);
  perform create_account(mine,'Ana private','bank','USD',5000,current_date);
  perform share_account(acc, h);
  code := create_invite(h);
  assert length(code)=12, 'invite code';
  perform set_config('app.h', h::text, false); perform set_config('app.acc', acc::text, false);
  perform set_config('app.mine', mine::text, false); perform set_config('app.code', code, false);
end $$;

-- Ben (outsider until he joins)
select set_config('request.jwt.claim.sub','22222222-2222-2222-2222-222222222222',false) \gset
do $$
declare acc uuid := current_setting('app.acc')::uuid; mine uuid := current_setting('app.mine')::uuid; ok boolean; t uuid;
begin
  assert (select count(*) from accounts)=0, 'before joining Ben sees no accounts';
  ok := false; begin perform join_household('wrongcode0000'); exception when others then ok := sqlerrm='invalid invite'; end;
  assert ok, 'bad code rejected';
  perform join_household(current_setting('app.code'));
  ok := false; begin perform join_household(current_setting('app.code')); exception when others then ok := true; end;
  assert ok, 'invite is single use';
  assert (select count(*) from accounts)=1 and (select id from accounts)=acc, 'Ben sees only the shared account';
  assert (select balance from account_balances where id=acc)=100000, 'Ben sees the balance';
  t := post_transaction(gen_random_uuid(),'expense',acc,2500,current_date,null,'groceries by Ben');
  assert (select balance from account_balances where id=acc)=97500, 'Ben can post to the shared account';
  ok := false; begin perform post_transaction(gen_random_uuid(),'expense',mine,100,current_date); exception when others then ok := true; end;
  assert ok, 'Ben cannot post to Ana''s private account';
  update accounts set name='hijack' where id=acc;
  update accounts set archived_at=now() where id=acc;
  ok := false; begin perform share_account(acc, null); exception when others then ok := true; end;
  assert ok, 'Ben cannot unshare';
  assert (select name from accounts where id=acc) is not null, 'still visible';
  assert (select count(*) from household_people(current_setting('app.h')::uuid))=2, 'people list';
  assert (select string_agg(display_name, ',' order by display_name) from household_people(current_setting('app.h')::uuid))='Ana,Ben', 'display names';
  perform set_config('app.t', t::text, false);
end $$;

-- Ana sees Ben's entry, can't reverse it, still owns the account
select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false) \gset
do $$
declare acc uuid := current_setting('app.acc')::uuid; t uuid := current_setting('app.t')::uuid; ok boolean;
begin
  assert (select count(*) from history where id=t)=1, 'Ana sees Ben''s entry';
  assert (select name from accounts where id=acc)='Joint' and (select archived_at from accounts where id=acc) is null, 'Ben changed nothing on the account';
  ok := false; begin perform reverse_transaction(gen_random_uuid(), t); exception when others then ok := true; end;
  assert ok, 'Ana cannot reverse Ben''s entry';
  assert (select expense from period_totals(current_date-1,current_date+1) where currency='USD')>=2500, 'family totals include Ben';
end $$;

-- Outsider sees nothing and cannot post
select set_config('request.jwt.claim.sub','33333333-3333-3333-3333-333333333333',false) \gset
do $$
declare acc uuid := current_setting('app.acc')::uuid; ok boolean;
begin
  assert (select count(*) from accounts)=0 and (select count(*) from entries)=0 and (select count(*) from transactions)=0, 'outsider sees nothing';
  ok := false; begin perform post_transaction(gen_random_uuid(),'expense',acc,100,current_date); exception when others then ok := true; end;
  assert ok, 'outsider cannot post';
  ok := false; begin perform create_invite(current_setting('app.h')::uuid); exception when others then ok := true; end;
  assert ok, 'outsider cannot invite';
end $$;

-- Ana unshares: Ben loses access; Ana keeps the history
select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false) \gset
select share_account(current_setting('app.acc')::uuid, null);
select set_config('request.jwt.claim.sub','22222222-2222-2222-2222-222222222222',false) \gset
do $$ begin
  assert (select count(*) from accounts)=0 and (select count(*) from transactions where user_id <> auth.uid())=0, 'after unsharing Ben loses the account and Ana''s entries (his own posts stay his)';
  assert (select count(*) from transactions)=1, 'Ben still sees the one entry he posted';
  perform leave_household(current_setting('app.h')::uuid);
  raise notice 'HOUSEHOLD CHECKS PASSED';
end $$;
