import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../auth/auth_user_provider.dart';
import '../data/firestore_vault_repository.dart';
import '../models/vault_entry.dart';
import '../services/autofill_settings_service.dart';
import '../theme/app_theme.dart';
import '../widgets/entry_tile.dart';
import 'save_password_screen.dart';

class VaultScreen extends StatefulWidget {
  const VaultScreen({
    super.key,
    this.openAddPasswordOnLaunch = false,
    this.copyEntryId,
  });

  final bool openAddPasswordOnLaunch;

  /// Set by a vault widget quick-copy tap after the native device-credential
  /// check. The password is copied once the matching entry loads.
  final String? copyEntryId;

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> with WidgetsBindingObserver {
  final int _tab = 0;
  String _query = '';
  String? _repoUid;
  FirestoreVaultRepository? _repository;
  Stream<List<VaultEntry>>? _entriesStream;
  final _autofillSettings = AutofillSettingsService();
  bool _autofillSupported = false;
  bool _autofillEnabled = false;
  bool _autofillStatusLoaded = false;
  String? _copiedEntryId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshAutofillStatus();
    if (widget.openAddPasswordOnLaunch) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        final authUser = context.read<AuthUserProvider>();
        await _addEntry(_forUser(authUser));
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshAutofillStatus();
  }

  Future<void> _refreshAutofillStatus() async {
    final supported = await _autofillSettings.isSupported;
    final enabled = supported && await _autofillSettings.isEnabled;
    if (mounted) {
      setState(() {
        _autofillSupported = supported;
        _autofillEnabled = enabled;
        _autofillStatusLoaded = true;
      });
    }
  }

