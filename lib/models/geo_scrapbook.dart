import 'package:cloud_firestore/cloud_firestore.dart';

/// The memory used as a collection cover: the explicit cover when it still
/// exists, otherwise the most recently added memory in the collection.
GeoMemory? geoCoverMemory(GeoCollection collection, List<GeoMemory> memories) {
  for (final memory in memories) {
    if (memory.id == collection.coverMemoryId) return memory;
  }
  for (final id in collection.memoryIds.reversed) {
    for (final memory in memories) {
      if (memory.id == id) return memory;
    }
  }
  return null;
}

DateTime? geoDateFrom(Object? value) {
  if (value == null) return null;
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  if (value is String) return DateTime.tryParse(value);
  return null;
}

Object? geoDateToMap(DateTime? value) =>
    value == null ? null : Timestamp.fromDate(value);

class GeoMemory {
  const GeoMemory({
    required this.id,
    required this.mediaType,
    required this.storagePath,
    required this.downloadUrl,
    required this.fileName,
    required this.mediaHash,
    required this.createdAt,
    required this.updatedAt,
    this.thumbPath,
    this.thumbUrl,
    this.mimeType = '',
    this.capturedAt,
    this.captureDateSource = 'none',
    this.latitude,
    this.longitude,
    this.locationName = '',
    this.caption = '',
    this.story = '',
    this.mood = '',
    this.collectionIds = const [],
    this.sizeBytes = 0,
    this.driveFileId = '',
    this.driveFolderId = '',
    this.driveVersion = '',
    this.driveWebViewLink = '',
    this.driveFileName = '',
    this.driveThumbFileId = '',
    this.localMediaPath = '',
    this.localThumbPath = '',
  });

  final String id;
  final String mediaType; // image or video
  final String storagePath;
  final String downloadUrl;
  final String? thumbPath;
  final String? thumbUrl;
  final String fileName;
  final String mimeType;
  final String mediaHash;
  final int sizeBytes;
  final DateTime? capturedAt;
  final String captureDateSource; // exif, video, file, manual, none
  final double? latitude;
  final double? longitude;
  final String locationName;
  final String caption;
  final String story;
  final String mood;
  final List<String> collectionIds;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Google Drive is the active media store. These fields are empty only for
  /// legacy memories that still point at Firebase Storage.
  final String driveFileId;
  final String driveFolderId;
  final String driveVersion;
  final String driveWebViewLink;
  final String driveFileName;
  final String driveThumbFileId;

  /// Device-local copies used before (or instead of) a Google Drive upload.
  /// They are intentionally not written to Firestore.
  final String localMediaPath;
  final String localThumbPath;

  bool get isVideo => mediaType == 'video';
  bool get hasLocation => latitude != null && longitude != null;
  bool get hasDriveMedia => driveFileId.isNotEmpty;
  bool get hasLocalMedia => localMediaPath.isNotEmpty;
  String get localThumbResolved {
    if (localThumbPath.isNotEmpty) return localThumbPath;
    // A video file cannot be rendered by an image widget. Without a generated
    // thumbnail the UI shows the video placeholder instead.
    if (isVideo) return '';
    return localMediaPath;
  }

  String get thumbDriveFileId {
    if (driveThumbFileId.isNotEmpty) return driveThumbFileId;
    // A video file cannot be rendered by an image widget. Without a generated
    // thumbnail the UI shows the video placeholder instead.
    if (isVideo) return '';
    return driveFileId;
  }

  String get thumbDriveName => driveThumbFileId.isNotEmpty
      ? '$id.jpg'
      : (driveFileName.isNotEmpty ? driveFileName : 'memory.jpg');
  String get previewUrl {
    final thumb = thumbUrl;
    if (thumb != null && thumb.isNotEmpty) return thumb;
    // A video's download URL is not an image, so never hand it to a thumbnail
    // widget. Drive media is resolved separately through its file ID.
    if (hasDriveMedia) return '';
    return isVideo ? '' : downloadUrl;
  }

  GeoMemory copyWith({
    String? caption,
    String? story,
    String? mood,
    String? locationName,
    double? latitude,
    double? longitude,
    bool clearLocation = false,
    DateTime? capturedAt,
    bool clearCapturedAt = false,
    List<String>? collectionIds,
    String? driveFileId,
    String? driveFolderId,
    String? driveVersion,
    String? driveWebViewLink,
    String? driveFileName,
    String? driveThumbFileId,
  }) => GeoMemory(
    id: id,
    mediaType: mediaType,
    storagePath: storagePath,
    downloadUrl: downloadUrl,
    thumbPath: thumbPath,
    thumbUrl: thumbUrl,
    fileName: fileName,
    mimeType: mimeType,
    mediaHash: mediaHash,
    sizeBytes: sizeBytes,
    capturedAt: clearCapturedAt ? null : (capturedAt ?? this.capturedAt),
    captureDateSource: clearCapturedAt
        ? 'none'
        : (capturedAt == null ? captureDateSource : 'manual'),
    latitude: clearLocation ? null : (latitude ?? this.latitude),
    longitude: clearLocation ? null : (longitude ?? this.longitude),
    locationName: clearLocation ? '' : (locationName ?? this.locationName),
    caption: caption ?? this.caption,
    story: story ?? this.story,
    mood: mood ?? this.mood,
    collectionIds: collectionIds ?? this.collectionIds,
    createdAt: createdAt,
    updatedAt: DateTime.now(),
    driveFileId: driveFileId ?? this.driveFileId,
    driveFolderId: driveFolderId ?? this.driveFolderId,
    driveVersion: driveVersion ?? this.driveVersion,
    driveWebViewLink: driveWebViewLink ?? this.driveWebViewLink,
    driveFileName: driveFileName ?? this.driveFileName,
    driveThumbFileId: driveThumbFileId ?? this.driveThumbFileId,
    localMediaPath: localMediaPath,
    localThumbPath: localThumbPath,
  );

