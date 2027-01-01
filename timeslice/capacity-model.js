(function(root,factory){if(typeof module==='object'&&module.exports)module.exports=factory();else root.DayCapacity=factory();})(typeof window==='undefined'?globalThis:window,function(){
 'use strict';
 var EPS=1e-6;
 function dayKey(now){var d=new Date(now),p=n=>String(n).padStart(2,'0');return d.getFullYear()+'-'+p(d.getMonth()+1)+'-'+p(d.getDate());}
 function estimate(t){var base=Math.max(1,Math.min(480,Number(t.base)||10)),learned=t.learn!==false&&Number(t.samples)>=2&&Number(t.median)>0;return {minutes:learned?Math.max(1,Math.min(480,Math.round(Number(t.median)))):base,learned:learned,provisional:!t.estimated&&!learned};}
 function windowTag(tag){var m=/^flow-(window|prefer)-(\d{2})(\d{2})-(\d{2})(\d{2})$/.exec(tag);if(!m)return null;var h=+m[2],a=+m[3],j=+m[4],b=+m[5];if(h>23||a>59||j>24||b>59||j===24&&b!==0)return null;var start=h*60+a,end=j*60+b;return start===end?null:{mode:m[1],start:start,end:end};}
 function policy(tags){tags=(Array.isArray(tags)?tags:[]).map(t=>String(t).trim().replace(/^#/,'').toLowerCase());var must=tags.includes('flow-must'),windows=tags.map(windowTag).filter(Boolean);return {must,optional:!must&&tags.includes('flow-optional'),waiting:tags.includes('flow-waiting'),hard:windows.filter(w=>w.mode==='window'),pref:windows.filter(w=>w.mode==='prefer')};}
 function merge(a){var out=[];a.slice().sort((x,y)=>x[0]-y[0]).forEach(x=>{if(x[1]-x[0]<=EPS)return;var last=out[out.length-1];if(last&&x[0]<=last[1]+EPS)last[1]=Math.max(last[1],x[1]);else out.push(x.slice());});return out;}
 function intersect(a,b){var out=[];a.forEach(x=>b.forEach(y=>{var lo=Math.max(x[0],y[0]),hi=Math.min(x[1],y[1]);if(hi-lo>EPS)out.push([lo,hi]);}));return merge(out);}
 function dayBoundary(mid,day,minute){var d=new Date(mid);d.setDate(d.getDate()+day);d.setMinutes(minute);return d.getTime();}
 function intervals(windows,now,finish,mid){var horizon=Math.max(0,(finish-now)/60000);if(!windows.length)return horizon>0?[[0,horizon]]:[];var out=[];windows.forEach(w=>{for(var d=-1;d<=1;d++){var start=dayBoundary(mid,d,w.start),end=dayBoundary(mid,d+(w.end<w.start?1:0),w.end);var a=Math.max(0,(start-now)/60000),b=Math.min(horizon,(end-now)/60000);if(b-a>EPS)out.push([a,b]);}});return merge(out);}
 function subtract(gaps,start,end){var out=[];gaps.forEach(g=>{if(end<=g[0]+EPS||start>=g[1]-EPS)out.push(g);else{if(start-g[0]>EPS)out.push([g[0],start]);if(g[1]-end>EPS)out.push([end,g[1]]);}});return out;}
 function longest(a){return a.reduce((max,x)=>Math.max(max,x[1]-x[0]),0);}
 function atNow(a){return a.find(x=>x[0]<=EPS&&x[1]>EPS)||null;}
 function slot(gaps,windows,duration){return intersect(gaps,windows).find(x=>x[1]-x[0]+EPS>=duration)||null;}
 function tier(t){return t.running?0:t.must?1:t.priority?2:t.hardWindow?3:4;}
 function planOrder(a,b){return tier(a)-tier(b)||a.latestEnd-b.latestEnd||a.flex-b.flex||a.order-b.order;}
 function model(data,now,receivedAt,online){
   now=Number(now);receivedAt=Number(receivedAt)||now;var mid=new Date(now);mid.setHours(0,0,0,0);var finish=new Date(mid);finish.setMinutes(Math.max(0,Math.min(1440,Number(data.end)||0)));var clock=Math.max(0,(finish.getTime()-now)/60000),reserve=Math.min(clock,Math.max(0,Number(data.reserve)||0)),available=clock-reserve;
   var rows=(data.tasks||[]).map((t,order)=>{
    var e=estimate(t),p=policy(t.tags),actual=Math.max(0,(Number(t.elapsed_ms)||0)/60000)+(t.running&&!t.done&&online?Math.max(0,Math.min(now-receivedAt,15000))/60000:0),overrun=!t.done&&actual>=e.minutes,remaining=t.done?0:Math.max(overrun?5:1,e.minutes-actual);
    var running=!!(t.running&&!t.done),hard=intervals(p.hard,now,finish.getTime(),mid),pref=p.pref.length?intervals(p.pref,now,finish.getTime(),mid):[],current=atNow(hard),preferredNow=!!atNow(pref),h=p.hard.length>0;
    var deferred=!running&&(t.excluded?'Deferred manually':p.waiting?'Waiting':p.optional?'Optional':'');
    var slack=current?Math.max(0,current[1]-remaining):Infinity,fitNow=running||(!t.done&&!deferred&&!!current&&current[1]+EPS>=remaining&&available+EPS>=remaining);
    return Object.assign({},t,e,{order,actual,remaining,overrun,running,must:p.must,optional:p.optional,waiting:p.waiting,hardWindow:h,preferredWindow:p.pref.length>0,outsidePreferred:p.pref.length>0&&!preferredNow,hard,pref,fitNow,slack,closesIn:current&&h?current[1]:Infinity,latestEnd:hard.length?hard[hard.length-1][1]:Infinity,flex:longest(hard)-remaining,deferredReason:deferred,planStatus:t.done?'done':deferred?'deferred':'unplaced',planReason:deferred,scheduled:0,start:null,endAt:null,color:p.must||t.priority?'#f7bd63':t.recurring?'#b59af7':'#73b5fc'});
   });
   var active=rows.filter(t=>!t.done&&!t.deferredReason),demand=active.reduce((a,t)=>a+t.remaining,0);active.sort((a,b)=>a.running||b.running?planOrder(a,b):demand<=available+EPS&&a.hardWindow!==b.hardWindow?Number(b.hardWindow)-Number(a.hardWindow):planOrder(a,b));var later=rows.filter(t=>!t.done&&t.deferredReason),done=rows.filter(t=>t.done),budget=available,gaps=clock>0?[[0,clock]]:[],placed=[];
   active.forEach(t=>{
     var allowed=t.running?[[0,clock]]:t.hard,duration=t.remaining,where=null;
     if(t.running){
       var part=Math.min(duration,budget,clock);if(part>EPS)where=[0,part];duration=part;
     }else if(duration<=budget+EPS){
       if(t.preferredWindow)where=slot(gaps,intersect(allowed,t.pref),duration);
       if(!where)where=slot(gaps,allowed,duration);
     }
     if(where&&duration>EPS){
       var start=where[0],end=start+duration;t.scheduled=duration;t.start=start;t.endAt=end;t.planStatus=duration+EPS<t.remaining?'partial':'scheduled';t.planReason=t.planStatus==='partial'?'Running · exceeds remaining plan':t.running?'Tracking now':t.preferredWindow&&!slot([[start,end]],t.pref,duration)?'Outside preferred time':'';
       budget=Math.max(0,budget-duration);gaps=subtract(gaps,start,end);placed.push({label:t.text,value:duration,color:t.color,start,end,id:t.id});
     }else{
       t.planReason=clock<=EPS?'Day has ended':t.hardWindow&&!t.hard.length?'No window before day end':t.hardWindow&&longest(t.hard)+EPS<t.remaining?'Too little time in window':t.remaining>budget+EPS?'Not enough task time':'Conflicts with this plan';
     }
   });
   // Reserve is flexible: use open gaps, not a fictional fixed block at the end of the day.
   var reserveLeft=reserve,protectedSlots=[];gaps.slice().reverse().forEach(g=>{var dur=Math.min(reserveLeft,g[1]-g[0]);if(dur>EPS){protectedSlots.push({label:'Protected',value:dur,color:'#526173',start:g[1]-dur,end:g[1]});reserveLeft-=dur;gaps=subtract(gaps,g[1]-dur,g[1]);}});
   var freeSlots=gaps.map(g=>({label:'Unallocated',value:g[1]-g[0],color:'#6ddabe',start:g[0],end:g[1]})),timeline=placed.concat(protectedSlots,freeSlots).sort((a,b)=>a.start-b.start);
   var work=active.reduce((a,t)=>a+t.remaining,0),scheduledWork=active.reduce((a,t)=>a+t.scheduled,0),free=Math.max(0,available-scheduledWork),deficit=Math.max(0,work-available),unplacedWork=Math.max(0,work-scheduledWork),unplaced=active.filter(t=>t.planStatus!=='scheduled');
   active.sort((a,b)=>(a.start===null?Infinity:a.start)-(b.start===null?Infinity:b.start)||planOrder(a,b));
   return {rows,active,later,done,work,scheduledWork,free,deficit,unplacedWork,unplaced,clock,reserve,available,finish,now,timeline,provisional:active.filter(t=>t.provisional).length,overruns:active.filter(t=>t.overrun).length,tracked:rows.reduce((a,t)=>a+t.actual,0)};
 }
 function recommendationRank(t){return t.running?0:t.outsidePreferred&&t.closesIn>90?5:t.must?1:t.priority?2:t.slack<=60?3:4;}
 function recommend(m){return m.active.filter(t=>t.fitNow).slice().sort((a,b)=>recommendationRank(a)-recommendationRank(b)||((a.must||a.priority||a.slack<=60)&&(b.must||b.priority||b.slack<=60)?a.slack-b.slack:0)||a.order-b.order);}
 function fmt(n){n=Math.max(0,Math.round(n));if(n<60)return n+'m';return Math.floor(n/60)+'h'+(n%60?' '+n%60+'m':'');}
 function clockLabel(ms){var d=new Date(ms);return String(d.getHours()).padStart(2,'0')+':'+String(d.getMinutes()).padStart(2,'0');}
 function slotLabel(t,m){return t.start===null?'':clockLabel(m.now+t.start*60000)+'–'+clockLabel(m.now+t.endAt*60000);}
 function segments(m){return m.timeline;}
 return {dayKey,estimate,policy,model,recommend,fmt,segments,slotLabel,clockLabel};
});