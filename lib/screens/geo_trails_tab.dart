import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/utils/geo_formatters.dart';
import '../models/geo_scrapbook.dart';
import '../services/geo_scrapbook_service.dart';
import '../theme/app_theme.dart';
import 'geo_scrapbook_widgets.dart';

class GeoTrailsTab extends StatefulWidget {
  const GeoTrailsTab({
    super.key,
    required this.service,
    required this.memories,
    required this.collections,
    required this.onOpenMemory,
  });

  final GeoScrapbookService service;
  final List<GeoMemory> memories;
  final List<GeoCollection> collections;
  final void Function(GeoMemory) onOpenMemory;

  @override
  State<GeoTrailsTab> createState() => _GeoTrailsTabState();
}

class _GeoTrailsTabState extends State<GeoTrailsTab> {
  String? _collectionId;

  GeoCollection? get _collection {
    for (final collection in widget.collections) {
      if (collection.id == _collectionId) return collection;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    if (widget.collections.isNotEmpty) {
      _collectionId = widget.collections.first.id;
    }
  }

  @override
  void didUpdateWidget(covariant GeoTrailsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_collectionId == null ||
        !widget.collections.any(
          (collection) => collection.id == _collectionId,
        )) {
      _collectionId = widget.collections.isEmpty
          ? null
          : widget.collections.first.id;
    }
  }

  List<GeoMemory> _trailMemories() {
    final collection = _collection;
    if (collection == null) return const [];
    final ids = collection.memoryIds.toSet();
    final trail = widget.memories.where((memory) {
      return ids.contains(memory.id) &&
          memory.hasLocation &&
          memory.capturedAt != null;
    }).toList();
    trail.sort((a, b) => a.capturedAt!.compareTo(b.capturedAt!));
    return trail;
  }

