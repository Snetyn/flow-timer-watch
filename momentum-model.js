/* Flow Project Momentum — read-only interpretation of the existing task and history records. */
(function(root){
  'use strict';
  var kinds=['advancement','maintenance','obligation'], tagByKind={advancement:'flow-advance',maintenance:'flow-maintenance',obligation:'flow-obligation'};
  var info={advancement:{label:'Advancement',icon:'↗',color:'#69dfb4'},maintenance:{label:'Maintenance',icon:'↻',color:'#c4a4ff'},obligation:{label:'Obligation',icon:'◆',color:'#f7bd63'},other:{label:'Unclassified',icon:'',color:'#98a9be'}};
  function normalize(tags){return (Array.isArray(tags)?tags:[]).filter(function(t){return typeof t==='string';}).map(function(t){return t.trim().toLowerCase().replace(/^#+/,'');});}
  function classify(tags,recurring){
    tags=normalize(tags);var explicit=kinds.filter(function(k){return tags.indexOf(tagByKind[k])>=0;});
    if(explicit.length>1)return 'other'; // Never silently resolve conflicting classifications.
    if(explicit.length===1)return explicit[0];
    if(recurring||tags.indexOf('habit')>=0)return 'maintenance';
    if(tags.indexOf('flow-must')>=0)return 'obligation';
    return 'other';
  }
  function historyCategory(kind){return kind==='advancement'?'Growth':kind==='maintenance'?'Maintenance':'';}
  function eventKind(e,byId){
    if(e.category==='Growth')return 'advancement';
    if(e.category==='Maintenance')return 'maintenance';
    if(e.category==='Recovery'||e.categoryExplicit)return 'other';
    var x=typeof e.extra==='string'?e.extra:'';
    if((e.kind==='work'||e.kind==='scheduled')&&/^project:[0-9a-f]{32}$/.test(x))return 'advancement';
    var id=e.kind==='done'?x:x.indexOf('task:')===0?x.slice(5):'';
    return byId[id]||'other';
  }
  function unionMs(events){
    var ranges=events.filter(function(e){return Number.isFinite(e.at)&&Number.isFinite(e.end)&&e.end>e.at;}).map(function(e){return [e.at,e.end];}).sort(function(a,b){return a[0]-b[0];});
    var ms=0,start=null,end=null;
    ranges.forEach(function(r){if(start===null){start=r[0];end=r[1];}else if(r[0]<=end)end=Math.max(end,r[1]);else{ms+=end-start;start=r[0];end=r[1];}});
    return ms+(start===null?0:end-start);
  }
  function summarize(events,byId){
    var result={advancement:{done:0,ms:0},maintenance:{done:0,ms:0},obligation:{done:0,ms:0},other:{done:0,ms:0},totalDone:0,totalMs:0},latest=Object.create(null),work=[],adv=[];
    (events||[]).forEach(function(e){
      if(!e||e.active)return; // Only confirmed, finished intervals; no inferred timer completion.
      var k=eventKind(e,byId);if(!result[k])k='other';
      if(e.kind==='done'){var id=e.extra||e.eventId;if(!id)return;var prev=latest[id];if(!prev||e.at>=prev.event.at)latest[id]={event:e,kind:k};}
      else if((e.kind==='work'||e.kind==='scheduled')&&e.end>e.at){work.push(e);if(k==='advancement')adv.push(e);}
    });
    Object.keys(latest).forEach(function(id){result[latest[id].kind].done++;result.totalDone++;});
    result.advancement.ms=unionMs(adv);result.totalMs=unionMs(work);
    return result;
  }
  function projectState(project,linked,known,eligible){
    if(!project||project.status!=='active')return null;
    var note=String(project.next_action||'').trim(),blocker=String(project.blocker||'').trim();
    if(!project.linked_filter)return {state:note?'unlinked':'missing',label:note?'Next step noted · not linked':'No next action recorded',attention:true};
    if(!known)return {state:'unknown',label:'Waiting for task sync',attention:false};
    var open=(linked||[]).filter(function(t){return !t.done;});
    if(!open.length)return {state:'missing',label:note?'Next step noted · no open linked task':'No open linked task in Flow',attention:true};
    if(open.some(eligible))return {state:'ready',label:blocker?'Action available · blocker noted':'Action available',attention:!!blocker};
    return {state:'deferred',label:'No linked action available now',attention:false};
  }
  root.FlowMomentum={classify:classify,info:info,tags:tagByKind,historyCategory:historyCategory,summarize:summarize,projectState:projectState};
})(typeof window!=='undefined'?window:globalThis);
