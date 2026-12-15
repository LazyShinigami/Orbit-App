import 'package:flutter/material.dart';

/// "Midnight Studio" palette for the Orbit Timer microservice.
class TimerPalette {
  const TimerPalette({
    required this.dark,
    required this.canvas,
    required this.surface,
    required this.raised,
    required this.line,
    required this.ink,
    required this.muted,
    required this.lavender,
    required this.blue,
    required this.amber,
    required this.coral,
    required this.mint,
  });

  final bool dark;
  final Color canvas;
  final Color surface;
  final Color raised;
  final Color line;
  final Color ink;
  final Color muted;
  final Color lavender;
  final Color blue;
  final Color amber;
  final Color coral;
  final Color mint;

  static const darkPalette = TimerPalette(
    dark: true,
    canvas: Color(0xFF0D0E18),
    surface: Color(0xFF191B2A),
    raised: Color(0xFF22243A),
    line: Color(0xFF323550),
    ink: Color(0xFFF4F0FF),
    muted: Color(0xFFA3A0BA),
    lavender: Color(0xFFC7B8FF),
    blue: Color(0xFF7CC8FF),
    amber: Color(0xFFFFC58C),
    coral: Color(0xFFFFB4A8),
    mint: Color(0xFF80E4D6),
  );

  static const lightPalette = TimerPalette(
    dark: false,
    canvas: Color(0xFFF7F2E8),
    surface: Color(0xFFFFFCF6),
    raised: Color(0xFFF2EADC),
    line: Color(0xFFE4D8C5),
    ink: Color(0xFF2A2438),
    muted: Color(0xFF6F687E),
    lavender: Color(0xFF8B7BD8),
    blue: Color(0xFF3E8FB8),
    amber: Color(0xFFC98B3E),
    coral: Color(0xFFD26A5D),
    mint: Color(0xFF3E9E91),
  );

  static TimerPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? darkPalette
      : lightPalette;
}

String formatTimerClock(int seconds) {
  final safe = seconds < 0 ? 0 : seconds;
  final hours = safe ~/ 3600;
  final minutes = (safe % 3600) ~/ 60;
  final secs = safe % 60;
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:'
        '${secs.toString().padLeft(2, '0')}';
  }
  return '${minutes.toString().padLeft(2, '0')}:'
      '${secs.toString().padLeft(2, '0')}';
}

String formatDurationLabel(int seconds) {
  if (seconds >= 3600) {
    final hours = seconds ~/ 3600;
    final minutes = (seconds % 3600) ~/ 60;
    return minutes == 0 ? '$hours h' : '$hours h $minutes m';
  }
  if (seconds >= 60) {
    final minutes = seconds ~/ 60;
    final rest = seconds % 60;
    return rest == 0 ? '$minutes min' : '$minutes min $rest s';
  }
  return '$seconds sec';
}

String timerEmojiSuggestions = '⏱';

const timerEmojiChoices = <String>[
  '⏱',
  '🥚',
  '☕',
  '🍗',
  '🍵',
  '🎯',
  '🏋️',
  '🧘',
  '📚',
  '🍲',
  '🔥',
  '🌿',
  '💧',
  '🌙',
];

const timerAccentChoices = <Color>[
  Color(0xFFC7B8FF),
  Color(0xFF7CC8FF),
  Color(0xFFFFC58C),
  Color(0xFF80E4D6),
  Color(0xFFF2A5D2),
  Color(0xFF9EE3A2),
  Color(0xFFFFB4A8),
];
