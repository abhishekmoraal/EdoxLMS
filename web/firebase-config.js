// Firebase web app settings of the EDOX Library Firebase project, for the push service worker
// (firebase-messaging-sw.js). Copy them from Firebase console > Project settings > Your apps > Web app > SDK setup
// (the same values `flutterfire configure` writes into lib/firebase_options.dart for web). They are public, not secrets.
// While apiKey is empty, web push stays off; the app itself works as before.
self.EDOX_FIREBASE_CONFIG = {
  apiKey: '',
  authDomain: '',
  projectId: '',
  storageBucket: '',
  messagingSenderId: '',
  appId: '',
};
