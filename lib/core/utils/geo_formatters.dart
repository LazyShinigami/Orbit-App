/// Formatting, mood and error helpers shared by the Geo-Scrapbook screens.
///
/// These are pure functions so they can be unit tested and reused outside a
/// widget build method.
library;

const geoMoods = <String>[
  'Joyful',
  'Calm',
  'Nostalgic',
  'Adventurous',
  'Reflective',
  'Bittersweet',
];

String geoDateLabel(DateTime? date, {bool withTime = false}) {
  if (date == null) return 'Date unknown';
  const months = [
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
  final local = date.toLocal();
  final day =
      '${local.day.toString().padLeft(2, '0')} '
      '${months[local.month - 1]} ${local.year}';
  if (!withTime) return day;
  final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
  final minute = local.minute.toString().padLeft(2, '0');
  final suffix = local.hour >= 12 ? 'PM' : 'AM';
  return '$day · $hour:$minute $suffix';
}

String geoRangeLabel(DateTime? start, DateTime? end) {
  if (start == null && end == null) return 'No date range';
  if (start != null && end != null) {
    return '${geoDateLabel(start)} – ${geoDateLabel(end)}';
  }
  return geoDateLabel(start ?? end);
}

bool geoIsMediaPermissionError(Object error) {
  final text = error.toString().toLowerCase();
  return text.contains('photo_access_denied') ||
      text.contains('photos_access_denied') ||
      text.contains('camera_access_denied') ||
      text.contains('camera_access_restricted') ||
      text.contains('photo_access_restricted') ||
      text.contains('media_access_denied') ||
      text.contains('access_denied');
}

String geoFriendlyError(Object error) {
  final text = error.toString().replaceFirst('Exception: ', '');
  // Firebase failures are reported as `permission-denied`; check them before
  // the generic media-permission wording so a rules problem is not mistaken
  // for a phone permission problem.
  if (text.contains('permission-denied') ||
      text.contains('PERMISSION_DENIED') ||
      text.contains('Missing or insufficient permissions') ||
      text.contains('insufficientPermissions') ||
      text.contains('storage/unauthorized') ||
      text.contains('unauthorized')) {
    return 'Firebase denied this request. Publish the Firestore rules for '
        'this project, then try again.';
  }
  if (geoIsMediaPermissionError(error)) {
    return 'Photo and video access is blocked. Allow media access in your '
        'phone settings, then try importing again.';
  }
  if (text.contains('network') || text.contains('unavailable')) {
    return 'The network is unavailable. Check your connection and try again.';
  }
  return text.length > 260 ? '${text.substring(0, 257)}…' : text;
}
