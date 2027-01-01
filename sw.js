"use strict";
var NAME="flow-timer-offline-v90";
var ROOT=new URL("./",self.location.href).href;
var ICON=new URL("icon.png",ROOT).href;
var CHECKLIST=new URL("checklist.html",ROOT).href;
var PHONE_ASSETS=["flow-phone.webmanifest","flow-phone-192.png","flow-phone-512.png","flow-phone-maskable.png"].map(function(name){return new URL(name,ROOT).href;});
function freshPage(url){
  var fresh=new URL(url);
  fresh.searchParams.set("_flowFresh",String(Date.now()));
  return fetch(fresh.href,{cache:"no-store",credentials:"same-origin"}).then(function(response){
    if(!response.ok)throw new Error("Page not available");
    return response;
  });
}
function keepPage(cache,key,response){
  return cache.put(key,response.clone()).then(function(){return response;},function(){return response;});
}
self.addEventListener("install",function(event){
  event.waitUntil(caches.open(NAME).then(function(cache){
    return Promise.all([cache.addAll([ROOT,ICON].concat(PHONE_ASSETS)),freshPage(CHECKLIST).then(function(response){return cache.put(CHECKLIST,response);})]);
  }).then(function(){return self.skipWaiting();}));
});
self.addEventListener("activate",function(event){
  event.waitUntil(caches.keys().then(function(names){
    return Promise.all(names.filter(function(name){return name.indexOf("flow-timer-offline-")===0&&name!==NAME;}).map(function(name){return caches.delete(name);}));
  }).then(function(){return self.clients.claim();}));
});
self.addEventListener("fetch",function(event){
  var req=event.request,u=new URL(req.url);
  if(req.method!=="GET"||u.origin!==self.location.origin)return;
  // Cache the pinned release separately so it never replaces the stable fallback.
  if(u.pathname===new URL('checklist-v111.html',ROOT).pathname||u.pathname===new URL('checklist-v110.html',ROOT).pathname||u.pathname===new URL('checklist-v109.html',ROOT).pathname||u.pathname===new URL('checklist-v108.html',ROOT).pathname||u.pathname===new URL('checklist-v107.html',ROOT).pathname||u.pathname===new URL('checklist-v106.html',ROOT).pathname||u.pathname===new URL('checklist-v104.html',ROOT).pathname||u.pathname===new URL('checklist-v100.html',ROOT).pathname||u.pathname===new URL('checklist-v99.html',ROOT).pathname||u.pathname===new URL('checklist-v98.html',ROOT).pathname||u.pathname===new URL('checklist-v97.html',ROOT).pathname||u.pathname===new URL('checklist-v96.html',ROOT).pathname||u.pathname===new URL('checklist-v95.html',ROOT).pathname||u.pathname===new URL('checklist-v94.html',ROOT).pathname||u.pathname===new URL('checklist-v92.html',ROOT).pathname||u.pathname===new URL('checklist-v93.html',ROOT).pathname){
    var pinned=new URL(u.pathname,ROOT).href;
    event.respondWith(caches.open(NAME).then(function(cache){
      return freshPage(req.url).then(function(response){return keepPage(cache,pinned,response);})
        .catch(function(error){return cache.match(pinned).then(function(hit){if(hit)return hit;throw error;});});
    }));return;
  }
  var page=u.pathname===new URL(ROOT).pathname||u.pathname===new URL("index.html",ROOT).pathname;
  var checklist=u.pathname===new URL(CHECKLIST).pathname;
  if(page||checklist){
    var canonical=checklist?CHECKLIST:ROOT;
    event.respondWith(caches.open(NAME).then(function(cache){
      return freshPage(req.url).then(function(response){return keepPage(cache,canonical,response);}).catch(function(error){
        return cache.match(canonical).then(function(cached){if(cached)return cached;throw error;});
      });
    }));return;
  }
  if(u.href===ICON||PHONE_ASSETS.indexOf(u.href)!==-1){
    event.respondWith(caches.open(NAME).then(function(cache){return cache.match(u.href).then(function(response){return response||fetch(req);});}));
  }
});
