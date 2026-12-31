-- Runs after 00_supabase_stub.sql and every migration. The fixes from the
-- Dec 30, 2026 security review (20261230090000_security_review_fixes).
create or replace function pg_temp.expect_error(stmt text, msg text, want text) returns void
language plpgsql as $$
begin
  execute stmt;
  raise exception 'expected failure: %', msg;
exception when others then
  if sqlerrm like 'expected failure:%' then raise; end if;
  if want is not null and sqlerrm <> want then
    raise exception '%: got "%", wanted "%"', msg, sqlerrm, want;
  end if;
end $$;
create or replace function pg_temp.as_user(u text) returns void language sql as $$
  select set_config('request.jwt.claim.sub', u, false);
$$;
create or replace function pg_temp.check(ok boolean, msg text) returns void language plpgsql as $$
begin
  if ok is not true then raise exception 'check failed: %', msg; end if;
end $$;
create or replace function pg_temp.sig() returns bytea language sql as $$ select decode(repeat('51', 64), 'hex') $$;
create or replace function pg_temp.wrap() returns bytea language sql as $$ select decode(repeat('77', 80), 'hex') $$;
create or replace function pg_temp.visitor(addr text) returns void language sql as $$
  select set_config('request.headers', json_build_object('cf-connecting-ip', addr)::text, false);
$$;
create or replace function pg_temp.pk() returns text language sql as $$
  select translate(encode(decode(repeat('04', 65), 'hex'), 'base64'), E'\n', '') $$;
create or replace function pg_temp.sealed() returns text language sql as $$
  select repeat('A', 120) $$;
grant execute on all functions in schema pg_temp to authenticated, anon;

insert into auth.users values
  ('00000000-0000-0000-0000-0000000f0001', 'review1@x.com'),
  ('00000000-0000-0000-0000-0000000f0002', 'review2@x.com'),
  ('00000000-0000-0000-0000-0000000f0003', 'review3@x.com');
-- Small limits so the tests don't need 50 MiB.
insert into public.zt_storage_limits (user_id, max_item_bytes, max_items, max_attachment_bytes)
  values ('00000000-0000-0000-0000-0000000f0001', 1000, 3, 10),
         ('00000000-0000-0000-0000-0000000f0002', 100, 1000, 10);

-- 1. vault_items: columns the quota doesn't count have limits ------------------

set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000f0001');
select pg_temp.expect_error(
  $$insert into public.vault_items (user_id, app, item_id, deleted, signature)
    values (auth.uid(), 'notes', 'big-sig', true, decode(repeat('ab', 100000), 'hex'))$$,
  'a 100 KB signature', null);
select pg_temp.expect_error(
  $$insert into public.vault_items (user_id, app, item_id, deleted, device_id)
    values (auth.uid(), 'notes', 'big-device', true, repeat('d', 5000))$$,
  'a 5,000 character device id', null);
select pg_temp.expect_error(
  $$insert into public.vault_items (user_id, app, item_id, deleted)
    values (auth.uid(), 'notes', repeat('i', 5000), true)$$,
  'a 5,000 character item id', null);
-- A normal item still goes in.
insert into public.vault_items (user_id, app, item_id, data_blob, signature, device_id)
  values (auth.uid(), 'notes', 'ok1', '\x01', pg_temp.sig(), 'device-1');

-- New tombstones are taken when full, but only up to twice the item limit (3).
insert into public.vault_items (user_id, app, item_id, deleted)
  select auth.uid(), 'notes', 'tomb' || g, true from generate_series(1, 5) g;
select pg_temp.check((select item_count from public.zt_storage_usage) = 6, 'six items counted');
select pg_temp.expect_error(
  $$insert into public.vault_items (user_id, app, item_id, deleted) values (auth.uid(), 'notes', 'tomb7', true)$$,
  'tombstone past twice the limit', 'zt_storage_full');
-- Deleting an item that exists is still allowed when full.
update public.vault_items set data_blob = null, deleted = true, updated_at = now() where item_id = 'ok1';
select pg_temp.check((select deleted from public.vault_items where item_id = 'ok1'), 'existing item deleted');
reset role;