  Future<void> _enableAutofill() async {
    try {
      await _autofillSettings.requestEnable();
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.message ?? 'Could not open Autofill settings.'),
          ),
        );
      }
    } on MissingPluginException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Autofill setup is available in the installed Android app.',
            ),
          ),
        );
      }
    }
  }

  FirestoreVaultRepository _forUser(AuthUserProvider authUser) {
    if (_repoUid != authUser.user.uid) {
      _repoUid = authUser.user.uid;
      _repository = FirestoreVaultRepository(user: authUser.user);
      _entriesStream = _repository!.watchEntries();
    }
    return _repository!;
  }

  void _copyRequestedEntry(List<VaultEntry> entries) {
    final requested = widget.copyEntryId;
    if (requested == null || requested.isEmpty || _copiedEntryId == requested) {
      return;
    }
    VaultEntry? match;
    for (final entry in entries) {
      if (entry.id == requested) {
        match = entry;
        break;
      }
    }
    if (match == null) return;
    final entry = match;
    _copiedEntryId = requested;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await Clipboard.setData(ClipboardData(text: entry.password));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${entry.title} password copied.'),
          duration: const Duration(seconds: 3),
        ),
      );
    });
  }

  Future<void> _addEntry(FirestoreVaultRepository repository) async {
    final entry = await Navigator.of(context).push<VaultEntry>(
      MaterialPageRoute(builder: (_) => const SavePasswordScreen()),
    );
    if (entry == null || !mounted) return;
    await _runVaultAction(() => repository.create(entry), 'Password saved.');
  }

  Future<void> _editEntry(
    FirestoreVaultRepository repository,
    VaultEntry current,
  ) async {
    final entry = await Navigator.of(context).push<VaultEntry>(
      MaterialPageRoute(
        builder: (_) => SavePasswordScreen(initialEntry: current),
      ),
    );
    if (entry == null || !mounted) return;
    await _runVaultAction(() => repository.update(entry), 'Changes saved.');
  }

  Future<void> _deleteEntry(
    FirestoreVaultRepository repository,
    VaultEntry entry,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete password?'),
        content: Text(
          '“${entry.title}” will be permanently removed from your vault.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red.shade700),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || entry.id == null) return;
    await _runVaultAction(
      () => repository.delete(entry.id!),
      'Password deleted.',
    );
  }

  Future<void> _runVaultAction(
    Future<void> Function() action,
    String success,
  ) async {
    try {
      await action();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(success)));
      }
    } on FirebaseException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_friendlyFirestoreError(error))));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not update your vault: $error')),
        );
      }
    }
  }

  String _friendlyFirestoreError(
    FirebaseException error,
  ) => switch (error.code) {
    'permission-denied' =>
      'Firestore denied this change. Check that the signed-in account has access and the vault rules are deployed.',
    'unavailable' =>
      'Your vault is offline. Check your connection and try again.',
    _ => 'Could not sync your vault (${error.code}). Please try again.',
  };

  @override
  Widget build(BuildContext context) {
    final authUser = context.watch<AuthUserProvider>();
    final repository = _forUser(authUser);
    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: AppTheme.teal,
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(
                Icons.all_inclusive,
                color: Colors.white,
                size: 22,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'Crypto',
              style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -.6),
            ),
          ],
        ),

        // actions: [
        //   IconButton(
        //     onPressed: () => AuthService().signOut(),
        //     tooltip: 'Sign out',
        //     icon: const Icon(Icons.logout_rounded),
        //   ),
        //   Padding(
        //     padding: const EdgeInsets.only(right: 16),
        //     child: CircleAvatar(
        //       radius: 17,
        //       backgroundColor: const Color(0xFFDDF4EF),
        //       child: Text(
        //         authUser.displayName.characters.first.toUpperCase(),
        //         style: const TextStyle(
        //           color: AppTheme.teal,
        //           fontWeight: FontWeight.bold,
        //         ),
        //       ),
        //     ),
        //   ),
        // ],
      ),
      body: SafeArea(
        child: _tab == 0
            ? StreamBuilder<List<VaultEntry>>(
                stream: _entriesStream!,
                builder: (context, snapshot) {
                  if (snapshot.hasError) return _vaultError(snapshot.error);
                  if (!snapshot.hasData) {
                    return const Center(
                      child: CircularProgressIndicator(color: AppTheme.teal),
                    );
                  }
                  final entries = snapshot.data!;
                  _copyRequestedEntry(entries);
                  final filtered = entries
                      .where(
                        (e) => '${e.title} ${e.username}'
                            .toLowerCase()
                            .contains(_query.toLowerCase()),
                      )
                      .toList();
                  return _vault(
                    filtered,
                    entries.length,
                    authUser.displayName,
                    repository,
                  );
                },
              )
            : _tab == 2
            ? _settings()
            : _simpleTab(),
      ),
      floatingActionButton: _tab == 0
          ? FloatingActionButton.extended(
              onPressed: () => _addEntry(repository),
              backgroundColor: AppTheme.teal,
              foregroundColor: const Color(0xFF171425),
              icon: const Icon(Icons.add),
              label: const Text('Add password'),
            )
          : null,

      // bottomNavigationBar: NavigationBar(
      //   selectedIndex: _tab,
      //   onDestinationSelected: (i) => setState(() => _tab = i),
      //   destinations: const [
      //     NavigationDestination(
      //       icon: Icon(Icons.key_outlined),
      //       selectedIcon: Icon(Icons.key),
      //       label: 'Vault',
      //     ),
      //     NavigationDestination(
      //       icon: Icon(Icons.shield_outlined),
      //       selectedIcon: Icon(Icons.shield),
      //       label: 'Security',
      //     ),
      //     NavigationDestination(
      //       icon: Icon(Icons.settings_outlined),
      //       selectedIcon: Icon(Icons.settings),
      //       label: 'Settings',
      //     ),
      //   ],
      // ),
    );
  }

  Widget _vault(
    List<VaultEntry> filtered,
    int total,
    String displayName,
    FirestoreVaultRepository repository,
  ) => ListView(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 100),
    children: [
      const Text(
        'Digital secrets, brilliantly guarded.',
        style: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w800,
          color: AppTheme.ink,
          letterSpacing: -.7,
        ),
      ),

      const SizedBox(height: 26),

      if (_autofillStatusLoaded && _autofillSupported && !_autofillEnabled)
        _AutofillSetupCard(
          supported: _autofillSupported,
          enabled: _autofillEnabled,
          onEnable: _enableAutofill,
        ),
      if (_autofillStatusLoaded && _autofillSupported && !_autofillEnabled)
        const SizedBox(height: 22),
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppTheme.surfaceRaised,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.verified_user_outlined,
                  color: Color(0xFF76E2CB),
                ),
                const SizedBox(width: 8),
                const Text(
                  'YOUR VAULT',
                  style: TextStyle(
                    color: Colors.white70,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1,
                    fontSize: 11,
                  ),
                ),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFF224B59),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text(
                    'Synced',
                    style: TextStyle(
                      color: Color(0xFF76E2CB),
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 17),
            Text(
              'Looking good, $displayName',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 19,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 5),
            const Text(
              'Your saved passwords sync with your account.',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                const Icon(
                  Icons.cloud_done_outlined,
                  color: Color(0xFF76E2CB),
                  size: 17,
                ),
                const SizedBox(width: 7),
                Text(
                  '$total ${total == 1 ? 'password' : 'passwords'} saved to your account',
                  style: const TextStyle(color: Colors.white60, fontSize: 11),
                ),
              ],
            ),
          ],
        ),
      ),
      const SizedBox(height: 25),
      TextField(
        onChanged: (v) => setState(() => _query = v),
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.search),
          hintText: 'Search your vault',
        ),
      ),
      const SizedBox(height: 23),
      Row(
        children: [
          const Text(
            'Your passwords',
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: AppTheme.ink,
            ),
          ),
          const Spacer(),
          Text('$total items', style: const TextStyle(color: AppTheme.muted)),
        ],
      ),
      const SizedBox(height: 11),
      LayoutBuilder(
        builder: (context, constraints) {
          const gap = 14.0;
          final largestWidth = (constraints.maxWidth - gap) / 2;
          final groups = _groupPasswords(filtered);
          const tileColors = [
            Color(0xFF67DCC8),
            Color(0xFF9D8BFF),
            Color(0xFFFF9D71),
            Color(0xFF78B8FF),
            Color(0xFFF2C66D),
            Color(0xFFEF83B5),
          ];
          return Wrap(
            alignment: WrapAlignment.center,
            spacing: gap,
            runSpacing: 16,
            children: [
              for (var index = 0; index < groups.length; index++)
                EntryTile(
                  entries: groups[index],
                  width: largestWidth,
                  height: 154,
                  tilt: 0,
                  colorOverride: tileColors[index % tileColors.length],
                  onEdit: (entry) => _editEntry(repository, entry),
                  onDelete: (entry) => _deleteEntry(repository, entry),
                ),
            ],
          );
        },
      ),
      if (filtered.isEmpty)
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            total == 0
                ? 'Your vault is ready. Add your first password.'
                : 'No matching passwords.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.muted),
          ),
        ),
      const SizedBox(height: 5),
      Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          border: Border.all(color: AppTheme.line),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Row(
          children: [
            Icon(Icons.tips_and_updates_outlined, color: AppTheme.teal),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Your vault entries are private to the signed-in account.',
                style: TextStyle(
                  color: AppTheme.ink,
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ),
      if (_autofillStatusLoaded && _autofillSupported && _autofillEnabled) ...[
        const SizedBox(height: 14),
        _AutofillSetupCard(
          supported: _autofillSupported,
          enabled: _autofillEnabled,
          onEnable: _enableAutofill,
        ),
      ],
    ],
  );

  List<List<VaultEntry>> _groupPasswords(List<VaultEntry> entries) {
    final grouped = <String, List<VaultEntry>>{};
    for (final entry in entries) {
      final key = _platformKey(entry.title);
      (grouped[key] ??= []).add(entry);
    }
    return grouped.values.toList(growable: false);
  }

  String _platformKey(String title) {
    var value = title.trim().toLowerCase();
    value = value.replaceFirst(RegExp(r'^https?://'), '').split('/').first;
    value = value.replaceFirst(RegExp(r'^www\.'), '');
    var parts = value.split('.');
    const subdomains = {
      'accounts',
      'account',
      'login',
      'auth',
      'm',
      'mail',
      'id',
    };
    if (parts.length > 1 && subdomains.contains(parts.first)) {
      parts = parts.skip(1).toList(growable: false);
    }
    const commonTlds = {'com', 'net', 'org', 'edu', 'gov', 'io', 'co', 'app'};
    if (parts.length > 1 && commonTlds.contains(parts.last)) {
      value = parts[parts.length - 2];
    } else if (parts.length > 1) {
      value = parts.first;
    } else {
      value = parts.first;
    }
    return value;
  }

  Widget _vaultError(Object? error) => Center(
    child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_outlined, size: 42, color: AppTheme.teal),
          const SizedBox(height: 12),
          const Text(
            'Could not load your vault',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 18,
              color: AppTheme.ink,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            error is FirebaseException
                ? _friendlyFirestoreError(error)
                : 'Check your connection and Firestore configuration.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppTheme.muted),
          ),
          const SizedBox(height: 10),
          TextButton(
            onPressed: () => setState(() {}),
            child: const Text('Try again'),
          ),
        ],
      ),
    ),
  );

  Widget _simpleTab() => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          _tab == 1 ? Icons.shield_outlined : Icons.settings_outlined,
          size: 42,
          color: AppTheme.teal,
        ),
        const SizedBox(height: 10),
        Text(
          _tab == 1 ? 'Security overview' : 'Settings',
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 20,
            color: AppTheme.ink,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Coming soon in your Orbit vault.',
          style: TextStyle(color: AppTheme.muted),
        ),
      ],
    ),
  );

  Widget _settings() => ListView(
    padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
    children: [
      const Text(
        'Settings',
        style: TextStyle(
          color: AppTheme.ink,
          fontWeight: FontWeight.w800,
          fontSize: 26,
          letterSpacing: -.5,
        ),
      ),
      const SizedBox(height: 7),
      const Text(
        'Manage how Orbit works on this device.',
        style: TextStyle(color: AppTheme.muted, fontSize: 13),
      ),
      const SizedBox(height: 26),
      const Text(
        'PASSWORD AUTOFILL',
        style: TextStyle(
          color: AppTheme.muted,
          fontSize: 10,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
        ),
      ),
      const SizedBox(height: 10),
      if (!_autofillStatusLoaded)
        const Center(child: CircularProgressIndicator())
      else
        _AutofillSetupCard(
          supported: _autofillSupported,
          enabled: _autofillEnabled,
          onEnable: _enableAutofill,
        ),
      const SizedBox(height: 8),
      const Text(
        'Android keeps this choice in system settings. Orbit checks the current setting whenever this page opens.',
        style: TextStyle(color: AppTheme.muted, fontSize: 11, height: 1.45),
      ),
    ],
  );
}

