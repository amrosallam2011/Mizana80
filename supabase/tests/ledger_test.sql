insert into auth.users(id) values ('11111111-1111-1111-1111-111111111111'),('22222222-2222-2222-2222-222222222222') on conflict do nothing;
set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false);
select set_config('request.jwt.claims','{"user_metadata":{"timezone":"Asia/Singapore"}}',false);
do $$
declare a uuid := gen_random_uuid(); b uuid := gen_random_uuid(); c uuid := gen_random_uuid();
  cat uuid; cat2 uuid; t1 uuid; t2 uuid; k2 uuid := gen_random_uuid(); r uuid; n int; ok boolean;
begin
  select id into cat from categories where name='Restaurants';
  select id into cat2 from categories where name='Fuel';
  perform create_account(a,'Bank','bank','USD',100000,current_date);
  perform create_account(a,'Bank','bank','USD',100000,current_date);  -- retry: no second opening
  perform create_account(b,'Cash','cash','USD',0,current_date);
  perform create_account(c,'Euro','bank','EUR',0,current_date);
  assert (select balance from account_balances where id=a)=100000, 'opening once';

  t1 := post_transaction(gen_random_uuid(),'expense',a,2500,current_date,cat,'lunch');
  t2 := post_transaction(k2,'expense',a,1000,current_date,cat2,null);
  assert post_transaction(k2,'expense',a,1000,current_date,cat2,null)=t2, 'idempotent retry';
  ok := false; begin perform post_transaction(k2,'expense',a,1111,current_date,cat2,null); exception when others then ok := sqlerrm='key reused'; end;
  assert ok, 'same key different payload rejected';
  assert (select balance from account_balances where id=a)=96500, 'after expenses';

  perform post_transaction(gen_random_uuid(),'transfer',a,5000,current_date,null,null,b,null,100);
  assert (select balance from account_balances where id=a)=91400 and (select balance from account_balances where id=b)=5000, 'withdrawal moves money';
  assert (select expense from monthly_totals where currency='USD')=3600, 'withdrawal is not an expense, fee is: '||(select expense from monthly_totals where currency='USD');
  assert (select income from monthly_totals where currency='USD')=0, 'no income from transfer';

  perform post_transaction(gen_random_uuid(),'transfer',a,1000,current_date,null,null,c,900,0);
  assert (select balance from account_balances where id=c)=900, 'fx credit';
  assert coalesce((select income+expense from monthly_totals where currency='EUR'),0)=0, 'fx not in reports';

  perform post_transaction(gen_random_uuid(),'refund',a,500,current_date,null,null,null,null,0,t1);
  ok := false; begin perform post_transaction(gen_random_uuid(),'refund',a,2100,current_date,null,null,null,null,0,t1); exception when others then ok := true; end;
  assert ok, 'over-refund rejected';
  assert (select expense from monthly_totals where currency='USD')=3100, 'refund reduces expense';

  r := reverse_transaction(gen_random_uuid(), t2);
  assert reverse_transaction(gen_random_uuid(), t2)=r, 'reverse idempotent';
  assert (select expense from monthly_totals where currency='USD')=2100, 'reversal nets out';
  ok := false; begin perform reverse_transaction(gen_random_uuid(), t1); exception when others then ok := true; end;
  assert ok, 'cannot reverse expense with live refund';

  perform post_split(gen_random_uuid(),a,current_date,'groceries',
    jsonb_build_array(jsonb_build_object('amount',3000,'category_id',cat),jsonb_build_object('amount',2000,'category_id',null)));
  assert (select balance from account_balances where id=a)=86900, 'split balance: '||(select balance from account_balances where id=a);
  assert (select total from category_totals where category='Restaurants' and currency='USD')=5000, 'restaurants net of refund plus split part';
  assert (select sum(total) from category_totals where currency='USD')=7100, 'split in category totals';
  assert (select count(*) from (select txn_id,currency from entries group by 1,2 having sum(amount)<>0) q)=0, 'ledger balanced';

  perform set_tags(t1, array['Trip','trip',' a ']);
  assert (select tags from transactions where id=t1)='{a,trip}', 'tags normalised';
  perform edit_transaction(t1, cat2, 'new note', current_date);
  assert (select count(*) from transaction_audit where txn_id=t1)=2, 'audit rows';
  assert (select count(*) from history where id=t1)=1, 'history row';

  assert (select expense from period_totals(current_date-30,current_date+2) where currency='USD')=7100, 'period totals';
  assert (select expense from period_totals(current_date-30,current_date+2,a,cat2) where currency='USD')=2000, 'category+account filter follows the edit: '||coalesce((select expense from period_totals(current_date-30,current_date+2,a,cat2) where currency='USD'),-1);
  assert account_opening(a,current_date+1)=86900, 'account opening';

  insert into recurring_rules(kind,account_id,amount,note,every,start_on) values ('expense',a,700,'rent','month',(current_date - interval '2 months')::date);
  n := run_recurring(); assert n=3, 'recurring catch-up '||n;
  assert run_recurring()=0, 'recurring no double post';
  assert (select balance from account_balances where id=a)=84800, 'after recurring';

  insert into budgets(category_id,currency,monthly_limit) values (cat,'USD',50000);
  raise notice 'ALL USER-1 CHECKS PASSED';
end $$;

-- user 2 isolation and write protection
select set_config('request.jwt.claim.sub','22222222-2222-2222-2222-222222222222',false);
do $$
declare ok boolean; acc uuid;
begin
  assert (select count(*) from accounts)=0 and (select count(*) from entries)=0 and (select count(*) from budgets)=0, 'user 2 sees nothing';
  select id into acc from (select set_config('request.jwt.claim.sub','11111111-1111-1111-1111-111111111111',false)) s, lateral (select id from accounts limit 1) x;
  perform set_config('request.jwt.claim.sub','22222222-2222-2222-2222-222222222222',false);
  ok := false; begin perform post_transaction(gen_random_uuid(),'expense',acc,100,current_date); exception when others then ok := true; end;
  assert ok, 'cannot post into another user''s account';
  ok := false; begin insert into entries(txn_id,nominal,currency,amount) values (gen_random_uuid(),'equity','USD',5); exception when others then ok := true; end;
  assert ok, 'direct ledger insert denied';
  ok := false; begin update accounts set currency='EUR'; exception when others then ok := true; end;
  assert ok, 'direct account update of locked columns denied';
  raise notice 'ALL USER-2 CHECKS PASSED';
end $$;
