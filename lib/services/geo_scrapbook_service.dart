import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:crypto/crypto.dart';
import 'package:exif/exif.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/firestore_collections.dart';
import '../models/geo_scrapbook.dart';
import 'google_drive_service.dart';

class GeoScrapbookException implements Exception {
  const GeoScrapbookException(this.message);

  final String message;

  @override
  String toString() => message;
}

class GeoMigrationResult {
  const GeoMigrationResult({required this.migrated, required this.failed});

  final int migrated;
  final List<String> failed;
}

/// One picked photo or video, read and ready for the review step.
class GeoImportDraft {
  const GeoImportDraft({
    required this.file,
    required this.fileName,
    required this.mimeType,
    required this.mediaType,
    required this.mediaHash,
    required this.sizeBytes,
    required this.extension,
    this.capturedAt,
    this.captureDateSource = 'none',
    this.latitude,
    this.longitude,
    this.locationName = '',
    this.thumbnail,
  });

  final XFile file;
  final String fileName;
  final String mimeType;
  final String mediaType;
  final String mediaHash;
  final int sizeBytes;
  final String extension;
  final DateTime? capturedAt;
  final String captureDateSource;
  final double? latitude;
  final double? longitude;
  final String locationName;
  final Uint8List? thumbnail;

  bool get isVideo => mediaType == 'video';
  bool get hasLocation => latitude != null && longitude != null;
}

class _VideoMetadata {
  const _VideoMetadata({this.capturedAt, this.latitude, this.longitude});

