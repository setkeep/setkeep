-- Per-workout opt-in for the canonical name of a registered gym.
-- Never backfill: existing workouts remain private with respect to location.
begin;
alter table public.friend_workouts add column shared_gym_name text
 check (shared_gym_name is null or char_length(shared_gym_name) between 1 and 200);

alter table public.friend_profiles
 add column friend_workout_gym_choice_version integer not null default 1
 check (friend_workout_gym_choice_version=1);

-- Internal ordering/withdrawal metadata is not part of the friend record.
create table public.friend_workout_gym_choices (
 user_id uuid not null references public.friend_profiles(user_id) on delete cascade,
 client_id text not null,
 choice_at timestamptz not null,
 gym_name text check (gym_name is null or char_length(gym_name) between 1 and 200),
 primary key(user_id,client_id)
);
alter table public.friend_workout_gym_choices enable row level security;
revoke all on public.friend_workout_gym_choices from public,anon,authenticated;

-- Delete/undo can replay a workout, but must not silently replay its location.
create function public.forget_deleted_friend_workout_gym() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 insert into public.friend_workout_gym_choices(user_id,client_id,choice_at,gym_name)
 select old.user_id,old.client_id,statement_timestamp(),null
 where exists(select 1 from public.friend_profiles where user_id=old.user_id)
 on conflict(user_id,client_id) do update
 set gym_name=null,choice_at=greatest(public.friend_workout_gym_choices.choice_at,excluded.choice_at);
 return old;
end $$;
revoke all on function public.forget_deleted_friend_workout_gym() from public,anon,authenticated;
create trigger friend_workout_forget_gym after delete on public.friend_workouts
 for each row execute function public.forget_deleted_friend_workout_gym();

create or replace function public.sync_owned_friend_workouts(
 expected_owner uuid, records jsonb, deleted_client_ids text[],
 device_id uuid, revision bigint
) returns jsonb
language plpgsql volatile security definer set search_path='' as $$
declare actor uuid:=auth.uid(); sharing_allowed boolean; accepted boolean;
begin
 if actor is null or expected_owner is distinct from actor then
  raise exception 'Authenticated owner required' using errcode='42501';
 end if;
 if device_id is null or revision is null or revision<0 then
  raise exception 'Device and nonnegative revision required' using errcode='22023';
 end if;
 if records is null or jsonb_typeof(records)<>'array' then
  raise exception 'Array required' using errcode='22023';
 end if;
 if deleted_client_ids is null or exists(
  select 1 from unnest(deleted_client_ids) id where id is null or btrim(id)=''
 ) then raise exception 'Deletion IDs required' using errcode='22023'; end if;
 -- Validate every record before metadata, deletion or publication can change.
 if exists(select 1 from jsonb_array_elements(records) r where
  jsonb_typeof(r)<>'object' or
  r->>'friendOwnerUserId' is distinct from actor::text or
  jsonb_typeof(r->'date') is distinct from 'string' or btrim(r->>'date')='' or
  jsonb_typeof(r->'sets') is distinct from 'array' or
  coalesce((r->>'durationSeconds')::integer,0)<0
 ) then raise exception 'Owned workout required' using errcode='22023'; end if;
 perform (r->>'date')::timestamptz from jsonb_array_elements(records) r;
 -- Empty devices never clear an existing owner's social history.
 if jsonb_array_length(records)=0 and cardinality(deleted_client_ids)=0 then
  return jsonb_build_object('accepted',true,'published',false);
 end if;
 select visibility='friends' and sharing_consent_version=1 into sharing_allowed
 from public.friend_profiles where user_id=actor for update;
 if not found then return jsonb_build_object('accepted',false,'published',false); end if;
 insert into public.friend_snapshot_versions(user_id,device_id,stored_revision)
 values(actor,device_id,revision)
 on conflict on constraint friend_snapshot_versions_pkey do update
 set stored_revision=excluded.stored_revision
 where public.friend_snapshot_versions.stored_revision<=excluded.stored_revision
 returning true into accepted;
 if accepted is not true then return jsonb_build_object('accepted',false,'published',false); end if;
 delete from public.friend_workouts
 where user_id=actor and client_id=any(deleted_client_ids);
 -- Retain pre-existing/shared records absent from this device's owned subset.
 -- Private profiles are never enabled or given new workout contents here.
 if sharing_allowed then
  insert into public.friend_workouts(user_id,client_id,performed_at,duration_seconds,sets)
  select actor,r->>'date',(r->>'date')::timestamptz,
   coalesce((r->>'durationSeconds')::integer,0),r->'sets'
  from jsonb_array_elements(records) r
  where not (r->>'date'=any(deleted_client_ids))
  on conflict(user_id,client_id) do update set
   performed_at=excluded.performed_at,duration_seconds=excluded.duration_seconds,sets=excluded.sets;

  -- A newer explicit choice wins even when older devices replay full history.
  -- Name resolution is server-side; no private input or address is shared.
  with candidates as (
   select r->>'date' as client_id,(r->>'friendGymChoiceAt')::timestamptz as choice_at,
    left(nullif(btrim(concat_ws(' ',c.name,s.name)),''),200) as gym_name
   from jsonb_array_elements(records) r
   left join public.gym_stores s on s.id=r->>'friendGymChoiceStoreId' and s.active
   left join public.gym_chains c on c.id=s.chain_id
   where jsonb_typeof(r->'friendGymChoiceAt')='string'
    and not (r->>'date'=any(deleted_client_ids))
  ), saved as (
   insert into public.friend_workout_gym_choices(user_id,client_id,choice_at,gym_name)
   select actor,client_id,choice_at,gym_name from candidates
   where choice_at <= statement_timestamp() + interval '2 minutes'
   on conflict(user_id,client_id) do update
   set choice_at=excluded.choice_at,gym_name=excluded.gym_name
   where public.friend_workout_gym_choices.choice_at<excluded.choice_at
   returning client_id,gym_name
  )
  update public.friend_workouts w set shared_gym_name=saved.gym_name
  from saved where w.user_id=actor and w.client_id=saved.client_id
   and w.shared_gym_name is distinct from saved.gym_name;
 end if;
 return jsonb_build_object('accepted',true,'published',sharing_allowed and jsonb_array_length(records)>0);
end $$;

commit;
