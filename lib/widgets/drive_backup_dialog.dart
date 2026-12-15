import 'package:flutter/material.dart';

import '../services/google_drive_service.dart';
import '../theme/app_theme.dart';

/// Asks whether an existing Google Drive backup should be reused (merged) or
/// whether a brand-new version folder should be created. Returns `true` for
/// merge, `false` for a new version, and `null` when the user cancels.
Future<bool?> askDriveBackupMode(
  BuildContext context,
  List<DriveBackupVersion> versions,
) {
  if (versions.isEmpty) return Future.value(false);
  final latest = _latest(versions);
  final nextNumber =
      versions
          .map((version) => _versionNumber(version.name))
          .reduce((a, b) => a > b ? a : b) +
      1;
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: AppTheme.surface,
      title: const Text('Existing Drive backup found'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'The most recently changed backup is ${latest.name}'
            '${latest.modifiedTime == null ? '' : ' · ${_dateLabel(latest.modifiedTime!)}'}.',
            style: const TextStyle(color: AppTheme.muted, height: 1.5),
          ),
          const SizedBox(height: 12),
          const Text(
            'Merge new or updated data into that backup, or keep every existing '
            'version untouched and start a new one.',
            style: TextStyle(color: AppTheme.muted, height: 1.5),
          ),
          const SizedBox(height: 14),
          _OptionHint(
            icon: Icons.merge_type_rounded,
            title: 'Merge latest',
            detail:
                'Use ${latest.name}. Existing files are preserved and newer '
                'versions are never overwritten by older data.',
          ),
          const SizedBox(height: 10),
          _OptionHint(
            icon: Icons.create_new_folder_rounded,
            title: 'New version · backup_v$nextNumber',
            detail:
                'Create backup_v$nextNumber with empty service folders. '
                'Older backup versions stay exactly as they are.',
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('CANCEL'),
        ),
        OutlinedButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text('NEW backup_v$nextNumber'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('MERGE LATEST'),
        ),
      ],
    ),
  );
}

DriveBackupVersion _latest(List<DriveBackupVersion> versions) {
  final sorted = [...versions];
  sorted.sort((a, b) {
    final aDate = a.modifiedTime ?? a.createdTime;
    final bDate = b.modifiedTime ?? b.createdTime;
    if (aDate != null && bDate != null) {
      final byDate = bDate.compareTo(aDate);
      if (byDate != 0) return byDate;
    }
    return _versionNumber(b.name).compareTo(_versionNumber(a.name));
  });
  return sorted.first;
}

int _versionNumber(String name) {
  final match = RegExp(r'^backup_v(\d+)$').firstMatch(name);
  return int.tryParse(match?.group(1) ?? '') ?? 0;
}

String _dateLabel(DateTime date) {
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

class _OptionHint extends StatelessWidget {
  const _OptionHint({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Icon(icon, size: 18, color: AppTheme.teal),
      const SizedBox(width: 9),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: AppTheme.ink,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              detail,
              style: const TextStyle(
                color: AppTheme.muted,
                fontSize: 10.5,
                height: 1.45,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}
