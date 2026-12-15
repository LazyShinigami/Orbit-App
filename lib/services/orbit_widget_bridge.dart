import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Unified bridge for the 22 Orbit Android widgets.
///
/// Flutter pushes one compact snapshot per service and consumes the native
/// mutation queue. The native side owns only a cache; every real record still
/// lives in the existing local repositories and is synced to Firestore through
/// those repositories.
class OrbitWidgetBridge {
  static const _methods = MethodChannel('com.orbitvault.app/orbit-widgets');
  static const _events = EventChannel(
    'com.orbitvault.app/orbit-widgets/events',
  );

  static bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<void> prepareForUser(String uid) async {
    if (!supported || uid.isEmpty) return;
    try {
      await _methods.invokeMethod<bool>('prepareForUser', {'uid': uid});
    } on PlatformException {
      // Widget data stays as-is if the host cannot answer.
    } on MissingPluginException {
      // Android only.
    }
  }

  static Future<void> updateSnapshot(
    String service,
    Map<String, Object?> snapshot,
  ) async {
    if (!supported) return;
    try {
      await _methods.invokeMethod<void>('updateSnapshot', {
        'service': service,
        'json': jsonEncode(snapshot),
      });
    } on PlatformException {
      // A widget refresh must never break the feature that produced the data.
    } on MissingPluginException {
      // Android only.
    }
  }

  static Future<List<Map<String, dynamic>>> takeMutations() async {
    if (!supported) return const [];
    try {
      final raw = await _methods.invokeMethod<String>('getPendingMutations');
      if (raw == null || raw.trim().isEmpty) return const [];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((value) => Map<String, dynamic>.from(value))
          .toList(growable: false);
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    } on FormatException {
      return const [];
    }
  }

  static Future<void> clear() async {
    if (!supported) return;
    try {
      await _methods.invokeMethod<void>('clear');
    } on PlatformException {
      // Nothing to clear if the host is unavailable.
    } on MissingPluginException {
      // Android only.
    }
  }

  /// Returns mutations that could not be applied so a later sync retries them.
  static Future<void> restoreMutations(
    List<Map<String, dynamic>> mutations,
  ) async {
    if (!supported || mutations.isEmpty) return;
    try {
      await _methods.invokeMethod<void>('restoreMutations', {
        'json': jsonEncode(mutations),
      });
    } on PlatformException {
      // They stay lost only if the host disappears; the widget will still offer
      // the same action again on its next tap.
    } on MissingPluginException {
      // Android only.
    }
  }

  static Future<void> refresh() async {
    if (!supported) return;
    try {
      await _methods.invokeMethod<void>('refresh');
    } on PlatformException {
      // No widget placed yet.
    } on MissingPluginException {
      // Android only.
    }
  }

  static Stream<OrbitWidgetEvent>? _changes;

  /// Single cached stream so the app shell and any focused screen can listen
  /// without replacing the platform event channel.
  static Stream<OrbitWidgetEvent> get events {
    if (!supported) return const Stream.empty();
    return _changes ??= _events.receiveBroadcastStream().map((event) {
      if (event is Map) {
        return OrbitWidgetEvent(
          action: '${event['action'] ?? ''}',
          service: event['service']?.toString(),
          argument: event['argument']?.toString(),
        );
      }
      return OrbitWidgetEvent(action: '$event');
    });
  }
}

@immutable
class OrbitWidgetEvent {
  const OrbitWidgetEvent({required this.action, this.service, this.argument});

  final String action;
  final String? service;
  final String? argument;

  bool get isChanged => action == 'changed';
}
