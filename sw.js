/**
 * QuizArena Service Worker (Hardened)
 * ONLY caches static public shell assets.
 * NEVER caches private quiz data, admin data, participant data, auth, or API calls.
 */
const CACHE_NAME = 'quizarena-static-v2';
const PUBLIC_STATIC_ASSETS = [
  './index.html',
  './mobile.html',
  './manifest.json',
  './css/styles.css',
  './js/tailwind-config.js',
  './assets/hero_quiz_illustration.jpg'
];

function isSensitiveRequest(url) {
  const path = url.pathname.toLowerCase();
  const host = url.hostname.toLowerCase();
  if (host.includes('supabase.co') || host.includes('googleapis.com')) return true;
  if (
    path.includes('/api/') ||
    path.includes('/rest/') ||
    path.includes('/auth/') ||
    path.includes('/storage/') ||
    path.includes('owner.html') ||
    path.includes('admin.html') ||
    path.includes('participant.html')
  ) {
    return true;
  }
  return false;
}

self.addEventListener('install', (event) => {
  event.waitUntil(
    caches.open(CACHE_NAME).then((cache) => cache.addAll(PUBLIC_STATIC_ASSETS)).catch(() => {})
  );
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(keys.filter((k) => k !== CACHE_NAME).map((k) => caches.delete(k)))
    )
  );
  self.clients.claim();
});

self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET') return;
  const url = new URL(event.request.url);
  if (isSensitiveRequest(url)) {
    // Always hit network directly; never store private/admin/participant data in shared cache
    event.respondWith(fetch(event.request));
    return;
  }
  event.respondWith(
    caches.match(event.request).then((cached) => cached || fetch(event.request).catch(() => cached))
  );
});
