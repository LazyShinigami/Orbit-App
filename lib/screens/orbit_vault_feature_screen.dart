import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../auth/auth_user_provider.dart';
import '../core/constants/firestore_collections.dart';
import '../data/firestore_vault_repository.dart';
import '../models/vault_entry.dart';
import '../theme/app_theme.dart';
import 'first_password_screen.dart';
import 'vault_screen.dart';

class OrbitVaultFeatureScreen extends StatefulWidget {
  const OrbitVaultFeatureScreen({
    super.key,
    this.openAddPassword = false,
    this.copyEntryId,
  });

  final bool openAddPassword;
  final String? copyEntryId;

  @override
  State<OrbitVaultFeatureScreen> createState() =>
      _OrbitVaultFeatureScreenState();
}

class _OrbitVaultFeatureScreenState extends State<OrbitVaultFeatureScreen> {
  String? _repositoryUid;
  FirestoreVaultRepository? _repository;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _passwordsStream;
  late bool _openAddPassword;

  @override
  void initState() {
    super.initState();
    _openAddPassword = widget.openAddPassword;
  }

  FirestoreVaultRepository _forUser(AuthUserProvider authUser) {
    if (_repositoryUid != authUser.user.uid) {
      _repositoryUid = authUser.user.uid;
      _repository = FirestoreVaultRepository(user: authUser.user);
      _passwordsStream = FirebaseFirestore.instance
          .collection(FirestoreCollections.vault)
          .where('ownerUid', isEqualTo: authUser.user.uid)
          .snapshots();
    }
    return _repository!;
  }

  @override
  Widget build(BuildContext context) {
    final authUser = context.watch<AuthUserProvider>();
    final repository = _forUser(authUser);
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _passwordsStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) return _loadError();
        if (!snapshot.hasData) {
          return const Scaffold(
            body: Center(
              child: CircularProgressIndicator(color: AppTheme.teal),
            ),
          );
        }

        final hasPassword = snapshot.data!.docs.any((document) {
          final data = document.data();
          return document.id != '_onboarding' &&
              data['kind'] != 'onboarding' &&
              data['password'] is String;
        });
        if (!hasPassword) {
          final openForm = _openAddPassword;
          _openAddPassword = false;
          return FirstPasswordScreen(
            email: authUser.email,
            openFormOnLaunch: openForm,
            onSave: (VaultEntry entry) async {
              await repository.create(entry);
            },
          );
        }

        final openAddPassword = _openAddPassword;
        _openAddPassword = false;
        return VaultScreen(
          openAddPasswordOnLaunch: openAddPassword,
          copyEntryId: widget.copyEntryId,
        );
      },
    );
  }

  Widget _loadError() => Scaffold(
    appBar: AppBar(title: const Text('Orbit Vault')),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Could not load Orbit Vault',
              style: TextStyle(
                color: AppTheme.ink,
                fontSize: 18,
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Check your connection and vault access, then try again.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.muted),
            ),
            const SizedBox(height: 12),
            TextButton(
              onPressed: () => setState(() {
                _repositoryUid = null;
                _repository = null;
                _passwordsStream = null;
              }),
              child: const Text('Try again'),
            ),
          ],
        ),
      ),
    ),
  );
}
