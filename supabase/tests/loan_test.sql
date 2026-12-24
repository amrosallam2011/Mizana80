set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false) \gset
do $$
declare bank uuid; loan uuid := gen_random_uuid(); before_exp bigint; before_bank bigint;
begin
  select id into bank from accounts where name='Bank';
  select coalesce(sum(expense),0) into before_exp from period_totals(current_date-1,current_date+1) where currency='USD';
  select balance into before_bank from account_balances where id=bank;
  perform create_account(loan,'Car loan','loan','USD',-500000,current_date);
  assert (select balance from account_balances where id=loan)=-500000, 'loan starts as debt';
  -- payment: 100000 principal + 5000 interest
  perform post_transaction(gen_random_uuid(),'transfer',bank,100000,current_date,null,null,loan,null,5000);
  assert (select balance from account_balances where id=loan)=-400000, 'principal reduces the debt';
  assert (select balance from account_balances where id=bank)=before_bank-105000, 'bank pays principal plus interest';
  assert (select coalesce(sum(expense),0) from period_totals(current_date-1,current_date+1) where currency='USD')=before_exp+5000, 'only interest is an expense';
  raise notice 'LOAN CHECKS PASSED';
end $$;
