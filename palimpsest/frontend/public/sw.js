const SHELL_CACHE = "palimpsest-shell-v4";
let generation = 0;

self.addEventListener("install", event => {
  event.waitUntil(caches.open(SHELL_CACHE).then(cache => cache.addAll(["/", "/icon.svg", "/manifest.webmanifest"])).then(() => self.skipWaiting()));
});
self.addEventListener("activate", event => {
  event.waitUntil((async () => {
    await Promise.all((await caches.keys()).filter(name => name.startsWith("palimpsest-") && name !== SHELL_CACHE).map(name => caches.delete(name)));
    await self.clients.claim();
  })());
});
self.addEventListener("message", event => {
  if (["CLEAR_ALL", "CLEAR_SENSITIVE_CACHE"].includes(event.data?.type)) {
    generation += 1;
    event.waitUntil((async () => {
      await Promise.all((await caches.keys()).filter(name => name.startsWith("palimpsest-")).map(name => caches.delete(name)));
      event.ports[0]?.postMessage({ cleared: true });
    })());
  }
  if (event.data?.type === "CACHE_SHELL_URLS" && Array.isArray(event.data.urls)) {
    const urls = event.data.urls.filter(url => typeof url === "string" && url.startsWith("/_next/static/"));
    event.waitUntil(caches.open(SHELL_CACHE).then(cache => cache.addAll(urls)));
  }
});
self.addEventListener("fetch", event => {
  const url = new URL(event.request.url);
  if (event.request.method !== "GET" || url.origin !== self.location.origin || url.pathname.startsWith("/api/")) return;
  const safeShell = url.pathname === "/" || url.pathname === "/icon.svg" || url.pathname === "/manifest.webmanifest" || url.pathname.startsWith("/_next/static/");
  if (!safeShell) return;
  event.respondWith((async () => {
    const epoch = generation;
    const cache = await caches.open(SHELL_CACHE);
    try {
      const response = await fetch(event.request);
      if (response.ok && epoch === generation) await cache.put(event.request, response.clone());
      return response;
    } catch (error) {
      const cached = await cache.match(event.request);
      if (cached && epoch === generation) return cached;
      throw error;
    }
  })());
});