-- 2. Shared spaces count against the creator's plan ----------------------------

set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000f0002');
select public.zt_create_space('00000000-0000-0000-0000-0000000f05a1', 'notes', pg_temp.wrap(), pg_temp.sig());
select public.zt_create_space('00000000-0000-0000-0000-0000000f05a2', 'notes', pg_temp.wrap(), pg_temp.sig());
insert into public.zt_space_items (space_id, item_id, key_epoch, data_blob, signature)
  values ('00000000-0000-0000-0000-0000000f05a1', 'a', 1, decode(repeat('aa', 60), 'hex'), pg_temp.sig());
-- 60 more bytes in the second space would make 120 across both; the plan allows 100.
select pg_temp.expect_error(
  $$insert into public.zt_space_items (space_id, item_id, key_epoch, data_blob, signature)
    values ('00000000-0000-0000-0000-0000000f05a2', 'b', 1, decode(repeat('aa', 60), 'hex'), pg_temp.sig())$$,
  'second space over the creator''s plan', 'zt_storage_full');
insert into public.zt_space_items (space_id, item_id, key_epoch, data_blob, signature)
  values ('00000000-0000-0000-0000-0000000f05a2', 'b', 1, decode(repeat('aa', 30), 'hex'), pg_temp.sig());
select pg_temp.check((select sum(item_bytes) from public.zt_spaces
                       where created_by = '00000000-0000-0000-0000-0000000f0002') = 90, 'both spaces counted');
select pg_temp.expect_error(
  $$insert into public.zt_space_items (space_id, item_id, key_epoch, deleted, signature, device_id)
    values ('00000000-0000-0000-0000-0000000f05a2', 'c', 1, true, pg_temp.sig(), repeat('d', 5000))$$,
  'a 5,000 character device id in a space', null);
reset role;

-- 3. Booking pages: per-visitor limit, and cancelling doesn't lock the page ----

set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000f0003');
insert into public.zt_booking_pages (id, owner, title, host_name, duration_min, step_min, notice_min,
                                     horizon_days, time_zone, hours, public_key)
values ('page-reviewreviewrevi', '00000000-0000-0000-0000-0000000f0003', 'Chat', 'Host', 60, 60, 0, 7,
        'UTC', '{"1":[[0,1440]],"2":[[0,1440]],"3":[[0,1440]],"4":[[0,1440]],"5":[[0,1440]],"6":[[0,1440]],"7":[[0,1440]]}',
        pg_temp.pk());
insert into public.zt_booking_busy (owner, blocks) values ('00000000-0000-0000-0000-0000000f0003', '[]');
reset role;

