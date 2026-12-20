-- TimeSlice shared-session storage. Additive migration; existing watch/checklist data is untouched.
begin;
create table if not exists public.timeslice_cloud_runs (
  pairing_key text primary key check (pairing_key ~ '^[A-Z2-7]{20}$'),
  revision bigint not null check (revision > 0),
  frame jsonb not null,
  updated_at timestamptz not null default clock_timestamp()
);
alter table public.timeslice_cloud_runs enable row level security;
revoke all on table public.timeslice_cloud_runs from public, anon, authenticated;

create or replace function public.timeslice_watch_cloud_get(p_key text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.timeslice_cloud_runs%rowtype;
begin
  if p_key is null or p_key !~ '^[A-Z2-7]{20}$' then raise exception 'Invalid connection key'; end if;
  select * into r from public.timeslice_cloud_runs where pairing_key = p_key;
  return jsonb_build_object('revision',coalesce(r.revision,0),'frame',r.frame,'server_ms',floor(extract(epoch from clock_timestamp())*1000));
end; $$;

create or replace function public.timeslice_watch_cloud_cas(p_key text,p_expected_revision bigint,p_frame jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.timeslice_cloud_runs%rowtype; accepted boolean := false;
begin
  if p_key is null or p_key !~ '^[A-Z2-7]{20}$' or p_expected_revision is null or p_expected_revision < 0
     or p_frame is null or octet_length(p_frame::text)>180000 or jsonb_typeof(p_frame) is distinct from 'object'
     or coalesce(p_frame->>'id','') !~ '^[0-9a-fA-F-]{36}$'
     or coalesce(p_frame->>'status','') not in ('running','paused','finished','archived')
     or jsonb_typeof(p_frame->'activities') is distinct from 'array' then raise exception 'Invalid shared session'; end if;
  if jsonb_array_length(p_frame->'activities') not between 1 and 20 then raise exception 'Invalid activity count'; end if;
  if p_expected_revision=0 then
    insert into public.timeslice_cloud_runs(pairing_key,revision,frame) values(p_key,1,p_frame)
    on conflict(pairing_key) do nothing returning * into r;
    accepted := found;
  else
    update public.timeslice_cloud_runs set revision=revision+1,frame=p_frame,updated_at=clock_timestamp()
      where pairing_key=p_key and revision=p_expected_revision
      and (frame->>'id'=p_frame->>'id' or frame->>'status'='archived')
      returning * into r;
    accepted := found;
  end if;
  if not accepted then select * into r from public.timeslice_cloud_runs where pairing_key=p_key; end if;
  return jsonb_build_object('accepted',accepted,'revision',coalesce(r.revision,0),'frame',r.frame,'server_ms',floor(extract(epoch from clock_timestamp())*1000));
end; $$;
revoke all on function public.timeslice_watch_cloud_get(text),public.timeslice_watch_cloud_cas(text,bigint,jsonb) from public;
grant execute on function public.timeslice_watch_cloud_get(text),public.timeslice_watch_cloud_cas(text,bigint,jsonb) to anon,authenticated;
commit;
