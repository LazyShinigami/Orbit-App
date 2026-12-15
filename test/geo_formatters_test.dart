import 'package:flutter_test/flutter_test.dart';
import 'package:orbit_vault/core/utils/geo_formatters.dart';
import 'package:orbit_vault/models/geo_scrapbook.dart';

void main() {
  group('geoDateLabel', () {
    test('formats a date without time', () {
      expect(geoDateLabel(DateTime(2024, 3, 5)), '05 Mar 2024');
    });

    test('formats a date with a 12-hour clock', () {
      expect(
        geoDateLabel(DateTime(2024, 3, 5, 14, 7), withTime: true),
        '05 Mar 2024 · 2:07 PM',
      );
    });

    test('handles missing dates', () {
      expect(geoDateLabel(null), 'Date unknown');
    });
  });

  test('geoRangeLabel covers open and closed ranges', () {
    expect(geoRangeLabel(null, null), 'No date range');
    expect(geoRangeLabel(DateTime(2024, 3, 5), null), '05 Mar 2024');
    expect(
      geoRangeLabel(DateTime(2024, 3, 5), DateTime(2024, 3, 8)),
      '05 Mar 2024 – 08 Mar 2024',
    );
  });

  test('geoFriendlyError maps Firebase permission failures', () {
    expect(
      geoFriendlyError(Exception('permission-denied')),
      contains('Firebase denied this request'),
    );
    expect(
      geoFriendlyError(Exception('photo_access_denied')),
      contains('Photo and video access is blocked'),
    );
  });

  test('geoCoverMemory prefers the explicit cover', () {
    final createdAt = DateTime(2024, 1, 1);
    GeoMemory memory(String id) => GeoMemory(
      id: id,
      mediaType: 'image',
      storagePath: '',
      downloadUrl: '',
      fileName: '$id.jpg',
      mediaHash: '',
      createdAt: createdAt,
      updatedAt: createdAt,
    );
    final collection = GeoCollection(
      id: 'c1',
      name: 'Trip',
      coverMemoryId: 'first',
      memoryIds: const ['first', 'second'],
      createdAt: createdAt,
      updatedAt: createdAt,
    );
    expect(geoCoverMemory(collection, [memory('second')])?.id, 'second');
    expect(
      geoCoverMemory(collection, [memory('second'), memory('first')])?.id,
      'first',
    );
  });

  group('GeoMemory local media', () {
    final createdAt = DateTime(2024, 1, 1);

    test('prefers a generated thumbnail, then the local image', () {
      final withThumb = GeoMemory(
        id: 'm1',
        mediaType: 'image',
        storagePath: '',
        downloadUrl: '',
        fileName: 'm1.jpg',
        mediaHash: '',
        createdAt: createdAt,
        updatedAt: createdAt,
        localMediaPath: '/media/m1.jpg',
        localThumbPath: '/media/thumbs/m1.jpg',
      );
      final mediaOnly = GeoMemory(
        id: 'm2',
        mediaType: 'image',
        storagePath: '',
        downloadUrl: '',
        fileName: 'm2.jpg',
        mediaHash: '',
        createdAt: createdAt,
        updatedAt: createdAt,
        localMediaPath: '/media/m2.jpg',
      );
      expect(withThumb.localThumbResolved, '/media/thumbs/m1.jpg');
      expect(mediaOnly.localThumbResolved, '/media/m2.jpg');
    });

    test('never uses a local video file as a thumbnail', () {
      final video = GeoMemory(
        id: 'v1',
        mediaType: 'video',
        storagePath: '',
        downloadUrl: '',
        fileName: 'v1.mp4',
        mediaHash: '',
        createdAt: createdAt,
        updatedAt: createdAt,
        localMediaPath: '/media/v1.mp4',
      );
      expect(video.localThumbResolved, '');
    });

    test('round-trips local paths without dropping Drive fields', () {
      final memory = GeoMemory.fromMap({
        'memoryId': 'm3',
        'mediaType': 'image',
        'fileName': 'm3.jpg',
        'localMediaPath': '/media/m3.jpg',
        'localThumbPath': '/media/thumbs/m3.jpg',
        'driveFileId': 'drive-1',
        'driveFileName': 'm3.jpg',
      });
      expect(memory.localMediaPath, '/media/m3.jpg');
      expect(memory.localThumbPath, '/media/thumbs/m3.jpg');

      final migrated = memory.copyWith(driveFileId: 'drive-2');
      expect(migrated.driveFileId, 'drive-2');
      expect(migrated.driveFileName, 'm3.jpg');
      expect(migrated.localMediaPath, '/media/m3.jpg');
    });

    test('drops NaN, infinite and out-of-range coordinates', () {
      final broken = GeoMemory.fromMap({
        'memoryId': 'm4',
        'latitude': double.nan,
        'longitude': double.infinity,
      });
      expect(broken.latitude, isNull);
      expect(broken.longitude, isNull);

      final outOfRange = GeoMemory.fromMap({
        'memoryId': 'm5',
        'latitude': 120.0,
        'longitude': 250.0,
      });
      expect(outOfRange.latitude, isNull);
      expect(outOfRange.longitude, isNull);

      final valid = GeoMemory.fromMap({
        'memoryId': 'm6',
        'latitude': 48.8584,
        'longitude': 2.2945,
      });
      expect(valid.latitude, 48.8584);
      expect(valid.longitude, 2.2945);
    });
  });
}
