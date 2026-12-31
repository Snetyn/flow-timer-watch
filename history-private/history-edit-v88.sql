create or replace function flow_history_private.sync(p_token text,p_events jsonb,p_from bigint,p_to bigint)
returns jsonb language plpgsql security definer set search_path = '' as $$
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
  if jsonb_typeof(e)<>'object' or coalesce(e->>'eventId','') !~ '^f_[a-zA-Z0-9_-]{1,100}$' or coalesce(e->>'kind','') not in ('work','rest','done','extra','undo') or coalesce(e->>'at','') !~ '^[0-9]{1,13}$' or length(coalesce(e->>'label',''))>120 or length(coalesce(e->>'extra',''))>160 then raise exception 'Invalid event' using errcode='22023'; end if;
  kind:=e->>'kind'; at_ms:=(e->>'at')::bigint; end_ms:=null;
  if at_ms>now_ms+60000 then raise exception 'Future history event' using errcode='22023'; end if;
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
    values(h,k,at_ms,end_ms,jsonb_build_object('eventId',k,'kind',kind,'label',label,'at',at_ms,'end',end_ms,'source','timeslice')) on conflict do nothing;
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
      and coalesce(x.payload->>'undoKind','') not in ('history_delete','history_restore')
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
   ) q;
 end if;
 return jsonb_build_object('accepted',accepted,'events',results,'timeslice',jsonb_typeof(frame)='object');
end $$;
