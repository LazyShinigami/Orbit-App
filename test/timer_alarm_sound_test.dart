import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_vault/services/orbit_timer_service.dart';

void main() {
  test('TimerAlarmSound reads a system alarm label', () {
    final sound = TimerAlarmSound.fromMap({
      'uri': 'content://settings/system/alarm_alert',
      'label': 'Bright morning',
      'silent': false,
    });
    expect(sound.label, 'Bright morning');
    expect(sound.silent, isFalse);
  });

  test('TimerAlarmSound represents the silent option', () {
    final sound = TimerAlarmSound.fromMap({
      'uri': 'silent',
      'label': 'Silent',
      'silent': true,
    });
    expect(sound.silent, isTrue);
    expect(sound.label, 'Silent');
  });

  test('TimerAlarmSound falls back to a usable label', () {
    final sound = TimerAlarmSound.fromMap({'uri': '', 'silent': false});
    expect(sound.label, 'System alarm');
  });
}
