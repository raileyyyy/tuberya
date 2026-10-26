// Register the click handler before Firebase installs its default handler.
self.addEventListener('notificationclick', (event) => {
  event.stopImmediatePropagation();
  event.notification.close();
  const payload = event.notification.data?.FCM_MSG;
  const alertId = payload?.data?.alert_id;
  const url = new URL('./', self.location.href);
  if (typeof alertId === 'string' && !alertId.includes('/')) url.searchParams.set('alert', alertId);
  if (typeof payload?.data?.recipient_id === 'string') url.searchParams.set('recipient', payload.data.recipient_id);
  event.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(async (clients) => {
    const existing = clients.find((client) => new URL(client.url).origin === url.origin);
    if (existing) { await existing.navigate(url.href); return existing.focus(); }
    return self.clients.openWindow(url.href);
  }));
});
importScripts('https://www.gstatic.com/firebasejs/12.17.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/12.17.0/firebase-messaging-compat.js');
importScripts('./firebase-messaging-config.js');
firebase.initializeApp(self.TUBERYA_FIREBASE_CONFIG);
firebase.messaging();
// Firebase displays background notification payloads; no second display call.
