import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../core/constants/firestore_collections.dart';
import '../data/firestore_period_repository.dart';
import '../data/firestore_pulse_repository.dart';
import '../models/period_tracker.dart';
import 'geo_scrapbook_service.dart';
import 'google_drive_service.dart';
import 'pulse_widget_sync_service.dart';

class DriveBackupResult {
  const DriveBackupResult({
    required this.layout,
    required this.uploadedFiles,
    required this.failed,
    required this.migratedLegacyMedia,
    required this.legacyMigrationFailures,
  });

  final DriveBackupLayout layout;
  final int uploadedFiles;
  final List<String> failed;
  final int migratedLegacyMedia;
  final List<String> legacyMigrationFailures;

  bool get complete => failed.isEmpty;
}

/// Central Google Drive backup writer. Every microservice resolves its own
/// folder from [DriveBackupLayout] and uploads lightweight metadata there,
/// so new services can be added without changing the version architecture.
class DriveBackupService {
  DriveBackupService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  static const serviceNotes = 'Notes';
  static const servicePlanner = 'Day Planner';
  static const servicePassword = 'Password Manager';
  static const serviceGeo = 'Geo-Scrapbook';
  static const servicePolaroid = 'Polaroid Camera';
  static const servicePeriod = 'Period Tracker';
  static const servicePulse = 'Orbit Pulse';

  Future<List<DriveBackupVersion>> inspectVersions(User user) =>
      GoogleDriveService(uid: user.uid).inspectVersions();

