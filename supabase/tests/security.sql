-- Runs against the local CI schema and stub auth roles. All data is synthetic.
begin;

do $$
begin
  if has_function_privilege('anon',
       'public.claim_motion_summary_attempt(text,text,integer)', 'execute')
     or has_function_privilege('authenticated',
       'public.claim_motion_summary_attempt(text,text,integer)', 'execute')
     or not has_function_privilege('service_role',
       'public.claim_motion_summary_attempt(text,text,integer)', 'execute') then
    raise exception 'Unexpected motion summary claim privileges';
  end if;

  if has_table_privilege('authenticated', 'public.motion_sessions', 'update')
     and exists (select 1 from pg_policies where tablename = 'motion_sessions'
       and cmd in ('UPDATE', 'INSERT', 'ALL')) then
    raise exception 'Clients can write summaries into motion sessions';
  end if;

  -- Every table has row level security, so a missing policy closes a table
  -- instead of opening it.
  if exists (select 1 from pg_tables where schemaname = 'public' and not rowsecurity) then
    raise exception 'A public table has no row level security';
  end if;

  if has_column_privilege('authenticated', 'public.users', 'community_alias', 'insert')
     or has_column_privilege('authenticated', 'public.users', 'community_alias', 'update')
     or has_column_privilege('authenticated', 'public.community_posts', 'likes', 'insert')
     or has_column_privilege('authenticated', 'public.community_comments', 'is_flagged', 'insert')
     or has_table_privilege('authenticated', 'public.community_post_reports', 'insert')
     or has_table_privilege('authenticated', 'public.community_comment_reports', 'insert') then
    raise exception 'Community server-owned fields are writable by clients';
  end if;
end $$;

insert into auth.users (id) values
  ('00000000-0000-0000-0000-000000000001'),
  ('00000000-0000-0000-0000-000000000002');

set local role authenticated;
select set_config('request.jwt.claim.sub',
  '00000000-0000-0000-0000-000000000001', true);
select set_config('request.jwt.claims', '{"is_anonymous":false}', true);

insert into public.users (id, name) values
  ('00000000-0000-0000-0000-000000000001', 'Test Member');
insert into public.community_posts (id, user_id, user_name, content) values
  ('test-post', '00000000-0000-0000-0000-000000000001', 'Test Member', 'Hello');

do $$
declare
  cutoff timestamptz := now() - interval '1 hour';
  old_session jsonb := jsonb_build_object(
    'entity_type', 'motionSession', 'entity_id', 'older-session',
    'operation', 'upsert', 'mutation_id', 'old-write',
    'payload', jsonb_build_object('completed_at', cutoff - interval '1 minute')
  );
  late_session jsonb := jsonb_build_object(
    'entity_type', 'motionSession', 'entity_id', 'offline-session',
    'operation', 'upsert', 'mutation_id', 'late-write',
    'payload', jsonb_build_object('completed_at', cutoff)
  );
  new_session jsonb := jsonb_build_object(
    'entity_type', 'motionSession', 'entity_id', 'newer-session',
    'operation', 'upsert', 'mutation_id', 'new-write',
    'payload', jsonb_build_object('completed_at', cutoff + interval '1 minute')
  );
  deletion_state jsonb;
begin
  perform public.apply_health_mutations(jsonb_build_array(old_session, new_session));
  if public.delete_my_motion_sessions(cutoff) <> 1 then
    raise exception 'The sweep should delete the one older session';
  end if;
  if public.delete_my_motion_sessions(cutoff - interval '1 minute') <> 0 then
    raise exception 'Retrying an older sweep should preserve the newer session';
  end if;

  perform public.apply_health_mutations(jsonb_build_array(old_session, late_session));
  if (select array_agg(id) from public.motion_sessions) is distinct from
       array['newer-session']::text[] then
    raise exception 'Only the session completed after the sweep should remain';
  end if;

  deletion_state := public.get_my_motion_session_deletions(array['older-session']);
  if (deletion_state ->> 'cutoff')::timestamptz is distinct from cutoff
     or deletion_state -> 'deleted_ids' is distinct from '["older-session"]'::jsonb then
    raise exception 'The owner should read the sweep cutoff and requested tombstone';
  end if;
end $$;

select public.apply_health_mutations('[{
  "entity_type":"motionSession", "entity_id":"second-session",
  "operation":"upsert", "mutation_id":"second-write"
}]'::jsonb);

select set_config('request.jwt.claim.sub',
  '00000000-0000-0000-0000-000000000002', true);
insert into public.users (id, name) values
  ('00000000-0000-0000-0000-000000000002', 'Other Member');
select public.report_post('test-post', 'Off topic');

do $$
begin
  if (select reports from public.community_posts where id = 'test-post') <> 1 then
    raise exception 'A submitted report should update moderation state';
  end if;
  if public.get_my_motion_session_deletions(array['older-session'])
       is distinct from '{"cutoff":null,"deleted_ids":[]}'::jsonb then
    raise exception 'Motion deletion state should be scoped to the current owner';
  end if;
end $$;

