import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../services/orbit_widget_bridge.dart';
import '../services/orbit_widget_sync_service.dart';
import '../services/polaroid_gallery_service.dart';
import '../theme/app_theme.dart';
import 'polaroid_camera_screen.dart';

/// Shows the Polaroids that were saved from the editor as an in-app collection.
///
/// The widget store keeps an app-private copy of every Polaroid; this screen is
/// the browsable surface for those copies. Photos are grouped by month so a
/// collection reads like a set of small albums rather than a flat camera roll.
class PolaroidCollectionScreen extends StatefulWidget {
  const PolaroidCollectionScreen({super.key, this.gallery});

  final PolaroidGalleryService? gallery;

  @override
  State<PolaroidCollectionScreen> createState() =>
      _PolaroidCollectionScreenState();
}

class _PolaroidCollectionScreenState extends State<PolaroidCollectionScreen> {
  late final PolaroidGalleryService _gallery;
  List<PolaroidPhoto> _photos = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _gallery = widget.gallery ?? PolaroidGalleryService();
    _reload();
  }

  Future<void> _reload() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final photos = await _gallery.recent(user.uid, limit: 200);
    if (!mounted) return;
    setState(() {
      _photos = photos;
      _loading = false;
    });
  }

  Future<void> _capture() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const PolaroidCameraScreen()),
    );
    await _reload();
  }

  Future<void> _setFavourite(PolaroidPhoto photo, bool favourite) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;
    await _gallery.setFavourite(user.uid, photo.id, favourite);
    await _reload();
    await OrbitWidgetSyncService.syncPolaroid(user);
    await OrbitWidgetBridge.refresh();
  }

  Map<DateTime, List<PolaroidPhoto>> _byMonth() {
    final groups = <DateTime, List<PolaroidPhoto>>{};
    for (final photo in _photos) {
      final month = DateTime(photo.createdAt.year, photo.createdAt.month);
      groups.putIfAbsent(month, () => []).add(photo);
    }
    return groups;
  }

  @override
  Widget build(BuildContext context) {
    final groups = _byMonth();
    final months = groups.keys.toList()..sort((a, b) => b.compareTo(a));

    return Scaffold(
      backgroundColor: AppTheme.canvas,
      appBar: AppBar(
        title: const Text('POLAROID COLLECTION'),
        backgroundColor: Colors.transparent,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _capture,
        backgroundColor: const Color(0xFFFFA9A0),
        foregroundColor: const Color(0xFF30212B),
        icon: const Icon(Icons.photo_camera_back_rounded),
        label: const Text('CAPTURE'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : months.isEmpty
          ? _EmptyCollection(onCapture: _capture)
          : ListView(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 96),
              children: [
                _CollectionHeader(count: _photos.length),
                for (final month in months) ...[
                  _MonthLabel(date: month, count: groups[month]!.length),
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          childAspectRatio: 0.74,
                        ),
                    itemCount: groups[month]!.length,
                    itemBuilder: (context, index) {
                      final photo = groups[month]![index];
                      return _PolaroidCard(
                        photo: photo,
                        onTap: () => _openViewer(photo),
                        onToggleFavourite: () =>
                            _setFavourite(photo, !photo.favourite),
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
    );
  }

  Future<void> _openViewer(PolaroidPhoto photo) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => _PolaroidViewerScreen(
          photo: photo,
          onSetFavourite: (favourite) => _setFavourite(photo, favourite),
        ),
      ),
    );
  }
}

class _CollectionHeader extends StatelessWidget {
  const _CollectionHeader({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'YOUR MOMENTS',
                  style: TextStyle(
                    color: AppTheme.muted,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  count == 1 ? '1 Polaroid saved' : '$count Polaroids saved',
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            decoration: BoxDecoration(
              color: AppTheme.surfaceRaised,
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: AppTheme.line),
            ),
            child: const Text(
              'PRIVATE',
              style: TextStyle(
                color: AppTheme.muted,
                fontSize: 8,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthLabel extends StatelessWidget {
  const _MonthLabel({required this.date, required this.count});

  final DateTime date;
  final int count;

  static const _months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, top: 4),
      child: Row(
        children: [
          Text(
            '${_months[date.month - 1]} ${date.year}'.toUpperCase(),
            style: const TextStyle(
              color: AppTheme.ink,
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.1,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            count == 1 ? '1 SHOT' : '$count SHOTS',
            style: const TextStyle(
              color: AppTheme.muted,
              fontSize: 8,
              fontWeight: FontWeight.w700,
              letterSpacing: .8,
            ),
          ),
        ],
      ),
    );
  }
}

class _PolaroidCard extends StatelessWidget {
  const _PolaroidCard({
    required this.photo,
    required this.onTap,
    required this.onToggleFavourite,
  });

  final PolaroidPhoto photo;
  final VoidCallback onTap;
  final VoidCallback onToggleFavourite;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xFFF1E9DA),
      borderRadius: BorderRadius.circular(5),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(7, 7, 7, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: _PolaroidImage(path: photo.imagePath),
                    ),
                    Positioned(
                      top: 4,
                      right: 4,
                      child: _FavouriteButton(
                        favourite: photo.favourite,
                        onPressed: onToggleFavourite,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(
                photo.caption.trim().isEmpty
                    ? 'A little moment'
                    : photo.caption,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xFF3B342B),
                  fontSize: 11,
                  height: 1.25,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FavouriteButton extends StatelessWidget {
  const _FavouriteButton({required this.favourite, required this.onPressed});

  final bool favourite;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.black.withValues(alpha: .38),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.all(5),
          child: Icon(
            favourite ? Icons.star_rounded : Icons.star_border_rounded,
            size: 16,
            color: favourite ? const Color(0xFFFFD166) : Colors.white,
          ),
        ),
      ),
    );
  }
}

class _PolaroidImage extends StatelessWidget {
  const _PolaroidImage({required this.path, this.fit = BoxFit.cover});

  final String path;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final file = File(path);
    if (path.trim().isEmpty) return const _MissingImage();
    return Image.file(
      file,
      fit: fit,
      cacheWidth: 900,
      errorBuilder: (_, _, _) => const _MissingImage(),
    );
  }
}

class _MissingImage extends StatelessWidget {
  const _MissingImage();

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      color: Color(0xFFD9CFBD),
      child: Center(
        child: Icon(
          Icons.broken_image_outlined,
          color: Color(0xFF8A7D68),
          size: 26,
        ),
      ),
    );
  }
}

