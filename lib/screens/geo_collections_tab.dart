import 'package:flutter/material.dart';

import '../core/utils/geo_formatters.dart';
import '../models/geo_scrapbook.dart';
import '../services/geo_scrapbook_service.dart';
import '../theme/app_theme.dart';
import 'geo_collection_editor_screen.dart';
import 'geo_scrapbook_widgets.dart';

class GeoCollectionsTab extends StatelessWidget {
  const GeoCollectionsTab({
    super.key,
    required this.service,
    required this.memories,
    required this.collections,
  });

  final GeoScrapbookService service;
  final List<GeoMemory> memories;
  final List<GeoCollection> collections;

  Future<void> _openEditor(
    BuildContext context, [
    GeoCollection? collection,
  ]) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => GeoCollectionEditorScreen(
          service: service,
          memories: memories,
          collection: collection,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (collections.isEmpty) {
      return GeoEmptyState(
        icon: Icons.collections_bookmark_outlined,
        title: 'Make a collection',
        message:
            'Gather memories into trips, cities, neighbourhoods or one special place. '
            'A memory can live in as many collections as you like.',
        action: FilledButton.icon(
          onPressed: () => _openEditor(context),
          icon: const Icon(Icons.add_rounded, size: 18),
          label: const Text('NEW COLLECTION'),
        ),
      );
    }
    return Stack(
      children: [
        ListView.builder(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 90),
          itemCount: collections.length,
          itemBuilder: (context, index) {
            final collection = collections[index];
            final cover = geoCoverMemory(collection, memories);
            return Container(
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: AppTheme.line),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _openEditor(context, collection),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      height: 132,
                      width: double.infinity,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (cover != null)
                            GeoThumb(
                              url: cover.previewUrl,
                              driveFileId: cover.thumbDriveFileId,
                              localPath: cover.localThumbResolved,
                              fileName: cover.thumbDriveName,
                              showVideoIcon: cover.isVideo,
                            )
                          else
                            const DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  colors: [
                                    AppTheme.successSurface,
                                    Color(0xFF202E2A),
                                  ],
                                ),
                              ),
                            ),
                          const DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [Colors.transparent, Color(0xDD0D0E18)],
                              ),
                            ),
                          ),
                          Positioned(
                            left: 14,
                            right: 14,
                            bottom: 12,
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    collection.name,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 17,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withValues(alpha: .52),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    '${collection.memoryCount}',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 11, 14, 13),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (collection.description.trim().isNotEmpty)
                            Text(
                              collection.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: AppTheme.muted,
                                fontSize: 11,
                                height: 1.4,
                              ),
                            ),
                          const SizedBox(height: 6),
                          Text(
                            geoRangeLabel(
                              collection.startDate,
                              collection.endDate,
                            ),
                            style: const TextStyle(
                              color: AppTheme.muted,
                              fontSize: 9,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
        Positioned(
          right: 18,
          bottom: 18,
          child: FloatingActionButton.extended(
            onPressed: () => _openEditor(context),
            backgroundColor: AppTheme.successSurface,
            foregroundColor: AppTheme.successSoft,
            icon: const Icon(Icons.add_rounded),
            label: const Text('NEW'),
          ),
        ),
      ],
    );
  }
}
