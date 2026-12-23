-- Loans are liabilities: the balance is negative while money is owed. A payment
-- is a transfer into the loan (principal) plus an interest expense on the payer.
alter table accounts drop constraint accounts_type_check;
alter table accounts add constraint accounts_type_check check (type in
  ('cash','bank','savings','credit_card','debit_card','digital_wallet','investment','loan','custom'));
