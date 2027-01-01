create schema if not exists flow_capacity_private;
revoke all on schema flow_capacity_private from public, anon, authenticated;
grant usage on schema flow_capacity_private to anon, authenticated;
create table if not exists flow_capacity_private.settings (
 token_hash bytea primary key references public.flow_checklists(token_hash) on delete cascade,
 estimates jsonb not null default '{}'::jsonb,
 day_plan jsonb not null default '{}'::jsonb
);
alter table flow_capacity_private.settings enable row level security;
revoke all on flow_capacity_private.settings from public, anon, authenticated;

create or replace function flow_capacity_private.task_key(p_id text) returns text
language sql immutable strict set search_path='' as $$
 select case when p_id ~ '^tt_[0-9a-f]{24}_[0-9]{8}$' then pg_catalog.left(p_id,27) else p_id end
$$;
revoke all on function flow_capacity_private.task_key(text) from public;

create or replace function flow_capacity_private.snapshot(p_token text,p_day text,p_action text,p_data jsonb)
returns jsonb language plpgsql security definer set search_path='' as $$
declare
 h bytea; v_day date; v_tasks jsonb; v_work jsonb; v_settings jsonb:='{}'; v_plan jsonb:='{}'; v_id text; v_key text;
 v_now bigint:=floor(extract(epoch from clock_timestamp())*1000)::bigint; v_rows jsonb;
 v_minutes integer; v_end integer; v_reserve integer; v_auto boolean; v_exclude boolean;
