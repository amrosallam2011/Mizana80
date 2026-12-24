insert into auth.users(id) values ('44444444-4444-4444-4444-444444444444'),('55555555-5555-5555-5555-555555555555') on conflict do nothing;
set role authenticated;
select set_config('request.jwt.claim.sub','44444444-4444-4444-4444-444444444444',false) \gset
do $$
declare a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); this_m date := date_trunc('month', current_date)::date; prev_m date; old_m date;
begin
  prev_m := (this_m - interval '1 month')::date; old_m := (this_m - interval '13 months')::date;
  perform create_account(a,'Bank','bank','USD',0,this_m);
  perform create_account(b,'Other','bank','USD',0,this_m);
  perform post_transaction(gen_random_uuid(),'income',a,100000,this_m);
  perform post_transaction(gen_random_uuid(),'expense',a,30000,this_m);
  perform post_transaction(gen_random_uuid(),'expense',a,20000,prev_m);
  perform post_transaction(gen_random_uuid(),'expense',b,7000,prev_m);
  perform post_transaction(gen_random_uuid(),'expense',a,9999,old_m);   -- outside the 12-month window
  perform post_transaction(gen_random_uuid(),'transfer',a,5000,this_m,null,null,b,null,200); -- fee counts, transfer does not
  assert (select income from monthly_series(12) where month=this_m and currency='USD')=100000, 'this month income';
  assert (select expense from monthly_series(12) where month=this_m and currency='USD')=30200, 'this month expense incl. fee only';
  assert (select expense from monthly_series(12) where month=prev_m and currency='USD')=27000, 'last month expense across accounts';
  assert not exists (select 1 from monthly_series(12) where month=old_m), '13 months ago excluded';
  assert exists (select 1 from monthly_series(14) where month=old_m), '14-month window includes it';
  assert (select expense from monthly_series(12, b) where month=prev_m and currency='USD')=7000, 'account filter';
  assert (select count(*) from monthly_series(1))=1, 'p_months=1 is this month only';
  perform set_config('request.jwt.claim.sub','55555555-5555-5555-5555-555555555555',false);
  assert (select count(*) from monthly_series(12))=0, 'other user sees no series';
  raise notice 'SERIES CHECKS PASSED';
end $$;
