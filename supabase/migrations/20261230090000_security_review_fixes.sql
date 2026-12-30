-- Fixes from the security review of the core database (Dec 30, 2026).
--
-- 1. vault_items: length limits on the columns the storage quota doesn't
--    count, and a cap on new tombstones, so an account can't store
--    unlimited data in signatures or in deleted rows.
-- 2. Shared spaces: everything in the spaces an account created counts
--    against that account's plan, so 100 spaces of 50 MiB each no longer
--    give a free account 100 times its limit.
-- 3. Booking pages: cancelled bookings no longer count toward a page's
--    hourly limit, and each visitor has a limit of their own, so one
--    visitor can't lock a page for everyone else. Visitor keys are kept
--    for an hour in a table only the booking function can reach.
-- 4. Members leaving a space lock the space first, so two members leaving
--    at the same time can't leave it with no admin or no members.
-- 5. Email change: each code guess is counted in one statement before the
--    code is compared, so parallel guesses can't get past the 5 tries.
--
-- Additive: no data is changed or removed. The new length checks are NOT
-- VALID, so rows already stored are left as they are; new writes must
-- meet them. Once a query shows no stored row breaks them, they can be
-- validated with ALTER TABLE ... VALIDATE CONSTRAINT.

-- 1. vault_items ----------------------------------------------------------------

-- Same limits as the shared-space and Family tables: a signature is Ed25519
-- (64 bytes, a little slack), a device id is a short id.
alter table public.vault_items
  add constraint vault_items_item_id_length
    check (length(item_id) between 1 and 200) not valid,
  add constraint vault_items_device_id_length
    check (device_id is null or length(device_id) <= 100) not valid,
  add constraint vault_items_signature_length
    check (signature is null or octet_length(signature) <= 80) not valid;

alter table public.zt_space_items
  add constraint zt_space_items_device_id_length
    check (device_id is null or length(device_id) <= 100) not valid;

-- As before (Z17), plus: a new tombstone is still taken when the account is
-- full, so a phone can always record a delete, but only while the account
-- has fewer than twice its item limit. Without that, tombstones for ids the
-- server never had could be added without end.
create or replace function public.vault_items_track_usage()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_user  uuid;
  v_bytes bigint;
  v_count bigint;
  v_usage public.zt_storage_usage;
  v_lim   record;
begin
  if tg_op = 'INSERT' then
    v_user  := new.user_id;
    v_bytes := coalesce(octet_length(new.data_blob), 0);
    v_count := 1;
  elsif tg_op = 'UPDATE' then
    v_user  := new.user_id;
    v_bytes := coalesce(octet_length(new.data_blob), 0)
             - coalesce(octet_length(old.data_blob), 0);
    v_count := 0;
  else
    -- Delete (tombstone purge, or the account being deleted): never
    -- refused, and never creates a row, so a cascade from auth.users
    -- leaves nothing behind.
    update public.zt_storage_usage
       set item_bytes = greatest(item_bytes - coalesce(octet_length(old.data_blob), 0), 0),
           item_count = greatest(item_count - 1, 0),
           updated_at = now()
     where user_id = old.user_id;
    return null;
  end if;

  insert into public.zt_storage_usage as s (user_id, item_bytes, item_count)
  values (v_user, greatest(v_bytes, 0), v_count)
  on conflict (user_id) do update
     set item_bytes = greatest(s.item_bytes + v_bytes, 0),
         item_count = s.item_count + v_count,
         updated_at = now()
  returning * into v_usage;

  -- Shrinking or unchanged: always allowed.
  if v_bytes <= 0 and v_count = 0 then
    return null;
  end if;

  select * into v_lim from public.zt_storage_limits_for(v_user);

  -- A tombstone: allowed when full, up to twice the item limit.
  if new.deleted then
    if v_count = 1 and v_usage.item_count > 2 * v_lim.max_items then
      raise exception using errcode = 'P0001', message = 'zt_storage_full',
        detail = format('%s items, most of them deleted; the limit is %s items',
                        v_usage.item_count, v_lim.max_items);
    end if;
    return null;
  end if;

  if octet_length(new.data_blob) > v_lim.max_blob_bytes then
    raise exception using errcode = 'P0001', message = 'zt_item_too_large',
      detail = format('item %s is %s bytes; the limit is %s',
                      new.item_id, octet_length(new.data_blob), v_lim.max_blob_bytes);
  end if;
  if v_usage.item_bytes > v_lim.max_item_bytes
     or v_usage.item_count > v_lim.max_items then
    raise exception using errcode = 'P0001', message = 'zt_storage_full',
      detail = format('%s bytes in %s items; the limit is %s bytes, %s items',
                      v_usage.item_bytes, v_usage.item_count,
                      v_lim.max_item_bytes, v_lim.max_items);
  end if;
  return null;
