import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_vault/services/geo_maps_link.dart';

void main() {
  group('parseGoogleMapsCoordinates', () {
    test('reads coordinates from the /maps/@ path', () {
      final point = parseGoogleMapsCoordinates(
        'https://www.google.com/maps/@37.7749,-122.4194,15z',
      );
      expect(point, isNotNull);
      expect(point!.latitude, closeTo(37.7749, 0.000001));
      expect(point.longitude, closeTo(-122.4194, 0.000001));
    });

    test('reads coordinates and place name from a place URL', () {
      final point = parseGoogleMapsCoordinates(
        'https://www.google.com/maps/place/Tokyo+Tower/'
        '@35.6586,139.7454,17z/data=!4m2!3m1',
      );
      expect(point, isNotNull);
      expect(point!.latitude, closeTo(35.6586, 0.000001));
      expect(point.longitude, closeTo(139.7454, 0.000001));
      expect(point.placeName, 'Tokyo Tower');
    });

    test('reads the !3d/!4d payload used by shared place links', () {
      final point = parseGoogleMapsCoordinates(
        'https://www.google.com/maps/place/Eiffel+Tower/'
        'data=!4m2!3m1!1s0x0:0x0!3d48.8584!4d2.2945',
      );
      expect(point, isNotNull);
      expect(point!.latitude, closeTo(48.8584, 0.000001));
      expect(point.longitude, closeTo(2.2945, 0.000001));
    });

    test('reads a q= search link', () {
      final point = parseGoogleMapsCoordinates(
        'https://maps.google.com/?q=51.5074,-0.1278',
      );
      expect(point, isNotNull);
      expect(point!.latitude, closeTo(51.5074, 0.000001));
      expect(point.longitude, closeTo(-0.1278, 0.000001));
    });

    test('reads a percent-encoded query link', () {
      final point = parseGoogleMapsCoordinates(
        'https://www.google.com/maps/search/?api=1&query=40.7128%2C-74.0060',
      );
      expect(point, isNotNull);
      expect(point!.latitude, closeTo(40.7128, 0.000001));
      expect(point.longitude, closeTo(-74.0060, 0.000001));
    });

    test('reads a loc: query', () {
      final point = parseGoogleMapsCoordinates(
        'https://www.google.com/maps?q=loc:-33.8688,151.2093',
      );
      expect(point, isNotNull);
      expect(point!.latitude, closeTo(-33.8688, 0.000001));
      expect(point.longitude, closeTo(151.2093, 0.000001));
    });

    test('accepts bare coordinates pasted from another app', () {
      final point = parseGoogleMapsCoordinates(' -33.8688, 151.2093 ');
      expect(point, isNotNull);
      expect(point!.latitude, closeTo(-33.8688, 0.000001));
      expect(point.longitude, closeTo(151.2093, 0.000001));
    });

    test('rejects out-of-range coordinates', () {
      expect(parseGoogleMapsCoordinates('91,0'), isNull);
      expect(parseGoogleMapsCoordinates('0,181'), isNull);
      expect(parseGoogleMapsCoordinates('-91,-181'), isNull);
    });

    test('rejects untrusted text', () {
      expect(parseGoogleMapsCoordinates(''), isNull);
      expect(parseGoogleMapsCoordinates('https://example.com/maps'), isNull);
      expect(parseGoogleMapsCoordinates('not a location'), isNull);
    });

    test('does not invent coordinates for a shortened link', () {
      expect(
        parseGoogleMapsCoordinates('https://maps.app.goo.gl/AbCdEf123'),
        isNull,
      );
      expect(
        parseGoogleMapsCoordinates('https://goo.gl/maps/AbCdEf123'),
        isNull,
      );
    });

    test('a valid point requires finite in-range values', () {
      expect(const GeoMapPoint(12.5, -45.25).isValid, isTrue);
      expect(const GeoMapPoint(90, 180).isValid, isTrue);
      expect(const GeoMapPoint(-90, -180).isValid, isTrue);
      expect(const GeoMapPoint(90.1, 0).isValid, isFalse);
      expect(const GeoMapPoint(double.nan, 0).isValid, isFalse);
      expect(const GeoMapPoint(0, double.infinity).isValid, isFalse);
    });
  });
}