begin
 if p_token is null or p_token !~ '^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$' then raise exception 'Invalid checklist key' using errcode='22023'; end if;
 if p_day is null or p_day !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then raise exception 'Invalid day' using errcode='22023'; end if;
 v_day:=p_day::date;
 if abs(v_day-(clock_timestamp() at time zone 'UTC')::date)>2 then raise exception 'Invalid day' using errcode='22023'; end if;
 if p_action is null or p_action not in ('get','estimate','availability','exclude') or p_data is null or jsonb_typeof(p_data)<>'object' or pg_column_size(p_data)>3000 then raise exception 'Invalid capacity request' using errcode='22023'; end if;
 h:=pg_catalog.sha256(pg_catalog.convert_to(p_token,'UTF8'));
 select c.tasks,coalesce(c.task_work->'timers','{}'::jsonb) into v_tasks,v_work from public.flow_checklists c where c.token_hash=h;
 if not found then raise exception 'Unknown checklist' using errcode='42501'; end if;
 if p_action<>'get' then
   insert into flow_capacity_private.settings(token_hash) values(h) on conflict do nothing;
   select estimates,day_plan into v_settings,v_plan from flow_capacity_private.settings where token_hash=h for update;
 else
   select estimates,day_plan into v_settings,v_plan from flow_capacity_private.settings where token_hash=h;
 end if;
 v_settings:=coalesce(v_settings,'{}'::jsonb); v_plan:=coalesce(v_plan,'{}'::jsonb);
 if v_plan->>'day' is distinct from p_day then v_plan:=jsonb_build_object('day',p_day,'end',1380,'reserve',30,'configured',false,'excluded','{}'::jsonb); end if;
 if p_action in ('estimate','exclude') then
   v_id:=p_data->>'id';
   if v_id is null or char_length(v_id) not between 1 and 80 or not exists(select 1 from jsonb_array_elements(v_tasks) t where t->>'id'=v_id and not (v_id like 'e87ac0de%' and t->>'text'='Extra accomplishment')) then raise exception 'Unknown task' using errcode='22023'; end if;
   v_key:=flow_capacity_private.task_key(v_id);
 end if;
 if p_action='estimate' then
   if coalesce(p_data->>'minutes','') !~ '^[0-9]{1,3}$' or (p_data->>'minutes')::int not between 1 and 480 or jsonb_typeof(p_data->'learn') is distinct from 'boolean' then raise exception 'Invalid estimate' using errcode='22023'; end if;
   v_minutes:=(p_data->>'minutes')::int; v_auto:=(p_data->>'learn')::boolean;
   v_settings:=jsonb_set(v_settings,array[v_key],jsonb_build_object('minutes',v_minutes,'learn',v_auto),true);
 elsif p_action='availability' then
   if coalesce(p_data->>'end','') !~ '^[0-9]{1,4}$' or (p_data->>'end')::int not between 0 and 1440 or coalesce(p_data->>'reserve','') !~ '^[0-9]{1,4}$' or (p_data->>'reserve')::int not between 0 and 720 then raise exception 'Invalid availability' using errcode='22023'; end if;
   v_end:=(p_data->>'end')::int; v_reserve:=(p_data->>'reserve')::int;
   v_plan:=v_plan||jsonb_build_object('end',v_end,'reserve',v_reserve,'configured',true);
 elsif p_action='exclude' then
   if jsonb_typeof(p_data->'exclude') is distinct from 'boolean' then raise exception 'Invalid inclusion' using errcode='22023'; end if;
   v_exclude:=(p_data->>'exclude')::boolean;
   v_plan:=jsonb_set(v_plan,'{excluded}',case when v_exclude then (v_plan->'excluded')||jsonb_build_object(v_id,true) else (v_plan->'excluded')-v_id end);
 end if;
 if p_action<>'get' then update flow_capacity_private.settings set estimates=v_settings,day_plan=v_plan where token_hash=h; end if;
 -- Use explicit, non-undone completions only. A timer running out is not a completion.
 -- Stable recurring task keys preserve estimates across dated TickTick occurrences.
 with current_tasks as (
   select t.value as task,t.ordinality as ord,t.value->>'id' as id, flow_capacity_private.task_key(t.value->>'id') as task_key
   from jsonb_array_elements(v_tasks) with ordinality t(value,ordinality)
   where not (t.value->>'id' like 'e87ac0de%' and t.value->>'text'='Extra accomplishment')
 ), visible_events as (
   select e.* from flow_history_private.events e
   where e.token_hash=h and e.at_ms>v_now-60*86400000::bigint
     and e.payload->>'kind' in ('work','done','undo')
     and coalesce((select m.payload->>'undoKind' from flow_history_private.events m where m.token_hash=h and m.payload->>'kind'='undo' and m.payload->>'extra'=e.event_id and m.payload->>'undoKind' in ('history_delete','history_restore') order by m.at_ms desc,m.event_id desc limit 1),'')<>'history_delete'
 ), completions as (
   select distinct on (extra) extra as id, kind,at_ms from (
     select payload->>'extra' as extra,payload->>'kind' as kind,at_ms,event_id from visible_events
     where (payload->>'kind'='done' or (payload->>'kind'='undo' and payload->>'undoKind'='done')) and coalesce(payload->>'extra','')<>''
   ) e order by extra,at_ms desc,event_id desc
 ), linked_work as (
   select substr(payload->>'extra',6) as id,range_agg(int8range(at_ms,end_ms,'[)')) as spans
     from visible_events where payload->>'kind'='work' and payload->>'extra' like 'task:%' and end_ms>at_ms and end_ms-at_ms<=43200000
     group by 1
 ), work_totals as (
   select id,(select coalesce(sum(upper(r)-lower(r)),0)::bigint from unnest(spans) r) as ms from linked_work
 ), actuals as (
   select k.id,greatest(coalesce(w.ms,0),
     case when coalesce(v_work->k.id->>'elapsed_ms','') ~ '^[0-9]{1,14}$' then (v_work->k.id->>'elapsed_ms')::bigint else 0 end +
     case when coalesce(v_work->k.id->>'started_at','') ~ '^[0-9]{1,13}$' and (v_work->k.id->>'started_at')::bigint>0 then greatest(0,v_now-(v_work->k.id->>'started_at')::bigint) else 0 end
   ) as ms,
   case when coalesce(v_work->k.id->>'started_at','') ~ '^[0-9]{1,13}$' then (v_work->k.id->>'started_at')::bigint>0 else false end as running
   from (select id from current_tasks union select id from completions where kind='done') k
   left join work_totals w on w.id=k.id
 ), samples_ranked as (
   select flow_capacity_private.task_key(c.id) as task_key,c.id,a.ms,c.at_ms,
     row_number() over(partition by flow_capacity_private.task_key(c.id) order by c.at_ms desc) as rn
   from completions c join actuals a on a.id=c.id
   where c.kind='done' and a.ms between 60000 and 28800000
     and not a.running and not exists(select 1 from current_tasks ct where ct.id=c.id and ct.task->>'done'<>'true')
 ), samples as (
   select task_key,count(*)::int as n,round((percentile_cont(.5) within group (order by ms))/60000)::int as median_minutes
   from samples_ranked where rn<=7 group by task_key
 )
 select coalesce(jsonb_agg(jsonb_build_object(
   'id',ct.id,'text',ct.task->>'text','done',ct.task->>'done'='true','priority',coalesce(ct.task->>'priority','false')='true',
   'recurring',ct.id ~ '^tt_[0-9a-f]{24}_[0-9]{8}$','estimated',v_settings ? ct.task_key,
   'base',coalesce((v_settings->ct.task_key->>'minutes')::int,10),
   'learn',coalesce((v_settings->ct.task_key->>'learn')::boolean,true),
   'samples',coalesce(s.n,0),'median',s.median_minutes,'elapsed_ms',coalesce(a.ms,0),'running',coalesce(a.running,false),
   'excluded',coalesce(v_plan->'excluded'->>ct.id,'false')='true'
 ) order by ct.ord),'[]'::jsonb) into v_rows
 from current_tasks ct left join actuals a on a.id=ct.id left join samples s on s.task_key=ct.task_key;
 return jsonb_build_object('day',p_day,'end',v_plan->'end','reserve',v_plan->'reserve','configured',v_plan->'configured','tasks',v_rows,'server_ms',v_now);
