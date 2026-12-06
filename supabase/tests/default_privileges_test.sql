-- Audit 2026-12 (L3): after the hardening migration a new table is
-- granted to nobody, signed-out visitors hold no table grants beyond
-- reading the plan lists, nobody can TRUNCATE through the API, and the
-- functions the API roles may call are exactly the ones listed here.
--
-- A NEW FUNCTION FAILS THIS TEST until it is either closed
-- ("revoke execute ... from public, anon, authenticated") or added to
-- the right list below. That is the point: Postgres opens every new
-- function to everyone, and one forgotten revoke would expose it.
\set ON_ERROR_STOP 1
create table public.zt_dp_probe (id int primary key);
do $$
declare
  n integer;
  extra text;
begin
  assert not has_table_privilege('anon', 'public.zt_dp_probe', 'select'), 'new table open to anon';
  assert not has_table_privilege('authenticated', 'public.zt_dp_probe', 'select'),
    'new table open to authenticated';

  select count(*) into n
    from information_schema.role_table_grants
   where table_schema = 'public' and grantee in ('anon', 'authenticated')
     and privilege_type in ('TRUNCATE', 'REFERENCES', 'TRIGGER');
  assert n = 0, 'TRUNCATE, REFERENCES or TRIGGER still granted';

  select count(*) into n
    from information_schema.role_table_grants
   where table_schema = 'public' and grantee = 'anon'
     and not (table_name in ('zt_plans', 'zt_billing_products') and privilege_type = 'SELECT');
  assert n = 0, 'anon still holds table grants';
  assert has_table_privilege('anon', 'public.zt_plans', 'select'), 'anon reads the plans';

  -- What the apps use is untouched.
  assert has_table_privilege('authenticated', 'public.vault_items', 'select, insert, update, delete'),
    'apps lost vault_items';
  assert has_table_privilege('authenticated', 'public.profiles', 'select, insert, update'),
    'apps lost profiles';
  assert has_function_privilege('anon', 'public.zt_booking_page(text)', 'execute'),
    'booking page function closed';

  select count(*) into n from pg_policies
   where schemaname = 'public' and tablename = 'profiles' and roles = '{public}';
  assert n = 0, 'a profiles policy still applies to every role';

  select count(*) into n from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.prorettype = 'trigger'::regtype
     and has_function_privilege('authenticated', p.oid, 'execute');
  assert n = 0, 'a trigger function can still be called';

  -- Functions a signed-out visitor may call (public booking pages, polls,
  -- trip links, and the check that moves a pre-core account over).
  select string_agg(p.oid::regprocedure::text, ', ') into extra
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.prorettype <> 'trigger'::regtype
     and has_function_privilege('anon', p.oid, 'execute')
     and p.oid::regprocedure::text <> all (array[
      'zt_needs_legacy_sign_in(text)',
      'zt_booking_page(text)',
      'zt_book_slot(text,timestamp with time zone,text)',
      'zt_booking_status(uuid,text)',
      'zt_cancel_booking(uuid,text)',
      'family_trip_get(text)',
      'zt_poll(text)',
      'zt_poll_vote(text,text,uuid,text)'
    ]);
  assert extra is null, 'open to signed-out visitors but not listed: ' || extra;

  -- Functions a signed-in account may call, besides the ones above.
  select string_agg(p.oid::regprocedure::text, ', ') into extra
    from pg_proc p
   where p.pronamespace = 'public'::regnamespace and p.prorettype <> 'trigger'::regtype
     and has_function_privilege('authenticated', p.oid, 'execute')
     and not has_function_privilege('anon', p.oid, 'execute')
     and p.oid::regprocedure::text <> all (array[
      'family_set_history_days(uuid,integer)',
      'zt_answer_space_invite(uuid,bytea,bytea)',
      'zt_attachment_folder_ok(text)',
      'zt_attachments_fit(text,bigint)',
      'zt_cancel_account_deletion()',
      'zt_confirm_space_invite(uuid,jsonb)',
      'zt_create_space(uuid,text,bytea,bytea)',
      'zt_create_space_invite(uuid,uuid,text,bytea,interval)',
      'zt_delete_space(uuid)',
      'zt_end_session(uuid)',
      'zt_has_feature(text)',
      'zt_is_space_folder_member(text)',
      'zt_leave_space(uuid)',
      'zt_my_account_overview()',
      'zt_my_plan()',
      'zt_my_sessions()',
      'zt_my_storage()',
      'zt_plan_for(uuid)',
      'zt_planner_ai_status()',
      'zt_remove_space_member(uuid,uuid,integer,jsonb)',
      'zt_revoke_space_invite(uuid)',
      'zt_rotate_space_key(uuid,integer,jsonb)',
      'zt_set_space_role(uuid,uuid,text)',
      'zt_space_role(uuid)',
      'zt_storage_limits_for(uuid)'
    ]);
  assert extra is null, 'open to signed-in accounts but not listed: ' || extra;
end $$;
drop table public.zt_dp_probe;
\echo default_privileges_test: all checks passed
