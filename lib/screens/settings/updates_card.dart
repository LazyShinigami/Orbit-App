import 'dart:io';

import 'package:flutter/material.dart';

import '../../services/app_update_service.dart';
import '../../theme/app_theme.dart';
import 'settings_common.dart';

/// Application Updates section: checks a signed release manifest, downloads the
/// APK, verifies SHA-256 and hands it to the normal Android installer.
class UpdatesCard extends StatefulWidget {
  const UpdatesCard({super.key});

  @override
  State<UpdatesCard> createState() => _UpdatesCardState();
}

class _UpdatesCardState extends State<UpdatesCard> {
  final AppUpdateService _service = AppUpdateService();
  InstalledVersion? _installed;
  UpdateCheck? _check;
  File? _verifiedApk;
  bool _checking = false;
  bool _downloading = false;
  bool _installing = false;
  int _received = 0;
  int? _total;
  String? _message;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadInstalled();
  }

  Future<void> _loadInstalled() async {
    try {
      final installed = await _service.installedVersion();
      if (mounted) setState(() => _installed = installed);
    } catch (_) {
      // The version is also shown after an explicit check.
    }
  }

  Future<void> _checkForUpdates() async {
    if (_checking || _downloading || _installing) return;
    setState(() {
      _checking = true;
      _error = null;
      _message = null;
      _verifiedApk = null;
      _received = 0;
      _total = null;
    });
    try {
      final result = await _service.check();
      if (!mounted) return;
      setState(() {
        _check = result;
        _installed = result.installed ?? _installed;
        if (result.status == UpdateCheckStatus.failed ||
            result.status == UpdateCheckStatus.invalidManifest) {
          _error = result.message;
        } else {
          _message = result.message;
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = 'Update check failed: $error');
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _download() async {
    final manifest = _check?.manifest;
    if (manifest == null || _downloading || _installing) return;
    setState(() {
      _downloading = true;
      _error = null;
      _message = 'Downloading ${manifest.versionName}…';
      _verifiedApk = null;
      _received = 0;
      _total = null;
    });
    try {
      final file = await _service.download(
        manifest,
        onProgress: (received, total) {
          if (mounted) {
            setState(() {
              _received = received;
              _total = total;
            });
          }
        },
      );
      if (!mounted) return;
      setState(() {
        _verifiedApk = file;
        _message =
            'Download verified with SHA-256. Tap Install update to open the '
            'Android installer.';
      });
    } on UpdateVerificationException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = 'Download failed: $error');
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _install() async {
    final manifest = _check?.manifest;
    final apk = _verifiedApk;
    if (manifest == null || apk == null || _installing) return;
    setState(() {
      _installing = true;
      _error = null;
    });
    try {
      final result = await _service.verifyAndInstall(manifest, apk);
      if (!mounted) return;
      setState(() {
        if (result.status == InstallStatus.failed) {
          _error = result.message;
        } else {
          _message = result.message;
        }
      });
    } finally {
      if (mounted) setState(() => _installing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final check = _check;
    final manifest = check?.manifest;
    final installed = _installed;
    return SettingsSectionCard(
      icon: Icons.system_update_alt_rounded,
      title: 'Application Updates',
      subtitle:
          'Verified release manifest, checksum-checked APK download and the '
          'standard Android install prompt.',
      children: [
        SettingsInfoRow(
          label: 'Installed version',
          value: installed == null
              ? 'Reading…'
              : '${installed.versionName} (${installed.versionCode})',
        ),
        if (!_service.configured)
          const SettingsInfoRow(
            label: 'Update channel',
            value: 'Not configured in this build',
          ),
        if (manifest != null) ...[
          SettingsInfoRow(
            label: 'Available version',
            value:
                '${manifest.versionName} (${manifest.versionCode})'
                '${manifest.mandatory ? ' · required' : ''}',
          ),
          if (manifest.publishedAt != null)
            SettingsInfoRow(
              label: 'Published',
              value: _dateLabel(manifest.publishedAt!),
            ),
          if (manifest.releaseNotes.isNotEmpty) ...[
            const SizedBox(height: 8),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: AppTheme.surfaceRaised,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.line),
              ),
              child: Text(
                manifest.releaseNotes,
                style: const TextStyle(
                  color: AppTheme.muted,
                  fontSize: 10.5,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ],
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _checking || _downloading || _installing
                    ? null
                    : _checkForUpdates,
                icon: _checking
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded, size: 18),
                label: Text(_checking ? 'CHECKING…' : 'CHECK FOR UPDATES'),
              ),
            ),
          ],
        ),
        if (check?.hasUpdate == true) ...[
          const SizedBox(height: 8),
          if (_verifiedApk == null)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _downloading || _installing ? null : _download,
                icon: _downloading
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.download_rounded, size: 18),
                label: Text(
                  _downloading ? 'DOWNLOADING…' : 'DOWNLOAD & VERIFY',
                ),
              ),
            )
          else
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _installing ? null : _install,
                icon: _installing
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.install_mobile_rounded, size: 18),
                label: Text(
                  _installing ? 'OPENING INSTALLER…' : 'INSTALL UPDATE',
                ),
              ),
            ),
        ],
        if (_downloading) ...[
          const SizedBox(height: 10),
          LinearProgressIndicator(
            minHeight: 4,
            value: _total == null ? null : _received / _total!,
          ),
          const SizedBox(height: 5),
          Text(
            _total == null
                ? _formatBytes(_received)
                : '${_formatBytes(_received)} / ${_formatBytes(_total!)}',
            style: const TextStyle(color: AppTheme.muted, fontSize: 10.5),
          ),
        ],
        if (_message != null) ...[
          const SizedBox(height: 10),
          SettingsNotice(text: _message!, success: true),
        ],
        if (_error != null) ...[
          const SizedBox(height: 10),
          SettingsNotice(text: _error!, success: false),
        ],
        const SizedBox(height: 10),
        const Text(
          'A release is delivered as a signed APK next to a manifest that '
          'declares its version, size and SHA-256 checksum. Orbit verifies the '
          'download and archive package before opening the Android installer. '
          'Android always asks you to confirm; Orbit cannot and does not install '
          'silently.',
          style: TextStyle(color: AppTheme.muted, fontSize: 10, height: 1.5),
        ),
      ],
    );
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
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
}
