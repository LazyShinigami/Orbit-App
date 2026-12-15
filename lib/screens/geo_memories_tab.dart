import 'package:flutter/material.dart';

import '../core/utils/geo_formatters.dart';
import '../models/geo_scrapbook.dart';
import '../theme/app_theme.dart';
import 'geo_scrapbook_widgets.dart';

class GeoMemoriesTab extends StatelessWidget {
  const GeoMemoriesTab({
    super.key,
    required this.memories,
    required this.collections,
    required this.onImport,
    required this.onOpen,
    required this.onDelete,
    required this.onAddToCollections,
  });
  final List<GeoMemory> memories;
  final List<GeoCollection> collections;
  final Future<void> Function() onImport;
  final Future<void> Function(GeoMemory) onOpen;
  final Future<void> Function(GeoMemory) onDelete;
  final Future<void> Function(GeoMemory) onAddToCollections;

  @override
  Widget build(BuildContext context) {
    if (memories.isEmpty) {
      return GeoEmptyState(
        icon: Icons.photo_library_outlined,
        title: 'Start pinning your places',
        message:
            'Import photos and videos to keep their dates and coordinates together. '
            'If a file has no GPS, you can place it on the map yourself.',
        action: FilledButton.icon(
          onPressed: onImport,
          icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
          label: const Text('IMPORT MEMORIES'),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 90),
      itemCount: memories.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    '${memories.length} memories · newest first',
                    style: const TextStyle(color: AppTheme.muted, fontSize: 10),
                  ),
                ),
                TextButton.icon(
                  onPressed: onImport,
                  icon: const Icon(Icons.add_rounded, size: 17),
                  label: const Text('IMPORT'),
                ),
              ],
            ),
          );
        }
        final memory = memories[index - 1];
        return GeoMemoryCard(
          memory: memory,
          collections: collections,
          onOpen: () => onOpen(memory),
          onDelete: () => onDelete(memory),
          onAddToCollections: () => onAddToCollections(memory),
        );
      },
    );
  }
}

class GeoMemoryCard extends StatelessWidget {
  const GeoMemoryCard({
    super.key,
    required this.memory,
    required this.collections,
    required this.onOpen,
    required this.onDelete,
    required this.onAddToCollections,
  });
  final GeoMemory memory;
  final List<GeoCollection> collections;
  final VoidCallback onOpen;
  final VoidCallback onDelete;
  final VoidCallback onAddToCollections;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    decoration: BoxDecoration(
      color: AppTheme.surface,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: AppTheme.line),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: 94,
                height: 104,
                child: GeoThumb(
                  url: memory.previewUrl,
                  driveFileId: memory.thumbDriveFileId,
                  localPath: memory.localThumbResolved,
                  fileName: memory.thumbDriveName,
                  showVideoIcon: memory.isVideo,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    memory.caption.trim().isEmpty
                        ? memory.fileName
                        : memory.caption.trim(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppTheme.ink,
                      fontSize: 13,
                      height: 1.3,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(
                        Icons.calendar_today_rounded,
                        size: 10,
                        color: AppTheme.muted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        geoDateLabel(memory.capturedAt),
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        memory.hasLocation
                            ? Icons.place_rounded
                            : Icons.location_off_rounded,
                        size: 11,
                        color: memory.hasLocation
                            ? AppTheme.success
                            : AppTheme.danger,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          memory.locationName.trim().isEmpty
                              ? (memory.hasLocation
                                    ? '${memory.latitude!.toStringAsFixed(3)}, '
                                          '${memory.longitude!.toStringAsFixed(3)}'
                                    : 'No location')
                              : memory.locationName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppTheme.muted,
                            fontSize: 10,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (memory.mood.isNotEmpty) ...[
                    const SizedBox(height: 7),
                    Text(
                      memory.mood,
                      style: const TextStyle(
                        color: AppTheme.successSoft,
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            PopupMenuButton<String>(
              padding: EdgeInsets.zero,
              color: AppTheme.surfaceRaised,
              icon: const Icon(
                Icons.more_vert_rounded,
                size: 19,
                color: AppTheme.muted,
              ),
              onSelected: (value) {
                switch (value) {
                  case 'open':
                    onOpen();
                    break;
                  case 'collections':
                    onAddToCollections();
                    break;
                  case 'delete':
                    onDelete();
                    break;
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'open', child: Text('Open postcard')),
                PopupMenuItem(
                  value: 'collections',
                  child: Text('Add to collection'),
                ),
                PopupMenuItem(
                  value: 'delete',
                  child: Text(
                    'Delete memory',
                    style: TextStyle(color: AppTheme.danger),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
