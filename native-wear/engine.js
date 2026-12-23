var window=this;
/* Generated from TimeSlice src/lib/session.ts and src/domain/sessionRun.ts; only compatibility syntax adapted. */
(function(root){
function finite(n){return typeof n==="number"&&isFinite(n);}
function copy(a,b){var o={},k;for(k in a)if(Object.prototype.hasOwnProperty.call(a,k))o[k]=a[k];for(k in b)if(Object.prototype.hasOwnProperty.call(b,k))o[k]=b[k];return o;}
function find(a,p){for(var i=0;i<a.length;i++)if(p(a[i],i))return a[i];}
function findIndex(a,p){for(var i=0;i<a.length;i++)if(p(a[i],i))return i;return -1;}
function fromEntries(entries){var o=Object.create(null);entries.forEach(function(e){o[e[0]]=e[1];});return o;}
var getPlannedSeconds = function(activity, totalSessionSeconds){
    if (activity.countUp) return 0;
    if (activity.percentage && activity.percentage > 0) {
        return Math.max(0, activity.percentage / 100 * totalSessionSeconds);
    }
    return Math.max(0, (activity.duration || 0) * 60);
};
var getElapsedSeconds = function(activity, totalSessionSeconds){
    if (activity.isCompleted && finite(activity.completedElapsedSeconds)) {
        return Math.max(0, activity.completedElapsedSeconds || 0);
    }
    if (activity.countUp) return Math.max(0, activity.timeRemaining || 0);
    var planned = getPlannedSeconds(activity, totalSessionSeconds);
    var remaining = activity.timeRemaining;
    if (!finite(remaining)) return 0;
    return Math.max(0, planned - (remaining || 0));
};
var buildProgressEntries = function(activities, totalSessionSeconds){return activities.map(function(activity){
        var plannedSeconds = getPlannedSeconds(activity, totalSessionSeconds);
        var elapsedSeconds = getElapsedSeconds(activity, totalSessionSeconds);
        return copy(activity,{plannedSeconds:plannedSeconds,elapsedSeconds:elapsedSeconds,visibleInPlan:plannedSeconds > 0});
    });};
var dynamicProgressEntries = function(entries){return entries.filter(function(entry){return entry.elapsedSeconds > 0;});};
var allocateSessionSeconds = function(activities, totalSessionSeconds){
    var safeTotal = Math.max(0, Math.floor(totalSessionSeconds));
    var countdown = activities.filter(function(activity){return !activity.countUp;});
    var percentageTotal = countdown.reduce(function(sum, activity){return sum + Math.max(0, Number(activity.percentage) || 0);}, 0);
    if (!countdown.length || percentageTotal <= 0 || safeTotal <= 0) {
        return fromEntries(activities.map(function(activity){return [
                activity.id,
                0
            ];}));
    }
    var allocations = countdown.map(function(activity, index){
        var exact = Math.max(0, Number(activity.percentage) || 0) / percentageTotal * safeTotal;
        var seconds = Math.floor(exact);
        return {
            id: activity.id,
            index:index,
            seconds:seconds,
            fraction: exact - seconds
        };
    });
    var remainder = safeTotal - allocations.reduce(function(sum, item){return sum + item.seconds;}, 0);
    allocations.slice().sort(function(left, right){return right.fraction - left.fraction || left.index - right.index;}).forEach(function(item){
        if (remainder <= 0) return;
        var target = find(allocations,function(entry){return entry.id === item.id;});
        if (target) target.seconds += 1;
        remainder -= 1;
    });
    return fromEntries(activities.filter(function(activity){return activity.countUp;}).map(function(activity){return [activity.id,0];}).concat(allocations.map(function(item){return [item.id,item.seconds];})));
};
var drainFlowBreakActivities = function(activities, seconds, preferredSourceId){
    if(preferredSourceId===undefined)preferredSourceId=null;
    var next = activities.map(function(activity){return copy(activity,{});});
    var drainedSecondsById = {};
    var remaining = Math.max(0, Math.floor(seconds));
    var sourceId = preferredSourceId;
    var isEligible = function(activity){return Boolean(activity && !activity.isCompleted && !activity.countUp && !activity.priority && !activity.isRewardRest && !(activity.parentActivityId && (find(next,function(candidate){return candidate.id === activity.parentActivityId;})||{}).priority) && finite(activity.timeRemaining) && (activity.timeRemaining || 0) > 0);};
    while(remaining > 0){
        var source = find(next,function(activity){return activity.id === sourceId;});
        if (!isEligible(source)) {
            source = next.map(function(activity, index){return ({
                    activity:activity,
                    index:index
                });}).filter(function(item){return isEligible(item.activity);}).sort(function(left, right){return right.index - left.index;}).map(function(x){return x.activity;})[0];
            sourceId = (source||{}).id || null;
        }
        if (!source) break;
        var drained = Math.min(remaining, Math.max(0, source.timeRemaining || 0));
        source.timeRemaining = Math.max(0, (source.timeRemaining || 0) - drained);
        drainedSecondsById[source.id] = (drainedSecondsById[source.id] || 0) + drained;
        remaining -= drained;
        if ((source.timeRemaining || 0) <= 0) sourceId = null;
    }
    return {
        activities: next,
        sourceId:sourceId,
        drainedSecondsById:drainedSecondsById,
        drainedSeconds: Math.max(0, Math.floor(seconds)) - remaining
    };
};
var distributeEarlyCompletion = function(activities, completedId, seconds, policy, targetId){
    var remaining = Math.max(0, Math.floor(seconds));
    if (!remaining || policy === "vault") {
        return {
            activities:activities,
            vaultSeconds: remaining
        };
    }
    var eligible = activities.filter(function(activity){return activity.id !== completedId && !activity.isCompleted && !activity.countUp && finite(activity.timeRemaining);});
    if (!eligible.length) return {
        activities:activities,
        vaultSeconds: remaining
    };
    var target = policy === "target" ? find(eligible,function(item){return item.id === targetId;}) : undefined;
    var recipients = target ? [
        target
    ] : eligible;
    var weights = recipients.map(function(item){return Math.max(0, item.timeRemaining || 0);});
    var totalWeight = weights.reduce(function(sum, weight){return sum + weight;}, 0);
    var unassigned = remaining;
    var additions = recipients.map(function(_, index){
        var raw = totalWeight > 0 ? Math.floor(remaining * weights[index] / totalWeight) : Math.floor(remaining / recipients.length);
        unassigned -= raw;
        return raw;
    });
    for(var index = 0; unassigned > 0; index = (index + 1) % additions.length){
        additions[index] += 1;
        unassigned -= 1;
    }
    var additionById = fromEntries(recipients.map(function(item,index){return [item.id,additions[index]];}));
    return {
        activities: activities.map(function(activity){return Object.prototype.hasOwnProperty.call(additionById,activity.id)?copy(activity,{timeRemaining:Math.max(0,activity.timeRemaining||0)+(additionById[activity.id]||0)}):activity;}),
        vaultSeconds: 0
    };
};

var safeSeconds = function(value){return finite(value) ? Math.max(0, Math.floor(value || 0)) : 0;};
var plannedSeconds = function(activity){return activity.countUp ? 0 : safeSeconds(Number(activity.duration || 0) * 60);};
var ensureRemaining = function(activity){return copy(activity,{timeRemaining:finite(activity.timeRemaining)?activity.timeRemaining:activity.countUp?0:plannedSeconds(activity)});};
var nextIncompleteIndex = function(activities, afterIndex){
    for(var offset = 1; offset <= activities.length; offset += 1){
        var index = (afterIndex + offset) % activities.length;
        if (!(activities[index]||{}).isCompleted && !(activities[index]||{}).ownTimerCompleted && !(activities[index]||{}).manualOnly) return index;
    }
    return -1;
};
function advanceSessionRun(input) {
    var sourceActivities=input.activities,currentActivityIndex=input.currentActivityIndex,elapsedSeconds=input.elapsedSeconds,overtimeMode=input.overtimeMode;
    var overtimeDrainStrategy=input.overtimeDrainStrategy===undefined?"proportional":input.overtimeDrainStrategy,flowBreakMode=input.flowBreakMode===undefined?"none":input.flowBreakMode,flowBreakRemainingSeconds=input.flowBreakRemainingSeconds===undefined?0:input.flowBreakRemainingSeconds,vaultSeconds=input.vaultSeconds===undefined?0:input.vaultSeconds,flowDrainSourceId=input.flowDrainSourceId===undefined?null:input.flowDrainSourceId,donorCursor=input.donorCursor===undefined?-1:input.donorCursor,earlyCompletionPolicy=input.earlyCompletionPolicy===undefined?"vault":input.earlyCompletionPolicy,earlyCompletionTargetId=input.earlyCompletionTargetId;
    var activities = sourceActivities.map(ensureRemaining);
    var cursor = Math.max(0, Math.min(Math.floor(currentActivityIndex || 0), activities.length - 1));
    var remainingBatch = safeSeconds(elapsedSeconds);
    var nextVault = safeSeconds(vaultSeconds);
    var nextFlowSource = flowDrainSourceId;
    var nextDonorCursor = finite(donorCursor) ? Math.floor(donorCursor || -1) : -1;
    var donatedSecondsById = {};
    var receivedSecondsById = {};
    var completedActivityIds = [];
    var activitySlices = [];
    var batchOffsetSeconds = 0;
    var unfinishedChildren = function(parentId){return activities.filter(function(activity){return activity.parentActivityId === parentId && !activity.isCompleted;});};
    var protectedByParent = function(activity){return Boolean(activity.parentActivityId && (find(activities,function(candidate){return candidate.id === activity.parentActivityId;})||{}).priority);};
    var completeParentWhenFamilyDone = function(child){
        if (!child.parentActivityId) return;
        if (unfinishedChildren(child.parentActivityId).length > 0) return;
        var parentIndex = findIndex(activities,function(activity){return activity.id === child.parentActivityId;});
        var parent = activities[parentIndex];
        if (!parent || parent.isCompleted) return;
        var leftover = safeSeconds(parent.timeRemaining);
        parent.isCompleted = true;
        parent.ownTimerCompleted = true;
        parent.timeRemaining = 0;
        parent.completedElapsedSeconds = Math.max(safeSeconds(parent.completedElapsedSeconds), Math.max(0, plannedSeconds(parent) - leftover));
        completedActivityIds.push(parent.id);
        if (leftover <= 0) return;
        var redistributed = distributeEarlyCompletion(activities, parent.id, leftover, earlyCompletionPolicy, earlyCompletionTargetId);
        activities = redistributed.activities;
        nextVault += redistributed.vaultSeconds;
    };
    var appendActivitySlice = function(activityId, durationSeconds, kind){
        var duration = safeSeconds(durationSeconds);
        if (duration <= 0) return;
        var previous = activitySlices[activitySlices.length-1];
        if ((previous||{}).activityId === activityId && previous.kind === kind && previous.offsetSeconds + previous.durationSeconds === batchOffsetSeconds) {
            previous.durationSeconds += duration;
        } else {
            activitySlices.push({
                activityId:activityId,
                offsetSeconds: batchOffsetSeconds,
                durationSeconds: duration,
                kind:kind
            });
        }
        batchOffsetSeconds += duration;
    };
    var breakSeconds = Math.min(remainingBatch, safeSeconds(flowBreakRemainingSeconds));
    if (flowBreakMode === "postpone") {
        remainingBatch -= breakSeconds;
        batchOffsetSeconds += breakSeconds;
        nextFlowSource = null;
    } else if (flowBreakMode === "drain" && breakSeconds > 0) {
        var vaultDrain = Math.min(nextVault, breakSeconds);
        nextVault -= vaultDrain;
        var activityDrain = breakSeconds - vaultDrain;
        if (activityDrain > 0) {
            var drained = drainFlowBreakActivities(activities, activityDrain, nextFlowSource);
            activities = drained.activities;
            nextFlowSource = drained.sourceId;
            Object.keys(drained.drainedSecondsById).forEach(function(id){
                donatedSecondsById[id] = (donatedSecondsById[id] || 0) + drained.drainedSecondsById[id];
            });
        }
        remainingBatch -= breakSeconds;
        batchOffsetSeconds += breakSeconds;
    } else {
        nextFlowSource = null;
    }
    var safety = 0;
    while(remainingBatch > 0 && activities.length > 0 && safety < 100000){
        safety += 1;
        var current = activities[cursor];
        if (!current || current.isCompleted || current.ownTimerCompleted) {
            var next = nextIncompleteIndex(activities, cursor);
            if (next < 0) break;
            cursor = next;
            current = activities[cursor];
        }
        if (current.countUp) {
            current.timeRemaining = safeSeconds(current.timeRemaining) + remainingBatch;
            appendActivitySlice(current.id, remainingBatch, "count-up");
            remainingBatch = 0;
            break;
        }
        if (current.timeRemaining > 0) {
            var consumed = Math.min(remainingBatch, current.timeRemaining);
            current.timeRemaining -= consumed;
            remainingBatch -= consumed;
            appendActivitySlice(current.id, consumed, "countdown");
            if (remainingBatch === 0 && current.timeRemaining > 0) break;
        }
        if (unfinishedChildren(current.id).length > 0) {
            current.timeRemaining = 0;
            current.ownTimerCompleted = true;
            current.completedElapsedSeconds = Math.max(safeSeconds(current.completedElapsedSeconds), plannedSeconds(current));
            var next = nextIncompleteIndex(activities, cursor);
            if (next < 0) {
                remainingBatch = 0;
                break;
            }
            cursor = next;
            continue;
        }
        if (current.manualOnly) {
            current.isCompleted = true;
            current.timeRemaining = 0;
            completedActivityIds.push(current.id);
            var next = nextIncompleteIndex(activities, cursor);
            if (next < 0) {
                remainingBatch = 0;
                break;
            }
            cursor = next;
            continue;
        }
        if (overtimeMode === "postpone") {
            current.timeRemaining -= remainingBatch;
            appendActivitySlice(current.id, remainingBatch, "overtime");
            remainingBatch = 0;
            break;
        }
        if (overtimeMode === "drain") {
            var donors = activities.map(function(activity, index){return ({
                    activity:activity,
                    index:index
                });}).filter(function(item){return item.index !== cursor && !item.activity.isCompleted && !item.activity.countUp && !item.activity.priority && !protectedByParent(item.activity) && item.activity.timeRemaining > 0;});
            var fundedSeconds = 0;
            if (overtimeDrainStrategy === "next" && donors.length > 0) {
                var retainedDonor = find(donors,function(item){return item.index===nextDonorCursor;});
                var donor = retainedDonor || donors.map(function(candidate){return copy(candidate,{distance:(candidate.index-cursor+activities.length)%activities.length});}).filter(function(item){return item.distance>0;}).sort(function(left, right){return left.distance - right.distance || left.index - right.index;})[0];
                if (donor) {
                    fundedSeconds = Math.min(remainingBatch, safeSeconds(donor.activity.timeRemaining));
                    donor.activity.timeRemaining -= fundedSeconds;
                    nextDonorCursor = donor.activity.timeRemaining > 0 ? donor.index : -1;
                    donatedSecondsById[donor.activity.id] = (donatedSecondsById[donor.activity.id] || 0) + fundedSeconds;
                }
            } else if (overtimeDrainStrategy === "proportional" && donors.length > 0) {
                var totalAvailable = donors.reduce(function(sum, donor){return sum + safeSeconds(donor.activity.timeRemaining);}, 0);
                fundedSeconds = Math.min(remainingBatch, totalAvailable);
                var shares = donors.map(function(donor){
                    var exact = totalAvailable > 0 ? fundedSeconds * donor.activity.timeRemaining / totalAvailable : 0;
                    return copy(donor,{amount:Math.floor(exact),remainder:exact-Math.floor(exact)});
                });
                var unassigned = fundedSeconds - shares.reduce(function(sum, share){return sum + share.amount;}, 0);
                shares.slice().sort(function(left, right){return right.remainder - left.remainder || left.index - right.index;}).forEach(function(share){
                    if (unassigned <= 0) return;
                    share.amount += 1;
                    unassigned -= 1;
                });
                shares.forEach(function(share){
                    if (share.amount <= 0) return;
                    share.activity.timeRemaining -= share.amount;
                    donatedSecondsById[share.activity.id] = (donatedSecondsById[share.activity.id] || 0) + share.amount;
                });
                nextDonorCursor = -1;
            }
            if (fundedSeconds > 0) {
                receivedSecondsById[current.id] = (receivedSecondsById[current.id] || 0) + fundedSeconds;
            }
            var overtimeSeconds = overtimeDrainStrategy === "next" && fundedSeconds > 0 ? fundedSeconds : remainingBatch;
            current.timeRemaining -= overtimeSeconds;
            remainingBatch -= overtimeSeconds;
            appendActivitySlice(current.id, overtimeSeconds, "overtime");
            continue;
        }
        current.isCompleted = true;
        current.timeRemaining = 0;
        current.completedElapsedSeconds = Math.max(safeSeconds(current.completedElapsedSeconds), plannedSeconds(current));
        completedActivityIds.push(current.id);
        completeParentWhenFamilyDone(current);
        var next = nextIncompleteIndex(activities, cursor);
        if (next < 0) {
            remainingBatch = 0;
            break;
        }
        cursor = next;
    }
    return {
        activities:activities,
        currentActivityIndex: cursor,
        isComplete: activities.length > 0 && activities.every(function(activity){return activity.isCompleted;}),
        vaultSeconds: nextVault,
        flowDrainSourceId: nextFlowSource,
        donorCursor: nextDonorCursor,
        donatedSecondsById:donatedSecondsById,
        receivedSecondsById:receivedSecondsById,
        completedActivityIds:completedActivityIds,
        activitySlices:activitySlices,
        excludedSeconds: breakSeconds
    };
}

root.TimeSliceEngine={advanceSessionRun:advanceSessionRun,allocateSessionSeconds:allocateSessionSeconds,distributeEarlyCompletion:distributeEarlyCompletion,buildProgressEntries:buildProgressEntries};
})(window);


