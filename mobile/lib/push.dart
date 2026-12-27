import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'alerts.dart';

/// Runs when a push arrives while the app is in the background or closed.
/// Android shows the notification itself; this only saves the alert so it is
/// in the list when the app is next opened.
@pragma('vm:entry-point')
Future<void> handleBackgroundPush(RemoteMessage message) async {
  await AlertStore.add(AlertEntry.fromPush(message.data));
}

/// Pairing this phone with a Mac, and receiving its alerts.
///
/// The Mac publishes every alert to a private Firebase topic named after its
/// pairing code. Pairing is just subscribing to that topic, so the phone never
/// needs a network route to the Mac.
class Push {
  static const _codeKey = 'pairing_code';

  /// False when the app was built without a Firebase configuration file.
  static bool available = false;

  static Future<void> start() async {
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(handleBackgroundPush);
      available = true;
    } on Object {
      available = false;
    }
  }

  static String _topic(String code) => 'heyhuman-$code';

  /// Pairing codes are 12 letters and digits; tolerate spaces, dashes and capitals.
  static String normalize(String input) =>
      input.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');

  static Future<String> pairedCode() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_codeKey) ?? '';
  }

  /// Asks for notification permission and subscribes to the Mac's alerts.
  /// Returns false if the user refused notifications.
  static Future<bool> pair(String code) async {
    final messaging = FirebaseMessaging.instance;
    final settings = await messaging.requestPermission();
    if (settings.authorizationStatus == AuthorizationStatus.denied) return false;
    final previous = await pairedCode();
    if (previous.isNotEmpty && previous != code) {
      await messaging.unsubscribeFromTopic(_topic(previous));
    }
    await messaging.subscribeToTopic(_topic(code));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_codeKey, code);
    return true;
  }

  static Future<void> unpair() async {
    final code = await pairedCode();
    if (code.isEmpty) return;
    await FirebaseMessaging.instance.unsubscribeFromTopic(_topic(code));
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_codeKey);
  }
}
