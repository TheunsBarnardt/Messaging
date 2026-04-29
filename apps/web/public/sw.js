// Service Worker for CPF Messenger web client.
//
// - Bare-bones offline shell (caches HTML and key assets on install).
// - Web Push handler — opens the conversation when the user taps the notification.
//   Push payloads carry `{conversation_id, message_id, seq, sender_id}` per the
//   Phase 9 design (no plaintext server-side post-Phase 8). We show a generic
//   "New message" notification; decryption happens after the user opens the app.

const CACHE = 'cpf-shell-v1';
const SHELL = ['/'];

self.addEventListener('install', (event) => {
  event.waitUntil(caches.open(CACHE).then((c) => c.addAll(SHELL)));
  self.skipWaiting();
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches
      .keys()
      .then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k)))),
  );
  self.clients.claim();
});

self.addEventListener('fetch', (event) => {
  const { request } = event;
  if (request.method !== 'GET') return;

  // Network-first for navigation; fall back to cached shell when offline.
  if (request.mode === 'navigate') {
    event.respondWith(fetch(request).catch(() => caches.match('/')));
    return;
  }
});

self.addEventListener('push', (event) => {
  let data = {};
  try {
    data = event.data ? event.data.json() : {};
  } catch {
    // ignore
  }

  const title = 'New message';
  const body = data.preview || 'You have a new encrypted message.';
  const tag = data.conversation_id || 'cpf-msg';

  event.waitUntil(
    self.registration.showNotification(title, {
      body,
      tag,
      icon: '/icon-192.png',
      badge: '/icon-192.png',
      data,
    }),
  );
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const convId = event.notification.data && event.notification.data.conversation_id;
  const target = convId ? `/app/c/${convId}` : '/app';
  event.waitUntil(
    self.clients.matchAll({ type: 'window' }).then((wins) => {
      for (const w of wins) {
        if ('focus' in w) {
          w.navigate(target);
          return w.focus();
        }
      }
      return self.clients.openWindow(target);
    }),
  );
});
