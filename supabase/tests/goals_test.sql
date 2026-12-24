set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false) \gset
do $$
declare acc uuid; ok boolean;
begin
  select id into acc from accounts where name='Bank';
  insert into goals(name, account_id, target) values ('Holiday', acc, 500000);
  assert (select count(*) from goals)=1, 'own goal visible';
  ok := false; begin insert into goals(name, account_id, target) values ('x', acc, 0); exception when check_violation then ok := true; end;
  assert ok, 'zero target rejected';
  perform set_config('request.jwt.claim.sub','22222222-2222-2222-2222-222222222222',false);
  assert (select count(*) from goals)=0, 'other user sees no goals';
  ok := false; begin insert into goals(name, account_id, target) values ('steal', acc, 100); exception when others then ok := true; end;
  assert ok, 'cannot attach goal to another user''s account';
  raise notice 'GOALS CHECKS PASSED';
end $$;
