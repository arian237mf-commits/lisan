const scope = self.registration.scope;
const prefix = 'lisan-shell:' + scope + ':';
const name = prefix + version;
const urls = new Set(files.map(f => new URL(f, scope).href));
self.addEventListener('install', e => {
  e.waitUntil(caches.open(name).then(cache => cache.addAll(
    Array.from(urls, url => new Request(url, {cache: 'reload'}))
  )));
});
self.addEventListener('activate', e => {
  e.waitUntil((async () => {
    await self.clients.claim();
    for (const key of await caches.keys()) {
      if (key.startsWith(prefix) && key !== name) await caches.delete(key);
    }
  })());
});
self.addEventListener('fetch', e => {
  if (e.request.method !== 'GET') return;
  const url = new URL(e.request.url);
  url.search = '';
  const key = url.href === scope ? scope + 'index.html' : url.href;
  if (urls.has(key)) {
    e.respondWith(caches.open(name).then(async cache =>
      (await cache.match(key)) || fetch(e.request)));
  }
});