end;
$$;
revoke execute on function public.vault_items_track_usage() from public, anon, authenticated;

-- 2. Shared spaces ----------------------------------------------------------------

-- As before (Z18: 1 MiB per item, 50 MiB and 100,000 items per space), plus
-- the total of every space the creator made must fit the creator's plan
-- (its synced-data limits), so the 100 spaces one account may create don't
-- multiply its limit. New tombstones are capped like vault_items ones.
-- Runs as the owner, so the creator's plan is read whoever writes.
create or replace function public.zt_space_items_track_usage()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  v_space public.zt_spaces;
  v_bytes bigint;
  v_count bigint;
  v_lim   record;
  v_total_bytes bigint;
  v_total_count bigint;
  v_creator uuid;
begin
  if tg_op = 'DELETE' then
    update public.zt_spaces
       set item_bytes = greatest(item_bytes - coalesce(octet_length(old.data_blob), 0), 0),
           item_count = greatest(item_count - 1, 0)
     where id = old.space_id;
    return null;
  end if;
  v_bytes := coalesce(octet_length(new.data_blob), 0)
           - case when tg_op = 'UPDATE' then coalesce(octet_length(old.data_blob), 0) else 0 end;
  v_count := case when tg_op = 'INSERT' then 1 else 0 end;
  -- Growth in any of one creator's spaces waits for growth in the others,
  -- so the total below sees what they added. Taken before the space's row
  -- lock, in the same order everywhere.
  if (v_bytes > 0 or v_count > 0) and not new.deleted then
    select created_by into v_creator from public.zt_spaces where id = new.space_id;
    if v_creator is not null then
      perform pg_advisory_xact_lock(hashtextextended('zt_space_usage:' || v_creator::text, 0));
    end if;
  end if;
  update public.zt_spaces
     set item_bytes = greatest(item_bytes + v_bytes, 0),
         item_count = item_count + v_count
   where id = new.space_id
   returning * into v_space;
  if v_bytes <= 0 and v_count = 0 then
    return null;
  end if;
  if new.deleted then
    if v_count = 1 and v_space.item_count > 200000 then
      raise exception using errcode = 'P0001', message = 'zt_storage_full',
        detail = format('space has %s items, most of them deleted', v_space.item_count);
    end if;
    return null;
  end if;
  if octet_length(new.data_blob) > 1048576 then
    raise exception using errcode = 'P0001', message = 'zt_item_too_large',
      detail = format('item %s is %s bytes; the limit is 1048576',
                      new.item_id, octet_length(new.data_blob));
  end if;
  if v_space.item_bytes > 52428800 or v_space.item_count > 100000 then
    raise exception using errcode = 'P0001', message = 'zt_storage_full',
      detail = format('space has %s bytes in %s items', v_space.item_bytes, v_space.item_count);
  end if;
  if v_space.created_by is not null then
    select coalesce(sum(item_bytes), 0), coalesce(sum(item_count), 0)
      into v_total_bytes, v_total_count
      from public.zt_spaces where created_by = v_space.created_by;
    select * into v_lim from public.zt_storage_limits_for(v_space.created_by);
    if v_total_bytes > v_lim.max_item_bytes or v_total_count > v_lim.max_items then
      raise exception using errcode = 'P0001', message = 'zt_storage_full',
        detail = format('the spaces this space''s creator made hold %s bytes in %s items; the limit is %s bytes, %s items',
                        v_total_bytes, v_total_count, v_lim.max_item_bytes, v_lim.max_items);
    end if;
  end if;
  return null;
