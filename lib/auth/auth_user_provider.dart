import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// The authenticated Firebase user made available to the signed-in app tree.
class AuthUserProvider extends ChangeNotifier {
  AuthUserProvider(this.user);

  final User user;
  String get email => user.email ?? '';
  String get displayName => user.displayName?.trim().isNotEmpty == true
      ? user.displayName!.trim()
      : (email.isEmpty ? 'there' : email.split('@').first);
}
