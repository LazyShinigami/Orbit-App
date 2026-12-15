import 'package:flutter/material.dart';

/// "Midnight Ledger" palette. Follows the app's brightness setting; values are
/// tuned for financial figures and restrained, non-generic surfaces.
class WalletPalette {
  const WalletPalette({
    required this.dark,
    required this.canvas,
    required this.surface,
    required this.raised,
    required this.line,
    required this.ink,
    required this.muted,
    required this.indigo,
    required this.violet,
    required this.sage,
    required this.amber,
    required this.coral,
    required this.blue,
  });

  final bool dark;
  final Color canvas;
  final Color surface;
  final Color raised;
  final Color line;
  final Color ink;
  final Color muted;
  final Color indigo;
  final Color violet;
  final Color sage;
  final Color amber;
  final Color coral;
  final Color blue;

  static const darkPalette = WalletPalette(
    dark: true,
    canvas: Color(0xFF0B0D14),
    surface: Color(0xFF141826),
    raised: Color(0xFF1C2233),
    line: Color(0xFF2C3348),
    ink: Color(0xFFF1F0F7),
    muted: Color(0xFF9BA1B8),
    indigo: Color(0xFF8F8DFF),
    violet: Color(0xFFB9A7FF),
    sage: Color(0xFF8ED9A8),
    amber: Color(0xFFF0BE86),
    coral: Color(0xFFF3A79B),
    blue: Color(0xFF8FC4E8),
  );

  static const lightPalette = WalletPalette(
    dark: false,
    canvas: Color(0xFFF6F1E7),
    surface: Color(0xFFFFFCF6),
    raised: Color(0xFFEFE7DA),
    line: Color(0xFFE0D5C2),
    ink: Color(0xFF262132),
    muted: Color(0xFF6F6779),
    indigo: Color(0xFF6155B8),
    violet: Color(0xFF7B6FC4),
    sage: Color(0xFF4F9A6B),
    amber: Color(0xFFC08A45),
    coral: Color(0xFFC96B60),
    blue: Color(0xFF5B87A8),
  );

  static WalletPalette of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
      ? darkPalette
      : lightPalette;

  Color forCategory(int argb) => Color(argb);

  Color statusColor(String status) => switch (status) {
    'over' => coral,
    'warning' => amber,
    'healthy' => sage,
    _ => muted,
  };
}

String walletMonthLabel(DateTime date, {bool short = false}) {
  const long = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  const abbreviated = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final names = short ? abbreviated : long;
  return '${names[date.month - 1]} ${date.year}';
}

String walletTimestamp(int millis, {bool withTime = false}) {
  if (millis <= 0) return '—';
  final date = DateTime.fromMillisecondsSinceEpoch(millis);
  final now = DateTime.now();
  final base = DateTime(date.year, date.month, date.day);
  final today = DateTime(now.year, now.month, now.day);
  final delta = today.difference(base).inDays;
  final label = delta == 0
      ? 'Today'
      : delta == 1
      ? 'Yesterday'
      : '${date.day} ${walletMonthLabel(date, short: true).split(' ').first}';
  if (!withTime) return label;
  return '$label · ${date.hour.toString().padLeft(2, '0')}:'
      '${date.minute.toString().padLeft(2, '0')}';
}

IconData walletCategoryIcon(String key) => switch (key) {
  'grocery' => Icons.local_grocery_store_rounded,
  'restaurant' => Icons.restaurant_rounded,
  'transport' => Icons.directions_car_rounded,
  'housing' => Icons.home_rounded,
  'utilities' => Icons.bolt_rounded,
  'shopping' => Icons.shopping_bag_rounded,
  'entertainment' => Icons.theaters_rounded,
  'health' => Icons.favorite_rounded,
  'education' => Icons.school_rounded,
  'travel' => Icons.flight_takeoff_rounded,
  'salary' => Icons.payments_rounded,
  'freelance' => Icons.work_history_rounded,
  'business' => Icons.business_center_rounded,
  'refund' => Icons.replay_rounded,
  'gift' => Icons.card_giftcard_rounded,
  'cash' => Icons.payments_outlined,
  _ => Icons.category_rounded,
};

const walletIconChoices = <String>[
  'category',
  'grocery',
  'restaurant',
  'transport',
  'housing',
  'utilities',
  'shopping',
  'entertainment',
  'health',
  'education',
  'travel',
  'cash',
  'gift',
];

const walletColorChoices = <Color>[
  Color(0xFF8ED9A8),
  Color(0xFF8F8DFF),
  Color(0xFFB9A7FF),
  Color(0xFF8FC4E8),
  Color(0xFFF0BE86),
  Color(0xFFF3A79B),
  Color(0xFFF2A5D2),
  Color(0xFF9EE3D0),
];
