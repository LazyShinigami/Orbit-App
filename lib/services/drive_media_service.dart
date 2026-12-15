import 'package:firebase_auth/firebase_auth.dart';

import 'google_drive_service.dart';

/// Resolves Google Drive media IDs to local cache files for widgets and
/// players. Access tokens never leave the native Drive bridge.
class DriveMediaService {
  DriveMediaService._();

  static final Map<String, Future<String>> _cache = {};

  static String _uid() => FirebaseAuth.instance.currentUser?.uid ?? '';

  static Future<String> localPath({
    required String fileId,
    String fileName = 'memory.jpg',
    String? uid,
  }) {
    if (fileId.isEmpty) return Future.value('');
    final owner = uid ?? _uid();
    final key = '$owner:$fileId';
    return _cache.putIfAbsent(
      key,
      () => GoogleDriveService(
        uid: owner,
      ).downloadFile(fileId: fileId, fileName: fileName),
    );
  }

  static void evict(String fileId, {String? uid}) {
    final owner = uid ?? _uid();
    _cache.remove('$owner:$fileId');
  }
}
