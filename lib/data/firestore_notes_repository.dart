import 'dart:async';
import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/firestore_collections.dart';
import '../models/orbit_note.dart';

/// Local notes are the source of truth. Firestore is updated asynchronously
/// after local writes, and pending notes are retried when the app is opened.
class FirestoreNotesRepository {
  static const _widgetChannel = MethodChannel(
    'com.orbitvault.app/notes/widget-data',
  );
  FirestoreNotesRepository({
    required this.user,
    FirebaseFirestore? firestore,
    SharedPreferencesAsync? localStore,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _localStore = localStore ?? SharedPreferencesAsync();

  final User user;
  final FirebaseFirestore _firestore;
  final SharedPreferencesAsync _localStore;
  final Map<String, OrbitNote> _notes = {};
  final StreamController<List<OrbitNote>> _changes =
      StreamController<List<OrbitNote>>.broadcast(sync: true);
  final Set<String> _syncing = {};
  final Map<String, Timer> _syncTimers = {};
  Future<void>? _initializing;
  Future<void>? _legacyMigration;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _cloudSubscription;

  CollectionReference<Map<String, dynamic>> get _notesCollection =>
      _firestore.collection(FirestoreCollections.notes);

  String get _prefix => 'orbit_notes_v1_${user.uid}_';
  String get _indexKey => '${_prefix}index';
  String _noteKey(String id) => '${_prefix}note_$id';
  String _blockKey(String noteId, String blockId) =>
      '${_prefix}block_${noteId}_$blockId';
  String _cloudId(String noteId) => '${user.uid}_$noteId';

  Stream<List<OrbitNote>> watchNotes() async* {
    await initialize();
    yield _visibleNotes;
    yield* _changes.stream;
  }

  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    await _loadLocalNotes();
    _emit();
    unawaited(_updateWidgetCatalog());
    _listenForCloudChanges();
    _legacyMigration = _migrateLegacyNotes();
    unawaited(_legacyMigration);
    unawaited(syncPending());
  }

  Future<void> _migrateLegacyNotes() async {
    final legacy = _firestore
        .collection(FirestoreCollections.users)
        .doc(user.uid)
        .collection(FirestoreCollections.notes);
    try {
      final oldNotes = await legacy
          .where('ownerUid', isEqualTo: user.uid)
          .get();
      for (final old in oldNotes.docs) {
        final oldData = old.data();
        final noteId = oldData['noteId'] as String? ?? old.id;
        final target = _notesCollection.doc(_cloudId(noteId));
        final existing = await target.get();
        if (!existing.exists) {
          final oldBlocks = await old.reference
              .collection(FirestoreCollections.noteBlocks)
              .where('ownerUid', isEqualTo: user.uid)
              .get();
          await target.set({
            ...oldData,
            'ownerUid': user.uid,
            'ownerEmail': user.email ?? '',
            'noteId': noteId,
          });
          final writes = [
            for (final block in oldBlocks.docs)
              _NoteWrite(
                target
                    .collection(FirestoreCollections.noteBlocks)
                    .doc(block.id),
                {
                  ...block.data(),
                  'ownerUid': user.uid,
                  // Blocks live under the prefixed cloud note document
                  // (`{uid}_{noteId}`), so their noteId must match that path.
                  'noteId': target.id,
                },
              ),
          ];
          await _commitBlocks(writes);
        }
        final blocks = await old.reference
            .collection(FirestoreCollections.noteBlocks)
            .where('ownerUid', isEqualTo: user.uid)
            .get();
        await _commitBlocks([
          for (final block in blocks.docs) _NoteWrite(block.reference, null),
        ]);
        await old.reference.delete();
      }
    } catch (error) {
      // The old copy stays available and migration retries on the next launch.
      debugPrint('Orbit notes migration is pending: $error');
    }
  }

  List<OrbitNote> get _visibleNotes =>
      _notes.values.where((note) => !note.deleted).toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  Future<void> _loadLocalNotes() async {
    final noteIds = await _localStore.getStringList(_indexKey) ?? const [];
    for (final noteId in noteIds) {
      final json = await _localStore.getString(_noteKey(noteId));
      if (json == null) continue;
      try {
        final data = Map<String, dynamic>.from(jsonDecode(json) as Map);
        final blockIds = (data['blockIds'] as List? ?? const [])
            .whereType<String>();
        final blocks = <OrbitNoteBlock>[];
        for (final blockId in blockIds) {
          final blockJson = await _localStore.getString(
            _blockKey(noteId, blockId),
          );
          if (blockJson == null) continue;
          blocks.add(
            OrbitNoteBlock.fromLocalMap(
              Map<String, dynamic>.from(jsonDecode(blockJson) as Map),
            ),
          );
        }
        blocks.sort((a, b) => a.position.compareTo(b.position));
        _notes[noteId] = OrbitNote.fromLocalMap(data, blocks);
      } catch (_) {
        // A damaged local record should not prevent other notes from opening.
      }
    }
  }

  Future<String> saveNote({
    required String noteId,
    required String title,
    required List<OrbitNoteBlock> blocks,
    DateTime? createdAt,
  }) async {
    await initialize();
    if (blocks.length > 250) {
      throw StateError('A note can contain up to 250 text and image blocks.');
    }
    final now = DateTime.now();
    final previous = _notes[noteId];
    final note = OrbitNote(
      id: noteId,
      title: title.trim(),
      createdAt: createdAt ?? previous?.createdAt ?? now,
      updatedAt: now,
      blocks: [
        for (var index = 0; index < blocks.length; index++)
          OrbitNoteBlock(
            id: blocks[index].id,
            kind: blocks[index].kind,
            content: blocks[index].content,
            position: index,
          ),
      ],
    );
    await _saveLocal(note);
    _notes[noteId] = note;
    _emit();
    unawaited(_updateWidgetCatalog());
    _scheduleCloudSync(noteId);
    return noteId;
  }

  Future<List<OrbitNoteBlock>> loadBlocks(String noteId) async {
    await initialize();
    return List.unmodifiable(_notes[noteId]?.blocks ?? const []);
  }

  Future<void> deleteNote(String noteId) async {
    await initialize();
    final note = _notes[noteId];
    if (note == null) return;
    final tombstone = note.copyWith(deleted: true, syncPending: true);
    await _saveLocal(tombstone);
    _notes[noteId] = tombstone;
    _emit();
    unawaited(_updateWidgetCatalog());
    _scheduleCloudSync(noteId);
  }

  Future<OrbitNote?> getNote(String noteId) async {
    await initialize();
    final local = _notes[noteId];
    if (local != null && !local.deleted) return local;
    final remote = await _notesCollection.doc(_cloudId(noteId)).get();
    if (!remote.exists) return null;
    final blockSnapshot = await remote.reference
        .collection(FirestoreCollections.noteBlocks)
        .where('ownerUid', isEqualTo: user.uid)
        .get();
    final blocks = blockSnapshot.docs.map(OrbitNoteBlock.fromDocument).toList()
      ..sort((a, b) => a.position.compareTo(b.position));
    final note = OrbitNote.fromRemote(
      noteId,
      remote.data() ?? const <String, dynamic>{},
      blocks,
    );
    await _saveLocal(note);
    _notes[noteId] = note;
    _emit();
    unawaited(_updateWidgetCatalog());
    return note;
  }

  Future<void> _updateWidgetCatalog() async {
    final catalog = _visibleNotes
        .map((note) {
          final text = note.blocks
              .where((block) => block.kind == 'text')
              .map((block) => block.content.trim())
              .where((item) => item.isNotEmpty)
              .join('  Â·  ');
          final decorations = [
            if (note.blocks.any((block) => block.kind == 'image'))
              'Photo attached',
            if (note.blocks.any((block) => block.kind == 'audio'))
              'Voice note attached',
          ].join('  Â·  ');
          final previewText = [
            text,
            decorations,
          ].where((item) => item.isNotEmpty).join('\n');
          final preview = String.fromCharCodes(previewText.runes.take(450));
          return <String, String>{
            'id': note.id,
            'title': note.title.isEmpty ? 'Untitled note' : note.title,
            'preview': preview,
          };
        })
        .toList(growable: false);
    try {
      await _widgetChannel.invokeMethod<void>('updateCatalog', catalog);
    } on MissingPluginException {
      // Notes remain available on web and other non-Android targets.
    } on PlatformException {
      // The launcher widget must not block a local save.
    }
  }

  Future<void> syncPending() async {
    await initialize();
    await _legacyMigration;
    await Future.wait(
      _notes.values
          .where((item) => item.syncPending)
          .map((note) => _syncOne(note.id)),
    );
  }

  Future<void> _saveLocal(OrbitNote note) async {
    final previousIds = await _localStore.getStringList(_indexKey) ?? const [];
    final ids = {...previousIds, note.id}.toList(growable: false);

    // Blocks are stored separately so editing one note does not rewrite a
    // single large preferences value containing every note and image.
    for (final block in note.blocks) {
      await _localStore.setString(
        _blockKey(note.id, block.id),
        jsonEncode(block.toLocalMap()),
      );
    }
    final previousJson = await _localStore.getString(_noteKey(note.id));
    if (previousJson != null) {
      try {
        final old = Map<String, dynamic>.from(jsonDecode(previousJson) as Map);
        final currentIds = note.blocks.map((block) => block.id).toSet();
        for (final oldId
            in (old['blockIds'] as List? ?? const []).whereType<String>()) {
          if (!currentIds.contains(oldId)) {
            await _localStore.remove(_blockKey(note.id, oldId));
          }
        }
      } catch (_) {
        // Replacing an unreadable index entry with this valid snapshot is safe.
      }
    }
    await _localStore.setString(
      _noteKey(note.id),
      jsonEncode(note.toLocalMap()),
    );
    await _localStore.setStringList(_indexKey, ids);
  }

  void _scheduleCloudSync(String noteId) {
    _syncTimers.remove(noteId)?.cancel();
    _syncTimers[noteId] = Timer(const Duration(milliseconds: 900), () {
      _syncTimers.remove(noteId);
      unawaited(_syncOne(noteId));
    });
  }

  Future<void> _syncOne(String noteId) async {
    if (!_syncing.add(noteId)) return;
    try {
      final note = _notes[noteId];
      if (note == null || !note.syncPending) return;
      final noteRef = _notesCollection.doc(_cloudId(noteId));

      if (note.deleted) {
        final remote = await noteRef.get();
        if (remote.exists) {
          final blocks = await noteRef
              .collection(FirestoreCollections.noteBlocks)
              .where('ownerUid', isEqualTo: user.uid)
              .get();
          await _commitBlocks([
            for (final block in blocks.docs) _NoteWrite(block.reference, null),
          ]);
          await noteRef.delete();
        }
        await _removeLocal(noteId, note.blocks);
        _notes.remove(noteId);
        _emit();
        unawaited(_updateWidgetCatalog());
        return;
      }

      await noteRef.set({
        'ownerUid': user.uid,
        'ownerEmail': user.email ?? '',
        'noteId': note.id,
        'kind': 'note',
        'title': note.title,
        'createdAt': Timestamp.fromDate(note.createdAt),
        'updatedAt': Timestamp.fromDate(note.updatedAt),
        'createdAtMs': note.createdAt.millisecondsSinceEpoch,
        'updatedAtMs': note.updatedAt.millisecondsSinceEpoch,
      }, SetOptions(merge: true));

      final oldBlocks = await noteRef
          .collection(FirestoreCollections.noteBlocks)
          .where('ownerUid', isEqualTo: user.uid)
          .get();
      final desiredIds = note.blocks.map((block) => block.id).toSet();
      final writes = <_NoteWrite>[];
      for (final block in note.blocks) {
        writes.add(
          _NoteWrite(
            noteRef.collection(FirestoreCollections.noteBlocks).doc(block.id),
            {
              'ownerUid': user.uid,
              // Firestore rules bind each block to its parent document ID.
              'noteId': noteRef.id,
              'kind': block.kind,
              'content': block.content,
              'position': block.position,
              'updatedAt': Timestamp.fromDate(note.updatedAt),
            },
          ),
        );
      }
      for (final old in oldBlocks.docs) {
        if (!desiredIds.contains(old.id)) {
          writes.add(_NoteWrite(old.reference, null));
        }
      }
      await _commitBlocks(writes);

      final current = _notes[noteId];
      if (current != null &&
          current.updatedAt.isAtSameMomentAs(note.updatedAt) &&
          !current.deleted) {
        final synced = current.copyWith(syncPending: false);
        await _saveLocal(synced);
        _notes[noteId] = synced;
        _emit();
        unawaited(_updateWidgetCatalog());
      }
    } catch (error) {
      // Local copy stays intact. The next edit, app resume, or app launch
      // retries cloud synchronization without interrupting note editing.
      debugPrint('Orbit notes cloud sync is pending: $error');
    } finally {
      _syncing.remove(noteId);
    }
  }

  Future<void> _commitBlocks(List<_NoteWrite> writes) async {
    for (var start = 0; start < writes.length; start += 8) {
      final batch = _firestore.batch();
      final end = (start + 8).clamp(0, writes.length).toInt();
      for (final write in writes.sublist(start, end)) {
        if (write.data == null) {
          batch.delete(write.reference);
        } else {
          batch.set(write.reference, write.data!);
        }
      }
      await batch.commit();
    }
  }

  void _listenForCloudChanges() {
    if (_cloudSubscription != null) return;
    _cloudSubscription = _notesCollection
        .where('ownerUid', isEqualTo: user.uid)
        .snapshots()
        .listen(
          (snapshot) {
            for (final document in snapshot.docs) {
              unawaited(_mergeCloudNote(document));
            }
          },
          onError: (Object error) {
            // Local notes remain available while offline or while the server
            // is unreachable; syncPending will retry on the next app launch.
            debugPrint('Orbit notes cloud listener is waiting: $error');
          },
        );
  }

  Future<void> _mergeCloudNote(
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) async {
    try {
      final data = document.data();
      final noteId = data['noteId'] as String?;
      if (noteId == null || noteId.isEmpty) return;
      final local = _notes[noteId];
      if (local?.deleted == true || local?.syncPending == true) return;
      final remoteUpdated = (data['updatedAtMs'] as num?)?.toInt() ?? 0;
      if (local != null &&
          local.updatedAt.millisecondsSinceEpoch >= remoteUpdated) {
        return;
      }
      final blockSnapshot = await document.reference
          .collection(FirestoreCollections.noteBlocks)
          .where('ownerUid', isEqualTo: user.uid)
          .get();
      final blocks =
          blockSnapshot.docs.map(OrbitNoteBlock.fromDocument).toList()
            ..sort((a, b) => a.position.compareTo(b.position));
      final note = OrbitNote.fromRemote(noteId, data, blocks);
      await _saveLocal(note);
      _notes[noteId] = note;
      _emit();
      unawaited(_updateWidgetCatalog());
    } catch (error) {
      // A broken cloud record should not hide or replace the local copy.
      debugPrint('Orbit notes could not download a cloud update: $error');
    }
  }

  Future<void> _removeLocal(String noteId, List<OrbitNoteBlock> blocks) async {
    for (final block in blocks) {
      await _localStore.remove(_blockKey(noteId, block.id));
    }
    await _localStore.remove(_noteKey(noteId));
    final ids = await _localStore.getStringList(_indexKey) ?? const [];
    await _localStore.setStringList(
      _indexKey,
      ids.where((id) => id != noteId).toList(growable: false),
    );
  }

  void _emit() {
    if (!_changes.isClosed) _changes.add(_visibleNotes);
  }

  Future<void> dispose() async {
    for (final timer in _syncTimers.values) {
      timer.cancel();
    }
    await _cloudSubscription?.cancel();
    await _changes.close();
  }
}

class _NoteWrite {
  const _NoteWrite(this.reference, this.data);

  final DocumentReference<Map<String, dynamic>> reference;
  final Map<String, Object?>? data;
}
