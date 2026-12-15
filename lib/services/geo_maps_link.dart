import 'dart:convert';
import 'dart:io';

/// A latitude/longitude pair extracted from a pasted Google Maps link.
class GeoMapPoint {
  const GeoMapPoint(this.latitude, this.longitude, {this.placeName});

  final double latitude;
  final double longitude;
  final String? placeName;

  bool get isValid =>
      latitude.isFinite &&
      longitude.isFinite &&
      latitude >= -90 &&
      latitude <= 90 &&
      longitude >= -180 &&
      longitude <= 180;
}

/// Parses coordinates out of the common Google Maps URL shapes.
///
/// Supported inputs include:
/// - `https://www.google.com/maps/@37.7749,-122.4194,15z`
/// - `https://www.google.com/maps/place/Somewhere/@37.7749,-122.4194,15z`
/// - `https://maps.google.com/?q=37.7749,-122.4194`
/// - `https://www.google.com/maps/search/?api=1&query=37.7749,-122.4194`
/// - `https://www.google.com/maps/...!3d37.7749!4d-122.4194...`
/// - `37.7749, -122.4194`
///
/// It only inspects the text; it never performs a network request. Use
/// [resolveGoogleMapsLink] when a shortened link needs to be followed.
GeoMapPoint? parseGoogleMapsCoordinates(String input) {
  final decoded = _decode(input);
  if (decoded.trim().isEmpty) return null;

  // Short maps links carry no coordinates, so do not misread their tokens.
  final patterns = <RegExp>[
    // Place data payload: !3d<lat>!4d<lng>.
    RegExp(r'!3d(-?\d{1,3}(?:\.\d+)?)!4d(-?\d{1,3}(?:\.\d+)?)'),
    // /maps/@lat,lng,zoom or /maps/place/Name/@lat,lng.
    RegExp(r'@(-?\d{1,3}(?:\.\d+)?),\s*(-?\d{1,3}(?:\.\d+)?)'),
    // ?q=loc:lat,lng
    RegExp(
      r'loc:\s*(-?\d{1,3}(?:\.\d+)?)\s*[,;]\s*(-?\d{1,3}(?:\.\d+)?)',
      caseSensitive: false,
    ),
    // ?q=lat,lng / query=lat,lng / ll=lat,lng / center=...
    RegExp(
      r'[?&](?:q|query|ll|center|daddr|destination|sll|saddr)='
      r'(-?\d{1,3}(?:\.\d+)?)\s*[,;]\s*(-?\d{1,3}(?:\.\d+)?)',
      caseSensitive: false,
    ),
    // dir/lat,lng/... style links.
    RegExp(
      r'/(?:dir|route)/(?:[^/]*/)?(-?\d{1,3}(?:\.\d+)?),'
      r'(-?\d{1,3}(?:\.\d+)?)',
      caseSensitive: false,
    ),
  ];

  for (final pattern in patterns) {
    final match = pattern.firstMatch(decoded);
    final point = _pointFromMatch(match, decoded);
    if (point != null) return point;
  }

  // Bare coordinates pasted without a URL.
  final bare = RegExp(
    r'^\s*(-?\d{1,3}(?:\.\d+)?)\s*[,; ]\s*(-?\d{1,3}(?:\.\d+)?)\s*$',
  ).firstMatch(decoded);
  return _pointFromMatch(bare, decoded);
}

/// Resolves a Google Maps link that may be shortened (`maps.app.goo.gl`).
///
/// Full links are parsed locally without any request. Short links are followed
/// only when the host is a Google Maps host, with a short timeout and a small
/// redirect limit. Any network or parse failure returns `null`.
Future<GeoMapPoint?> resolveGoogleMapsLink(String input) async {
  final direct = parseGoogleMapsCoordinates(input);
  if (direct != null && direct.isValid) return direct;

  final trimmed = input.trim();
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return null;
  if (!uri.isScheme('http') && !uri.isScheme('https')) return null;
  if (!_isGoogleMapsHost(uri.host)) return null;

  final client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..idleTimeout = const Duration(seconds: 8);

  try {
    var current = uri;
    for (var redirect = 0; redirect < 6; redirect++) {
      final parsedCurrent = parseGoogleMapsCoordinates(current.toString());
      if (parsedCurrent != null && parsedCurrent.isValid) return parsedCurrent;

      final request = await client.getUrl(current);
      request.followRedirects = false;
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/124.0 Mobile Safari/537.36',
      );
      final response = await request.close();

      final location = response.headers.value(HttpHeaders.locationHeader);
      if (location != null && location.trim().isNotEmpty) {
        await response.drain<void>();
        current = current.resolve(location.trim());
        continue;
      }

      final parsedBody = await _readAndFindCoordinates(response);
      if (parsedBody != null) return parsedBody;
      return null;
    }
    return null;
  } catch (_) {
    // Offline, blocked, invalid certificate or an unexpected page: the user can
    // still enter coordinates manually.
    return null;
  } finally {
    client.close(force: true);
  }
}

Future<GeoMapPoint?> _readAndFindCoordinates(
  HttpClientResponse response,
) async {
  // Short-link landing pages are small; cap the body so a huge response cannot
  // stall the editor.
  final chunks = <int>[];
  await for (final chunk in response) {
    chunks.addAll(chunk);
    if (chunks.length > 256 * 1024) break;
  }
  if (chunks.isEmpty) return null;
  final body = utf8.decode(chunks, allowMalformed: true);

  final direct = parseGoogleMapsCoordinates(body);
  if (direct != null && direct.isValid) return direct;

  // Prefer an embedded canonical Maps URL over loose numbers in the HTML.
  final embedded = RegExp(
    r'https://(?:www\.)?google\.[a-z.]+/maps[^\s<>]+',
    caseSensitive: false,
  ).firstMatch(body);
  if (embedded != null) {
    final point = parseGoogleMapsCoordinates(embedded.group(0)!);
    if (point != null && point.isValid) return point;
  }
  return null;
}

bool _isGoogleMapsHost(String host) {
  final value = host.toLowerCase();
  return value == 'goo.gl' ||
      value == 'maps.app.goo.gl' ||
      value == 'google.com' ||
      value.endsWith('.google.com') ||
      value.endsWith('.googleusercontent.com');
}

GeoMapPoint? _pointFromMatch(RegExpMatch? match, String source) {
  if (match == null) return null;
  final latitude = double.tryParse(match.group(1) ?? '');
  final longitude = double.tryParse(match.group(2) ?? '');
  if (latitude == null || longitude == null) return null;
  final point = GeoMapPoint(latitude, longitude, placeName: _placeName(source));
  return point.isValid ? point : null;
}

String? _placeName(String source) {
  final match = RegExp(r'/maps/place/([^/@]+)').firstMatch(source);
  if (match == null) return null;
  try {
    final name = Uri.decodeComponent(
      match.group(1)!.replaceAll('+', ' '),
    ).trim();
    return name.isEmpty ? null : name;
  } catch (_) {
    return null;
  }
}

String _decode(String input) {
  try {
    return Uri.decodeFull(input.replaceAll('+', ' '));
  } catch (_) {
    return input;
  }
}
