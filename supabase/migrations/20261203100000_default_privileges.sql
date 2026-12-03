-- Database hardening (security audit 2026-12, L3). Nothing here changes
-- what a signed-in app can do today; it removes grants nobody uses and
-- makes a forgotten "revoke" in a future migration harmless.
--
-- FROM NOW ON a new table or sequence in `public` is granted to nobody
-- but its owner and the service role. A migration must say who may use
-- the table it creates, for example:
--   grant select, insert, update, delete on public.my_table to authenticated;
-- Row level security still decides which rows; the grant only opens the
-- door to the table.

-- 1. New objects: no automatic grants to the API roles. (Supabase's
--    default hands every new table and function to anon and authenticated.)
alter default privileges for role postgres in schema public
  revoke all on tables from anon, authenticated;
alter default privileges for role postgres in schema public
  revoke all on sequences from anon, authenticated;
alter default privileges for role postgres in schema public
  revoke execute on functions from anon, authenticated;
-- Postgres itself still lets everyone (PUBLIC) execute a new function, and
-- that default can only be removed for every schema at once, which would
-- also close extension and helper functions. So a function that is not
-- for everyone keeps its own "revoke execute ... from public", and the
-- database tests list every function the API roles may call
-- (tests/default_privileges_test.sql), so a forgotten revoke fails CI.

-- 2. Existing tables.
--    TRUNCATE, REFERENCES and TRIGGER are never used through the API, and
--    TRUNCATE is not held back by row level security.
--    Signed-out visitors (anon) read only the plan and product lists;
--    everything else they reach goes through functions.
do $$
declare
  t record;
begin
  for t in
    select c.oid::regclass as rel, c.relname
      from pg_class c
     where c.relnamespace = 'public'::regnamespace
       and c.relkind in ('r', 'p')
       and pg_get_userbyid(c.relowner) = current_user
  loop
    execute format('revoke truncate, references, trigger on %s from anon, authenticated', t.rel);
    if t.relname in ('zt_plans', 'zt_billing_products') then
      execute format('revoke insert, update, delete on %s from anon', t.rel);
    else
      execute format('revoke all on %s from anon', t.rel);
    end if;
  end loop;
end $$;

-- 3. The two oldest policies on profiles applied to every role. They
--    compare the row to auth.uid(), so only a signed-in account ever
--    matched; say so.
do $$
declare
  p record;
begin
  for p in
    select policyname from pg_policies
     where schemaname = 'public' and tablename = 'profiles' and roles = '{public}'
  loop
    execute format('alter policy %I on public.profiles to authenticated', p.policyname);
  end loop;
end $$;

-- 4. Trigger functions run because a trigger fires, whoever changes the
--    row; nobody needs the right to call them.
do $$
declare
  f record;
begin
  for f in
    select p.oid::regprocedure as fn
      from pg_proc p
     where p.pronamespace = 'public'::regnamespace
       and p.prorettype = 'trigger'::regtype
       and pg_get_userbyid(p.proowner) = current_user
  loop
    execute format('revoke execute on function %s from public, anon, authenticated', f.fn);
  end loop;
end $$;
