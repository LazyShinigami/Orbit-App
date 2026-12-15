import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../auth/auth_user_provider.dart';
import '../services/backup_toolkit_service.dart';
import '../theme/app_theme.dart';

class BackupToolkitScreen extends StatefulWidget {
  const BackupToolkitScreen({super.key});

  @override
  State<BackupToolkitScreen> createState() => _BackupToolkitScreenState();
}

class _BackupToolkitScreenState extends State<BackupToolkitScreen> {
  final _service = BackupToolkitService();
  List<Map<String, dynamic>> _folders = [];
  Map<String, dynamic>? _destination;
  bool _destinationIsDefault = false;
  List<Map<String, dynamic>> _candidates = [];
  final Set<String> _selected = {};
  bool _loading = true;
  bool _scanning = false;
  bool _uploading = false;
  bool _hasScanned = false;
  int _uploaded = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  Future<void> _loadConfig() async {
    try {
      final config = await _service.getConfig();
      if (!mounted) return;
      setState(() {
        _folders = (config['watchFolders'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        final destination = config['driveDestination'];
        _destination = destination is Map && destination['id'] is String
            ? Map<String, dynamic>.from(destination)
            : null;
        _destinationIsDefault = _destination != null;
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = _friendly(error);
        });
      }
    }
  }

  Future<void> _pickWatchFolder() async {
    await _runAction(() async {
      await _service.pickWatchFolder();
      await _loadConfig();
      _clearPreview();
    });
  }

  Future<void> _pickDriveFolder() async {
    await _runAction(() async {
      final selected = await _service.pickDriveFolder();
      if (selected == null) return;
      await _setDriveDestination(selected);
    });
  }

  Future<void> _pasteDriveLink() async {
    final formKey = GlobalKey<FormState>();
    var enteredLink = '';
    await _runAction(() async {
      final result = await showDialog<String>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Paste a Google Drive folder link'),
          content: Form(
            key: formKey,
            child: TextFormField(
              autofocus: true,
              keyboardType: TextInputType.url,
              onChanged: (value) => enteredLink = value.trim(),
              validator: (value) => (value == null || value.trim().isEmpty)
                  ? 'Paste a Drive folder link or choose Cancel.'
                  : null,
              decoration: const InputDecoration(
                hintText: 'drive.google.com/drive/folders/…',
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                if (formKey.currentState?.validate() ?? false) {
                  Navigator.pop(dialogContext, enteredLink);
                }
              },
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      if (result == null) return;
      final link = result.trim();
      final parsed = Uri.tryParse(link);
      final isDriveUrl =
          parsed != null &&
          (parsed.host == 'drive.google.com' ||
              (!parsed.hasScheme && !link.contains('://')));
      final match = RegExp(
        r'(?:folders/|id=)([A-Za-z0-9_-]+)',
      ).firstMatch(link);
      final folderId =
          match?.group(1) ??
          (RegExp(r'^[A-Za-z0-9_-]{10,}$').hasMatch(link) ? link : null);
      if (!isDriveUrl || folderId == null) {
        throw PlatformException(
          code: 'invalid_drive_link',
          message: 'Enter a Google Drive folder link or folder ID.',
        );
      }
      final selected = await _service.pickDriveFolder(folderId: folderId);
      if (selected == null) return;
      await _setDriveDestination(selected);
    });
  }

  Future<void> _setDriveDestination(Map<String, dynamic> selected) async {
    final saveAsDefault = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Save this Drive folder?'),
        content: Text(
          '“${selected['name'] ?? 'Selected folder'}” can be used for this backup. Save it as your default destination for next time?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Use once'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Save as default'),
          ),
        ],
      ),
    );
    if (!mounted || saveAsDefault == null) return;
    if (saveAsDefault) {
      final config = await _service.saveDriveDestination(selected);
      final destination = config['driveDestination'];
      setState(() {
        _destination = destination is Map
            ? Map<String, dynamic>.from(destination)
            : selected;
        _destinationIsDefault = true;
      });
    } else {
      setState(() {
        _destination = selected;
        _destinationIsDefault = false;
      });
    }
    _clearPreview();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saveAsDefault
                ? 'Drive folder saved as your default'
                : 'Drive folder set for this session',
          ),
        ),
      );
    }
  }

  Future<void> _removeFolder(Map<String, dynamic> folder) async {
    await _runAction(() async {
      final config = await _service.removeWatchFolder(folder['uri'] as String);
      if (!mounted) return;
      setState(() {
        _folders = (config['watchFolders'] as List? ?? const [])
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
        _clearPreview();
      });
    });
  }

  Future<void> _scan() async {
    if (_folders.isEmpty || _destination == null) return;
    setState(() {
      _scanning = true;
      _error = null;
    });
    try {
      final auth = context.read<AuthUserProvider>();
      final files = await _service.findNewFiles(
        uid: auth.user.uid,
        folders: _folders,
        destinationId: _destination!['id'] as String,
      );
      if (!mounted) return;
      setState(() {
        _candidates = files;
        _hasScanned = true;
        _selected
          ..clear()
          ..addAll(files.map((file) => file['id'] as String));
      });
    } catch (error) {
      if (mounted) setState(() => _error = _friendly(error));
    } finally {
      if (mounted) setState(() => _scanning = false);
    }
  }

  Future<void> _upload() async {
    if (_destination == null || _selected.isEmpty) return;
    setState(() {
      _uploading = true;
      _uploaded = 0;
      _error = null;
    });
    var failed = 0;
    final uploadedIds = <String>{};
    final chosen = _candidates
        .where((file) => _selected.contains(file['id']))
        .toList(growable: false);
    for (final file in chosen) {
      try {
        await _service.uploadAndLog(
          uid: context.read<AuthUserProvider>().user.uid,
          destinationId: _destination!['id'] as String,
          file: file,
        );
        uploadedIds.add(file['id'] as String);
        if (mounted) setState(() => _uploaded++);
      } catch (error) {
        failed++;
        _error = _friendly(error);
      }
    }
    if (!mounted) return;
    setState(() {
      _uploading = false;
      _candidates.removeWhere((file) => uploadedIds.contains(file['id']));
      _selected.removeAll(uploadedIds);
    });
    if (failed == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Backup complete · $_uploaded file${_uploaded == 1 ? '' : 's'} saved',
          ),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '$_uploaded uploaded · $failed failed. Failed files remain in the next preview.',
          ),
        ),
      );
    }
  }

  Future<void> _runAction(Future<void> Function() action) async {
    try {
      setState(() => _error = null);
      await action();
    } catch (error) {
      if (mounted) setState(() => _error = _friendly(error));
    }
  }

  void _clearPreview() {
    _candidates = [];
    _selected.clear();
    _hasScanned = false;
  }

  String _friendly(Object error) {
    final message = error.toString().replaceFirst('PlatformException(', '');
    if (message.contains('drive_inventory_failed')) {
      return 'Orbit could not verify the Drive copies. Check your connection and scan again.';
    }
    if (message.contains('DNS lookup failed')) {
      return 'Google Drive could not be reached. Check the phone’s internet connection, then try the backup again.';
    }
    if (message.contains('not_google_drive')) {
      return 'Select a folder from Google Drive in the folder picker. Make sure the Drive app is installed and signed in.';
    }
    if (message.contains('permission-denied')) {
      return 'Firestore blocked the backup log. Publish the backupLogs rule shown in firestore.rules.';
    }
    return message.length > 240 ? '${message.substring(0, 237)}…' : message;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Row(
        children: [
          Icon(Icons.hub_rounded, size: 19, color: Color(0xFFC9B7FF)),
          SizedBox(width: 9),
          Text(
            'BACKUP ORBIT',
            style: TextStyle(
              fontSize: 13,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
      backgroundColor: AppTheme.canvas,
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : defaultTargetPlatform != TargetPlatform.android
        ? const Center(
            child: Padding(
              padding: EdgeInsets.all(28),
              child: Text(
                'Folder watch and Drive upload are currently available on Android. Your watchlist stays on this device.',
                textAlign: TextAlign.center,
                style: TextStyle(color: AppTheme.muted, height: 1.5),
              ),
            ),
          )
        : Stack(
            children: [
              const Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color(0xFF121222),
                        AppTheme.canvas,
                        Color(0xFF10101A),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                top: 80,
                right: -110,
                child: IgnorePointer(
                  child: Container(
                    width: 230,
                    height: 230,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [Color(0x223B2F70), Color(0x003B2F70)],
                      ),
                    ),
                  ),
                ),
              ),
              ListView(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 34),
                children: [
                  _intro(),
                  const SizedBox(height: 24),
                  _destinationCard(),
                  const SizedBox(height: 25),
                  Row(
                    children: [
                      Expanded(
                        child: _sectionTitle(
                          'WATCHED WORLDS',
                          Icons.radar_rounded,
                        ),
                      ),
                      _countPill('${_folders.length} ACTIVE'),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_folders.isEmpty) _emptyWatchlist(),
                  ...List.generate(
                    _folders.length,
                    (index) => _folderTile(_folders[index], index),
                  ),
                  const SizedBox(height: 7),
                  _addFolderCard(),
                  const SizedBox(height: 18),
                  _backupAction(),
                  const SizedBox(height: 10),
                  _cloudPriorityCard(),
                  if (_error != null) ...[
                    const SizedBox(height: 13),
                    _message(_error!, isError: true),
                  ],
                  if (_candidates.isNotEmpty) ...[
                    const SizedBox(height: 25),
                    _preview(),
                  ] else if (_hasScanned && !_scanning && _error == null) ...[
                    const SizedBox(height: 14),
                    _caughtUpCard(),
                  ],
                ],
              ),
            ],
          ),
  );

  Widget _intro() => Container(
    height: 214,
    clipBehavior: Clip.antiAlias,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(27),
      gradient: const LinearGradient(
        colors: [Color(0xFF30265C), Color(0xFF1B1A32), Color(0xFF171827)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      border: Border.all(color: const Color(0x557A65C7)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x263B2A78),
          blurRadius: 28,
          offset: Offset(0, 14),
        ),
      ],
    ),
    child: Stack(
      children: [
        const Positioned.fill(
          child: CustomPaint(painter: _OrbitBackdropPainter()),
        ),
        Positioned(
          top: 17,
          left: 18,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0x44332A5A),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0x558D7DE0)),
            ),
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.auto_awesome, size: 11, color: Color(0xFFD3C5FF)),
                SizedBox(width: 6),
                Text(
                  'PERSONAL FILE CONSTELLATION',
                  style: TextStyle(
                    color: Color(0xFFD9D0F5),
                    fontSize: 8,
                    letterSpacing: 1.05,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 19,
          right: 28,
          bottom: 20,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Your files,\nin their orbit.',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 27,
                  height: 1.03,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -.7,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _folders.isEmpty
                    ? 'Choose the places worth keeping close.'
                    : '${_folders.length} watched place${_folders.length == 1 ? '' : 's'} · paths kept intact in Drive',
                style: const TextStyle(
                  color: Color(0xFFC9C2E0),
                  fontSize: 11,
                  height: 1.35,
                ),
              ),
            ],
          ),
        ),
        Positioned(
          top: 69,
          right: 17,
          child: Container(
            width: 43,
            height: 43,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: const Color(0xFFB7A2FF).withValues(alpha: .10),
              border: Border.all(
                color: const Color(0xFFCEC1FF).withValues(alpha: .38),
              ),
              boxShadow: const [
                BoxShadow(color: Color(0x407F66E6), blurRadius: 18),
              ],
            ),
            child: const Icon(
              Icons.cloud_done_rounded,
              color: Color(0xFFE0D7FF),
              size: 20,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _sectionTitle(String title, IconData icon) => Row(
    children: [
      Icon(icon, size: 16, color: const Color(0xFFC5B4FF)),
      const SizedBox(width: 7),
      Text(
        title,
        style: const TextStyle(
          color: Color(0xFFE2DCFA),
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.35,
        ),
      ),
    ],
  );

  Widget _countPill(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: const Color(0xFF211D36),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFF454064)),
    ),
    child: Text(
      label,
      style: const TextStyle(
        color: Color(0xFFC8B9FF),
        fontSize: 8,
        fontWeight: FontWeight.w800,
        letterSpacing: .8,
      ),
    ),
  );

  Widget _destinationCard() => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      gradient: const LinearGradient(
        colors: [Color(0xFF202039), Color(0xFF191A2A)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      border: Border.all(color: const Color(0xFF403A61)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x24100D28),
          blurRadius: 16,
          offset: Offset(0, 8),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                color: const Color(0xFF332B55),
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: const Color(0xFF6D5E9F)),
              ),
              child: const Icon(
                Icons.add_to_drive_rounded,
                color: Color(0xFFCAB9FF),
                size: 21,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'DRIVE DESTINATION',
                    style: TextStyle(
                      color: Color(0xFFAFA4D4),
                      fontSize: 8,
                      letterSpacing: 1.2,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _destination?['name'] as String? ?? 'Choose your archive',
                    style: const TextStyle(
                      color: AppTheme.ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 13,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            Icon(
              Icons.circle,
              size: 8,
              color: _destination == null
                  ? const Color(0xFF7F7894)
                  : const Color(0xFF79E0C0),
            ),
          ],
        ),
        const SizedBox(height: 11),
        Text(
          _destination == null
              ? 'Your chosen Drive folder becomes the anchor for this backup orbit.'
              : _destinationIsDefault
              ? 'Default archive · folder structure is preserved'
              : 'Session archive · folder structure is preserved',
          style: const TextStyle(
            color: AppTheme.muted,
            fontSize: 10,
            height: 1.35,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _uploading ? null : _pasteDriveLink,
                icon: const Icon(Icons.link_rounded, size: 16),
                label: const Text('Paste link'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFD4C8FF),
                  side: const BorderSide(color: Color(0xFF514775)),
                  minimumSize: const Size.fromHeight(40),
                ),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: FilledButton.icon(
                onPressed: _uploading ? null : _pickDriveFolder,
                icon: const Icon(Icons.folder_open_rounded, size: 16),
                label: Text(_destination == null ? 'Connect' : 'Change'),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFB8A2FF),
                  foregroundColor: const Color(0xFF181326),
                  minimumSize: const Size.fromHeight(40),
                ),
              ),
            ),
          ],
        ),
      ],
    ),
  );

  Widget _emptyWatchlist() => Container(
    padding: const EdgeInsets.all(17),
    decoration: BoxDecoration(
      color: const Color(0xFF171827),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFF393750)),
    ),
    child: const Row(
      children: [
        Icon(Icons.blur_on_rounded, color: Color(0xFF9D8BD0), size: 27),
        SizedBox(width: 12),
        Expanded(
          child: Text(
            'No watched worlds yet. Add Camera, Screenshots, or another folder to begin.',
            style: TextStyle(color: AppTheme.muted, fontSize: 11, height: 1.4),
          ),
        ),
      ],
    ),
  );

  Widget _folderTile(Map<String, dynamic> folder, int index) =>
      Transform.rotate(
        angle: index.isEven ? -.006 : .008,
        child: Padding(
          padding: EdgeInsets.only(
            bottom: 9,
            left: index.isEven ? 0 : 11,
            right: index.isEven ? 11 : 0,
          ),
          child: Container(
            padding: const EdgeInsets.fromLTRB(13, 9, 8, 9),
            decoration: BoxDecoration(
              color: index.isEven
                  ? const Color(0xFF1B1B2C)
                  : const Color(0xFF211E33),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(
                color: index.isEven
                    ? const Color(0xFF373650)
                    : const Color(0xFF51466C),
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x1C000000),
                  blurRadius: 10,
                  offset: Offset(0, 5),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  width: 35,
                  height: 35,
                  decoration: BoxDecoration(
                    color: const Color(0xFF38304F),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.folder_copy_outlined,
                    color: Color(0xFFE0C292),
                    size: 18,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        folder['name'] as String? ?? 'Device folder',
                        style: const TextStyle(
                          color: AppTheme.ink,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        folder['location'] as String? ??
                            folder['uri'] as String? ??
                            '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 9,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: _uploading ? null : () => _removeFolder(folder),
                  tooltip: 'Remove from watchlist',
                  icon: const Icon(
                    Icons.close_rounded,
                    color: Color(0xFF968CA9),
                    size: 18,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _addFolderCard() => InkWell(
    onTap: _uploading ? null : _pickWatchFolder,
    borderRadius: BorderRadius.circular(18),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        color: const Color(0x181E1B32),
        border: Border.all(
          color: const Color(0xFF574A7E),
          style: BorderStyle.solid,
        ),
      ),
      child: const Row(
        children: [
          Icon(
            Icons.add_circle_outline_rounded,
            color: Color(0xFFC5B4FF),
            size: 20,
          ),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Add a folder to the orbit',
              style: TextStyle(
                color: Color(0xFFE0D9F5),
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Icon(Icons.arrow_forward_rounded, color: Color(0xFF9D8FCA), size: 17),
        ],
      ),
    ),
  );

  Widget _backupAction() => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(19),
      gradient: const LinearGradient(
        colors: [Color(0xFFCEBCFF), Color(0xFF9B80F2)],
      ),
      boxShadow: const [
        BoxShadow(
          color: Color(0x477A5DE1),
          blurRadius: 18,
          offset: Offset(0, 7),
        ),
      ],
    ),
    child: FilledButton.icon(
      onPressed:
          _scanning || _uploading || _folders.isEmpty || _destination == null
          ? null
          : _scan,
      icon: _scanning
          ? const SizedBox(
              width: 17,
              height: 17,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Color(0xFF1A1630),
              ),
            )
          : const Icon(Icons.rocket_launch_rounded, size: 18),
      label: Text(
        _scanning ? 'Mapping your orbit…' : 'Review & back up',
        style: const TextStyle(fontWeight: FontWeight.w800, letterSpacing: .2),
      ),
      style: FilledButton.styleFrom(
        backgroundColor: Colors.transparent,
        disabledBackgroundColor: const Color(0xFF4A4658),
        foregroundColor: const Color(0xFF1C1730),
        disabledForegroundColor: const Color(0xFFB7B2C7),
        shadowColor: Colors.transparent,
        minimumSize: const Size.fromHeight(54),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(19)),
      ),
    ),
  );

  Widget _cloudPriorityCard() => InkWell(
    onTap: _cloudPrioritySync,
    borderRadius: BorderRadius.circular(18),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      decoration: BoxDecoration(
        color: const Color(0xFF171827),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF393750)),
      ),
      child: const Row(
        children: [
          Icon(Icons.cloud_sync_rounded, color: Color(0xFFBDAAFF), size: 20),
          SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Cloud priority sync',
                  style: TextStyle(
                    color: AppTheme.ink,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                SizedBox(height: 3),
                Text(
                  'A new sync mode is waiting in the wings',
                  style: TextStyle(color: AppTheme.muted, fontSize: 9),
                ),
              ],
            ),
          ),
          Icon(Icons.arrow_outward_rounded, color: Color(0xFF82799D), size: 16),
        ],
      ),
    ),
  );

  void _cloudPrioritySync() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Cloud priority sync is reserved for the next phase.'),
      ),
    );
  }

  Widget _caughtUpCard() => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFF172321),
      borderRadius: BorderRadius.circular(17),
      border: Border.all(color: const Color(0xFF31504A)),
    ),
    child: const Row(
      children: [
        Icon(
          Icons.check_circle_outline_rounded,
          color: Color(0xFF85D8B9),
          size: 19,
        ),
        SizedBox(width: 10),
        Expanded(
          child: Text(
            'Everything in your watched folders is present in Drive.',
            style: TextStyle(
              color: Color(0xFFC5E9DC),
              fontSize: 11,
              height: 1.35,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _preview() => _surface(
    padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Choose what returns',
                style: TextStyle(
                  color: AppTheme.ink,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            Text(
              '${_selected.length}/${_candidates.length}',
              style: const TextStyle(color: AppTheme.muted, fontSize: 11),
            ),
          ],
        ),
        const SizedBox(height: 3),
        const Text(
          'Missing cloud copies and new or changed files appear here, sorted into their watched folders.',
          style: TextStyle(color: AppTheme.muted, fontSize: 11),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: _uploading
                ? null
                : () => setState(() {
                    if (_selected.length == _candidates.length) {
                      _selected.clear();
                    } else {
                      _selected.addAll(
                        _candidates.map((file) => file['id'] as String),
                      );
                    }
                  }),
            child: Text(
              _selected.length == _candidates.length
                  ? 'Select none'
                  : 'Select all',
            ),
          ),
        ),
        const Divider(height: 1, color: AppTheme.line),
        SizedBox(
          height: (_candidates.length * 66.0 + _candidateGroups().length * 48)
              .clamp(96.0, 420.0)
              .toDouble(),
          child: ListView(
            children: [
              for (final entry in _candidateGroups().entries)
                _candidateGroup(entry.value),
            ],
          ),
        ),
        if (_uploading) ...[
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: _selected.isEmpty ? null : _uploaded / _selected.length,
          ),
          const SizedBox(height: 7),
          Text(
            'Uploading $_uploaded of ${_selected.length}…',
            style: const TextStyle(color: AppTheme.muted, fontSize: 11),
          ),
        ],
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: _uploading || _selected.isEmpty ? null : _upload,
          icon: const Icon(Icons.cloud_upload_outlined),
          label: Text(
            _uploading ? 'Uploading…' : 'Upload selected (${_selected.length})',
          ),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(46)),
        ),
      ],
    ),
  );

  Map<String, List<Map<String, dynamic>>> _candidateGroups() {
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final file in _candidates) {
      final key =
          file['folderId'] as String? ??
          file['folderName'] as String? ??
          'folder';
      groups.putIfAbsent(key, () => []).add(file);
    }
    return groups;
  }

  Widget _candidateGroup(List<Map<String, dynamic>> files) {
    final selectedCount = files
        .where((file) => _selected.contains(file['id']))
        .length;
    final checked = selectedCount == 0
        ? false
        : selectedCount == files.length
        ? true
        : null;
    return ExpansionTile(
      initiallyExpanded: true,
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(left: 12),
      title: Row(
        children: [
          Checkbox(
            tristate: true,
            value: checked,
            onChanged: _uploading
                ? null
                : (value) => setState(() {
                    if (value == true) {
                      _selected.addAll(
                        files.map((file) => file['id'] as String),
                      );
                    } else {
                      _selected.removeAll(
                        files.map((file) => file['id'] as String),
                      );
                    }
                  }),
          ),
          const Icon(
            Icons.folder_copy_outlined,
            size: 18,
            color: Color(0xFFFFC58C),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              files.first['folderName'] as String? ?? 'Watched folder',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppTheme.ink,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            '$selectedCount/${files.length}',
            style: const TextStyle(color: AppTheme.muted, fontSize: 10),
          ),
        ],
      ),
      children: [for (final file in files) _candidateTile(file)],
    );
  }

  Widget _candidateTile(Map<String, dynamic> file) {
    final id = file['id'] as String;
    final size = file['size'] as int? ?? 0;
    return CheckboxListTile(
      value: _selected.contains(id),
      onChanged: _uploading
          ? null
          : (value) => setState(() {
              value == true ? _selected.add(id) : _selected.remove(id);
            }),
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      dense: true,
      title: Text(
        file['displayName'] as String? ?? '',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: AppTheme.ink,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        '${file['relativePath']} · ${_formatSize(size)}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(color: AppTheme.muted, fontSize: 10),
      ),
      secondary: const Icon(
        Icons.insert_drive_file_outlined,
        color: Color(0xFFB7A5FF),
        size: 19,
      ),
    );
  }

  Widget _message(String text, {required bool isError}) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: isError ? const Color(0x332D151C) : AppTheme.surface,
      borderRadius: BorderRadius.circular(13),
    ),
    child: Text(
      text,
      style: TextStyle(
        color: isError ? const Color(0xFFFFA1A8) : AppTheme.muted,
        fontSize: 11,
        height: 1.4,
      ),
    ),
  );

  Widget _surface({
    required Widget child,
    EdgeInsets padding = const EdgeInsets.all(13),
  }) => Container(
    padding: padding,
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [Color(0xFF202035), Color(0xFF181927)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(21),
      border: Border.all(color: const Color(0xFF403A5C)),
      boxShadow: const [
        BoxShadow(
          color: Color(0x1A000000),
          blurRadius: 14,
          offset: Offset(0, 7),
        ),
      ],
    ),
    child: child,
  );

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}

