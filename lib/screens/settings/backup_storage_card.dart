import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../auth/auth_user_provider.dart';
import '../../services/backup_coordinator.dart';
import '../../services/geo_scrapbook_service.dart';
import '../../services/google_drive_service.dart';
import '../../theme/app_theme.dart';
import '../../widgets/drive_backup_dialog.dart';
import '../backup_toolkit_screen.dart';
import 'settings_common.dart';

/// The canonical Backup & Storage surface. All Drive connection, backup and
/// version inspection goes through here; other screens delegate to it.
class BackupStorageCard extends StatefulWidget {
  const BackupStorageCard({super.key});

  @override
  State<BackupStorageCard> createState() => _BackupStorageCardState();
}

class _BackupStorageCardState extends State<BackupStorageCard> {
  GoogleDriveService? _drive;
  DriveConnection? _connection;
  List<DriveBackupVersion> _versions = const [];
  bool _loading = true;
  bool _connecting = false;
  bool _disconnecting = false;
  bool _checking = false;
  bool _backingUp = false;
  bool _migrating = false;
  String _progress = '';
  String? _error;
  String? _result;

  @override
  void initState() {
    super.initState();
    final user = context.read<AuthUserProvider>().user;
    _drive = GoogleDriveService(uid: user.uid);
    _load();
  }

  Future<void> _load() async {
    final drive = _drive;
    if (drive == null) return;
    final connection = await drive.loadConnection();
    if (!mounted) return;
    setState(() {
      _connection = connection;
      _loading = false;
    });
    if (connection.connected && !connection.expired) {
      _refreshVersions(drive);
    }
  }

  Future<void> _refreshVersions(GoogleDriveService drive) async {
    try {
      final versions = await drive.inspectVersions();
      if (!mounted) return;
      setState(() {
        _versions = versions;
        final current = _connection;
        if (current != null &&
            current.versionName.isEmpty &&
            versions.isNotEmpty) {
          _connection = current.copyWith(versionName: versions.last.name);
        }
      });
    } catch (_) {
      // A silent failure keeps the cached connection visible.
    }
  }

