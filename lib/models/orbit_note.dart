import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';

String createOrbitNoteId() {
  final random = Random.secure();
  return '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
      '${random.nextInt(1 << 32).toRadixString(36)}';
}

class OrbitNote {
  const OrbitNote({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    required this.blocks,
    this.syncPending = true,
    this.deleted = false,
  });

  final String id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<OrbitNoteBlock> blocks;
  final bool syncPending;
  final bool deleted;

  OrbitNote copyWith({
    String? title,
    DateTime? updatedAt,
    List<OrbitNoteBlock>? blocks,
    bool? syncPending,
    bool? deleted,
  }) => OrbitNote(
    id: id,
    title: title ?? this.title,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    blocks: blocks ?? this.blocks,
    syncPending: syncPending ?? this.syncPending,
    deleted: deleted ?? this.deleted,
  );

  Map<String, Object?> toLocalMap() => {
    'id': id,
    'title': title,
    'createdAtMs': createdAt.millisecondsSinceEpoch,
    'updatedAtMs': updatedAt.millisecondsSinceEpoch,
    'blockIds': blocks.map((block) => block.id).toList(growable: false),
    'syncPending': syncPending,
    'deleted': deleted,
  };

  factory OrbitNote.fromLocalMap(
    Map<String, dynamic> data,
    List<OrbitNoteBlock> blocks,
  ) {
    final now = DateTime.now();
    return OrbitNote(
      id: data['id'] as String,
      title: data['title'] as String? ?? '',
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        (data['createdAtMs'] as num?)?.toInt() ?? now.millisecondsSinceEpoch,
      ),
      updatedAt: DateTime.fromMillisecondsSinceEpoch(
        (data['updatedAtMs'] as num?)?.toInt() ?? now.millisecondsSinceEpoch,
      ),
      blocks: blocks,
      syncPending: data['syncPending'] != false,
      deleted: data['deleted'] == true,
    );
  }

  factory OrbitNote.fromRemote(
    String id,
    Map<String, dynamic> data,
    List<OrbitNoteBlock> blocks,
  ) {
    final now = DateTime.now();
    final createdAtMs = (data['createdAtMs'] as num?)?.toInt();
    final updatedAtMs = (data['updatedAtMs'] as num?)?.toInt();
    final createdTimestamp = data['createdAt'];
    final updatedTimestamp = data['updatedAt'];
    return OrbitNote(
      id: data['noteId'] as String? ?? id,
      title: data['title'] as String? ?? '',
      createdAt: createdAtMs != null
          ? DateTime.fromMillisecondsSinceEpoch(createdAtMs)
          : createdTimestamp is Timestamp
          ? createdTimestamp.toDate()
          : now,
      updatedAt: updatedAtMs != null
          ? DateTime.fromMillisecondsSinceEpoch(updatedAtMs)
          : updatedTimestamp is Timestamp
          ? updatedTimestamp.toDate()
          : now,
      blocks: blocks,
      syncPending: false,
    );
  }
}

class OrbitNoteBlock {
  const OrbitNoteBlock({
    required this.id,
    required this.kind,
    required this.content,
    required this.position,
  });

  final String id;
  final String kind;
  final String content;
  final int position;

  Map<String, Object?> toLocalMap() => {
    'id': id,
    'kind': kind,
    'content': content,
    'position': position,
  };

  factory OrbitNoteBlock.fromLocalMap(Map<String, dynamic> data) =>
      OrbitNoteBlock(
        id: data['id'] as String,
        kind: data['kind'] as String? ?? 'text',
        content: data['content'] as String? ?? '',
        position: (data['position'] as num?)?.toInt() ?? 0,
      );

  factory OrbitNoteBlock.fromDocument(
    QueryDocumentSnapshot<Map<String, dynamic>> document,
  ) {
    final data = document.data();
    return OrbitNoteBlock(
      id: document.id,
      kind: data['kind'] as String? ?? 'text',
      content: data['content'] as String? ?? '',
      position: (data['position'] as num?)?.toInt() ?? 0,
    );
  }
}
