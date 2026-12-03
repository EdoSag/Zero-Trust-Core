-- Audit 2026-12 (M1, M2): per-account limits for sign-in handoff and
-- email-change codes. Service role only; hourly and daily caps; each
-- account and action counts on its own.
\set ON_ERROR_STOP 1
insert into auth.users values ('00000000-0000-0000-0000-0000000a1101', 'limits-a@x.com');
insert into auth.users values ('00000000-0000-0000-0000-0000000a1102', 'limits-b@x.com');
do $$
declare
  a constant uuid := '00000000-0000-0000-0000-0000000a1101';
  b constant uuid := '00000000-0000-0000-0000-0000000a1102';
begin
  assert public.zt_rate_allow(a, 'email_change_start', 3, 10), 'first call';
  assert public.zt_rate_allow(a, 'email_change_start', 3, 10), 'second call';
  assert public.zt_rate_allow(a, 'email_change_start', 3, 10), 'third call';
  assert not public.zt_rate_allow(a, 'email_change_start', 3, 10), 'hourly cap';
  assert (select count(*) from public.zt_rate_events where user_id = a) = 3,
    'a refused call is not recorded';
  assert public.zt_rate_allow(a, 'sign_in_handoff', 3, 10), 'another action counts on its own';
  assert public.zt_rate_allow(b, 'email_change_start', 3, 10), 'another account counts on its own';

  -- Calls from earlier today still count toward the day.
  update public.zt_rate_events set at = now() - interval '2 hours'
   where user_id = a and action = 'email_change_start';
  assert public.zt_rate_allow(a, 'email_change_start', 3, 4), 'a new hour';
  assert not public.zt_rate_allow(a, 'email_change_start', 3, 4), 'daily cap';

  -- Yesterday's calls don't.
  update public.zt_rate_events set at = now() - interval '25 hours'
   where user_id = a and action = 'email_change_start';
  assert public.zt_rate_allow(a, 'email_change_start', 3, 4), 'a new day';

  assert not public.zt_rate_allow(null, 'email_change_start', 3, 10), 'no account';
  assert not public.zt_rate_allow(a, 'email_change_start', 0, 10), 'no allowance';

  update public.zt_rate_events set at = now() - interval '3 days'
   where user_id = b;
  assert public.zt_purge_rate_events() = 1, 'old rows purged';
end $$;
set role authenticated;
set request.jwt.claim.sub = '00000000-0000-0000-0000-0000000a1101';
do $$ begin
  begin
    perform count(*) from public.zt_rate_events;
    assert false, 'users can read rate events';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.zt_rate_allow('00000000-0000-0000-0000-0000000a1101', 'sign_in_handoff', 1000, 1000);
    assert false, 'users can call the limiter';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.zt_purge_rate_events();
    assert false, 'users can purge rate events';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;
reset request.jwt.claim.sub;
delete from auth.users where id in
  ('00000000-0000-0000-0000-0000000a1101', '00000000-0000-0000-0000-0000000a1102');
\echo account_action_limits_test: all checks passed
