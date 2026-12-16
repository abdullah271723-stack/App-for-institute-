// Offline cache for Student Directory. Bump VERSION when any app file changes.
const VERSION = 'students-v1.18';
const FILES = ['./', './index.html', './manifest.webmanifest', './icon-192.png', './icon-512.png'];

self.addEventListener('install', e => {
  e.waitUntil(caches.open(VERSION).then(c => c.addAll(FILES)).then(() => self.skipWaiting()));
});

self.addEventListener('activate', e => {
  e.waitUntil(
    caches.keys()
      .then(keys => Promise.all(keys.filter(k => k !== VERSION).map(k => caches.delete(k))))
      .then(() => self.clients.claim())
  );
});

// Network first for the page (so updates arrive when online), cache for everything else.
self.addEventListener('fetch', e => {
  if (e.request.method !== 'GET') return;
  // Online backup and other sites: never touch.
  if (new URL(e.request.url).origin !== self.location.origin) return;
  // The online portal (./portal/) is a separate app: never serve or cache it from here.
  if (new URL(e.request.url).pathname.startsWith(new URL('./portal/', self.registration.scope).pathname)) return;
  const isPage = e.request.mode === 'navigate';
  if (isPage) {
    e.respondWith(
      fetch(e.request)
        .then(r => { const copy = r.clone(); caches.open(VERSION).then(c => c.put('./index.html', copy)); return r; })
        .catch(() => caches.match('./index.html'))
    );
  } else {
    e.respondWith(caches.match(e.request).then(r => r || fetch(e.request)));
  }
});
