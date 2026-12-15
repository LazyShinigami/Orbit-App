import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/backup_coordinator.dart';
import '../services/google_drive_service.dart';
import '../theme/app_theme.dart';

/// One-time prompt for a brand-new Orbit account: connect Google Drive so the
/// existing versioned backup tree can be created.
Future<bool> showNewAccountBackupPrompt(BuildContext context) async {
  final accepted = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: AppTheme.surface,
      title: const Text('Protect this Orbit'),
      content: const Text(
        'Connect Google Drive once and Orbit will create the same versioned '
        'backup folders it already uses:\n\n'
        'Orbit App Backup / backup_v0 / each service folder\n\n'
        'Your Google grant stays on this device. Orbit never deletes older '
        'backup versions and never uploads without your action.',
        style: TextStyle(color: AppTheme.muted, height: 1.5),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('NOT NOW'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('CONNECT GOOGLE DRIVE'),
        ),
      ],
    ),
  );
  return accepted == true;
}

/// One-time prompt for a returning account that has no local Drive grant.
Future<bool> showConnectToCheckBackupPrompt(BuildContext context) async {
  final accepted = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: AppTheme.surface,
      title: const Text('Check for an existing backup?'),
      content: const Text(
        'This account already existed. Connect Google Drive and Orbit will '
        'look for versioned backups in “Orbit App Backup”.\n\n'
        'Nothing is overwritten or uploaded during this check.',
        style: TextStyle(color: AppTheme.muted, height: 1.5),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('NOT NOW'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('CONNECT & CHECK'),
        ),
      ],
    ),
  );
  return accepted == true;
}

/// Returning account with an existing versioned backup. Returns true when the
/// user wants to open Backup & Storage.
Future<bool> showBackupFoundPrompt(
  BuildContext context,
  List<DriveBackupVersion> versions,
) async {
  final latest = versions.isEmpty ? null : versions.last;
  final seen = latest?.modifiedTime ?? latest?.createdTime;
  final open = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: AppTheme.surface,
      title: const Text('Backup found'),
      content: Text(
        '${latest?.name ?? 'A backup'} already exists in Google Drive'
        '${seen == null ? '' : ', last touched ${_dateLabel(seen)}'}. '
        'Open Backup & Storage to review the version and restore the services '
        'that support it.\n\n'
        'No version is merged or deleted automatically.',
        style: const TextStyle(color: AppTheme.muted, height: 1.5),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('LATER'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('OPEN BACKUP & STORAGE'),
        ),
      ],
    ),
  );
  return open == true;
}

/// Runs the first Drive backup for a new account. The dialog reports the real
/// per-stage outcome and never claims success when a stage failed.
Future<bool> showDriveSetupDialog(
  BuildContext context, {
  required User user,
  required GoogleDriveService drive,
}) async {
  final done = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (context) => _DriveSetupDialog(user: user, drive: drive),
  );
  return done == true;
}

class _DriveSetupDialog extends StatefulWidget {
  const _DriveSetupDialog({required this.user, required this.drive});

  final User user;
  final GoogleDriveService drive;

  @override
  State<_DriveSetupDialog> createState() => _DriveSetupDialogState();
}

class _DriveSetupDialogState extends State<_DriveSetupDialog> {
  String _progress = 'Connecting Google Drive…';
  String? _error;
  BackupRunResult? _result;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    try {
      await widget.drive.connect();
      final run = await BackupCoordinator().run(
        user: widget.user,
        mergeLatest: false,
        onProgress: (message) {
          if (mounted) setState(() => _progress = message);
        },
      );
      if (!mounted) return;
      setState(() {
        _result = run;
        _finished = true;
        _progress = '';
      });
    } on GoogleDriveException catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _finished = true;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = 'The Drive setup did not finish: $error';
          _finished = true;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    final version = result?.drive?.layout.versionName;
    final complete = result?.complete == true;
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      title: Text(_finished ? 'Google Drive setup' : 'Creating your backup'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_finished) ...[
            const LinearProgressIndicator(minHeight: 4),
            const SizedBox(height: 14),
            Text(
              _progress,
              style: const TextStyle(color: AppTheme.muted, height: 1.5),
            ),
          ] else if (_error != null) ...[
            const Icon(Icons.error_outline, color: AppTheme.danger, size: 30),
            const SizedBox(height: 10),
            Text(
              _error!,
              style: const TextStyle(color: AppTheme.muted, height: 1.5),
            ),
          ] else if (result != null) ...[
            Icon(
              complete ? Icons.cloud_done_rounded : Icons.cloud_off_rounded,
              color: complete ? AppTheme.teal : AppTheme.danger,
              size: 32,
            ),
            const SizedBox(height: 10),
            Text(
              complete
                  ? 'Your Orbit backup folders are ready'
                        '${version == null ? '' : ' in $version'}.'
                  : 'Some backup stages need attention.',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              result.summary,
              style: const TextStyle(color: AppTheme.muted, height: 1.5),
            ),
          ],
        ],
      ),
      actions: [
        if (_finished)
          FilledButton(
            onPressed: () => Navigator.of(context).pop(complete),
            child: Text(complete ? 'DONE' : 'CLOSE'),
          ),
      ],
    );
  }
}

String _dateLabel(DateTime date) {
  final local = date.toLocal();
  String two(int value) => value.toString().padLeft(2, '0');
  return '${local.year}-${two(local.month)}-${two(local.day)}';
}
