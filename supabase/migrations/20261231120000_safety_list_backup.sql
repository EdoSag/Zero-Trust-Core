-- B-1 backup: every site name ZT Browser's phishing and malware list was
-- built from, kept in our own database (Edo, 2026-12-24: "get the list
-- somehow into our database ... So if we ever lose the source, we still
-- have everything backed up"; built on his "Build it", 2026-12-31).
--
-- The browser's daily "Safety list" job (Zero-Trust-Browser,
-- .github/workflows/safety-list.yml) hands each day's source list to
-- zt_safety_record. When the source is gone, or comes back less than half
-- as long as the day before, the job builds the list from
-- zt_safety_latest instead: the names of the latest good day. A source
-- that really did shrink is accepted by hand (p_force).
--
-- What is stored: public site names and the days the source listed them.
-- No account, device or visited address ever comes here; phones look
-- sites up in their own copy of the list.
--
-- The names come from Phishing.Database, used under the MIT licence:
--   Copyright (c) 2018-2026 Mitchell Krog - @mitchellkrogza
--   Copyright (c) 2018-2026 Nissar Chababy - @funilrys
--   Copyright (c) 2018-2026 Phishing.Database Contributors
--   https://github.com/Phishing-Database/Phishing.Database
--
-- Who gets in: nobody through the API. The job signs in to the database
-- as zt_safety_writer, which holds no grant on any table; it may only
-- call the four functions below. The role cannot sign in until the
-- project owner gives it a password by hand, in the SQL editor:
--   alter role zt_safety_writer login password '...';
-- (never in a migration, a commit or a chat).

create table if not exists public.zt_safety_hosts (
  -- (A counted pattern like {1,253} is a hundred times slower to match.)
  host text not null check (host ~ '^[a-z0-9._-]+$' and length(host) <= 253),
  kind text not null check (kind in ('phishing', 'malware')),
  -- Where the name came from, e.g. 'phishing.database'. Leaves room for
  -- another source, or names added by hand.
  source text not null check (source ~ '^[a-z0-9._-]{1,40}$'),
  first_seen date not null,
  -- The last day a source listed it as active. Null for a name that only
  -- came from a source's archive (zt_safety_seed).
  last_seen date,
  primary key (kind, host)
);
comment on table public.zt_safety_hosts is
  'Site names behind ZT Browser''s safety list. Phishing names: Phishing.Database, MIT licence, Copyright (c) 2018-2026 Mitchell Krog, Nissar Chababy and Phishing.Database Contributors, https://github.com/Phishing-Database/Phishing.Database';

-- One row per run of the job, good or not.
create table if not exists public.zt_safety_runs (
  id bigint generated always as identity primary key,
  run_at timestamptz not null default now(),
  day date not null,
  kind text not null check (kind in ('phishing', 'malware')),
  source text not null check (source ~ '^[a-z0-9._-]{1,40}$'),
  -- Names the source listed, names new to the table, and names of the
  -- previous good run it no longer listed.
  listed integer not null check (listed >= 0),
  added integer not null check (added >= 0),
  dropped integer not null check (dropped >= 0),
  -- False when the source did not answer or its list was refused; the
  -- names were then left as they were.
  source_ok boolean not null,
  note text check (length(note) <= 200)
);
comment on table public.zt_safety_runs is
  'Runs of ZT Browser''s safety list job: what the source listed each day.';

alter table public.zt_safety_hosts enable row level security;
alter table public.zt_safety_runs enable row level security;
-- No policies: nobody but the owner and the service role sees or writes
-- the tables. The job goes through the functions.
revoke all on table public.zt_safety_hosts from public, anon, authenticated;
revoke all on table public.zt_safety_runs from public, anon, authenticated;

do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'zt_safety_writer') then
    create role zt_safety_writer nologin noinherit;
  end if;
end $$;
grant usage on schema public to zt_safety_writer;
-- A day's list is a few hundred thousand names in one call.
alter role zt_safety_writer set statement_timeout = '10min';