  Future<void> _connect() async {
    final drive = _drive;
    if (drive == null || _connecting) return;
    setState(() {
      _connecting = true;
      _error = null;
      _result = null;
    });
    try {
      final connection = await drive.connect();
      final versions = await drive.inspectVersions();
      if (!mounted) return;
      setState(() {
        _connection = versions.isEmpty
            ? connection
            : connection.copyWith(versionName: versions.last.name);
        _versions = versions;
      });
    } on GoogleDriveException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _disconnect() async {
    final drive = _drive;
    if (drive == null || _disconnecting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: const Text('Disconnect Google Drive?'),
        content: const Text(
          'Orbit will forget the Google grant on this device. '
          'Existing backups in Google Drive are never deleted.',
          style: TextStyle(color: AppTheme.muted, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('CANCEL'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('DISCONNECT'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() {
      _disconnecting = true;
      _error = null;
      _result = null;
    });
    try {
      await drive.disconnect();
      final connection = await drive.loadConnection();
      if (!mounted) return;
      setState(() {
        _connection = connection;
        _versions = const [];
      });
    } finally {
      if (mounted) setState(() => _disconnecting = false);
    }
  }

  Future<void> _checkConnection() async {
    final drive = _drive;
    if (drive == null || _checking) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      final connection = await drive.verify();
      final versions = connection.connected
          ? await drive.inspectVersions()
          : <DriveBackupVersion>[];
      if (!mounted) return;
      setState(() {
        _connection = connection;
        _versions = versions;
      });
    } on GoogleDriveException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _backupNow() async {
    final drive = _drive;
    if (drive == null || _backingUp) return;
    final user = context.read<AuthUserProvider>().user;
    setState(() {
      _backingUp = true;
      _error = null;
      _result = null;
      _progress = 'Checking the Google Drive account…';
    });
    try {
      var connection = _connection ?? await drive.loadConnection();
      if (!connection.connected) {
        connection = await drive.connect();
      }
      final versions = await drive.inspectVersions();
      if (!mounted) return;
      bool mergeLatest;
      if (versions.isEmpty) {
        mergeLatest = false;
        setState(() => _versions = versions);
      } else {
        final choice = await askDriveBackupMode(context, versions);
        if (choice == null) {
          setState(() {
            _backingUp = false;
            _progress = '';
          });
          return;
        }
        mergeLatest = choice;
      }
      final run = await BackupCoordinator().run(
        user: user,
        mergeLatest: mergeLatest,
        onProgress: (message) {
          if (mounted) setState(() => _progress = message);
        },
      );
      final refreshed = await drive.loadConnection();
      if (!mounted) return;
      setState(() {
        _connection = refreshed;
        if (run.complete) {
          _result = run.summary;
        } else {
          final failures = <String>[];
          if (run.firestoreStage.isFailed) {
            failures.add(run.firestoreStage.message);
          }
          if (run.driveStage.isFailed) failures.add(run.driveStage.message);
          _error = [
            run.summary,
            if (failures.isNotEmpty) 'Needs attention: ${failures.join(' ')}',
          ].join('\n');
        }
        _progress = '';
      });
      _refreshVersions(drive);
    } on GoogleDriveAuthException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _connection = _connection?.copyWith(expired: true);
        });
      }
    } on GoogleDriveException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = 'Backup could not finish: $error');
    } finally {
      if (mounted) setState(() => _backingUp = false);
    }
  }

  Future<void> _migrateLegacyMedia() async {
    if (_migrating || _backingUp) return;
    final user = context.read<AuthUserProvider>().user;
    setState(() {
      _migrating = true;
      _error = null;
      _result = null;
      _progress = 'Looking for older Firebase Storage media…';
    });
    try {
      final result = await GeoScrapbookService(user: user).migrateLegacyMedia(
        onProgress: (done, total) {
          if (mounted) {
            setState(
              () => _progress = 'Migrating older media · $done / $total',
            );
          }
        },
      );
      final drive = _drive;
      if (!mounted) return;
      setState(() {
        _result = result.migrated == 0 && result.failed.isEmpty
            ? 'No legacy Firebase Storage media needed migration.'
            : 'Migrated ${result.migrated} older media item'
                  '${result.migrated == 1 ? '' : 's'} to Google Drive.'
                  '${result.failed.isNotEmpty ? ' ${result.failed.length} could not be migrated.' : ''}';
        if (result.failed.isNotEmpty) _error = result.failed.join('\n');
        _progress = '';
      });
      if (drive != null) _refreshVersions(drive);
    } catch (error) {
      if (mounted) setState(() => _error = 'Migration failed: $error');
    } finally {
      if (mounted) setState(() => _migrating = false);
    }
  }

  Future<void> _openToolkit() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const BackupToolkitScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final connection = _connection;
    return SettingsSectionCard(
      icon: Icons.cloud_sync_rounded,
      title: 'Backup & Storage',
      subtitle:
          'Google Drive account, dated backup versions, restore-safe metadata '
          'and the optional folder toolkit.',
      children: [
        _driveStatus(connection),
        if (_versions.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text(
            'BACKUP VERSIONS',
            style: TextStyle(
              color: AppTheme.muted,
              fontSize: 9,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.4,
            ),
          ),
          const SizedBox(height: 6),
          _versionsList(),
        ],
        if (_backingUp || _migrating || _progress.isNotEmpty) ...[
          const SizedBox(height: 12),
          const LinearProgressIndicator(minHeight: 4),
          const SizedBox(height: 7),
          Text(
            _progress,
            style: const TextStyle(color: AppTheme.muted, fontSize: 10.5),
          ),
        ],
        if (_result != null) ...[
          const SizedBox(height: 12),
          SettingsNotice(text: _result!, success: true),
        ],
        if (_error != null) ...[
          const SizedBox(height: 10),
          SettingsNotice(text: _error!, success: false),
        ],
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: _openToolkit,
          icon: const Icon(Icons.folder_copy_outlined, size: 17),
          label: const Text('OPEN BACKUP TOOLKIT'),
        ),
        const SizedBox(height: 8),
        const Text(
          'Orbit requests the minimum Google Drive scope. Access tokens are '
          'never stored in your notes, Firestore or app logs. Existing backup '
          'versions are never deleted; a new backup either merges into the '
          'latest version or starts a new numbered folder.',
          style: TextStyle(color: AppTheme.muted, fontSize: 10, height: 1.5),
        ),
      ],
    );
  }

  Widget _driveStatus(DriveConnection? connection) {
    final connected = connection?.connected ?? false;
    final expired = connection?.expired ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 19,
              backgroundColor: connected
                  ? const Color(0xFF254B40)
                  : AppTheme.surfaceRaised,
              child: Icon(
                connected ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
                color: connected ? const Color(0xFF9EE3A2) : AppTheme.muted,
                size: 19,
              ),
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    connected ? 'Connected' : 'Not connected',
                    style: const TextStyle(
                      color: AppTheme.ink,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    expired
                        ? 'Authorization expired · reconnect to continue'
                        : connected
                        ? (connection?.email.isNotEmpty == true
                              ? connection!.email
                              : 'Google account linked')
                        : 'Connect an account to back up media and service data.',
                    style: TextStyle(
                      color: expired ? const Color(0xFFFFB4A8) : AppTheme.muted,
                      fontSize: 10.5,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 13),
        SettingsInfoRow(
          label: 'Backup version',
          value: connection?.versionName.isNotEmpty == true
              ? connection!.versionName
              : 'Not created yet',
        ),
        SettingsInfoRow(
          label: 'Last successful backup',
          value: _lastBackupLabel(connection),
        ),
        const SizedBox(height: 12),
        if (!connected)
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _connecting ? null : _connect,
              icon: _connecting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.login_rounded, size: 18),
              label: Text(_connecting ? 'CONNECTING…' : 'CONNECT GOOGLE DRIVE'),
            ),
          )
        else ...[
          if (expired) ...[
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _connecting ? null : _connect,
                icon: _connecting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 18),
                label: Text(
                  _connecting ? 'RECONNECTING…' : 'RECONNECT GOOGLE DRIVE',
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _backingUp || _migrating ? null : _backupNow,
              icon: _backingUp
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.backup_rounded, size: 18),
              label: Text(_backingUp ? 'BACKING UP…' : 'BACK UP ALL TO DRIVE'),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: _checking ? null : _checkConnection,
                  child: Text(_checking ? 'CHECKING…' : 'CHECK ACCESS'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton(
                  onPressed: _disconnecting ? null : _disconnect,
                  child: Text(_disconnecting ? '…' : 'DISCONNECT'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          TextButton.icon(
            onPressed: _backingUp || _migrating ? null : _migrateLegacyMedia,
            icon: _migrating
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.move_to_inbox_rounded, size: 18),
            label: const Text('MIGRATE OLD FIREBASE MEDIA'),
          ),
        ],
      ],
    );
  }

  Widget _versionsList() {
    final sorted = [..._versions]
      ..sort((a, b) => _versionId(b.name).compareTo(_versionId(a.name)));
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: AppTheme.surfaceRaised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.line),
      ),
      child: Column(
        children: [
          for (final version in sorted)
            ListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              leading: const Icon(
                Icons.folder_copy_outlined,
                color: AppTheme.teal,
                size: 18,
              ),
              title: Text(
                version.name,
                style: const TextStyle(
                  color: AppTheme.ink,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                version.modifiedTime == null
                    ? 'Modification date unavailable'
                    : 'Last changed ${_dateLabel(version.modifiedTime!)}',
                style: const TextStyle(color: AppTheme.muted, fontSize: 10),
              ),
              trailing: version.name == (_connection?.versionName ?? '')
                  ? const Text(
                      'ACTIVE',
                      style: TextStyle(
                        color: Color(0xFF9EE3A2),
                        fontSize: 9,
                        letterSpacing: 1,
                        fontWeight: FontWeight.w800,
                      ),
                    )
                  : null,
            ),
        ],
      ),
    );
  }

  static String _lastBackupLabel(DriveConnection? connection) {
    final date = connection?.lastBackupAt;
    if (date == null) return 'No backup yet';
    final local = date.toLocal();
    final hour = local.hour % 12 == 0 ? 12 : local.hour % 12;
    final minute = local.minute.toString().padLeft(2, '0');
    final period = local.hour >= 12 ? 'PM' : 'AM';
    return '${_dateLabel(local)} · $hour:$minute $period';
  }

  static String _dateLabel(DateTime date) {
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
    return '${local.day} ${months[local.month - 1]} ${local.year}';
  }

  static int _versionId(String name) {
    final match = RegExp(r'^backup_v(\d+)$').firstMatch(name);
    return int.tryParse(match?.group(1) ?? '') ?? 0;
  }
}
