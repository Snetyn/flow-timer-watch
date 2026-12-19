-- TimeSlice Watch private session mailbox. Run once in Supabase SQL Editor.
begin;
create table if not exists public.timeslice_watch_mailbox (
  pairing_key text primary key check (pairing_key ~ '^[A-Z2-7]{20}$'),
  revision bigint not null default 0,
  session jsonb,
  received_revision bigint not null default 0
);
alter table public.timeslice_watch_mailbox enable row level security;
revoke all on public.timeslice_watch_mailbox from public, anon, authenticated;

create or replace function public.timeslice_watch_get(p_key text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.timeslice_watch_mailbox%rowtype;
begin
  if p_key is null or p_key !~ '^[A-Z2-7]{20}$' then raise exception 'Invalid pairing key'; end if;
  select * into r from public.timeslice_watch_mailbox where pairing_key = p_key;
  if not found then return jsonb_build_object('revision',0,'session',null,'received_revision',0); end if;
  return jsonb_build_object('revision',r.revision,'session',r.session,'received_revision',r.received_revision);
end; $$;

create or replace function public.timeslice_watch_send(p_key text, p_session jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.timeslice_watch_mailbox%rowtype; a jsonb;
begin
  if p_key is null or p_key !~ '^[A-Z2-7]{20}$' or p_session is null or octet_length(p_session::text)>24000 or jsonb_typeof(p_session) is distinct from 'object' then raise exception 'Invalid session or pairing key'; end if;
  if jsonb_typeof(p_session->'title') is distinct from 'string' or char_length(p_session->>'title') not between 1 and 60 or jsonb_typeof(p_session->'activities') is distinct from 'array' then raise exception 'Invalid session'; end if;
  if jsonb_array_length(p_session->'activities') not between 1 and 20 then raise exception 'Invalid activity count'; end if;
  for a in select value from jsonb_array_elements(p_session->'activities') loop
    if jsonb_typeof(a->'name') is distinct from 'string' or char_length(btrim(a->>'name')) not between 1 and 60 or jsonb_typeof(a->'minutes') is distinct from 'number' or jsonb_typeof(a->'color') is distinct from 'string' or (a->>'color') !~ '^#[0-9a-fA-F]{6}$' then raise exception 'Invalid activity'; end if;
    if (a->>'minutes')::numeric not between 1 and 480 or mod((a->>'minutes')::numeric,1) <> 0 then raise exception 'Invalid duration'; end if;
  end loop;
  insert into public.timeslice_watch_mailbox as m(pairing_key,revision,session) values(p_key,1,p_session)
    on conflict(pairing_key) do update set revision=m.revision+1,session=excluded.session returning * into r;
  return jsonb_build_object('revision',r.revision,'received_revision',r.received_revision);
end; $$;

create or replace function public.timeslice_watch_ack(p_key text, p_revision bigint)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.timeslice_watch_mailbox%rowtype;
begin
  if p_key is null or p_key !~ '^[A-Z2-7]{20}$' or p_revision is null or p_revision<1 then raise exception 'Invalid acknowledgement'; end if;
  update public.timeslice_watch_mailbox set received_revision=greatest(received_revision,p_revision)
  where pairing_key=p_key and p_revision<=revision returning * into r;
  if not found then raise exception 'Session not found'; end if;
  return jsonb_build_object('revision',r.revision,'received_revision',r.received_revision);
end; $$;
revoke all on function public.timeslice_watch_get(text), public.timeslice_watch_send(text,jsonb), public.timeslice_watch_ack(text,bigint) from public;
grant execute on function public.timeslice_watch_get(text), public.timeslice_watch_send(text,jsonb), public.timeslice_watch_ack(text,bigint) to anon, authenticated;
commit;
