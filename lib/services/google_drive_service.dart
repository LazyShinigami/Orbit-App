import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Thrown when Google Drive cannot complete a request.
class GoogleDriveException implements Exception {
  const GoogleDriveException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The stored Drive grant is missing, revoked or expired.
class GoogleDriveAuthException extends GoogleDriveException {
  const GoogleDriveAuthException(super.message);
}

class DriveBackupVersion {
  const DriveBackupVersion({
    required this.id,
    required this.name,
    this.modifiedTime,
    this.createdTime,
  });

  final String id;
  final String name;
  final DateTime? modifiedTime;
  final DateTime? createdTime;

  String get label => name;

  factory DriveBackupVersion.fromMap(Map<dynamic, dynamic> map) =>
      DriveBackupVersion(
        id: (map['id'] as String?) ?? '',
        name: (map['name'] as String?) ?? 'backup_v0',
        modifiedTime: DateTime.tryParse((map['modifiedTime'] as String?) ?? ''),
        createdTime: DateTime.tryParse((map['createdTime'] as String?) ?? ''),
      );

  Map<String, dynamic> toMap() => {
    'id': id,
    'name': name,
    'modifiedTime': modifiedTime?.toIso8601String(),
    'createdTime': createdTime?.toIso8601String(),
  };
}

class DriveBackupLayout {
  const DriveBackupLayout({
    required this.rootFolderId,
    required this.versionFolderId,
    required this.versionName,
    required this.reused,
    required this.folders,
    required this.versions,
  });

  final String rootFolderId;
  final String versionFolderId;
  final String versionName;
  final bool reused;
  final Map<String, String> folders;
  final List<DriveBackupVersion> versions;

  String? folderId(String serviceName) => folders[serviceName];

  factory DriveBackupLayout.fromMap(Map<dynamic, dynamic> map) {
    final rawFolders = map['folders'];
    final folders = <String, String>{};
    if (rawFolders is Map) {
      for (final entry in rawFolders.entries) {
        if (entry.key is String && entry.value is String) {
          folders[entry.key as String] = entry.value as String;
        }
      }
    }
    final rawVersions = map['versions'];
    final versions = <DriveBackupVersion>[];
    if (rawVersions is List) {
      for (final item in rawVersions) {
        if (item is Map) versions.add(DriveBackupVersion.fromMap(item));
      }
    }
    return DriveBackupLayout(
      rootFolderId: (map['rootFolderId'] as String?) ?? '',
      versionFolderId: (map['versionFolderId'] as String?) ?? '',
      versionName: (map['versionName'] as String?) ?? 'backup_v0',
      reused: (map['reused'] as bool?) ?? false,
      folders: folders,
      versions: versions,
    );
  }

  Map<String, dynamic> toMap() => {
    'rootFolderId': rootFolderId,
    'versionFolderId': versionFolderId,
    'versionName': versionName,
    'reused': reused,
    'folders': folders,
    'versions': versions.map((version) => version.toMap()).toList(),
  };
}

class DriveConnection {
  const DriveConnection({
    required this.connected,
    this.email = '',
    this.displayName = '',
    this.photoUrl = '',
    this.versionName = '',
    this.lastBackupAt,
    this.expired = false,
  });

  final bool connected;
  final String email;
  final String displayName;
  final String photoUrl;
  final String versionName;
  final DateTime? lastBackupAt;
  final bool expired;

  DriveConnection copyWith({
    bool? connected,
    String? email,
    String? displayName,
    String? photoUrl,
    String? versionName,
    DateTime? lastBackupAt,
    bool? expired,
  }) => DriveConnection(
    connected: connected ?? this.connected,
    email: email ?? this.email,
    displayName: displayName ?? this.displayName,
    photoUrl: photoUrl ?? this.photoUrl,
    versionName: versionName ?? this.versionName,
    lastBackupAt: lastBackupAt ?? this.lastBackupAt,
    expired: expired ?? this.expired,
  );
}

class DriveUploadedFile {
  const DriveUploadedFile({
    required this.id,
    required this.name,
    required this.webViewLink,
    required this.folderId,
    this.modifiedTime,
  });