  /// Parses a coordinate, dropping values that are not finite or in range.
  static double? _finiteCoordinate(Object? raw, double limit) {
    final value = raw is num ? raw.toDouble() : null;
    if (value == null || !value.isFinite || value.abs() > limit) return null;
    return value;
  }

  factory GeoMemory.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return GeoMemory.fromMap(data, fallbackId: doc.id);
  }

  factory GeoMemory.fromMap(Map<String, dynamic> data, {String? fallbackId}) {
    // Guard against NaN/Infinity from malformed EXIF or remote documents: such
    // values make jsonEncode throw and are rejected by Firestore.
    final lat = _finiteCoordinate(data['latitude'], 90);
    final lng = _finiteCoordinate(data['longitude'], 180);
    return GeoMemory(
      id: (data['memoryId'] as String?) ?? fallbackId ?? '',
      mediaType: (data['mediaType'] as String?) ?? 'image',
      storagePath: (data['storagePath'] as String?) ?? '',
      downloadUrl: (data['downloadUrl'] as String?) ?? '',
      thumbPath: data['thumbPath'] as String?,
      thumbUrl: data['thumbUrl'] as String?,
      fileName: (data['fileName'] as String?) ?? 'Memory',
      mimeType: (data['mimeType'] as String?) ?? '',
      mediaHash: (data['mediaHash'] as String?) ?? '',
      sizeBytes: (data['sizeBytes'] as num?)?.toInt() ?? 0,
      capturedAt: geoDateFrom(data['capturedAt']),
      captureDateSource: (data['captureDateSource'] as String?) ?? 'none',
      latitude: lat,
      longitude: lng,
      locationName: (data['locationName'] as String?) ?? '',
      caption: (data['caption'] as String?) ?? '',
      story: (data['story'] as String?) ?? '',
      mood: (data['mood'] as String?) ?? '',
      collectionIds:
          (data['collectionIds'] as List?)?.whereType<String>().toList(
            growable: false,
          ) ??
          const [],
      createdAt: geoDateFrom(data['createdAt']) ?? DateTime.now(),
      updatedAt: geoDateFrom(data['updatedAt']) ?? DateTime.now(),
      driveFileId: (data['driveFileId'] as String?) ?? '',
      driveFolderId: (data['driveFolderId'] as String?) ?? '',
      driveVersion: (data['driveVersion'] as String?) ?? '',
      driveWebViewLink: (data['driveWebViewLink'] as String?) ?? '',
      driveFileName: (data['driveFileName'] as String?) ?? '',
      driveThumbFileId: (data['driveThumbFileId'] as String?) ?? '',
      localMediaPath: (data['localMediaPath'] as String?) ?? '',
      localThumbPath: (data['localThumbPath'] as String?) ?? '',
    );
  }
}

class GeoCollection {
  const GeoCollection({
    required this.id,
    required this.name,
    required this.createdAt,
    required this.updatedAt,
    this.description = '',
    this.coverMemoryId,
    this.startDate,
    this.endDate,
    this.memoryIds = const [],
  });

  final String id;
  final String name;
  final String description;
  final String? coverMemoryId;
  final DateTime? startDate;
  final DateTime? endDate;
  final List<String> memoryIds;
  final DateTime createdAt;
  final DateTime updatedAt;

  int get memoryCount => memoryIds.length;

  factory GeoCollection.fromDoc(DocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data() ?? const <String, dynamic>{};
    return GeoCollection.fromMap(data, fallbackId: doc.id);
  }

  factory GeoCollection.fromMap(
    Map<String, dynamic> data, {
    String? fallbackId,
  }) {
    return GeoCollection(
      id: (data['collectionId'] as String?) ?? fallbackId ?? '',
      name: (data['name'] as String?) ?? 'Collection',
      description: (data['description'] as String?) ?? '',
      coverMemoryId: data['coverMemoryId'] as String?,
      startDate: geoDateFrom(data['startDate']),
      endDate: geoDateFrom(data['endDate']),
      memoryIds:
          (data['memoryIds'] as List?)?.whereType<String>().toList(
            growable: false,
          ) ??
          const [],
      createdAt: geoDateFrom(data['createdAt']) ?? DateTime.now(),
      updatedAt: geoDateFrom(data['updatedAt']) ?? DateTime.now(),
    );
  }
}
