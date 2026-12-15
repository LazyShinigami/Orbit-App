import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Opens Android's user-controlled Autofill setting and reads its current state.
class AutofillSettingsService {
  static const _channel = MethodChannel('com.orbitvault.app/autofill');

  Future<bool> get isSupported async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>('isSupported') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> get isEnabled async {
    if (!await isSupported) return false;
    try {
      return await _channel.invokeMethod<bool>('isEnabled') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> requestEnable() async {
    await _channel.invokeMethod<void>('requestEnable');
  }
}
