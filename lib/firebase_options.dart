// Generated from the Firebase Console app registrations for project vaultapp-ba716.
// The values in this file are Firebase client identifiers, not server credentials.
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => android,
      TargetPlatform.iOS => ios,
      _ => throw UnsupportedError(
        'Orbit Vault supports Android, iOS, and web.',
      ),
    };
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyAa2IgibE0LPgwQZ1Zs4kSEp9d3AO42RdM',
    appId: '1:985362265666:web:29dec42a992534be885fdb',
    messagingSenderId: '985362265666',
    projectId: 'vaultapp-ba716',
    authDomain: 'vaultapp-ba716.firebaseapp.com',
    storageBucket: 'vaultapp-ba716.firebasestorage.app',
    measurementId: 'G-1CKS9JVVLJ',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyAa2IgibE0LPgwQZ1Zs4kSEp9d3AO42RdM',
    appId: '1:985362265666:android:d2aa866e4c233c4b885fdb',
    messagingSenderId: '985362265666',
    projectId: 'vaultapp-ba716',
    storageBucket: 'vaultapp-ba716.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyAa2IgibE0LPgwQZ1Zs4kSEp9d3AO42RdM',
    appId: '1:985362265666:ios:dc5857e8c020ab73885fdb',
    messagingSenderId: '985362265666',
    projectId: 'vaultapp-ba716',
    storageBucket: 'vaultapp-ba716.firebasestorage.app',
    iosBundleId: 'com.orbitvault.app',
  );
}
