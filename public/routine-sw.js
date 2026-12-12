self.addEventListener("install",()=>self.skipWaiting());
self.addEventListener("activate",e=>e.waitUntil(self.clients.claim()));

/* Notifiche push inviate dal server personale (Web Push): arrivano anche con l'app chiusa. */
self.addEventListener("push",e=>{
  let data={};
  try{data=e.data?e.data.json():{};}catch(err){data={body:e.data?e.data.text():""};}
  const title=data.title||"Diario Salute";
  e.waitUntil(self.registration.showNotification(title,{
    body:data.body||"",
    tag:data.tag||"diario-push",
    data:{url:data.url||""}
  }));
});

self.addEventListener("notificationclick",e=>{
  e.notification.close();
  const target=(()=>{
    try{return new URL((e.notification.data&&e.notification.data.url)||"",self.registration.scope).href;}
    catch(err){return self.registration.scope;}
  })();
  e.waitUntil(self.clients.matchAll({type:"window",includeUncontrolled:true}).then(list=>{
    const open=list.find(c=>c.url.startsWith(self.registration.scope));
    return open?open.focus():self.clients.openWindow(target);
  }));
});
