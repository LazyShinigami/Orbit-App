import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Small, explicit set of user preferences that affect the whole app shell.
/// It intentionally avoids inventing a second state framework.
class AppPreferences extends ChangeNotifier {
  AppPreferences._();

  static final AppPreferences instance = AppPreferences._();

  static const _textScaleKey = 'appearance.text_scale';
  static const _resumeWidgetSyncKey = 'performance.resume_widget_sync';

  double _textScale = 1.0;
  bool _resumeWidgetSync = true;

  double get textScale => _textScale;
  bool get resumeWidgetSync => _resumeWidgetSync;

  Future<void> load() async {
    try {
      final prefs = SharedPreferencesAsync();
      final scale = await prefs.getDouble(_textScaleKey);
      final resumeSync = await prefs.getBool(_resumeWidgetSyncKey);
      if (scale != null) _textScale = scale.clamp(0.85, 1.3);
      if (resumeSync != null) _resumeWidgetSync = resumeSync;
    } catch (_) {
      // Preferences are optional; defaults keep the app usable.
    }
    notifyListeners();
  }

  Future<void> setTextScale(double value) async {
    final next = value.clamp(0.85, 1.3);
    if (next == _textScale) return;
    _textScale = next;
    notifyListeners();
    try {
      await SharedPreferencesAsync().setDouble(_textScaleKey, next);
    } catch (_) {
      // A failed write only affects the next launch.
    }
  }

  Future<void> setResumeWidgetSync(bool value) async {
    if (value == _resumeWidgetSync) return;
    _resumeWidgetSync = value;
    notifyListeners();
    try {
      await SharedPreferencesAsync().setBool(_resumeWidgetSyncKey, value);
    } catch (_) {
      // A failed write only affects the next launch.
    }
  }
}
