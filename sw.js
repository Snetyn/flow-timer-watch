"use strict";
var NAME="flow-timer-offline-v35";
var ROOT=new URL("./",self.location.href).href;
var ICON=new URL("icon.png",ROOT).href;
var CHECKLIST=new URL("checklist.html",ROOT).href;
self.addEventListener("install",function(event){
  event.waitUntil(caches.open(NAME).then(function(cache){
    return cache.addAll([ROOT,ICON]).then(function(){return cache.add(CHECKLIST).catch(function(){});});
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
  var page=u.pathname===new URL(ROOT).pathname||u.pathname===new URL("index.html",ROOT).pathname;
  var checklist=u.pathname===new URL(CHECKLIST).pathname;
  if(page||checklist){
    var canonical=checklist?CHECKLIST:ROOT;
    var work=caches.open(NAME).then(function(cache){
      var fresh=fetch(req,{cache:'no-cache'}).then(function(response){
        if(!response.ok)throw new Error("Page not available");
        return cache.put(canonical,response.clone()).then(function(){return response;},function(){return response;});
      });
      var timely=new Promise(function(resolve,reject){
        var timeout=setTimeout(function(){reject(new Error("Network timeout"));},6500);
        fresh.then(function(response){clearTimeout(timeout);resolve(response);},function(error){clearTimeout(timeout);reject(error);});
      });
      return timely.catch(function(){return cache.match(canonical).then(function(cached){if(cached)return cached;return fresh;});});
    });
    event.respondWith(work);return;
  }
  if(u.href===ICON){
    event.respondWith(caches.open(NAME).then(function(cache){return cache.match(ICON).then(function(response){return response||fetch(req);});}));
  }
});