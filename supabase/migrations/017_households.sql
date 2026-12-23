-- Households let several logins share accounts. Rules:
--  * A shared account is visible to every household member, who can all post to it.
--  * Only the account's owner renames, archives, shares or unshares it.
--  * Each person reverses, edits and refunds only the entries they posted.
--  * Everything else (categories, tags, members, budgets, goals) stays private.
-- Joining is by single-use invite code, so nobody can look up who has an account.

create table households (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 1 and 60),
  created_by uuid not null default auth.uid() references auth.users on delete cascade
);
create table household_members (
  household_id uuid not null references households on delete cascade,
  user_id uuid not null references auth.users on delete cascade,
  role text not null check (role in ('owner', 'member')),
  joined_at timestamptz not null default now(),
  primary key (household_id, user_id)
);
create table household_invites (
  code text primary key,
  household_id uuid not null references households on delete cascade,
  created_by uuid not null references auth.users on delete cascade,
  expires_at timestamptz not null default now() + interval '7 days'
);
alter table households enable row level security;
alter table household_members enable row level security;
alter table household_invites enable row level security; -- no policies: functions only
alter table accounts add column household_id uuid references households on delete set null;

-- Security definer helpers avoid recursive row-level-security checks.
create function in_household(h uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from household_members where household_id = h and user_id = auth.uid());
$$;
create function can_use_account(a uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from accounts where id = a
    and (user_id = auth.uid() or (household_id is not null and in_household(household_id))));
$$;
create function txn_visible(t uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from transactions x where x.id = t and x.user_id = auth.uid())
      or exists (select 1 from entries e where e.txn_id = t and e.account_id is not null
                 and can_use_account(e.account_id));
$$;

create policy see on households for select using (in_household(id));
create policy see on household_members for select using (in_household(household_id));

drop policy own on accounts;
create policy see on accounts for select
  using (user_id = auth.uid() or (household_id is not null and in_household(household_id)));
drop policy own on transactions;
create policy see on transactions for select using (txn_visible(id));
drop policy own on entries;
create policy see on entries for select using (txn_visible(txn_id));

-- Posting to a shared account is allowed for household members.
do $$
declare f text; def text; patched text;
begin
  foreach f in array array[
    'post_transaction(uuid,text,uuid,bigint,date,uuid,text,uuid,bigint,bigint,uuid)',
    'post_split(uuid,uuid,date,text,jsonb)'] loop
    def := pg_get_functiondef(f::regprocedure);
    patched := replace(def, 'user_id = auth.uid() and archived_at is null',
                            'can_use_account(id) and archived_at is null');
    if patched = def then raise exception 'could not patch %', f; end if;
    execute patched;
  end loop;
end $$;

create function create_household(p_name text) returns uuid
language plpgsql security definer set search_path = public as $$
declare h uuid;
begin
  insert into households (name, created_by) values (p_name, auth.uid()) returning id into h;
  insert into household_members values (h, auth.uid(), 'owner');
  return h;
end $$;

create function create_invite(p_household uuid) returns text
language plpgsql security definer set search_path = public as $$
declare c text := substr(replace(gen_random_uuid()::text, '-', ''), 1, 12);
begin
  if not exists (select 1 from household_members
      where household_id = p_household and user_id = auth.uid() and role = 'owner')
  then raise exception 'only the owner can invite'; end if;
  insert into household_invites (code, household_id, created_by) values (c, p_household, auth.uid());
  return c;
end $$;

create function join_household(p_code text) returns uuid
language plpgsql security definer set search_path = public as $$
declare i household_invites;
begin
  delete from household_invites where code = lower(btrim(p_code)) and expires_at > now()
  returning * into i;
  if i.code is null then raise exception 'invalid invite'; end if;
  insert into household_members values (i.household_id, auth.uid(), 'member')
  on conflict do nothing;
  return i.household_id;
end $$;

create function leave_household(p_household uuid) returns void
language plpgsql security definer set search_path = public as $$
declare r text;
begin
  select role into r from household_members where household_id = p_household and user_id = auth.uid();
  if r is null then return; end if;
  if r = 'owner' and exists (select 1 from household_members
      where household_id = p_household and user_id <> auth.uid())
  then raise exception 'owner cannot leave while others remain'; end if;
  delete from household_members where household_id = p_household and user_id = auth.uid();
  if not exists (select 1 from household_members where household_id = p_household) then
    delete from households where id = p_household; -- last one out; shared accounts become private
  end if;
end $$;

-- p_household null makes the account private again.
create function share_account(p_account uuid, p_household uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_household is not null and not in_household(p_household)
  then raise exception 'not a member'; end if;
  update accounts set household_id = p_household where id = p_account and user_id = auth.uid();
  if not found then raise exception 'not your account'; end if;
end $$;

-- Names of people in a household you belong to (display name from their profile).
create function household_people(p_household uuid)
returns table (user_id uuid, display_name text, role text)
language sql stable security definer set search_path = public as $$
  select m.user_id, coalesce(nullif(u.raw_user_meta_data ->> 'display_name', ''), 'Member'), m.role
  from household_members m join auth.users u on u.id = m.user_id
  where m.household_id = p_household and in_household(p_household);
$$;

revoke execute on all functions in schema public from public, anon;
-- Row-level-security policies call these as the signed-in user.
grant execute on function in_household(uuid), can_use_account(uuid), txn_visible(uuid)
  to authenticated;
grant execute on function create_household(text), create_invite(uuid), join_household(text),
  leave_household(uuid), share_account(uuid, uuid), household_people(uuid),
  post_transaction(uuid,text,uuid,bigint,date,uuid,text,uuid,bigint,bigint,uuid),
  post_split(uuid,uuid,date,text,jsonb),
  create_account(uuid,text,text,text,bigint,date), reverse_transaction(uuid,uuid),
  edit_transaction(uuid,uuid,text,date), set_tags(uuid,text[]), set_member(uuid,uuid,boolean),
  run_recurring(), account_opening(uuid,date)
  to authenticated;
grant execute on function period_totals(date,date,uuid,uuid,uuid),
  period_categories(date,date,uuid,uuid,uuid) to authenticated;
