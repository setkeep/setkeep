-- Friend-specific registered gym disclosure. Never expose an unscoped name
-- on the shared workout row, including to legacy clients using SELECT *.
begin;
alter table public.friend_profiles
 add column friend_gym_relationship_scope_version integer not null default 1
 check(friend_gym_relationship_scope_version=1);
alter table public.friend_connections
 add column accepted_at timestamptz,
 add column requester_gym_ack_at timestamptz,
 add column recipient_gym_ack_at timestamptz;

create function public.stamp_friend_approval_time() returns trigger
language plpgsql set search_path='' as $$
begin
 if new.status='accepted' and (tg_op='INSERT' or old.status<>'accepted') then
  new.accepted_at=clock_timestamp();
 elsif new.status<>'accepted' then
  new.accepted_at=null;
  if tg_op='UPDATE' and old.status='accepted' then
   new.requester_gym_ack_at=null;
   new.recipient_gym_ack_at=null;
  end if;
 elsif tg_op='UPDATE' then
  new.accepted_at=old.accepted_at;
 end if;
 return new;
end $$;
create trigger stamp_friend_approval_time before insert or update of status
 on public.friend_connections for each row execute function public.stamp_friend_approval_time();
revoke all on function public.stamp_friend_approval_time() from public,anon,authenticated;

create function public.request_friend_with_gym_scope(code text, scope_version text) returns jsonb
language plpgsql volatile security definer set search_path='' as $$
declare actor uuid:=auth.uid(); target uuid; outcome jsonb;
begin
 if actor is null or scope_version is distinct from 'friend-gym-since-approval-1' then
  raise exception 'Consent version unavailable' using errcode='42501';
 end if;
 outcome:=public.request_friend_v2(code);
 if outcome->>'ok'='true' and outcome->>'status'='pending' then
  target:=public.resolve_friend_invite(code);
  update public.friend_connections
  set requester_gym_ack_at=coalesce(requester_gym_ack_at,clock_timestamp())
  where requester=actor and recipient=target and status='pending';
 end if;
 return outcome;
end $$;

create function public.accept_friend_with_gym_scope(connection_id uuid, scope_version text) returns void
language plpgsql volatile security definer set search_path='' as $$
begin
 if auth.uid() is null or scope_version is distinct from 'friend-gym-since-approval-1' then
  raise exception 'Consent version unavailable' using errcode='42501';
 end if;
 update public.friend_connections
 set status='accepted',recipient_gym_ack_at=clock_timestamp()
 where id=connection_id and recipient=auth.uid() and status='pending';
 if not found then raise exception 'Request not available' using errcode='42501'; end if;
end $$;

create function public.acknowledge_existing_friend_gym_scope(scope_version text) returns void
language plpgsql volatile security definer set search_path='' as $$
declare actor uuid:=auth.uid(); stamp timestamptz:=clock_timestamp();
begin
 if actor is null or scope_version is distinct from 'friend-gym-since-approval-1' then
  raise exception 'Consent version unavailable' using errcode='42501';
 end if;
 update public.friend_connections
 set requester_gym_ack_at=case when requester=actor then
       coalesce(requester_gym_ack_at,stamp) else requester_gym_ack_at end,
     recipient_gym_ack_at=case when recipient=actor then
       coalesce(recipient_gym_ack_at,stamp) else recipient_gym_ack_at end
 where actor in (requester,recipient) and status='accepted';
end $$;

create function public.friend_gym_cutoff(
 owner_id uuid, requester uuid, accepted_at timestamptz,
 requester_ack timestamptz, recipient_ack timestamptz
) returns timestamptz
language sql immutable set search_path='' as $$
 select case when owner_id=requester then
   case when requester_ack is not null then greatest(accepted_at,requester_ack) end
  else
   case when recipient_ack is not null then greatest(accepted_at,recipient_ack) end
  end
$$;
revoke all on function public.friend_gym_cutoff(uuid,uuid,timestamptz,timestamptz,timestamptz)
 from public,anon,authenticated;

create function public.my_friend_gym_audience_since() returns timestamptz
language sql stable security definer set search_path='' as $$
 select min(public.friend_gym_cutoff(
  auth.uid(), c.requester,c.accepted_at,c.requester_gym_ack_at,c.recipient_gym_ack_at))
 from public.friend_connections c join public.friend_profiles p on p.user_id=auth.uid()
 where auth.uid() in(c.requester,c.recipient) and c.status='accepted'
  and p.visibility='friends' and p.sharing_consent_version=1
$$;

create function public.visible_friend_workout_gyms(workout_ids uuid[])
returns table(workout_id uuid, gym_name text)
language sql stable security definer set search_path='' as $$
 select w.id, g.gym_name
 from public.friend_workouts w
 join public.friend_workout_gym_choices g on g.user_id=w.user_id and g.client_id=w.client_id
 join public.friend_profiles p on p.user_id=w.user_id
 join public.friend_connections c on c.status='accepted' and
   ((c.requester=w.user_id and c.recipient=auth.uid()) or
    (c.recipient=w.user_id and c.requester=auth.uid()))
 where cardinality(workout_ids) between 1 and 250
   and w.id=any(workout_ids) and public.can_read_friend_workout(w.id)
   and p.visibility='friends' and p.sharing_consent_version=1
   and g.gym_name is not null
   and w.performed_at>=public.friend_gym_cutoff(
      w.user_id,c.requester,c.accepted_at,c.requester_gym_ack_at,c.recipient_gym_ack_at)
$$;

revoke all on function public.request_friend_with_gym_scope(text,text),
 public.accept_friend_with_gym_scope(uuid,text),
 public.acknowledge_existing_friend_gym_scope(text),
 public.my_friend_gym_audience_since(),
 public.visible_friend_workout_gyms(uuid[]) from public,anon,authenticated;
grant execute on function public.request_friend_with_gym_scope(text,text),
 public.accept_friend_with_gym_scope(uuid,text),
 public.acknowledge_existing_friend_gym_scope(text),
 public.my_friend_gym_audience_since(),
 public.visible_friend_workout_gyms(uuid[]) to authenticated;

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
  )
  insert into public.friend_workout_gym_choices(user_id,client_id,choice_at,gym_name)
  select actor,client_id,choice_at,gym_name from candidates
  where choice_at <= statement_timestamp() + interval '2 minutes'
  on conflict(user_id,client_id) do update
  set choice_at=excluded.choice_at,gym_name=excluded.gym_name
  where public.friend_workout_gym_choices.choice_at<excluded.choice_at;

 end if;
 return jsonb_build_object('accepted',true,'published',sharing_allowed and jsonb_array_length(records)>0);
end $$;


-- Do not preserve a direct or wildcard path around viewer-specific checks.
alter table public.friend_workouts drop column shared_gym_name;
commit;
