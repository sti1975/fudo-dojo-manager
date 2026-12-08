const CACHE='fudo-dojo-manager-v111';
const SHELL=[
  './',
  './index.html',
  './safeguarding.html',
  './club-documents.html',
  './statut.html.gz',
  './deklaracja.html.gz',
  './config.js',
  './manifest.webmanifest',
  './icons/icon-192.png',
  './icons/icon-512.png',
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
  const isDocument=request.mode==='navigate'||path.endsWith('/index.html')||path==='/'||path.endsWith('/');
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
