-- Synthetic fixtures only. Run against a disposable local PostgreSQL database.
begin;
create function pg_temp.ok(v boolean,label text) returns void language plpgsql as $$
begin if v is distinct from true then raise exception 'FAILED: %',label; end if; raise notice 'PASS: %',label; end $$;
create function pg_temp.denied(q text) returns boolean language plpgsql as $$
begin execute q; return false; exception when insufficient_privilege then return true; end $$;
create function pg_temp.record(day integer,store text default null, age interval default null)
returns jsonb language sql volatile as $$
 select jsonb_build_object('friendOwnerUserId',auth.uid(),
  'date',format('2026-10-%sT12:00:00.000',lpad(day::text,2,'0')),
  'durationSeconds',60,'sets','[]'::jsonb,'gymName','UNSHARED STREET ADDRESS')
  || case when age is null then '{}'::jsonb else
   jsonb_build_object('friendGymChoiceAt',(now()-age)::text,'friendGymChoiceStoreId',store)
  end
$$;
create function pg_temp.send(records jsonb,revision bigint default 1,device uuid default '775dbef0-0000-4000-8000-000000000001')
returns jsonb language sql as $$
 select public.sync_owned_friend_workouts(auth.uid(),records,array[]::text[],device,revision)
$$;

insert into public.gym_chains (id,name) values ('friend-gym-fixture','Synthetic Gym');
insert into public.gym_stores (id,chain_id,source_id,name,address,active) values
('friend-gym-a','friend-gym-fixture','a','Station','PRIVATE STREET',true),
('friend-gym-b','friend-gym-fixture','b','North','SECOND STREET',true),
('friend-gym-closed','friend-gym-fixture','closed','Closed','CLOSED ADDRESS',false);
insert into auth.users(id) values
('775e0000-0000-4000-8000-000000000001'),('775e0000-0000-4000-8000-000000000002'),
('775e0000-0000-4000-8000-000000000003'),('775e0000-0000-4000-8000-000000000004');
insert into public.friend_profiles(user_id,display_name,visibility,sharing_consent_version) values
('775e0000-0000-4000-8000-000000000001','Choice owner','friends',1),
('775e0000-0000-4000-8000-000000000002','Accepted friend','friends',1),
('775e0000-0000-4000-8000-000000000003','Pending friend','friends',1),
('775e0000-0000-4000-8000-000000000004','Private owner','private',1);
insert into public.friend_connections(requester,recipient,status) values
('775e0000-0000-4000-8000-000000000001','775e0000-0000-4000-8000-000000000002','accepted'),
('775e0000-0000-4000-8000-000000000001','775e0000-0000-4000-8000-000000000003','pending');
insert into public.friend_workouts(user_id,client_id,performed_at,duration_seconds,sets)
 values ('775e0000-0000-4000-8000-000000000001','2026-10-01T12:00:00.000',now(),60,'[]');
select pg_temp.ok((select shared_gym_name is null from public.friend_workouts where client_id='2026-10-01T12:00:00.000'),'existing rows have no shared gym');

set local role authenticated;
select set_config('request.jwt.claim.sub','775e0000-0000-4000-8000-000000000001',true);
select pg_temp.send(jsonb_build_array(pg_temp.record(1), pg_temp.record(2,'friend-gym-a','4 minutes'),pg_temp.record(3,'not-registered','4 minutes'),pg_temp.record(4,'friend-gym-closed','4 minutes'),pg_temp.record(5,'friend-gym-b','4 minutes'),pg_temp.record(6,'friend-gym-b','-4 minutes')));
select pg_temp.ok((select count(*)=2 from public.friend_workouts where shared_gym_name is not null),'only explicit active gym choices are eligible');
select pg_temp.ok((select shared_gym_name='Synthetic Gym Station' from public.friend_workouts where client_id='2026-10-02T12:00:00.000'),'only authoritative gym name, not address or private input');
select pg_temp.ok(pg_temp.denied('select * from public.friend_workout_gym_choices'),'internal choices are not selectable even by account owner');
select pg_temp.ok(pg_temp.denied('update public.friend_workouts set shared_gym_name=''anything'''),'direct update to a friend snapshot is unavailable');

select set_config('request.jwt.claim.sub','775e0000-0000-4000-8000-000000000002',true);
select pg_temp.ok((select count(*)=2 from public.friend_workouts where shared_gym_name is not null),'accepted friend sees the two names');
select pg_temp.ok(pg_temp.denied($q$select public.sync_owned_friend_workouts('775e0000-0000-4000-8000-000000000001','[]','{}','775dbef0-0000-4000-8000-000000000001',2)$q$),'friend cannot alter another member choice');
select set_config('request.jwt.claim.sub','775e0000-0000-4000-8000-000000000003',true);
select pg_temp.ok((select count(*)=0 from public.friend_workouts),'pending friend cannot see workouts or their locations');
select set_config('request.jwt.claim.sub','775e0000-0000-4000-8000-000000000004',true);
select pg_temp.send(jsonb_build_array(pg_temp.record(2,'friend-gym-a','3 minutes')));
select pg_temp.ok((select count(*)=0 from public.friend_workouts),'private profile cannot publish locations');

select set_config('request.jwt.claim.sub','775e0000-0000-4000-8000-000000000001',true);
select pg_temp.send(jsonb_build_array(pg_temp.record(2,null,'2 minutes')),2);
select pg_temp.send(jsonb_build_array(pg_temp.record(2,'friend-gym-a','4 minutes')),1,'775dbef0-0000-4000-8000-000000000002');
select pg_temp.ok((select shared_gym_name is null from public.friend_workouts where client_id='2026-10-02T12:00:00.000'),'stale second-device opt-in cannot undo withdrawal');
select pg_temp.send(jsonb_build_array(pg_temp.record(2,'friend-gym-b','1 minute')),3);
select pg_temp.ok((select shared_gym_name='Synthetic Gym North' from public.friend_workouts where client_id='2026-10-02T12:00:00.000'),'a fresh explicit choice may share a new registered gym');
select public.sync_owned_friend_workouts(auth.uid(),'[]',array['2026-10-02T12:00:00.000'],'775dbef0-0000-4000-8000-000000000001',4);
select pg_temp.send(jsonb_build_array(pg_temp.record(2,'friend-gym-b','1 minute')),2,'775dbef0-0000-4000-8000-000000000002');
select pg_temp.ok((select shared_gym_name is null from public.friend_workouts where client_id='2026-10-02T12:00:00.000'),'restoring or replaying a deleted workout cannot reset old gym consent');
update public.friend_profiles set visibility='private' where user_id=auth.uid();
select set_config('request.jwt.claim.sub','775e0000-0000-4000-8000-000000000002',true);
select pg_temp.ok((select count(*)=0 from public.friend_workouts),'withdrawal of all friend sharing hides old location too');
set local role anon;
select pg_temp.ok(pg_temp.denied('select * from public.friend_workouts'),'anonymous cannot see workout locations');
reset role;
delete from public.friend_profiles where user_id='775e0000-0000-4000-8000-000000000001';
select pg_temp.ok((select count(*)=0 from public.friend_workout_gym_choices),'account cleanup removes private choice metadata');
rollback;