end
$$;
revoke all on function flow_capacity_private.snapshot(text,text,text,jsonb) from public, anon, authenticated;
grant execute on function flow_capacity_private.snapshot(text,text,text,jsonb) to anon,authenticated;
create or replace function public.flow_day_capacity(p_token text,p_day text,p_action text default 'get',p_data jsonb default '{}'::jsonb) returns jsonb
language sql security invoker set search_path='' as $$
 select flow_capacity_private.snapshot(p_token,p_day,p_action,p_data)
$$;
revoke all on function public.flow_day_capacity(text,text,text,jsonb) from public,anon,authenticated;
grant execute on function public.flow_day_capacity(text,text,text,jsonb) to anon,authenticated;

CREATE OR REPLACE FUNCTION flow_history_private.sync(p_token text, p_events jsonb, p_from bigint, p_to bigint)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare h bytea; frame jsonb; e jsonb; a jsonb; b jsonb; sl jsonb; k text; label text; kind text;
 at_ms bigint; end_ms bigint; base_ms bigint; issue text; results jsonb:='[]'::jsonb; accepted int:=0; imported int:=0; ts_key text;
 now_ms bigint:=floor(extract(epoch from clock_timestamp())*1000)::bigint;
begin
 if p_token is null or p_token !~ '^[a-fA-F0-9]{8}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{4}-[a-fA-F0-9]{12}$' then raise exception 'Invalid checklist key' using errcode='22023'; end if;
 h:=pg_catalog.sha256(pg_catalog.convert_to(p_token,'UTF8'));
 if not exists(select 1 from public.flow_checklists c where c.token_hash=h) then raise exception 'Unknown checklist' using errcode='42501'; end if;
 if p_events is null or jsonb_typeof(p_events)<>'array' or jsonb_array_length(p_events)>100 or pg_column_size(p_events)>100000 then raise exception 'Invalid history batch' using errcode='22023'; end if;
 if (p_from is null)<>(p_to is null) or (p_from is not null and (p_from<0 or p_to<=p_from or p_to-p_from>108000000 or p_to>now_ms+172800000)) then raise exception 'Invalid history window' using errcode='22023'; end if;
 for e in select value from jsonb_array_elements(p_events) loop
  if jsonb_typeof(e)<>'object' or coalesce(e->>'eventId','') !~ '^f_[a-zA-Z0-9_-]{1,100}$' or coalesce(e->>'kind','') not in ('work','rest','done','extra','undo','lap','budget','category') or coalesce(e->>'at','') !~ '^[0-9]{1,13}$' or length(coalesce(e->>'label',''))>120 or length(coalesce(e->>'extra',''))>160 then raise exception 'Invalid event' using errcode='22023'; end if;
  kind:=e->>'kind'; at_ms:=(e->>'at')::bigint; end_ms:=null;
  if at_ms>now_ms+60000 then raise exception 'Future history event' using errcode='22023'; end if;
  if kind='lap' and coalesce(e->>'extra','') !~ '^[0-9]{1,13}$' then raise exception 'Invalid lap'; end if;
  if kind='budget' and (coalesce(e->>'extra','') !~ '^[0-9]{1,4}$' or (e->>'extra')::int>1440) then raise exception 'Invalid minutes'; end if;
  if kind='category' and (coalesce(e->>'extra','') !~ '^(f_|ts_|tsdone_)[a-zA-Z0-9_-]{1,100}$' or coalesce(e->>'label','') not in ('Maintenance','Growth','Recovery','Unsorted')) then raise exception 'Invalid category'; end if;
  if kind in ('work','rest') then
   if coalesce(e->>'end','') !~ '^[0-9]{1,13}$' then raise exception 'Invalid interval' using errcode='22023'; end if;
   end_ms:=(e->>'end')::bigint;
   if end_ms<=at_ms or end_ms>now_ms+60000 then raise exception 'Invalid interval' using errcode='22023'; end if;
  elsif kind='undo' then
   if coalesce(e->>'undoKind','') in ('history_delete','history_restore') then
    if coalesce(e->>'extra','') !~ '^(f_|ts_|tsdone_)[a-zA-Z0-9_-]{1,100}$' then raise exception 'Invalid history target' using errcode='22023'; end if;
   elsif coalesce(e->>'undoKind','') not in ('done','extra') or coalesce(e->>'extra','')='' then raise exception 'Invalid undo' using errcode='22023'; end if;
  end if;
  insert into flow_history_private.events(token_hash,event_id,at_ms,end_ms,payload)
  values(h,e->>'eventId',at_ms,end_ms,jsonb_strip_nulls(jsonb_build_object('eventId',e->>'eventId','kind',kind,'label',coalesce(e->>'label',''),'at',at_ms,'end',end_ms,'extra',coalesce(e->>'extra',''),'undoKind',e->>'undoKind','source','flow')))
  on conflict do nothing;
  accepted:=accepted+1;
 end loop;
 -- Import only the canonical, committed TimeSlice batches. No estimated projection
 -- and no completion/reward changes. Stable event IDs make retries idempotent.
 ts_key:=flow_history_private.timeslice_key(p_token);
 select c.frame into frame from public.timeslice_cloud_runs c where c.pairing_key=ts_key;
 if jsonb_typeof(frame)='object' and jsonb_typeof(frame->'batches')='array' and jsonb_typeof(frame->'plan')='array' then
  for b in select value from jsonb_array_elements(frame->'batches') loop
   if coalesce(b->>'observedAtMs','') !~ '^[0-9]{1,13}$' or coalesce(b->>'elapsedSeconds','') !~ '^[0-9]{1,10}$' or jsonb_typeof(b->'slices')<>'array' then continue; end if;
   base_ms:=(b->>'observedAtMs')::bigint-(b->>'elapsedSeconds')::bigint*1000;
   for sl in select value from jsonb_array_elements(b->'slices') loop
    if coalesce(sl->>'offsetSeconds','') !~ '^[0-9]{1,10}$' or coalesce(sl->>'durationSeconds','') !~ '^[0-9]{1,10}$' then continue; end if;
    at_ms:=base_ms+(sl->>'offsetSeconds')::bigint*1000; end_ms:=at_ms+(sl->>'durationSeconds')::bigint*1000;
    if at_ms<0 or end_ms<=at_ms or end_ms>now_ms+60000 then continue; end if;
    select value into a from jsonb_array_elements(frame->'plan') where value->>'id'=sl->>'activityId' limit 1;
    label:=pg_catalog.left(coalesce(a->>'name','Scheduled activity'),120);
    kind:=case when coalesce(a->>'checklistId','')<>'' then 'work' when lower(trim(label)) in ('rest','break','pihenő','szünet','pihenés','lunch break') or (a->'tags') ? 'rest' or (a->'tags') ? 'break' then 'rest' else 'scheduled' end;
    k:='ts_'||pg_catalog.md5(coalesce(frame->>'id','')||'|'||at_ms::text||'|'||end_ms::text||'|'||coalesce(sl->>'activityId',''));
    insert into flow_history_private.events(token_hash,event_id,at_ms,end_ms,payload)
    values(h,k,at_ms,end_ms,jsonb_strip_nulls(jsonb_build_object('eventId',k,'kind',kind,'label',label,'at',at_ms,'end',end_ms,'source','timeslice','extra',case when coalesce(a->>'checklistId','')<>'' and length(a->>'checklistId')<=80 then 'task:'||(a->>'checklistId') end))) on conflict (token_hash,event_id) do update set payload=flow_history_private.events.payload||jsonb_build_object('extra',excluded.payload->>'extra') where excluded.payload->>'extra' like 'task:%' and coalesce(flow_history_private.events.payload->>'extra','')='';
   end loop;
  end loop;
 end if;
 -- Explicit user check-offs only. Auto-expiring a slice never creates a completion.
 if jsonb_typeof(frame->'historyCompletions')='array' then
  for e in select value from jsonb_array_elements(frame->'historyCompletions') loop
   if coalesce(e->>'taskId','')='' or length(e->>'taskId')>160 or coalesce(e->>'at','') !~ '^[0-9]{1,13}$' then continue; end if;
   at_ms:=(e->>'at')::bigint; if at_ms>now_ms+60000 then continue; end if;
   select value into a from jsonb_array_elements(frame->'plan') where value->>'id'=e->>'activityId' and value->>'checklistId'=e->>'taskId' limit 1;
   if a is null then continue; end if;
   k:='tsdone_'||pg_catalog.md5(coalesce(frame->>'id','')||'|'||at_ms::text||'|'||(e->>'taskId'));
   insert into flow_history_private.events(token_hash,event_id,at_ms,payload)
   values(h,k,at_ms,jsonb_build_object('eventId',k,'kind','done','label',pg_catalog.left(coalesce(a->>'name','TimeSlice task'),120),'extra',e->>'taskId','at',at_ms,'source','timeslice')) on conflict do nothing;
  end loop;
 end if;
 if p_from is not null then
  select coalesce(jsonb_agg(q.payload order by q.at_ms),'[]'::jsonb) into results from
  (
    (select x.payload,x.at_ms from flow_history_private.events x where x.token_hash=h
      and x.payload->>'kind'<>'category' and coalesce(x.payload->>'undoKind','') not in ('history_delete','history_restore')
      and ((x.at_ms<p_to and coalesce(x.end_ms,x.at_ms+1)>p_from) or (x.payload->>'kind'='undo' and x.at_ms>=p_from))
      order by x.at_ms desc limit 2000)
    union all
    (select distinct on (m.payload->>'extra') m.payload,m.at_ms
      from flow_history_private.events m join flow_history_private.events target
       on target.token_hash=m.token_hash and target.event_id=m.payload->>'extra'
      where m.token_hash=h and m.payload->>'kind'='undo'
       and m.payload->>'undoKind' in ('history_delete','history_restore')
       and target.payload->>'kind'<>'undo' and target.at_ms<p_to and coalesce(target.end_ms,target.at_ms+1)>p_from
      order by m.payload->>'extra',m.at_ms desc,m.event_id desc)
    union all
    (select distinct on (m.payload->>'extra') m.payload,m.at_ms from flow_history_private.events m
      join flow_history_private.events t on t.token_hash=m.token_hash and t.event_id=m.payload->>'extra'
      where m.token_hash=h and m.payload->>'kind'='category' and t.at_ms<p_to and coalesce(t.end_ms,t.at_ms+1)>p_from
      order by m.payload->>'extra',m.at_ms desc,m.event_id desc)
   ) q;
 end if;
 return jsonb_build_object('accepted',accepted,'events',results,'timeslice',jsonb_typeof(frame)='object');
end $function$
;
