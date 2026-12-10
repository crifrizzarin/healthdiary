self.addEventListener("install",()=>self.skipWaiting());
self.addEventListener("activate",e=>e.waitUntil(self.clients.claim()));
self.addEventListener("notificationclick",e=>{
  e.notification.close();
  e.waitUntil(self.clients.matchAll({type:"window",includeUncontrolled:true}).then(list=>{
    const open=list.find(c=>c.url.startsWith(self.registration.scope));
    return open?open.focus():self.clients.openWindow(self.registration.scope);
  }));
});
self.addEventListener("push",e=>{
  let d={};
  try{d=e.data.json();}catch(_){}
  e.waitUntil(self.registration.showNotification(d.title||"Diario Salute",{body:d.body||"",tag:d.tag,icon:"icona.png"}));
});