  final String id;
  final String name;
  final String webViewLink;
  final String folderId;
  final DateTime? modifiedTime;

  factory DriveUploadedFile.fromMap(Map<dynamic, dynamic> map) =>
      DriveUploadedFile(
        id: (map['id'] as String?) ?? '',
        name: (map['name'] as String?) ?? '',
        webViewLink: (map['webViewLink'] as String?) ?? '',
        folderId: (map['folderId'] as String?) ?? '',
        modifiedTime: DateTime.tryParse((map['modifiedTime'] as String?) ?? ''),
      );
}

class DriveFileEntry {
  const DriveFileEntry({
    required this.id,
    required this.name,
    required this.mimeType,
    required this.size,
    this.modifiedTime,
    this.webViewLink = '',
  });

  final String id;
  final String name;
  final String mimeType;
  final int size;
  final DateTime? modifiedTime;
  final String webViewLink;

  bool get isFolder => mimeType == 'application/vnd.google-apps.folder';

  factory DriveFileEntry.fromMap(Map<dynamic, dynamic> map) => DriveFileEntry(
    id: (map['id'] as String?) ?? '',
    name: (map['name'] as String?) ?? '',
    mimeType: (map['mimeType'] as String?) ?? '',
    size: (map['size'] as num?)?.toInt() ?? 0,
    modifiedTime: DateTime.tryParse((map['modifiedTime'] as String?) ?? ''),
    webViewLink: (map['webViewLink'] as String?) ?? '',
  );
}

class _CachedToken {
  const _CachedToken(this.value, this.fetchedAt);

  final String value;
  final DateTime fetchedAt;

  bool get fresh =>
      DateTime.now().difference(fetchedAt) < const Duration(minutes: 50);
}

/// Central Google Drive gateway shared by every Orbit microservice.
///
/// Only Drive file and folder IDs are kept locally; OAuth access tokens are
/// held in memory and are never written to disk, Firestore or logs. Google
/// Play services caches the user's grant so a connected account can be reused
/// after a restart without a second consent screen.
class GoogleDriveService {
  GoogleDriveService({required this.uid});

  static const _channel = MethodChannel('com.orbitvault.app/backup-toolkit');
  static const _prefsPrefix = 'orbit_google_drive_v1_';
  static final Map<String, _CachedToken> _tokens = {};
  static final Map<String, String> _downloadCache = {};

  final String uid;

  String get _prefsKey => '$_prefsPrefix$uid';