end;
$$;
revoke execute on function public.zt_space_items_track_usage() from public, anon, authenticated;

create index if not exists zt_spaces_created_by on public.zt_spaces (created_by);

-- 3. Booking pages ----------------------------------------------------------------

-- Each booking's visitor, as a hash of their address and the page, kept
-- for an hour so one visitor's bookings can be counted. A table of its own
-- that only the booking function reads and writes: page owners can't read
-- or change it, and nothing in it outlives the hour (see the purge below).
create table if not exists public.zt_booking_visitors (
  page_id    text        not null references public.zt_booking_pages(id) on delete cascade,
  visitor    bytea       not null check (octet_length(visitor) = 32),
  created_at timestamptz not null default now()
);
create index if not exists zt_booking_visitors_page
  on public.zt_booking_visitors (page_id, visitor, created_at);
create index if not exists zt_booking_visitors_created
  on public.zt_booking_visitors (created_at);
alter table public.zt_booking_visitors enable row level security;
-- No policies: only zt_book_slot and the purge (both as the owner) use it.
revoke all on table public.zt_booking_visitors from public, anon, authenticated;

create index if not exists zt_bookings_page_created on public.zt_bookings (page_id, created_at);

-- As before, except for the limits: a page takes 10 open bookings an hour
-- (cancelled ones no longer count, so booking and cancelling can't lock the
-- page), each visitor 3 an hour on one page (cancelled ones count, so
-- cancelling doesn't reset it), and an owner 30 waiting at once.
create or replace function public.zt_book_slot(p_page text, p_start timestamptz, p_sealed text)
returns json language plpgsql volatile security definer set search_path = '' as $$
declare
  v_page    public.zt_booking_pages;
  v_token   text := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
  v_id      uuid;
  v_headers json;
  v_addr    text;
  v_visitor bytea;
begin
  select * into v_page from public.zt_booking_pages where id = p_page and active;
  if not found then
    raise exception using errcode = 'P0001', message = 'zt_booking_page_gone';
  end if;
  if p_start is null or p_sealed is null or char_length(p_sealed) not between 40 and 8000 then
    raise exception using errcode = 'P0001', message = 'zt_booking_invalid';
  end if;
  -- The visitor's address, as the API gateway passes it. None (a direct
  -- database connection, or a test): no per-visitor limit.
  begin
    v_headers := nullif(current_setting('request.headers', true), '')::json;
  exception when others then
    v_headers := null;
  end;
  v_addr := coalesce(nullif(trim(v_headers ->> 'cf-connecting-ip'), ''),
                     nullif(trim(split_part(v_headers ->> 'x-forwarded-for', ',', 1)), ''));
  if v_addr is not null then
    v_visitor := sha256(convert_to('zt_booking_visitor:' || p_page || ':' || v_addr, 'UTF8'));
  end if;
  -- One booking at a time per owner, so two visitors can't take the same slot.
  perform pg_advisory_xact_lock(hashtextextended('zt_booking:' || v_page.owner::text, 0));
  delete from public.zt_booking_visitors where created_at <= now() - interval '1 hour';
  if (select count(*) from public.zt_bookings
       where page_id = p_page and created_at > now() - interval '1 hour'
         and status in ('new', 'added')) >= 10
     or (select count(*) from public.zt_bookings
          where owner = v_page.owner and status = 'new') >= 30
     or (v_visitor is not null
         and (select count(*) from public.zt_booking_visitors
               where page_id = p_page and visitor = v_visitor
                 and created_at > now() - interval '1 hour') >= 3) then
    raise exception using errcode = 'P0001', message = 'zt_booking_try_later';
  end if;
  if not exists (select 1 from public.zt_booking_free_slots(v_page) s where s = p_start) then
    raise exception using errcode = 'P0001', message = 'zt_booking_slot_taken';
  end if;
  insert into public.zt_bookings (page_id, owner, starts_at, ends_at, sealed, cancel_hash)
  values (p_page, v_page.owner, p_start, p_start + make_interval(mins => v_page.duration_min),
          p_sealed, sha256(convert_to(v_token, 'UTF8')))
  returning id into v_id;
  if v_visitor is not null then
    insert into public.zt_booking_visitors (page_id, visitor) values (p_page, v_visitor);
  end if;
  return json_build_object('id', v_id, 'cancelToken', v_token, 'start', p_start,
    'end', p_start + make_interval(mins => v_page.duration_min));
