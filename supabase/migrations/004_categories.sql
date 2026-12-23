drop policy add on categories;
create policy add on categories for insert with check (
  user_id = auth.uid() and (categories.parent_id is null or exists (
    select 1 from categories p where p.id = categories.parent_id
      and (p.user_id is null or p.user_id = auth.uid()))));
create unique index categories_unique on categories (
  coalesce(user_id, '00000000-0000-0000-0000-000000000000'::uuid), kind, lower(name),
  coalesce(parent_id, '00000000-0000-0000-0000-000000000000'::uuid));