-- Records a day's list from one source. Names the pattern does not allow
-- are left out. Returns
--   {"ok": true, "day", "listed", "added", "dropped"}
-- or, when the list is empty or less than half as long as the previous
-- good one, {"ok": false, "listed", "previous"}: the names are then left
-- untouched and the run is logged as refused. p_force takes a shorter
-- list anyway (never an empty one): for a source that really shrank, and
-- for lists whose length swings from day to day.
create or replace function public.zt_safety_record(
  p_kind text, p_source text, p_hosts text[], p_force boolean default false)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_day constant date := (now() at time zone 'utc')::date;
  v_prev_day date;
  v_prev_listed integer;
  v_listed integer;
  v_added integer;
  v_dropped integer := 0;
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

  select r.day, r.listed into v_prev_day, v_prev_listed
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

  if v_prev_day is not null then
    select count(*) into v_dropped
      from public.zt_safety_hosts t
     where t.kind = p_kind and t.last_seen = v_prev_day
       and not exists (select 1 from unnest(p_hosts) as h where h = t.host);
  end if;

  insert into public.zt_safety_hosts as t (host, kind, source, first_seen, last_seen)
  select distinct h, p_kind, p_source, v_day, v_day
    from unnest(p_hosts) as h
   where h ~ '^[a-z0-9._-]+$' and length(h) <= 253
  on conflict (kind, host) do update
    set last_seen = excluded.last_seen
    where t.last_seen is distinct from excluded.last_seen;

  insert into public.zt_safety_runs (day, kind, source, listed, added, dropped, source_ok)
  values (v_day, p_kind, p_source, v_listed, v_added, v_dropped, true);

  return jsonb_build_object('ok', true, 'day', v_day, 'listed', v_listed,
                            'added', v_added, 'dropped', v_dropped);
end;
$$;

-- Logs a run whose source did not answer. The names are left as they are.
create or replace function public.zt_safety_source_failed(p_kind text, p_source text, p_note text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_kind is null or p_kind not in ('phishing', 'malware') then
    raise exception 'unknown kind' using errcode = '22023';
  end if;
  insert into public.zt_safety_runs (day, kind, source, listed, added, dropped, source_ok, note)
  values ((now() at time zone 'utc')::date, p_kind, p_source, 0, 0, 0, false,
          left(coalesce(p_note, 'the source did not answer'), 200));
end;
$$;

-- The names of the latest good run: what the job builds from when the
-- source is missing.
create or replace function public.zt_safety_latest(p_kind text)
returns setof text language sql stable security definer set search_path = '' as $$
  select t.host
    from public.zt_safety_hosts t
   where t.kind = p_kind
     and t.last_seen = (select r.day from public.zt_safety_runs r
                         where r.kind = p_kind and r.source_ok
                         order by r.id desc limit 1);
$$;

-- Loads a source's archive once: names it listed in the past. They are
-- kept with no last_seen day, so they never count as a day's list.
-- Returns how many names were new.
create or replace function public.zt_safety_seed(p_kind text, p_source text, p_hosts text[])
returns integer language plpgsql security definer set search_path = '' as $$
declare
  v_new integer;
begin
  if p_kind is null or p_kind not in ('phishing', 'malware') then
    raise exception 'unknown kind' using errcode = '22023';
  end if;
  if coalesce(cardinality(p_hosts), 0) > 5000000 then
    raise exception 'too many names in one call' using errcode = '22023';
  end if;
  perform pg_advisory_xact_lock(pg_catalog.hashtext('zt_safety_record'));
  insert into public.zt_safety_hosts (host, kind, source, first_seen, last_seen)
  select distinct h, p_kind, p_source, (now() at time zone 'utc')::date, null::date
    from unnest(p_hosts) as h
   where h ~ '^[a-z0-9._-]+$' and length(h) <= 253
  on conflict (kind, host) do nothing;
  get diagnostics v_new = row_count;
  return v_new;
end;
$$;

revoke execute on function public.zt_safety_record(text, text, text[], boolean) from public, anon, authenticated;
revoke execute on function public.zt_safety_source_failed(text, text, text) from public, anon, authenticated;
revoke execute on function public.zt_safety_latest(text) from public, anon, authenticated;
revoke execute on function public.zt_safety_seed(text, text, text[]) from public, anon, authenticated;
grant execute on function public.zt_safety_record(text, text, text[], boolean) to zt_safety_writer;
grant execute on function public.zt_safety_source_failed(text, text, text) to zt_safety_writer;
grant execute on function public.zt_safety_latest(text) to zt_safety_writer;
grant execute on function public.zt_safety_seed(text, text, text[]) to zt_safety_writer;
