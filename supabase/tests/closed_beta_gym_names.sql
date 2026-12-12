-- Disposable database only; synthetic data rolls back.
begin;
create function pg_temp.ok(v boolean,label text) returns void language plpgsql as $$
begin
  if v is distinct from true then raise exception 'FAILED: %',label; end if;
  raise notice 'PASS: %',label;
end $$;
insert into auth.users(id) values
 ('70777777-0000-4000-8000-000000000001'),('70777777-0000-4000-8000-000000000002'),
 ('70777777-0000-4000-8000-000000000003');
insert into public.friend_profiles(user_id,display_name,visibility,sharing_consent_version)
 select id,'Test user','friends',1 from auth.users where id::text like '70777777%';
insert into public.friend_connections(id,requester,recipient,status)
 values('70777777-0000-4000-8000-000000000012','70777777-0000-4000-8000-000000000001','70777777-0000-4000-8000-000000000002','accepted'),
 ('70777777-0000-4000-8000-000000000013','70777777-0000-4000-8000-000000000001','70777777-0000-4000-8000-000000000003','accepted');
insert into public.closed_beta_gym_pairs values('70777777-0000-4000-8000-000000000012',now());
insert into public.gym_chains(id,name) values('closed-beta-fixture','Synthetic Gym');
insert into public.gym_stores(id,chain_id,source_id,name,address,active)
 values('beta-station','closed-beta-fixture','s','Station','DO NOT DISCLOSE ADDRESS',true);
insert into public.friend_workouts(user_id,client_id,performed_at,duration_seconds,sets)
 select '70777777-0000-4000-8000-000000000001',k,now()+t,10,'[]'
 from (values ('historic', interval '-1 day'),('not-seeded',interval '-1 day'),
 ('old-home',interval '-1 day'),('future-home',interval '1 microsecond')) r(k,t);
insert into public.closed_beta_gym_targets(workout_id,preapproved_history)
 select id,true from public.friend_workouts where user_id='70777777-0000-4000-8000-000000000001'
 and client_id in ('historic','old-home');
set local role authenticated;
select set_config('request.jwt.claim.sub','70777777-0000-4000-8000-000000000001',true);
select pg_temp.ok((select count(*)=3 from public.own_closed_beta_gym_targets()),'only preapproved history plus prospective');
select pg_temp.ok(public.sync_own_closed_beta_gyms(auth.uid(),
 '[{"client_id":"historic","store_id":"beta-station","home":false},{"client_id":"not-seeded","store_id":"beta-station","home":false},{"client_id":"old-home","store_id":null,"home":true},{"client_id":"future-home","store_id":null,"home":true}]')=3,
 'sync ignores unseeded backdated record and commits three authorized tags');
select set_config('request.jwt.claim.sub','70777777-0000-4000-8000-000000000002',true);
select pg_temp.ok((select count(*)=3 and count(*) filter(where gym_name='自宅')=2
 and count(*) filter(where gym_name='Synthetic Gym Station')=1
 from public.visible_friend_workout_gyms((select array_agg(id) from public.friend_workouts))),
 'beta friend sees official gym and fixed home labels only');
select set_config('request.jwt.claim.sub','70777777-0000-4000-8000-000000000003',true);
select pg_temp.ok(not exists(select 1 from public.visible_friend_workout_gyms(
 (select array_agg(id) from public.friend_workouts))), 'non-beta friend cannot see historic labels');
reset role;
insert into public.friend_workout_gym_choices(user_id,client_id,choice_at,gym_name)
values('70777777-0000-4000-8000-000000000001','historic',now(),null);
set local role authenticated;
select set_config('request.jwt.claim.sub','70777777-0000-4000-8000-000000000002',true);
select pg_temp.ok((select count(*)=2 from public.visible_friend_workout_gyms(
 (select array_agg(id) from public.friend_workouts))), 'explicit record opt-out beats beta history');
delete from public.friend_connections where id='70777777-0000-4000-8000-000000000012';
select pg_temp.ok(not exists(select 1 from public.visible_friend_workout_gyms(
 (select array_agg(id) from public.friend_workouts))), 'remove friendship disables beta visibility');
rollback;
