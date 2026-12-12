-- Closed beta only. Deployment must seed an explicitly approved snapshot.
begin;
create table public.closed_beta_gym_pairs (
  connection_id uuid primary key references public.friend_connections(id) on delete cascade,
  enabled_at timestamptz not null
);
create table public.closed_beta_gym_targets (
  workout_id uuid primary key references public.friend_workouts(id) on delete cascade,
  preapproved_history boolean not null default false,
  gym_name text check (gym_name is null or char_length(gym_name) between 1 and 200)
);
alter table public.closed_beta_gym_pairs enable row level security;
alter table public.closed_beta_gym_targets enable row level security;
revoke all on public.closed_beta_gym_pairs, public.closed_beta_gym_targets from public, anon, authenticated;

create function public.own_closed_beta_gym_targets()
returns table(client_id text)
language sql stable security definer set search_path='' as $$
  select w.client_id
  from public.friend_workouts w
  left join public.closed_beta_gym_targets t on t.workout_id=w.id
  join public.friend_profiles p on p.user_id=w.user_id
  where w.user_id=auth.uid() and p.visibility='friends' and p.sharing_consent_version=1
    and exists (
      select 1 from public.closed_beta_gym_pairs b join public.friend_connections c on c.id=b.connection_id
      where c.status='accepted' and w.user_id in (c.requester,c.recipient)
        and (t.preapproved_history or w.performed_at>=b.enabled_at)
    )
  order by w.client_id
$$;

create function public.sync_own_closed_beta_gyms(expected_owner uuid, entries jsonb)
returns integer
language plpgsql volatile security definer set search_path='' as $$
declare actor uuid:=auth.uid(); permitted boolean; affected integer;
begin
  if actor is null or actor is distinct from expected_owner then
    raise exception 'Authenticated owner required' using errcode='42501';
  end if;
  if entries is null or jsonb_typeof(entries)<>'array' then
    raise exception 'Entries must be an array' using errcode='22023';
  end if;
  if jsonb_array_length(entries)>100 or exists(
    select 1 from jsonb_array_elements(entries) r
    where jsonb_typeof(r)<>'object' or jsonb_typeof(r->'client_id') is distinct from 'string'
      or length(r->>'client_id') not between 1 and 80
      or coalesce(jsonb_typeof(r->'store_id'),'missing') not in ('null','string')
      or coalesce(length(r->>'store_id'),1) not between 1 and 180
      or jsonb_typeof(r->'home') is distinct from 'boolean'
      or ((r->>'home')='true' and r->>'store_id' is not null)
  ) or (select count(distinct r->>'client_id') from jsonb_array_elements(entries) r)<>jsonb_array_length(entries) then
    raise exception 'Invalid entries' using errcode='22023';
  end if;
  select visibility='friends' and sharing_consent_version=1 into permitted
    from public.friend_profiles where user_id=actor for update;
  if permitted is not true or not exists(
      select 1 from public.closed_beta_gym_pairs b join public.friend_connections c on c.id=b.connection_id
      where c.status='accepted' and actor in(c.requester,c.recipient)
  ) then return 0; end if;
  with incoming as (
    select w.id, case when r.home then '自宅'
      else left(nullif(btrim(concat_ws(' ',c.name,s.name)),''),200) end as canonical_name
    from jsonb_to_recordset(entries) r(client_id text,store_id text,home boolean)
    join public.friend_workouts w on w.user_id=actor and w.client_id=r.client_id
    left join public.closed_beta_gym_targets t on t.workout_id=w.id
    left join public.gym_stores s on s.id=r.store_id and s.active
    left join public.gym_chains c on c.id=s.chain_id
    where exists (
      select 1 from public.closed_beta_gym_pairs b join public.friend_connections rel on rel.id=b.connection_id
      where rel.status='accepted' and actor in (rel.requester,rel.recipient)
        and (t.preapproved_history or w.performed_at>=b.enabled_at)
    )
  )
  insert into public.closed_beta_gym_targets as target(workout_id,gym_name)
    select id,canonical_name from incoming
  on conflict (workout_id) do update set gym_name=excluded.gym_name
    where target.gym_name is distinct from excluded.gym_name;
  get diagnostics affected=row_count;
  return affected;
end $$;

create or replace function public.my_friend_gym_audience_since() returns timestamptz
language sql stable security definer set search_path='' as $$
  select min(least(b.enabled_at,public.friend_gym_cutoff(
    auth.uid(),c.requester,c.accepted_at,c.requester_gym_ack_at,c.recipient_gym_ack_at)))
  from public.friend_connections c
  join public.friend_profiles p on p.user_id=auth.uid()
  left join public.closed_beta_gym_pairs b on b.connection_id=c.id
  where auth.uid() in(c.requester,c.recipient) and c.status='accepted'
    and p.visibility='friends' and p.sharing_consent_version=1
$$;

create or replace function public.visible_friend_workout_gyms(workout_ids uuid[])
returns table(workout_id uuid,gym_name text)
language sql stable security definer set search_path='' as $$
  select w.id, v.name
  from public.friend_workouts w
  join public.friend_profiles p on p.user_id=w.user_id
  join public.friend_connections c on c.status='accepted' and
    ((c.requester=w.user_id and c.recipient=auth.uid()) or (c.recipient=w.user_id and c.requester=auth.uid()))
  left join public.friend_workout_gym_choices g on g.user_id=w.user_id and g.client_id=w.client_id
  left join public.closed_beta_gym_pairs b on b.connection_id=c.id
  left join public.closed_beta_gym_targets t on t.workout_id=w.id and b.connection_id is not null
  cross join lateral (select case
    when g.client_id is not null then
      case when w.performed_at>=public.friend_gym_cutoff(
        w.user_id,c.requester,c.accepted_at,c.requester_gym_ack_at,c.recipient_gym_ack_at)
        or (b.connection_id is not null and (t.preapproved_history or w.performed_at>=b.enabled_at))
      then g.gym_name end
    else case when t.preapproved_history or w.performed_at>=b.enabled_at then t.gym_name end end as name) v
  where cardinality(workout_ids) between 1 and 250 and w.id=any(workout_ids)
    and public.can_read_friend_workout(w.id) and p.visibility='friends'
    and p.sharing_consent_version=1 and v.name is not null
$$;

revoke all on function public.own_closed_beta_gym_targets(),
  public.sync_own_closed_beta_gyms(uuid,jsonb) from public,anon,authenticated;
grant execute on function public.own_closed_beta_gym_targets(),
  public.sync_own_closed_beta_gyms(uuid,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
