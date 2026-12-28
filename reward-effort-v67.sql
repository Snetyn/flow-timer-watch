CREATE OR REPLACE FUNCTION public.flow_reward_sync(p_token text, p_events jsonb DEFAULT '[]'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare h bytea; today date; result jsonb;
begin
 if p_token is null or p_token !~ '^[a-fA-F0-9-]{36}$' then raise exception 'Invalid checklist key' using errcode='22023'; end if;
 h := pg_catalog.sha256(pg_catalog.convert_to(p_token,'UTF8'));
 if not exists(select 1 from public.flow_checklists c where c.token_hash=h) then raise exception 'Unknown checklist' using errcode='42501'; end if;
 if p_events is null or jsonb_typeof(p_events) <> 'array' or jsonb_array_length(p_events)>100 then raise exception 'Invalid events' using errcode='22023'; end if;
 if exists(select 1 from jsonb_array_elements(p_events) e where jsonb_typeof(e) <> 'object' or coalesce(e->>'id','') !~ '^[A-Za-z0-9_-]{1,80}$' or coalesce(e->>'source','') not in ('manual','timer') or coalesce(e->>'stars','') !~ '^[1-9][0-9]{0,3}$' or (e->>'stars')::integer>1000 or ((e->>'source')='manual' and (e->>'stars')::integer<>1) or coalesce(e->>'at','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}T' or (e->>'at')::timestamptz > now()+interval '1 day') then raise exception 'Invalid reward' using errcode='22023'; end if;
 insert into flow_rewards_private.events(token_hash,event_id,earned_at,stars,source)
 select h,e->>'id',(e->>'at')::timestamptz,(e->>'stars')::integer,e->>'source' from jsonb_array_elements(p_events) e
 on conflict(token_hash,event_id) do nothing;
 today := (now() at time zone 'Europe/Budapest')::date;
 -- New manual extra markers represent two minutes, not one whole star.
 -- Reserve x2_ and x2u_ for the estimated-extra ledger. Existing reward events
 -- and the independent timer ledger retain their original meaning.
 with raw as materialized (
   select event_id, earned_at, stars, source
   from flow_rewards_private.events where token_hash=h
 ),
 extras as (
   select a.event_id, a.earned_at,
          row_number() over (order by a.earned_at,a.event_id) as unit
   from raw a
   where a.source='manual' and left(a.event_id,3)='x2_'
     and not exists(select 1 from raw u where u.source='manual' and u.event_id='x2u_'||substring(a.event_id from 4))
 ),
 effective as (
   select earned_at, stars::bigint as stars from raw
   where not (source='manual' and (left(event_id,3)='x2_' or left(event_id,4)='x2u_'))
   union all
   select earned_at, (unit*2/5)-((unit-1)*2/5) as stars from extras
   where (unit*2/5)>((unit-1)*2/5)
 )
 select jsonb_build_object(
   'total',coalesce(sum(stars),0),
   'today',coalesce(sum(stars) filter (where (earned_at at time zone 'Europe/Budapest')::date=today),0),
   'day',today,
   'days',(select coalesce(jsonb_agg(jsonb_build_object('day',d,'stars',n) order by d),'[]'::jsonb)
           from (select (e.earned_at at time zone 'Europe/Budapest')::date d,sum(e.stars) n
                 from effective e where e.earned_at >= (today-14)::timestamp at time zone 'Europe/Budapest' group by 1) q),
   'extra_units',(select count(*) from extras),
   'extra_today_units',(select count(*) from extras where (earned_at at time zone 'Europe/Budapest')::date=today)
 ) into result from effective;
 result := result || (select jsonb_build_object('momentum_total',coalesce(sum(stars),0),'momentum_today',coalesce(sum(stars) filter (where (earned_at at time zone 'Europe/Budapest')::date=today),0),'momentum_days',(select coalesce(jsonb_agg(jsonb_build_object('day',d,'blocks',n) order by d),'[]'::jsonb) from (select (f.earned_at at time zone 'Europe/Budapest')::date d,sum(f.stars) n from flow_rewards_private.events f where f.token_hash=h and f.source='timer' and left(f.event_id,4)='mom_' and f.earned_at >= (today-14)::timestamp at time zone 'Europe/Budapest' group by 1) q)) from flow_rewards_private.events where token_hash=h and source='timer' and left(event_id,4)='mom_');
 return result;
end $function$;

DO $verify$
DECLARE
 t text:=gen_random_uuid()::text;
 h bytea:=sha256(convert_to(t,'UTF8'));
 stamp text:=to_char(now() at time zone 'UTC','YYYY-MM-DD"T"HH24:MI:SS"Z"');
 r jsonb; e jsonb;
BEGIN
 BEGIN
  insert into public.flow_checklists(token_hash,title) values(h,'Temporary reward verification');
  e:=jsonb_build_array(jsonb_build_object('id','older_manual','source','manual','stars',1,'at',stamp),jsonb_build_object('id','mom_verification','source','timer','stars',2,'at',stamp));
  r:=public.flow_reward_sync(t,e);
  if (r->>'total')::int<>3 or (r->>'momentum_total')::int<>2 or (r->>'extra_units')::int<>0 then raise exception 'Legacy/timer regression: %',r; end if;
  for i in 1..5 loop
   e:=jsonb_build_array(jsonb_build_object('id','x2_test'||i,'source','manual','stars',1,'at',stamp));
   r:=public.flow_reward_sync(t,e);
   if (r->>'total')::int<>3+(i*2/5) or (r->>'extra_units')::int<>i or (r->>'momentum_total')::int<>2 then raise exception 'Incorrect two-minute conversion: %',r; end if;
   r:=public.flow_reward_sync(t,e);
   if (r->>'extra_units')::int<>i then raise exception 'Duplicate event applied'; end if;
  end loop;
  e:=jsonb_build_array(jsonb_build_object('id','x2u_test3','source','manual','stars',1,'at',stamp));
  r:=public.flow_reward_sync(t,e);
  if (r->>'total')::int<>4 or (r->>'extra_units')::int<>4 or (r->>'momentum_total')::int<>2 then raise exception 'Undo did not reverse estimate: %',r; end if;
  r:=public.flow_reward_sync(t,e);
  if (r->>'extra_units')::int<>4 then raise exception 'Duplicate undo applied'; end if;
  e:=jsonb_build_array(jsonb_build_object('id','x2u_late','source','manual','stars',1,'at',stamp),jsonb_build_object('id','x2_late','source','manual','stars',1,'at',stamp));
  r:=public.flow_reward_sync(t,e);
  if (r->>'extra_units')::int<>4 then raise exception 'Late add did not respect undo'; end if;
  raise exception using errcode='P0002',message='Verification passed; roll back synthetic data';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL;
 END;
END
$verify$;
