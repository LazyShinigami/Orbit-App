import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../app/app_preferences.dart';
import '../services/app_update_service.dart';
import '../theme/app_theme.dart';
import 'settings/backup_storage_card.dart';
import 'settings/settings_common.dart';
import 'settings/updates_card.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'SETTINGS',
          style: TextStyle(
            fontSize: 13,
            letterSpacing: 1.6,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
        children: const [
          SettingsSectionLabel('APPEARANCE'),
          _AppearanceSection(),
          SizedBox(height: 18),
          SettingsSectionLabel('BACKUP & STORAGE'),
          BackupStorageCard(),
          SizedBox(height: 18),
          SettingsSectionLabel('APPLICATION UPDATES'),
          UpdatesCard(),
          SizedBox(height: 18),
          SettingsSectionLabel('NOTIFICATIONS'),
          _NotificationsSection(),
          SizedBox(height: 18),
          SettingsSectionLabel('PERFORMANCE & BACKGROUND'),
          _BackgroundSection(),
          SizedBox(height: 18),
          SettingsSectionLabel('ABOUT'),
          _AboutSection(),
        ],
      ),
    );
  }
}

class _AppearanceSection extends StatelessWidget {
  const _AppearanceSection();

  @override
  Widget build(BuildContext context) {
    final preferences = context.watch<AppPreferences>();
    return SettingsSectionCard(
      icon: Icons.palette_outlined,
      title: 'Appearance',
      subtitle:
          'Orbit uses a single dark palette so every service keeps the same '
          'contrast. Adjust text size here.',
      accent: const Color(0xFFB4A3FF),
      children: [
        Row(
          children: [
            const Text(
              'Text size',
              style: TextStyle(
                color: AppTheme.ink,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            Text(
              '${(preferences.textScale * 100).round()}%',
              style: const TextStyle(color: AppTheme.muted, fontSize: 11),
            ),
          ],
        ),
        Slider(
          value: preferences.textScale,
          min: 0.85,
          max: 1.3,
          divisions: 9,
          label: '${(preferences.textScale * 100).round()}%',
          onChanged: (value) => preferences.setTextScale(value),
        ),
        const Text(
          'The layout already adapts to the system text-size setting; this '
          'control adds a per-app adjustment on top of it.',
          style: TextStyle(color: AppTheme.muted, fontSize: 10, height: 1.5),
        ),
      ],
    );
  }
}

class _NotificationsSection extends StatelessWidget {
  const _NotificationsSection();

  @override
  Widget build(BuildContext context) {
    return const SettingsSectionCard(
      icon: Icons.notifications_active_outlined,
      title: 'Notifications',
      subtitle:
          'Reminders are scheduled by each service and delivered by Android.',
      accent: Color(0xFFFFC58C),
      children: [
        _NotificationLine(
          icon: Icons.calendar_month_rounded,
          title: 'Day Planner',
          detail: 'Daily planning reminders from the planner settings.',
        ),
        _NotificationLine(
          icon: Icons.track_changes_rounded,
          title: 'Orbit Pulse',
          detail: 'Habit check-in reminders and streak nudges.',
        ),
        _NotificationLine(
          icon: Icons.favorite_rounded,
          title: 'Period Tracker',
          detail: 'Cycle and daily-log reminders stay on this device.',
        ),
        _NotificationLine(
          icon: Icons.timer_rounded,
          title: 'Orbit Timer',
          detail: 'Exact alarms for timer completion and queued sessions.',
        ),
        SizedBox(height: 8),
        Text(
          'Android may delay or block notifications under battery '
          'optimisation. Orbit does not claim guaranteed background delivery; '
          'open the relevant service to change its reminder schedule.',
          style: TextStyle(color: AppTheme.muted, fontSize: 10, height: 1.5),
        ),
      ],
    );
  }
}

class _NotificationLine extends StatelessWidget {
  const _NotificationLine({
    required this.icon,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 17, color: const Color(0xFFFFC58C)),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: AppTheme.ink,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                style: const TextStyle(
                  color: AppTheme.muted,
                  fontSize: 10,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _BackgroundSection extends StatelessWidget {
  const _BackgroundSection();

  @override
  Widget build(BuildContext context) {
    final preferences = context.watch<AppPreferences>();
    return SettingsSectionCard(
      icon: Icons.battery_saver_outlined,
      title: 'Performance & Background',
      subtitle:
          'Orbit avoids background polling. Work happens when you open a '
          'service, edit data or ask for a backup.',
      accent: const Color(0xFF9FC7FF),
      children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          dense: true,
          value: preferences.resumeWidgetSync,
          onChanged: preferences.setResumeWidgetSync,
          title: const Text(
            'Refresh widgets when Orbit resumes',
            style: TextStyle(
              color: AppTheme.ink,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          subtitle: const Text(
            'Merges widget edits and updates launcher snapshots when you return '
            'to the app. Turn off to reduce work on resume.',
            style: TextStyle(color: AppTheme.muted, fontSize: 10, height: 1.4),
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Pedometer values are read through Health Connect. Timers use exact '
          'alarms and boot receivers. Reminders use Android local '
          'notifications. Widgets are refreshed by the launcher and by explicit '
          'app actions. None of these rely on a permanently running service.',
          style: TextStyle(color: AppTheme.muted, fontSize: 10, height: 1.5),
        ),
      ],
    );
  }
}

class _AboutSection extends StatelessWidget {
  const _AboutSection();

  @override
  Widget build(BuildContext context) {
    return SettingsSectionCard(
      icon: Icons.info_outline_rounded,
      title: 'About Orbit',
      subtitle:
          'A private utility space for keys, notes, plans, health, habits, '
          'money, memories and time.',
      accent: const Color(0xFF9EE3A2),
      children: [
        FutureBuilder<InstalledVersion>(
          future: AppUpdateService().installedVersion(),
          builder: (context, snapshot) {
            final version = snapshot.data;
            return SettingsInfoRow(
              label: 'Application',
              value: version == null
                  ? 'Orbit'
                  : 'Orbit ${version.versionName} (${version.versionCode})',
            );
          },
        ),
        const SettingsInfoRow(label: 'Package', value: 'com.orbitvault.app'),
        const SettingsInfoRow(
          label: 'Data ownership',
          value: 'Your data stays in your account and on this device.',
        ),
        const SizedBox(height: 6),
        const Text(
          'Backups are only uploaded after you explicitly start one. Update '
          'checks only run when you ask. No analytics or advertising SDK is '
          'included.',
          style: TextStyle(color: AppTheme.muted, fontSize: 10, height: 1.5),
        ),
      ],
    );
  }
}