  Future<void> _showPoint(List<GeoMemory> memories) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                memories.first.locationName.trim().isEmpty
                    ? 'Trail location'
                    : memories.first.locationName,
                style: const TextStyle(
                  color: AppTheme.ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${memories.length} memor'
                '${memories.length == 1 ? 'y' : 'ies'} · '
                '${geoDateLabel(memories.first.capturedAt, withTime: true)}',
                style: const TextStyle(color: AppTheme.muted, fontSize: 10),
              ),
              const SizedBox(height: 8),
              ...memories.map(
                (memory) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 50,
                      height: 50,
                      child: GeoThumb(
                        url: memory.previewUrl,
                        driveFileId: memory.thumbDriveFileId,
                        localPath: memory.localThumbResolved,
                        fileName: memory.thumbDriveName,
                        showVideoIcon: memory.isVideo,
                      ),
                    ),
                  ),
                  title: Text(
                    memory.caption.trim().isEmpty
                        ? memory.fileName
                        : memory.caption,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppTheme.ink, fontSize: 12),
                  ),
                  subtitle: Text(
                    geoDateLabel(memory.capturedAt, withTime: true),
                    style: const TextStyle(color: AppTheme.muted, fontSize: 10),
                  ),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    widget.onOpenMemory(memory);
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.collections.isEmpty) {
      return const GeoEmptyState(
        icon: Icons.route_outlined,
        title: 'Trails need a collection',
        message:
            'Create a collection for a trip, then add memories with dates and GPS. '
            'Orbit connects those places in the order they happened.',
      );
    }
    final collection = _collection;
    final trail = _trailMemories();
    final skipped = collection == null
        ? 0
        : collection.memoryIds.length - trail.length;
    final points = trail.map((m) => LatLng(m.latitude!, m.longitude!)).toList();

    final groups = <String, List<GeoMemory>>{};
    for (final memory in trail) {
      final key =
          '${memory.latitude!.toStringAsFixed(4)}:'
          '${memory.longitude!.toStringAsFixed(4)}';
      groups.putIfAbsent(key, () => []).add(memory);
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 90),
      children: [
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: widget.collections.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final item = widget.collections[index];
              final selected = item.id == _collectionId;
              return ChoiceChip(
                selected: selected,
                label: Text(item.name),
                labelStyle: TextStyle(
                  color: selected ? AppTheme.successSoft : AppTheme.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
                selectedColor: AppTheme.successMuted,
                backgroundColor: AppTheme.surface,
                side: BorderSide(
                  color: selected ? AppTheme.success : AppTheme.line,
                ),
                onSelected: (_) => setState(() => _collectionId = item.id),
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        if (collection != null)
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF233B31), Color(0xFF18231F)],
              ),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: const Color(0xFF335544)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.route_rounded,
                  color: AppTheme.success,
                  size: 26,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        collection.name,
                        style: const TextStyle(
                          color: AppTheme.ink,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${trail.length} stops · ${geoRangeLabel(collection.startDate, collection.endDate)}',
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 14),
        if (trail.isEmpty)
          const GeoEmptyState(
            icon: Icons.location_off_outlined,
            title: 'No trail can be drawn',
            message:
                'Trail points need both GPS coordinates and a capture date. '
                'Add a location or date to memories in this collection, then come back.',
          )
        else
          ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: SizedBox(
              height: 360,
              child: FlutterMap(
                options: MapOptions(
                  initialCameraFit: points.length > 1
                      ? CameraFit.bounds(
                          bounds: LatLngBounds.fromPoints(points),
                          padding: const EdgeInsets.all(48),
                        )
                      : null,
                  initialCenter: points.first,
                  initialZoom: 12,
                  minZoom: 2,
                  maxZoom: 19,
                ),
                children: [
                  TileLayer(
                    urlTemplate:
                        'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'com.orbitvault.app',
                  ),
                  if (points.length > 1)
                    PolylineLayer(
                      polylines: [
                        Polyline(
                          points: points,
                          strokeWidth: 4,
                          color: AppTheme.success,
                          borderStrokeWidth: 2,
                          borderColor: const Color(0x8831553E),
                        ),
                      ],
                    ),
                  MarkerLayer(
                    markers: groups.values
                        .map((group) {
                          final memory = group.first;
                          final number = trail.indexOf(memory) + 1;
                          return Marker(
                            point: LatLng(memory.latitude!, memory.longitude!),
                            width: 38,
                            height: 38,
                            child: GestureDetector(
                              onTap: () => _showPoint(group),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: AppTheme.successMuted,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: AppTheme.successSoft,
                                    width: 2,
                                  ),
                                ),
                                child: Center(
                                  child: Text(
                                    '$number',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          );
                        })
                        .toList(growable: false),
                  ),
                  SimpleAttributionLayer.singleLink(
                    text: '© OpenStreetMap',
                    textStyle: TextStyle(fontSize: 9, color: AppTheme.muted),
                    backgroundColor: AppTheme.surface,
                    foregroundColor: AppTheme.muted,
                    showFlutterMapPrefix: false,
                  ),
                ],
              ),
            ),
          ),
        if (trail.isNotEmpty) ...[
          const SizedBox(height: 14),
          const GeoSectionTitle('IN ORDER'),
          ...trail.asMap().entries.map(
            (entry) => Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(15),
                border: Border.all(color: AppTheme.line),
              ),
              child: Row(
                children: [
                  Container(
                    width: 24,
                    height: 24,
                    decoration: const BoxDecoration(
                      color: AppTheme.successMuted,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: Text(
                        '${entry.key + 1}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      entry.value.locationName.trim().isEmpty
                          ? '${entry.value.latitude!.toStringAsFixed(3)}, '
                                '${entry.value.longitude!.toStringAsFixed(3)}'
                          : entry.value.locationName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: AppTheme.ink, fontSize: 11),
                    ),
                  ),
                  Text(
                    geoDateLabel(entry.value.capturedAt),
                    style: const TextStyle(color: AppTheme.muted, fontSize: 9),
                  ),
                ],
              ),
            ),
          ),
        ],
        if (skipped > 0) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(13),
            decoration: BoxDecoration(
              color: const Color(0xFF3A2F25),
              borderRadius: BorderRadius.circular(15),
              border: Border.all(color: const Color(0xFF6B543C)),
            ),
            child: Text(
              '$skipped memorie${skipped == 1 ? '' : 's'} in this collection '
              'could not be placed on the trail because a capture date or GPS '
              'coordinate is missing. Orbit never invents missing points.',
              style: const TextStyle(
                color: Color(0xFFE9D4BF),
                fontSize: 10,
                height: 1.45,
              ),
            ),
          ),
        ],
      ],
    );
  }
}
