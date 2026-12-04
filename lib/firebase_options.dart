// Placeholder until the EDOX Library Firebase project is connected. Running `flutterfire configure` (see
// docs/SETUP.md, "Push notifications") replaces this whole file with the project's real settings.
//
// Until then the app works as before: it still asks for notification permission, but push is off (no Firebase).
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform =>
      throw UnsupportedError('Firebase is not configured yet. Run flutterfire configure (docs/SETUP.md).');
}