  Future<DriveBackupResult> backupAll({
    required User user,
    required bool mergeLatest,
    void Function(String message)? onProgress,
  }) async {
    final drive = GoogleDriveService(uid: user.uid);
    onProgress?.call('Preparing the Google Drive backup folder…');
    final layout = await drive.prepareBackup(mergeLatest: mergeLatest);
    final failed = <String>[];
    final index = <Map<String, Object?>>[];
    var uploaded = 0;

    Future<void> uploadService({
      required String service,
      required Map<String, Object?> payload,
      required String sourceReference,
    }) async {
      final folderId = layout.folderId(service);
      if (folderId == null || folderId.isEmpty) {
        failed.add('$service: the Drive folder is missing.');
        return;
      }
      onProgress?.call('Saving $service…');
      Directory? temporary;
      try {
        temporary = await Directory.systemTemp.createTemp('orbit_backup_');
        final file = File('${temporary.path}/backup_metadata.json');
        await file.writeAsString(
          const JsonEncoder.withIndent('  ').convert(payload),
          flush: true,
        );
        final result = await drive.uploadFile(
          folderId: folderId,
          fileName: 'backup_metadata.json',
          filePath: file.path,
          mimeType: 'application/json',
          serviceName: service,
          appKey: 'backup-metadata/$service',
        );
        uploaded++;
        index.add({
          'service': service,
          'fileId': result.id,
          'fileName': result.name,
          'fileType': 'application/json',
          'createdAt': DateTime.now().toUtc().toIso8601String(),
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
          'backupVersion': layout.versionName,
          'sourceReference': sourceReference,
          'folderId': result.folderId,
        });
      } catch (error) {
        failed.add('$service: $error');
      } finally {
        if (temporary != null) {
          try {
            if (await temporary.exists()) {
              await temporary.delete(recursive: true);
            }
          } catch (_) {
            // Temporary file cleanup is best effort.
          }
        }
      }
    }

    Future<List<Map<String, Object?>>> records(String collection) async {
      final snapshot = await _firestore
          .collection(collection)
          .where('ownerUid', isEqualTo: user.uid)
          .get(const GetOptions(source: Source.serverAndCache));
      return snapshot.docs
          .map((doc) => _jsonSafe({...doc.data(), 'id': doc.id}))
          .toList(growable: false);
    }

    Map<String, Object?> payloadFor(
      String service,
      List<Map<String, Object?>> rows, {
      Map<String, Object?> extra = const {},
    }) => {
      'service': service,
      'ownerUid': user.uid,
      'ownerEmail': user.email ?? '',
      'backupVersion': layout.versionName,
      'generatedAt': DateTime.now().toUtc().toIso8601String(),
      'recordCount': rows.length,
      ...extra,
      'records': rows,
    };

    try {
      final notes = await records('notes');
      await uploadService(
        service: serviceNotes,
        payload: payloadFor(serviceNotes, notes),
        sourceReference: 'Firestore/notes',
      );

      final planner = await records('planner');
      await uploadService(
        service: servicePlanner,
        payload: payloadFor(servicePlanner, planner),
        sourceReference: 'Firestore/planner',
      );

      // Period Tracker keeps a local-first copy; flush pending edits before
      // serialising the user's own cycle and daily-log records. A rules or
      // offline failure is reported without stopping the other services.
      final periodRepository = FirestorePeriodRepository(
        userId: user.uid,
        email: user.email ?? '',
        firestore: _firestore,
      );
      try {
        await periodRepository.retryPending();
      } catch (_) {
        // A pending sync failure must not prevent backing up what is already
        // stored in Firestore.
      }
      var periodReadable = true;
      List<Map<String, Object?>> periodCycles = const [];
      List<Map<String, Object?>> periodLogs = const [];
      try {
        periodCycles = await records('periodCycles');
        periodLogs = await records('periodLogs');
      } catch (error) {
        periodReadable = false;
        failed.add('$servicePeriod: $error');
      }
      Map<String, Object?>? periodSettings;
      try {
        final settings = await _firestore
            .collection(FirestoreCollections.periodSettings)
            .where('ownerUid', isEqualTo: user.uid)
            .limit(1)
            .get(const GetOptions(source: Source.serverAndCache));
        if (settings.docs.isNotEmpty) {
          final data = settings.docs.first.data();
          if (data['ownerUid'] == user.uid) {
            periodSettings = _jsonSafe(data);
          }
        }
      } catch (_) {
        // Settings are optional; cycle and log records still restore.
      }
      if (periodReadable) {
        await uploadService(
          service: servicePeriod,
          payload: payloadFor(
            servicePeriod,
            periodCycles,
            extra: {
              'cycleRecords': periodCycles,
              'logRecords': periodLogs,
              'settingsRecord': periodSettings,
              'privacy': 'Health data stays in the user-owned Drive backup.',
            },
          ),
          sourceReference: 'Firestore/periodCycles',
        );
      }

      // Orbit Pulse is local-first too. Flush any widget check-ins and pending
      // edits before reading the user's habits, goals and daily logs.
      final pulseRepository = FirestorePulseRepository(
        userId: user.uid,
        email: user.email ?? '',
        firestore: _firestore,
      );
      try {
        await PulseWidgetSyncService.mergePending(pulseRepository);
        await pulseRepository.retryPending();
      } catch (_) {
        // Offline or rules failures must not stop the other service folders.
      }
      var pulseReadable = true;
      List<Map<String, Object?>> pulseHabits = const [];
      List<Map<String, Object?>> pulseGoals = const [];
      List<Map<String, Object?>> pulseLogs = const [];
      try {
        // Pulse documents are stored as `<uid>_<recordId>`. The shared record
        // reader replaces `id` with the document id, so restore the logical id
        // here. Without this a restore would clone every habit and goal.
        List<Map<String, Object?>> restoreIds(List<Map<String, Object?>> rows) {
          final prefix = '${user.uid}_';
          return rows
              .map((row) {
                final rawId = row['id']?.toString() ?? '';
                if (!rawId.startsWith(prefix)) return row;
                return {...row, 'id': rawId.substring(prefix.length)};
              })
              .toList(growable: false);
        }

        pulseHabits = restoreIds(await records('pulseHabits'));
        pulseGoals = restoreIds(await records('pulseGoals'));
        pulseLogs = await records('pulseLogs');
      } catch (error) {
        pulseReadable = false;
        failed.add('$servicePulse: $error');
      }
      Map<String, Object?>? pulseSettings;
      try {
        final settings = await _firestore
            .collection(FirestoreCollections.pulseSettings)
            .doc(user.uid)
            .get(const GetOptions(source: Source.serverAndCache));
        final data = settings.data();
        if (data != null && data['ownerUid'] == user.uid) {
          pulseSettings = _jsonSafe(data);
        }
      } catch (_) {
        // Settings are optional; the records still restore.
      }
      if (pulseReadable) {
        await uploadService(
          service: servicePulse,
          payload: payloadFor(
            servicePulse,
            pulseHabits,
            extra: {
              'habitRecords': pulseHabits,
              'goalRecords': pulseGoals,
              'logRecords': pulseLogs,
              'settingsRecord': pulseSettings,
            },
          ),
          sourceReference: 'Firestore/pulseHabits',
        );
      }

      final passwords = await records('vault');
      await uploadService(
        service: servicePassword,
        payload: payloadFor(servicePassword, passwords),
        sourceReference: 'Firestore/vault',
      );

      final geoService = GeoScrapbookService(user: user);
      // Device-local geo media that could not reach Drive during import is
      // uploaded now, before the metadata snapshot is captured.
      try {
        await geoService.uploadPendingMedia();
      } catch (_) {
        // Pending media stays local and is retried on the next backup.
      }
      final memories = await geoService.backupMemories();
      final collections = await geoService.backupCollections();
      await uploadService(
        service: serviceGeo,
        payload: payloadFor(
          serviceGeo,
          memories,
          extra: {'collectionRecords': collections},
        ),
        sourceReference: 'device/geoMemories',
      );

      // Polaroid photos are written to the device gallery by design. The
      // service folder records where they live so a future change can add
      // direct media uploads without changing the backup layout.
      await uploadService(
        service: servicePolaroid,
        payload: payloadFor(
          servicePolaroid,
          const [],
          extra: {'storage': 'device-gallery', 'cloudMedia': false},
        ),
        sourceReference: 'device-gallery',
      );

      onProgress?.call('Writing the backup manifest…');
      Directory? temporary;
      try {
        temporary = await Directory.systemTemp.createTemp('orbit_manifest_');
        final manifest = File('${temporary.path}/orbit_backup_manifest.json');
        await manifest.writeAsString(
          const JsonEncoder.withIndent('  ').convert({
            'app': 'Orbit Vault',
            'ownerUid': user.uid,
            'ownerEmail': user.email ?? '',
            'version': layout.versionName,
            'createdAt': DateTime.now().toUtc().toIso8601String(),
            'reusedExistingVersion': layout.reused,
            'services': layout.folders.keys.toList(),
          }),
          flush: true,
        );
        final manifestResult = await drive.uploadFile(
          folderId: layout.versionFolderId,
          fileName: 'orbit_backup_manifest.json',
          filePath: manifest.path,
          mimeType: 'application/json',
          serviceName: 'Orbit',
          appKey: 'backup-manifest/${layout.versionName}',
        );
        uploaded++;
        index.add({
          'service': 'Orbit',
          'fileId': manifestResult.id,
          'fileName': manifestResult.name,
          'fileType': 'application/json',
          'createdAt': DateTime.now().toUtc().toIso8601String(),
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
          'backupVersion': layout.versionName,
          'sourceReference': 'backup-manifest',
          'folderId': manifestResult.folderId,
        });
      } catch (error) {
        failed.add('Manifest: $error');
      } finally {
        if (temporary != null) {
          try {
            if (await temporary.exists()) {
              await temporary.delete(recursive: true);
            }
          } catch (_) {
            // Best effort.
          }
        }
      }

      // A single index makes every uploaded file discoverable with the shared
      // metadata shape: service, file ID, name, type, timestamps, version and
      // original application reference.
      onProgress?.call('Writing the backup index…');
      Directory? indexDirectory;
      try {
        indexDirectory = await Directory.systemTemp.createTemp('orbit_index_');
        final indexFile = File(
          '${indexDirectory.path}/orbit_backup_index.json',
        );
        await indexFile.writeAsString(
          const JsonEncoder.withIndent('  ').convert({
            'app': 'Orbit Vault',
            'ownerUid': user.uid,
            'backupVersion': layout.versionName,
            'generatedAt': DateTime.now().toUtc().toIso8601String(),
            'files': index,
          }),
          flush: true,
        );
        await drive.uploadFile(
          folderId: layout.versionFolderId,
          fileName: 'orbit_backup_index.json',
          filePath: indexFile.path,
          mimeType: 'application/json',
          serviceName: 'Orbit',
          appKey: 'backup-index/${layout.versionName}',
        );
        uploaded++;
      } catch (error) {
        failed.add('Backup index: $error');
      } finally {
        if (indexDirectory != null) {
          try {
            if (await indexDirectory.exists()) {
              await indexDirectory.delete(recursive: true);
            }
          } catch (_) {
            // Best effort.
          }
        }
      }
    } catch (error) {
      failed.add('Backup metadata: $error');
    }

    // Legacy media migration runs after metadata so a media problem cannot
    // prevent the written backup from being recorded.
    var migratedLegacy = 0;
    var migrationFailures = <String>[];
    try {
      onProgress?.call('Migrating legacy Geo-Scrapbook media…');
      final migration = await GeoScrapbookService(user: user)
          .migrateLegacyMedia(
            onProgress: (done, total) {
              onProgress?.call(
                'Migrating older photos and videos · $done / $total',
              );
            },
          );
      migratedLegacy = migration.migrated;
      migrationFailures = migration.failed;
    } catch (error) {
      migrationFailures = ['$error'];
    }

    if (failed.isEmpty) {
      await drive.recordBackup(versionName: layout.versionName);
    }
    onProgress?.call('Backup finished.');
    return DriveBackupResult(
      layout: layout,
      uploadedFiles: uploaded,
      failed: failed,
      migratedLegacyMedia: migratedLegacy,
      legacyMigrationFailures: migrationFailures,
    );
  }

