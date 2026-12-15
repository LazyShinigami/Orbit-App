import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';

import '../core/constants/firestore_collections.dart';

/// Device folders are granted through Android's Storage Access Framework.
/// Only file metadata is kept in Firestore; file bytes go directly to Drive.
class BackupToolkitService {
  static const _channel = MethodChannel('com.orbitvault.app/backup-toolkit');
  static String? _cachedDriveToken;
  static DateTime? _tokenFetchedAt;

  final FirebaseFirestore _firestore;

  BackupToolkitService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  Future<Map<String, dynamic>> getConfig() async => Map<String, dynamic>.from(
    await _channel.invokeMapMethod<String, dynamic>('getConfig') ?? const {},
  );

  Future<Map<String, dynamic>?> pickWatchFolder() async =>
      _map(await _channel.invokeMapMethod<String, dynamic>('pickWatchFolder'));

  Future<Map<String, dynamic>?> pickDriveFolder({String? folderId}) async {
    final selected = _map(
      await _channel.invokeMapMethod<String, dynamic>(
        'pickDriveFolder',
        folderId == null ? null : {'folderId': folderId},
      ),
    );
    if (selected == null) return null;
    final token = selected.remove('accessToken') as String?;
    if (token != null && token.isNotEmpty) {
      _cachedDriveToken = token;
      _tokenFetchedAt = DateTime.now();
    }
    return selected;
  }

  Future<String> _accessToken() async {
    final fetchedAt = _tokenFetchedAt;
    if (_cachedDriveToken != null &&
        fetchedAt != null &&
        DateTime.now().difference(fetchedAt) < const Duration(minutes: 50)) {
      return _cachedDriveToken!;
    }
    final token = await _channel.invokeMethod<String>('getDriveAccessToken');
    if (token == null || token.isEmpty) {
      throw PlatformException(
        code: 'drive_auth_missing',
        message: 'Reconnect Google Drive before backing up.',
      );
    }
    _cachedDriveToken = token;
    _tokenFetchedAt = DateTime.now();
    return token;
  }

  Future<Map<String, dynamic>> saveDriveDestination(
    Map<String, dynamic> folder,
  ) async => Map<String, dynamic>.from(
    await _channel.invokeMapMethod<String, dynamic>('saveDriveDestination', {
          'folder': folder,
        }) ??
        const {},
  );

  Future<Map<String, dynamic>> removeWatchFolder(String uri) async =>
      Map<String, dynamic>.from(
        await _channel.invokeMapMethod<String, dynamic>('removeWatchFolder', {
              'uri': uri,
            }) ??
            const {},
      );

  Future<List<Map<String, dynamic>>> scanFolder(
    Map<String, dynamic> folder,
  ) async {
    final result = await _channel.invokeListMethod<Object?>('listFiles', {
      'folder': folder,
    });
    return (result ?? const [])
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> findNewFiles({
    required String uid,
    required List<Map<String, dynamic>> folders,
    required String destinationId,
  }) async {
    final manifest = _firestore
        .collection(FirestoreCollections.backupLogs)
        .doc(uid)
        .collection(FirestoreCollections.backupFiles);
    final candidates = <Map<String, dynamic>>[];
    final token = await _accessToken();
    final cloudFileIds =
        await _channel.invokeListMethod<String>('listManagedDriveFileIds', {
          'destinationId': destinationId,
          'accessToken': token,
        }) ??
        const <String>[];
    for (final folder in folders) {
      final folderId = folder['folderId'];
      final saved = await manifest
          .where('sourceFolderId', isEqualTo: folderId)
          .get();
      final known = {for (final doc in saved.docs) doc.id: doc.data()};
      final files = await scanFolder(folder);
      for (final file in files) {
        final id = file['id'] as String;
        final signature = _signature(file);
        final savedEntry = known[id];
        final previousFileId = _driveFileId(savedEntry?['destinationUri']);
        final cloudCopyExists =
            previousFileId != null && cloudFileIds.contains(previousFileId);
        if (known[id]?['fingerprint'] != signature ||
            known[id]?['destinationName'] != file['displayName'] ||
            !cloudCopyExists) {
          candidates.add({
            ...file,
            'fingerprint': signature,
            'legacyDriveFileId': previousFileId,
          });
        }
      }
    }
    candidates.sort((a, b) {
      final folder = (a['folderName'] as String).compareTo(
        b['folderName'] as String,
      );
      return folder != 0
          ? folder
          : (a['relativePath'] as String).compareTo(
              b['relativePath'] as String,
            );
    });
    return candidates;
  }

  Future<void> uploadAndLog({
    required String uid,
    required String destinationId,
    required Map<String, dynamic> file,
  }) async {
    final id = file['id'] as String;
    final name = file['displayName'] as String;
    final manifest = _firestore
        .collection(FirestoreCollections.backupLogs)
        .doc(uid)
        .collection(FirestoreCollections.backupFiles);
    final token = await _accessToken();
    final driveUri = await _channel.invokeMethod<String>('uploadDriveFile', {
      'sourceUri': file['uri'],
      'destinationId': destinationId,
      'targetName': name,
      'mimeType': file['mimeType'],
      'sourceFolderId': file['folderId'],
      'sourceFolderName': file['folderName'],
      'relativePath': file['relativePath'],
      'sourceFileId': id,
      'legacyDriveFileId': file['legacyDriveFileId'],
      'accessToken': token,
    });
    if (driveUri == null || driveUri.isEmpty) {
      throw PlatformException(
        code: 'drive_upload_unconfirmed',
        message: 'Drive did not confirm the uploaded file.',
      );
    }
    // Write only after Drive confirms that the file stream closed successfully.
    await manifest.doc(id).set({
      'ownerUid': uid,
      'sourceFolderId': file['folderId'],
      'sourceFolderName': file['folderName'],
      'relativePath': file['relativePath'],
      'displayName': name,
      'mimeType': file['mimeType'],
      'size': file['size'],
      'lastModifiedMs': file['lastModifiedMs'],
      'fingerprint': file['fingerprint'],
      'destinationUri': driveUri,
      'destinationName': name,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  static String _signature(Map<String, dynamic> file) =>
      '${file['size']}:${file['lastModifiedMs']}:${file['mimeType']}';

  static String? _driveFileId(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return Uri.tryParse(value)?.queryParameters['id'];
  }

  static Map<String, dynamic>? _map(Map<String, dynamic>? map) =>
      map == null ? null : Map<String, dynamic>.from(map);
}
