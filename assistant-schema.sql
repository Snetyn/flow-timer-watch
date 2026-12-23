-- Flow Assistant conversation and atomic checklist action RPCs.
-- Apply only to the same project that already has public.flow_checklists.
-- Assistant messages are written by the authorized database assistant, never by the public browser.
create schema if not exists flow_assistant_private;
revoke all on schema flow_assistant_private from public, anon, authenticated;
create table if not exists flow_assistant_private.messages (
 token_hash bytea not null references public.flow_checklists(token_hash) on delete cascade,
 id text not null check (id ~ '^[A-Za-z0-9_-]{1,80}$'),
 role text not null check (role in ('user','assistant')),
 body text not null check (char_length(body) between 1 and 4000),
 action text check (action is null or char_length(action) between 1 and 120),
 created_at timestamptz not null default now(),
 primary key (token_hash,id)
);
alter table flow_assistant_private.messages enable row level security;
revoke all on flow_assistant_private.messages from public, anon, authenticated;
create index if not exists flow_assistant_message_time on flow_assistant_private.messages(token_hash,created_at desc);
create or replace function public.flow_assistant_get(p_token text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare h bytea; result jsonb;
begin
 if p_token is null or p_token !~ '^[a-fA-F0-9-]{36}$' then raise exception 'Invalid checklist key' using errcode='22023'; end if;
 h := pg_catalog.sha256(pg_catalog.convert_to(p_token,'UTF8'));
 if not exists(select 1 from public.flow_checklists c where c.token_hash=h) then raise exception 'Unknown checklist' using errcode='42501'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('id',m.id,'role',m.role,'body',m.body,'action',m.action,'at',m.created_at) order by m.created_at,m.id),'[]'::jsonb) into result from (select id,role,body,action,created_at from flow_assistant_private.messages where token_hash=h order by created_at desc,id desc limit 40) m;
 return jsonb_build_object('messages',result);
end $$;
create or replace function public.flow_assistant_send(p_token text,p_id text,p_text text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare h bytea;
begin
 if p_token is null or p_token !~ '^[a-fA-F0-9-]{36}$' then raise exception 'Invalid checklist key' using errcode='22023'; end if;
 h := pg_catalog.sha256(pg_catalog.convert_to(p_token,'UTF8'));
 if not exists(select 1 from public.flow_checklists c where c.token_hash=h) then raise exception 'Unknown checklist' using errcode='42501'; end if;
 if p_id is null or p_id !~ '^[A-Za-z0-9_-]{1,80}$' or p_text is null or char_length(btrim(p_text)) not between 1 and 4000 then raise exception 'Invalid message' using errcode='22023'; end if;
 insert into flow_assistant_private.messages(token_hash,id,role,body) values(h,p_id,'user',btrim(p_text)) on conflict(token_hash,id) do nothing;
 return public.flow_assistant_get(p_token);
end $$;
revoke all on function public.flow_assistant_get(text), public.flow_assistant_send(text,text,text) from public;
grant execute on function public.flow_assistant_get(text), public.flow_assistant_send(text,text,text) to anon,authenticated;

create or replace function public.flow_assistant_add_task(p_token text,p_id text,p_text text) returns jsonb
language plpgsql security definer set search_path = '' as $$
declare h bytea; current_tasks jsonb;
begin
 if p_token is null or p_token !~ '^[a-fA-F0-9-]{36}$' then raise exception 'Invalid checklist key' using errcode='22023'; end if;
 if p_id is null or p_id !~ '^[A-Za-z0-9_-]{1,80}$' or p_text is null or char_length(btrim(p_text)) not between 1 and 120 then raise exception 'Invalid task' using errcode='22023'; end if;
 h := pg_catalog.sha256(pg_catalog.convert_to(p_token,'UTF8'));
 select c.tasks into current_tasks from public.flow_checklists c where c.token_hash=h for update;
 if not found then raise exception 'Unknown checklist' using errcode='42501'; end if;
 if exists(select 1 from jsonb_array_elements(current_tasks) t where t->>'id'=p_id or (t->>'text'=btrim(p_text) and t->>'done'='false')) then return public.flow_checklist_get(p_token); end if;
 if jsonb_array_length(current_tasks)>=50 then raise exception 'Checklist full' using errcode='22023'; end if;
 update public.flow_checklists c set tasks=c.tasks||jsonb_build_array(jsonb_build_object('id',p_id,'text',btrim(p_text),'done',false)),updated_at=now() where c.token_hash=h;
 return public.flow_checklist_get(p_token);
end $$;
revoke all on function public.flow_assistant_add_task(text,text,text) from public;
grant execute on function public.flow_assistant_add_task(text,text,text) to anon,authenticated;
