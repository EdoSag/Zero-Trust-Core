-- B-1 backup, follow-up: "the latest good list" is the names of the latest
-- good run, not every name seen on that run's day.
--
-- 20261231120000 found the latest list by day (last_seen = the day of the
-- latest good run). Two good runs on one day, say a run by hand and the
-- daily one, then gave both lists together: a name the source dropped
-- between them was still handed back by zt_safety_latest, and counted as
-- dropped again by every later run that day. Each name now also carries
-- the run that last listed it, and the latest list is read by that.
-- first_seen and last_seen stay as they were: the days a name was listed.

alter table public.zt_safety_hosts add column if not exists last_run bigint;
comment on column public.zt_safety_hosts.last_run is
  'zt_safety_runs.id of the last good run that listed the name. Null for a name that only came from an archive.';

-- Names recorded before this column: the ones of each kind's latest good
-- run, as that was read until now.
update public.zt_safety_hosts t
   set last_run = g.id
  from (select distinct on (r.kind) r.kind, r.id, r.day
          from public.zt_safety_runs r
         where r.source_ok
         order by r.kind, r.id desc) g
 where t.kind = g.kind and t.last_seen = g.day and t.last_run is null;

create or replace function public.zt_safety_record(
  p_kind text, p_source text, p_hosts text[], p_force boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_day constant date := (now() at time zone 'utc')::date;
  v_prev_run bigint;
  v_prev_listed integer;
  v_listed integer;
  v_added integer;
  v_dropped integer := 0;
  v_run bigint;
begin
  if p_kind is null or p_kind not in ('phishing', 'malware') then
    raise exception 'unknown kind' using errcode = '22023';
  end if;
  if coalesce(cardinality(p_hosts), 0) > 5000000 then
    raise exception 'too many names in one call' using errcode = '22023';
  end if;
  -- One run at a time, so two runs can't count each other's names.
  perform pg_advisory_xact_lock(pg_catalog.hashtext('zt_safety_record'));

  select count(distinct h) into v_listed
    from unnest(p_hosts) as h
   where h ~ '^[a-z0-9._-]+$' and length(h) <= 253;

  select r.id, r.listed into v_prev_run, v_prev_listed
    from public.zt_safety_runs r
   where r.kind = p_kind and r.source_ok
   order by r.id desc
   limit 1;

  if v_listed = 0
     or (not coalesce(p_force, false) and v_prev_listed is not null
         and v_listed * 2 < v_prev_listed) then
    insert into public.zt_safety_runs (day, kind, source, listed, added, dropped, source_ok, note)
    values (v_day, p_kind, p_source, v_listed, 0, 0, false,
            'refused: empty or less than half of the previous list');
    return jsonb_build_object('ok', false, 'listed', v_listed,
                              'previous', coalesce(v_prev_listed, 0));
  end if;

  select count(distinct h) into v_added
    from unnest(p_hosts) as h
   where h ~ '^[a-z0-9._-]+$' and length(h) <= 253
     and not exists (select 1 from public.zt_safety_hosts t
                      where t.kind = p_kind and t.host = h);

  if v_prev_run is not null then
    select count(*) into v_dropped
      from public.zt_safety_hosts t
     where t.kind = p_kind and t.last_run = v_prev_run
       and not exists (select 1 from unnest(p_hosts) as h where h = t.host);
  end if;

  insert into public.zt_safety_runs (day, kind, source, listed, added, dropped, source_ok)
  values (v_day, p_kind, p_source, v_listed, v_added, v_dropped, true)
  returning id into v_run;

  insert into public.zt_safety_hosts as t (host, kind, source, first_seen, last_seen, last_run)
  select distinct h, p_kind, p_source, v_day, v_day, v_run
    from unnest(p_hosts) as h
   where h ~ '^[a-z0-9._-]+$' and length(h) <= 253
  on conflict (kind, host) do update
    set last_seen = excluded.last_seen, last_run = excluded.last_run;

  return jsonb_build_object('ok', true, 'day', v_day, 'listed', v_listed,
                            'added', v_added, 'dropped', v_dropped);
end;
$$;

-- The names of the latest good run: what the job builds from when the
-- source is missing.
create or replace function public.zt_safety_latest(p_kind text)
returns setof text language sql stable security definer set search_path = '' as $$
  select t.host
    from public.zt_safety_hosts t
   where t.kind = p_kind
     and t.last_run = (select r.id from public.zt_safety_runs r
                        where r.kind = p_kind and r.source_ok
                        order by r.id desc limit 1);
$$;

-- "create or replace" keeps who may call a function; said again so this
-- file stands alone.
revoke execute on function public.zt_safety_record(text, text, text[], boolean) from public, anon, authenticated;
revoke execute on function public.zt_safety_latest(text) from public, anon, authenticated;
grant execute on function public.zt_safety_record(text, text, text[], boolean) to zt_safety_writer;
grant execute on function public.zt_safety_latest(text) to zt_safety_writer;
