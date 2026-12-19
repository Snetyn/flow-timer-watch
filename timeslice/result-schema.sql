-- TimeSlice independent watch: completed-session return mailbox.
-- Run after timeslice/schema.sql. Does not modify checklist or current session tables.
begin;
create table if not exists public.timeslice_watch_results (
  pairing_key text not null check(pairing_key ~ '^[A-Z2-7]{20}$'),
  handoff_id uuid not null,
  report jsonb not null,
  received_at timestamptz not null default now(),
  primary key(pairing_key,handoff_id)
);
alter table public.timeslice_watch_results enable row level security;
revoke all on public.timeslice_watch_results from public, anon, authenticated;
create or replace function public.timeslice_watch_return(p_key text,p_handoff uuid,p_report jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare existing jsonb;
begin
  if p_key is null or p_key !~ '^[A-Z2-7]{20}$' or p_handoff is null or p_report is null or jsonb_typeof(p_report) is distinct from 'object' or octet_length(p_report::text)>100000 then raise exception 'Invalid watch result'; end if;
  insert into public.timeslice_watch_results(pairing_key,handoff_id,report) values(p_key,p_handoff,p_report) on conflict do nothing;
  select report into existing from public.timeslice_watch_results where pairing_key=p_key and handoff_id=p_handoff;
  if existing is distinct from p_report then raise exception 'Result already exists'; end if;
  return jsonb_build_object('accepted',true,'handoff_id',p_handoff);
end; $$;
create or replace function public.timeslice_watch_result(p_key text,p_handoff uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare result jsonb;
begin
  if p_key is null or p_key !~ '^[A-Z2-7]{20}$' or p_handoff is null then raise exception 'Invalid watch result request'; end if;
  select report into result from public.timeslice_watch_results where pairing_key=p_key and handoff_id=p_handoff;
  return jsonb_build_object('report',result);
end; $$;
revoke all on function public.timeslice_watch_return(text,uuid,jsonb), public.timeslice_watch_result(text,uuid) from public;
grant execute on function public.timeslice_watch_return(text,uuid,jsonb), public.timeslice_watch_result(text,uuid) to anon,authenticated;
commit;