  final DateTime? capturedAt;
  final double? latitude;
  final double? longitude;
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

/// Owns Geo-Scrapbook metadata locally and mirrors it to Firestore and Google
/// Drive on a best-effort basis.
///
/// Local storage is the source of truth so imports, editing, maps, collections
/// and trails keep working when Firestore rules have not been published or the
/// device is offline. Google Drive receives media during import when possible;
/// anything still pending is uploaded by the regular app backup.
class GeoScrapbookService {
  GeoScrapbookService({
    required this.user,
    FirebaseFirestore? firestore,
    SharedPreferencesAsync? localStore,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _localStore = localStore ?? SharedPreferencesAsync();

  final User user;
  final FirebaseFirestore _firestore;
  final SharedPreferencesAsync _localStore;
  final Map<String, String> _geocodeCache = {};
  static const _thumbnailChannel = MethodChannel(
    'com.orbitvault.app/media-thumbnail',
  );

  final Map<String, GeoMemory> _memoriesById = {};
  final Map<String, GeoCollection> _collectionsById = {};
  final StreamController<List<GeoMemory>> _memoryChanges =
      StreamController<List<GeoMemory>>.broadcast(sync: true);
  final StreamController<List<GeoCollection>> _collectionChanges =
      StreamController<List<GeoCollection>>.broadcast(sync: true);
  Future<void>? _initializing;
  Future<void>? _refreshing;

  GoogleDriveService get _drive => GoogleDriveService(uid: user.uid);

  CollectionReference<Map<String, dynamic>> get _memories =>
      _firestore.collection(FirestoreCollections.geoMemories);
  CollectionReference<Map<String, dynamic>> get _collections =>
      _firestore.collection(FirestoreCollections.geoCollections);

  String get _uid => user.uid;
  String get _memoriesKey => 'orbit_geo_memories_v1_$_uid';
  String get _collectionsKey => 'orbit_geo_collections_v1_$_uid';

  DocumentReference<Map<String, dynamic>> _memoryDoc(String id) =>
      _memories.doc('${_uid}_$id');
  DocumentReference<Map<String, dynamic>> _collectionDoc(String id) =>
      _collections.doc('${_uid}_$id');

  /// Loads the local snapshot once, then refreshes from Firestore in the
  /// background when the rules allow it.
  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    await _loadLocal();
    _emitMemories();
    _emitCollections();
    _refreshing = _refreshFromCloud();
    unawaited(_refreshing);
  }

  /// Waits briefly for the one-time cloud refresh so backup and migration see
  /// records that only existed in Firestore before local mode was introduced.
  Future<void> _awaitCloudRefresh() async {
    final refresh = _refreshing;
    if (refresh == null) return;
    try {
      await refresh.timeout(const Duration(seconds: 8));
    } catch (_) {
      // Offline or denied rules: the local snapshot is still complete.
    }
  }

  Stream<List<GeoMemory>> watchMemories() async* {
    await initialize();
    yield _sortedMemories();
    yield* _memoryChanges.stream;
  }

  Stream<List<GeoCollection>> watchCollections() async* {
    await initialize();
    yield _sortedCollections();
    yield* _collectionChanges.stream;
  }

  Future<List<GeoMemory>> fetchMemories() async {
    await initialize();
    return _sortedMemories();
  }

  Future<List<GeoCollection>> fetchCollections() async {
    await initialize();
    return _sortedCollections();
  }

  List<GeoMemory> _sortedMemories() {
    final memories = _memoriesById.values.toList();
    memories.sort(_compareMemories);
    return memories;
  }

  List<GeoCollection> _sortedCollections() {
    final collections = _collectionsById.values.toList();
    collections.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return collections;
  }

  int _compareMemories(GeoMemory a, GeoMemory b) {
    final ad = a.capturedAt;
    final bd = b.capturedAt;
    if (ad != null && bd != null) return bd.compareTo(ad);
    if (ad != null) return -1;
    if (bd != null) return 1;
    return b.createdAt.compareTo(a.createdAt);
  }

  Future<void> _loadLocal() async {
    _memoriesById.clear();
    _collectionsById.clear();
    try {
      final rawMemories = await _localStore.getString(_memoriesKey);
      if (rawMemories != null && rawMemories.isNotEmpty) {
        final decoded = jsonDecode(rawMemories);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              final map = Map<String, dynamic>.from(item);
              final memory = GeoMemory.fromMap(
                map,
                fallbackId: map['memoryId'] as String?,
              );
              if (memory.id.isNotEmpty) _memoriesById[memory.id] = memory;
            }
          }
        }
      }
    } catch (_) {
      // A damaged local index is ignored; Firestore refresh can rebuild it.
    }
    try {
      final rawCollections = await _localStore.getString(_collectionsKey);
      if (rawCollections != null && rawCollections.isNotEmpty) {
        final decoded = jsonDecode(rawCollections);
        if (decoded is List) {
          for (final item in decoded) {
            if (item is Map) {
              final map = Map<String, dynamic>.from(item);
              final collection = GeoCollection.fromMap(
                map,
                fallbackId: map['collectionId'] as String?,
              );
              if (collection.id.isNotEmpty) {
                _collectionsById[collection.id] = collection;
              }
            }
          }
        }
      }
    } catch (_) {
      // Collections are rebuilt from the next successful Firestore refresh.
    }
  }

  Future<void> _saveLocalMemories() =>
      _localStore.setString(_memoriesKey, jsonEncode(_memoryToLocalList()));

  Future<void> _saveLocalCollections() => _localStore.setString(
    _collectionsKey,
    jsonEncode(_collectionToLocalList()),
  );

  /// Pulls remote documents that are newer than the local copy. Denied rules,
  /// offline caches and malformed documents are ignored so local data stays
  /// available.
  Future<void> _refreshFromCloud() async {
    var remoteMemories = const <GeoMemory>[];
    var memoriesRead = false;
    try {
      final snapshot = await _memories
          .where('ownerUid', isEqualTo: _uid)
          .get(const GetOptions(source: Source.serverAndCache));
      remoteMemories = snapshot.docs
          .map(GeoMemory.fromDoc)
          .where((memory) => memory.id.isNotEmpty)
          .toList(growable: false);
      memoriesRead = true;
    } catch (_) {
      // Local-only mode: Firestore is optional until the rules are published.
    }
    var remoteCollections = const <GeoCollection>[];
    var collectionsRead = false;
    try {
      final snapshot = await _collections
          .where('ownerUid', isEqualTo: _uid)
          .get(const GetOptions(source: Source.serverAndCache));
      remoteCollections = snapshot.docs
          .map(GeoCollection.fromDoc)
          .where((collection) => collection.id.isNotEmpty)
          .toList(growable: false);
      collectionsRead = true;
    } catch (_) {
      // Same as memories: stay local.
    }
    if (!memoriesRead && !collectionsRead) return;

    // Re-read the local index first: another service instance (import, backup)
    // may have saved new records while the network request was in flight.
    await _loadLocal();
    var memoriesChanged = false;
    for (final remote in remoteMemories) {
      final local = _memoriesById[remote.id];
      if (local == null || remote.updatedAt.isAfter(local.updatedAt)) {
        _memoriesById[remote.id] = remote;
        memoriesChanged = true;
      }
    }
    var collectionsChanged = false;
    for (final remote in remoteCollections) {
      final local = _collectionsById[remote.id];
      if (local == null || remote.updatedAt.isAfter(local.updatedAt)) {
        _collectionsById[remote.id] = remote;
        collectionsChanged = true;
      }
    }
    if (memoriesChanged) await _saveLocalMemories();
    if (collectionsChanged) await _saveLocalCollections();
    _emitMemories();
    _emitCollections();
  }

  void _emitMemories() {
    if (!_memoryChanges.isClosed) _memoryChanges.add(_sortedMemories());
  }

  void _emitCollections() {
    if (!_collectionChanges.isClosed) {
      _collectionChanges.add(_sortedCollections());
    }
  }

  void dispose() {
    _memoryChanges.close();
    _collectionChanges.close();
  }

  Map<String, Object?> _memoryToLocal(GeoMemory memory) => {
    'ownerUid': _uid,
    'ownerEmail': user.email ?? '',
    'memoryId': memory.id,
    'mediaType': memory.mediaType,
    'storagePath': memory.storagePath,
    'downloadUrl': memory.downloadUrl,
    'thumbPath': memory.thumbPath,
    'thumbUrl': memory.thumbUrl,
    'fileName': memory.fileName,
    'mimeType': memory.mimeType,
    'mediaHash': memory.mediaHash,
    'sizeBytes': memory.sizeBytes,
    'capturedAt': memory.capturedAt?.toUtc().toIso8601String(),
    'captureDateSource': memory.captureDateSource,
    'latitude': _validatedCoordinate(memory.latitude, 90),
    'longitude': _validatedCoordinate(memory.longitude, 180),
    'locationName': memory.locationName,
    'caption': memory.caption,
    'story': memory.story,
    'mood': memory.mood,
    'collectionIds': memory.collectionIds,
    'createdAt': memory.createdAt.toUtc().toIso8601String(),
    'updatedAt': memory.updatedAt.toUtc().toIso8601String(),
    'driveFileId': memory.driveFileId,
    'driveFolderId': memory.driveFolderId,
    'driveVersion': memory.driveVersion,
    'driveWebViewLink': memory.driveWebViewLink,
    'driveFileName': memory.driveFileName,
    'driveThumbFileId': memory.driveThumbFileId,
    'localMediaPath': memory.localMediaPath,
    'localThumbPath': memory.localThumbPath,
  };

  /// Firestore shape. Device-local paths stay out of the cloud copy.
  Map<String, Object?> _memoryToCloud(GeoMemory memory) {
    final map = _memoryToLocal(memory);
    map.remove('localMediaPath');
    map.remove('localThumbPath');
    map['capturedAt'] = geoDateToMap(memory.capturedAt);
    map['createdAt'] = geoDateToMap(memory.createdAt);
    map['updatedAt'] = geoDateToMap(memory.updatedAt);
    return map;
  }

  List<Map<String, Object?>> _memoryToLocalList() =>
      _sortedMemories().map(_memoryToLocal).toList(growable: false);

  Map<String, Object?> _collectionToLocal(GeoCollection collection) => {
    'ownerUid': _uid,
    'ownerEmail': user.email ?? '',
    'collectionId': collection.id,
    'name': collection.name,
    'description': collection.description,
    'coverMemoryId': collection.coverMemoryId,
    'startDate': collection.startDate?.toUtc().toIso8601String(),
    'endDate': collection.endDate?.toUtc().toIso8601String(),
    'memoryIds': collection.memoryIds,
    'createdAt': collection.createdAt.toUtc().toIso8601String(),
    'updatedAt': collection.updatedAt.toUtc().toIso8601String(),
  };

  Map<String, Object?> _collectionToCloud(GeoCollection collection) => {
    ..._collectionToLocal(collection),
    'startDate': geoDateToMap(collection.startDate),
    'endDate': geoDateToMap(collection.endDate),
    'createdAt': geoDateToMap(collection.createdAt),
    'updatedAt': geoDateToMap(collection.updatedAt),
  };

  List<Map<String, Object?>> _collectionToLocalList() =>
      _sortedCollections().map(_collectionToLocal).toList(growable: false);

  /// Firestore is a mirror, so write failures must never block local use.
  Future<void> _mirrorMemory(GeoMemory memory) async {
    try {
      await _memoryDoc(memory.id).set(_memoryToCloud(memory));
    } catch (_) {
      // Uploaded later by the regular backup once rules/connectivity allow it.
    }
  }

  Future<void> _mirrorCollection(GeoCollection collection) async {
    try {
      await _collectionDoc(collection.id).set(_collectionToCloud(collection));
    } catch (_) {
      // Optional mirror.
    }
  }

  Future<void> _deleteCloudMemory(String id) async {
    try {
      await _memoryDoc(id).delete();
    } catch (_) {
      // Optional mirror.
    }
  }

  Future<void> _deleteCloudCollection(String id) async {
    try {
      await _collectionDoc(id).delete();
    } catch (_) {
      // Optional mirror.
    }
  }

  /// Reads metadata and builds a thumbnail before anything is uploaded.
  Future<GeoImportDraft> prepareImport(XFile file) async {
    final name = _baseName(file.path);
    final extension = _extensionOf(name);
    final mediaType = _isVideoName(name, file.mimeType) ? 'video' : 'image';
    final mimeType = file.mimeType?.isNotEmpty == true
        ? file.mimeType!
        : (mediaType == 'video' ? 'video/mp4' : 'image/jpeg');
    final hash = await _hashFile(file);
    final size = await file.length();

    DateTime? capturedAt;
    String dateSource = 'none';
    double? latitude;
    double? longitude;
    Uint8List? thumbnail;

    if (mediaType == 'image') {
      Uint8List? bytes;
      try {
        bytes = await file.readAsBytes();
        final tags = await readExifFromBytes(bytes, details: false);
        capturedAt = _exifDate(tags);
        if (capturedAt != null) dateSource = 'exif';
        latitude = _gpsCoordinate(
          tags['GPS GPSLatitude'],
          tags['GPS GPSLatitudeRef'],
          limit: 90,
        );
        longitude = _gpsCoordinate(
          tags['GPS GPSLongitude'],
          tags['GPS GPSLongitudeRef'],
          limit: 180,
        );
      } catch (_) {
        // A photo without EXIF is still a valid memory.
      }
      thumbnail = await _imageThumbnail(bytes);
    } else {
      try {
        final metadata = await _readVideoMetadata(File(file.path));
        capturedAt = metadata.capturedAt;
        latitude = metadata.latitude;
        longitude = metadata.longitude;
        if (capturedAt != null) dateSource = 'video';
      } catch (_) {
        // Unsupported containers stay importable without a capture date.
      }
      try {
        thumbnail = await _videoThumbnail(file);
      } catch (_) {
        thumbnail = null;
      }
    }

    var locationName = '';
    if (latitude != null && longitude != null) {
      locationName = await reverseGeocode(latitude, longitude);
    }

    return GeoImportDraft(
      file: file,
      fileName: name,
      mimeType: mimeType,
      mediaType: mediaType,
      mediaHash: hash,
      sizeBytes: size,
      extension: extension,
      capturedAt: capturedAt,
      captureDateSource: dateSource,
      latitude: latitude,
      longitude: longitude,
      locationName: locationName,
      thumbnail: thumbnail,
    );
  }

  /// Stores a reviewed draft locally and mirrors it to Google Drive when the
  /// connection allows. Duplicate media (same SHA-256 hash) is reused.
  Future<GeoMemory> importDraft(
    GeoImportDraft draft, {
    double? latitude,
    double? longitude,
    String? locationName,
    void Function(double progress)? onProgress,
  }) async {
    await initialize();
    final id = draft.mediaHash;
    final existing = _memoriesById[id];
    if (existing != null) return existing;

    onProgress?.call(.05);
    final localMediaPath = await _copyMediaLocally(
      draft.file,
      id,
      draft.extension,
    );
    var localThumbPath = '';
    if (draft.thumbnail != null && draft.thumbnail!.isNotEmpty) {
      localThumbPath = await _writeThumbnailLocally(id, draft.thumbnail!);
    }
    onProgress?.call(.3);

    final resolvedLat = _validatedCoordinate(latitude ?? draft.latitude, 90);
    final resolvedLng = _validatedCoordinate(longitude ?? draft.longitude, 180);
    var resolvedName = locationName?.trim() ?? draft.locationName.trim();
    if (resolvedName.isEmpty && resolvedLat != null && resolvedLng != null) {
      resolvedName = await reverseGeocode(resolvedLat, resolvedLng);
    }

    // Drive is optional at import time. If it is unavailable the memory is
    // still complete on the device and the next app backup uploads its media.
    var driveFileId = '';
    var driveFolderId = '';
    var driveVersion = '';
    var driveWebViewLink = '';
    var driveFileName = '';
    var driveThumbFileId = '';
    try {
      final layout = await _drive.ensureActiveLayout();
      final folderId = layout.folderId('Geo-Scrapbook');
      if (folderId != null && folderId.isNotEmpty) {
        final uploaded = await _drive.uploadFile(
          folderId: folderId,
          fileName: draft.fileName,
          filePath: localMediaPath,
          mimeType: draft.mimeType,
          serviceName: 'Geo-Scrapbook',
          appKey: 'geo-media/$id',
        );
        driveFileId = uploaded.id;
        driveFolderId = folderId;
        driveVersion = layout.versionName;
        driveWebViewLink = uploaded.webViewLink;
        driveFileName = uploaded.name.isEmpty ? draft.fileName : uploaded.name;
        onProgress?.call(.72);
        if (localThumbPath.isNotEmpty) {
          try {
            final thumbnail = await _drive.uploadFile(
              folderId: folderId,
              fileName: '$id.jpg',
              filePath: localThumbPath,
              mimeType: 'image/jpeg',
              serviceName: 'Geo-Scrapbook',
              appKey: 'geo-thumb/$id',
            );
            driveThumbFileId = thumbnail.id;
          } catch (_) {
            // The original media is valid even if the preview upload failed.
          }
        }
      }
    } catch (_) {
      // Keep the local copy; the backup retries the Drive upload later.
    }
    onProgress?.call(.82);

    final now = DateTime.now();
    final memory = GeoMemory(
      id: id,
      mediaType: draft.mediaType,
      storagePath: '',
      downloadUrl: '',
      fileName: draft.fileName,
      mimeType: draft.mimeType,
      mediaHash: id,
      sizeBytes: draft.sizeBytes,
      capturedAt: draft.capturedAt,
      captureDateSource: draft.captureDateSource,
      latitude: resolvedLat,
      longitude: resolvedLng,
      locationName: resolvedName,
      createdAt: now,
      updatedAt: now,
      driveFileId: driveFileId,
      driveFolderId: driveFolderId,
      driveVersion: driveVersion,
      driveWebViewLink: driveWebViewLink,
      driveFileName: driveFileName,
      driveThumbFileId: driveThumbFileId,
      localMediaPath: localMediaPath,
      localThumbPath: localThumbPath,
    );
    _memoriesById[id] = memory;
    await _saveLocalMemories();
    _emitMemories();
    unawaited(_mirrorMemory(memory));
    onProgress?.call(1);
    return memory;
  }

  Future<GeoMemory> updatePostcard(
    GeoMemory memory, {
    required String caption,
    required String story,
    required String mood,
    required String locationName,
    double? latitude,
    double? longitude,
    DateTime? capturedAt,
    bool clearLocation = false,
  }) async {
    await initialize();
    final updated = GeoMemory(
      id: memory.id,
      mediaType: memory.mediaType,
      storagePath: memory.storagePath,
      downloadUrl: memory.downloadUrl,
      thumbPath: memory.thumbPath,
      thumbUrl: memory.thumbUrl,
      fileName: memory.fileName,
      mimeType: memory.mimeType,
      mediaHash: memory.mediaHash,
      sizeBytes: memory.sizeBytes,
      capturedAt: capturedAt,
      captureDateSource: capturedAt == null ? 'none' : 'manual',
      latitude: clearLocation ? null : _validatedCoordinate(latitude, 90),
      longitude: clearLocation ? null : _validatedCoordinate(longitude, 180),
      locationName: clearLocation ? '' : locationName.trim(),
      caption: caption.trim(),
      story: story.trim(),
      mood: mood.trim(),
      collectionIds: memory.collectionIds,
      createdAt: memory.createdAt,
      updatedAt: DateTime.now(),
      driveFileId: memory.driveFileId,
      driveFolderId: memory.driveFolderId,
      driveVersion: memory.driveVersion,
      driveWebViewLink: memory.driveWebViewLink,
      driveFileName: memory.driveFileName,
      driveThumbFileId: memory.driveThumbFileId,
      localMediaPath: memory.localMediaPath,
      localThumbPath: memory.localThumbPath,
    );
    _memoriesById[updated.id] = updated;
    await _saveLocalMemories();
    _emitMemories();
    unawaited(_mirrorMemory(updated));
    return updated;
  }

  /// Removes the local memory, its Drive media and every collection
  /// reference. Firestore is cleaned up on a best-effort basis.
  ///
  /// Legacy Firebase Storage objects are deliberately preserved. They are not
  /// reachable from the app once the metadata is gone, but keeping them leaves
  /// a recovery path until the user confirms a migration.
  Future<void> deleteMemory(GeoMemory memory) async {
    await initialize();
    try {
      if (memory.driveFileId.isNotEmpty) {
        await _drive.trashFile(memory.driveFileId);
      }
      if (memory.driveThumbFileId.isNotEmpty) {
        await _drive.trashFile(memory.driveThumbFileId);
      }
    } catch (_) {
      // Metadata still needs cleaning even if Drive is temporarily offline.
      // The remote file remains recoverable in the user's Drive trash.
    }

    _memoriesById.remove(memory.id);
    for (final path in [memory.localMediaPath, memory.localThumbPath]) {
      if (path.isEmpty) continue;
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {
        // A locked cache file must not block the metadata delete.
      }
    }
    final changedCollections = <GeoCollection>[];
    for (final collection in _collectionsById.values) {
      if (!collection.memoryIds.contains(memory.id) &&
          collection.coverMemoryId != memory.id) {
        continue;
      }
      changedCollections.add(
        GeoCollection(
          id: collection.id,
          name: collection.name,
          description: collection.description,
          coverMemoryId: collection.coverMemoryId == memory.id
              ? null
              : collection.coverMemoryId,
          startDate: collection.startDate,
          endDate: collection.endDate,
          memoryIds: collection.memoryIds
              .where((id) => id != memory.id)
              .toList(growable: false),
          createdAt: collection.createdAt,
          updatedAt: DateTime.now(),
        ),
      );
    }
    for (final collection in changedCollections) {
      _collectionsById[collection.id] = collection;
    }
    await _saveLocalMemories();
    if (changedCollections.isNotEmpty) await _saveLocalCollections();
    _emitMemories();
    if (changedCollections.isNotEmpty) _emitCollections();
    for (final collection in changedCollections) {
      unawaited(_mirrorCollection(collection));
    }
    unawaited(_deleteCloudMemory(memory.id));

    // Remove leftover references from remote collections that are not in the
    // local snapshot (for example records created before local mode).
    try {
      final remote = await _collections
          .where('ownerUid', isEqualTo: _uid)
          .get(const GetOptions(source: Source.serverAndCache));
      final batch = _firestore.batch();
      var touched = false;
      for (final doc in remote.docs) {
        if (_collectionsById.containsKey(GeoCollection.fromDoc(doc).id)) {
          continue;
        }
        final data = doc.data();
        final ids =
            (data['memoryIds'] as List?)?.whereType<String>().toList() ??
            const <String>[];
        if (!ids.contains(memory.id)) continue;
        final update = <String, Object?>{
          'memoryIds': FieldValue.arrayRemove([memory.id]),
          'updatedAt': FieldValue.serverTimestamp(),
        };
        if (data['coverMemoryId'] == memory.id) {
          update['coverMemoryId'] = null;
        }
        batch.update(doc.reference, update);
        touched = true;
      }
      if (touched) await batch.commit();
    } catch (_) {
      // The local delete already succeeded; remote cleanup can wait.
    }
  }

  Future<GeoCollection> createCollection({
    required String name,
    required String description,
    String? coverMemoryId,
    DateTime? startDate,
    DateTime? endDate,
    List<String> memoryIds = const [],
  }) async {
    await initialize();
    final id = _newId();
    final now = DateTime.now();
    final ids = memoryIds.toSet().toList(growable: false);
    final collection = GeoCollection(
      id: id,
      name: name.trim(),
      description: description.trim(),
      coverMemoryId: coverMemoryId,
      startDate: startDate,
      endDate: endDate,
      memoryIds: ids,
      createdAt: now,
      updatedAt: now,
    );
    _collectionsById[id] = collection;
    await _saveLocalCollections();
    _emitCollections();
    await _setMemoryCollectionReferences(id, added: ids, removed: const []);
    unawaited(_mirrorCollection(collection));
    return collection;
  }

  Future<void> updateCollection(
    GeoCollection collection, {
    required String name,
    required String description,
    String? coverMemoryId,
    DateTime? startDate,
    DateTime? endDate,
    List<String>? memoryIds,
  }) async {
    await initialize();
    final nextIds = memoryIds?.toSet().toList();
    final previous = collection.memoryIds.toSet();
    final next = nextIds?.toSet() ?? previous;
    final added = next.difference(previous).toList();
    final removed = previous.difference(next).toList();

    final updated = GeoCollection(
      id: collection.id,
      name: name.trim(),
      description: description.trim(),
      coverMemoryId: coverMemoryId,
      startDate: startDate,
      endDate: endDate,
      memoryIds: nextIds ?? collection.memoryIds,
      createdAt: collection.createdAt,
      updatedAt: DateTime.now(),
    );
    _collectionsById[collection.id] = updated;
    await _saveLocalCollections();
    _emitCollections();
    await _setMemoryCollectionReferences(
      collection.id,
      added: added,
      removed: removed,
    );
    unawaited(_mirrorCollection(updated));
  }

  Future<void> deleteCollection(GeoCollection collection) async {
    await initialize();
    _collectionsById.remove(collection.id);
    await _saveLocalCollections();
    _emitCollections();
    await _setMemoryCollectionReferences(
      collection.id,
      added: const [],
      removed: collection.memoryIds,
    );
    unawaited(_deleteCloudCollection(collection.id));
  }

  Future<void> addMemoryToCollection(
    String collectionId,
    String memoryId,
  ) async {
    await initialize();
    final collection = _collectionsById[collectionId];
    if (collection == null) return;
    if (!collection.memoryIds.contains(memoryId)) {
      final updated = GeoCollection(
        id: collection.id,
        name: collection.name,
        description: collection.description,
        coverMemoryId: collection.coverMemoryId,
        startDate: collection.startDate,
        endDate: collection.endDate,
        memoryIds: [...collection.memoryIds, memoryId],
        createdAt: collection.createdAt,
        updatedAt: DateTime.now(),
      );
      _collectionsById[collectionId] = updated;
      await _saveLocalCollections();
      _emitCollections();
      unawaited(_mirrorCollection(updated));
    }
    await _setMemoryCollectionReferences(
      collectionId,
      added: [memoryId],
      removed: const [],
    );
  }

  Future<void> removeMemoryFromCollection(
    String collectionId,
    String memoryId,
  ) async {
    await initialize();
    final collection = _collectionsById[collectionId];
    if (collection == null) return;
    if (collection.memoryIds.contains(memoryId)) {
      final updated = GeoCollection(
        id: collection.id,
        name: collection.name,
        description: collection.description,
        coverMemoryId: collection.coverMemoryId == memoryId
            ? null
            : collection.coverMemoryId,
        startDate: collection.startDate,
        endDate: collection.endDate,
        memoryIds: collection.memoryIds
            .where((id) => id != memoryId)
            .toList(growable: false),
        createdAt: collection.createdAt,
        updatedAt: DateTime.now(),
      );
      _collectionsById[collectionId] = updated;
      await _saveLocalCollections();
      _emitCollections();
      unawaited(_mirrorCollection(updated));
    }
    await _setMemoryCollectionReferences(
      collectionId,
      added: const [],
      removed: [memoryId],
    );
  }

  /// Keeps the local reverse references (`GeoMemory.collectionIds`) in sync so
  /// discovery, viewers and trail screens can read a consistent snapshot.
  Future<void> _setMemoryCollectionReferences(
    String collectionId, {
    required List<String> added,
    required List<String> removed,
  }) async {
    final touched = {...added, ...removed};
    if (touched.isEmpty) return;
    final changed = <GeoMemory>[];
    for (final id in touched) {
      final memory = _memoriesById[id];
      if (memory == null) continue;
      final ids = memory.collectionIds.toSet();
      if (added.contains(id)) ids.add(collectionId);
      if (removed.contains(id)) ids.remove(collectionId);
      if (ids.length == memory.collectionIds.length &&
          ids.containsAll(memory.collectionIds)) {
        continue;
      }
      final updated = memory.copyWith(
        collectionIds: ids.toList(growable: false),
      );
      _memoriesById[id] = updated;
      changed.add(updated);
    }
    if (changed.isEmpty) return;
    await _saveLocalMemories();
    _emitMemories();
    for (final memory in changed) {
      unawaited(_mirrorMemory(memory));
    }
  }

  /// Local metadata is the backup source. Firestore remains an optional
  /// mirror, so this never fails because rules are unpublished.
  Future<int> backupMetadata() async {
    await initialize();
    await _awaitCloudRefresh();
    try {
      // Preserve the previous owner-scope repair when Firestore is writable.
      final snapshot = await _memories
          .where('ownerUid', isEqualTo: _uid)
          .get(const GetOptions(source: Source.serverAndCache));
      final collections = await _collections
          .where('ownerUid', isEqualTo: _uid)
          .get(const GetOptions(source: Source.serverAndCache));
      final needsRepair = <DocumentReference<Map<String, dynamic>>>[];
      for (final doc in [...snapshot.docs, ...collections.docs]) {
        final data = doc.data();
        if (data['ownerUid'] != _uid ||
            data['ownerEmail'] != (user.email ?? '')) {
          needsRepair.add(doc.reference);
        }
      }
      for (var start = 0; start < needsRepair.length; start += 400) {
        final batch = _firestore.batch();
        for (final ref in needsRepair.skip(start).take(400)) {
          batch.set(ref, {
            'ownerUid': _uid,
            'ownerEmail': user.email ?? '',
          }, SetOptions(merge: true));
        }
        await batch.commit();
      }
    } catch (_) {
      // Local-only mode: the local count still reflects what is backed up.
    }
    return _memoriesById.length;
  }

  /// Rows for the regular Drive backup payload. Dates are ISO strings so the
  /// payload stays portable JSON and mirrors the previous Firestore rows.
  Future<List<Map<String, Object?>>> backupMemories() async {
    await initialize();
    await _awaitCloudRefresh();
    return _sortedMemories()
        .map(
          (memory) => {'id': '${_uid}_${memory.id}', ..._memoryToLocal(memory)},
        )
        .toList(growable: false);
  }

  Future<List<Map<String, Object?>>> backupCollections() async {
    await initialize();
    await _awaitCloudRefresh();
    return _sortedCollections()
        .map(
          (collection) => {
            'id': '${_uid}_${collection.id}',
            ..._collectionToLocal(collection),
          },
        )
        .toList(growable: false);
  }

  /// Uploads locally stored media that could not reach Drive during import.
  /// Called by the regular app backup so a delayed upload never blocks use.
  Future<int> uploadPendingMedia({
    void Function(int done, int total)? onProgress,
  }) async {
    await initialize();
    final pending = _sortedMemories()
        .where(
          (memory) =>
              memory.driveFileId.isEmpty &&
              memory.localMediaPath.isNotEmpty &&
              File(memory.localMediaPath).existsSync(),
        )
        .toList(growable: false);
    if (pending.isEmpty) return 0;

    final layout = await _drive.ensureActiveLayout();
    final folderId = layout.folderId('Geo-Scrapbook');
    if (folderId == null || folderId.isEmpty) {
      throw const GeoScrapbookException(
        'The Google Drive Geo-Scrapbook folder is unavailable. '
        'Reconnect Drive in Settings and try again.',
      );
    }

    var uploaded = 0;
    for (var index = 0; index < pending.length; index++) {
      final memory = pending[index];
      try {
        final file = await _drive.uploadFile(
          folderId: folderId,
          fileName: memory.fileName,
          filePath: memory.localMediaPath,
          mimeType: memory.mimeType.isEmpty
              ? (memory.isVideo ? 'video/mp4' : 'image/jpeg')
              : memory.mimeType,
          serviceName: 'Geo-Scrapbook',
          appKey: 'geo-media/${memory.id}',
        );
        var thumbId = memory.driveThumbFileId;
        if (memory.localThumbPath.isNotEmpty &&
            File(memory.localThumbPath).existsSync()) {
          try {
            final thumb = await _drive.uploadFile(
              folderId: folderId,
              fileName: '${memory.id}.jpg',
              filePath: memory.localThumbPath,
              mimeType: 'image/jpeg',
              serviceName: 'Geo-Scrapbook',
              appKey: 'geo-thumb/${memory.id}',
            );
            thumbId = thumb.id;
          } catch (_) {
            // Keep the local preview if the thumbnail upload fails.
          }
        }
        final updated = GeoMemory(
          id: memory.id,
          mediaType: memory.mediaType,
          storagePath: memory.storagePath,
          downloadUrl: memory.downloadUrl,
          thumbPath: memory.thumbPath,
          thumbUrl: memory.thumbUrl,
          fileName: memory.fileName,
          mimeType: memory.mimeType,
          mediaHash: memory.mediaHash,
          sizeBytes: memory.sizeBytes,
          capturedAt: memory.capturedAt,
          captureDateSource: memory.captureDateSource,
          latitude: memory.latitude,
          longitude: memory.longitude,
          locationName: memory.locationName,
          caption: memory.caption,
          story: memory.story,
          mood: memory.mood,
          collectionIds: memory.collectionIds,
          createdAt: memory.createdAt,
          updatedAt: DateTime.now(),
          driveFileId: file.id,
          driveFolderId: folderId,
          driveVersion: layout.versionName,
          driveWebViewLink: file.webViewLink,
          driveFileName: file.name.isEmpty ? memory.fileName : file.name,
          driveThumbFileId: thumbId,
          localMediaPath: memory.localMediaPath,
          localThumbPath: memory.localThumbPath,
        );
        _memoriesById[updated.id] = updated;
        await _saveLocalMemories();
        _emitMemories();
        unawaited(_mirrorMemory(updated));
        uploaded++;
      } catch (_) {
        // A failed item stays local and is retried on the next backup.
      }
      onProgress?.call(index + 1, pending.length);
    }
    return uploaded;
  }

  Future<String> reverseGeocode(double latitude, double longitude) async {
    final key =
        '${latitude.toStringAsFixed(4)},${longitude.toStringAsFixed(4)}';
    final cached = _geocodeCache[key];
    if (cached != null) return cached;

    final coordinate =
        '${latitude.toStringAsFixed(4)}, '
        '${longitude.toStringAsFixed(4)}';
    final client = HttpClient();
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
        'format': 'jsonv2',
        'lat': latitude.toString(),
        'lon': longitude.toString(),
        'zoom': '14',
        'addressdetails': '1',
      });
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 8));
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'OrbitVault-GeoScrapbook/1.0 (personal memory map)',
      );
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      final response = await request.close().timeout(
        const Duration(seconds: 8),
      );
      if (response.statusCode != 200) return coordinate;
      final body = await utf8.decoder.bind(response).join();
      final decoded = jsonDecode(body);
      if (decoded is! Map) return coordinate;
      final address = decoded['address'];
      final parts = <String>[];
      if (address is Map) {
        for (final key in const [
          'neighbourhood',
          'suburb',
          'village',
          'town',
          'city',
          'municipality',
          'county',
          'state',
          'country',
        ]) {
          final value = address[key];
          if (value is String && value.trim().isNotEmpty) {
            final clean = value.trim();
            if (!parts.contains(clean)) parts.add(clean);
          }
        }
      }
      if (parts.isEmpty) {
        final name = decoded['name'];
        if (name is String && name.trim().isNotEmpty) parts.add(name.trim());
      }
      final result = parts.isEmpty ? coordinate : parts.take(3).join(', ');
      _geocodeCache[key] = result;
      return result;
    } catch (_) {
      return coordinate;
    } finally {
      client.close(force: true);
    }
  }

  Future<Directory> _mediaDirectory({String child = ''}) async {
    final base = await getApplicationSupportDirectory();
    final path = child.isEmpty
        ? '${base.path}/geo_media/$_uid'
        : '${base.path}/geo_media/$_uid/$child';
    final directory = Directory(path);
    await directory.create(recursive: true);
    return directory;
  }

  Future<String> _copyMediaLocally(
    XFile file,
    String id,
    String extension,
  ) async {
    final directory = await _mediaDirectory();
    final safeExtension = RegExp(r'^[A-Za-z0-9]+$').hasMatch(extension)
        ? extension
        : 'bin';
    final target = File('${directory.path}/$id.$safeExtension');
    if (await target.exists() && await target.length() > 0) {
      return target.path;
    }
    await file.saveTo(target.path);
    return target.path;
  }

  Future<String> _writeThumbnailLocally(String id, Uint8List bytes) async {
    final directory = await _mediaDirectory(child: 'thumbs');
    final target = File('${directory.path}/$id.jpg');
    await target.writeAsBytes(bytes, flush: true);
    return target.path;
  }

  Future<Uint8List?> _videoThumbnail(XFile file) async {
    try {
      return await _thumbnailChannel.invokeMethod<Uint8List>(
        'generateVideoThumbnail',
        {'path': file.path, 'maxWidth': 720},
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<Uint8List?> _imageThumbnail(Uint8List? bytes) async {
    if (bytes == null) return null;
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return null;
      var photo = img.bakeOrientation(decoded);
      final longest = max(photo.width, photo.height);
      if (longest > 720) {
        final scale = 720 / longest;
        photo = img.copyResize(
          photo,
          width: max(1, (photo.width * scale).round()),
          height: max(1, (photo.height * scale).round()),
          interpolation: img.Interpolation.linear,
        );
      }
      return Uint8List.fromList(img.encodeJpg(photo, quality: 78));
    } catch (_) {
      return null;
    }
  }

  Future<String> _hashFile(XFile file) async {
    final sink = _DigestSink();
    final hasher = sha256.startChunkedConversion(sink);
    await for (final chunk in file.openRead()) {
      hasher.add(chunk);
    }
    hasher.close();
    final digest = sink.value;
    if (digest == null) {
      throw const GeoScrapbookException('That file could not be read.');
    }
    return digest.toString();
  }

  /// Copies legacy Firebase Storage media into the current Google Drive
  /// backup version. Original Storage objects and fields are preserved, so a
  /// failed or partial migration never destroys the only copy.
  Future<GeoMigrationResult> migrateLegacyMedia({
    void Function(int done, int total)? onProgress,
  }) async {
    // Legacy rows are read from the local snapshot so migration also works in
    // local-only mode. Firestore updates below are best-effort mirrors.
    await initialize();
    await _awaitCloudRefresh();
    final legacy = _sortedMemories()
        .where(
          (memory) => !memory.hasDriveMedia && memory.downloadUrl.isNotEmpty,
        )
        .toList();
    if (legacy.isEmpty) {
      return const GeoMigrationResult(migrated: 0, failed: []);
    }
    final layout = await _drive.ensureActiveLayout();
    final folderId = layout.folderId('Geo-Scrapbook');
    if (folderId == null || folderId.isEmpty) {
      throw const GeoScrapbookException(
        'The Google Drive Geo-Scrapbook folder is unavailable. '
        'Reconnect Drive in Settings and try again.',
      );
    }

    var migrated = 0;
    final failed = <String>[];
    for (var index = 0; index < legacy.length; index++) {
      final memory = legacy[index];
      Directory? temporary;
      try {
        temporary = await Directory.systemTemp.createTemp('orbit_geo_migrate_');
        final mediaFile = await _downloadLegacyMedia(
          memory.downloadUrl,
          memory.fileName,
          temporary,
        );
        final uploaded = await _drive.uploadFile(
          folderId: folderId,
          fileName: memory.fileName,
          filePath: mediaFile.path,
          mimeType: memory.mimeType.isEmpty
              ? (memory.isVideo ? 'video/mp4' : 'image/jpeg')
              : memory.mimeType,
          serviceName: 'Geo-Scrapbook',
          appKey: 'geo-media/${memory.id}',
        );

        var driveThumbFileId = '';
        final thumbUrl = memory.thumbUrl;
        if (thumbUrl != null && thumbUrl.isNotEmpty) {
          try {
            final thumbFile = await _downloadLegacyMedia(
              thumbUrl,
              '${memory.id}.jpg',
              temporary,
            );
            final thumbnail = await _drive.uploadFile(
              folderId: folderId,
              fileName: '${memory.id}.jpg',
              filePath: thumbFile.path,
              mimeType: 'image/jpeg',
              serviceName: 'Geo-Scrapbook',
              appKey: 'geo-thumb/${memory.id}',
            );
            driveThumbFileId = thumbnail.id;
          } catch (_) {
            // The original media migration still counts as successful.
          }
        }

        final updated = memory.copyWith(
          driveFileId: uploaded.id,
          driveFolderId: folderId,
          driveVersion: layout.versionName,
          driveWebViewLink: uploaded.webViewLink,
          driveFileName: uploaded.name.isEmpty
              ? memory.fileName
              : uploaded.name,
          driveThumbFileId: driveThumbFileId.isEmpty
              ? memory.driveThumbFileId
              : driveThumbFileId,
        );
        _memoriesById[updated.id] = updated;
        await _saveLocalMemories();
        _emitMemories();
        unawaited(_mirrorMemory(updated));
        migrated++;
      } catch (error) {
        failed.add('${memory.fileName}: $error');
      } finally {
        if (temporary != null) {
          try {
            if (await temporary.exists()) {
              await temporary.delete(recursive: true);
            }
          } catch (_) {
            // Cache cleanup is best-effort.
          }
        }
      }
      onProgress?.call(index + 1, legacy.length);
    }
    return GeoMigrationResult(migrated: migrated, failed: failed);
  }

  Future<File> _downloadLegacyMedia(
    String url,
    String fileName,
    Directory directory,
  ) async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw GeoScrapbookException(
          'The original media could not be downloaded '
          '(${response.statusCode}).',
        );
      }
      final safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
      final file = File(
        '${directory.path}/${DateTime.now().microsecondsSinceEpoch}_$safe',
      );
      final sink = file.openWrite();
      await response.pipe(sink);
      if (!await file.exists() || await file.length() == 0) {
        throw const GeoScrapbookException(
          'The original media was empty when downloaded.',
        );
      }
      return file;
    } finally {
      client.close(force: true);
    }
  }

  DateTime? _exifDate(Map<String, IfdTag> tags) {
    for (final key in const [
      'EXIF DateTimeOriginal',
      'EXIF DateTimeDigitized',
      'Image DateTime',
    ]) {
      final value = tags[key]?.printable;
      if (value == null) continue;
      final match = RegExp(
        r'(\d{4})[:\-](\d{2})[:\-](\d{2})[ T](\d{2}):(\d{2}):(\d{2})',
      ).firstMatch(value);
      if (match == null) continue;
      final date = DateTime.tryParse(
        '${match.group(1)}-${match.group(2)}-${match.group(3)} '
        '${match.group(4)}:${match.group(5)}:${match.group(6)}',
      );
      if (date != null && date.year > 1900) return date;
    }
    return null;
  }

  double? _gpsCoordinate(
    IfdTag? coordinate,
    IfdTag? reference, {
    required double limit,
  }) {
    if (coordinate == null) return null;
    final values = coordinate.values.toList();
    if (values.length < 3) return null;
    final parts = <double>[];
    for (final value in values.take(3)) {
      final number = value is Ratio
          ? value.toDouble()
          : value is num
          ? value.toDouble()
          : null;
      // Malformed EXIF can contain 0/0 or infinite rationals; those must never
      // reach the model because jsonEncode and Firestore reject NaN/Infinity.
      if (number == null || !number.isFinite || number < 0) return null;
      parts.add(number);
    }
    if (parts[0] > limit || parts[1] >= 60 || parts[2] >= 60) return null;
    var result = parts[0] + parts[1] / 60 + parts[2] / 3600;
    final ref = (reference?.printable ?? '').trim().toUpperCase();
    if (ref.startsWith('S') || ref.startsWith('W')) result = -result;
    if (!result.isFinite || result.abs() > limit) return null;
    return result;
  }

  /// Returns a coordinate only when it is a real, in-range number.
  static double? _validatedCoordinate(double? value, double limit) =>
      value != null && value.isFinite && value.abs() <= limit ? value : null;

  Future<_VideoMetadata> _readVideoMetadata(File file) async {
    if (!await file.exists()) return const _VideoMetadata();
    final random = await file.open();
    try {
      final length = await random.length();
      const window = 8 * 1024 * 1024;
      final head = await random.read(min(length, window));
      Uint8List? tail;
      if (length > head.length) {
        await random.setPosition(max(0, length - window));
        tail = await random.read(min(length, window));
      }
      final bytes = tail == null
          ? head
          : Uint8List.fromList([...head, ...tail]);

      DateTime? captured;
      final mvhdIndex = _indexOf(bytes, 'mvhd'.codeUnits);
      if (mvhdIndex >= 0 && mvhdIndex + 16 < bytes.length) {
        final version = bytes[mvhdIndex + 4];
        final data = ByteData.sublistView(bytes);
        int seconds;
        if (version == 1 && mvhdIndex + 12 <= bytes.length) {
          final high = data.getUint32(mvhdIndex + 8, Endian.big);
          final low = data.getUint32(mvhdIndex + 12, Endian.big);
          seconds = (high << 32) | low;
        } else {
          seconds = data.getUint32(mvhdIndex + 8, Endian.big);
        }
        if (seconds > 0) {
          final date = DateTime.utc(1904, 1, 1).add(Duration(seconds: seconds));
          if (date.year >= 1990 &&
              !date.isAfter(DateTime.now().add(const Duration(days: 2)))) {
            captured = date.toLocal();
          }
        }
      }

      double? latitude;
      double? longitude;
      final gpsIndex = _indexOf(bytes, const [0xA9, 0x78, 0x79, 0x7A]);
      if (gpsIndex >= 0) {
        final end = min(bytes.length, gpsIndex + 80);
        final text = String.fromCharCodes(
          bytes.sublist(gpsIndex + 4, end),
        ).replaceAll('\u0000', ' ');
        final match = RegExp(
          r'([+-]\d{1,3}(?:\.\d+)?)([+-]\d{1,3}(?:\.\d+)?)',
        ).firstMatch(text);
        if (match != null) {
          final lat = double.tryParse(match.group(1) ?? '');
          final lng = double.tryParse(match.group(2) ?? '');
          if (lat != null &&
              lng != null &&
              lat >= -90 &&
              lat <= 90 &&
              lng >= -180 &&
              lng <= 180) {
            latitude = lat;
            longitude = lng;
          }
        }
      }
      return _VideoMetadata(
        capturedAt: captured,
        latitude: latitude,
        longitude: longitude,
      );
    } finally {
      await random.close();
    }
  }

  int _indexOf(List<int> bytes, List<int> pattern) {
    if (pattern.isEmpty || bytes.length < pattern.length) return -1;
    final first = pattern[0];
    for (var i = 0; i <= bytes.length - pattern.length; i++) {
      if (bytes[i] != first) continue;
      var matches = true;
      for (var j = 1; j < pattern.length; j++) {
        if (bytes[i + j] != pattern[j]) {
          matches = false;
          break;
        }
      }
      if (matches) return i;
    }
    return -1;
  }

  String _baseName(String path) {
    final normalized = path.replaceAll('\\', '/');
    final slash = normalized.lastIndexOf('/');
    return slash >= 0 ? normalized.substring(slash + 1) : normalized;
  }

  String _extensionOf(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return '';
    final extension = name.substring(dot + 1).toLowerCase();
    return RegExp(r'^[a-z0-9]{1,6}$').hasMatch(extension) ? extension : '';
  }

  bool _isVideoName(String name, String? mimeType) {
    if (mimeType?.startsWith('video/') == true) return true;
    final extension = _extensionOf(name);
    return const {
      'mp4',
      'mov',
      'm4v',
      '3gp',
      'webm',
      'mkv',
      'avi',
    }.contains(extension);
  }

  String _newId() {
    final random = Random.secure();
    return '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
        '${random.nextInt(1 << 32).toRadixString(36)}';
  }
}