class _EmptyCollection extends StatelessWidget {
  const _EmptyCollection({required this.onCapture});

  final VoidCallback onCapture;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.photo_library_outlined,
              color: AppTheme.muted,
              size: 48,
            ),
            const SizedBox(height: 16),
            const Text(
              'NO POLAROIDS YET',
              style: TextStyle(
                color: AppTheme.ink,
                fontSize: 13,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'A Polaroid you save from the editor is kept here as a '
              'private collection, separate from your phone gallery.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppTheme.muted, height: 1.5),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onCapture,
              icon: const Icon(Icons.photo_camera_back_rounded, size: 18),
              label: const Text('TAKE A POLAROID'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PolaroidViewerScreen extends StatefulWidget {
  const _PolaroidViewerScreen({
    required this.photo,
    required this.onSetFavourite,
  });

  final PolaroidPhoto photo;
  final Future<void> Function(bool favourite) onSetFavourite;

  @override
  State<_PolaroidViewerScreen> createState() => _PolaroidViewerScreenState();
}

class _PolaroidViewerScreenState extends State<_PolaroidViewerScreen> {
  late bool _favourite = widget.photo.favourite;
  bool _busy = false;

  Future<void> _toggleFavourite() async {
    if (_busy) return;
    setState(() => _busy = true);
    final next = !_favourite;
    setState(() => _favourite = next);
    try {
      await widget.onSetFavourite(next);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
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
    return '${months[date.month - 1]} ${date.day}, ${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          IconButton(
            tooltip: _favourite
                ? 'Remove from favourites'
                : 'Add to favourites',
            onPressed: _busy ? null : _toggleFavourite,
            icon: Icon(
              _favourite ? Icons.star_rounded : Icons.star_border_rounded,
              color: _favourite ? const Color(0xFFFFD166) : Colors.white70,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: InteractiveViewer(
                  minScale: .8,
                  maxScale: 4,
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 18),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF1E9DA),
                        borderRadius: BorderRadius.circular(4),
                        boxShadow: const [
                          BoxShadow(
                            color: Colors.black54,
                            blurRadius: 28,
                            offset: Offset(0, 14),
                          ),
                        ],
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: AspectRatio(
                          aspectRatio: .78,
                          child: _PolaroidImage(
                            path: widget.photo.imagePath,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Column(
                children: [
                  if (widget.photo.caption.trim().isNotEmpty) ...[
                    Text(
                      widget.photo.caption,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Text(
                    _dateLabel(widget.photo.createdAt),
                    style: const TextStyle(
                      color: Colors.white54,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
