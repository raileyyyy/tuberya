import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/foundation.dart';

/// Local testing against the Firebase emulators instead of the real project
/// (docs/background_alerts.md). Off unless the app is built with
/// `--dart-define=USE_FIREBASE_EMULATORS=true`; normal builds are unchanged.
class FirebaseEmulators {
  FirebaseEmulators._();

  static const bool enabled = bool.fromEnvironment('USE_FIREBASE_EMULATORS');

  /// 10.0.2.2 is the computer running the emulators, as seen from the
  /// Android emulator.
  static const String host = String.fromEnvironment(
    'FIREBASE_EMULATOR_HOST',
    defaultValue: '10.0.2.2',
  );

  /// The emulators' ports, as in firebase.json; override with
  /// `--dart-define` when one of them is taken on the computer.
  static const int authPort = int.fromEnvironment(
    'AUTH_EMULATOR_PORT',
    defaultValue: 9099,
  );
  static const int firestorePort = int.fromEnvironment(
    'FIRESTORE_EMULATOR_PORT',
    defaultValue: 8080,
  );
  static const int databasePort = int.fromEnvironment(
    'DATABASE_EMULATOR_PORT',
    defaultValue: 9000,
  );

  /// Call right after `Firebase.initializeApp`, before any other Firebase
  /// use. The app and the background monitor each call it; they share the
  /// native Firebase instances, so the second call may report that they are
  /// already set up, which is harmless.
  static Future<void> connect() async {
    if (!enabled) return;
    try {
      await FirebaseAuth.instance.useAuthEmulator(host, authPort);
    } catch (error) {
      debugPrint('Auth emulator: $error');
    }
    try {
      FirebaseFirestore.instance.useFirestoreEmulator(host, firestorePort);
    } catch (error) {
      debugPrint('Firestore emulator: $error');
    }
    try {
      FirebaseDatabase.instance.useDatabaseEmulator(host, databasePort);
    } catch (error) {
      debugPrint('Database emulator: $error');
    }
  }
}
