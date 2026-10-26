import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter_dotenv/flutter_dotenv.dart';

class EnvException implements Exception {
  final String message;

  const EnvException(this.message);

  @override
  String toString() => 'EnvException: $message';
}

class Env {
  Env._();

  static const _sharedKeys = <String>[
    'FIREBASE_PROJECT_ID',
    'FIREBASE_MESSAGING_SENDER_ID',
    'FIREBASE_STORAGE_BUCKET',
    'FIREBASE_DATABASE_URL',
  ];

  static const _platformKeys = <String, List<String>>{
    'android': ['FIREBASE_ANDROID_API_KEY', 'FIREBASE_ANDROID_APP_ID'],
    'web': ['FIREBASE_WEB_API_KEY', 'FIREBASE_WEB_APP_ID', 'FIREBASE_AUTH_DOMAIN'],
    'windows': [
      'FIREBASE_WINDOWS_API_KEY',
      'FIREBASE_WINDOWS_APP_ID',
      'FIREBASE_AUTH_DOMAIN',
    ],
  };

  static bool _loaded = false;

  static Future<void> load() async {
    if (_loaded) return;

    try {
      await dotenv.load(fileName: '.env');
    } catch (error) {
      throw const EnvException(
        'Could not read .env. Copy .env.example to .env and fill it in, then '
        'restart the app (a full restart is required — hot reload does not '
        're-bundle assets).',
      );
    }

    _validate();
    _loaded = true;
  }

  static void _validate() {
    final required = <String>[
      ..._sharedKeys,
      ...?_platformKeys[_platformName],
      'GOOGLE_SERVER_CLIENT_ID',
    ];

    final missing = required
        .where((key) => (dotenv.env[key] ?? '').trim().isEmpty)
        .toList();

    if (missing.isNotEmpty) {
      throw EnvException(
        '.env is missing ${missing.length} required '
        '${missing.length == 1 ? 'value' : 'values'} for $_platformName: '
        '${missing.join(', ')}. See .env.example for where each one comes from.',
      );
    }
  }

  static String _read(String key) {
    final value = (dotenv.env[key] ?? '').trim();
    if (value.isEmpty) {
      throw EnvException('.env is missing a value for $key.');
    }
    return value;
  }

  static String get _platformName {
    if (kIsWeb) return 'web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'android';
      case TargetPlatform.windows:
        return 'windows';
      default:
        return defaultTargetPlatform.name;
    }
  }

  static String? get webPushVapidKey =>
      dotenv.env['FIREBASE_WEB_PUSH_VAPID_KEY']?.trim();

  static String get googleServerClientId => _read('GOOGLE_SERVER_CLIENT_ID');

  static FirebaseOptions get firebaseOptions {
    if (kIsWeb) return _web;

    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return _android;
      case TargetPlatform.windows:
        return _windows;
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
      case TargetPlatform.linux:
        throw UnsupportedError(
          'TuBerya has no Firebase configuration for '
          '${defaultTargetPlatform.name}. Run `flutterfire configure` to add '
          'that platform, then copy the new values into .env.',
        );
      default:
        throw UnsupportedError(
          'Unsupported platform: ${defaultTargetPlatform.name}.',
        );
    }
  }

  static FirebaseOptions get _android => FirebaseOptions(
        apiKey: _read('FIREBASE_ANDROID_API_KEY'),
        appId: _read('FIREBASE_ANDROID_APP_ID'),
        messagingSenderId: _read('FIREBASE_MESSAGING_SENDER_ID'),
        projectId: _read('FIREBASE_PROJECT_ID'),
        databaseURL: _read('FIREBASE_DATABASE_URL'),
        storageBucket: _read('FIREBASE_STORAGE_BUCKET'),
      );

  static FirebaseOptions get _web => FirebaseOptions(
        apiKey: _read('FIREBASE_WEB_API_KEY'),
        appId: _read('FIREBASE_WEB_APP_ID'),
        messagingSenderId: _read('FIREBASE_MESSAGING_SENDER_ID'),
        projectId: _read('FIREBASE_PROJECT_ID'),
        authDomain: _read('FIREBASE_AUTH_DOMAIN'),
        databaseURL: _read('FIREBASE_DATABASE_URL'),
        storageBucket: _read('FIREBASE_STORAGE_BUCKET'),
      );

  static FirebaseOptions get _windows => FirebaseOptions(
        apiKey: _read('FIREBASE_WINDOWS_API_KEY'),
        appId: _read('FIREBASE_WINDOWS_APP_ID'),
        messagingSenderId: _read('FIREBASE_MESSAGING_SENDER_ID'),
        projectId: _read('FIREBASE_PROJECT_ID'),
        authDomain: _read('FIREBASE_AUTH_DOMAIN'),
        databaseURL: _read('FIREBASE_DATABASE_URL'),
        storageBucket: _read('FIREBASE_STORAGE_BUCKET'),
      );
}