end;
$$;
revoke all on function public.zt_book_slot(text, timestamptz, text) from public;
grant execute on function public.zt_book_slot(text, timestamptz, text) to anon, authenticated;

-- Visitor keys older than an hour are removed every hour, whether or not
-- the page gets another booking.
create or replace function public.zt_purge_booking_visitors()
returns bigint language plpgsql security definer set search_path = '' as $$
declare
  v_count bigint;
begin
  delete from public.zt_booking_visitors where created_at <= now() - interval '1 hour';
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;
revoke execute on function public.zt_purge_booking_visitors() from public, anon, authenticated;

do $outer$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('zt-purge-booking-visitors', '17 * * * *',
                          'select public.zt_purge_booking_visitors()');
  end if;
end;
$outer$;

-- 4. Members leaving a space ------------------------------------------------------

-- Both ways out take the space's row lock before removing anyone, and so
-- does the trigger that runs after (it also covers account deletion), so
-- its "is an admin or a member left" checks see every earlier removal.
create or replace function public.zt_space_members_after_delete()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.zt_spaces where id = old.space_id for update;
  if not exists (select 1 from public.zt_spaces where id = old.space_id) then
    return null;  -- the space itself is being deleted
  end if;
  if not exists (select 1 from public.zt_space_members where space_id = old.space_id) then
    delete from public.zt_spaces where id = old.space_id;
    return null;
  end if;
  if not exists (select 1 from public.zt_space_members
                 where space_id = old.space_id and role = 'admin') then
    update public.zt_space_members set role = 'admin'
     where (space_id, user_id) = (
       select space_id, user_id from public.zt_space_members
        where space_id = old.space_id
        order by added_at, user_id limit 1);
  end if;
  update public.zt_spaces set rotation_needed = true where id = old.space_id;
  return null;
end;
$$;
revoke execute on function public.zt_space_members_after_delete() from public, anon, authenticated;

create or replace function public.zt_leave_space(p_space uuid)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform 1 from public.zt_spaces where id = p_space for update;
  delete from public.zt_space_members
   where space_id = p_space and user_id = (select auth.uid());
end;
$$;

create or replace function public.zt_remove_space_member(
  p_space uuid, p_user uuid, p_new_epoch int, p_keys jsonb)
returns void language plpgsql security definer set search_path = '' as $$
begin
  perform public.zt_require_space_admin(p_space);
  if p_user = (select auth.uid()) then
    raise exception using errcode = 'P0001', message = 'zt_last_admin',
      detail = 'use zt_leave_space to leave';
  end if;
  perform 1 from public.zt_spaces where id = p_space for update;
  delete from public.zt_space_members where space_id = p_space and user_id = p_user;
  if not found then
    raise exception using errcode = 'P0001', message = 'zt_space_keys_mismatch',
      detail = 'not a member';
  end if;
  perform public.zt_space_new_epoch(p_space, p_new_epoch, p_keys);
end;
$$;

-- 5. Email change -------------------------------------------------------------------

-- Counts one guess at the code and returns the change, in one statement,
-- or nothing when there is no change, it expired, or the 5 tries are used.
-- The change-email function calls it before comparing the code, so
-- guesses sent in parallel each use up a try. Service role only.
create or replace function public.zt_email_change_try(p_user_id uuid)
returns table (new_email text, code_hash bytea)
language sql volatile security definer set search_path = '' as $$
  update public.zt_email_changes c
     set attempts = c.attempts + 1
   where c.user_id = p_user_id and c.attempts < 5 and c.expires_at > now()
  returning c.new_email, c.code_hash;
$$;
revoke execute on function public.zt_email_change_try(uuid) from public, anon, authenticated;
grant execute on function public.zt_email_change_try(uuid) to service_role;