  /// Restores only the Period Tracker folder from the active Drive backup.
  /// Records are merged by start date and log date, so repeating a restore
  /// never creates duplicates.
  Future<PeriodRestoreSummary> restorePeriodTracker({
    required User user,
  }) async {
    final drive = GoogleDriveService(uid: user.uid);
    var layout = await drive.ensureActiveLayout();
    var folderId = layout.folderId(servicePeriod);
    if (folderId == null || folderId.isEmpty) {
      layout = await drive.prepareBackup(mergeLatest: true);
      folderId = layout.folderId(servicePeriod);
    }
    if (folderId == null || folderId.isEmpty) {
      throw const GoogleDriveException(
        'The active Drive backup does not contain a Period Tracker folder.',
      );
    }
    final files = await drive.listFolderFiles(folderId);
    final candidates = files
        .where((file) => !file.isFolder && file.name == 'backup_metadata.json')
        .toList(growable: false);
    if (candidates.isEmpty) {
      throw const GoogleDriveException(
        'No Period Tracker backup metadata was found in the active version.',
      );
    }
    candidates.sort((a, b) {
      final left = a.modifiedTime;
      final right = b.modifiedTime;
      if (left == null && right == null) return 0;
      if (left == null) return -1;
      if (right == null) return 1;
      return left.compareTo(right);
    });
    final latest = candidates.last;
    final path = await drive.downloadFile(
      fileId: latest.id,
      fileName: latest.name,
      forceRefresh: true,
    );
    final raw = await File(path).readAsString();
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException(
        'The Period Tracker backup file is not valid JSON.',
      );
    }
    final payload = <String, dynamic>{};
    for (final entry in decoded.entries) {
      payload[entry.key.toString()] = entry.value;
    }
    final repository = FirestorePeriodRepository(
      userId: user.uid,
      email: user.email ?? '',
      firestore: _firestore,
    );
    return repository.applyBackupPayload(payload);
  }

  /// Restores only the Orbit Pulse folder from the active Drive backup.
  /// Habits, goals and check-ins are merged by id/date, so repeating a restore
  /// never creates duplicates.
  Future<PulseRestoreSummary> restoreOrbitPulse({required User user}) async {
    final drive = GoogleDriveService(uid: user.uid);
    var layout = await drive.ensureActiveLayout();
    var folderId = layout.folderId(servicePulse);
    if (folderId == null || folderId.isEmpty) {
      layout = await drive.prepareBackup(mergeLatest: true);
      folderId = layout.folderId(servicePulse);
    }
    if (folderId == null || folderId.isEmpty) {
      throw const GoogleDriveException(
        'The active Drive backup does not contain an Orbit Pulse folder.',
      );
    }
    final files = await drive.listFolderFiles(folderId);
    final candidates = files
        .where((file) => !file.isFolder && file.name == 'backup_metadata.json')
        .toList(growable: false);
    if (candidates.isEmpty) {
      throw const GoogleDriveException(
        'No Orbit Pulse backup metadata was found in the active version.',
      );
    }
    candidates.sort((a, b) {
      final left = a.modifiedTime;
      final right = b.modifiedTime;
      if (left == null && right == null) return 0;
      if (left == null) return -1;
      if (right == null) return 1;
      return left.compareTo(right);
    });
    final latest = candidates.last;
    final path = await drive.downloadFile(
      fileId: latest.id,
      fileName: latest.name,
      forceRefresh: true,
    );
    final raw = await File(path).readAsString();
    final decoded = jsonDecode(raw);
    if (decoded is! Map) {
      throw const FormatException(
        'The Orbit Pulse backup file is not valid JSON.',
      );
    }
    final payload = <String, dynamic>{};
    for (final entry in decoded.entries) {
      payload[entry.key.toString()] = entry.value;
    }
    final repository = FirestorePulseRepository(
      userId: user.uid,
      email: user.email ?? '',
      firestore: _firestore,
    );
    return repository.applyBackupPayload(payload);
  }

  static Map<String, Object?> _jsonSafe(Map<String, Object?> input) {
    final output = <String, Object?>{};
    for (final entry in input.entries) {
      output[entry.key] = _jsonValue(entry.value);
    }
    return output;
  }

  static Object? _jsonValue(Object? value) {
    if (value == null || value is num || value is bool || value is String) {
      return value;
    }
    if (value is Timestamp) return value.toDate().toUtc().toIso8601String();
    if (value is DateTime) return value.toUtc().toIso8601String();
    if (value is GeoPoint) {
      return {'latitude': value.latitude, 'longitude': value.longitude};
    }
    if (value is DocumentReference) return value.path;
    if (value is Blob) return base64Encode(value.bytes);
    if (value is Map) {
      return value.map<String, Object?>(
        (key, item) => MapEntry('$key', _jsonValue(item)),
      );
    }
    if (value is Iterable) return value.map(_jsonValue).toList(growable: false);
    return value.toString();
  }
}