class _AutofillSetupCard extends StatelessWidget {
  const _AutofillSetupCard({
    required this.supported,
    required this.enabled,
    required this.onEnable,
  });

  final bool supported;
  final bool enabled;
  final VoidCallback onEnable;

  @override
  Widget build(BuildContext context) {
    final active = supported && enabled;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: active ? const Color(0xFF142723) : AppTheme.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: active ? const Color(0xFF356A5D) : AppTheme.line,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: active ? const Color(0xFF214A40) : const Color(0xFF302A4A),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              active ? Icons.check_rounded : Icons.auto_awesome_rounded,
              color: active ? const Color(0xFF71E1CE) : AppTheme.teal,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  !supported
                      ? 'Autofill unavailable'
                      : active
                      ? 'Autofill is on'
                      : 'Set up password autofill',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppTheme.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  active
                      ? 'Orbit Vault can suggest saved logins in supported apps and browsers.'
                      : supported
                      ? 'Choose Orbit Vault in Android settings to get password suggestions and save prompts in compatible apps and browsers.'
                      : 'Install Orbit Vault on an Android 8 or later device to use system Autofill.',
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
          if (supported) ...[
            const SizedBox(width: 8),
            enabled
                ? OutlinedButton.icon(
                    onPressed: onEnable,
                    icon: const Icon(Icons.tune_rounded),
                    label: const Text('Manage'),
                  )
                : FilledButton.icon(
                    onPressed: onEnable,
                    icon: const Icon(Icons.password_rounded),
                    label: const Text('Enable'),
                  ),
          ],
        ],
      ),
    );
  }
}
