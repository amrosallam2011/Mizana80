insert into auth.users(id) values ('11111111-1111-1111-1111-111111111111'),('22222222-2222-2222-2222-222222222222') on conflict do nothing;
set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false) \gset
do $$
declare a uuid := gen_random_uuid(); k uuid := gen_random_uuid(); t uuid; ok boolean;
begin
  perform create_account(a,'Bank','bank','USD',10000,current_date);
  t := post_transaction(k,'expense',a,900,current_date,null,'coffee');
  perform set_details(k, '  Blue Bottle ', 'card', null);      -- by key, as the offline queue does
  perform set_details(k, 'Blue Bottle', 'card', null);          -- same values: no new audit row
  assert (select merchant from history where id=t limit 1)='Blue Bottle' and (select payment_method from history where id=t limit 1)='card', 'history shows details';
  assert (select count(*) from transaction_audit where txn_id=t and new_values ? 'merchant')=1, 'one audit row';
  t := post_transaction(gen_random_uuid(),'income',a,5000,current_date,null,null);
  perform set_details(t, null, null, 'Acme Corp');
  assert (select source from history where id=t limit 1)='Acme Corp', 'income source';
  ok := false; begin perform set_details(t, null, 'bitcoin', null); exception when others then ok := sqlerrm='invalid payment method'; end;
  assert ok, 'unknown payment method rejected';
  ok := false; begin perform set_details(t, repeat('x',81), null, null); exception when others then ok := true; end;
  assert ok, 'overlong merchant rejected';
  perform set_config('request.jwt.claim.sub','22222222-2222-2222-2222-222222222222',false);
  perform set_details(t, 'hijack', 'cash', 'hijack');
  perform set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false);
  assert (select source from history where id=t limit 1)='Acme Corp', 'another user changed nothing';
  raise notice 'DETAILS CHECKS PASSED';
end $$;