-- Runs a statement that the current role must not be able to complete.
create function pg_temp.expect_refused(statement text, reason text)
returns void language plpgsql as $$
begin
  begin
    execute statement;
  exception when others then
    return;
  end;
  raise exception 'Allowed: %', reason;
end $$;

-- The second member is signed in here.
do $$
declare
  own constant text := '00000000-0000-0000-0000-000000000002';
  other constant text := '00000000-0000-0000-0000-000000000001';
  affected integer;
begin
  -- Rows of another account are out of reach in every table.
  if exists (select 1 from public.motion_sessions)
     or exists (select 1 from public.users where id = other) then
    raise exception 'Another account''s rows are readable';
  end if;
  perform pg_temp.expect_refused(format(
    'insert into public.logs (id, user_id, title, data) values (''x'', %L, '''', '''')',
    other), 'a log for another account');
  perform pg_temp.expect_refused(format(
    'insert into public.community_user_blocks (blocker_id, blocked_id) values (%L, %L)',
    other, own), 'a block in the name of another account');
  update public.community_posts set content = 'Changed' where id = 'test-post';
  get diagnostics affected = row_count;
  if affected <> 0 then
    raise exception 'Another member''s post was changed';
  end if;
  delete from public.community_posts where id = 'test-post';
  get diagnostics affected = row_count;
  if affected <> 0 then
    raise exception 'Another member''s post was deleted';
  end if;

  -- A mutation for a record id that another account owns is not acknowledged,
  -- so the device keeps it.
  if public.apply_health_mutations('[{
    "entity_type":"motionSession", "entity_id":"newer-session",
    "operation":"upsert", "mutation_id":"foreign"
  }]'::jsonb) <> '[]'::jsonb then
    raise exception 'A write to another account''s record was acknowledged';
  end if;

  -- Text beside the capped payload cannot be used to store more.
  perform pg_temp.expect_refused(format(
    'insert into public.logs (id, user_id, title, data) values (''x'', %L, repeat(''a'', 10001), '''')',
    own), 'an oversized log title');
end $$;

-- Sending the same mutation again changes nothing and is acknowledged again,
-- and an older change never replaces a newer one.
do $$
declare
  newer jsonb := '[{"entity_type":"log","entity_id":"log-1","operation":"upsert",
    "mutation_id":"b","client_updated_at":"2026-01-02T00:00:00Z",
    "payload":{"symptom":"Tremor","severity":"2","time":"new"}}]';
  older jsonb := '[{"entity_type":"log","entity_id":"log-1","operation":"upsert",
    "mutation_id":"a","client_updated_at":"2026-01-01T00:00:00Z",
    "payload":{"symptom":"Tremor","severity":"2","time":"old"}}]';
  removal jsonb := '[{"entity_type":"log","entity_id":"log-1","operation":"delete",
    "mutation_id":"c","client_updated_at":"2026-01-03T00:00:00Z"}]';
begin
  if public.apply_health_mutations(newer) <> '["b"]'::jsonb
     or public.apply_health_mutations(newer) <> '["b"]'::jsonb
     or public.apply_health_mutations(older) <> '["a"]'::jsonb then
    raise exception 'Repeated and older mutations should be acknowledged';
  end if;
  if (select array_agg(event_time) from public.logs) is distinct from array['new'] then
    raise exception 'The newest change should win exactly once';
  end if;
  perform public.apply_health_mutations(removal);
  perform public.apply_health_mutations(newer);
  if exists (select 1 from public.logs) then
    raise exception 'A repeated older change brought back a deleted record';
  end if;
end $$;

-- A post that is sent again under its id is published and counted once.
do $$
begin
  for attempt in 1..12 loop
    insert into public.community_posts (id, user_id, user_name, content)
    values ('retried-post', '00000000-0000-0000-0000-000000000002',
      'Other Member', 'Hello again')
    on conflict (id) do nothing;
  end loop;
  insert into public.community_posts (id, user_id, user_name, content)
  values ('next-post', '00000000-0000-0000-0000-000000000002',
    'Other Member', 'Another one');
  if (select count(*) from public.community_posts where user_id =
      '00000000-0000-0000-0000-000000000002') <> 2 then
    raise exception 'A repeated post should be stored once';
  end if;
  for number in 1..8 loop
    insert into public.community_posts (id, user_id, user_name, content)
    values ('post-' || number, '00000000-0000-0000-0000-000000000002',
      'Other Member', 'Hello');
  end loop;
end $$;
select pg_temp.expect_refused($s$
  insert into public.community_posts (id, user_id, user_name, content)
  values ('post-9', '00000000-0000-0000-0000-000000000002', 'Other Member', 'Hello')
$s$, 'an eleventh post in one hour');

-- A profile name cannot imitate the alias of another member.
update public.users set name = 'Member 123456'
  where id = '00000000-0000-0000-0000-000000000002';
insert into public.community_comments (id, post_id, user_id, user_name, content)
values ('comment-1', 'test-post', '00000000-0000-0000-0000-000000000002',
  'Member 123456', 'Hello');
do $$
begin
  if (select user_name from public.community_comments where id = 'comment-1')
     <> 'Member' then
    raise exception 'A name that imitates an alias was shown';
  end if;
end $$;

-- A name that contains a title inside a longer word is an ordinary name. A
-- title as a word of its own is replaced.
do $$
declare
  own constant text := '00000000-0000-0000-0000-000000000002';
  example record;
  shown text;
begin
  for example in
    select * from (values
      ('Jane Stafford', true), ('Nursel Kaya', true), ('Drew Clinicke', true),
      ('Support', false), ('ParkiWellHelp', false), ('Dr. Jane', false),
      ('Clinic_Staff', false), ('SupportTeam', false), ('admin1', false),
      ('Two Nurses', false)
    ) as names (name, is_shown)
  loop
    update public.users set name = example.name where id = own;
    -- The app asks for the name that was stored.
    insert into public.community_comments
      (id, post_id, user_id, user_name, content)
    values ('named', 'test-post', own, example.name, 'Hello')
    on conflict (id) do nothing
    returning user_name into shown;
    if shown is distinct from
      (case when example.is_shown then example.name else 'Member' end)
    then
      raise exception 'The name % was stored as %', example.name, shown;
    end if;
    delete from public.community_comments where id = 'named';
  end loop;
end $$;

-- A member who is blocked again stays blocked, without an error.
do $$
declare
  own constant text := '00000000-0000-0000-0000-000000000002';
begin
  for attempt in 1..2 loop
    insert into public.community_user_blocks (blocker_id, blocked_id)
    values (own, 'blocked-member')
    on conflict (blocker_id, blocked_id) do nothing;
  end loop;
  if (select count(*) from public.community_user_blocks
      where blocker_id = own and blocked_id = 'blocked-member') <> 1 then
    raise exception 'A repeated block should be stored once';
  end if;
end $$;

-- A post that moderation has hidden cannot be read, liked, or answered.
reset role;
update public.community_posts set is_hidden = true where id = 'test-post';
set local role authenticated;
do $$
begin
  if exists (select 1 from public.community_posts where id = 'test-post') then
    raise exception 'A hidden post is readable by other members';
  end if;
end $$;
select pg_temp.expect_refused($s$
  insert into public.community_post_likes (post_id, user_id)
  values ('test-post', '00000000-0000-0000-0000-000000000002')
$s$, 'a like on a hidden post');
select pg_temp.expect_refused($s$
  insert into public.community_comments (id, post_id, user_id, user_name, content)
  values ('comment-2', 'test-post', '00000000-0000-0000-0000-000000000002', 'x', 'Hi')
$s$, 'a comment on a hidden post');

-- An anonymous session has the authenticated role and still gets nothing.
select set_config('request.jwt.claims', '{"is_anonymous":true}', true);
do $$
begin
  if exists (select 1 from public.community_posts) then
    raise exception 'An anonymous session can read the community';
  end if;
end $$;
select pg_temp.expect_refused(
  $s$select public.apply_health_mutations('[]'::jsonb)$s$,
  'health data from an anonymous session');
select pg_temp.expect_refused(
  $s$select public.report_post('next-post', '')$s$,
  'a report from an anonymous session');
select pg_temp.expect_refused($s$
  insert into public.community_user_blocks (blocker_id, blocked_id)
  values ('00000000-0000-0000-0000-000000000002', 'x')
$s$, 'a block from an anonymous session');
select pg_temp.expect_refused($s$
  insert into public.community_group_memberships (group_id, user_id)
  values ('x', '00000000-0000-0000-0000-000000000002')
$s$, 'a membership from an anonymous session');
select set_config('request.jwt.claims', '{"is_anonymous":false}', true);

reset role;
insert into public.motion_summary_attempt_events (user_id, attempted_at)
select '00000000-0000-0000-0000-000000000001'::uuid, now()
from generate_series(1, 19);

set local role service_role;
do $$
begin
  if not public.claim_motion_summary_attempt(
    'newer-session', '00000000-0000-0000-0000-000000000001', 3
  ) then
    raise exception 'The twentieth summary attempt should be available';
  end if;
  if public.claim_motion_summary_attempt(
    'second-session', '00000000-0000-0000-0000-000000000001', 3
  ) then
    raise exception 'The rolling quota should cap the account at twenty attempts';
  end if;
end $$;

reset role;
delete from auth.users where id = '00000000-0000-0000-0000-000000000001';
do $$
begin
  if exists (select 1 from public.users where id = '00000000-0000-0000-0000-000000000001')
     or exists (select 1 from public.motion_sessions)
     or exists (select 1 from public.community_posts where user_id =
       '00000000-0000-0000-0000-000000000001')
     or exists (select 1 from public.motion_history_deletions)
     or exists (select 1 from public.motion_summary_attempt_events)
     or exists (select 1 from public.community_write_audit where user_id =
       '00000000-0000-0000-0000-000000000001') then
    raise exception 'Deleting the test auth identity should cascade to account data';
  end if;
end $$;

rollback;
