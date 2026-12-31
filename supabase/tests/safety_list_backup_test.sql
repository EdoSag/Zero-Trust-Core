-- B-1 backup: a day's list is recorded, a list that shrank is refused, the
-- latest good day can be read back, and only the job's role gets in.
\set ON_ERROR_STOP 1
delete from public.zt_safety_runs;
delete from public.zt_safety_hosts;

-- Day one: four names; names the pattern does not allow are left out.
do $$
declare
  r jsonb;
begin
  r := public.zt_safety_record('phishing', 'phishing.database',
    array['a.example', 'b.example', 'c.example', 'd.example', 'a.example', 'Bad Host', '']);
  assert (r->>'ok')::boolean, 'first list stored';
  assert (r->>'listed')::int = 4 and (r->>'added')::int = 4 and (r->>'dropped')::int = 0,
    'first list counted: ' || r::text;
  assert (select count(*) from public.zt_safety_hosts) = 4, 'four names kept';
  assert (select count(*) from public.zt_safety_hosts where first_seen <> last_seen) = 0,
    'first and last seen on the same day';
  assert (select count(*) from public.zt_safety_latest('phishing')) = 4, 'latest good day';
  assert (select count(*) from public.zt_safety_latest('malware')) = 0, 'kinds are apart';
end $$;

-- Make that run yesterday's, then a day where one name left and one came.
update public.zt_safety_runs set day = day - 1;
update public.zt_safety_hosts set first_seen = first_seen - 1, last_seen = last_seen - 1;
do $$
declare
  r jsonb;
  today constant date := (now() at time zone 'utc')::date;
begin
  r := public.zt_safety_record('phishing', 'phishing.database',
    array['a.example', 'b.example', 'c.example', 'e.example']);
  assert (r->>'ok')::boolean, 'second list stored';
  assert (r->>'listed')::int = 4 and (r->>'added')::int = 1 and (r->>'dropped')::int = 1,
    'second list counted: ' || r::text;
  assert (select count(*) from public.zt_safety_hosts) = 5, 'the record only grows';
  assert (select last_seen from public.zt_safety_hosts where host = 'd.example') = today - 1,
    'a name that left keeps its last day';
  assert (select first_seen from public.zt_safety_hosts where host = 'a.example') = today - 1,
    'first seen is kept';
  assert (select last_seen from public.zt_safety_hosts where host = 'a.example') = today,
    'last seen moves on';
  assert (select array_agg(h order by h) from public.zt_safety_latest('phishing') h)
    = array['a.example', 'b.example', 'c.example', 'e.example'], 'latest is the new day';

  -- The same list again on the same day changes nothing.
  r := public.zt_safety_record('phishing', 'phishing.database',
    array['a.example', 'b.example', 'c.example', 'e.example']);
  assert (r->>'added')::int = 0 and (r->>'dropped')::int = 0, 'same list again: ' || r::text;

  -- A second good run on the same day replaces the day's list: a name the
  -- source dropped between the two is not handed back, and is counted as
  -- dropped once.
  r := public.zt_safety_record('phishing', 'phishing.database',
    array['a.example', 'b.example', 'c.example', 'g.example']);
  assert (r->>'added')::int = 1 and (r->>'dropped')::int = 1, 'second run of the day: ' || r::text;
  assert (select array_agg(h order by h) from public.zt_safety_latest('phishing') h)
    = array['a.example', 'b.example', 'c.example', 'g.example'],
    'latest is the latest run, not the whole day';
  assert (select last_seen from public.zt_safety_hosts where host = 'e.example') = today,
    'a name dropped within the day keeps the day it was listed';
  r := public.zt_safety_record('phishing', 'phishing.database',
    array['a.example', 'b.example', 'c.example', 'e.example']);
  assert (r->>'added')::int = 0 and (r->>'dropped')::int = 1, 'third run of the day: ' || r::text;
  r := public.zt_safety_record('phishing', 'phishing.database',
    array['a.example', 'b.example', 'c.example', 'e.example']);
  assert (r->>'dropped')::int = 0, 'nothing is counted as dropped twice: ' || r::text;
  assert (select array_agg(h order by h) from public.zt_safety_latest('phishing') h)
    = array['a.example', 'b.example', 'c.example', 'e.example'], 'back to the earlier list';
end $$;

-- A list less than half as long is refused and changes no name.
do $$
declare
  r jsonb;
