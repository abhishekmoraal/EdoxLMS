// Push notifications for EDOX Library on the web (Firebase Cloud Messaging). Shows pushes that arrive while the site
// is in the background or closed; tapping one opens the page sent by the server (send_push sets fcm_options.link
// when EDOX_WEB_URL is set). The Firebase JS version matches the one FlutterFire loads.
importScripts('https://www.gstatic.com/firebasejs/11.9.1/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/11.9.1/firebase-messaging-compat.js');
importScripts('firebase-config.js');

const config = self.EDOX_FIREBASE_CONFIG || {};
if (config.apiKey && config.projectId && config.appId) {
  firebase.initializeApp(config);
  // Messages with a "notification" part are shown by Firebase itself.
  firebase.messaging();
}

// A tap without a link (EDOX_WEB_URL not set): open or focus the app on its notification list.
self.addEventListener('notificationclick', (event) => {
  const link = event.notification?.data?.FCM_MSG?.notification?.click_action;
  if (link) return; // Firebase opens the link itself
  event.notification.close();
  const route = event.notification?.data?.FCM_MSG?.data?.route || '/notifications';
  const url = new URL(`./#${route}`, self.registration.scope).href;
  event.waitUntil(
    clients.matchAll({ type: 'window', includeUncontrolled: true }).then((windows) => {
      for (const w of windows) {
        if ('focus' in w) {
          w.navigate(url);
          return w.focus();
        }
      }
      return clients.openWindow(url);
    }),
  );
});
