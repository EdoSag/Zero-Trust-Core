-- PV4: the caller's own sign-ins and the account overview, and that no
-- one else's ever shows.
create function pg_temp.ov_expect_error(stmt text, msg text) returns void
language plpgsql as $$
begin
  execute stmt;
  raise exception 'expected failure: %', msg;
exception when others then
  if sqlerrm like 'expected failure:%' then raise; end if;
end $$;

insert into auth.users values ('00000000-0000-0000-0000-0000000000c1', 'overview-me@x.com'),
                              ('00000000-0000-0000-0000-0000000000c2', 'overview-other@x.com');
insert into auth.sessions (id, user_id, created_at, updated_at, refreshed_at, not_after, user_agent, ip) values
  ('5e550000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-0000000000c1',
   now() - interval '120 days', now() - interval '100 days', null, null, 'Dart/3.13 (dart:io)', '10.0.0.1'),
  ('5e550000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-0000000000c1',
   now() - interval '3 days', now() - interval '3 days', (now() - interval '1 hour') at time zone 'UTC',
   null, 'ZT Notes/0.10.0 (android)', '10.0.0.2'),
  ('5e550000-0000-0000-0000-000000000003', '00000000-0000-0000-0000-0000000000c1',
   now() - interval '1 day', now(), null, null, 'ZT Privacy/0.11.0 (android)', '10.0.0.3'),
  -- Ended by its time limit: not listed.
  ('5e550000-0000-0000-0000-000000000004', '00000000-0000-0000-0000-0000000000c1',
   now() - interval '9 days', now() - interval '9 days', null, now() - interval '1 day', 'x', null),
  ('5e550000-0000-0000-0000-000000000009', '00000000-0000-0000-0000-0000000000c2',
   now(), now(), null, null, 'other', '10.9.9.9');
insert into auth.refresh_tokens (token, user_id, session_id)
  values ('t1', '00000000-0000-0000-0000-0000000000c1', '5e550000-0000-0000-0000-000000000001');

-- Spaces, invites and links.
insert into public.zt_spaces (id, app) values
  ('5bace000-0000-0000-0000-000000000001', 'family'),
  ('5bace000-0000-0000-0000-000000000002', 'notes');
insert into public.zt_space_members (space_id, user_id, role) values
  ('5bace000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-0000000000c1', 'admin'),
  ('5bace000-0000-0000-0000-000000000001', '00000000-0000-0000-0000-0000000000c2', 'member'),
  ('5bace000-0000-0000-0000-000000000002', '00000000-0000-0000-0000-0000000000c2', 'admin');
insert into public.zt_space_invites (id, space_id, created_by, role, token_hash, expires_at, status) values
  ('1a000000-0000-0000-0000-000000000001', '5bace000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-0000000000c1', 'member', decode(repeat('01', 32), 'hex'), now() + interval '6 days', 'open'),
  ('1a000000-0000-0000-0000-000000000002', '5bace000-0000-0000-0000-000000000001',
   '00000000-0000-0000-0000-0000000000c1', 'member', decode(repeat('02', 32), 'hex'), now() - interval '1 day', 'open'),
  ('1a000000-0000-0000-0000-000000000003', '5bace000-0000-0000-0000-000000000002',
   '00000000-0000-0000-0000-0000000000c2', 'member', decode(repeat('03', 32), 'hex'), now() + interval '6 days', 'open');
-- An ended link can't be written through the guard; set it up directly.
set session_replication_role = replica;
insert into public.family_trip_shares (id, owner, payload, expires_at) values
  ('ovLiveLinkOvLiveLink01', '00000000-0000-0000-0000-0000000000c1', 'x', now() + interval '2 hours'),
  ('ovEndedLinkOvEndedLnk1', '00000000-0000-0000-0000-0000000000c1', 'x', now() - interval '2 hours');
set session_replication_role = origin;
insert into storage.buckets (id, name) values ('zt-attachments', 'zt-attachments') on conflict do nothing;
insert into storage.objects (bucket_id, name, metadata) values
  ('zt-attachments', '00000000-0000-0000-0000-0000000000c1/gallery/p1', '{"size": 2000}'),
  -- A file shared in the Family space counts for Family, not as an app.
  ('zt-attachments', '00000000-0000-0000-0000-0000000000c1/space_5bace000000000000000000000000001/s1', '{"size": 500}'),
  ('zt-attachments', '00000000-0000-0000-0000-0000000000c2/gallery/p2', '{"size": 9000}');