// Shared timestamp-based session reducer. Same code runs on phone and Tizen watch.
function createCloudEngine(advance, distribute) {
  function clone(x){return JSON.parse(JSON.stringify(x));}
  function add(map, id, n){map[id]=(map[id]||0)+n;}
  function merge(map,other){Object.keys(other||{}).forEach(function(id){add(map,id,other[id]);});}
  function eligible(a){return a&&!a.isCompleted&&!a.ownTimerCompleted;}
  function next(s){for(var k=1;k<=s.activities.length;k++){var i=(s.index+k)%s.activities.length;if(eligible(s.activities[i])&&!s.activities[i].manualOnly)return i;}return -1;}
  function finish(s,t){s.status="finished";s.endedAt=t;s.anchor=t;return s;}
  function create(id,payload,t){
    var ids=Object.create(null);payload.activities.forEach(function(a){if(typeof a.id!=="string"||!a.id||a.id==="__proto__"||a.id==="constructor"||a.id==="prototype"||ids[a.id])throw Error("Invalid activity ID");ids[a.id]=true;});
    var items=payload.activities.map(function(a){var b=clone(a);b.duration=b.plannedSeconds/60;b.timeRemaining=b.plannedSeconds;b.isCompleted=false;b.ownTimerCompleted=false;return b;});
    return {version:1,id:id,title:payload.title,activities:items,plan:clone(items),options:clone(payload.options||{}),status:"running",anchor:t,startedAt:t,index:0,vault:0,donor:-1,actual:{},overtime:{},donated:{},received:{},batches:[]};
  }
  function project(raw,t){
    var s=clone(raw);if(s.status!=="running")return s;
    var elapsed=Math.max(0,Math.floor((t-s.anchor)/1000));if(!elapsed)return s;
    var before=s.anchor,o=s.options||{};
    var r=advance({activities:s.activities,currentActivityIndex:s.index,elapsedSeconds:elapsed,overtimeMode:o.overtimeMode||"none",overtimeDrainStrategy:o.overtimeDrainStrategy||"proportional",earlyCompletionPolicy:o.earlyCompletionPolicy||"vault",earlyCompletionTargetId:o.earlyCompletionTargetId,vaultSeconds:s.vault,donorCursor:s.donor});
    s.activities=r.activities;s.index=r.currentActivityIndex;s.vault=r.vaultSeconds;s.donor=r.donorCursor;s.anchor=before+elapsed*1000;
    (r.activitySlices||[]).forEach(function(x){add(s.actual,x.activityId,x.durationSeconds);if(x.kind==="overtime")add(s.overtime,x.activityId,x.durationSeconds);});
    merge(s.donated,r.donatedSecondsById);merge(s.received,r.receivedSecondsById);
    if(r.activitySlices.length)s.batches.push({observedAtMs:s.anchor,elapsedSeconds:elapsed,slices:r.activitySlices});
    if(r.isComplete){var consumed=r.activitySlices.reduce(function(n,x){return Math.max(n,x.offsetSeconds+x.durationSeconds);},0);finish(s,before+consumed*1000);}
    return s;
  }
  function command(raw,t,action,id){
    var s=project(raw,t),a=s.activities[s.index],o=s.options||{};
    if(action==="archive"&&s.status==="finished"){s.status="archived";return s;}
    if(s.status==="finished"||s.status==="archived")return s;
    if(action==="pause"&&s.status==="running"){s.status="paused";s.anchor=t;return s;}
    if(action==="resume"&&s.status==="paused"){s.status="running";s.anchor=t;return s;}
    if(action==="end")return finish(s,t);
    if(action==="select"){
      for(var i=0;i<s.activities.length;i++)if(s.activities[i].id===id&&eligible(s.activities[i])){s.index=i;s.anchor=t;break;}return s;
    }
    if(action!=="complete"||!a||a.id!==id||!eligible(a)||s.activities.some(function(b){return b.parentActivityId===a.id&&!b.isCompleted;}))return s;
    var leftover=a.countUp?0:Math.max(0,a.timeRemaining);a.isCompleted=true;a.ownTimerCompleted=true;a.completedElapsedSeconds=s.actual[a.id]||0;if(!a.countUp)a.timeRemaining=0;
    function redistribute(activityId,seconds){if(!seconds)return;var r=distribute(s.activities,activityId,seconds,o.earlyCompletionPolicy||"vault",o.earlyCompletionTargetId);s.activities=r.activities;s.vault+=r.vaultSeconds;}
    redistribute(a.id,leftover);
    if(a.parentActivityId){var parent=s.activities.filter(function(b){return b.id===a.parentActivityId;})[0];if(parent&&!parent.isCompleted&&!s.activities.some(function(b){return b.parentActivityId===parent.id&&!b.isCompleted;})){var rest=Math.max(0,parent.timeRemaining);parent.isCompleted=true;parent.ownTimerCompleted=true;parent.timeRemaining=0;parent.completedElapsedSeconds=s.actual[parent.id]||0;redistribute(parent.id,rest);}}
    var idx=next(s);if(idx<0)return finish(s,t);s.index=idx;s.anchor=t;return s;
  }
  function overall(s){var total=s.plan.reduce(function(n,a){return n+a.plannedSeconds;},0),remaining=s.activities.reduce(function(n,a){return n+(a.countUp?0:Math.max(0,a.timeRemaining));},0);return total?Math.max(0,Math.min(100,(total-remaining)/total*100)):0;}
  function report(s){var rows=s.plan.map(function(a){var p=a.plannedSeconds,n=s.actual[a.id]||0;return {id:a.id,name:a.name,color:a.color,parentActivityId:a.parentActivityId,planned:p,actual:n,delta:n-p,pct:p?n/p*100:0,overtimeSeconds:s.overtime[a.id]||0,drainedSeconds:s.donated[a.id]||0,receivedOvertime:s.received[a.id]||0};});var totals={planned:0,actual:0,delta:0,pct:0,overtime:0,drained:0,received:0};rows.forEach(function(a){totals.planned+=a.planned;totals.actual+=a.actual;totals.overtime+=a.overtimeSeconds;totals.drained+=a.drainedSeconds;totals.received+=a.receivedOvertime;});totals.delta=totals.actual-totals.planned;totals.pct=totals.planned?totals.actual/totals.planned*100:0;return {rows:rows,totals:totals};}
  return {create:create,project:project,command:command,overall:overall,report:report};
}

if(window.TimeSliceEngine)window.TimeSliceCloud=createCloudEngine(window.TimeSliceEngine.advanceSessionRun,window.TimeSliceEngine.distributeEarlyCompletion);
