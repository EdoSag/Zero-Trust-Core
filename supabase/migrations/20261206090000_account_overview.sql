-- What the server holds for and about the signed-in account, for the
-- "ZT account" page of ZT Privacy (PV4): where the account is signed in,
-- what each app keeps on the server, what is shared and with how many
-- people, and which links still let someone in.
--
-- Everything here is the caller's own and is returned as counts, sizes and
-- dates. Nothing sealed is opened (the server can't), no other person's id
-- or address is returned, and space names stay sealed.

-- 1. Where the account is signed in -----------------------------------------
--
-- One row per sign-in that has not ended. Each ZT app signs in on its own,
-- so one phone with five apps shows five rows. `user_agent` names the app
-- when the app sends one ("ZT Notes/0.10.0 (android)"); apps from before
-- that show Dart's own ("Dart/3.13 (dart:io)"). `current` marks the
-- sign-in that is asking.
create or replace function public.zt_my_sessions()
returns table (
  id          uuid,
  created_at  timestamptz,
  last_active timestamptz,
  user_agent  text,
  ip          text,
  current     boolean)
language sql stable security definer set search_path = '' as $$
  select s.id,
         s.created_at,
         greatest(s.created_at, s.updated_at, s.refreshed_at at time zone 'UTC'),
         s.user_agent,
         host(s.ip),
         s.id::text = coalesce(
           nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'session_id', '')
    from auth.sessions s
   where s.user_id = auth.uid()
     and (s.not_after is null or s.not_after > now())
   order by 3 desc;
$$;
revoke execute on function public.zt_my_sessions() from public, anon;
grant execute on function public.zt_my_sessions() to authenticated;

-- Ends one of the caller's sign-ins. Its refresh tokens go with it (the
-- auth schema cascades), so that app is signed out the next time it asks
-- for a new token, within the hour. The asking sign-in can't end itself
-- here: that is the app's own "Sign out". True when a sign-in was ended.
create or replace function public.zt_end_session(p_id uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  v_current text := nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'session_id';
begin
  if auth.uid() is null or p_id is null then
    return false;
  end if;
  if p_id::text = coalesce(v_current, '') then
    raise exception 'zt_end_session: use sign out for this sign-in' using errcode = '22023';
  end if;
  delete from auth.sessions where id = p_id and user_id = auth.uid();
  return found;
end;
$$;
revoke execute on function public.zt_end_session(uuid) from public, anon;
grant execute on function public.zt_end_session(uuid) to authenticated;

-- 2. What the account keeps and shares --------------------------------------
--
-- {
--   "apps":    [{"app", "items", "item_bytes", "deleted", "files", "file_bytes", "last_change"}],
--   "spaces":  [{"app", "role", "members", "item_bytes", "created_at"}],
--   "invites": [{"app", "status", "created_at", "expires_at"}],   -- made by the caller, still open or answered
--   "location":   {"circles", "last_sent"},                       -- Family circles holding the caller's place
--   "trip_links": {"count", "last_expiry"},                       -- unexpired Family trip links
--   "booking_pages": {"count"},                                   -- active Calendar booking pages
--   "polls":   {"count", "last_expiry"}                           -- open Calendar meeting polls
-- }
create or replace function public.zt_my_account_overview()
returns jsonb language sql stable security definer set search_path = '' as $$
  with me as (select auth.uid() as id),
  items as (
    select v.app,
           count(*) filter (where not v.deleted) as items,
           coalesce(sum(octet_length(v.data_blob)), 0) as item_bytes,
           count(*) filter (where v.deleted) as deleted,
           max(v.updated_at) as last_change
      from public.vault_items v, me
     where v.user_id = me.id
     group by v.app),
  -- `<uid>/<app>/<file>`, or `<uid>/space_<space id>/<file>` for a shared
  -- space's files, which count for the space's app ('shared' once the space
  -- is gone).
  own_files as (
    select (storage.foldername(o.name))[2] as folder, o.metadata
      from storage.objects o, me
     where o.bucket_id = 'zt-attachments'
       and (storage.foldername(o.name))[1] = me.id::text),
  files as (
    select case when f.folder ~ '^space_[0-9a-f]{32}$'
                then coalesce((select s.app from public.zt_spaces s
                                where s.id = substr(f.folder, 7)::uuid), 'shared')
                else f.folder end as app,
           count(*) as files,
           coalesce(sum((f.metadata ->> 'size')::bigint), 0) as file_bytes
      from own_files f
     group by 1),
  apps as (
    select coalesce(i.app, f.app) as app,
           coalesce(i.items, 0) as items,
           coalesce(i.item_bytes, 0) as item_bytes,
           coalesce(i.deleted, 0) as deleted,
           coalesce(f.files, 0) as files,
           coalesce(f.file_bytes, 0) as file_bytes,
           i.last_change
      from items i full join files f on f.app = i.app
     where coalesce(i.app, f.app) is not null)
  select jsonb_build_object(
    'apps', coalesce((select jsonb_agg(to_jsonb(a) order by a.app) from apps a), '[]'::jsonb),
    'spaces', coalesce((
      select jsonb_agg(jsonb_build_object(
               'app', s.app,
               'role', m.role,
               'members', (select count(*) from public.zt_space_members x where x.space_id = s.id),
               'item_bytes', s.item_bytes,
               'created_at', s.created_at) order by s.app, s.created_at)
        from public.zt_space_members m
        join public.zt_spaces s on s.id = m.space_id, me
       where m.user_id = me.id), '[]'::jsonb),
    'invites', coalesce((
      select jsonb_agg(jsonb_build_object(
               'app', s.app,
               'status', i.status,
               'created_at', i.created_at,
               'expires_at', i.expires_at) order by i.created_at)
        from public.zt_space_invites i
        join public.zt_spaces s on s.id = i.space_id, me
       where i.created_by = me.id
         and i.status in ('open', 'answered')
         and i.expires_at > now()), '[]'::jsonb),
    'location', (
      select jsonb_build_object('circles', count(distinct l.space_id), 'last_sent', max(l.sent_at))
        from public.family_latest l, me
       where l.user_id = me.id),
    'trip_links', (
      select jsonb_build_object('count', count(*), 'last_expiry', max(t.expires_at))
        from public.family_trip_shares t, me
       where t.owner = me.id and t.expires_at > now()),
    'booking_pages', (
      select jsonb_build_object('count', count(*))
        from public.zt_booking_pages b, me
       where b.owner = me.id and b.active),
    'polls', (
      select jsonb_build_object('count', count(*), 'last_expiry', max(p.expires_at))
        from public.zt_polls p, me
       where p.owner = me.id and not p.closed and p.expires_at > now()))
  from me
  where me.id is not null;
$$;
revoke execute on function public.zt_my_account_overview() from public, anon;
grant execute on function public.zt_my_account_overview() to authenticated;