set role anon;
create temp table review_slots as
  select (value #>> '{}')::timestamptz as s,
         row_number() over (order by (value #>> '{}')::timestamptz) as n
    from json_array_elements(public.zt_booking_page('page-reviewreviewrevi') -> 'slots');
select pg_temp.check((select count(*) from review_slots) >= 20, 'enough slots');

-- One visitor: 3 bookings an hour, and cancelling doesn't give them more.
select pg_temp.visitor('203.0.113.7');
create temp table review_booked (n int, j json);
insert into review_booked
  select n, public.zt_book_slot('page-reviewreviewrevi', s, pg_temp.sealed()) from review_slots where n <= 3;
select public.zt_cancel_booking((j ->> 'id')::uuid, j ->> 'cancelToken') from review_booked;
select pg_temp.expect_error(
  $$select public.zt_book_slot('page-reviewreviewrevi', (select s from review_slots where n = 4), pg_temp.sealed())$$,
  'fourth booking from one visitor', 'zt_booking_try_later');

-- Booking and cancelling 10 from other visitors doesn't lock the page.
do $$
declare
  i int;
  j json;
begin
  for i in 1..10 loop
    perform pg_temp.visitor('198.51.100.' || i);
    j := public.zt_book_slot('page-reviewreviewrevi', (select s from review_slots where n = 3 + i), pg_temp.sealed());
    perform public.zt_cancel_booking((j ->> 'id')::uuid, j ->> 'cancelToken');
  end loop;
end $$;
select pg_temp.visitor('192.0.2.50');
select pg_temp.check(public.zt_book_slot('page-reviewreviewrevi', (select s from review_slots where n = 14), pg_temp.sealed()) ->> 'id' is not null,
  'a real visitor can still book after 13 cancelled bookings');

-- Ten open bookings in an hour still fill the page.
do $$
declare
  i int;
begin
  for i in 1..9 loop
    perform pg_temp.visitor('198.18.0.' || i);
    perform public.zt_book_slot('page-reviewreviewrevi', (select s from review_slots where n = 14 + i), pg_temp.sealed());
  end loop;
end $$;
select pg_temp.visitor('198.18.1.1');
select pg_temp.expect_error(
  $$select public.zt_book_slot('page-reviewreviewrevi', (select s from review_slots where n = 24), pg_temp.sealed())$$,
  'eleventh open booking in an hour', 'zt_booking_try_later');
select set_config('request.headers', '', false);
reset role;

-- Visitor keys: nobody but the booking function can read them, and they
-- go after an hour.
set role authenticated;
select pg_temp.as_user('00000000-0000-0000-0000-0000000f0003');
select pg_temp.expect_error('select * from public.zt_booking_visitors', 'the owner reads visitor keys', null);
select pg_temp.expect_error('select public.zt_purge_booking_visitors()', 'signed-in accounts purge', null);
reset role;
set role anon;
select pg_temp.expect_error('select * from public.zt_booking_visitors', 'anon reads visitor keys', null);
reset role;
select pg_temp.check((select count(*) from public.zt_booking_visitors
                       where page_id = 'page-reviewreviewrevi') = 23, 'one key per booking');
update public.zt_booking_visitors set created_at = created_at - interval '2 hours'
 where page_id = 'page-reviewreviewrevi' and visitor <> sha256(convert_to('zt_booking_visitor:page-reviewreviewrevi:192.0.2.50', 'UTF8'));
select pg_temp.check(public.zt_purge_booking_visitors() = 22, 'the purge removes keys older than an hour');
select pg_temp.check((select count(*) from public.zt_booking_visitors) = 1, 'the newer key stays');
update public.zt_bookings set created_at = created_at - interval '2 hours'
 where page_id = 'page-reviewreviewrevi';
set role anon;
select pg_temp.visitor('203.0.113.7');
select pg_temp.check(public.zt_book_slot('page-reviewreviewrevi', (select s from review_slots where n = 4), pg_temp.sealed()) ->> 'id' is not null,
  'the same visitor can book again an hour later');
select set_config('request.headers', '', false);
reset role;

-- 5. Email change: each guess is counted before the code is compared -----------

insert into public.zt_email_changes (user_id, new_email, code_hash, expires_at)
  values ('00000000-0000-0000-0000-0000000f0001', 'new@x.com', '\x00', now() + interval '15 minutes');
set role service_role;
do $$
declare
  i int;
begin
  for i in 1..5 loop
    perform pg_temp.check((select count(*) from public.zt_email_change_try('00000000-0000-0000-0000-0000000f0001')) = 1,
      'try ' || i || ' returns the change');
  end loop;
end $$;
select pg_temp.check((select count(*) from public.zt_email_change_try('00000000-0000-0000-0000-0000000f0001')) = 0,
  'no sixth try');
reset role;
select pg_temp.check((select attempts from public.zt_email_changes
                       where user_id = '00000000-0000-0000-0000-0000000f0001') = 5, 'five tries counted');
update public.zt_email_changes set attempts = 0, expires_at = now() - interval '1 minute';
set role service_role;
select pg_temp.check((select count(*) from public.zt_email_change_try('00000000-0000-0000-0000-0000000f0001')) = 0,
  'an expired code gets no try');
reset role;
set role authenticated;
select pg_temp.expect_error($$select * from public.zt_email_change_try('00000000-0000-0000-0000-0000000f0001')$$,
  'signed-in accounts can''t call it', null);
reset role;

\echo security_review_fixes_test: all checks passed
