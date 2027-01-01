(function(root,factory){if(typeof module==='object'&&module.exports)module.exports=factory();else root.DayCapacity=factory();})(typeof window==='undefined'?globalThis:window,function(){
  'use strict';
  function dayKey(now){var d=new Date(now),p=n=>String(n).padStart(2,'0');return d.getFullYear()+'-'+p(d.getMonth()+1)+'-'+p(d.getDate());}
  function estimate(t){var base=Math.max(1,Math.min(480,Number(t.base)||10)),learned=t.learn!==false&&Number(t.samples)>=2&&Number(t.median)>0;return {minutes:learned?Math.max(1,Math.min(480,Math.round(Number(t.median)))):base,learned:learned,provisional:!t.estimated&&!learned};}
  function model(data,now,receivedAt,online){var midnight=new Date(now);midnight.setHours(0,0,0,0);var finish=new Date(midnight);finish.setMinutes(Math.max(0,Math.min(1440,Number(data.end)||0)));var clock=Math.max(0,(finish.getTime()-now)/60000),reserve=Math.min(clock,Math.max(0,Number(data.reserve)||0)),available=clock-reserve;
    var rows=(data.tasks||[]).map(t=>{var e=estimate(t),actual=Math.max(0,(Number(t.elapsed_ms)||0)/60000)+(t.running&&!t.done&&online?Math.max(0,Math.min(now-receivedAt,15000))/60000:0),overrun=!t.done&&actual>=e.minutes,remaining=t.done?0:Math.max(overrun?5:1,e.minutes-actual);return Object.assign({},t,e,{actual,remaining,overrun,color:t.recurring?'#b59af7':t.priority?'#f7bd63':'#73b5fc'});});
    var active=rows.filter(t=>!t.done&&!t.excluded),later=rows.filter(t=>!t.done&&t.excluded),done=rows.filter(t=>t.done),work=active.reduce((a,t)=>a+t.remaining,0),free=Math.max(0,available-work),deficit=Math.max(0,work-available);
    return {rows,active,later,done,work,free,deficit,clock,reserve,available,finish,provisional:active.filter(t=>t.provisional).length,overruns:active.filter(t=>t.overrun).length,tracked:rows.reduce((a,t)=>a+t.actual,0)};
  }
  function fmt(n){n=Math.max(0,Math.round(n));if(n<60)return n+'m';return Math.floor(n/60)+'h'+(n%60?' '+n%60+'m':'');}
  function segments(m){var left=m.available,out=[];m.active.forEach(t=>{var v=Math.min(left,t.remaining);if(v>0){out.push({label:t.text,value:v,color:t.color});left-=v;}});if(m.free)out.push({label:'Unallocated',value:m.free,color:'#6ddabe'});if(m.reserve)out.push({label:'Protected',value:m.reserve,color:'#526173'});return out;}
  return {dayKey,estimate,model,fmt,segments};
});
