-- Run only in a disposable local PostgreSQL database.
begin;
create function pg_temp.ok(v boolean,label text) returns void
language plpgsql as $$ begin
 if v is distinct from true then raise exception 'FAILED: %',label; end if;
 raise notice 'PASS: %',label;
end $$;
create function pg_temp.denied(query text) returns boolean
language plpgsql as $$ begin execute query; return false;
exception when insufficient_privilege then return true; end $$;

insert into public.gym_chains(id,name) values('scope-fixture','Synthetic Gym');
insert into public.gym_stores(id,chain_id,source_id,name,address,active)
 values('scope-active','scope-fixture','s','Station','PRIVATE ADDRESS',true);
insert into auth.users(id) values
 ('70170000-0000-4000-8000-000000000001'),('70170000-0000-4000-8000-000000000002'),
 ('70170000-0000-4000-8000-000000000003'),('70170000-0000-4000-8000-000000000004');
insert into public.friend_profiles(user_id,display_name,visibility,sharing_consent_version)
 select id,'Synthetic user','friends',1 from auth.users where id::text like '7017%';
insert into public.friend_invite_codes(user_id,short_code)
 values('70170000-0000-4000-8000-000000000002','NEWB2345');
-- A requested this legacy friendship long ago; original acceptance not retained.
insert into public.friend_connections(id,requester,recipient,status,created_at)
 values('7017bbbb-0000-4000-8000-000000000003',
 '70170000-0000-4000-8000-000000000001','70170000-0000-4000-8000-000000000003',
 'accepted',now()-interval '90 days');
update public.friend_connections set accepted_at=null
 where id='7017bbbb-0000-4000-8000-000000000003';

set local role authenticated;
select set_config('request.jwt.claim.sub','70170000-0000-4000-8000-000000000001',true);
select public.request_friend_with_gym_scope('NEWB2345','friend-gym-since-approval-1');
select pg_temp.ok((select requester_gym_ack_at is not null
 and recipient_gym_ack_at is null and accepted_at is null
 from public.friend_connections where recipient='70170000-0000-4000-8000-000000000002'),
 'sending a consented request does not approve it');
select pg_temp.ok(public.my_friend_gym_audience_since() is null,
 'pending and legacy relationships do not auto-enable');
select pg_sleep(.02);
select set_config('request.jwt.claim.sub','70170000-0000-4000-8000-000000000002',true);
select public.accept_friend_with_gym_scope(id,'friend-gym-since-approval-1')
 from public.friend_connections where recipient=auth.uid();
select pg_temp.ok((select accepted_at>created_at and recipient_gym_ack_at is not null
 from public.friend_connections where recipient=auth.uid()), 'server captures actual approval instant');

select set_config('request.jwt.claim.sub','70170000-0000-4000-8000-000000000001',true);
select pg_temp.ok(public.my_friend_gym_audience_since()=
 (select accepted_at from public.friend_connections where recipient='70170000-0000-4000-8000-000000000002'),
 'approval sets cutoff even when requester consented earlier');
select pg_sleep(.02);
select public.acknowledge_existing_friend_gym_scope('friend-gym-since-approval-1');
select pg_temp.ok((select accepted_at is null and requester_gym_ack_at>created_at
 and recipient_gym_ack_at is null from public.friend_connections
 where recipient='70170000-0000-4000-8000-000000000003'),
 'legacy preserves unknown approval and acknowledges only own direction');

reset role;
-- Use precise timestamps on either side of the two distinct cutoffs.
insert into public.friend_workouts(user_id,client_id,performed_at,duration_seconds,sets)
select '70170000-0000-4000-8000-000000000001',id,stamp,60,'[]'::jsonb
from (
 select 'old' id, accepted_at-interval '1 microsecond' stamp
 from public.friend_connections where recipient='70170000-0000-4000-8000-000000000002'
 union all select 'approved',accepted_at
 from public.friend_connections where recipient='70170000-0000-4000-8000-000000000002'
 union all select 'legacy-acked',requester_gym_ack_at+interval '1 microsecond'
 from public.friend_connections where recipient='70170000-0000-4000-8000-000000000003'
) fixture;
insert into public.friend_workout_gym_choices(user_id,client_id,choice_at,gym_name)
 select user_id,client_id,clock_timestamp(),'Synthetic Gym Station' from public.friend_workouts
 where user_id='70170000-0000-4000-8000-000000000001';
select pg_temp.ok(not exists(select 1 from information_schema.columns
 where table_name='friend_workouts' and column_name='shared_gym_name'),
 'legacy wildcard response cannot expose a raw gym name');
set local role authenticated;
select set_config('request.jwt.claim.sub','70170000-0000-4000-8000-000000000002',true);
select pg_temp.ok((select count(*)=3 from public.friend_workouts),
 'normal old workout history remains readable');
select pg_temp.ok((select count(*)=2 from public.visible_friend_workout_gyms(
 (select array_agg(id) from public.friend_workouts))), 'new friend sees gym tags at/after approval only');
select pg_temp.ok(not exists(select 1 from public.visible_friend_workout_gyms(
 (select array_agg(id) from public.friend_workouts where client_id='old'))),
 'an explicitly tagged earlier workout cannot bypass cutoff');
select set_config('request.jwt.claim.sub','70170000-0000-4000-8000-000000000003',true);
select pg_temp.ok((select count(*)=1 from public.visible_friend_workout_gyms(
 (select array_agg(id) from public.friend_workouts))), 'legacy friend sees only after owner acknowledgment');
select pg_temp.ok(public.my_friend_gym_audience_since() is null,
 'legacy direction is not mutual author consent');
select set_config('request.jwt.claim.sub','70170000-0000-4000-8000-000000000001',true);
select public.sync_owned_friend_workouts(
 auth.uid(),jsonb_build_array(jsonb_build_object(
 'friendOwnerUserId',auth.uid(),'date',clock_timestamp()::text,'sets','[]'::jsonb,
 'friendGymChoiceAt',clock_timestamp()::text,'friendGymChoiceStoreId','scope-active',
 'gymName','Address that must not be published')),
 array[]::text[],'7017cccc-0000-4000-8000-000000000001',1);
select set_config('request.jwt.claim.sub','70170000-0000-4000-8000-000000000002',true);
select pg_temp.ok((select count(*)=3 and bool_and(gym_name='Synthetic Gym Station')
 from public.visible_friend_workout_gyms((select array_agg(id) from public.friend_workouts))),
 'real snapshot publisher resolves only canonical store display names in scoped RPC');
select set_config('request.jwt.claim.sub','70170000-0000-4000-8000-000000000004',true);
select pg_temp.ok(not exists(select 1 from public.visible_friend_workout_gyms(
 (select array_agg(id) from public.friend_workouts))), 'outsider sees no gym');
select pg_temp.ok(pg_temp.denied($q$select public.accept_friend_with_gym_scope(
 '7017bbbb-0000-4000-8000-000000000003','friend-gym-since-approval-1')$q$),
 'outsider cannot consent on behalf of any member');
select set_config('request.jwt.claim.sub','70170000-0000-4000-8000-000000000003',true);
delete from public.friend_connections where id='7017bbbb-0000-4000-8000-000000000003';
select pg_temp.ok(not exists(select 1 from public.visible_friend_workout_gyms(
 (select array_agg(id) from public.friend_workouts))), 'removing relationship immediately revokes gym scope');
set local role anon;
select pg_temp.ok(pg_temp.denied('select * from public.visible_friend_workout_gyms(array[]::uuid[])'), 'anonymous scope RPC denied');
rollback;