  Future<Map<String, dynamic>> _readState() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefsKey);
    if (raw == null || raw.isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map
          ? Map<String, dynamic>.from(decoded)
          : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  Future<void> _writeState(Map<String, dynamic> state) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefsKey, jsonEncode(state));
  }

  Future<DriveConnection> loadConnection() async {
    final state = await _readState();
    final active = state['activeLayout'];
    String versionName = (state['versionName'] as String?) ?? '';
    if (versionName.isEmpty && active is Map) {
      versionName = (active['versionName'] as String?) ?? '';
    }
    return DriveConnection(
      connected: (state['connected'] as bool?) ?? false,
      email: (state['email'] as String?) ?? '',
      displayName: (state['displayName'] as String?) ?? '',
      photoUrl: (state['photoUrl'] as String?) ?? '',
      versionName: versionName,
      lastBackupAt: DateTime.tryParse((state['lastBackupAt'] as String?) ?? ''),
      expired: (state['expired'] as bool?) ?? false,
    );
  }

  /// Runs the Google authorization flow and stores the non-secret account
  /// details so the UI can show the connection after a restart.
  Future<DriveConnection> connect() async {
    final token = await _fetchToken();
    if (token == null || token.isEmpty) {
      throw const GoogleDriveAuthException(
        'Google Drive permission was not granted. Nothing was changed.',
      );
    }
    final account = await _channel.invokeMapMethod<String, dynamic>(
      'getDriveAccount',
      {'accessToken': token},
    );
    final user = (account?['user'] as Map?) ?? const {};
    final state = await _readState();
    final connection = DriveConnection(
      connected: true,
      email:
          (user['emailAddress'] as String?) ??
          (state['email'] as String?) ??
          '',
      displayName:
          (user['displayName'] as String?) ??
          (state['displayName'] as String?) ??
          '',
      photoUrl:
          (user['photoLink'] as String?) ??
          (state['photoUrl'] as String?) ??
          '',
      versionName: (state['versionName'] as String?) ?? '',
      lastBackupAt: DateTime.tryParse((state['lastBackupAt'] as String?) ?? ''),
      expired: false,
    );
    await _writeState({
      ...state,
      'connected': true,
      'email': connection.email,
      'displayName': connection.displayName,
      'photoUrl': connection.photoUrl,
      'expired': false,
      'connectedAt': DateTime.now().toIso8601String(),
    });
    return connection;
  }

  /// Disconnecting only forgets the local grant state. Existing Drive backups
  /// are never deleted.
  Future<void> disconnect() async {
    _tokens.remove(uid);
    final state = await _readState();
    await _writeState({
      ...state,
      'connected': false,
      'expired': false,
      'email': '',
      'displayName': '',
      'photoUrl': '',
    });
  }

  /// Confirms the stored grant still works. Returns the updated connection.
  Future<DriveConnection> verify() async {
    try {
      await accessToken(forceRefresh: true, interactive: false);
      final current = await loadConnection();
      final state = await _readState();
      await _writeState({...state, 'expired': false, 'connected': true});
      return current.copyWith(connected: true, expired: false);
    } on GoogleDriveAuthException {
      await markExpired();
      final current = await loadConnection();
      return current.copyWith(expired: true);
    }
  }

  Future<void> markExpired() async {
    _tokens.remove(uid);
    final state = await _readState();
    await _writeState({...state, 'expired': true});
  }

  Future<String?> _fetchToken({bool interactive = true}) async {
    try {
      final token = await _channel.invokeMethod<String>('getDriveAccessToken');
      if (token == null || token.isEmpty) {
        if (interactive) {
          throw const GoogleDriveAuthException(
            'Google Drive authorization was cancelled.',
          );
        }
        return null;
      }
      _tokens[uid] = _CachedToken(token, DateTime.now());
      return token;
    } on PlatformException catch (error) {
      throw GoogleDriveAuthException(
        error.message ?? 'Google Drive authorization could not be completed.',
      );
    } on MissingPluginException {
      throw const GoogleDriveException(
        'Google Drive is only available in the Android app.',
      );
    }
  }

  Future<String> accessToken({
    bool forceRefresh = false,
    bool interactive = true,
  }) async {
    final cached = _tokens[uid];
    if (!forceRefresh && cached != null && cached.fresh) return cached.value;
    final token = await _fetchToken(interactive: interactive);
    if (token == null || token.isEmpty) {
      throw const GoogleDriveAuthException(
        'Reconnect Google Drive before continuing.',
      );
    }
    return token;
  }

  Future<T> _request<T>(
    String method,
    Map<String, dynamic> arguments,
    T Function(Map<dynamic, dynamic> map) parse,
  ) async {
    final token = await accessToken();
    try {
      final result = await _channel.invokeMapMethod<dynamic, dynamic>(method, {
        ...arguments,
        'accessToken': token,
      });
      if (result == null) {
        throw const GoogleDriveException('Google Drive returned no data.');
      }
      return parse(result);
    } on PlatformException catch (error) {
      if (error.code == 'drive_auth_expired') {
        await markExpired();
        throw const GoogleDriveAuthException(
          'Google Drive access expired. Reconnect the account and try again.',
        );
      }
      throw GoogleDriveException(
        error.message ?? 'Google Drive could not complete this request.',
      );
    } on MissingPluginException {
      throw const GoogleDriveException(
        'Google Drive is only available in the Android app.',
      );
    }
  }

  Future<List<DriveBackupVersion>> inspectVersions() async {
    final versions = await _request('inspectBackupRoot', const {}, (map) {
      final raw = map['versions'];
      final found = <DriveBackupVersion>[];
      if (raw is List) {
        for (final item in raw) {
          if (item is Map) found.add(DriveBackupVersion.fromMap(item));
        }
      }
      return found;
    });
    if (versions.isNotEmpty) {
      final state = await _readState();
      final stored = (state['versionName'] as String?) ?? '';
      if (stored.isEmpty) {
        await _writeState({...state, 'versionName': versions.last.name});
      }
    }
    return versions;
  }

  Future<List<DriveFileEntry>> listFolderFiles(String folderId) async {
    if (folderId.isEmpty) return const [];
    final token = await accessToken();
    try {
      final rows = await _channel.invokeListMethod<dynamic>('listBackupFiles', {
        'accessToken': token,
        'folderId': folderId,
      });
      return (rows ?? const [])
          .whereType<Map>()
          .map(DriveFileEntry.fromMap)
          .where((entry) => entry.id.isNotEmpty)
          .toList(growable: false);
    } on PlatformException catch (error) {
      if (error.code == 'drive_auth_expired') {
        await markExpired();
        throw const GoogleDriveAuthException(
          'Google Drive access expired. Reconnect the account and try again.',
        );
      }
      throw GoogleDriveException(
        error.message ?? 'The Drive backup folder could not be listed.',
      );
    }
  }

  Future<DriveBackupLayout> prepareBackup({required bool mergeLatest}) async {
    final token = await accessToken();
    try {
      final result = await _channel.invokeMapMethod<dynamic, dynamic>(
        'prepareBackupVersion',
        {'accessToken': token, 'mergeLatest': mergeLatest},
      );
      if (result == null) {
        throw const GoogleDriveException(
          'Google Drive did not return a backup folder.',
        );
      }
      final layout = DriveBackupLayout.fromMap(result);
      await _rememberLayout(layout);
      return layout;
    } on PlatformException catch (error) {
      if (error.code == 'drive_auth_expired') {
        await markExpired();
        throw const GoogleDriveAuthException(
          'Google Drive access expired. Reconnect the account and try again.',
        );
      }
      throw GoogleDriveException(
        error.message ?? 'The Drive backup folder could not be prepared.',
      );
    }
  }

  /// Used by media uploads. It reuses the active version, otherwise the most
  /// recently modified existing version, otherwise it creates `backup_v0`.
  /// Full backups always ask the user before choosing a version.
  Future<DriveBackupLayout> ensureActiveLayout() async {
    final state = await _readState();
    if ((state['connected'] as bool?) != true) {
      throw const GoogleDriveAuthException(
        'Connect Google Drive in Settings → Google Drive before uploading media.',
      );
    }
    final raw = state['activeLayout'];
    if (raw is Map) {
      final layout = DriveBackupLayout.fromMap(raw);
      if (layout.versionFolderId.isNotEmpty && layout.folders.isNotEmpty) {
        return layout;
      }
    }
    final versions = await inspectVersions();
    return prepareBackup(mergeLatest: versions.isNotEmpty);
  }

  Future<void> _rememberLayout(DriveBackupLayout layout) async {
    final state = await _readState();
    await _writeState({
      ...state,
      'versionName': layout.versionName,
      'versionFolderId': layout.versionFolderId,
      'rootFolderId': layout.rootFolderId,
      'activeLayout': layout.toMap(),
      'layoutUpdatedAt': DateTime.now().toIso8601String(),
    });
  }

  Future<DriveUploadedFile> uploadFile({
    required String folderId,
    required String fileName,
    required String filePath,
    required String mimeType,
    required String serviceName,
    required String appKey,
  }) async {
    final source = filePath.startsWith('content://')
        ? filePath
        : Uri.file(filePath).toString();
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      final token = await accessToken();
      try {
        final result = await _channel
            .invokeMapMethod<dynamic, dynamic>('uploadBackupContent', {
              'accessToken': token,
              'sourceUri': source,
              'folderId': folderId,
              'targetName': fileName,
              'mimeType': mimeType,
              'serviceName': serviceName,
              'appKey': appKey,
            });
        if (result == null) {
          throw const GoogleDriveException(
            'Google Drive did not confirm the uploaded file.',
          );
        }
        final file = DriveUploadedFile.fromMap(result);
        if (file.id.isEmpty) {
          throw const GoogleDriveException(
            'Google Drive did not confirm the uploaded file.',
          );
        }
        return file;
      } on PlatformException catch (error) {
        if (error.code == 'drive_auth_expired') {
          await markExpired();
          throw const GoogleDriveAuthException(
            'Google Drive access expired. Reconnect the account and try again.',
          );
        }
        lastError = GoogleDriveException(
          error.message ?? 'The file could not be uploaded to Google Drive.',
        );
      } on GoogleDriveException catch (error) {
        lastError = error;
      }
      if (attempt < 2) {
        await Future<void>.delayed(Duration(milliseconds: 600 * (attempt + 1)));
      }
    }
    throw lastError is GoogleDriveException
        ? lastError
        : const GoogleDriveException(
            'The file could not be uploaded to Google Drive.',
          );
  }

  Future<DriveUploadedFile> uploadBytes({
    required String folderId,
    required String fileName,
    required List<int> bytes,
    required String mimeType,
    required String serviceName,
    required String appKey,
  }) async {
    final directory = await Directory.systemTemp.createTemp('orbit_drive_');
    final file = File('${directory.path}/$fileName');
    try {
      await file.writeAsBytes(bytes, flush: true);
      return await uploadFile(
        folderId: folderId,
        fileName: fileName,
        filePath: file.path,
        mimeType: mimeType,
        serviceName: serviceName,
        appKey: appKey,
      );
    } finally {
      try {
        if (await directory.exists()) await directory.delete(recursive: true);
      } catch (_) {
        // Temporary files are best-effort cleanup.
      }
    }
  }

  /// Downloads a Drive file into the app cache and returns its local path.
  /// Widgets never receive access tokens or public sharing links.
  Future<String> downloadFile({
    required String fileId,
    required String fileName,
    bool forceRefresh = false,
  }) async {
    final cacheKey = '$uid:$fileId';
    final cached = _downloadCache[cacheKey];
    if (!forceRefresh && cached != null) {
      final file = File(cached);
      if (await file.exists() && await file.length() > 0) return cached;
    }
    final path = await _download(fileId: fileId, fileName: fileName);
    _downloadCache[cacheKey] = path;
    return path;
  }

  Future<String> _download({
    required String fileId,
    required String fileName,
  }) async {
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      final token = await accessToken();
      try {
        final path = await _channel.invokeMethod<String>(
          'downloadDriveContent',
          {'accessToken': token, 'fileId': fileId, 'targetName': fileName},
        );
        if (path == null || path.isEmpty) {
          throw const GoogleDriveException(
            'Google Drive did not return the file content.',
          );
        }
        return path;
      } on PlatformException catch (error) {
        if (error.code == 'drive_auth_expired') {
          await markExpired();
          throw const GoogleDriveAuthException(
            'Google Drive access expired. Reconnect the account and try again.',
          );
        }
        lastError = GoogleDriveException(
          error.message ?? 'The Drive file could not be downloaded.',
        );
      } on GoogleDriveException catch (error) {
        lastError = error;
      }
      if (attempt < 2) {
        await Future<void>.delayed(Duration(milliseconds: 600 * (attempt + 1)));
      }
    }
    throw lastError is GoogleDriveException
        ? lastError
        : const GoogleDriveException('The Drive file could not be downloaded.');
  }

  Future<void> trashFile(String fileId) async {
    if (fileId.isEmpty) return;
    final token = await accessToken();
    try {
      await _channel.invokeMethod<bool>('trashDriveFile', {
        'accessToken': token,
        'fileId': fileId,
      });
    } on PlatformException catch (error) {
      if (error.code == 'drive_auth_expired') {
        await markExpired();
        throw const GoogleDriveAuthException(
          'Google Drive access expired. Reconnect the account and try again.',
        );
      }
      throw GoogleDriveException(
        error.message ?? 'The Drive file could not be moved to the trash.',
      );
    }
    _downloadCache.remove('$uid:$fileId');
  }

  Future<void> recordBackup({required String versionName}) async {
    final state = await _readState();
    await _writeState({
      ...state,
      'versionName': versionName,
      'lastBackupAt': DateTime.now().toIso8601String(),
      'connected': true,
      'expired': false,
    });
  }
}