class _OrbitBackdropPainter extends CustomPainter {
  const _OrbitBackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * .79, size.height * .52);
    final orbitPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = const Color(0x557D70B3);
    for (var index = 0; index < 3; index++) {
      canvas.save();
      canvas.translate(center.dx, center.dy);
      canvas.rotate(-.53 + index * .36);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset.zero,
          width: 120 + index * 22,
          height: 55 + index * 14,
        ),
        orbitPaint
          ..color = Color(0x447F70B8).withValues(alpha: .32 - index * .06),
      );
      canvas.restore();
    }

    final planetPaint = Paint()..color = const Color(0xFFD8CCFF);
    canvas.drawCircle(
      Offset(size.width * .78, size.height * .52),
      7,
      planetPaint,
    );
    canvas.drawCircle(
      Offset(size.width * .93, size.height * .29),
      2.2,
      Paint()..color = const Color(0xFFE6A5FF),
    );
    canvas.drawCircle(
      Offset(size.width * .62, size.height * .23),
      1.8,
      Paint()..color = const Color(0xFFB7A5FF),
    );
    canvas.drawCircle(
      Offset(size.width * .91, size.height * .76),
      1.5,
      Paint()..color = const Color(0xFF8A7BBD),
    );
  }

  @override
  bool shouldRepaint(covariant _OrbitBackdropPainter oldDelegate) => false;
}
