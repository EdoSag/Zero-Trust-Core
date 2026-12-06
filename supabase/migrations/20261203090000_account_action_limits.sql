-- Server-side limits for two account actions that only the apps limited
-- before (security audit 2026-12, M1 and M2):
--
--   sign-in-handoff: every call makes a one-time sign-in token, so a
--     stolen session token could mint new sessions without end.
--   change-email "start": every call emails a code to an address the
--     caller names, so one account could flood a stranger's inbox.
--
-- The edge functions call zt_rate_allow before they act. It keeps one row
-- per allowed call (the account, the action and the time, nothing else),
-- which is also the only record that a handoff happened.

create table if not exists public.zt_rate_events (
  user_id uuid not null references auth.users(id) on delete cascade,
  action text not null check (action in ('sign_in_handoff', 'email_change_start')),
  at timestamptz not null default now()
);
create index if not exists zt_rate_events_lookup
  on public.zt_rate_events (user_id, action, at desc);

alter table public.zt_rate_events enable row level security;
-- No policies: only the edge functions (service role) use it.
revoke all on table public.zt_rate_events from public, anon, authenticated;

-- May this account do [p_action] now? True records the call; false means
-- it already did it p_per_hour times in the last hour or p_per_day times
-- in the last day. One lock per account and action makes the count and
-- the insert one step, so parallel calls can't slip past the limit.
create or replace function public.zt_rate_allow(
  p_user_id uuid, p_action text, p_per_hour integer, p_per_day integer)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  v_hour integer;
  v_day integer;
begin
  if p_user_id is null or p_per_hour < 1 or p_per_day < 1 then
    return false;
  end if;
  perform pg_advisory_xact_lock(
    hashtextextended('zt_rate_allow:' || p_user_id::text || ':' || p_action, 0));
  select count(*) filter (where at > now() - interval '1 hour'), count(*)
    into v_hour, v_day
    from public.zt_rate_events
   where user_id = p_user_id and action = p_action
     and at > now() - interval '1 day';
  if v_hour >= p_per_hour or v_day >= p_per_day then
    return false;
  end if;
  insert into public.zt_rate_events (user_id, action) values (p_user_id, p_action);
  return true;
end;
$$;
revoke execute on function public.zt_rate_allow(uuid, text, integer, integer)
  from public, anon, authenticated;
grant execute on function public.zt_rate_allow(uuid, text, integer, integer) to service_role;

-- Rows older than two days no longer count toward any limit.
create or replace function public.zt_purge_rate_events()
returns bigint language plpgsql security definer set search_path = '' as $$
declare
  v_count bigint;
begin
  delete from public.zt_rate_events where at < now() - interval '2 days';
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;
revoke execute on function public.zt_purge_rate_events() from public, anon, authenticated;

do $outer$
begin
  if exists (select 1 from pg_available_extensions where name = 'pg_cron') then
    create extension if not exists pg_cron;
    perform cron.schedule('zt-purge-rate-events', '57 3 * * *',
                          'select public.zt_purge_rate_events()');
  end if;
end;
$outer$;
