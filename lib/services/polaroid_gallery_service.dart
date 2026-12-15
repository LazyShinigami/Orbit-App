import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lightweight local Polaroid gallery used by the home-screen widgets.
///
/// The full-resolution Polaroid still goes to the phone gallery through Gal.
/// This store keeps only a small app-private copy so a widget can render a
/// recent or favourite shot. Media is never exposed publicly.
class PolaroidGalleryService {
  PolaroidGalleryService({SharedPreferencesAsync? store})
    : _store = store ?? SharedPreferencesAsync();

  final SharedPreferencesAsync _store;

  String _key(String uid) => 'orbit_polaroid_gallery_v1_$uid';

  Future<List<PolaroidPhoto>> recent(String uid, {int limit = 12}) async {
    final items = await _load(uid);
    return items.take(limit).toList(growable: false);
  }

  Future<List<PolaroidPhoto>> favourites(String uid, {int limit = 12}) async {
    final items = await _load(uid);
    final marked = items.where((item) => item.favourite).toList();
    if (marked.isNotEmpty) return marked.take(limit).toList(growable: false);
    // A new user still gets a meaningful widget: the latest shot stands in
    // until they mark a favourite.
    return items.take(limit).toList(growable: false);
  }

  Future<PolaroidPhoto> recordSaved(
    String uid,
    Uint8List bytes, {
    required String caption,
  }) async {
    final directory = Directory(
      '${(await getApplicationDocumentsDirectory()).path}'
      '${Platform.pathSeparator}orbit_polaroid_widget',
    );
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    final now = DateTime.now();
    final id = now.microsecondsSinceEpoch.toRadixString(36);
    final file = File('${directory.path}${Platform.pathSeparator}$id.png');
    await file.writeAsBytes(bytes, flush: true);
    final previous = await _load(uid);
    final item = PolaroidPhoto(
      id: id,
      caption: caption.trim(),
      createdAt: now,
      imagePath: file.path,
      favourite: previous.isEmpty,
    );
    final next = [item, ...previous].take(24).toList();
    final removed = previous.length + 1 - next.length;
    for (var index = 0; index < removed; index++) {
      final stale = previous[previous.length - 1 - index];
      try {
        final staleFile = File(stale.imagePath);
        if (await staleFile.exists()) await staleFile.delete();
      } catch (_) {
        // A stale private thumbnail should never block a new save.
      }
    }
    await _write(uid, next);
    return item;
  }

  Future<void> setFavourite(String uid, String id, bool favourite) async {
    final items = await _load(uid);
    final next = [
      for (final item in items)
        item.id == id ? item.copyWith(favourite: favourite) : item,
    ];
    await _write(uid, next);
  }

  Future<void> clear(String uid) async {
    final items = await _load(uid);
    for (final item in items) {
      try {
        final file = File(item.imagePath);
        if (await file.exists()) await file.delete();
      } catch (_) {
        // Best effort.
      }
    }
    await _store.remove(_key(uid));
  }

  Future<List<PolaroidPhoto>> _load(String uid) async {
    final raw = await _store.getString(_key(uid));
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map(
            (value) => PolaroidPhoto.fromJson(Map<String, dynamic>.from(value)),
          )
          .where((item) => item.imagePath.isNotEmpty)
          .toList(growable: false);
    } catch (_) {
      return const [];
    }
  }

  Future<void> _write(String uid, List<PolaroidPhoto> items) =>
      _store.setString(
        _key(uid),
        jsonEncode(items.map((item) => item.toJson()).toList()),
      );
}

class PolaroidPhoto {
  const PolaroidPhoto({
    required this.id,
    required this.caption,
    required this.createdAt,
    required this.imagePath,
    this.favourite = false,
  });

  final String id;
  final String caption;
  final DateTime createdAt;
  final String imagePath;
  final bool favourite;

  PolaroidPhoto copyWith({String? caption, bool? favourite}) => PolaroidPhoto(
    id: id,
    caption: caption ?? this.caption,
    createdAt: createdAt,
    imagePath: imagePath,
    favourite: favourite ?? this.favourite,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'caption': caption,
    'createdAtMs': createdAt.millisecondsSinceEpoch,
    'imagePath': imagePath,
    'favourite': favourite,
  };

  factory PolaroidPhoto.fromJson(Map<String, dynamic> json) => PolaroidPhoto(
    id: (json['id'] ?? '').toString(),
    caption: (json['caption'] ?? '').toString(),
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      (json['createdAtMs'] as num?)?.toInt() ?? 0,
    ),
    imagePath: (json['imagePath'] ?? '').toString(),
    favourite: json['favourite'] == true,
  );

  Map<String, Object?> toWidgetMap() => {
    'id': id,
    'caption': caption,
    'date': _dateLabel(createdAt),
    'imagePath': imagePath,
  };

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
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }
}
