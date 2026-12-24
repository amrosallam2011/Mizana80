insert into auth.users(id) values ('11111111-1111-1111-1111-111111111111'),('22222222-2222-2222-2222-222222222222') on conflict do nothing;
set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false) \gset
do $$
declare a uuid := gen_random_uuid(); ok boolean;
begin
  perform create_account(a,'Trip fund','savings','USD',0,current_date);
  update accounts set description='Summer', color=4279183930, icon='travel' where id=a;
  assert (select icon from account_balances where id=a)='travel' and (select color from account_balances where id=a)=4279183930, 'details saved and visible in the view';
  ok := false; begin update accounts set icon='skull' where id=a; exception when check_violation then ok := true; end;
  assert ok, 'unknown icon rejected';
  ok := false; begin update accounts set currency='EUR' where id=a; exception when insufficient_privilege then ok := true; end;
  assert ok, 'currency stays locked';
  ok := false; begin update accounts set description=repeat('x',201) where id=a; exception when check_violation then ok := true; end;
  assert ok, 'description length limited';
  perform set_config('request.jwt.claim.sub','22222222-2222-2222-2222-222222222222',false);
  update accounts set description='hijack' where id=a;
  perform set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false);
  assert (select description from accounts where id=a)='Summer', 'another user cannot edit it';
  raise notice 'ACCOUNT DETAILS CHECKS PASSED';
end $$;
