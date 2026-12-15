import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

import '../core/constants/firestore_collections.dart';
import '../models/vault_entry.dart';

/// A signed-in user's vault uses the top-level vault service collection.
class FirestoreVaultRepository {
  FirestoreVaultRepository({FirebaseFirestore? firestore, User? user})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _user = user ?? FirebaseAuth.instance.currentUser;

  final FirebaseFirestore _firestore;
  final User? _user;

  User get _requiredUser {
    final user = _user;
    if (user == null) throw StateError('Sign in to access your vault.');
    return user;
  }

  CollectionReference<Map<String, dynamic>> get _passwords =>
      _firestore.collection(FirestoreCollections.vault);

  Stream<List<VaultEntry>> watchEntries() {
    unawaited(migrateLegacyEntries());
    return _passwords
        .where('ownerUid', isEqualTo: _requiredUser.uid)
        .snapshots()
        .map((snapshot) {
          final docs =
              snapshot.docs
                  .where(
                    (doc) =>
                        doc.id != '_onboarding' &&
                        doc.data()['kind'] != 'onboarding',
                  )
                  .toList()
                ..sort((left, right) {
                  final leftUpdatedAt = left.data()['updatedAt'];
                  final rightUpdatedAt = right.data()['updatedAt'];
                  if (leftUpdatedAt is Timestamp &&
                      rightUpdatedAt is Timestamp) {
                    return rightUpdatedAt.compareTo(leftUpdatedAt);
                  }
                  if (leftUpdatedAt is Timestamp) return -1;
                  if (rightUpdatedAt is Timestamp) return 1;
                  return left.id.compareTo(right.id);
                });
          return docs.map(_fromDoc).toList();
        });
  }

  /// Moves old records only after each destination write succeeds. Passwords
  /// are no longer created or updated beneath users/{uid}.
  Future<void> migrateLegacyEntries() async {
    final user = _requiredUser;
    final legacy = _firestore
        .collection(FirestoreCollections.users)
        .doc(user.uid)
        .collection(FirestoreCollections.legacyPasswords);
    try {
      final oldRecords = await legacy.get();
      final records = oldRecords.docs
          .where(
            (doc) =>
                doc.id != '_onboarding' && doc.data()['kind'] != 'onboarding',
          )
          .toList();
      for (var start = 0; start < records.length; start += 100) {
        final batch = _firestore.batch();
        final group = records.skip(start).take(100).toList();
        var hasDestinationWrites = false;
        for (final old in group) {
          final target = _passwords.doc('${user.uid}_${old.id}');
          final existing = await target.get();
          if (!existing.exists) {
            hasDestinationWrites = true;
            batch.set(target, {
              ...old.data(),
              'ownerUid': user.uid,
              'ownerEmail': user.email ?? '',
            });
          }
        }
        if (hasDestinationWrites) await batch.commit();
        final remove = _firestore.batch();
        for (final old in group) {
          remove.delete(old.reference);
        }
        await remove.commit();
      }
    } catch (error) {
      // Migration is retried when the vault opens again; the legacy copy stays
      // untouched whenever the destination write cannot be confirmed.
      debugPrint('Orbit Vault migration is pending: $error');
    }
  }

  Future<String> create(VaultEntry entry) async {
    final user = _requiredUser;
    final now = FieldValue.serverTimestamp();
    final doc = await _passwords.add({
      ..._entryFields(entry),
      'ownerUid': user.uid,
      'ownerEmail': user.email,
      'createdAt': now,
      'updatedAt': now,
    });
    return doc.id;
  }

  Future<void> update(VaultEntry entry) async {
    final id = entry.id;
    if (id == null || id.isEmpty) throw ArgumentError('Entry id is required.');
    final user = _requiredUser;
    await _passwords.doc(id).update({
      ..._entryFields(entry),
      'ownerUid': user.uid,
      'ownerEmail': user.email,
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> delete(String id) async {
    if (id.isEmpty) throw ArgumentError('Entry id is required.');
    await _passwords.doc(id).delete();
  }

  Map<String, dynamic> _entryFields(VaultEntry entry) => {
    'title': entry.title,
    'username': entry.username,
    'password': entry.password,
    'category': entry.category,
    'icon': entry.icon,
    'color': entry.color,
  };

  VaultEntry _fromDoc(QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final data = doc.data();
    return VaultEntry(
      id: doc.id,
      title: data['title'] as String? ?? 'Untitled',
      username: data['username'] as String? ?? '',
      password: data['password'] as String? ?? '',
      category: data['category'] as String? ?? 'Personal',
      icon: data['icon'] as String? ?? '?',
      color: (data['color'] as num?)?.toInt() ?? 0xFF16A892,
    );
  }
}
