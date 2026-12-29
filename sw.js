const CACHE='const CACHE='fudo-dojo-manager-v121';';
const SHELL=[
  './',
  './index.html',
  './safeguarding.html',
  './club-documents.html',
  './config.js',
  './manifest.webmanifest',
  './icons/icon-192.png',
  './icons/icon-512.png',
  './icons/notification-badge.png',
  './icons/fudo-push-status-icon.svg',
  './Exo2-ExtraBold.otf',
  './Montserrat-Regular.ttf'
];

self.addEventListener('install',event=>{
  event.waitUntil(
    caches.open(CACHE)
      .then(cache=>cache.addAll(SHELL))
      .then(()=>self.skipWaiting())
  );
});

self.addEventListener('activate',event=>{
  event.waitUntil(
    caches.keys()
      .then(keys=>Promise.all(keys.filter(key=>key!==CACHE).map(key=>caches.delete(key))))
      .then(()=>self.clients.claim())
  );
});

self.addEventListener('fetch',event=>{
  const request=event.request;
  if(request.method!=='GET')return;

  const url=new URL(request.url);
  if(url.origin!==self.location.origin)return;

  const path=url.pathname;
  const isSyllabus=path.endsWith('/knowledge-files/ZBIORCZY SYLLABUS FUDO DOJO.pdf');
  const isDocument=request.mode==='navigate'||path.endsWith('/index.html')||path.endsWith('/knowledge-materials.html')||path==='/'||path.endsWith('/')||isSyllabus;
  const isConfig=path.endsWith('/config.js');
  const isManifest=path.endsWith('/manifest.webmanifest');

  // Network-first for HTML/config/manifest prevents stale app settings after deploy.
  if(isDocument||isConfig||isManifest){
    event.respondWith((async()=>{
      try{
        const response=await fetch(request);
        if(response.ok){
          const cache=await caches.open(CACHE);
          await cache.put(request,response.clone());
        }
        return response;
      }catch(error){
        const cached=await caches.match(request);
        if(cached)return cached;
        if(isDocument){
          const shell=await caches.match('./index.html');
          if(shell)return shell;
        }
        return new Response('Offline — połącz się z internetem i odśwież aplikację.',{
          status:503,
          headers:{'Content-Type':'text/plain; charset=utf-8'}
        });
      }
    })());
    return;
  }

  // Cache-first for versioned/static assets; never return index.html for an asset URL.
  event.respondWith((async()=>{
    const cached=await caches.match(request);
    if(cached)return cached;
    try{
      const response=await fetch(request);
      if(response.ok){
        const cache=await caches.open(CACHE);
        await cache.put(request,response.clone());
      }
      return response;
    }catch(error){
      return new Response('Zasób niedostępny offline.',{
        status:503,
        headers:{'Content-Type':'text/plain; charset=utf-8'}
      });
    }
  })());
});

self.addEventListener('push',event=>{
 let data={};try{data=event.data?event.data.json():{}}catch(e){data={body:event.data?.text()||''}}
 const title=data.title||'Fudō Dōjō';
 const options={body:data.body||'Masz nowe powiadomienie z klubu.',icon:'./icons/icon-192.png',badge:'./icons/fudo-push-status-icon.svg',tag:data.tag||'fudo-notification',data:{url:data.url||'./'},renotify:false};
 event.waitUntil(self.registration.showNotification(title,options));
});
self.addEventListener('notificationclick',event=>{
 event.notification.close();
 const target=new URL(event.notification.data?.url||'./',self.location.origin).href;
 event.waitUntil(clients.matchAll({type:'window',includeUncontrolled:true}).then(list=>{
  for(const client of list){if(new URL(client.url).origin===self.location.origin){client.navigate(target);return client.focus()}}
  return clients.openWindow(target);
 }));
});