set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000000c1';
set request.jwt.claims = '{"sub": "00000000-0000-0000-0000-0000000000c1", "session_id": "5e550000-0000-0000-0000-000000000003"}';

insert into public.vault_items (user_id, app, item_id, data_blob) values
  (auth.uid(), 'notes', 'n1', decode(repeat('aa', 40), 'hex')),
  (auth.uid(), 'notes', 'n2', decode(repeat('aa', 10), 'hex'));
insert into public.vault_items (user_id, app, item_id, data_blob, deleted) values
  (auth.uid(), 'tasks', 't1', null, true);

do $$
declare
  o jsonb := public.zt_my_account_overview();
  notes jsonb;
  gallery jsonb;
  family jsonb;
begin
  -- Sign-ins: the caller's three live ones, newest first, this one marked.
  assert (select count(*) from public.zt_my_sessions()) = 3, 'three live sign-ins';
  assert (select count(*) from public.zt_my_sessions() where ip = '10.9.9.9') = 0, 'no one else''s';
  assert (select id from public.zt_my_sessions() where current) = '5e550000-0000-0000-0000-000000000003', 'this one';
  assert (select user_agent from public.zt_my_sessions() limit 1) = 'ZT Privacy/0.11.0 (android)', 'newest first';
  assert (select last_active from public.zt_my_sessions() where id = '5e550000-0000-0000-0000-000000000002')
         > now() - interval '2 hours', 'refresh counts as activity';

  select a into notes from jsonb_array_elements(o -> 'apps') a where a ->> 'app' = 'notes';
  assert (notes ->> 'items')::int = 2 and (notes ->> 'item_bytes')::int = 50, 'notes counted: ' || notes;
  select a into gallery from jsonb_array_elements(o -> 'apps') a where a ->> 'app' = 'gallery';
  assert (gallery ->> 'files')::int = 1 and (gallery ->> 'file_bytes')::int = 2000, 'own files only: ' || gallery;
  select a into family from jsonb_array_elements(o -> 'apps') a where a ->> 'app' = 'family';
  assert (family ->> 'files')::int = 1 and (family ->> 'file_bytes')::int = 500, 'space files by app: ' || family;
  assert not exists (select 1 from jsonb_array_elements(o -> 'apps') a where a ->> 'app' like 'space_%'),
    'no space folder shows as an app';
  assert jsonb_array_length(o -> 'spaces') = 1, 'only spaces the caller is in';
  assert (o -> 'spaces' -> 0 ->> 'members')::int = 2, 'members counted';
  assert jsonb_array_length(o -> 'invites') = 1, 'own unexpired invites only';
  assert (o -> 'trip_links' ->> 'count')::int = 1, 'unexpired trip links only';
  assert (o -> 'booking_pages' ->> 'count')::int = 0, 'no booking pages';
  assert position('overview-other@x.com' in o::text) = 0
     and position('00000000-0000-0000-0000-0000000000c2' in o::text) = 0, 'no other person shows';
end $$;

-- Ending a sign-in: own ones only, never the asking one.
do $$ begin
  assert public.zt_end_session('5e550000-0000-0000-0000-000000000009') = false, 'not someone else''s';
  assert public.zt_end_session('5e550000-0000-0000-0000-000000000001') = true, 'ended';
  assert (select count(*) from public.zt_my_sessions()) = 2, 'gone from the list';
end $$;
select pg_temp.ov_expect_error(
  $$select public.zt_end_session('5e550000-0000-0000-0000-000000000003')$$, 'the asking sign-in');

reset role;
do $$ begin
  assert (select count(*) from auth.refresh_tokens where session_id = '5e550000-0000-0000-0000-000000000001') = 0,
    'its refresh tokens went with it';
  assert (select count(*) from auth.sessions where id = '5e550000-0000-0000-0000-000000000009') = 1,
    'the other account is still signed in';
end $$;

set role anon;
reset request.jwt.claim.sub;
select pg_temp.ov_expect_error($$select * from public.zt_my_sessions()$$, 'anon may not list');
select pg_temp.ov_expect_error($$select public.zt_my_account_overview()$$, 'anon may not read');
reset role;
-- Leave nothing behind for the tests that count every row.
delete from public.family_trip_shares where owner = '00000000-0000-0000-0000-0000000000c1';
\echo account_overview_test: all checks passed
