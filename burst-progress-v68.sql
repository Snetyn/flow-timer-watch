-- v68: extend existing validated display and view-sync options; permissions unchanged.
CREATE OR REPLACE FUNCTION public.flow_checklist_display_snapshot(p_token text, p_action text DEFAULT 'get'::text, p_settings jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare h bytea; v jsonb; reported timestamptz;
begin
 if p_token is null or p_token !~ '^[a-fA-F0-9-]{36}$' then raise exception 'Invalid checklist key' using errcode='22023'; end if;
 if p_action is null or p_action not in ('get','report') then raise exception 'Invalid action' using errcode='22023'; end if;
 h:=pg_catalog.sha256(pg_catalog.convert_to(p_token,'UTF8'));
 if p_action='report' then
   if p_settings is null or jsonb_typeof(p_settings)<>'object' or pg_column_size(p_settings)>4096 then raise exception 'Invalid settings' using errcode='22023'; end if;
   if exists(select 1 from jsonb_each(p_settings) a(k,x) where not (
     (k in ('taskTapStart','timerSnap','timerHaptics','nowMinimal','rankCollection','listFocusHud','listSummary','nowRing','nowRewards','nowRank','nowMinutes','nowContext','nowExtra','nowFree','nowAssistant','nowDaily','nowFeedback','flowBurstLifetime','flowRing','flowReward','flowRank','flowTitle','flowProgress','flowExtraCount','dailyIcons','dailyDetails','dailyStatus','dailyAdded','dailyFilter','rankLifetime','rankDaily','rankStatus','assistantHints','assistantStatus','flowHud','focusMode','focusPrompts','quickNav','routineIcons','ring','flowAuto','freeTimer','rank','assistant','title','progress','extraAdd','extraCount','extraUndo','reward','flowRewards','sync','reset','checked','clear','status','settings') and jsonb_typeof(x)='boolean')
     or (k='centerFill' and x#>>'{}' in ('off','expand','rise'))
     or (k in ('listDensity','dailyDensity') and x#>>'{}' in ('normal','compact','large'))
     or (k='listCompleted' and x#>>'{}' in ('auto','collapse','show'))
     or (k in ('rewardStyle','flowRewardStyle','rankStyle') and x#>>'{}' in ('dots5','reactor','pulse','crystal','dots10','stars5','legacy'))
     or (k='flowLayout' and x#>>'{}' in ('auto','full','circle','burst','original'))
     or (k='flowMode' and x#>>'{}' in ('fill','drain'))
     or (k='timerDrag' and jsonb_typeof(x)='string' and x#>>'{}' in ('horizontal','circular'))
     or (k='watchTheme' and jsonb_typeof(x)='string' and x#>>'{}' in ('mint','ice','violet','coral','original'))
     or (k='flowAxis' and x#>>'{}' in ('vertical','horizontal'))
     or (k='flowColor' and x#>>'{}' in ('#36b1ff','#37dba3','#ffad42','#ff5577','#b58cff'))
   )) then raise exception 'Invalid display option' using errcode='22023'; end if;
   update public.flow_checklists c set watch_display_snapshot=p_settings,watch_display_reported_at=now() where c.token_hash=h and c.watch_display_snapshot is distinct from p_settings;
 end if;
 select c.watch_display_snapshot,c.watch_display_reported_at into v,reported from public.flow_checklists c where c.token_hash=h;
 if not found then raise exception 'Unknown checklist' using errcode='42501'; end if;
 return jsonb_build_object('settings',v,'reported_at',reported);
end $function$;

CREATE OR REPLACE FUNCTION public.flow_checklist_view_sync(p_token text, p_action text DEFAULT 'get'::text, p_revision bigint DEFAULT 0, p_view jsonb DEFAULT '{}'::jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare h bytea; v jsonb; rev bigint; stamp bigint; panel text; enabled boolean; result jsonb;
begin
 if p_token is null or p_token !~ '^[a-fA-F0-9-]{36}$' then raise exception 'Invalid checklist key' using errcode='22023'; end if;
 if p_action is null or p_action not in ('get','enable','disable','set') then raise exception 'Invalid action' using errcode='22023'; end if;
 h:=pg_catalog.sha256(pg_catalog.convert_to(p_token,'UTF8'));
 if p_action='get' then
  select c.view_sync into v from public.flow_checklists c where c.token_hash=h;
 else
  select c.view_sync into v from public.flow_checklists c where c.token_hash=h for update;
 end if;
 if not found then raise exception 'Unknown checklist' using errcode='42501'; end if;
 v:=coalesce(v,'{"enabled":false,"revision":0}'::jsonb);
 rev:=coalesce((v->>'revision')::bigint,0); enabled:=coalesce((v->>'enabled')::boolean,false);
 if p_action='enable' or p_action='set' then
  if p_view is null or jsonb_typeof(p_view)<>'object' or pg_column_size(p_view)>1500 then raise exception 'Invalid view' using errcode='22023'; end if;
  panel:=p_view->>'panel';
  if panel is null or panel not in ('list','now','daily','rank','assistant','timer','flow') or coalesce(p_view->>'source','') !~ '^[a-f0-9]{32}$' then raise exception 'Invalid view' using errcode='22023'; end if;
  if exists(select 1 from jsonb_object_keys(p_view) as k where k not in ('panel','source','task','elapsed','remaining','duration','running','cycle','sub','burstId','burstBase')) then raise exception 'Invalid view fields' using errcode='22023'; end if;
  if (p_view ? 'burstId' or p_view ? 'burstBase') and (panel not in ('timer','flow') or not (p_view ?& array['burstId','burstBase']) or jsonb_typeof(p_view->'burstId') is distinct from 'string' or coalesce(p_view->>'burstId','') !~ '^[a-z0-9]{10}$' or jsonb_typeof(p_view->'burstBase') is distinct from 'number' or coalesce(p_view->>'burstBase','') !~ '^[0-9]{1,12}$') then raise exception 'Invalid burst view' using errcode='22023'; end if;
  if panel in ('timer','flow') then
   if coalesce(p_view->>'task','')='' or length(p_view->>'task')>128 or jsonb_typeof(p_view->'running') is distinct from 'boolean' or jsonb_typeof(p_view->'cycle') is distinct from 'boolean' or exists(select 1 from jsonb_each(p_view) a(k,x) where k in ('elapsed','remaining','duration') and (jsonb_typeof(x)<>'number' or x#>>'{}' !~ '^[0-9]{1,12}$')) or not (p_view ?& array['elapsed','remaining','duration']) then raise exception 'Invalid timer view' using errcode='22023'; end if;
  end if;
  if p_action='enable' or (enabled and p_revision=rev) then
   stamp:=floor(extract(epoch from clock_timestamp())*1000)::bigint;
   v:=jsonb_build_object('enabled',true,'revision',rev+1,'view',p_view,'at',stamp);
   update public.flow_checklists c set view_sync=v where c.token_hash=h;
  end if;
 elsif p_action='disable' then
  v:=jsonb_build_object('enabled',false,'revision',rev+1);
  update public.flow_checklists c set view_sync=v where c.token_hash=h;
 end if;
 result:=v||jsonb_build_object('server_ms',floor(extract(epoch from clock_timestamp())*1000)::bigint);
 return result;
end $function$;

DO $verify$
DECLARE t text:=gen_random_uuid()::text; h bytea:=sha256(convert_to(t,'UTF8')); r jsonb; oldview jsonb; burstview jsonb;
BEGIN
 BEGIN
  INSERT INTO public.flow_checklists(token_hash,title) VALUES(h,'Temporary burst sync verification');
  r:=public.flow_checklist_display_snapshot(t,'report','{"flowLayout":"original","flowRank":true}'::jsonb);
  IF r->'settings'->>'flowLayout'<>'original' THEN RAISE EXCEPTION 'Legacy settings rejected'; END IF;
  r:=public.flow_checklist_display_snapshot(t,'report','{"flowLayout":"burst","flowBurstLifetime":false}'::jsonb);
  IF r->'settings' IS DISTINCT FROM '{"flowLayout":"burst","flowBurstLifetime":false}'::jsonb THEN RAISE EXCEPTION 'Burst settings not stored'; END IF;
  oldview:='{"panel":"flow","source":"0123456789abcdef0123456789abcdef","task":"__free_work__","elapsed":100000,"remaining":200000,"duration":300000,"running":true,"cycle":true}'::jsonb;
  r:=public.flow_checklist_view_sync(t,'enable',0,oldview);
  IF r->'view' IS DISTINCT FROM oldview THEN RAISE EXCEPTION 'Legacy view rejected'; END IF;
  burstview:=oldview||'{"burstId":"0123456789","burstBase":20000}'::jsonb;
  r:=public.flow_checklist_view_sync(t,'set',(r->>'revision')::bigint,burstview);
  IF r->'view' IS DISTINCT FROM burstview THEN RAISE EXCEPTION 'Burst view not stored'; END IF;
  r:=public.flow_checklist_view_sync(t,'get',0,'{}'::jsonb);
  IF r->'view' IS DISTINCT FROM burstview THEN RAISE EXCEPTION 'Burst view not mirrored'; END IF;
  BEGIN
    PERFORM public.flow_checklist_view_sync(t,'enable',0,burstview-'burstBase');
    RAISE EXCEPTION 'Invalid burst accepted';
  EXCEPTION WHEN SQLSTATE '22023' THEN NULL; END;
  RAISE EXCEPTION USING errcode='P0002',message='Verification passed; roll back synthetic data';
 EXCEPTION WHEN SQLSTATE 'P0002' THEN NULL;
 END;
END $verify$;
