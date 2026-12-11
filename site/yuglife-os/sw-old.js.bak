/* YugMind AI service worker: keeps the app shell on the device so the page opens without internet. */
const CACHE="yuglife-os-v2";
const SHELL=["./","./index.html","./app.js","./style.css","./manifest.json","./logo.webp","./favicon-32.png","./icon-192.png","./icon-512.png"];
self.addEventListener("install",e=>{
  e.waitUntil(caches.open(CACHE).then(c=>c.addAll(SHELL)).then(()=>self.skipWaiting()));
});
self.addEventListener("activate",e=>{
  e.waitUntil(caches.keys().then(ks=>Promise.all(ks.filter(k=>k!==CACHE).map(k=>caches.delete(k)))).then(()=>self.clients.claim()));
});
self.addEventListener("fetch",e=>{
  const req=e.request;
  if(req.method!=="GET") return;
  const u=new URL(req.url);
  if(u.origin!==self.location.origin) return;
  if(req.mode==="navigate"){
    e.respondWith(fetch(req).then(r=>{ const cp=r.clone(); caches.open(CACHE).then(c=>c.put("./index.html",cp)).catch(()=>{}); return r; })
      .catch(()=>caches.match("./index.html").then(r=>r||caches.match("./"))));
    return;
  }
  e.respondWith(caches.match(req).then(hit=>hit||fetch(req).then(res=>{ const cp=res.clone(); caches.open(CACHE).then(c=>c.put(req,cp)).catch(()=>{}); return res; })));
});
