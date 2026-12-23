insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('receipts', 'receipts', false, 5242880, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

-- Files live at <user id>/<random>.jpg; users only touch their own folder.
create policy receipts_read on storage.objects for select to authenticated
  using (bucket_id = 'receipts' and (storage.foldername(name))[1] = auth.uid()::text);
create policy receipts_write on storage.objects for insert to authenticated
  with check (bucket_id = 'receipts' and (storage.foldername(name))[1] = auth.uid()::text);
create policy receipts_delete on storage.objects for delete to authenticated
  using (bucket_id = 'receipts' and (storage.foldername(name))[1] = auth.uid()::text);

create table attachments (
  id uuid primary key default gen_random_uuid(),
  txn_id uuid not null references transactions on delete cascade,
  user_id uuid not null default auth.uid() references auth.users on delete cascade,
  path text not null unique,
  created_at timestamptz not null default now()
);
create index on attachments (txn_id);
alter table attachments enable row level security;
create policy own_read on attachments for select using (user_id = auth.uid());
create policy own_delete on attachments for delete using (user_id = auth.uid());
create policy own_add on attachments for insert with check (
  user_id = auth.uid()
  and path like auth.uid()::text || '/%'
  and exists (select 1 from transactions t where t.id = txn_id and t.user_id = auth.uid()));
revoke update on attachments from anon, authenticated;
