set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false) \gset
do $$
declare bank uuid; m uuid; t uuid; k uuid := gen_random_uuid(); base bigint; ok boolean;
begin
  select id into bank from accounts where name='Bank';
  insert into members(name) values ('Sara') returning id into m;
  select coalesce(sum(expense),0) into base from period_totals(current_date-1,current_date+1,null,null,null) where currency='USD';
  t := post_transaction(k,'expense',bank,1234,current_date,null,'school');
  perform set_member(k, m, true);          -- by request key, as the offline queue does
  perform set_member(k, m, true);          -- repeat: no second audit row
  assert (select member from history where id=t limit 1)='Sara' and (select shared from history where id=t limit 1), 'history shows member and shared';
  assert (select expense from period_totals(current_date-1,current_date+1,null,null,m) where currency='USD')=1234, 'member filter';
  assert (select coalesce(sum(expense),0) from period_totals(current_date-1,current_date+1,null,null,null) where currency='USD')=base+1234, 'unfiltered total';
  assert (select count(*) from transaction_audit where txn_id=t and new_values ? 'member')=1, 'one audit row';
  perform set_config('request.jwt.claim.sub','22222222-2222-2222-2222-222222222222',false);
  perform set_member(t, null, false);      -- user 2 targets user 1's entry: must change nothing
  ok := false; begin perform set_member(gen_random_uuid(), m, false); exception when others then ok := true; end;
  assert (select count(*) from members)=0, 'members are private';
  perform set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false);
  assert (select member from history where id=t limit 1)='Sara' and (select shared from history where id=t limit 1), 'other user changed nothing';
  delete from members where id=m;
  assert (select member_id from transactions where id=t) is null, 'deleting a member keeps the entry';
  raise notice 'MEMBER CHECKS PASSED';
end $$;
