"use strict";
var CACHE="timeslice-watch-v24",PAGE=new URL("index.html",self.location.href).href,CAPACITY=new URL("capacity.html",self.location.href).href;
function fresh(url){return fetch(url,{cache:"no-cache"}).then(function(r){if(!r.ok)throw Error("Unavailable");return r;});}
self.addEventListener("install",function(e){e.waitUntil(caches.open(CACHE).then(function(c){
 return Promise.all([fresh(PAGE+"?v=24").then(function(r){return c.put(PAGE,r);}),fresh(CAPACITY).then(function(r){return c.put(CAPACITY,r);}).catch(function(){})]);
}).then(function(){return self.skipWaiting();}));});
self.addEventListener("activate",function(e){e.waitUntil(caches.keys().then(function(keys){return Promise.all(keys.filter(function(k){return k.indexOf("timeslice-watch-")===0&&k!==CACHE;}).map(function(k){return caches.delete(k);}));}).then(function(){return self.clients.claim();}));});
self.addEventListener("fetch",function(e){var u=new URL(e.request.url),p=new URL(PAGE);if(e.request.method!=="GET"||u.origin!==p.origin)return;
 var target=u.pathname===new URL(CAPACITY).pathname?CAPACITY:(u.pathname===p.pathname||u.pathname===p.pathname.replace(/index\.html$/,""))?PAGE:null;if(!target)return;
 e.respondWith(caches.open(CACHE).then(function(c){var network=fresh(e.request).then(function(r){return c.put(target,r.clone()).then(function(){return r;},function(){return r;});});
 var timeout=new Promise(function(_,reject){setTimeout(function(){reject(Error("Timeout"));},4500);});return Promise.race([network,timeout]).catch(function(){return c.match(target).then(function(r){return r||network;});});}));});