begin
  r := public.zt_safety_record('phishing', 'phishing.database', array['z.example']);
  assert not (r->>'ok')::boolean, 'short list refused';
  assert (r->>'previous')::int = 4, 'says what it was compared with: ' || r::text;
  assert not exists (select 1 from public.zt_safety_hosts where host = 'z.example'),
    'refused names are not kept';
  assert (select count(*) from public.zt_safety_latest('phishing')) = 4,
    'latest good day still there';
  assert (select count(*) from public.zt_safety_runs where not source_ok) = 1, 'refusal logged';

  r := public.zt_safety_record('phishing', 'phishing.database', array[]::text[]);
  assert not (r->>'ok')::boolean, 'empty list refused';
  r := public.zt_safety_record('phishing', 'phishing.database', array[]::text[], true);
  assert not (r->>'ok')::boolean, 'empty list refused even when forced';
  assert (select count(*) from public.zt_safety_runs where not source_ok) = 3, 'refusals logged';

  -- A list whose length swings is taken when forced.
  r := public.zt_safety_record('malware', 'urlhaus', array['m1.example', 'm2.example', 'm3.example']);
  assert (r->>'ok')::boolean, 'malware list stored';
  r := public.zt_safety_record('malware', 'urlhaus', array['m1.example'], true);
  assert (r->>'ok')::boolean and (r->>'dropped')::int = 2, 'short list forced: ' || r::text;
  assert (select count(*) from public.zt_safety_hosts where kind = 'malware') = 3,
    'names that left are kept';
  assert (select array_agg(h) from public.zt_safety_latest('malware') h) = array['m1.example'],
    'the latest malware list is the short one';
  assert (select count(*) from public.zt_safety_hosts where kind = 'phishing') = 6,
    'the other kind is untouched';

  perform public.zt_safety_source_failed('phishing', 'phishing.database', 'HTTP 404');
  assert (select note from public.zt_safety_runs order by id desc limit 1) = 'HTTP 404',
    'a source that did not answer is logged';
  assert (select count(*) from public.zt_safety_latest('phishing')) = 4,
    'and the latest good day is still there';
end $$;

-- The archive: names of the past, never part of a day's list.
do $$
declare
  n integer;
begin
  n := public.zt_safety_seed('phishing', 'phishing.database',
    array['old.example', 'older.example', 'a.example']);
  assert n = 2, 'two archive names were new, got ' || n;
  assert (select last_seen from public.zt_safety_hosts where host = 'old.example') is null,
    'archive names have no last day';
  assert (select last_run from public.zt_safety_hosts where host = 'old.example') is null,
    'nor a run';
  assert (select count(*) from public.zt_safety_latest('phishing')) = 4,
    'archive names are not in the latest list';
  assert (select last_seen from public.zt_safety_hosts where host = 'a.example') is not null,
    'a listed name is not reset by the archive';
end $$;

-- Wrong input.
do $$ begin
  begin
    perform public.zt_safety_record('spam', 'phishing.database', array['a.example']);
    raise exception 'unknown kind accepted';
  exception when invalid_parameter_value then null;
  end;
  begin
    perform public.zt_safety_record('phishing', 'Not A Source', array['a.example', 'b.example']);
    raise exception 'bad source name accepted';
  exception when check_violation then null;
  end;
end $$;

-- Who gets in: the API roles nowhere, the job's role through the functions only.
do $$ begin
  assert not has_table_privilege('anon', 'public.zt_safety_hosts', 'select'), 'anon reads hosts';
  assert not has_table_privilege('authenticated', 'public.zt_safety_hosts', 'select'),
    'apps read hosts';
  assert not has_table_privilege('authenticated', 'public.zt_safety_runs', 'select'),
    'apps read runs';
  assert not has_table_privilege('zt_safety_writer', 'public.zt_safety_hosts',
    'select, insert, update, delete'), 'the job holds a table grant';
  assert not has_table_privilege('zt_safety_writer', 'public.zt_safety_runs',
    'select, insert, update, delete'), 'the job holds a table grant on runs';
  assert not has_table_privilege('zt_safety_writer', 'public.vault_items', 'select'),
    'the job reads vault items';
  assert not has_function_privilege('anon', 'public.zt_safety_record(text,text,text[],boolean)', 'execute'),
    'anon can record';
  assert not has_function_privilege('authenticated', 'public.zt_safety_latest(text)', 'execute'),
    'apps can read the list';
  assert not has_function_privilege('authenticated', 'public.zt_safety_seed(text,text,text[])',
    'execute'), 'apps can seed';
  assert not (select rolcanlogin from pg_roles where rolname = 'zt_safety_writer'),
    'the role can sign in before the owner gives it a password';
  assert (select relrowsecurity from pg_class where oid = 'public.zt_safety_hosts'::regclass),
    'row level security off on hosts';
  assert (select relrowsecurity from pg_class where oid = 'public.zt_safety_runs'::regclass),
    'row level security off on runs';
end $$;

-- As the job's role: the functions work, the tables are closed.
begin;
set local role zt_safety_writer;
do $$
declare
  r jsonb;
begin
  r := public.zt_safety_record('phishing', 'phishing.database',
    array['a.example', 'b.example', 'c.example', 'e.example', 'f.example']);
  assert (r->>'ok')::boolean and (r->>'added')::int = 1, 'the job records: ' || r::text;
  assert (select count(*) from public.zt_safety_latest('phishing')) = 5, 'the job reads back';
  perform public.zt_safety_source_failed('malware', 'urlhaus', 'HTTP 410');
  begin
    perform 1 from public.zt_safety_hosts limit 1;
    raise exception 'the job read the table directly';
  exception when insufficient_privilege then null;
  end;
  begin
    delete from public.zt_safety_runs;
    raise exception 'the job deleted runs';
  exception when insufficient_privilege then null;
  end;
end $$;
rollback;

delete from public.zt_safety_runs;
delete from public.zt_safety_hosts;
\echo safety_list_backup_test: all checks passed
