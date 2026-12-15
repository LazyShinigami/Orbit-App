import 'dart:math';

import 'package:flutter/material.dart';

import '../core/utils/geo_formatters.dart';
import '../models/geo_scrapbook.dart';
import '../theme/app_theme.dart';
import 'geo_scrapbook_widgets.dart';

class GeoDiscoveryTab extends StatefulWidget {
  const GeoDiscoveryTab({
    super.key,
    required this.memories,
    required this.collections,
    required this.onOpenMemory,
    required this.onOpenMap,
  });

  final List<GeoMemory> memories;
  final List<GeoCollection> collections;
  final void Function(GeoMemory) onOpenMemory;
  final void Function(GeoMemory) onOpenMap;

  @override
  State<GeoDiscoveryTab> createState() => _GeoDiscoveryTabState();
}

class _GeoDiscoveryTabState extends State<GeoDiscoveryTab> {
  String? _memoryId;

  GeoMemory? get _memory {
    if (widget.memories.isEmpty) return null;
    for (final memory in widget.memories) {
      if (memory.id == _memoryId) return memory;
    }
    return null;
  }

  @override
  void initState() {
    super.initState();
    _choose();
  }

  @override
  void didUpdateWidget(covariant GeoDiscoveryTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_memory == null && widget.memories.isNotEmpty) _choose();
  }

  void _choose() {
    if (widget.memories.isEmpty) {
      _memoryId = null;
      return;
    }
    final random = Random();
    if (widget.memories.length == 1) {
      _memoryId = widget.memories.first.id;
      return;
    }
    final current = _memoryId;
    String next;
    do {
      next = widget.memories[random.nextInt(widget.memories.length)].id;
    } while (next == current);
    _memoryId = next;
  }

  @override
  Widget build(BuildContext context) {
    final memory = _memory;
    if (memory == null) {
      return const GeoEmptyState(
        icon: Icons.auto_awesome_outlined,
        title: 'Nothing to rediscover yet',
        message:
            'Save a few memories and Orbit will bring one back at random, '
            'with its place, date and collection.',
      );
    }
    final collectionNames = widget.collections
        .where((collection) => collection.memoryIds.contains(memory.id))
        .map((collection) => collection.name)
        .toList(growable: false);
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 90),
      children: [
        Container(
          decoration: BoxDecoration(
            color: AppTheme.surface,
            borderRadius: BorderRadius.circular(26),
            border: Border.all(color: AppTheme.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => widget.onOpenMemory(memory),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  height: 300,
                  width: double.infinity,
                  child: GeoThumb(
                    url: memory.previewUrl,
                    driveFileId: memory.thumbDriveFileId,
                    localPath: memory.localThumbResolved,
                    fileName: memory.thumbDriveName,
                    fit: BoxFit.cover,
                    showVideoIcon: memory.isVideo,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        memory.caption.trim().isEmpty
                            ? memory.fileName
                            : memory.caption.trim(),
                        style: const TextStyle(
                          color: AppTheme.ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          height: 1.3,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          const Icon(
                            Icons.place_rounded,
                            color: AppTheme.success,
                            size: 15,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              memory.locationName.trim().isEmpty
                                  ? (memory.hasLocation
                                        ? '${memory.latitude!.toStringAsFixed(4)}, '
                                              '${memory.longitude!.toStringAsFixed(4)}'
                                        : 'Location not set')
                                  : memory.locationName,
                              style: const TextStyle(
                                color: AppTheme.muted,
                                fontSize: 11,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 5),
                      Row(
                        children: [
                          const Icon(
                            Icons.calendar_today_rounded,
                            color: AppTheme.muted,
                            size: 13,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            geoDateLabel(memory.capturedAt),
                            style: const TextStyle(
                              color: AppTheme.muted,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                      if (collectionNames.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 7,
                          runSpacing: 7,
                          children: collectionNames
                              .map(
                                (name) => Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppTheme.surfaceRaised,
                                    borderRadius: BorderRadius.circular(15),
                                    border: Border.all(color: AppTheme.line),
                                  ),
                                  child: Text(
                                    name,
                                    style: const TextStyle(
                                      color: AppTheme.ink,
                                      fontSize: 9,
                                    ),
                                  ),
                                ),
                              )
                              .toList(growable: false),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: memory.hasLocation
                    ? () => widget.onOpenMap(memory)
                    : null,
                icon: const Icon(Icons.map_outlined, size: 17),
                label: const Text('OPEN ON MAP'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: () => setState(_choose),
                icon: const Icon(Icons.casino_outlined, size: 17),
                label: const Text('ANOTHER'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        if (!memory.hasLocation)
          const Text(
            'This memory has no location yet. Add one from its postcard to open it on the map.',
            style: TextStyle(color: AppTheme.muted, fontSize: 10, height: 1.5),
          ),
      ],
    );
  }
}
